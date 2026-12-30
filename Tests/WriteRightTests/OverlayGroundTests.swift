import XCTest
@testable import WriteRightCore

/// What counts as free ground for a badge, and how long the looking may take.
final class OverlayGroundTests: XCTestCase {
    /// Stands on: `groundRoles`. A role missing there makes every window look full; a control
    /// listed there gets the badge on top of it.
    func testWindowGroundIsFreeAndControlsAreNot() {
        for role in ["AXWindow", "AXGroup", "AXScrollArea", "AXSplitGroup", "AXToolbar", "AXWebArea", "AXList", "AXRow"] {
            XCTAssertEqual(OverlayGround.occupancy(role: role, insideField: false), .free, role)
        }
        for role in ["AXButton", "AXStaticText", "AXLink", "AXImage", "AXMenuItem", "AXRadioButton", "AXPopUpButton",
                     "AXCheckBox", "AXSlider", "AXScrollBar", "AXMenuButton", "AXHeading", "AXUnknown", "SomethingNew"] {
            XCTAssertEqual(OverlayGround.occupancy(role: role, insideField: false), .content, role)
        }
    }

    /// Stands on: `editableRoles`. Another text field is never covered, not even when one sign
    /// has to be shown.
    func testOtherTextFieldsCountAsText() {
        for role in ["AXTextField", "AXTextArea", "AXComboBox"] {
            XCTAssertEqual(OverlayGround.occupancy(role: role, insideField: false), .text, role)
        }
    }

    /// Stands on: the `insideField` branch. In a web-based chat box the words, links and emoji
    /// are elements of their own inside the field.
    func testInsideTheFieldEverythingButGroundIsItsText() {
        XCTAssertEqual(OverlayGround.occupancy(role: "AXStaticText", insideField: true), .text)
        XCTAssertEqual(OverlayGround.occupancy(role: "AXLink", insideField: true), .text)
        XCTAssertEqual(OverlayGround.occupancy(role: "AXImage", insideField: true), .text)
        XCTAssertEqual(OverlayGround.occupancy(role: "AXGroup", insideField: true), .free, "an empty paragraph")
    }

    /// Stands on: the `guard let role`. An app that does not answer has not said "free".
    func testNoAnswerIsNotFree() {
        XCTAssertEqual(OverlayGround.occupancy(role: nil, insideField: false), .content)
        XCTAssertEqual(OverlayGround.occupancy(role: nil, insideField: true), .text)
    }

    /// Stands on: `worst`.
    func testOnePointWithTextMakesThePlaceText() {
        XCTAssertEqual(OverlayGround.worst([.free, .free, .free]), .free)
        XCTAssertEqual(OverlayGround.worst([.free, .content, .free]), .content)
        XCTAssertEqual(OverlayGround.worst([.content, .text, .free]), .text)
        XCTAssertEqual(OverlayGround.worst([]), .free)
    }

    /// Stands on: `samplePoints`. The points lie inside the place and reach to two points from
    /// every edge and corner; the middle is asked first, then the corners.
    func testThePointsLookedAtReachToTheEdgesOfThePlace() {
        let frame = CGRect(x: -400, y: 200, width: 52, height: 26)
        let points = OverlayGround.samplePoints(in: frame)
        XCTAssertEqual(points.count, 9)
        XCTAssertEqual(Set(points.map { "\($0)" }).count, 9, "no point twice")
        XCTAssertEqual(points.first, CGPoint(x: frame.midX, y: frame.midY))
        XCTAssertEqual(
            Set(points[1...4].map { "\($0)" }),
            Set([CGPoint(x: -398, y: 202), CGPoint(x: -350, y: 202), CGPoint(x: -398, y: 224), CGPoint(x: -350, y: 224)].map { "\($0)" })
        )
        for point in points {
            XCTAssertTrue(frame.insetBy(dx: 1.5, dy: 1.5).contains(point), "\(point)")
        }
        // A small spot: its middle.
        XCTAssertEqual(OverlayGround.samplePoints(in: CGRect(x: 10, y: 10, width: 16, height: 10)), [CGPoint(x: 18, y: 15)])
    }

    /// Stands on: the spacing. A message is four times as wide as a badge: it gets more columns,
    /// so that nothing wider than 48 points fits between two of them, on any row.
    func testAWidePlaceIsLookedAtInMoreColumns() {
        for size in [CGSize(width: 210, height: 32), CGSize(width: 390, height: 118), CGSize(width: 52, height: 26)] {
            let frame = CGRect(origin: CGPoint(x: 300, y: 400), size: size)
            let points = OverlayGround.samplePoints(in: frame)
            XCTAssertEqual(points.first, CGPoint(x: frame.midX, y: frame.midY))
            // The grid, without the middle that is asked first.
            let xs = Set(points.dropFirst().map(\.x)).sorted()
            let ys = Set(points.dropFirst().map(\.y)).sorted()
            XCTAssertEqual(xs.first, frame.minX + 2)
            XCTAssertEqual(xs.last, frame.maxX - 2)
            XCTAssertEqual(ys.first, frame.minY + 2)
            XCTAssertEqual(ys.last, frame.maxY - 2)
            for (left, right) in zip(xs, xs.dropFirst()) {
                XCTAssertLessThanOrEqual(right - left, 48.001, "\(size)")
            }
            for (low, high) in zip(ys, ys.dropFirst()) {
                XCTAssertLessThanOrEqual(high - low, 48.001, "\(size)")
            }
            XCTAssertGreaterThanOrEqual(xs.count, 3)
            XCTAssertGreaterThanOrEqual(ys.count, 3)
            // Every row has every column; the middle is one of them or comes on top.
            let middleIsOnTheGrid = xs.contains(frame.midX) && ys.contains(frame.midY)
            XCTAssertEqual(points.count, xs.count * ys.count + (middleIsOnTheGrid ? 0 : 1), "\(size)")
            XCTAssertEqual(Set(points.map { "\($0)" }).count, points.count, "no point twice")
        }
        // A badge: 9 points. A message: 6 columns in 3 rows and its middle.
        XCTAssertEqual(OverlayGround.samplePoints(in: CGRect(x: 300, y: 400, width: 52, height: 26)).count, 9)
        XCTAssertEqual(OverlayGround.samplePoints(in: CGRect(x: 300, y: 400, width: 210, height: 32)).count, 19)
    }

    /// Stands on: `visiblePart`. A text view reports the frame of its whole document; measured
    /// on a real terminal window that was 1025 points for a window of 589.
    func testOnlyThePartOfADocumentInsideItsScrollViewCounts() {
        let document = CGRect(x: 431, y: 89, width: 965, height: 1025)
        let scrollView = CGRect(x: 431, y: 89, width: 965, height: 521)
        let window = CGRect(x: 431, y: 89, width: 965, height: 589)
        XCTAssertEqual(OverlayGround.visiblePart(of: document, clippedBy: [scrollView, window]), scrollView)
        // No scroll view known: the window still limits it.
        XCTAssertEqual(OverlayGround.visiblePart(of: document, clippedBy: [nil, window]), window)
        // A field that fits needs no clipping.
        let box = CGRect(x: 500, y: 120, width: 300, height: 30)
        XCTAssertEqual(OverlayGround.visiblePart(of: box, clippedBy: [nil, window]), box)
        // Scrolled out of sight altogether.
        let away = CGRect(x: 431, y: 2000, width: 965, height: 300)
        XCTAssertNil(OverlayGround.visiblePart(of: away, clippedBy: [scrollView, window]))
    }

    /// Stands on: `ProbeBudget`. The looking happens on the thread that also passes on every key,
    /// so it has an end whatever the other app does.
    func testTheBudgetRunsOutAndEveryQuestionIsShort() {
        let budget = ProbeBudget(startedAt: 1000)
        XCTAssertEqual(budget.limit, 0.040, accuracy: 0.0001)
        XCTAssertFalse(budget.isSpent(at: 1000))
        XCTAssertEqual(budget.callTimeout(at: 1000), 0.015, accuracy: 0.0001, "one question never gets the whole budget")
        XCTAssertFalse(budget.isSpent(at: 1000.030))
        XCTAssertEqual(budget.callTimeout(at: 1000.030), 0.010, accuracy: 0.0001, "no longer than what is left")
        XCTAssertEqual(budget.callTimeout(at: 1000.039), 0.003, accuracy: 0.0001, "but long enough for an app that answers at once")
        XCTAssertTrue(budget.isSpent(at: 1000.041))
        XCTAssertTrue(budget.isSpent(at: 1003))
        XCTAssertEqual(budget.remaining(at: 1003), 0)
    }
}
