import XCTest
@testable import WriteRightCore

/// Where the badge goes in a terminal, and when the signs there have to go. All screens here are made up.
final class TypedLineSignsTests: XCTestCase {
    private let typed = "they was here today"

    /// Everything that is written on the screen, letter by letter.
    private func letters(of screen: MadeUpTerminal) -> [CGRect] {
        screen.rows.enumerated().flatMap { number, row in
            row.indices.filter { row[$0] != " " && row[$0] != "─" }.map { index in
                var before = CGRect(x: screen.content.minX, y: screen.content.maxY - CGFloat(number + 1) * 14, width: 0, height: 14)
                before.size.width = CGFloat(row[..<index].count) * 7
                return CGRect(x: before.maxX, y: before.minY, width: 7, height: 14)
            }
        }
    }

    private func assertOnFreeGround(_ badge: OverlayPlacement.Result?, on screen: MadeUpTerminal, _ why: String = "", file: StaticString = #filePath, line: UInt = #line) {
        guard let badge else { return XCTFail("no badge. \(why)", file: file, line: line) }
        XCTAssertFalse(letters(of: screen).contains { $0.intersects(badge.frame) }, "the badge lies on a letter. \(why)", file: file, line: line)
        XCTAssertTrue(screen.window.contains(badge.frame), "the badge is not in the window. \(why)", file: file, line: line)
    }

    // MARK: - The badge

    /// Fails without: `candidatesByTheLine` coming before the title bar.
    func testTheBadgeStandsBesideTheLine() throws {
        let screen = MadeUpTerminal(["some output", "% " + typed], cursorBehind: typed)
        let place = try XCTUnwrap(screen.place(of: typed, flagging: ["was"]))
        let badge = screen.badge(for: place)
        XCTAssertEqual(badge?.place, .besideTheLine)
        assertOnFreeGround(badge, on: screen)
        let row = screen.frame(of: typed, inRow: 1)
        XCTAssertEqual(badge?.frame.midY, row.midY)
        XCTAssertEqual(badge?.frame.minX, row.maxX + 18, "the room of a space and the cursor, and a little more")
    }

    /// The cursor stands behind the line, mostly with a space in between, and is as wide as a letter. Fails without: the room
    /// taken from the measured width of the letters, and the spaces counted that were typed behind the line.
    func testTheBadgeNeverCoversTheCursorHoweverLargeTheLettersAre() throws {
        for (width, height) in [(7, 14), (8, 16), (9, 18), (11, 22), (14, 29), (18, 36)] as [(CGFloat, CGFloat)] {
            for spaces in 0...3 {
                let behind = String(repeating: " ", count: spaces)
                let screen = MadeUpTerminal(["", "", "", "% " + typed + behind, "", ""], cell: CGSize(width: width, height: height), cursorBehind: typed + behind)
                let badge = try XCTUnwrap(screen.badge(for: screen.place(of: typed, flagging: ["was"])))
                let row = screen.frame(of: typed, inRow: 3)
                let cursor = CGRect(x: row.maxX + CGFloat(spaces) * width, y: row.minY, width: width, height: height)
                XCTAssertEqual(badge.place, .besideTheLine)
                XCTAssertFalse(badge.frame.intersects(cursor), "letters of \(width) points, \(spaces) spaces")
                XCTAssertFalse(badge.frame.intersects(row))
            }
        }
    }

    /// A program that draws its box and its cursor by itself leaves the real cursor below the box, behind all the empty room in it.
    /// Fails without: only a cursor right behind the line having its spaces counted.
    func testTheBadgeStandsBesideTheLineInABoxWithTheCursorBelowIt() throws {
        let wide = String(repeating: "─", count: 78)
        let line = "│ > " + typed + " "
        let screen = MadeUpTerminal(
            ["thinking 3s", "╭" + wide + "╮", line + String(repeating: " ", count: 79 - line.count) + "│", "╰" + wide + "╯", "  ? for shortcuts", ""],
            cursorBehind: "shortcuts\n"
        )
        let badge = try XCTUnwrap(screen.badge(for: screen.place(of: typed, flagging: ["was"])))
        assertOnFreeGround(badge, on: screen)
        let row = screen.frame(of: typed, inRow: 2)
        XCTAssertEqual(badge.frame.midY, row.midY)
        XCTAssertEqual(badge.frame.minX, row.maxX + 18)
    }

    /// Behind a line as wide as the window the cursor stands at the beginning of the next row. Fails without: that place kept free.
    func testTheBadgeBelowAFullRowLeavesTheCursorInTheOpen() throws {
        let screen = MadeUpTerminal(["a longer row of output above", typed + " "], columns: typed.count + 1, cursorBehind: typed + " ")
        let badge = try XCTUnwrap(screen.badge(for: screen.place(of: typed, flagging: ["they"])))
        XCTAssertEqual(badge.place, .besideTheLine)
        let row = screen.frame(of: typed, inRow: 1)
        XCTAssertLessThan(badge.frame.maxY, row.minY, "it stands below the line")
        XCTAssertFalse(badge.frame.intersects(CGRect(x: screen.content.minX, y: row.minY - 14, width: 7, height: 14)))
    }

    /// In a box drawn with lines the badge, which is higher than a row, fits between the strokes of the two lines.
    func testTheBadgeInABoxOfLines() throws {
        let rule = String(repeating: "─", count: 80)
        let screen = MadeUpTerminal(["⏺ Done.", "", rule, "❯ " + typed, rule, "  a hint" + String(repeating: " ", count: 50) + "ready"], cursorBehind: typed)
        let badge = screen.badge(for: screen.place(of: typed, flagging: ["was"]))
        assertOnFreeGround(badge, on: screen)
        XCTAssertEqual(badge?.frame.midY, screen.frame(of: typed, inRow: 3).midY)
        for row in [2, 4] {
            let stroke = screen.content.maxY - CGFloat(row) * 14 - 7
            XCTAssertFalse(badge.map { ($0.frame.minY...$0.frame.maxY).contains(stroke) } ?? true, "it lies on the line of row \(row)")
        }
    }

    /// Fails without: reading the rows above and below the line, and what stands behind the line in its own row.
    func testTheBadgeKeepsOffEverythingWrittenAroundTheLine() throws {
        let full = String(repeating: "word ", count: 15)
        let screens: [(String, [String])] = [
            ("the row above is long", [full, "% " + typed, "", "", ""]),
            ("the row below is long", ["", "", "", "% " + typed, full]),
            ("something stands at the right end", ["", "", "% " + typed + String(repeating: " ", count: 42) + "main 12:30", "", "", ""]),
            ("a suggestion of the shell stands behind it", ["", "% " + typed + " and every day before that", ""]),
            ("both rows are long", ["", "", "", full, "% " + typed, full, "", ""]),
        ]
        for (why, rows) in screens {
            let screen = MadeUpTerminal(rows, cursorBehind: typed)
            let badge = screen.badge(for: screen.place(of: typed, flagging: ["was"]))
            assertOnFreeGround(badge, on: screen, why)
            XCTAssertEqual(badge?.place, .besideTheLine, why)
        }
    }

    /// The title bar stays as the last choice, and with no place there either the underlines are enough.
    func testWithoutFreeGroundTheBadgeGoesIntoTheTitleBar() throws {
        let full = String(repeating: "word ", count: 16)
        let screen = MadeUpTerminal(Array(repeating: full, count: 12) + ["% " + typed + " " + String(full.dropLast(23))] + Array(repeating: full, count: 11), cursorBehind: typed)
        let place = screen.place(of: typed, flagging: ["was"])
        XCTAssertNotNil(place?.written)
        XCTAssertEqual(screen.badge(for: place)?.place, .titleStrip)
        XCTAssertNil(screen.badge(for: place, titleBarIsTaken: true))
        // A line that was not found: as before.
        XCTAssertEqual(screen.badge(for: nil)?.place, .titleStrip)
    }

    /// Many screens with words all over them: wherever the badge goes, it covers no letter.
    func testTheBadgeNeverLiesOnALetter() throws {
        var random = SystemRandomNumberGenerator.seeded(7)
        var besideTheLine = 0
        for round in 0..<300 {
            let height = Int.random(in: 1...24, using: &random)
            let at = Int.random(in: 0..<height, using: &random)
            let busy = Int.random(in: 0...10, using: &random)
            let rows = (0..<height).map { row -> String in
                if row == at { return "% " + typed + (Bool.random(using: &random) ? "" : "     right side") }
                var text = ""
                while text.count < 70, Int.random(in: 0...10, using: &random) < busy {
                    text += String(repeating: " ", count: Int.random(in: 1...20, using: &random)) + "output"
                }
                return String(text.prefix(80))
            }
            let screen = MadeUpTerminal(rows, cursorBehind: typed)
            let place = try XCTUnwrap(screen.place(of: typed, flagging: ["was"]), "round \(round)")
            let badge = screen.badge(for: place)
            assertOnFreeGround(badge, on: screen, "round \(round): \(rows)")
            if badge?.place == .besideTheLine { besideTheLine += 1 }
        }
        XCTAssertGreaterThan(besideTheLine, 200)
    }

    /// Ground that was not looked at is not free. Fails without: `written` being nil when an answer is missing.
    func testWithoutTheRowsAroundItNothingIsPutBesideTheLine() throws {
        let screen = MadeUpTerminal(Array(repeating: "more and more of it", count: 20) + ["% " + typed], cursorBehind: typed)
        screen.secondsPerQuestion = 0.0025 // 12 questions: enough for the word, not for the ground
        let place = try XCTUnwrap(screen.place(of: typed, flagging: ["was"]))
        XCTAssertNil(place.written)
        XCTAssertEqual(screen.badge(for: place)?.place, .titleStrip)
    }

    /// The terminal's text view is one element. What lies on it (a search bar, a scroller) is asked about, its letters are not.
    func testTheLookAtTheGroundKnowsWhatIsWritten() {
        let area = CGRect(x: 0, y: 0, width: 400, height: 42)
        let written = WrittenGround(area: area, ink: [CGRect(x: 0, y: 14, width: 100, height: 14)])
        XCTAssertEqual(written.isWritten(at: CGPoint(x: 50, y: 20)), true)
        XCTAssertEqual(written.isWritten(at: CGPoint(x: 150, y: 20)), false)
        XCTAssertNil(written.isWritten(at: CGPoint(x: 150, y: 60)))
        XCTAssertFalse(written.isFree(CGRect(x: 150, y: 30, width: 52, height: 26)), "it reaches out of what was looked at")
    }

    /// The card keeps off all rows of the line, not only off the flagged word.
    func testTheCardKeepsOffTheWholeLine() throws {
        let screen = MadeUpTerminal(["% we was going to the shop and", "  then home to see what is", "  on tonight"], columns: 200, height: 60, cursorBehind: "tonight")
        screen.corner.y = 950
        let place = try XCTUnwrap(screen.place(of: "we was going to the shop and then home to see what is on tonight", flagging: ["was"]))
        let scene = OverlayScene(
            field: nil, flagged: place.flagged, window: screen.window, screen: CGRect(x: 0, y: 0, width: 1900, height: 990), line: place
        )
        let card = try XCTUnwrap(OverlayPlacement.card(
            size: CGSize(width: 390, height: 120), trigger: place.flagged[0], scene: scene, occupancy: { _, _ in .free }
        ))
        for row in place.rows { XCTAssertFalse(card.frame.intersects(row), "\(card)") }
    }

    /// Where the row above is longer than the line, the badge stands below it or above it, and the card opens from a word of the
    /// line. Fails without: `past` for the card next to the line.
    func testTheCardNeverOpensOverTheBadge() throws {
        let full = String(repeating: "word ", count: 50)
        // The window is so wide and high that the card does not fit beside it.
        for (why, rows, isBelow) in [
            ("the badge below the line", [full, full, full, "% " + typed + "   " + String(full.dropLast(23))], true),
            ("the badge above it", Array(repeating: full, count: 50) + ["", "", "", "% " + typed + "   " + String(full.dropLast(23)), full, full, full, full], false),
        ] as [(String, [String], Bool)] {
            let screen = MadeUpTerminal(rows, columns: 260, height: 60, cursorBehind: typed)
            screen.corner = CGPoint(x: 40, y: 950)
            let place = try XCTUnwrap(screen.place(of: typed, flagging: ["was"]), why)
            let scene = OverlayScene(
                field: nil, flagged: place.flagged, window: screen.window, screen: CGRect(x: 0, y: 0, width: 1900, height: 990), line: place
            )
            let badge = try XCTUnwrap(OverlayPlacement.badge(
                size: CGSize(width: 52, height: 26), scene: scene, underlinesShown: true, occupancy: { _, _ in .free }
            ), why)
            XCTAssertEqual(badge.place, .besideTheLine, why)
            XCTAssertEqual(badge.frame.maxY < place.rows[0].minY, isBelow, why)
            // Whichever side of the line holds less text: the one with the badge has to be right as well.
            for takesBelow in [true, false] {
                let card = try XCTUnwrap(OverlayPlacement.card(
                    size: CGSize(width: 390, height: 120), trigger: place.flagged[0], scene: scene, keepOff: [badge.frame],
                    occupancy: { frame, _ in (frame.midY < place.rows[0].minY) == takesBelow ? .free : .content }
                ), why)
                XCTAssertEqual(card.place, .leastText, why)
                XCTAssertFalse(card.frame.intersects(badge.frame), "\(why), card \(card.frame), badge \(badge.frame)")
                XCTAssertFalse(card.frame.intersects(place.rows[0]), why)
            }
        }
    }

    // MARK: - Watching it

    private func verdict(_ watch: inout TypedLineWatch, _ screen: MadeUpTerminal, badge: CGRect? = nil) -> TypedLineWatch.Verdict {
        var unrest = TypedLineUnrest()
        return settled { watch.look(with: screen, badge: badge, unrest: &unrest, clock: { screen.now }) }
    }

    /// What the looks that follow each other at once come to.
    private func settled(_ look: () -> TypedLineWatch.Verdict) -> TypedLineWatch.Verdict {
        var verdict = look()
        while verdict == .lookAgain { verdict = look() }
        return verdict
    }

    private func watching(_ screen: MadeUpTerminal) throws -> (TypedLineWatch, badge: CGRect) {
        let place = try XCTUnwrap(screen.place(of: typed, flagging: ["was"]))
        let badge = try XCTUnwrap(screen.badge(for: place))
        return (TypedLineWatch(line: typed, flagged: MadeUpTerminal.ranges(of: ["was"], in: typed), place: place), badge.frame)
    }

    /// Fails without: the short way for a screen that has not changed.
    func testAsLongAsNothingChangesFourQuestionsAreEnough() throws {
        let screen = MadeUpTerminal(["some output", "% " + typed], cursorBehind: typed)
        var (watch, badge) = try watching(screen)
        XCTAssertEqual(verdict(&watch, screen, badge: badge), .same)
        let before = screen.questions
        XCTAssertEqual(verdict(&watch, screen, badge: badge), .same)
        XCTAssertEqual(screen.questions - before, 4)
    }

    /// Output arrives and pushes the line down: the signs are at the wrong place.
    func testOutputThatMovesTheLineIsNoticed() throws {
        let screen = MadeUpTerminal(["working", "❯ " + typed], cursorBehind: typed)
        var (watch, badge) = try watching(screen)
        XCTAssertEqual(verdict(&watch, screen, badge: badge), .same)
        screen.rows.insert("one more row of output", at: 0)
        screen.putCursor(behind: typed)
        guard case .moved(let now) = verdict(&watch, screen, badge: badge) else { return XCTFail("not noticed") }
        XCTAssertEqual(now?.flagged, [screen.frame(of: "was", inRow: 2)])
    }

    /// The window was scrolled, or the line is gone: a question was put over the box, another program took the screen.
    func testALineThatIsNoLongerThereIsNoticed() throws {
        let screen = MadeUpTerminal(["working", "❯ " + typed], cursorBehind: typed)
        var (watch, badge) = try watching(screen)
        screen.rows = ["working", "Do you want to go on? (y/n)"]
        XCTAssertEqual(verdict(&watch, screen, badge: badge), .moved(nil))

        let other = MadeUpTerminal(["working", "❯ " + typed], cursorBehind: typed)
        var second = try watching(other)
        other.corner.y += 14 // the same text, a row higher
        guard case .moved(.some) = verdict(&second.0, other, badge: nil) else { return XCTFail("not noticed") }
        var third = try watching(other)
        XCTAssertEqual(verdict(&third.0, other, badge: third.badge), .same)
        other.corner.y += 14
        guard case .moved(.some) = verdict(&third.0, other, badge: nil) else { return XCTFail("the short way did not notice") }
    }

    /// A program counts seconds on a row of its own, and every place in the text behind it changes. Nothing has moved.
    func testTextThatChangesElsewhereDoesNotTakeTheSignsAway() throws {
        let screen = MadeUpTerminal(["thinking 9s", "", "", "❯ " + typed], cursorBehind: typed)
        var (watch, badge) = try watching(screen)
        XCTAssertEqual(verdict(&watch, screen, badge: badge), .same)
        for seconds in ["10s", "11s", "100s"] {
            screen.rows[0] = "thinking " + seconds
            screen.putCursor(behind: typed)
            XCTAssertEqual(verdict(&watch, screen, badge: badge), .same, seconds)
        }
    }

    /// Fails without: looking at the ground under the badge again.
    func testTextThatComesUnderTheBadgeIsNoticed() throws {
        let screen = MadeUpTerminal(["", "❯ " + typed, ""], cursorBehind: typed)
        var (watch, badge) = try watching(screen)
        XCTAssertEqual(verdict(&watch, screen, badge: badge), .same)
        screen.rows[2] = String(repeating: "status ", count: 10)
        guard case .moved(let now) = verdict(&watch, screen, badge: badge) else { return XCTFail("not noticed") }
        XCTAssertEqual(now?.flagged, [screen.frame(of: "was", inRow: 1)], "the line itself has not moved")
        // A badge in the title bar is not in the way of anything.
        var (again, _) = try watching(screen)
        XCTAssertEqual(verdict(&again, screen, badge: CGRect(x: 800, y: screen.content.maxY + 1, width: 52, height: 26)), .same)
    }

    /// Somebody has stopped typing in a chat program while the answer above is still being written, and every new row moves the
    /// line. Plays what the app does: looks at the pace of `TypedLineWatcher`, and a fifth of a second from the signs going to the
    /// next check. Every second look succeeds at some of these paces, so moves in a row would never be many.
    /// Fails without: the moves counted over time, and the rest waited for.
    func testTheSignsDoNotBlinkWhileOutputMovesTheLine() throws {
        for secondsPerRow in [0.2, 0.3, 0.5, 0.7, 1, 1.5, 2.5, 4, 4.9] {
            let screen = MadeUpTerminal(["❯ " + typed], height: 400, cursorBehind: typed)
            screen.corner.y = 7000
            screen.secondsPerQuestion = 0
            var unrest = TypedLineUnrest()
            var watch: TypedLineWatch?
            var beside = false, waits = false
            var shown: [TimeInterval] = [] // beside the line or in the title bar
            let began = screen.now
            var rows = 0
            let lastRow = 60.0
            var checkAt = began
            while screen.now < began + lastRow + 12 {
                while rows < Int(min(screen.now - began, lastRow) / secondsPerRow) {
                    rows += 1
                    screen.rows.insert("a row of output", at: 0)
                }
                screen.putCursor(behind: typed)
                if var looking = watch {
                    if case .moved = settled({ looking.look(with: screen, badge: nil, unrest: &unrest, clock: { screen.now }) }) {
                        (watch, beside) = (nil, false)
                        checkAt = screen.now + 0.2
                    } else {
                        watch = looking
                    }
                } else if screen.now >= checkAt {
                    waits = unrest.keepsSignsAway(at: screen.now)
                    beside = !waits
                    shown.append(screen.now - began)
                    let place = try XCTUnwrap(screen.place(of: typed, flagging: ["was"]))
                    watch = TypedLineWatch(line: typed, flagged: MadeUpTerminal.ranges(of: ["was"], in: typed), place: place, waitsForRest: waits)
                }
                screen.wait(watch == nil ? 0.2 : 0.35)
            }
            // Once at first, again after each move that was not too many, and then in the title bar for good.
            XCTAssertLessThanOrEqual(shown.filter { $0 < lastRow }.count, 1 + TypedLineUnrest.tooManyMoves, "a row every \(secondsPerRow) s: \(shown)")
            XCTAssertTrue(beside, "a row every \(secondsPerRow) s: the signs did not come back when the output was over")
            XCTAssertEqual(shown.filter { $0 >= lastRow }.count, 1, "\(shown)")
        }
    }

    /// A line that hops to and fro, as under a hint that comes and goes: each hop is a move, also back to where it was.
    /// Fails without: what was seen before the move being forgotten.
    func testALineThatHopsToAndFroIsNotAtRest() throws {
        let screen = MadeUpTerminal(["output", "❯ " + typed], cursorBehind: typed)
        let place = try XCTUnwrap(screen.place(of: typed, flagging: ["was"]))
        var unrest = TypedLineUnrest()
        for _ in 0..<TypedLineUnrest.tooManyMoves { unrest.moved(at: screen.now) }
        var watch = TypedLineWatch(line: typed, flagged: MadeUpTerminal.ranges(of: ["was"], in: typed), place: place, waitsForRest: true)
        func look() -> TypedLineWatch.Verdict { settled { watch.look(with: screen, badge: nil, unrest: &unrest, clock: { screen.now }) } }
        XCTAssertEqual(look(), .same)
        for hop in 0..<8 {
            if hop % 2 == 0 { screen.rows.insert("a hint", at: 0) } else { screen.rows.removeFirst() }
            screen.putCursor(behind: typed)
            screen.wait(TypedLineUnrest.rest - 1)
            XCTAssertEqual(look(), .same, "hop \(hop)")
        }
        screen.wait(TypedLineUnrest.rest)
        guard case .moved(let now) = look() else { return XCTFail("it has come to rest") }
        XCTAssertEqual(now?.flagged, [screen.frame(of: "was", inRow: 1)])
    }

    /// A program that draws its box anew for each row of output is caught in the middle of it now and then: the box is a row off
    /// or not there. Nothing has moved then. Fails without: the second and the third look.
    func testABoxThatIsJustBeingDrawnHasNotMoved() throws {
        for waits in [false, true] {
            let screen = MadeUpTerminal(["output", "❯ " + typed], cursorBehind: typed)
            let place = try XCTUnwrap(screen.place(of: typed, flagging: ["was"]))
            var unrest = TypedLineUnrest()
            if waits { for _ in 0..<TypedLineUnrest.tooManyMoves { unrest.moved(at: screen.now) } }
            var watch = TypedLineWatch(line: typed, flagged: MadeUpTerminal.ranges(of: ["was"], in: typed), place: place, waitsForRest: waits)
            func look() -> TypedLineWatch.Verdict { watch.look(with: screen, badge: nil, unrest: &unrest, clock: { screen.now }) }
            let whole = screen.rows
            for half in [["output", "more", "❯ " + typed], ["output", ""]] {
                for looks in 1...TypedLineWatch.mostDoubts {
                    screen.rows = half
                    screen.cursor = NSRange(location: screen.scrolledAway.utf16.count + 3, length: 0)
                    for _ in 0..<looks { XCTAssertEqual(look(), .lookAgain) }
                    screen.rows = whole
                    screen.putCursor(behind: typed)
                    XCTAssertEqual(look(), .same)
                }
            }
            screen.wait(TypedLineUnrest.rest)
            XCTAssertEqual(look(), waits ? .moved(place) : .same, "and it counts as at rest")
        }
    }

    /// Output that comes once in a while: the signs go with the line each time.
    func testALineThatMovesOnceInAWhileKeepsItsSigns() {
        var unrest = TypedLineUnrest()
        XCTAssertFalse(unrest.keepsSignsAway(at: 0))
        for now in stride(from: 0.0, to: 60, by: TypedLineUnrest.rest + 0.1) {
            unrest.moved(at: now)
            XCTAssertFalse(unrest.keepsSignsAway(at: now), "\(now)")
        }
    }

    func testATerminalThatStopsAnsweringLosesTheSigns() throws {
        let screen = MadeUpTerminal(["❯ " + typed], cursorBehind: typed)
        var (watch, badge) = try watching(screen)
        screen.answersNothing = true
        for _ in 0..<TypedLineWatch.mostUnanswered { XCTAssertEqual(verdict(&watch, screen, badge: badge), .same) }
        XCTAssertEqual(verdict(&watch, screen, badge: badge), .moved(nil))
    }

    /// On a busy Mac an answer now and then comes too late. Nothing has moved then, and signs that went and came back would flash.
    /// Fails without: a look without an answer being told from one that did not find the line.
    func testALookThatGotNoAnswerInTimeDoesNotTakeTheSignsAway() throws {
        let screen = MadeUpTerminal(["some output", "% " + typed], cursorBehind: typed)
        var (watch, badge) = try watching(screen)
        for slow in [0.02, 0.0025, 0.005, 0.009] { // no answer at all, and time for 12, 6 or 3 questions
            for _ in 0..<5 {
                for look in 0..<TypedLineWatch.mostUnanswered {
                    screen.rows[0] = "some output \(look)" // otherwise four questions are enough
                    screen.putCursor(behind: typed)
                    screen.secondsPerQuestion = slow
                    XCTAssertEqual(verdict(&watch, screen, badge: badge), .same, "\(slow) s a question")
                }
                screen.secondsPerQuestion = 0.0001
                XCTAssertEqual(verdict(&watch, screen, badge: badge), .same)
            }
        }
        // A line that is found somewhere else has moved, whatever else was not answered.
        screen.rows.insert("one more row of output", at: 0)
        screen.putCursor(behind: typed)
        screen.secondsPerQuestion = 0.0025
        guard case .moved(.some) = verdict(&watch, screen, badge: badge) else { return XCTFail("not noticed") }
        // And so has one that is not in the text that was read.
        var (again, _) = try watching(screen)
        screen.rows = ["Do you want to go on? (y/n)"]
        screen.putCursor(behind: "(y/n)")
        screen.secondsPerQuestion = 0.0001
        XCTAssertEqual(verdict(&again, screen, badge: badge), .moved(nil))
    }
}

/// The same numbers in every run.
private struct SeededNumbers: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return state ^ (state >> 31)
    }
}

private extension SystemRandomNumberGenerator {
    static func seeded(_ seed: UInt64) -> SeededNumbers { SeededNumbers(state: seed) }
}
