import XCTest
@testable import WriteRightCore

/// `KeystrokeBuffer.typingRun` tells whether a position in the buffer still means the same place
/// in the text. Learning a word from "typed again in the same place" rests on it.
final class TypingRunTests: XCTestCase {
    /// Fails without: nothing here raises `typingRun`, which is as it must be. Typing, Delete and
    /// a fix of the last word only change the end of the buffer.
    func testTypingDeletingAndAFixStayInOneRun() {
        var buffer = KeystrokeBuffer(appBundleId: "com.example.notes")
        let run = buffer.typingRun
        buffer.append("one tow")
        buffer.replaceTrailingWord(oldLength: 3, with: "two", delimiter: " ")
        buffer.handleBackspace()
        buffer.handleBackspace()
        buffer.append("o ")
        buffer.markCursorMoved()
        XCTAssertEqual(buffer.text, "one two ")
        XCTAssertEqual(buffer.typingRun, run)
    }

    /// Fails without: `typingRun &+= 1` in `reset`, `submitLine`, `invalidateLine`, `startFreshLine`.
    func testEveryWayOfLosingTrackStartsANewRun() {
        var buffer = KeystrokeBuffer(appBundleId: "com.apple.Terminal")
        var seen: Set<Int> = [buffer.typingRun]

        buffer.append("some words")
        buffer.reset(appBundleId: "com.apple.Terminal") // a click, a shortcut, another app
        XCTAssertTrue(seen.insert(buffer.typingRun).inserted, "reset")

        buffer.append("some words")
        buffer.submitLine() // Return
        XCTAssertTrue(seen.insert(buffer.typingRun).inserted, "submitLine")

        buffer.append("some words")
        buffer.invalidateLine() // an arrow key or Tab in a terminal
        XCTAssertTrue(seen.insert(buffer.typingRun).inserted, "invalidateLine")

        buffer.append("some words")
        buffer.startFreshLine() // Ctrl+C
        XCTAssertTrue(seen.insert(buffer.typingRun).inserted, "startFreshLine")
    }

    /// An accepted suggestion rewrites the sentence, and the key listener puts the new text into
    /// the buffer. Positions in the old text mean nothing in the new one.
    ///
    /// Fails without: `typingRun &+= 1` in `replaceText`.
    func testATextPutInFromOutsideStartsANewRun() {
        var buffer = KeystrokeBuffer(appBundleId: "com.example.notes")
        buffer.append("we move too bnext today")
        let run = buffer.typingRun
        buffer.replaceText(with: "We move to bnext today.")
        XCTAssertEqual(buffer.text, "We move to bnext today.")
        XCTAssertNotEqual(buffer.typingRun, run)
    }

    /// Fails without: `typingRun &+= 1` where `append` cuts a long buffer short. The cut moves
    /// every position in the buffer.
    func testTheCutOfALongBufferStartsANewRun() {
        var buffer = KeystrokeBuffer(appBundleId: "com.example.notes")
        let run = buffer.typingRun
        buffer.append(String(repeating: "word ", count: 240)) // 1200 characters: not cut yet
        XCTAssertEqual(buffer.typingRun, run)
        buffer.append("x")
        XCTAssertEqual(buffer.text.count, 800)
        XCTAssertNotEqual(buffer.typingRun, run)
    }
}
