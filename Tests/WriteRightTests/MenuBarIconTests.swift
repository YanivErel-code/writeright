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

    /// The state is told by shape alone, so the three pictures must differ by far more than a few
    /// soft pixels.
    func testTheThreeStatesAreDifferentPictures() {
        for scale in [1, 2] {
            let pictures = MenuBarIcon.State.allCases.map { coverage($0, scale: scale) }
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
    /// grid and it turns into a grey smear twice as wide.
    func testStemOfTheCursorLiesOnWholePixels() {
        for (scale, stem) in [(1, 1), (2, 3)] {
            for state in MenuBarIcon.State.allCases {
                let picture = coverage(state, scale: scale)
                let row = picture[picture.count / 2]
                guard let right = row.lastIndex(where: { $0 > 0 }) else {
                    XCTFail("\(state) \(scale)x: no cursor in the middle row")
                    continue
                }
                let solid = Array(row[(right - stem + 1)...right])
                XCTAssertEqual(solid, Array(repeating: 255, count: stem), "\(state) \(scale)x: \(row)")
                XCTAssertEqual(row[right - stem], 0, "\(state) \(scale)x: \(row)")
            }
        }
    }

    /// The cursor is what the three pictures share. It must not move or change when the state
    /// does, or the picture would seem to jump in the menu bar.
    func testCursorIsTheSameInEveryState() {
        for scale in [1, 2] {
            let pictures = MenuBarIcon.State.allCases.map { coverage($0, scale: scale) }
            // the columns of the cursor: from the far end of its left flares to the right edge
            let top = pictures[0][scale]
            guard let first = top.firstIndex(where: { $0 > 0 }) else {
                XCTFail("\(scale)x: no flare in the top row of the cursor")
                continue
            }
            for picture in pictures.dropFirst() {
                for y in 0..<picture.count {
                    XCTAssertEqual(Array(picture[y][first...]), Array(pictures[0][y][first...]), "\(scale)x, row \(y)")
                }
            }
        }
    }
}
