import XCTest
@testable import WriteRightCore

/// A session that is typed through from the first key to the last, and the story `scripts/read_debug_log.py` makes of its file.
@MainActor
final class DebugLogStoryTests: XCTestCase {
    private func read(_ box: DebugLogBox, _ options: [String] = []) throws -> String {
        try XCTSkipUnless(FileManager.default.isExecutableFile(atPath: "/usr/bin/python3"), "The script needs python3")
        box.log.flush()
        let script = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("scripts/read_debug_log.py")
        let run = Process(), out = Pipe()
        run.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        run.arguments = ["-B", script.path] + options + [box.file.file.path]
        run.standardOutput = out
        run.standardError = out
        try run.run()
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        run.waitUntilExit()
        XCTAssertEqual(run.terminationStatus, 0, text)
        return text
    }

    /// A word that waits for a sign on screen is written later than what came after it, and the story has it in its place.
    private func session() async throws -> DebugLogDesk {
        let desk = try DebugLogDesk(self), typist = desk.typist, log = desk.box.log
        typist.corrector.wordJudge = ScriptedJudge(confirm: { _, _, _ in .notSure }) { words, _ in words.contains("house") ? .sure("house") : .notSure }
        desk.replies = [
            "We met Jonhson at the house and he go home": "We met Johnson at the house and he goes home",
            "We met Jonhson at the house and he goes home": "We met Jonhson at the house and he goes home.",
        ]
        await desk.type("We met Jonhson at teh hous and he go home")
        await desk.wait(1)
        log.onScreen(false, card: false, message: nil)
        log.suggestionIsTaken(by: .optionTab)
        log.applied("We met Jonhson at the house and he go home", try XCTUnwrap(desk.shown.last), .done)
        log.onScreen(false, card: false, message: "Fixed")
        await desk.wait(1.2)
        log.onScreen(false, card: false, message: nil)
        typist.click(caretAfter: "")
        desk.box.app = (name: "Chat", id: "com.example.chat")
        typist.switchApp(to: "com.example.chat")
        await desk.type("I have teh ")
        typist.delete()
        desk.endsAt = .dismissed
        await desk.pause()
        log.fieldShows("what is typed here")
        log.byItself("she go home", "she goes home")
        log.byItself("he go home", "he goes home", leftBecause: "the cursor had moved")
        desk.box.isLeftAlone = true
        log.left(.secureInput)
        desk.box.isLeftAlone = false
        desk.box.log.switchOff()
        return desk
    }

    /// Fails without: the line of any kind in the story, or the order by time.
    func testTheStoryOfASession() async throws {
        let desk = try await session(), story = try read(desk.box)
        var rest = Substring(story)
        for line in [
            "--- switched on: WriteRight 1.3.9, the small model (Ready), macOS",
            "“Jonhson” + Space left: a capital at the front: it may be a name",
            "“teh” + Space fixed to “the”",
            "the typo fixer put in “the” for “teh” at Space",
            "took back “eh”, typed “he”",
            "“hous” + Space fixed to “house”; could be ",
            "; the model: sure of house (",
            "the typo fixer put in “house” for “hous” at Space",
            "checked “We met Jonhson at the house and he go home”: offered, after 60 ms",
            "the model wrote “We met Johnson at the house and he goes home” (63 ms)",
            "“go” → “goes”: let through, ",
            "offered “We met ",
            "on screen: underlined, badge: above the field",
            "the suggestion went away, after ",
            "Option-Tab or Option-Shift-Space put in “We met ",
            "on screen: a message: “Fixed”",
            "the message went away, after 1.2 s",
            "Chat         “teh” + Space fixed to “the”",
            "Delete put “teh” back in place of “the”",
            "no check: a suggestion for this sentence was dismissed",
            "the sentence was fixed by itself: “she goes home”, was “she go home”",
            "the sentence was not fixed by itself, the cursor had moved: “he go home”, could be “he goes home”",
            "nothing is looked at: Secure keyboard entry was on",
            "--- switched off",
        ] {
            guard let found = rest.range(of: line) else { return XCTFail("not there, or not in this order: \(line)\n\n\(story)") }
            rest = rest[found.upperBound...]
        }
        XCTAssertNotNil(story.range(of: #"\(before this: plain words: \d+"#, options: .regularExpression), story)
        XCTAssertTrue(story.contains("checks that the next key gave up before anything was sent"), story)
    }

    /// Fails without: each of the filters.
    func testTheFilters() async throws {
        let desk = try await session()
        let chat = try read(desk.box, ["--app", "chat"])
        XCTAssertTrue(chat.contains("Delete put"))
        XCTAssertFalse(chat.contains("Jonhson"))
        let fixes = try read(desk.box, ["--kind", "fix,put back"])
        XCTAssertTrue(fixes.contains("put in “the” for “teh”") && fixes.contains("Delete put"))
        XCTAssertFalse(fixes.contains("checked"))
        let last = try read(desk.box, ["--minutes", "0.05"])
        XCTAssertTrue(last.contains("--- switched off") && !last.contains("--- switched on"), last)
    }

    /// Half a line, a kind of line this script does not know, a line without the words, and a reply that was thrown away.
    ///
    /// Fails without: what the script does about each.
    func testLinesTheScriptDoesNotKnow() async throws {
        let box = try DebugLogBox(self)
        box.log.terminalShows(nil, typed: "")
        box.log.fixed(LiveFix(word: "teh", meant: "the"))
        box.log.putBack("the", "teh")
        box.log.fieldShows("what is typed here")
        _ = try await box.log.askedFor("She go home") {
            DebugCheck.current?.answered("She go home", .init(content: "No", finishReason: "stop", latencyMs: 63, pieces: nil))
            return DebugCheck.drops(.length)
        }
        box.log.flush()
        let file = try FileHandle(forWritingTo: box.file.file)
        try file.seekToEnd()
        try file.write(contentsOf: Data(#"{"time":"2027-01-04T10:00:00.000-08:00","kind":"something new","what":"a thing"}"#.utf8 + Data("\n{\"time\":\"20".utf8)))
        try file.close()
        let story = try read(box)
        for line in ["the typo fixer put in (not written) for (not written)", "Delete put (not written) back", "(no words: this terminal does not let other apps read what it shows)",
                     "the whole reply was thrown away: it is too long or too short", "a thing", "(Lines that could not be read: 1)"] {
            XCTAssertTrue(story.contains(line), "\(line)\n\n\(story)")
        }
    }
}
