import XCTest
@testable import WriteRightCore

/// Where the line that is typed in a terminal stands: which letters on screen it is, and where they are. All screens here are
/// made up.
final class TypedLineTests: XCTestCase {
    private func assertSame(_ found: [CGRect]?, _ wanted: [CGRect], file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(found?.map { "\($0)" }, wanted.map { "\($0)" }, file: file, line: line)
    }

    // MARK: - Finding it

    func testAWordOfALineBehindAPromptIsFoundWhereItStands() throws {
        let screen = MadeUpTerminal(["last login today", "", "me@mac ~ % i will see you than my friend "], cursorBehind: "friend ")
        let place = try XCTUnwrap(screen.place(of: "i will see you than my friend", flagging: ["than"]))
        assertSame(place.flagged, [screen.frame(of: "than", inRow: 2)])
        assertSame(place.rows, [screen.frame(of: "i will see you than my friend", inRow: 2)])
    }

    /// The terminal breaks a long line by itself, in the middle of a word, and has no line break in its text there.
    /// Fails without: looking for the end of each row. One question about the whole word would give both rows in full width.
    func testALineTheTerminalBrokeGivesAPieceForEachRow() throws {
        let screen = MadeUpTerminal(["% please tell him that i have recei", "ved teh letter"], columns: 35, cursorBehind: "letter")
        screen.runsOn = [0]
        screen.putCursor(behind: "letter")
        let place = try XCTUnwrap(screen.place(of: "please tell him that i have received teh letter", flagging: ["received", "teh"]))
        assertSame(place.flagged, [
            screen.frame(of: "recei", inRow: 0), screen.frame(of: "ved", inRow: 1), screen.frame(of: "teh", inRow: 1),
        ])
        XCTAssertEqual(place.rows.count, 2)
    }

    /// Programs with an input box of their own break the line between two words, leave the space out and begin the next row with
    /// an indentation. Fails without: `nextRow`.
    func testALineAProgramBrokeBetweenTwoWords() throws {
        let rule = String(repeating: "─", count: 40)
        let screen = MadeUpTerminal(
            ["⏺ Done.", "", rule, "❯\u{A0}can you look at the settings and", "  tell me why they is not saved", rule, "  ready"],
            columns: 40, cursorBehind: "saved"
        )
        let typed = "can you look at the settings and tell me why they is not saved"
        let place = try XCTUnwrap(screen.place(of: typed, flagging: ["is"]))
        assertSame(place.flagged, [screen.frame(of: "is", inRow: 4)])
        assertSame(place.rows, [
            screen.frame(of: "can you look at the settings and", inRow: 3), screen.frame(of: "tell me why they is not saved", inRow: 4),
        ])
        // Two flagged words on either side of the break are two underlines with nothing between them.
        assertSame(screen.place(of: typed, flagging: ["and tell"])?.flagged, [screen.frame(of: "and", inRow: 3), screen.frame(of: "tell", inRow: 4)])
    }

    /// Fails without: `skippingABorder`.
    func testALineInABoxWithBorders() throws {
        let screen = MadeUpTerminal([
            "╭────────────────────────────╮",
            "│ > we was going to the shop │",
            "│   and than home            │",
            "╰────────────────────────────╯",
        ], columns: 30)
        let place = try XCTUnwrap(screen.place(of: "we was going to the shop and than home", flagging: ["was", "than"]))
        assertSame(place.flagged, [screen.frame(of: "was", inRow: 1), screen.frame(of: "than", inRow: 2)])
    }

    /// A letter can take two cells, and an emoji is two or more units in the text.
    func testWideLettersInFrontOfTheWord() throws {
        let typed = "謝謝 🎉 this are good 👍🏽 news"
        let screen = MadeUpTerminal(["% " + typed], cursorBehind: "news")
        let place = try XCTUnwrap(screen.place(of: typed, flagging: ["are", "news"]))
        assertSame(place.flagged, [screen.frame(of: "are", inRow: 0), screen.frame(of: "news", inRow: 0)])
        let cellsBefore = 15 // the prompt 2, two Chinese letters 4, the emoji 2, "this" 4, three spaces
        XCTAssertEqual(place.flagged[0].minX, screen.content.minX + CGFloat(cellsBefore) * 7)
    }

    // MARK: - Certain, or not at all

    /// Fails without: the cursor deciding between two equal lines.
    func testOfTwoEqualLinesTheOneAtTheCursorCounts() throws {
        let screen = MadeUpTerminal(["❯ they was here today", "⏺ Who?", "❯ they was here today"])
        XCTAssertNil(screen.place(of: "they was here today", flagging: ["was"]), "nothing says which of the two it is")

        screen.putCursor(behind: "they was here today")
        assertSame(screen.place(of: "they was here today", flagging: ["was"])?.flagged, [screen.frame(of: "was", inRow: 2)])
        // Behind the first one instead, as in an editor.
        screen.cursor = NSRange(location: screen.scrolledAway.utf16.count + "❯ they was here today".utf16.count, length: 0)
        assertSame(screen.place(of: "they was here today", flagging: ["was"])?.flagged, [screen.frame(of: "was", inRow: 0)])
    }

    /// Some programs leave the cursor in a corner of their own. A line that is on screen once is then still certain, one of a
    /// few letters is not.
    func testALineAwayFromTheCursor() {
        let screen = MadeUpTerminal(["❯ they was here", "  ", "  press ? for help"], cursorBehind: "help")
        assertSame(screen.place(of: "they was here", flagging: ["was"])?.flagged, [screen.frame(of: "was", inRow: 0)])

        let short = MadeUpTerminal(["❯ he go", "  press ? for help"], cursorBehind: "help")
        XCTAssertNil(short.place(of: "he go", flagging: ["go"]))
        short.putCursor(behind: "he go")
        XCTAssertNotNil(short.place(of: "he go", flagging: ["go"]))
    }

    /// The same sentence was sent before and is typed again, and the person scrolls up: the line and the cursor are out of view.
    /// Fails without: the cursor's place being compared with what is on screen.
    func testAfterScrollingUpAnOlderLineWithTheSameWordsIsNotMarked() {
        let screen = MadeUpTerminal(["% they was here today", "zsh: command not found: they", "% ls"])
        let end = screen.scrolledAway.utf16.count + screen.rows.joined(separator: "\n").utf16.count
        XCTAssertNotNil(screen.place(of: "they was here today", flagging: ["was"]), "the cursor is not told")
        for cursor in [end + 1, end + 4000, 3] {
            screen.cursor = NSRange(location: cursor, length: 0)
            XCTAssertNil(screen.place(of: "they was here today", flagging: ["was"]), "the cursor is at \(cursor)")
        }
        // At the very end of what is on screen it is in view.
        screen.cursor = NSRange(location: end, length: 0)
        XCTAssertNotNil(screen.place(of: "they was here today", flagging: ["was"]))
    }

    func testAnythingThatIsNotTheWholeLineIsNoMatch() {
        for (row, why) in [
            ("% they was heer today", "two letters are the other way round"),
            ("% they  was here today", "another space"),
            ("% they was here", "its end is missing"),
            ("% they was ~ here today", "something between two words"),
        ] {
            XCTAssertNil(MadeUpTerminal([row]).place(of: "they was here today", flagging: ["was"]), why)
        }
        // Part of a longer word on either side.
        XCTAssertNil(MadeUpTerminal(["note: they was here todays"]).place(of: "they was here today", flagging: ["was"]))
        XCTAssertNil(MadeUpTerminal(["soothey was here today"]).place(of: "they was here today", flagging: ["was"]))
        // Broken by an empty row: two paragraphs, not one line.
        XCTAssertNil(MadeUpTerminal(["they was", "", "here today"]).place(of: "they was here today", flagging: ["was"]))
    }

    func testWhatHasScrolledAwayIsNotFound() {
        let screen = MadeUpTerminal(["some other rows", "that are on screen now"])
        screen.scrolledAway = "% they was here today\n"
        XCTAssertNil(screen.place(of: "they was here today", flagging: ["was"]))
    }

    // MARK: - Terminals that say less

    /// Fails without: `cell` turning down what cannot be a letter.
    func testATerminalThatDoesNotSayWhereALetterIsGetsNoUnderline() {
        let screen = MadeUpTerminal(["% they was here today"], cursorBehind: "today")
        screen.answersWholeViewForBounds = true
        XCTAssertNil(screen.place(of: "they was here today", flagging: ["was"]))
        screen.answersWholeViewForBounds = false
        // Each letter where it is, but as wide as the rest of its row: the underline would run on to the end of it.
        screen.boundsReachToTheEndOfTheRow = true
        XCTAssertNil(screen.place(of: "they was here today", flagging: ["was"]))
        screen.boundsReachToTheEndOfTheRow = false
        // Places that are not in its own window: counted from another corner, say.
        screen.boundsAreOffBy = CGVector(dx: 0, dy: -500)
        XCTAssertNil(screen.place(of: "they was here today", flagging: ["was"]))
        screen.boundsAreOffBy = .zero
        screen.answersNothing = true
        XCTAssertNil(screen.place(of: "they was here today", flagging: ["was"]))
    }

    /// One that does not say what is on screen is read from its end, as far as is read before a correction.
    func testATerminalThatDoesNotSayWhatIsOnScreen() throws {
        let screen = MadeUpTerminal(["% they was here today"], cursorBehind: "today")
        screen.scrolledAway = String(repeating: "a row of output\n", count: 1000)
        screen.putCursor(behind: "today")
        screen.knowsWhatIsVisible = false
        let text = try XCTUnwrap(screen.look().read())
        XCTAssertEqual(text.text.utf16.count, 6000)
        XCTAssertFalse(text.beginsAtTheTop)
        assertSame(screen.place(of: "they was here today", flagging: ["was"])?.flagged, [screen.frame(of: "was", inRow: 0)])
    }

    /// A screen that holds more than is read: the row in which the reading began is not known from its beginning, so nothing is
    /// said about the ground there. Fails without: `beginsAtTheTop`.
    func testARowThatWasReadInPartIsNotCalledFree() throws {
        let full = String(repeating: "x", count: 200)
        let screen = MadeUpTerminal(
            Array(repeating: full, count: 5) + ["% they was here today"] + Array(repeating: full, count: 29),
            columns: 200, height: 40, cursorBehind: "today"
        )
        let place = try XCTUnwrap(screen.place(of: "they was here today", flagging: ["was"]))
        XCTAssertEqual(place.written?.area.maxY, place.rows[0].maxY)
    }

    /// Fails without: the budget. The looking is done on the thread that passes on every key.
    func testASlowTerminalIsNotAskedForLong() {
        let screen = MadeUpTerminal(Array(repeating: "more and more of it", count: 20) + ["% they was here today"], cursorBehind: "today")
        screen.secondsPerQuestion = 0.0028
        let began = screen.now
        _ = screen.place(of: "they was here today", flagging: ["was"])
        XCTAssertLessThan(screen.now - began, 0.034, "30 ms and the question that was under way")
        XCTAssertEqual(screen.questions, 11)
    }
}
