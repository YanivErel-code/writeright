import XCTest
@testable import WriteRightCore

/// The quiet time of a writer: which times count for it, how many, and what comes of them.
final class WritingRhythmTests: XCTestCase {
    /// Somebody writes words of three letters and lets this much time pass after each space.
    private func write(_ gaps: [TimeInterval], _ rhythm: inout WritingRhythm, from start: TimeInterval = 0) {
        var now = start
        for gap in gaps {
            for _ in 0..<3 { rhythm.keyPressed(isSpace: false, at: now); now += 0.1 }
            rhythm.keyPressed(isSpace: true, at: now)
            now += gap
        }
        rhythm.keyPressed(isSpace: false, at: now)
    }

    /// Fails without: the share, and reading between two of the times.
    func testAllButSixOfAHundredTimesAreShorter() {
        var rhythm = WritingRhythm()
        write((1...50).map { 0.20 + 0.001 * Double($0) }.shuffled(), &rhythm)
        XCTAssertEqual(rhythm.gaps.count, 50)
        XCTAssertEqual(rhythm.quietTime, 0.20 + 0.001 * 0.94 * 51, accuracy: 1e-6)
        // One long time out of fifty is none of the usual ones
        write([1.5], &rhythm, from: 100)
        XCTAssertLessThan(rhythm.quietTime, 0.26)
        write([1.5, 1.2, 1.4, 1.1], &rhythm, from: 200)
        XCTAssertGreaterThan(rhythm.quietTime, 0.26)
    }

    /// Fails without: `enough`.
    func testTheFirstWordsSayNothingYet() {
        var rhythm = WritingRhythm()
        XCTAssertEqual(rhythm.quietTime, 0.30)
        write(Array(repeating: 0.2, count: 19), &rhythm)
        XCTAssertEqual(rhythm.quietTime, 0.30)
        write([0.2], &rhythm, from: 100)
        XCTAssertEqual(rhythm.quietTime, 0.2, accuracy: 1e-6)
    }

    /// Fails without: both bounds.
    func testItStaysWithinItsBounds() {
        var quick = WritingRhythm(), slow = WritingRhythm()
        write(Array(repeating: 0.08, count: 30), &quick)
        write(Array(repeating: 0.9, count: 30), &slow)
        XCTAssertEqual(quick.quietTime, 0.17)
        XCTAssertEqual(slow.quietTime, 0.42)
    }

    /// Fails without: dropping the oldest.
    func testOnlyTheLastSixtyTimesCount() {
        var rhythm = WritingRhythm()
        write(Array(repeating: 0.4, count: 100), &rhythm)
        XCTAssertEqual(rhythm.gaps.count, 60)
        XCTAssertEqual(rhythm.quietTime, 0.4, accuracy: 1e-6)
        write(Array(repeating: 0.2, count: 60), &rhythm, from: 1000)
        XCTAssertEqual(rhythm.gaps.count, 60)
        XCTAssertEqual(rhythm.quietTime, 0.2, accuracy: 1e-6)
    }

    /// A program that types a text for somebody, with a thousandth of a second between its keys.
    ///
    /// Fails without: `fastestHand`.
    func testTheKeysOfAProgramAreNotThePersonsRhythm() {
        var rhythm = WritingRhythm()
        write(Array(repeating: 0.3, count: 40), &rhythm)
        for k in 0..<400 { rhythm.keyPressed(isSpace: k % 5 == 4, at: 100 + 0.001 * Double(k)) }
        XCTAssertEqual(rhythm.gaps.count, 40)
        XCTAssertEqual(rhythm.quietTime, 0.3, accuracy: 1e-6)
    }

    /// Fails without: the time of the event, and the ways out for one that has none.
    func testAKeyIsPressedWhenItsEventSays() {
        XCTAssertEqual(WritingRhythm.time(ofEvent: 99_750_000_000, now: 100), 99.75, accuracy: 1e-9)
        XCTAssertEqual(WritingRhythm.time(ofEvent: 100_000_000_000, now: 100), 100)
        for odd in [0, 89_000_000_000, 101_000_000_000, UInt64.max] { XCTAssertEqual(WritingRhythm.time(ofEvent: odd, now: 100), 100) }
        // Two keys that were handed over together, after something else had kept the app busy
        var rhythm = WritingRhythm()
        rhythm.keyPressed(isSpace: true, at: WritingRhythm.time(ofEvent: 99_500_000_000, now: 99.9))
        rhythm.keyPressed(isSpace: false, at: WritingRhythm.time(ofEvent: 99_700_000_000, now: 99.9))
        XCTAssertEqual(try XCTUnwrap(rhythm.gaps.first), 0.2, accuracy: 1e-9)
    }

    /// Fails without: each of the rules about what a time between two words is.
    func testWhatIsNoTimeBetweenTwoWords() {
        func gaps(_ keys: (inout WritingRhythm) -> Void) -> [TimeInterval] {
            var rhythm = WritingRhythm()
            keys(&rhythm)
            return rhythm.gaps
        }
        XCTAssertEqual(gaps { $0.keyPressed(isSpace: true, at: 10); $0.keyPressed(isSpace: false, at: 10.25) }, [0.25])
        XCTAssertEqual(gaps { $0.keyPressed(isSpace: false, at: 10); $0.keyPressed(isSpace: false, at: 10.25) }, [], "inside a word")
        XCTAssertEqual(gaps { $0.keyPressed(isSpace: true, at: 10); $0.keyPressed(isSpace: false, at: 12) }, [2])
        XCTAssertEqual(gaps { $0.keyPressed(isSpace: true, at: 10); $0.keyPressed(isSpace: false, at: 12.1) }, [], "a pause")
        XCTAssertEqual(gaps {
            $0.keyPressed(isSpace: true, at: 10)
            $0.interrupted()
            $0.keyPressed(isSpace: false, at: 10.25)
        }, [], "a click came in between")
        // The space bar held down
        XCTAssertEqual(gaps { for k in 0..<30 { $0.keyPressed(isSpace: true, at: 10 + 0.03125 * Double(k)) } }, [0.03125])
    }
}
