import XCTest
@testable import WriteRightCore

/// A small generator of numbers that gives the same sequence on every run and on every Mac
/// (SplitMix64). The system's random source would make a failure impossible to repeat.
struct RepeatableNumbers {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func int(_ range: ClosedRange<Int>) -> Int {
        let span = UInt64(range.upperBound - range.lowerBound + 1)
        return range.lowerBound + Int(next() % span)
    }

    /// A length in points; half points occur, as they do in real frames.
    mutating func points(_ range: ClosedRange<Int>) -> CGFloat {
        guard range.lowerBound <= range.upperBound else { return CGFloat(range.lowerBound) }
        return CGFloat(int(range)) + (int(0...3) == 0 ? 0.5 : 0)
    }

    mutating func oneIn(_ n: Int) -> Bool {
        int(1...n) == 1
    }
}

/// The rule, held against a few thousand generated windows instead of the handful somebody
/// thought of: displays of many sizes at many positions (left of and below the main one, where
/// coordinates are negative), windows that fill the display or hang over its edge, fields of
/// every size at every place in them, and buttons, labels and other text fields strewn around.
final class OverlayPlacementPropertyTests: XCTestCase {
    static let sceneCount = 4000
    static let seed: UInt64 = 0x5752_4954_2026_1230

    private func makeLayout(_ numbers: inout RepeatableNumbers) -> TestLayout {
        var layout = TestLayout()

        // The display.
        let width = numbers.points(1280...2560)
        let height = numbers.points(720...1440)
        switch numbers.int(0...4) {
        case 0: layout.screen = CGRect(x: -width, y: numbers.points(-300...300), width: width, height: height)
        case 1: layout.screen = CGRect(x: numbers.points(-400...400), y: -height, width: width, height: height)
        case 2: layout.screen = CGRect(x: 1512, y: numbers.points(-200...200), width: width, height: height)
        default: layout.screen = CGRect(x: 0, y: numbers.points(0...90), width: width, height: height)
        }
        let screen = layout.screen

        // The window.
        switch numbers.int(0...9) {
        case 0:
            layout.window = nil
        case 1:
            layout.window = screen
        case 2:
            // Hangs over an edge of the display.
            layout.window = CGRect(
                x: screen.minX - numbers.points(0...300),
                y: screen.minY - numbers.points(0...200),
                width: numbers.points(500...1400),
                height: numbers.points(400...900)
            )
        default:
            let w = min(screen.width, numbers.points(320...1800))
            let h = min(screen.height, numbers.points(240...1200))
            layout.window = CGRect(
                x: screen.minX + numbers.points(0...Int(screen.width - w)),
                y: screen.minY + numbers.points(0...Int(screen.height - h)),
                width: w,
                height: h
            )
        }

        // The field.
        let home = layout.window ?? screen
        switch numbers.int(0...11) {
        case 0:
            layout.field = nil
        case 1, 2:
            // A box of one to eight lines at the bottom of the window.
            let lines = numbers.int(1...8)
            let inset = numbers.points(0...min(200, Int(home.width / 4)))
            layout.field = CGRect(
                x: home.minX + inset,
                y: home.minY + numbers.points(0...60),
                width: max(60, home.width - inset - numbers.points(0...80)),
                height: CGFloat(18 * lines) + numbers.points(8...22)
            )
        case 3:
            // Fills the window below a strip of some height.
            let strip = [0, 22, 28, 38, 52, 90][numbers.int(0...5)]
            layout.field = CGRect(x: home.minX, y: home.minY, width: home.width, height: max(20, home.height - CGFloat(strip)))
        case 4:
            // A narrow box at the right edge.
            let w = min(home.width, numbers.points(120...320))
            layout.field = CGRect(x: home.maxX - w - numbers.points(0...14), y: home.minY + numbers.points(0...120), width: w, height: numbers.points(24...90))
        case 5:
            // A small field at the top: a search field, an address bar.
            let w = min(home.width, numbers.points(100...500))
            layout.field = CGRect(
                x: home.minX + numbers.points(0...Int(home.width - w)),
                y: home.maxY - numbers.points(24...60),
                width: w,
                height: numbers.points(18...32)
            )
        case 6:
            // The whole window.
            layout.field = home
        default:
            let w = min(home.width, numbers.points(40...1200))
            let h = min(home.height, numbers.points(16...700))
            layout.field = CGRect(
                x: home.minX + numbers.points(0...Int(home.width - w)),
                y: home.minY + numbers.points(0...Int(home.height - h)),
                width: w,
                height: h
            )
        }

        // What was written, the caret and a flagged word.
        if let field = layout.field {
            let lineCount = min(Int(field.height / 20), numbers.int(0...40))
            for index in 0..<lineCount {
                let reach = numbers.oneIn(3) ? field.width - 16 : numbers.points(20...max(20, Int(field.width) - 16))
                layout.text.append(CGRect(x: field.minX + 8, y: field.maxY - 22 - CGFloat(index) * 20, width: reach, height: 18))
            }
            if !numbers.oneIn(4) {
                let x = field.minX + numbers.points(0...max(0, Int(field.width) - 2))
                let y = field.minY + numbers.points(0...max(0, Int(field.height) - 18))
                layout.caret = CGRect(x: x, y: y, width: 1, height: min(18, field.height))
                if !numbers.oneIn(3) {
                    let w = min(field.width, numbers.points(12...90))
                    layout.flagged = [CGRect(x: field.minX + numbers.points(0...max(0, Int(field.width - w))), y: y, width: w, height: min(18, field.height))]
                }
            }
        }

        // What lies around: mostly near the field, some anywhere in the window.
        let around = (layout.field ?? home).insetBy(dx: -90, dy: -70)
        for _ in 0..<numbers.int(0...16) {
            let region = numbers.oneIn(3) ? home : around
            let w = numbers.points(16...max(16, min(700, Int(region.width))))
            let h = numbers.points(12...60)
            let rect = CGRect(
                x: region.minX + numbers.points(0...max(0, Int(region.width - w))),
                y: region.minY + numbers.points(0...max(0, Int(region.height - h))),
                width: w,
                height: h
            )
            if numbers.oneIn(4) {
                layout.text.append(rect)
            } else {
                layout.content.append(rect)
            }
        }
        if numbers.oneIn(6), let window = layout.window {
            // A title bar full of buttons.
            layout.content.append(CGRect(x: window.minX, y: window.maxY - 30, width: window.width, height: 30))
        }
        return layout
    }

    private func check(_ layout: TestLayout, _ numbers: inout RepeatableNumbers, _ label: String) {
        let scene = layout.scene
        let screen = layout.screen

        // The field, or the window below its title bar when the field is not known.
        let textArea = layout.textArea
        let written = scene.flagged + [scene.caret].compactMap { $0 }

        func checkSmallPiece(_ result: OverlayPlacement.Result, _ size: CGSize, _ name: String, _ metrics: OverlayPlacement.Metrics) {
            XCTAssertEqual(result.frame.size, size, "\(label) \(name): wrong size")
            XCTAssertTrue(screen.contains(result.frame), "\(label) \(name) off the display: \(result)")
            let under = layout.occupancy(result.frame)
            if let textArea, result.place != .clearInside, result.place != .leastText {
                XCTAssertFalse(result.frame.intersects(textArea), "\(label) \(name) over the field: \(result)")
            }
            if result.place == .clearInside {
                XCTAssertEqual(under, .free, "\(label) \(name) inside the field on something: \(result)")
            }
            if result.place != .leastText, result.place != .screenCorner {
                XCTAssertNotEqual(under, .text, "\(label) \(name) on text: \(result)")
            }
            if result.place != .leastText, result.place != .screenCorner, result.place != .clearInside {
                // Also where an app reports a field smaller than its text.
                XCTAssertFalse(written.contains { $0.intersects(result.frame) }, "\(label) \(name) on the caret or a flagged word: \(result)")
            }
            if result.isClear, result.place != .clearInside {
                XCTAssertEqual(under, .free, "\(label) \(name) said clear, on something: \(result)")
                let firstFree = OverlayPlacement.candidates(size: size, scene: scene, metrics: metrics).first { layout.occupancy($0.frame) == .free }
                XCTAssertEqual(result.frame, firstFree?.frame, "\(label) \(name): not the first free place")
                if let window = scene.window {
                    XCTAssertTrue(window.insetBy(dx: -0.5, dy: -0.5).contains(result.frame) || result.place == .titleStrip && scene.field == nil,
                                  "\(label) \(name) called clear outside the window, where nobody can be asked: \(result)")
                }
            }
        }

        // The badge.
        let badgeSize = TestLayout.badge
        let candidates = OverlayPlacement.candidates(size: badgeSize, scene: scene)
        let fallbacks = OverlayPlacement.fallbackCandidates(size: badgeSize, scene: scene, beyondWindow: false)
        let anyFree = candidates.contains { layout.occupancy($0.frame) == .free }
        for candidate in candidates + fallbacks {
            XCTAssertTrue(screen.contains(candidate.frame), "\(label): a candidate off the display")
            // No place for the badge is in the field, whatever its size, and none is outside
            // the window, where nobody can be asked what lies there.
            if let textArea {
                XCTAssertFalse(candidate.frame.intersects(textArea), "\(label): a candidate over the field: \(candidate)")
            }
            if let window = scene.window {
                XCTAssertTrue(window.insetBy(dx: -0.5, dy: -0.5).contains(candidate.frame), "\(label): a badge candidate outside the window: \(candidate)")
            }
            if candidate.place != .titleStrip, let textArea {
                // The room for the shadow stays off the field too.
                let withShadow = candidate.frame.insetBy(dx: -OverlayPieces.badgeShadowRoom, dy: -OverlayPieces.badgeShadowRoom)
                XCTAssertFalse(withShadow.intersects(textArea), "\(label): the badge's shadow over the field: \(candidate)")
            }
        }

        let withUnderlines = layout.badge(underlines: true)
        XCTAssertEqual(withUnderlines, layout.badge(underlines: true), "\(label): two answers to one question")
        if let withUnderlines {
            checkSmallPiece(withUnderlines, badgeSize, "badge", .badge)
            XCTAssertTrue(withUnderlines.isClear, "\(label): a badge on something although underlines mark the place")
        } else {
            XCTAssertFalse(anyFree, "\(label): no badge although a place was free")
        }

        let alone = layout.badge(underlines: false)
        if let alone {
            checkSmallPiece(alone, badgeSize, "lone badge", .badge)
            if !alone.isClear {
                XCTAssertFalse(anyFree, "\(label): a badge on something although a place was free")
                if alone.place != .screenCorner {
                    let firstWithoutText = fallbacks.first { layout.occupancy($0.frame) != .text }
                    XCTAssertEqual(alone.frame, firstWithoutText?.frame, "\(label): not the first place without text")
                }
            }
        } else {
            XCTAssertFalse(anyFree, "\(label): no badge although a place was free")
            XCTAssertTrue(fallbacks.allSatisfy { layout.occupancy($0.frame) == .text }, "\(label): no badge although a place held no text")
            XCTAssertTrue(scene.field != nil || scene.window != nil, "\(label): no badge although nothing is known")
        }

        // A message.
        let toastSize = CGSize(width: numbers.points(110...330), height: 32)
        if let toast = layout.toast(toastSize) {
            checkSmallPiece(toast, toastSize, "message", .message)
            let toastCandidates = OverlayPlacement.candidates(size: toastSize, scene: scene, metrics: .message)
            let toastFallbacks = OverlayPlacement.fallbackCandidates(size: toastSize, scene: scene, metrics: .message, beyondWindow: true)
            if toast.place == .leastText || toast.place == .screenCorner || toast.place == .clearInside {
                // Only when no place beside the field or in the title bar would do.
                XCTAssertFalse(
                    toastCandidates.contains { $0.place != .clearInside && layout.occupancy($0.frame) == .free },
                    "\(label): a message in a last resort although a place beside the field was free"
                )
                XCTAssertTrue(toastFallbacks.allSatisfy { layout.occupancy($0.frame) == .text }, "\(label): a message in a last resort although a place held no text")
            }
            if let field = textArea, toast.frame.intersects(field) {
                // Inside the field only when it reaches every corner of the display.
                let corners = OverlayPlacement.screenCorners(toastSize, scene, .message)
                XCTAssertTrue(
                    corners.allSatisfy { $0.intersects(field) },
                    "\(label): a message over the field although a corner of the display was off it: \(toast)"
                )
            }
        } else {
            XCTFail("\(label): no place for a message")
        }

        // The message that comes while somebody types: the same rule, and never on the text of the
        // field.
        if let toast = layout.toast(toastSize, whileTyping: true) {
            XCTAssertTrue(screen.contains(toast.frame), "\(label): the message while typing off the display: \(toast)")
            XCTAssertNotEqual(toast.place, .leastText, "\(label)")
            if toast.place != .screenCorner {
                XCTAssertNotEqual(layout.occupancy(toast.frame), .text, "\(label): the message while typing on text: \(toast)")
            }
            if let textArea, toast.place != .clearInside {
                XCTAssertFalse(toast.frame.intersects(textArea), "\(label): the message while typing over the field: \(toast)")
            }
            let further = OverlayPlacement.candidates(size: toastSize, scene: scene, metrics: .messageWhileTyping)
                .first { layout.occupancy($0.frame) == .free }
            XCTAssertEqual(toast.frame, further?.frame ?? layout.toast(toastSize)?.frame, "\(label): not the first place further off")
        } else {
            XCTAssertEqual(layout.toast(toastSize)?.place, .leastText, "\(label): no message while typing although there was a place for one")
        }

        // The card, opened from the flagged word or from the badge.
        let cardSize = CGSize(width: 398, height: numbers.points(110...290))
        var triggers: [CGRect] = []
        if let word = scene.flagged.first { triggers.append(word) }
        if let badge = alone { triggers.append(badge.frame) }
        for trigger in triggers where screen.contains(trigger) {
            guard let card = layout.card(trigger: trigger, size: cardSize) else {
                XCTFail("\(label): no place for the card of \(trigger)")
                continue
            }
            XCTAssertTrue(screen.contains(card.frame), "\(label): card off the display: \(card)")
            XCTAssertFalse(card.frame.intersects(trigger), "\(label): card over its own trigger: \(card)")
            let around = scene.field ?? scene.window
            switch card.place {
            case .above, .below, .left, .right:
                if let around {
                    XCTAssertFalse(card.frame.intersects(around), "\(label): card over the field although it says beside: \(card)")
                    XCTAssertLessThanOrEqual(OverlayPlacement.distance(card.frame, trigger), 300, "\(label): card out of reach: \(card)")
                } else {
                    XCTFail("\(label): beside what?")
                }
            case .leastText:
                // Only when no side of the field has the room within reach of the trigger.
                XCTAssertLessThanOrEqual(OverlayPlacement.distance(card.frame, trigger), 8.5, "\(label): card not at its trigger: \(card)")
                let area = screen.insetBy(dx: 4, dy: 4)
                if let around, area.contains(trigger) {
                    // How far the card would be on each side, and whether it would fit there.
                    let gapAbove = max(around.maxY, trigger.maxY) + 8 - trigger.maxY
                    let gapBelow = trigger.minY - (min(around.minY, trigger.minY) - 8)
                    let gapRight = max(around.maxX, trigger.maxX) + 8 - trigger.maxX
                    let gapLeft = trigger.minX - (min(around.minX, trigger.minX) - 8)
                    let fitsAbove = trigger.maxY + gapAbove + cardSize.height <= area.maxY
                    let fitsBelow = trigger.minY - gapBelow - cardSize.height >= area.minY
                    let fitsRight = trigger.maxX + gapRight + cardSize.width <= area.maxX
                    let fitsLeft = trigger.minX - gapLeft - cardSize.width >= area.minX
                    XCTAssertFalse(
                        (fitsAbove && gapAbove <= 300) || (fitsBelow && gapBelow <= 300)
                            || (fitsRight && gapRight <= 300) || (fitsLeft && gapLeft <= 300),
                        "\(label): card inside the field although there was room beside it within reach: \(card)"
                    )
                }
            default:
                XCTFail("\(label): a card at \(card.place)")
            }
        }
    }

    func testTheRuleHoldsInFourThousandGeneratedWindows() {
        var numbers = RepeatableNumbers(seed: Self.seed)
        var placed = 0
        var none = 0
        var messageInside = 0
        var largeFieldWithoutABadge = 0
        for index in 0..<Self.sceneCount {
            let layout = makeLayout(&numbers)
            check(layout, &numbers, "scene \(index)")
            switch layout.badge(underlines: true)?.place {
            case nil:
                none += 1
                // The fields that got the badge inside in the first version of the rule.
                if let field = layout.scene.field, field.width >= 240, field.height >= 150 { largeFieldWithoutABadge += 1 }
            default: placed += 1
            }
            if let message = layout.toast(), let field = layout.textArea, message.frame.intersects(field) { messageInside += 1 }
        }
        // The generator has to produce all these outcomes, or the checks above check little.
        XCTAssertGreaterThan(placed, Self.sceneCount / 2)
        XCTAssertGreaterThan(none, 20)
        XCTAssertGreaterThan(largeFieldWithoutABadge, 20)
        XCTAssertGreaterThan(messageInside, 20)
    }

    /// The generator itself: the same seed gives the same scenes, another seed gives others.
    func testTheGeneratedScenesRepeat() {
        var first = RepeatableNumbers(seed: Self.seed)
        var second = RepeatableNumbers(seed: Self.seed)
        var other = RepeatableNumbers(seed: Self.seed &+ 1)
        var differs = false
        for _ in 0..<50 {
            let a = makeLayout(&first)
            let b = makeLayout(&second)
            let c = makeLayout(&other)
            XCTAssertEqual(a.scene, b.scene)
            XCTAssertEqual(a.content, b.content)
            XCTAssertEqual(a.text, b.text)
            if a.scene != c.scene { differs = true }
        }
        XCTAssertTrue(differs)
        // The first numbers of the sequence, written down: a change to the generator shows here.
        var numbers = RepeatableNumbers(seed: 1)
        XCTAssertEqual(numbers.next(), 0x910A_2DEC_8902_5CC1)
        XCTAssertEqual(numbers.next(), 0xBEEB_8DA1_658E_EC67)
    }
}
