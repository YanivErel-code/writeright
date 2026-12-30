import XCTest
@testable import WriteRightCore

/// The cases two reviewers held against the first version of the placement rule, each as a test.
/// The rule they were held against: nothing of WriteRight lies on the text field that is being
/// typed in, with two exceptions the person asks for at that moment (the card, opened by
/// pointing, and a message in a field that fills the display).
///
/// All numbers are invented; the layouts are the reviewers' counter-examples.
final class OverlayRuleReviewTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 70, width: 1512, height: 880)
    private let badge = CGSize(width: 52, height: 26)
    private let message = CGSize(width: 210, height: 32)

    // MARK: - No badge in the field

    /// Stands on: `candidates` and `fallbackCandidates` holding no place inside the field.
    /// A document that fills its window, buttons across the title bar, six lines written: the
    /// first version put the badge at the right edge of the page, where no text was yet.
    func testTheBadgeStaysOutOfADocument() throws {
        let window = CGRect(x: 100, y: 90, width: 1000, height: 800)
        let field = CGRect(x: 100, y: 90, width: 1000, height: 772)
        let lines = (0..<6).map { CGRect(x: 120, y: field.maxY - 30 - CGFloat($0) * 22, width: 700, height: 18) }
        let titleBar = CGRect(x: 100, y: 862, width: 1000, height: 28)
        let scene = OverlayScene(
            field: field,
            flagged: [CGRect(x: 240, y: lines[5].minY, width: 48, height: 18)],
            caret: CGRect(x: 820, y: lines[5].minY, width: 1, height: 18),
            window: window,
            screen: screen
        )
        let ground: (CGRect, Scrutiny) -> Occupancy = { frame, _ in
            if lines.contains(where: { $0.intersects(frame) }) { return .text }
            return titleBar.intersects(frame) ? .content : .free
        }
        XCTAssertNil(
            OverlayPlacement.badge(size: badge, scene: scene, underlinesShown: true, occupancy: ground),
            "underlines mark the place; the empty page is no place for a badge"
        )
        let forced = try XCTUnwrap(OverlayPlacement.badge(size: badge, scene: scene, underlinesShown: false, occupancy: ground))
        XCTAssertFalse(forced.frame.intersects(field), "the badge lies in the field: \(forced)")
        XCTAssertEqual(forced.place, .titleStrip)
    }

    /// Stands on: `textArea`. A terminal gives no field frame; its window below the title bar is
    /// all text field. Tabs across the title bar, output that ends 300 points short of the right
    /// edge: the first version put the badge into that gap, and the next output ran under it.
    func testTheBadgeStaysOutOfATerminalsText() throws {
        let window = CGRect(x: 397, y: 120, width: 965, height: 589)
        let titleBar = CGRect(x: 397, y: 681, width: 965, height: 28)
        let output = (0..<38).map { CGRect(x: 401, y: 660 - CGFloat($0) * 14, width: 660, height: 14) }
        let scene = OverlayScene(field: nil, window: window, screen: screen)
        let textArea = try XCTUnwrap(OverlayPlacement.textArea(of: scene))
        XCTAssertEqual(textArea, CGRect(x: 397, y: 120, width: 965, height: 561))

        let result = try XCTUnwrap(OverlayPlacement.badge(size: badge, scene: scene, underlinesShown: false) { frame, _ in
            if output.contains(where: { $0.intersects(frame) }) { return .text }
            return titleBar.intersects(frame) ? .content : .free
        })
        XCTAssertFalse(result.frame.intersects(textArea), "the badge lies in the terminal's text area: \(result)")
        XCTAssertEqual(result.place, .titleStrip)
        XCTAssertTrue(window.contains(result.frame))
    }

    /// Stands on: the same, for every size of field. The first version let the badge into a
    /// field from 240 × 150 points on, a limit no test held: set to nothing it let the badge
    /// back into a chat box. Now no size of field has a place inside.
    func testNoSizeOfFieldHasAPlaceInsideForTheBadge() {
        let window = CGRect(x: 180, y: 140, width: 1080, height: 760)
        for width in stride(from: CGFloat(60), through: 900, by: 30) {
            for height in stride(from: CGFloat(20), through: 500, by: 10) {
                let field = CGRect(x: 300, y: 200, width: width, height: height)
                let scene = OverlayScene(field: field, window: window, screen: screen)
                let places = OverlayPlacement.candidates(size: badge, scene: scene)
                    + OverlayPlacement.fallbackCandidates(size: badge, scene: scene, beyondWindow: false)
                    + OverlayPlacement.fallbackCandidates(size: badge, scene: scene, beyondWindow: true)
                let inside = places.filter { field.intersects($0.frame) }
                XCTAssertTrue(inside.isEmpty, "a place inside a field of \(width) × \(height): \(inside)")
            }
        }
    }

    /// A chat box of five lines with one line written, everything around it taken: the empty
    /// lower part of the box is free ground, and still no badge goes there.
    func testAHalfEmptyChatBoxOfFiveLinesGetsNoBadgeInside() throws {
        let window = CGRect(x: 180, y: 140, width: 1080, height: 760)
        let field = CGRect(x: 456, y: 196, width: 788, height: 110)
        let firstLine = CGRect(x: 466, y: field.maxY - 24, width: 300, height: 18)
        let scene = OverlayScene(
            field: field,
            flagged: [CGRect(x: 520, y: firstLine.minY, width: 44, height: 18)],
            caret: CGRect(x: firstLine.maxX, y: firstLine.minY, width: 1, height: 18),
            window: window,
            screen: screen
        )
        let ground: (CGRect, Scrutiny) -> Occupancy = { frame, _ in
            if frame.intersects(firstLine) { return .text }
            // Buttons, labels and messages all around the box; only the box itself is empty.
            return field.contains(frame) ? .free : .content
        }
        XCTAssertNil(OverlayPlacement.badge(size: badge, scene: scene, underlinesShown: true, occupancy: ground))
        let forced = try XCTUnwrap(OverlayPlacement.badge(size: badge, scene: scene, underlinesShown: false, occupancy: ground))
        XCTAssertFalse(forced.frame.intersects(field))
        XCTAssertFalse(forced.isClear)
    }

    /// Stands on: `beyondWindow` being false for the badge. Outside the window lies another app
    /// or the desktop, and nobody can be asked what is there: a text field of another app, for
    /// all WriteRight knows. The first version took such a place for free without one question.
    func testTheBadgeTakesNoPlaceOutsideTheWindow() {
        // A small window whose field fills it below a title bar that holds an address field.
        let window = CGRect(x: 500, y: 300, width: 420, height: 300)
        let field = CGRect(x: 500, y: 300, width: 420, height: 272)
        let scene = OverlayScene(field: field, window: window, screen: screen)
        for place in OverlayPlacement.fallbackCandidates(size: badge, scene: scene, beyondWindow: false) {
            XCTAssertTrue(window.contains(place.frame), "\(place)")
        }
        let result = OverlayPlacement.badge(size: badge, scene: scene, underlinesShown: false) { frame, _ in
            window.intersects(frame) ? .text : .free
        }
        XCTAssertNil(result, "no badge beside the window, although nothing is known to lie there")

        // A message may stand there: it is read and gone, and takes no clicks.
        let beside = OverlayPlacement.toast(size: message, scene: scene) { frame, _ in
            window.intersects(frame) ? .text : .content
        }
        XCTAssertEqual(beside?.isClear, false)
        XCTAssertEqual(beside.map { window.intersects($0.frame) }, false)
    }

    // MARK: - The message, the second exception

    /// Stands on: the order in `toast`. A message goes into the field only when the field
    /// reaches every corner of the display, and then where it holds no text.
    func testAMessageGoesIntoTheFieldOnlyWhenItReachesEveryCornerOfTheDisplay() throws {
        let caret = CGRect(x: 300, y: 500, width: 1, height: 18)
        let whole = OverlayScene(field: screen, caret: caret, window: screen, screen: screen)
        let inside = try XCTUnwrap(OverlayPlacement.toast(size: message, scene: whole) { _, _ in .free })
        XCTAssertEqual(inside.place, .clearInside)
        XCTAssertEqual(inside.frame, CGRect(x: 1290, y: 906, width: 210, height: 32))

        // The same document with a toolbar of 80 points above it: the message stands there.
        let lower = CGRect(x: 0, y: 70, width: 1512, height: 800)
        let withToolbar = OverlayScene(field: lower, caret: caret, window: screen, screen: screen)
        let outside = try XCTUnwrap(OverlayPlacement.toast(size: message, scene: withToolbar) { _, _ in .free })
        XCTAssertFalse(outside.frame.intersects(lower))
        // And with the toolbar full of text fields: a corner of the display off the document.
        let corner = try XCTUnwrap(OverlayPlacement.toast(size: message, scene: withToolbar) { _, _ in .text })
        XCTAssertEqual(corner.place, .screenCorner)
        XCTAssertFalse(corner.frame.intersects(lower))
    }

    /// Stands on: the display corners being held against `textArea`, not only against a known
    /// field. A terminal that covers the lower right corner of the display, with text all
    /// around: the first version put the message into that corner, on the terminal's lines.
    func testAMessageForATerminalTakesACornerOffItsWindow() throws {
        let window = CGRect(x: 500, y: 70, width: 1012, height: 600)
        let scene = OverlayScene(field: nil, window: window, screen: screen)
        let body = try XCTUnwrap(OverlayPlacement.textArea(of: scene))
        let left = CGRect(x: 0, y: 70, width: 500, height: 880)
        let result = try XCTUnwrap(OverlayPlacement.toast(size: message, scene: scene) { frame, _ in
            window.intersects(frame) || left.intersects(frame) ? .text : .free
        })
        XCTAssertEqual(result.place, .screenCorner)
        XCTAssertFalse(result.frame.intersects(body), "the message lies on the terminal's lines: \(result)")
        XCTAssertFalse(result.frame.intersects(window))
    }

    /// Stands on: `lastResort` measuring from the flagged words as well as from the caret. The
    /// first version looked at the caret only, and in two generated scenes the message lay on
    /// the flagged word.
    func testAMessageInAFieldFullOfTextKeepsOffTheFlaggedWordToo() throws {
        let caret = CGRect(x: 30, y: 110, width: 1, height: 18)       // bottom left
        let flagged = CGRect(x: 1300, y: 900, width: 60, height: 18)  // top right
        let scene = OverlayScene(field: screen, flagged: [flagged], caret: caret, window: screen, screen: screen)
        let result = try XCTUnwrap(OverlayPlacement.toast(size: message, scene: scene) { _, _ in .text })
        XCTAssertEqual(result.place, .leastText)
        XCTAssertFalse(result.frame.intersects(flagged), "on the flagged word: \(result)")
        XCTAssertFalse(result.frame.intersects(caret))
        XCTAssertGreaterThan(OverlayPlacement.distance(result.frame, flagged), 700)
        XCTAssertGreaterThan(OverlayPlacement.distance(result.frame, caret), 700)
    }

    /// Stands on: the right side winning among corners that are equally far (`reversed()`).
    func testOfCornersEquallyFarTheLowerRightOneIsTaken() throws {
        let display = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let caret = CGRect(x: 756, y: 482, width: 0, height: 18) // the exact middle
        let scene = OverlayScene(field: display, caret: caret, window: display, screen: display)
        let result = try XCTUnwrap(OverlayPlacement.toast(size: message, scene: scene) { _, _ in .text })
        XCTAssertEqual(result.frame.origin, CGPoint(x: 1282, y: 28))
    }

    // MARK: - A field that is not what the app says

    /// Stands on: `isOffTheWriting`. An app reports the first two of five lines as its field.
    /// The place above that frame's right end lies on the third and fourth line, and on the
    /// flagged word: the first version took it.
    func testAFlaggedWordOutsideTheReportedFieldIsNotCovered() throws {
        let reported = CGRect(x: 470, y: 210, width: 710, height: 36)
        let flagged = CGRect(x: 1100, y: 248, width: 60, height: 18)
        let caret = CGRect(x: 1165, y: 248, width: 1, height: 18)
        let scene = OverlayScene(
            field: reported,
            flagged: [flagged],
            caret: caret,
            window: CGRect(x: 300, y: 120, width: 1000, height: 700),
            screen: screen
        )
        let naive = CGRect(x: 1128, y: 252, width: 52, height: 26)
        XCTAssertTrue(naive.intersects(flagged), "the place above the right end is on the word")
        for underlines in [true, false] {
            let result = try XCTUnwrap(OverlayPlacement.badge(size: badge, scene: scene, underlinesShown: underlines) { _, _ in .free })
            XCTAssertFalse(result.frame.intersects(flagged), "badge on the flagged word: \(result)")
            XCTAssertFalse(result.frame.intersects(caret), "badge on the caret: \(result)")
            XCTAssertFalse(result.frame.intersects(reported))
        }
        for place in OverlayPlacement.candidates(size: message, scene: scene, metrics: .message) {
            XCTAssertFalse(place.frame.intersects(flagged), "a message place on the flagged word: \(place)")
        }
    }

    // MARK: - The title strip

    /// Stands on: the title-strip place staying inside the window (`stripCandidates`). A text
    /// area that reaches the top edge of its window: the first version stood the badge on that
    /// edge, one point above the window, on whatever lay behind it, without asking.
    func testATextAreaThatReachesTheTopOfItsWindowHasNoTitleStripPlace() {
        let window = CGRect(x: 100, y: 200, width: 1000, height: 600)
        let scene = OverlayScene(field: window, window: window, screen: screen)
        XCTAssertTrue(OverlayPlacement.candidates(size: badge, scene: scene).isEmpty)
        XCTAssertNil(OverlayPlacement.badge(size: badge, scene: scene, underlinesShown: true) { _, _ in .free })
        XCTAssertNil(OverlayPlacement.badge(size: badge, scene: scene, underlinesShown: false) { _, _ in .free })

        // The field reaches ten points into the strip: the place was lifted onto its top edge
        // and out of the window. Now it is no place.
        let into = CGRect(x: 100, y: 200, width: 1000, height: 582)
        let lifted = OverlayScene(field: into, window: window, screen: screen)
        for place in OverlayPlacement.candidates(size: badge, scene: lifted) {
            XCTAssertFalse(place.frame.intersects(into), "\(place)")
            XCTAssertTrue(window.contains(place.frame), "\(place)")
        }
    }

    /// Stands on: the room a title-strip place keeps from the field. Under a plain title bar of
    /// 28 points a badge of 26 has two points left; the first version left one, and its shadow
    /// lay five points deep on the document. With a higher bar the usual six are kept.
    func testInTheTitleStripTheBadgeKeepsWhatRoomTheBarHas() throws {
        let window = CGRect(x: 100, y: 200, width: 1000, height: 600)
        for bar in [CGFloat(28), 30, 32, 34, 40, 52, 90] {
            let field = CGRect(x: 100, y: 200, width: 1000, height: 600 - bar)
            let scene = OverlayScene(field: field, window: window, screen: screen)
            let place = try XCTUnwrap(
                OverlayPlacement.candidates(size: badge, scene: scene).first { $0.place == .titleStrip },
                "bar of \(bar)"
            )
            let room = place.frame.minY - field.maxY
            XCTAssertGreaterThanOrEqual(room, min(OverlayPieces.badgeShadowRoom, bar - badge.height), "bar of \(bar)")
            XCTAssertTrue(window.contains(place.frame), "bar of \(bar): out of the window: \(place)")
            XCTAssertGreaterThanOrEqual(place.frame.minY, window.maxY - 28, "bar of \(bar): still in the title bar")
        }
    }

    // MARK: - The pieces and each other

    /// Stands on: `keepOff`. Found on a real window: the badge above the right end of a
    /// one-line box, and a message and the card of a word both over it. The app in front knows
    /// nothing of WriteRight's own pieces, so they are told about each other.
    func testAMessageAndTheCardKeepOffTheBadge() throws {
        let window = CGRect(x: 180, y: 140, width: 1080, height: 760)
        let field = CGRect(x: 456, y: 196, width: 788, height: 38)
        let word = CGRect(x: 1150, y: 206, width: 44, height: 18)
        let scene = OverlayScene(field: field, flagged: [word], window: window, screen: screen)
        let free: (CGRect, Scrutiny) -> Occupancy = { _, _ in .free }

        let badgePlace = try XCTUnwrap(OverlayPlacement.badge(size: badge, scene: scene, underlinesShown: true, occupancy: free))
        XCTAssertEqual(badgePlace.frame, CGRect(x: 1192, y: 240, width: 52, height: 26))

        // Without being told, both land on it.
        let blindMessage = try XCTUnwrap(OverlayPlacement.toast(size: message, scene: scene, occupancy: free))
        XCTAssertTrue(blindMessage.frame.intersects(badgePlace.frame))
        let cardSize = CGSize(width: 398, height: 124)
        let blindCard = try XCTUnwrap(OverlayPlacement.card(size: cardSize, trigger: word, scene: scene, occupancy: free))
        XCTAssertTrue(blindCard.frame.intersects(badgePlace.frame))

        let toast = try XCTUnwrap(OverlayPlacement.toast(size: message, scene: scene, keepOff: [badgePlace.frame], occupancy: free))
        XCTAssertFalse(toast.frame.intersects(badgePlace.frame), "message over the badge: \(toast)")
        XCTAssertFalse(toast.frame.intersects(field))
        XCTAssertEqual(toast.place, .above, "one step along the edge, not somewhere else")

        let card = try XCTUnwrap(OverlayPlacement.card(size: cardSize, trigger: word, scene: scene, keepOff: [badgePlace.frame], occupancy: free))
        XCTAssertFalse(card.frame.intersects(badgePlace.frame), "card over the badge: \(card)")
        XCTAssertFalse(card.frame.intersects(field))
        XCTAssertEqual(card.place, .above)
        XCTAssertEqual(card.frame.minY, badgePlace.frame.maxY + 8, "past the badge")

        // And the badge, placed while a message is up, keeps off the message.
        let later = try XCTUnwrap(OverlayPlacement.badge(size: badge, scene: scene, underlinesShown: true, keepOff: [blindMessage.frame], occupancy: free))
        XCTAssertFalse(later.frame.intersects(blindMessage.frame), "badge under the message: \(later)")

        // Opened from the badge, the card treats the badge as its trigger, not as an obstacle.
        let fromBadge = try XCTUnwrap(OverlayPlacement.card(size: cardSize, trigger: badgePlace.frame, scene: scene, keepOff: [badgePlace.frame], occupancy: free))
        XCTAssertEqual(fromBadge.frame.minY, badgePlace.frame.maxY + 8)
    }

    /// Stands on: `besideTheTrigger`. A display with room neither above nor below the flagged
    /// line (a tall card on a low display): the first version gave no place at all, and the app
    /// then pushed the card onto the word.
    func testWithNoRoomAboveOrBelowTheLineTheCardGoesBesideTheWord() throws {
        let display = CGRect(x: 0, y: 0, width: 1280, height: 720)
        let word = CGRect(x: 600, y: 350, width: 60, height: 18)
        let scene = OverlayScene(field: display, flagged: [word], window: display, screen: display)
        let tall = CGSize(width: 398, height: 360)
        let card = try XCTUnwrap(OverlayPlacement.card(size: tall, trigger: word, scene: scene) { _, _ in .free })
        XCTAssertFalse(card.frame.intersects(word), "the card covers its word: \(card)")
        XCTAssertTrue(display.contains(card.frame))
        XCTAssertEqual(card.frame.minX, word.maxX + 8)

        // At the right edge of the display it goes to the left of the word.
        let atTheEdge = CGRect(x: 1180, y: 350, width: 60, height: 18)
        let left = try XCTUnwrap(OverlayPlacement.card(size: tall, trigger: atTheEdge, scene: scene) { _, _ in .free })
        XCTAssertFalse(left.frame.intersects(atTheEdge))
        XCTAssertEqual(left.frame.maxX, atTheEdge.minX - 8)
        // Nil only when the display is smaller than the card.
        XCTAssertNil(OverlayPlacement.card(size: CGSize(width: 398, height: 800), trigger: word, scene: scene) { _, _ in .free })
    }

    // MARK: - Smaller things no test held

    /// Stands on: `levelWithLine` taking the flagged line before the caret's.
    func testBesideTheFieldTheBadgeIsLevelWithTheFlaggedLineNotTheCaret() throws {
        let window = CGRect(x: 860, y: 110, width: 600, height: 800)
        let field = CGRect(x: 1172, y: 150, width: 276, height: 140)
        let flagged = CGRect(x: 1200, y: 250, width: 40, height: 18)
        let caret = CGRect(x: 1190, y: 160, width: 1, height: 18)
        let scene = OverlayScene(field: field, flagged: [flagged], caret: caret, window: window, screen: screen)
        let result = try XCTUnwrap(OverlayPlacement.badge(size: badge, scene: scene, underlinesShown: true) { frame, _ in
            // Above and below the box are taken; left of it is free.
            frame.maxX <= field.minX ? .free : .content
        })
        XCTAssertEqual(result.place, .left)
        XCTAssertEqual(result.frame.midY, flagged.midY, accuracy: 0.5)
    }

    /// Stands on: the measures each piece is placed with (`Metrics.badge`, `.message`, `.card`)
    /// being the width of its own shadow margin. The app passes no measure of its own.
    func testEachPieceKeepsItsShadowOffTheField() throws {
        let window = CGRect(x: 180, y: 140, width: 1080, height: 760)
        let field = CGRect(x: 456, y: 196, width: 788, height: 38)
        let word = CGRect(x: 520, y: 206, width: 44, height: 18)
        let scene = OverlayScene(field: field, flagged: [word], window: window, screen: screen)
        let free: (CGRect, Scrutiny) -> Occupancy = { _, _ in .free }

        let badgePlace = try XCTUnwrap(OverlayPlacement.badge(size: badge, scene: scene, underlinesShown: true, occupancy: free))
        let toast = try XCTUnwrap(OverlayPlacement.toast(size: message, scene: scene, occupancy: free))
        let card = try XCTUnwrap(OverlayPlacement.card(size: CGSize(width: 398, height: 124), trigger: word, scene: scene, occupancy: free))
        let pieces: [(String, CGRect, CGFloat)] = [
            ("badge", badgePlace.frame, OverlayPieces.badgeShadowRoom),
            ("message", toast.frame, OverlayPieces.messageShadowRoom),
            ("card", card.frame, OverlayPieces.cardShadowRoom),
        ]
        for (name, frame, shadow) in pieces {
            XCTAssertGreaterThanOrEqual(shadow, 6, name)
            XCTAssertFalse(frame.insetBy(dx: -shadow, dy: -shadow).intersects(field), "the shadow of the \(name) lies on the field")
            XCTAssertEqual(OverlayPlacement.distance(frame, field), shadow, accuracy: 0.01, name)
        }
    }

    /// Stands on: `UnderlineGeometry.drawable(within:)`. The words are measured when the check
    /// answers; the field is looked at again when the signs are placed. A word that is no
    /// longer in the part of the field that can be seen gets no underline.
    func testAWordThatIsNoLongerInTheVisibleFieldIsNotUnderlined() {
        let caret = CGRect(x: 300, y: 500, width: 1, height: 18)
        let field = CGRect(x: 280, y: 480, width: 600, height: 60)
        let inside = CGRect(x: 320, y: 500, width: 46, height: 18)
        let scrolledOut = CGRect(x: 320, y: 420, width: 46, height: 18)
        let kept = UnderlineGeometry.drawable(spans: [inside, scrolledOut], sentence: [], caret: caret, within: field)
        XCTAssertEqual(kept.spans, [inside])
        // Without a known field nothing is left out on that account.
        XCTAssertEqual(UnderlineGeometry.drawable(spans: [inside, scrolledOut], sentence: [], caret: caret).spans, [inside, scrolledOut])
    }

    /// Found with an app that had no window open: nothing is known, the badge takes the lower
    /// right corner of the display, and a message took the same corner, on top of it.
    func testWithNothingKnownAboutTheWindowAMessageKeepsOffTheBadge() {
        let scene = OverlayScene(field: nil, flagged: [], caret: nil, window: nil,
                                 screen: CGRect(x: 0, y: 53, width: 1512, height: 896))
        let taken: (CGRect, Scrutiny) -> Occupancy = { _, _ in .content }
        guard let badge = OverlayPlacement.badge(size: CGSize(width: 51, height: 26), scene: scene,
                                                 underlinesShown: false, occupancy: taken)
        else { return XCTFail("the only sign has to be shown") }
        XCTAssertEqual(badge.place, .screenCorner)

        let message = OverlayPlacement.toast(size: CGSize(width: 210, height: 32), scene: scene,
                                             keepOff: [badge.frame], occupancy: taken)
        XCTAssertEqual(message?.place, .screenCorner)
        XCTAssertFalse(message?.frame.intersects(badge.frame) ?? true)
        XCTAssertTrue(scene.screen.contains(message?.frame ?? .zero))
    }
}
