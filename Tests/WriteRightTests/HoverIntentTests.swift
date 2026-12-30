import XCTest
@testable import WriteRightCore

/// When the suggestion card opens. Up to 1.3.0 it opened at once whenever a suggestion appeared
/// under the pointer, which is where the pointer lies after clicking into a text box and typing.
/// Each test names what it stands on in `HoverIntent`.
final class HoverIntentTests: XCTestCase {
    private let word = CGRect(x: 300, y: 500, width: 44, height: 18)
    private let badge = CGRect(x: 900, y: 540, width: 52, height: 26)
    private let onTheWord = CGPoint(x: 320, y: 508)

    /// "Ask again at this time". Times are sums of fractions of a second, so they are compared
    /// with a tolerance.
    private func assertWait(
        _ decision: HoverIntent.Decision,
        until expected: TimeInterval,
        _ message: String = "",
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        guard case .wait(let until) = decision else {
            XCTFail("expected a wait until \(expected), got \(decision). \(message)", file: file, line: line)
            return
        }
        XCTAssertEqual(until, expected, accuracy: 0.0001, message, file: file, line: line)
    }

    /// Stands on: `pointerRests` and the `travel` test. Without them a suggestion that appears
    /// under a pointer at rest opens its card.
    func testAPointerThatRestsOnTheWordOpensNothing() {
        var intent = HoverIntent()
        intent.pointerRests(at: onTheWord)
        // Time passes; nothing moves.
        XCTAssertEqual(intent.waitEnded(over: word, at: 5), .idle)
        XCTAssertEqual(intent.waitEnded(over: word, at: 60), .idle)
        // The hand on the mouse shifts it by a point or two.
        XCTAssertEqual(intent.pointerMoved(to: CGPoint(x: 321, y: 509), over: word, at: 61), .idle)
        XCTAssertEqual(intent.pointerMoved(to: CGPoint(x: 322, y: 506), over: word, at: 62), .idle)
        XCTAssertEqual(intent.waitEnded(over: word, at: 70), .idle)
    }

    /// Stands on: the dwell (`enteredAt + dwell`). Without it the card opens the moment the
    /// pointer crosses a word on its way elsewhere.
    func testMovingOntoTheWordAndStayingOpensTheCardAfterAMoment() {
        var intent = HoverIntent()
        intent.pointerRests(at: CGPoint(x: 100, y: 100))
        XCTAssertEqual(intent.pointerMoved(to: CGPoint(x: 200, y: 300), over: nil, at: 10.00), .idle)
        assertWait(intent.pointerMoved(to: onTheWord, over: word, at: 10.10), until: 10.30)
        // Still moving about on the word: the moment does not start again.
        assertWait(intent.pointerMoved(to: CGPoint(x: 325, y: 507), over: word, at: 10.20), until: 10.30)
        XCTAssertEqual(intent.waitEnded(over: word, at: 10.30), .open(word))
    }

    /// Stands on: the same, seen from the other side.
    func testCrossingTheWordWithoutStoppingOpensNothing() {
        var intent = HoverIntent()
        intent.pointerRests(at: CGPoint(x: 100, y: 100))
        assertWait(intent.pointerMoved(to: onTheWord, over: word, at: 10.00), until: 10.20)
        XCTAssertEqual(intent.pointerMoved(to: CGPoint(x: 420, y: 520), over: nil, at: 10.08), .idle)
        // The wait that was started ends: the pointer is long gone.
        XCTAssertEqual(intent.waitEnded(over: nil, at: 10.20), .idle)
        // Coming back starts a new moment.
        assertWait(intent.pointerMoved(to: onTheWord, over: word, at: 11.00), until: 11.20)
    }

    /// Stands on: a pointer that rested on the word counts once it really moves.
    func testAPointerThatRestedOnTheWordOpensTheCardOnceItReallyMoves() {
        var intent = HoverIntent()
        intent.pointerRests(at: onTheWord)
        assertWait(intent.pointerMoved(to: CGPoint(x: 326, y: 510), over: word, at: 20.0), until: 20.2)
        XCTAssertEqual(intent.waitEnded(over: word, at: 20.2), .open(word))
    }

    /// Stands on: `keyPressed` and `quietAfterKey`. Without them the card opens in the middle of
    /// typing when the pointer happens to be near.
    func testNoCardRightAfterAKeyPress() {
        var intent = HoverIntent()
        intent.pointerRests(at: CGPoint(x: 100, y: 100))
        intent.keyPressed(at: 30.00)
        assertWait(intent.pointerMoved(to: onTheWord, over: word, at: 30.05), until: 30.60)
        assertWait(intent.waitEnded(over: word, at: 30.30), until: 30.60, "the moment is over, the key is too recent")
        // Another key while waiting pushes it out again.
        intent.keyPressed(at: 30.50)
        assertWait(intent.waitEnded(over: word, at: 30.60), until: 31.10)
        XCTAssertEqual(intent.waitEnded(over: word, at: 31.10), .open(word))
    }

    /// Stands on: a key long ago does not matter.
    func testAKeyPressLongAgoDoesNotHoldTheCardBack() {
        var intent = HoverIntent()
        intent.keyPressed(at: 1)
        intent.pointerRests(at: CGPoint(x: 100, y: 100))
        assertWait(intent.pointerMoved(to: onTheWord, over: word, at: 40.0), until: 40.2)
        XCTAssertEqual(intent.waitEnded(over: word, at: 40.2), .open(word))
    }

    /// Stands on: the moment starting anew for another word or the badge (`target != newTarget`).
    func testGoingFromTheWordToTheBadgeStartsTheMomentAnew() {
        var intent = HoverIntent()
        intent.pointerRests(at: CGPoint(x: 100, y: 100))
        assertWait(intent.pointerMoved(to: onTheWord, over: word, at: 50.00), until: 50.20)
        assertWait(intent.pointerMoved(to: CGPoint(x: 920, y: 550), over: badge, at: 50.15), until: 50.35)
        assertWait(intent.waitEnded(over: badge, at: 50.20), until: 50.35)
        XCTAssertEqual(intent.waitEnded(over: badge, at: 50.35), .open(badge))
    }

    /// Stands on: `pointerRests` being called again when the card is closed with Escape.
    func testAfterClosingWithAKeyThePointerHasToMoveAgain() {
        var intent = HoverIntent()
        intent.pointerRests(at: CGPoint(x: 100, y: 100))
        _ = intent.pointerMoved(to: onTheWord, over: word, at: 60.0)
        XCTAssertEqual(intent.waitEnded(over: word, at: 60.2), .open(word))
        // Escape: the card closes, the pointer is still on the word.
        intent.keyPressed(at: 61.0)
        intent.pointerRests(at: onTheWord)
        XCTAssertEqual(intent.waitEnded(over: word, at: 63.0), .idle)
        XCTAssertEqual(intent.pointerMoved(to: CGPoint(x: 321, y: 508), over: word, at: 63.1), .idle)
        assertWait(intent.pointerMoved(to: CGPoint(x: 330, y: 512), over: word, at: 63.2), until: 63.4)
    }

    /// Stands on: with nothing said about a resting pointer (the Playground reports only real
    /// movements), the first movement counts.
    func testWithoutARestingPointEveryMovementCounts() {
        var intent = HoverIntent()
        assertWait(intent.pointerMoved(to: onTheWord, over: word, at: 70.0), until: 70.2)
    }
}

/// The signs step aside while somebody types. Option-Tab has to go on working across that gap.
final class TypingGapTests: XCTestCase {
    /// Stands on: `isOpen`. Without the gap Option-Tab, pressed right after the last character of
    /// a sentence, would go to the app in front as a Tab.
    func testTheNextChecksAnswerIsWaitedForAfterTheSignsSteppedAside() {
        var gap = TypingGap()
        XCTAssertFalse(gap.isOpen(at: 100))
        gap.signsSteppedAside(at: 100)
        XCTAssertTrue(gap.isOpen(at: 100))
        XCTAssertTrue(gap.isOpen(at: 103.9))
        XCTAssertFalse(gap.isOpen(at: 104.1), "no check takes that long")
    }

    /// Stands on: the time being measured from the last key. In the first version it ran from
    /// the first key that hid the signs, for 1.5 s: whoever typed on for two seconds and then
    /// pressed Option-Tab got a tab in the text.
    func testEveryFurtherKeyStartsTheWaitAnew() {
        var gap = TypingGap()
        gap.signsSteppedAside(at: 100)
        gap.signsSteppedAside(at: 102)
        gap.signsSteppedAside(at: 105.5)
        XCTAssertTrue(gap.isOpen(at: 106))
        XCTAssertTrue(gap.isOpen(at: 109.4))
        XCTAssertFalse(gap.isOpen(at: 109.6))
    }

    /// Stands on: `close`, called when the signs are back or the suggestion is gone.
    func testTheGapClosesWhenTheSignsAreBack() {
        var gap = TypingGap()
        gap.signsSteppedAside(at: 100)
        gap.close()
        XCTAssertFalse(gap.isOpen(at: 100.1))
        gap.signsSteppedAside(at: 200)
        XCTAssertTrue(gap.isOpen(at: 200.5))
    }
}

/// Which key presses take the badge and the underlines off the screen.
final class TypedKeyTests: XCTestCase {
    private func changes(_ keyCode: Int64, command: Bool = false, control: Bool = false, option: Bool = false, shift: Bool = false) -> Bool {
        TypedKey.changesText(keyCode: keyCode, command: command, control: control, option: option, shift: shift)
    }

    /// Stands on: the default of `changesText`. A key that is left out here leaves the badge
    /// standing while the text under or beside it changes.
    func testKeysThatWriteOrDeleteChangeTheText() {
        XCTAssertTrue(changes(0))                 // a
        XCTAssertTrue(changes(0, shift: true))    // A
        XCTAssertTrue(changes(18))                // 1
        XCTAssertTrue(changes(49))                // Space
        XCTAssertTrue(changes(47))                // .
        XCTAssertTrue(changes(36))                // Return
        XCTAssertTrue(changes(76))                // Enter
        XCTAssertTrue(changes(51))                // Delete
        XCTAssertTrue(changes(51, option: true))  // Option-Delete, a whole word
        XCTAssertTrue(changes(117))               // Forward Delete
        XCTAssertTrue(changes(14, option: true))  // Option-E, an accent in the making
        XCTAssertTrue(changes(49, shift: true))   // Shift-Space
    }

    /// Stands on: the exceptions. Option-Tab and Escape act on the suggestion that is shown:
    /// taking it off the screen first would leave them nothing to act on.
    func testKeysThatLeaveTheTextAloneDoNot() {
        XCTAssertFalse(changes(48, option: true))             // Option-Tab applies the suggestion
        XCTAssertFalse(changes(48))                           // Tab
        XCTAssertFalse(changes(53))                           // Escape closes the card
        XCTAssertFalse(changes(49, option: true, shift: true)) // Option-Shift-Space checks on demand
        for arrow: Int64 in [123, 124, 125, 126, 115, 116, 119, 121] {
            XCTAssertFalse(changes(arrow), "key \(arrow)")
        }
        XCTAssertFalse(changes(122))                          // F1
        XCTAssertFalse(changes(0, command: true))             // Command-A
        XCTAssertFalse(changes(9, command: true))             // Command-V: the handler hides everything itself
        XCTAssertFalse(changes(8, control: true))             // Control-C
    }

    /// Stands on: `scrolling`. Page Up, Page Down, Home and End move the text under the signs
    /// without a turn of the wheel: they count as scrolling. The arrows only move the caret.
    func testKeysThatScrollTheText() {
        func effect(_ keyCode: Int64, command: Bool = false, option: Bool = false) -> TypedKey.Effect {
            TypedKey.effect(keyCode: keyCode, command: command, control: false, option: option, shift: false)
        }
        for key: Int64 in [115, 116, 119, 121] {
            XCTAssertEqual(effect(key), .scrollsText, "key \(key)")
        }
        for key: Int64 in [123, 124, 125, 126, 53, 48, 122] {
            XCTAssertEqual(effect(key), .leavesText, "key \(key)")
        }
        XCTAssertEqual(effect(0), .changesText)
        XCTAssertEqual(effect(51), .changesText)                  // Delete
        XCTAssertEqual(effect(36), .changesText)                  // Return
        XCTAssertEqual(effect(116, command: true), .leavesText)   // a shortcut: the handler hides everything itself
        XCTAssertEqual(effect(48, option: true), .leavesText)     // Option-Tab
    }
}
