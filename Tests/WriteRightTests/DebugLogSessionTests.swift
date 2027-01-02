import XCTest
@testable import WriteRightCore

/// Typing sessions, and what the debug log says of them.
@MainActor
final class DebugLogSessionTests: XCTestCase {
    private let terminal = "com.apple.Terminal"

    private func words(_ desk: DebugLogDesk) throws -> [String] { try desk.box.told("word", fields: ["word", "endedBy", "done", "to", "why"]) }

    // MARK: Words

    /// Fails without: a reason in the fixer for each of them, the count of plain words, or the line of a fix.
    func testWhatBecameOfEachWord() async throws {
        let desk = try DebugLogDesk(self), typist = desk.typist
        typist.settings.personalDictionary.insert("brknn")
        typist.corrector.wordJudge = ScriptedJudge(confirm: { _, _, _ in .notSure }) { words, _ in words.contains("form") ? .sure("form") : .notSure }
        typist.type("The cat sat on teh mat and NASA saw Jonhson with a brknn iPhoen, and kubectl ")
        await desk.pause()
        XCTAssertEqual(try words(desk), [
            "teh, Space, fixed, the, the letters leave no doubt, or it is a common slip", "NASA, Space, left, -, all capitals", "Jonhson, Space, left, -, a capital at the front: it may be a name",
            "brknn, Space, left, -, in the personal dictionary, or put back since WriteRight was started", "iPhoen, ,, left, -, a capital inside the word",
            "kubectl, Space, left, -, the name of a tool",
        ])
        XCTAssertEqual(try desk.box.told("word", fields: ["plainWords"]).first, "4")
        XCTAssertEqual(
            try desk.box.told("fix", fields: ["by", "from", "to", "takenBack", "typed", "at", "app", "id"]),
            ["the typo fixer, teh, the, eh, he, Space, Notes, com.example.notes"]
        )
    }

    /// Fails without: the candidates, the answer of the model and its time.
    func testWhatTheModelSaid() throws {
        for (verdict, said, why) in [
            (WordChoiceVerdict.notSure, "not sure", "the model is not sure"), (.sure("house"), "sure of house", "-"),
            (.gaveUp, "no answer in time", "the model did not answer in time, and the letters leave a doubt"),
        ] {
            let desk = try DebugLogDesk(self)
            desk.typist.corrector.wordJudge = ScriptedJudge(confirm: { _, _, _ in verdict }) { _, _ in
                usleep(2_000)
                return verdict
            }
            desk.typist.type("We went back to the hous ")
            let line = try XCTUnwrap(desk.box.lines("word").first)
            XCTAssertEqual(line["word"] as? String, "hous")
            XCTAssertEqual(line["model"] as? String, said)
            XCTAssertEqual(line["why"] as? String ?? "-", why)
            XCTAssertTrue(try XCTUnwrap(line["couldBe"] as? [String]).contains("house"))
            XCTAssertGreaterThanOrEqual(try XCTUnwrap(line["modelMs"] as? Double), 2)
        }
    }

    /// Fails without: the line of Delete, and the reason of a word that stands where it was put back.
    func testDeleteAndTheWordThatIsTypedAgain() async throws {
        let desk = try DebugLogDesk(self), typist = desk.typist
        typist.type("We saw teh ")
        typist.delete()
        XCTAssertEqual(typist.field, "We saw teh ")
        XCTAssertEqual(try desk.box.told("put back", fields: ["from", "to"]), ["the, teh"])
        // Typed once more in the same place: it was meant so
        let again = try DebugLogDesk(self)
        again.typist.type("We saw teh ")
        again.typist.wait(5)
        again.typist.delete(4)
        again.typist.type("teh ")
        XCTAssertEqual(again.typist.field, "We saw teh ")
        XCTAssertEqual(try words(again).last, "teh, Space, left, -, put back here before")
    }

    /// Fails without: the reason in `noteSkip`, for each of them.
    func testWhyAWordWasHeldBack() throws {
        let desk = try DebugLogDesk(self, app: terminal), typist = desk.typist
        typist.type("git comit -m teh ")
        XCTAssertEqual(try words(desk), Array(repeating: "-, Space, left, -, Looked like a command", count: try words(desk).count))
        XCTAssertFalse(try words(desk).isEmpty)
        let late = try DebugLogDesk(self)
        late.typist.type("We saw ")
        late.typist.nextFixComesTooLate = true
        late.typist.type("teh ")
        XCTAssertEqual(try words(late), ["teh, Space, left, -, The check took too long"])
        XCTAssertEqual(try late.box.lines("fix").count, 0)
    }

    /// Fails without: Return as what ended the word.
    func testReturn() throws {
        let desk = try DebugLogDesk(self)
        desk.typist.type("I have seen teh")
        desk.typist.pressReturn()
        desk.typist.type("teh")
        desk.typist.pressReturn()
        XCTAssertEqual(desk.typist.field, "I have seen the\nteh\n")
        XCTAssertEqual(try words(desk).last, "teh, Return, left, -, Return sends the line, and too little of a sentence stands in front of the word")
        XCTAssertEqual(try words(desk).first, "teh, Return, fixed, the, the letters leave no doubt, or it is a common slip")
        XCTAssertEqual(try desk.box.told("fix", fields: ["at", "to"]), ["Return, the"])
    }

    /// The field offers a list to choose from, and Return takes what is chosen there: the word stays.
    ///
    /// Fails without: `returnMayChoose`.
    func testReturnWhereTheFieldOffersAList() throws {
        let desk = try DebugLogDesk(self)
        desk.typist.offersAList = true
        desk.typist.type("I have seen teh")
        desk.typist.pressReturn()
        XCTAssertEqual(desk.typist.field, "I have seen teh\n")
        XCTAssertEqual(try words(desk), ["teh, Return, left, -, the field offers a list, and Return may choose from it"])
    }

    /// Fails without: `whyFixed`, and each of its reasons.
    func testWhyAWordWasFixedWithoutTheModel() throws {
        for (typed, field, line) in [
            ("maybe ", "Maybe ", "maybe, Space, fixed, Maybe, a capital at the start of the sentence"),
            ("teh ", "The ", "teh, Space, fixed, The, the letters leave no doubt, or it is a common slip"),
            ("We said i ", "We said I ", "i, Space, fixed, I, the word I has a capital"),
            ("We met on monday ", "We met on Monday ", "monday, Space, fixed, Monday, a name that is written with a capital"),
            ("i'm ", "I'm ", "i'm, Space, fixed, I'm, the word I has a capital"),
            ("We use iphone ", "We use iPhone ", "iphone, Space, fixed, iPhone, a name that is written with a capital"),
            ("We said hELLO ", "We said hello ", "hELLO, Space, fixed, hello, Caps Lock was on"),
        ] {
            let desk = try DebugLogDesk(self)
            desk.typist.type(typed)
            XCTAssertEqual(desk.typist.field, field)
            XCTAssertEqual(try words(desk), [line])
        }
    }

    /// A slip with a mark behind it, around it or inside it. Each has one line, and a word that is right has none.
    ///
    /// Fails without: the words of `.noWord` in `isPlain`, `wasFinishedBefore`, or `markAtIt`.
    func testASlipWithAMark() async throws {
        let mark = "a mark right in front of it or behind it: left to the check of the sentence", letters = "not only letters"
        let desk = try DebugLogDesk(self)
        await desk.type("We went there (teh) and (then) saw \"iPhoen\" well-konwn well-known NASA, don\u{2019}t 24/7 (1) ")
        await desk.wait(1)
        XCTAssertEqual(try words(desk), [
            "(teh), Space, left, -, \(mark)", "\"iPhoen\", Space, left, -, \(mark)", "well-konwn, Space, left, -, \(letters)", "NASA, ,, left, -, all capitals",
        ])
        let inTerminal = try DebugLogDesk(self, app: terminal)
        await inTerminal.type("have you seen that hous, or not, and teh? ")
        await inTerminal.wait(1)
        XCTAssertEqual(try words(inTerminal), ["hous, Space, left, -, no model to ask, and the letters leave a doubt", "teh, Space, fixed, the, the letters leave no doubt, or it is a common slip"])
        // Where it is no word of a sentence it is looked at with its mark
        let inAList = try DebugLogDesk(self, app: terminal)
        await inAList.type("hous, teh, (teh) and ")
        await inAList.wait(1)
        XCTAssertEqual(try words(inAList).first, "hous,, Space, left, -, \(mark)")
    }

    /// Fails without: the notes of the second look, and who made the fix.
    func testTheSecondLook() throws {
        final class Reader: ReplyReading {
            var isReady = true, serverStart = "1", sure = 0.9
            var secondLook: SecondLook.Limits? = SecondLook.Limits(none: 0.5, some: 0.6, much: 0.9, split: 0.8)
            func reply(to word: SecondLook.Word, deadline: DispatchTime) -> SecondLook.Reply? {
                word.typed == "compnies" ? .init(pieces: [.init(text: " companies", logprob: log(sure)), .init(text: " there", logprob: -1)], isWhole: true) : nil
            }
        }
        for (sure, done, why) in [(0.9, "fixed", "-"), (0.2, "left", "the model is not sure")] {
            let desk = try DebugLogDesk(self), reader = Reader()
            reader.sure = sure
            desk.typist.corrector.wordJudge = ScriptedJudge(confirm: { _, _, _ in .notSure }) { _, _ in .notSure }
            desk.typist.secondLook = SecondLook(reader: reader, pauseAfterFailure: 0)
            desk.typist.type("We met the compnies there ")
            XCTAssertEqual(try words(desk), ["compnies, Space, left, -, the model is not sure"])
            XCTAssertEqual(
                try desk.box.told("second look", fields: ["word", "behindIt", "reply", "model", "done", "why", "sure", "needed"]),
                ["compnies, there, companies there, companies, \(done), \(why), \(sure), 0.5"]
            )
            if sure > 0.5 {
                // Put back, gone back to and typed again: the model says the same, and it stays
                desk.typist.delete()
                XCTAssertEqual(desk.typist.field, "We met the compnies there ")
                desk.typist.type("now ")
                desk.typist.delete("compnies there now ".count)
                desk.typist.type("compnies there ")
                XCTAssertEqual(desk.typist.field, "We met the compnies there ")
                XCTAssertEqual(try words(desk).last, "compnies, Space, left, -, put back here before")
            }
            XCTAssertEqual(try desk.box.told("fix", fields: ["by", "from", "to"]), sure > 0.5 ? ["the second look, compnies there, companies there"] : [])
        }
    }

    // MARK: What stays out

    /// A word is written when it is known to stand on screen, and not before.
    ///
    /// Fails without: the waiting in `DebugLog.finish`, or the look at the text in `settle`.
    func testAWordWaitsUntilItIsSeenOnScreen() async throws {
        let desk = try DebugLogDesk(self)
        desk.typist.type("We met Jonhson ")
        XCTAssertEqual(try words(desk), [])
        desk.box.log.fieldShows("what is typed here")
        desk.box.log.settle(with: "somebody else's text", typed: desk.typist.buffer.text)
        XCTAssertEqual(try words(desk), [])
        // The check of the sentence has read it in the field
        desk.begin()
        await desk.wait(1)
        XCTAssertEqual(try words(desk), ["Jonhson, Space, left, -, a capital at the front: it may be a name"])
    }

    /// A terminal shows nothing at a password prompt, and the keys are seen all the same. Nothing of them is in the file: not a word that
    /// looks like a slip, not one the fixer left by itself, not one that stands in the next line that is seen.
    ///
    /// And there is one line for all of them: one for each would tell how many words there are.
    ///
    /// Fails without: the waiting, or the look at the record of keys in `settle`, or `isFirstInARow`.
    func testAHiddenPrompt() async throws {
        let desk = try DebugLogDesk(self, app: terminal), typist = desk.typist
        typist.terminalShowsItsText = false
        await desk.type("sudo ls\n")
        await desk.type("teh Zyxwv Quuxly teh ")
        await desk.wait(6)
        await desk.type("adn teh ")
        await desk.wait(6)
        await desk.type("teh ")
        await desk.wait(1)
        typist.pressReturn()
        typist.terminalShowsItsText = true
        typist.field = ""
        await desk.type("we have seen teh Zyxwvs on the way home ")
        await desk.wait(1)
        desk.box.log.switchOff()
        let text = desk.box.text
        for word in ["Quuxly", "\"Zyxwv\"", "sudo"] { XCTAssertFalse(text.contains(word), word) }
        XCTAssertTrue(text.contains("Zyxwvs"))
        XCTAssertEqual(try words(desk).filter { $0.contains("Typed words were not on screen") }, ["-, Space, left, -, Typed words were not on screen"])
    }

    /// A terminal that does not let other apps read its text. WriteRight takes what is typed there for ordinary typing unless a command that
    /// asks for a password came before: good enough for a model on this Mac, and not for a file.
    ///
    /// Fails without: `hides` in front of each of the lines.
    func testATerminalThatCannotBeRead() async throws {
        let desk = try DebugLogDesk(self, app: terminal), typist = desk.typist
        typist.terminalShowsItsText = false
        desk.replies = ["We have seen the Zyxwv here and she go home": "We have seen the Zyxwv here and she goes home"]
        await desk.type("We have seen teh Zyxwv here and she go home")
        await desk.wait(1)
        typist.type(" teh ")
        typist.delete()
        desk.box.log.applied("she go home", "she goes home", .done)
        desk.box.log.byItself("she go home", "she goes home")
        desk.box.log.onScreen(false, card: false, message: "WriteRight does not know “Zyxwv”")
        desk.box.log.switchOff()
        let text = desk.box.text
        for word in ["teh", "Zyxwv", "goes", "seen"] { XCTAssertFalse(text.contains(word), word) }
        XCTAssertEqual(typist.fixes.count, 2)
        XCTAssertEqual(try desk.box.told("word", "fix", "put back", "by itself", "check", fields: ["kind", "by", "done"]), [
            "word, -, fixed", "fix, the typo fixer, -", "check, -, offered", "word, -, fixed", "fix, the typo fixer, -", "put back, -, -",
            "fix, a click on the suggestion, -", "by itself, -, fixed",
        ])
        XCTAssertTrue(try desk.box.lines("fix").allSatisfy { ($0["note"] as? String)?.hasPrefix("no words") == true })
    }

    /// The model is still answering when the log is switched off and deleted. Its line must not make a new file.
    ///
    /// Fails without: `isOn` in `write`.
    func testACheckThatEndsAfterwardsWritesNothing() async throws {
        let desk = try DebugLogDesk(self)
        desk.modelTakes = 5
        await desk.type("We have seen the boat and she go home")
        await desk.wait(1)
        desk.box.log.switchOff()
        desk.box.log.deleteFile()
        await desk.wait(6)
        desk.box.log.flush()
        XCTAssertFalse(desk.box.log.hasFile)
    }

    /// What was typed in one app is not written because another one shows the same.
    ///
    /// Fails without: the app in `settle`.
    func testAWordWaitsForItsOwnApp() throws {
        let desk = try DebugLogDesk(self)
        desk.typist.type("Zyxwv ")
        desk.box.app = (name: "Chat", id: "com.example.chat")
        desk.box.log.fieldShows("what is typed here")
        desk.box.log.settle(with: "Zyxwv is here", typed: "Zyxwv is here")
        desk.box.log.switchOff()
        XCTAssertFalse(desk.box.text.contains("Zyxwv"))
    }

    /// Fails without: what `WritingRhythm.time(ofEvent:)` does about a time that cannot be right.
    func testHowLongTheKeyWaited() throws {
        let box = try DebugLogBox(self), now = UInt64(ProcessInfo.processInfo.systemUptime * 1_000_000_000)
        for time in [now - 40_000_000, 0, now / 41, now + 60_000_000_000] {
            box.log.keyPressed(at: time)
            box.log.fixed(LiveFix(word: "teh", meant: "the"))
        }
        let waited = try box.lines("fix").map { $0["keyWaitedMs"] as? Int }
        XCTAssertEqual(waited.count, 4)
        XCTAssertTrue((40..<1_000).contains(waited[0] ?? 0), "\(waited)")
        XCTAssertEqual(Array(waited.dropFirst()), [nil, nil, nil])
    }

    /// The answer comes when another app is in front. The line is about the one the sentence was typed in.
    ///
    /// Fails without: `began` in `writeTyped`, and what the check noted when it read its text.
    func testACheckBelongsToTheAppItBeganIn() async throws {
        for isBlind in [false, true] {
            let box = try DebugLogBox(self)
            box.app = (name: "Terminal", id: terminal)
            box.log.terminalShows(isBlind ? nil : "% She go home now", typed: "She go home now")
            let check = try XCTUnwrap(box.log.check(typed: "She go home now"))
            check.read(.sentence("She go home now", ()))
            _ = try await check.asks("She go home now") { () async throws -> GrammarCheckResult? in nil }
            box.app = (name: "Chat", id: "com.example.chat")
            box.log.fieldShows("what is typed here")
            check.isOver(wasGivenUp: false)
            let line = try XCTUnwrap(box.lines("check").last)
            XCTAssertEqual(line["id"] as? String, terminal)
            XCTAssertEqual(line["text"] as? String, isBlind ? nil : "She go home now")
        }
    }

    /// The word of the password is in the text that is seen next as well.
    ///
    /// Fails without: the look at the record of keys in `settle`.
    func testAPasswordWithAWordOfTheNextLine() throws {
        let box = try DebugLogBox(self), fixer = FastTypoCorrector()
        func types(_ text: String) {
            box.log.word(text, endedBy: " ", fixer: fixer)
            fixer.debugWord?.stays(.allCapitals)
            box.log.wordStays()
        }
        types("SESAME")
        box.now += 1
        box.log.settle(with: "I like SESAME bread", typed: "I like SESAME bread")
        box.log.switchOff()
        XCTAssertFalse(box.text.contains("SESAME"))
        XCTAssertEqual(try box.lines().last?["wordsNotSeenOnScreen"] as? Bool, true)
    }

    /// Fails without: `forgetWaiting`.
    func testAWordDoesNotWaitForLong() throws {
        let desk = try DebugLogDesk(self)
        desk.typist.type("We met Jonhson ")
        desk.box.now += DebugLog.longestWait + 1
        desk.box.log.timePasses()
        desk.box.log.fieldShows("what is typed here")
        desk.box.log.settle(with: "We met Jonhson", typed: desk.typist.buffer.text)
        desk.box.log.switchOff()
        XCTAssertFalse(desk.box.text.contains("Jonhson"))
    }

    /// Fails without: `mostWaiting`.
    func testNotManyWordsWait() throws {
        let desk = try DebugLogDesk(self)
        let names = "abcdefghijklmnopqrstuvwxyzabcdefgh".enumerated().map { "Zq\($1)\($0 < 26 ? "x" : "w")k" }
        desk.typist.type(names.joined(separator: " ") + " ")
        desk.box.log.fieldShows("what is typed here")
        desk.box.log.settle(with: names.joined(separator: " "), typed: desk.typist.buffer.text)
        desk.box.log.switchOff()
        XCTAssertEqual(names.count, 34)
        XCTAssertEqual(try desk.box.lines("word").compactMap { $0["word"] as? String }, Array(names.suffix(DebugLog.mostWaiting)))
        XCTAssertEqual(try desk.box.lines("word").first?["wordsNotSeenOnScreen"] as? Bool, true, "that there were some, and not how many")
    }

    /// A password field that does not switch secure keyboard entry on: its text cannot be read.
    func testAPasswordField() async throws {
        let desk = try DebugLogDesk(self), typist = desk.typist
        desk.endsAt = .secureField
        for key in "teh Zyxwv teh " {
            await desk.type(String(key))
            typist.field = ""
        }
        await desk.wait(1)
        desk.box.log.switchOff()
        for word in ["teh", "Zyxwv"] { XCTAssertFalse(desk.box.text.contains(word), word) }
        XCTAssertTrue(try words(desk).contains("-, Space, left, -, Text could not be read back"))
        XCTAssertEqual(try desk.box.told("no check", fields: ["why"]), ["a password field"])
    }

    /// Paused in this app, WriteRight paused, or secure keyboard entry on.
    ///
    /// Fails without: the look at `isLeftAlone` in `word` and in `writeTyped`.
    func testWhereWriteRightIsPaused() async throws {
        let desk = try DebugLogDesk(self)
        desk.typist.isLeftAlone = true
        desk.box.isLeftAlone = true
        await desk.type("teh Zyxwv teh ")
        // And where a key gets through all the same: the switch was thrown while it was on its way
        desk.typist.isLeftAlone = false
        await desk.type("teh Zyxwv teh ")
        let log = desk.box.log
        log.putBack("the", "teh")
        log.applied("teh cat", "the cat", .done)
        log.byItself("teh cat", "the cat")
        log.onScreen(true, card: false, message: "WriteRight does not know “teh”")
        _ = try await log.askedFor("teh cat") { nil }
        await desk.wait(1)
        log.noCheck("paused")
        desk.box.isLeftAlone = false
        XCTAssertFalse(desk.typist.fixes.isEmpty)
        let written = desk.box.text.split(separator: "\n").filter { !$0.contains("\"kind\":\"start\"") }.joined()
        for word in ["teh", "Zyxwv", "the"] {
            XCTAssertNil(written.range(of: "\\b\(word)\\b", options: .regularExpression), word)
        }
        XCTAssertEqual(try desk.box.told("no check", fields: ["why", "app"]), ["paused, Notes"], "that nothing is checked is said")
    }

    /// One line every ten seconds would tell how long a hidden line was.
    ///
    /// Fails without: the new time in `isNew`, also when the line is left out.
    func testThatNothingIsCheckedIsSaidOnceHoweverLongSomebodyTypes() async throws {
        let desk = try DebugLogDesk(self)
        for _ in 0..<8 {
            desk.box.log.noCheck("not on screen")
            await desk.wait(4)
        }
        XCTAssertEqual(try desk.box.told("no check", fields: ["why"]), ["not on screen"])
        await desk.wait(7)
        desk.box.log.noCheck("not on screen")
        XCTAssertEqual(try desk.box.told("no check", fields: ["why"]), ["not on screen", "not on screen"], "after a while without it, it is news again")
    }

    // MARK: Sentences

    /// Fails without: the notes of what was sent, what came back, each change and the rule behind it, and what was offered.
    func testACheckThatOffersSomething() async throws {
        let desk = try DebugLogDesk(self)
        desk.replies = ["She go to work every day": "She goes to job every day."]
        desk.doubts = ["job": 0.1]
        await desk.type("She go to work every day")
        await desk.wait(1)
        XCTAssertEqual(desk.shown, ["She goes to work every day."])
        let line = try XCTUnwrap(desk.box.lines("check").last)
        XCTAssertEqual(line["text"] as? String, "She go to work every day")
        XCTAssertEqual(line["reply"] as? String, "She goes to job every day.")
        XCTAssertEqual(line["offered"] as? String, "She goes to work every day.")
        XCTAssertEqual(line["done"] as? String, "offered")
        XCTAssertEqual(line["modelMs"] as? Int, 63)
        XCTAssertNil(line["sent"], "it is the text itself")
        let changes = try XCTUnwrap(line["changes"] as? [[String: Any]]).map { change in
            ["from", "to", "done", "why", "sure"].map { "\(change[$0] ?? "-")" }.joined(separator: ", ")
        }
        XCTAssertTrue(changes.contains { $0.hasPrefix("go, goes, let through, ") && $0.hasSuffix(", 1") }, "\(changes)")
        XCTAssertTrue(changes.contains("work, job, held back, the model was not sure enough, 0.1"), "\(changes)")
        XCTAssertEqual(try desk.box.told("sign", fields: ["underlined", "badge"]), ["1, above the field"])
    }

    /// How many checks were given up is how many keys were pressed, also at a password prompt. So it is not in the file.
    ///
    /// Fails without: the note of the checks nobody was asked for, or the line of one that was given up when the text was out.
    func testAKeyGivesTheCheckUp() async throws {
        let desk = try DebugLogDesk(self)
        desk.modelTakes = 0.5
        await desk.type("I like the way ")
        await desk.wait(0.3)
        await desk.type("it is")
        XCTAssertEqual(try desk.box.told("check", fields: ["text", "done", "reply", "offered"]), [
            "I like the way, given up: the next key, a click or another app came first, -, -",
        ])
        desk.box.log.switchOff()
        XCTAssertTrue(desk.box.text.contains("\"checksGivenUpBefore\":true"))
        XCTAssertNil(desk.box.text.range(of: #""checksGivenUpBefore":\d"#, options: .regularExpression))
    }

    /// A right reply that is thrown away as a whole makes no line for its changes. So it is said why.
    ///
    /// Fails without: each of the calls of `DebugCheck.drops`, and the reason in the line.
    func testWhyAWholeReplyWasThrownAway() async throws {
        for (typed, reply, why) in [
            ("Pls adv", "Please advise", "it is too long or too short for the same text put right"),
            ("We go home at nine and rest", "Bananas are yellow fruit we like", "too few words of the text are in it"),
            ("She go home now", "She goes home\nnow", "it has a line break or an invisible character that the text does not have"),
            ("She go home now", "Sure, she goes home now", "it reads like an answer"),
            ("She go home now", " ", "it was empty"),
            ("She go home now", "She goes home now", "it was cut off"),
            ("She go home now", "She goes home now", "it is not known how sure the model was of each word"),
            ("She go home now", "She goes home now", nil), ("She goes home now", "She goes home now", nil), ("She goes home now", "\"She goes home now\"", nil),
        ] as [(String, String, String?)] {
            let desk = try DebugLogDesk(self)
            desk.typist.settings.liveTypoAutoCorrect = false
            desk.replies = [typed: reply]
            desk.isCutOff = why == "it was cut off"
            desk.saysHowSure = why?.hasPrefix("it is not known") != true
            await desk.type(typed)
            await desk.wait(1)
            let line = try XCTUnwrap(desk.box.lines("check").last)
            XCTAssertEqual(line["why"] as? String, why.map { "the whole reply was thrown away: " + $0 }, "\(typed) → \(reply)")
            XCTAssertEqual(line["done"] as? String, why == nil && typed != reply && !reply.hasPrefix("\"") ? "offered" : "nothing to offer")
        }
    }

    /// Nothing to offer: because the model found nothing, because it was asked before, or because no answer came.
    ///
    /// Fails without: `knowsTheAnswer`.
    func testNothingToOfferIsThreeThings() async throws {
        let box = try DebugLogBox(self), answers = SentenceAnswers(), text = "All is well here"
        let conditions = SentenceAnswers.Conditions(engine: .measuredModel(.compactReader), serverKey: "1", personalDictionary: [], ignoredWords: [])
        for answer in [text, text, nil] {
            if answer == nil { answers.forget() }
            _ = try await box.log.askedFor(text) {
                try await answers.answer(to: text, under: conditions, mayKeep: { true }) {
                    (answer: try await GrammarProofreader.suggestion(for: text, engine: conditions.engine, personalDictionary: [], typoFixer: { $0 }) { _, _ in
                        answer.map { .init(content: $0, finishReason: "stop", latencyMs: 63, pieces: nil) }
                    }, mayGetBetter: false)
                }
            }
        }
        XCTAssertEqual(try box.told("check", fields: ["done"]), ["nothing to offer", "nothing to offer, as at the last check of this text", "the model did not answer"])
    }

    /// Fails without: the reasons why no text is read and why no check begins.
    func testWhyNoSentenceIsChecked() async throws {
        for (step, why) in [
            (DebugCheck.Step.app, "paused in this app, or it is WriteRight itself"), (.commandLine, "a command line"),
            (.onScreen, "too little text, it could not be seen on screen, or the field is not one for text"), (.dismissed, "a suggestion for this sentence was dismissed"),
        ] {
            let desk = try DebugLogDesk(self)
            desk.endsAt = step
            await desk.type("some words")
            await desk.wait(1)
            XCTAssertEqual(try desk.box.told("no check", fields: ["why"]), [why])
            XCTAssertFalse(desk.box.text.contains("some words"))
        }
        let short = try DebugLogDesk(self)
        await short.type("ok")
        await short.wait(1)
        XCTAssertEqual(try short.box.told("no check", fields: ["why"]), ["too short to check"])

        let box = try DebugLogBox(self)
        for _ in 0..<5 { box.log.checksNeed(permission: true, isEnabled: true, suggestions: true, model: false) }
        box.log.checksNeed(permission: true, isEnabled: true, suggestions: false, model: false)
        box.log.checksNeed(permission: true, isEnabled: false, suggestions: false, model: false)
        box.log.checksNeed(permission: false, isEnabled: true, suggestions: true, model: true)
        box.log.checksNeed(permission: true, isEnabled: true, suggestions: true, model: true)
        XCTAssertEqual(try box.told("no check", fields: ["why"]), [
            "the model is not ready", "suggestions are switched off in Settings", "WriteRight is switched off", "WriteRight does not have the Accessibility permission",
        ], "once each, not with every key")
    }

    /// Fails without: each of the ends of a check.
    func testOtherEndsOfACheck() async throws {
        let desk = try DebugLogDesk(self)
        await desk.type("All is well here")
        await desk.wait(1)
        XCTAssertEqual(try desk.box.told("check", fields: ["text", "done", "reply"]), ["All is well here, nothing to offer, the same text"])

        // There was an answer, and at the look before it would be shown the sentence had been dismissed
        let box = try DebugLogBox(self), check = try XCTUnwrap(box.log.check(typed: ""))
        check.read(.sentence("She go home", ()))
        _ = try await check.asks("She go home") { GrammarCheckResult(original: "She go home", corrected: "She goes home", latencyMs: 5) }
        DebugCheck.$current.withValue(check) { DebugCheck.looks(at: .dismissed) }
        check.read(SentenceCheck.Look<Void>.leaveAlone)
        check.isOver(wasGivenUp: false)
        XCTAssertEqual(try box.told("check", fields: ["done", "offered"]), ["answered and not shown: a suggestion for this sentence was dismissed, She goes home"])

        // The app was told to show it, and did not (`EventTapController.show`)
        let other = try XCTUnwrap(box.log.check(typed: ""))
        other.read(.sentence("She go home", ()))
        _ = try await other.asks("She go home") { GrammarCheckResult(original: "She go home", corrected: "She goes home", latencyMs: 5) }
        other.shows()
        DebugCheck.$current.withValue(other) { DebugCheck.doesNotShow(because: .picture) }
        other.isOver(wasGivenUp: false)
        XCTAssertEqual(try box.told("check", fields: ["done"]).last, "answered and not shown: it would take a picture or a mention out of the text")

        // Somebody asked, and the model could not be reached
        struct Broken: LocalizedError { var errorDescription: String? { "the server did not answer." } }
        _ = try? await box.log.askedFor("They was here") { throw Broken() }
        XCTAssertEqual(try box.told("check", fields: ["text", "askedFor", "done", "problem"]).last, "They was here, 1, the model could not be asked, the server did not answer.")
    }

    // MARK: Signs and fixes

    /// Fails without: the line when something goes, its time, and nothing while nothing changes.
    func testWhatCameAndWentOnScreen() throws {
        let box = try DebugLogBox(self), log = box.log
        log.onScreen(false, card: false, message: nil)
        log.signs(underlines: 2, badge: nil)
        log.onScreen(true, card: false, message: nil)
        log.onScreen(true, card: false, message: nil)
        box.now += 1.5
        log.onScreen(true, card: true, message: nil)
        box.now += 0.5
        log.onScreen(false, card: false, message: "Fixed")
        box.now += 1.2
        log.onScreen(false, card: false, message: nil)
        XCTAssertEqual(try box.told("sign", fields: ["came", "went", "underlined", "badge", "message", "shownMs"]), [
            "a suggestion, -, 1, no place found, -, -", "the card, -, -, -, -, -", "-, the suggestion, -, -, -, 2000", "-, the card, -, -, -, 500",
            "a message, -, -, -, Fixed, -", "-, the message, -, -, -, 1200",
        ])
    }

    /// Fails without: who it was, for each of them.
    func testWhoPutASuggestionIn() throws {
        let box = try DebugLogBox(self), log = box.log
        log.suggestionIsTaken(by: .optionTab)
        log.applied("She go home", "She goes home", .done)
        log.applied("She go home", "She goes home", .done)
        log.applied("She go home", "She goes home", .untouched, by: .askedFor)
        log.applied("She go home", "She goes home", .partly)
        XCTAssertEqual(try box.told("fix", fields: ["by", "takenBack", "typed", "done"]), [
            "Option-Tab or Option-Shift-Space, _home, es_home, -", "a click on the suggestion, _home, es_home, -",
            "Option-Shift-Space or the menu, _home, es_home, not put in: copied to the clipboard",
            "a click on the suggestion, _home, es_home, only a part of it went in: all of it is on the clipboard",
        ].map { $0.replacingOccurrences(of: "_", with: " ") })
    }

    /// The place for a sentence that is put right without anybody asking.
    func testASentenceThatIsFixedByItself() throws {
        let box = try DebugLogBox(self)
        box.log.byItself("She go home", "She goes home")
        box.log.byItself("She go home", "She goes home", leftBecause: "the cursor had moved")
        XCTAssertEqual(try box.told("by itself", fields: ["done", "from", "to", "why"]), [
            "fixed, She go home, She goes home, -", "left, She go home, She goes home, the cursor had moved",
        ])
    }

    /// Fails without: the line for what is not looked at, for a while.
    func testWhatIsNotLookedAt() throws {
        let box = try DebugLogBox(self)
        for reason in SkipReason.allCases where !reason.isAboutAWord { box.log.left(reason) }
        XCTAssertEqual(try box.told("left", fields: ["why"]), ["Secure keyboard entry was on", "Input method was active", "Key listener was restarted"])
    }

    // MARK: What it costs

    /// What the key path waits for. The file is written on a queue of its own.
    ///
    /// Fails when a line is put together or written on the main thread.
    func testALineCostsTheKeyPathNextToNothing() throws {
        let box = try DebugLogBox(self), fixer = FastTypoCorrector(), sentence = String(repeating: "we have seen it ", count: 15) + "teh"
        func median(_ times: [Double]) -> Double { times.sorted()[times.count / 2] }
        func microseconds(_ work: () -> Void) -> Double {
            let start = DispatchTime.now().uptimeNanoseconds
            work()
            return Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000
        }
        let fixed = (0..<500).map { _ in
            microseconds {
                box.log.keyPressed(at: 1)
                box.log.word(sentence, endedBy: " ", fixer: fixer)
                fixer.debugWord?.reads(sentence)
                box.log.fixed(LiveFix(word: "teh", meant: "the"))
            }
        }
        let screen = String(repeating: "we have seen it ", count: 375)
        let looked = (0..<50).map { _ in microseconds { box.log.terminalShows(screen, typed: sentence) } }
        let left = (0..<500).map { _ in
            microseconds {
                box.log.word(sentence, endedBy: " ", fixer: fixer)
                fixer.debugWord?.stays(.allCapitals)
                box.log.wordStays()
            }
        }
        box.log.switchOff()
        let off = (0..<500).map { _ in
            microseconds {
                box.log.word(sentence, endedBy: " ", fixer: fixer)
                box.log.wordStays()
            }
        }
        print(String(format: "debug log, µs on the main thread: a fix %.1f, a word that was left %.1f, a look at a terminal %.0f, off %.2f", median(fixed), median(left), median(looked), median(off)))
        // (Without the optimizer. With it, it is some nine times as fast.)
        XCTAssertLessThan(median(looked), 20_000)
        XCTAssertLessThan(median(fixed), 100)
        XCTAssertLessThan(median(left), 100)
        XCTAssertLessThan(median(off), 5)
    }
}
