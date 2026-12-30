import XCTest
@testable import WriteRightCore

/// The suggestion card now sits outside the text field, so the pointer has a way to go from the
/// flagged word to the card. On that way the card must stay open; beside it, it must close.
///
/// Up to 1.3.0 `HoverGeometry.contains` gave up when the card was more than 36 points from the
/// word. The tests marked "fails with the old corridor" fail with that code and pass with the one
/// that spans the word and the card whatever lies between them. The others say where the card
/// still has to close; they fail when the new corridor is made a plain band as wide as the card.
final class HoverCorridorTests: XCTestCase {
    /// A chat box of five lines, 96 points high. The flagged word is on its bottom line, the card
    /// above the box: 86 points of text lines between the word and the card.
    private let word = CGRect(x: 300, y: 104, width: 44, height: 16)
    private let cardAbove = CGRect(x: 294, y: 206, width: 400, height: 130)

    /// Fails with the old corridor.
    func testThePointerCanTravelFromTheWordUpToACardAboveTheField() {
        // Straight up from the word, at a quarter, half and three quarters of the way.
        for y in stride(from: CGFloat(125), through: 200, by: 25) {
            XCTAssertTrue(
                HoverGeometry.contains(mouse: CGPoint(x: 322, y: y), triggerRect: word, cardFrame: cardAbove),
                "the card closed with the pointer at y \(y), on its way to the card"
            )
        }
    }

    /// Fails with the old corridor.
    func testTheWayWidensTowardsTheCard() {
        // Near the card the pointer may be far to the right of the word, heading for a button.
        XCTAssertTrue(HoverGeometry.contains(mouse: CGPoint(x: 500, y: 180), triggerRect: word, cardFrame: cardAbove))
        // At the height of the word the same x is nowhere near the way.
        XCTAssertFalse(HoverGeometry.contains(mouse: CGPoint(x: 560, y: 112), triggerRect: word, cardFrame: cardAbove))
    }

    func testLeavingTheWaySidewaysClosesTheCard() {
        // Left of the word, level with it and a little higher: the pointer went elsewhere.
        XCTAssertFalse(HoverGeometry.contains(mouse: CGPoint(x: 200, y: 112), triggerRect: word, cardFrame: cardAbove))
        XCTAssertFalse(HoverGeometry.contains(mouse: CGPoint(x: 230, y: 150), triggerRect: word, cardFrame: cardAbove))
        // Below the word: away from the card.
        XCTAssertFalse(HoverGeometry.contains(mouse: CGPoint(x: 322, y: 60), triggerRect: word, cardFrame: cardAbove))
        // Above the card.
        XCTAssertFalse(HoverGeometry.contains(mouse: CGPoint(x: 322, y: 380), triggerRect: word, cardFrame: cardAbove))
    }

    /// Fails with the old corridor.
    func testACardBesideTheFieldIsReachedToo() {
        // The field fills the height of the display; the card went to the right of it.
        let cardRight = CGRect(x: 900, y: 40, width: 400, height: 130)
        XCTAssertTrue(HoverGeometry.contains(mouse: CGPoint(x: 600, y: 108), triggerRect: word, cardFrame: cardRight))
        XCTAssertTrue(HoverGeometry.contains(mouse: CGPoint(x: 880, y: 60), triggerRect: word, cardFrame: cardRight))
        XCTAssertFalse(HoverGeometry.contains(mouse: CGPoint(x: 600, y: 260), triggerRect: word, cardFrame: cardRight))
    }

    /// Fails with the old corridor.
    func testACardBelowTheFieldIsReachedToo() {
        let topWord = CGRect(x: 300, y: 184, width: 44, height: 16)
        let cardBelow = CGRect(x: 294, y: -40, width: 400, height: 130)
        XCTAssertTrue(HoverGeometry.contains(mouse: CGPoint(x: 322, y: 140), triggerRect: topWord, cardFrame: cardBelow))
        XCTAssertFalse(HoverGeometry.contains(mouse: CGPoint(x: 322, y: 240), triggerRect: topWord, cardFrame: cardBelow))
    }

    func testWithoutACardOnlyTheWordCounts() {
        XCTAssertTrue(HoverGeometry.contains(mouse: CGPoint(x: 310, y: 110), triggerRect: word, cardFrame: nil))
        XCTAssertFalse(HoverGeometry.contains(mouse: CGPoint(x: 322, y: 150), triggerRect: word, cardFrame: nil))
        XCTAssertFalse(HoverGeometry.contains(mouse: CGPoint(x: 322, y: 150), triggerRect: nil, cardFrame: nil))
    }
}
