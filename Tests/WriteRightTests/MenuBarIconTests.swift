import AppKit
import XCTest
@testable import WriteRightCore

/// The picture in the menu bar is drawn in code, off-screen. These tests look at its pixels.
final class MenuBarIconTests: XCTestCase {
    /// The coverage of every pixel, 0 to 255, rows from the top.
    private func coverage(_ state: MenuBarIcon.State, scale: Int) -> [[Int]] {
        let rep = MenuBarIcon.bitmap(for: state, scale: scale)
        return (0..<rep.pixelsHigh).map { y in
            (0..<rep.pixelsWide).map { x in
                Int(((rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) * 255).rounded())
            }
        }
    }

    /// macOS colours a template image for a light or a dark menu bar by itself, and takes the
    /// rendition that fits the screen. Without the Retina one the picture would be blurred there.
    func testImageIsATemplateWithARenditionForEachKindOfScreen() {
        for state in MenuBarIcon.State.allCases {
            let image = MenuBarIcon.image(for: state)
            XCTAssertTrue(image.isTemplate, "\(state)")
            XCTAssertEqual(image.size, NSSize(width: 19, height: 16), "\(state)")
            let pixelSizes = image.representations.map { [$0.pixelsWide, $0.pixelsHigh] }
            XCTAssertEqual(pixelSizes, [[19, 16], [38, 32]], "\(state)")
            for rep in image.representations {
                XCTAssertEqual(rep.size, image.size, "\(state)")
            }
        }
    }

    /// The state is told by shape and strength, never by colour, so the three pictures must differ
    /// by far more than a few soft pixels. Those that are not working differ in their badge. (A missing
    /// permission and a missing model have the same one.)
    func testTheThreePicturesAreDifferent() {
        for scale in [1, 2] {
            XCTAssertEqual(coverage(.needsModel, scale: scale), coverage(.needsPermission, scale: scale))
            let pictures = [MenuBarIcon.State.active, .needsPermission, .paused].map { coverage($0, scale: scale) }
            for a in 0..<pictures.count {
                for b in (a + 1)..<pictures.count {
                    var changed = 0
                    for y in 0..<pictures[a].count {
                        for x in 0..<pictures[a][y].count where abs(pictures[a][y][x] - pictures[b][y][x]) > 128 {
                            changed += 1
                        }
                    }
                    XCTAssertGreaterThan(changed, 20 * scale * scale, "states \(a) and \(b) at \(scale)x")
                }
            }
        }
    }

    /// A shape that reaches the edge of the image would be cut off there.
    func testNothingIsCutOffAtTheEdge() {
        for scale in [1, 2] {
            for state in MenuBarIcon.State.allCases {
                let picture = coverage(state, scale: scale)
                let height = picture.count, width = picture[0].count
                for x in 0..<width {
                    XCTAssertEqual(picture[0][x], 0, "\(state) \(scale)x: top row, column \(x)")
                    XCTAssertEqual(picture[height - 1][x], 0, "\(state) \(scale)x: bottom row, column \(x)")
                }
                for y in 0..<height {
                    XCTAssertEqual(picture[y][0], 0, "\(state) \(scale)x: left column, row \(y)")
                    XCTAssertEqual(picture[y][width - 1], 0, "\(state) \(scale)x: right column, row \(y)")
                }
                XCTAssertTrue(picture.contains { $0.contains(255) }, "\(state) \(scale)x: nothing was drawn")
            }
        }
    }

    /// The stem of the cursor is one pixel wide, three on a Retina screen. Half a pixel off the
    /// grid and it turns into a grey smear twice as wide. Looked at four points from the top, where
    /// the stem stands in every state.
    func testStemOfTheCursorLiesOnWholePixels() {
        for (scale, stem) in [(1, 1), (2, 3)] {
            for state in MenuBarIcon.State.allCases {
                let strength = state == .active ? 255 : faint
                let picture = coverage(state, scale: scale)
                let row = picture[4 * scale]
                guard let right = row.lastIndex(where: { $0 > 0 }) else {
                    XCTFail("\(state) \(scale)x: no cursor four points from the top")
                    continue
                }
                let solid = Array(row[(right - stem + 1)...right])
                XCTAssertEqual(solid, Array(repeating: strength, count: stem), "\(state) \(scale)x: \(row)")
                XCTAssertEqual(row[right - stem], 0, "\(state) \(scale)x: \(row)")
            }
        }
    }

    /// 255 times the strength of the faint mark.
    private var faint: Int { Int((MenuBarIcon.faintMark * 255).rounded()) }

    /// True for a pixel that belongs to the corner of the badge or to the room cleared around it.
    private func isNearBadge(x: Int, y: Int, scale: Int) -> Bool {
        let box = Mark.badgeBox
        let reach = Mark.badgeMargin + 1            // the triangle is a point wider than the square
        return CGFloat(x + 1) > (box.minX - reach - 1) * CGFloat(scale) && CGFloat(y + 1) > (box.minY - reach) * CGFloat(scale)
    }

    /// The mark is what the three pictures share. Away from the badge it is the same shape in
    /// every state, only fainter while WriteRight is not working: it must not move or change, or
    /// the picture would seem to jump in the menu bar.
    func testTheMarkIsTheSameInEveryStateOnlyFainter() {
        for scale in [1, 2] {
            let active = coverage(.active, scale: scale)
            for state in [MenuBarIcon.State.needsPermission, .paused] {
                let picture = coverage(state, scale: scale)
                var compared = 0
                for y in 0..<picture.count {
                    for x in 0..<picture[y].count where !isNearBadge(x: x, y: y, scale: scale) {
                        let expected = Double(active[y][x]) * Double(MenuBarIcon.faintMark)
                        XCTAssertEqual(Double(picture[y][x]), expected, accuracy: 1.5, "\(state) \(scale)x at \(x), \(y)")
                        if active[y][x] == 255 { compared += 1 }
                    }
                }
                // most of the check and the top of the cursor lie outside the corner of the badge
                XCTAssertGreaterThan(compared, 12 * scale * scale, "\(state) \(scale)x")
            }
        }
    }

    /// The badge says why WriteRight is not working. It stands at full strength in the lower
    /// right corner, with clear pixels between it and the faint mark. Nothing else in such a
    /// picture is at full strength.
    func testTheBadgeIsStrongAndStandsClearOfTheMark() {
        for scale in [1, 2] {
            for state in [MenuBarIcon.State.needsPermission, .paused] {
                let picture = coverage(state, scale: scale)
                let box = Mark.badgeBox
                var strong = 0
                for y in 0..<picture.count {
                    for x in 0..<picture[y].count where picture[y][x] == 255 {
                        strong += 1
                        // every full-strength pixel belongs to the badge
                        XCTAssertGreaterThanOrEqual(CGFloat(x + 1), (box.minX - 1) * CGFloat(scale), "\(state) \(scale)x at \(x), \(y)")
                        XCTAssertGreaterThanOrEqual(CGFloat(y + 1), (box.minY - 1) * CGFloat(scale), "\(state) \(scale)x at \(x), \(y)")
                    }
                }
                XCTAssertGreaterThan(strong, 20 * scale * scale, "\(state) \(scale)x: the badge")

                // the row just above the badge's square is empty over the columns of the cursor
                let above = picture[Int(box.minY) * scale - 1]
                let cursorColumns = above[(Int(box.midX) * scale)...]
                XCTAssertEqual(Array(cursorColumns), Array(repeating: 0, count: cursorColumns.count), "\(state) \(scale)x: \(above)")
            }
        }
    }

    /// A Lite copy that had a model of an earlier version checks no sentence any more after an automatic update, and that one opens no window.
    ///
    /// Fails without: `.noModel` in `MenuBarIcon.state`, and the app asking it.
    func testAMissingModelIsSeenInTheMenuBar() throws {
        func state(_ model: LlamaServerState, isEnabled: Bool = true, granted: Bool = true) -> MenuBarIcon.State {
            MenuBarIcon.state(isEnabled: isEnabled, accessibilityGranted: granted, model: model)
        }
        XCTAssertEqual(state(.noModel(problem: nil)), .needsModel)
        XCTAssertEqual(state(.failed("")), .needsModel)
        for model in [LlamaServerState.ready(modelName: ""), .starting, .preparing, .stopped, .downloading(progress: 0, detail: "")] {
            XCTAssertEqual(state(model), .active, "\(model)")
        }
        XCTAssertEqual(state(.noModel(problem: nil), granted: false), .needsPermission)
        XCTAssertEqual(state(.noModel(problem: nil), isEnabled: false, granted: false), .paused)
        let app = try RepositoryFiles.code(of: "Sources/WriteRight/WriteRightApp.swift")
        XCTAssertTrue(app.contains("MenuBarIcon.state("))
    }

    /// Without colour, a person who cannot see the picture needs the state in words.
    func testEveryStateIsSpokenByName() {
        XCTAssertEqual(MenuBarIcon.spokenDescription(for: .active), "WriteRight, active")
        XCTAssertEqual(MenuBarIcon.spokenDescription(for: .needsPermission), "WriteRight, needs permission")
        XCTAssertEqual(MenuBarIcon.spokenDescription(for: .needsModel), "WriteRight, language model not running")
        XCTAssertEqual(MenuBarIcon.spokenDescription(for: .paused), "WriteRight, paused")
        for state in MenuBarIcon.State.allCases {
            XCTAssertEqual(MenuBarIcon.image(for: state).accessibilityDescription, MenuBarIcon.spokenDescription(for: state))
        }
    }
}
