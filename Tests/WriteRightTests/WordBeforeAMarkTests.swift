import XCTest
@testable import WriteRightCore

/// In a terminal only Space and Return end a word. What is made of one that has its closing mark by then: "befroe?", "tommorow,".
final class WordBeforeAMarkTests: XCTestCase {
    private func typist(app: String = "com.apple.Terminal", guarded: Bool = true) throws -> Typist {
        let name = "writeright-mark-\(UUID().uuidString)", defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        let typist = Typist(settings: AppSettings(defaults: defaults), app: app)
        typist.settings.smartTerminalCommandGuard = guarded
        return typist
    }

    private func typed(_ text: String, app: String = "com.apple.Terminal", guarded: Bool = true) throws -> String {
        let typist = try typist(app: app, guarded: guarded)
        typist.type(text)
        XCTAssertEqual(typist.buffer.text, typist.field, "the record of what was typed is what stands there")
        return typist.field
    }

    private func marks(_ text: String) -> String { WordBeforeAMark.marks(endOf: text) }

    // MARK: At the keys

    /// Fails without: `WordBeforeAMark` in the decision at Space.
    func testAWordIsFixedBehindItsMark() throws {
        for (text, right) in [
            ("did we do this befroe? ", "did we do this before? "),
            ("we leave tommorow, and then ", "we leave tomorrow, and then "),
            ("we leave tommorow. ", "we leave tomorrow. "),
            ("do not do taht! ", "do not do that! "),
            ("this is the probelm: ", "this is the problem: "),
            ("is it realy??? ", "is it really??? "),
            ("well, you konw... ", "well, you know... "),
            ("thansk, that is fine ", "thanks, that is fine "),
            ("so can i? ", "so can I? "),
            ("no, they dont. ", "no, they don't. "),
            ("we saw it (befroe, you know) ", "we saw it (before, you know) "),
        ] {
            XCTAssertEqual(try typed(text), right)
            // As everywhere else, where the mark itself ends the word
            XCTAssertEqual(try typed(text, app: "com.example.chat").lowercased(), right.lowercased())
        }
        // Nothing happens at the mark itself: it may be the beginning of a name
        XCTAssertEqual(try typed("we saw teh.txt and befroe?"), "we saw teh.txt and befroe?")
    }

    /// The mark is taken back with the word and typed again, and Delete right behind it puts both back as they were.
    ///
    /// Fails without: the marks in `LiveFix.behind`, and the learner told of the line as it was at the end of the word (`earlier`).
    func testDeletePutsTheWordBackForGood() throws {
        let typist = try typist()
        typist.type("we met at the restaraunt? ")
        XCTAssertEqual(typist.field, "we met at the restaurant? ")
        XCTAssertEqual(typist.fixes, ["restaraunt>restaurant"], "the history names the word without its mark")
        XCTAssertEqual(typist.lastKeys?.back, "restaraunt?")
        XCTAssertEqual(typist.lastKeys?.typed, "restaurant?")
        typist.delete()
        XCTAssertEqual(typist.field, "we met at the restaraunt? ")
        XCTAssertEqual(typist.buffer.text, "we met at the restaraunt? ")
        typist.type("Or where ")
        XCTAssertEqual(typist.field, "we met at the restaraunt? Or where ")
    }

    /// Fails without: `earlier` in the decision at Space, for a line nobody could compare with the screen.
    func testNothingIsLearnedFromALineNobodySaw() throws {
        for (shown, learned) in [(true, ["compnies"]), (false, [])] {
            let typist = try typist()
            typist.corrector.wordJudge = ScriptedJudge { words, _ in words.contains("companies") ? .sure("companies") : .notSure }
            typist.terminalShowsItsText = shown
            typist.type("we met the compnies, ")
            XCTAssertEqual(typist.fixes.count, 1)
            typist.delete()
            typist.type("and ")
            XCTAssertEqual(typist.learned, learned)
        }
    }

    /// Return sends the line, so the rules for the word in front of it hold (`WordBeforeReturn`).
    ///
    /// Fails without: `WordBeforeAMark` in the decision at Return.
    func testReturn() throws {
        for (text, right) in [
            ("did we do this befroe?", "did we do this before?"),
            ("please put it on the calender.", "please put it on the calendar."),
            ("I do not want taht!", "I do not want that!"),
            // No sentence, or a command
            ("Open calender?", "Open calender?"), ("calender.", "calender."), ("deploy staging calender!", "deploy staging calender!"),
            ("git commit the calender.", "git commit the calender."), ("while this is not taht:", "while this is not taht:"),
        ] {
            let typist = try typist(guarded: false)
            typist.type(text)
            typist.pressReturn(sendsTheMessage: true)
            XCTAssertEqual(typist.lastLine, right)
            XCTAssertEqual(typist.buffer.lastSubmittedLine, right, "the record of the line is what was sent")
        }
    }

    /// Caps Lock left on: the mark does not end the run of words in capitals.
    ///
    /// Fails without: the word without its mark at the first look, which keeps count of them.
    func testCapsLock() throws {
        XCTAssertEqual(try typed("so WHAT IS THIS? "), "so what is this? ")
    }

    // MARK: What stays

    /// Fails without: each of the conditions in `marks(endOf:)`.
    func testWhatIsNoWordWithItsMark() {
        for text in [
            "see notes.txt", "see notes.txt,", "on host:22", "on host:22,", "it is v1.2.", "with the --al,", "with the -frce.", "in ~/srcs,", "in srcs/,", "e.g.", "i.e.", "and etc.",
            "at ten a.m.", "mr.", "approx.", "...", "and ...", "?", ":)", "ok:)", "xD:", "it is a :p", "the say(\"hi\");", "the teh\".", "the 'teh',", "the teh),", "the teh.,", "the teh..", "the teh?.",
            "the a_teh,", "the teh2,", "the x.", "so do i.", "the i, n", "the i,", "the i:", "", " ", "befroe? ",
        ] {
            XCTAssertEqual(marks(text), "", text)
        }
        for (text, mark) in [("is it teh?", "?"), ("is it (teh?", "?"), ("the \"teh?", "?"), ("it is teh?!", "?!"), ("it is teh....", "...."), ("don't?", "?"), ("so can i?", "?")] {
            XCTAssertEqual(marks(text), mark, text)
        }
    }

    /// Code is typed in a terminal as well, in an editor or behind the prompt of Python.
    ///
    /// Fails without: `standsInASentence`, and the words of Python in it.
    func testCodeAndListsOfNamesStay() throws {
        for line in [
            "import os, teh, adn, sys", "from typing import Lsit, Dcit, adn, x", "teh: 30", "nmae: web", "return teh, adn, x", "fxi: the login", "select teh, adn, x",
            "while this is not taht: pass", "if the door is taht: pass", "with the_file as taht: pass", "const x = taht, y", "foo(teh, adn, x)",
            "insert into teh, adn, x", "adn, x = pairs", "elems, attrs = parse(doc)", "compnies, x = pairs", "form, data = parse(doc)",
            "SELECT a.id FROM teh, adn, x WHERE", "SELECT x INTO teh, adn, x", "print(\"what is\", teh, adn, x)", "log('this is it', teh, adn, x)", "log(f'this is {it}', teh, adn, x)",
        ] {
            let left = try typed(line + " ", guarded: false)
            XCTAssertEqual(left, line + " ")
        }
        XCTAssertEqual(marks("the list: taht,"), ",")
        XCTAssertEqual(marks("thansk,"), ",")
        XCTAssertEqual(marks("compnies,"), "")
        XCTAssertEqual(marks("taht:"), "")
        XCTAssertEqual(marks("import the\nos, thansk,"), "", "the line counts, and not the one above it")
    }

    /// Fails without: the command guard in front, which sees the line with its marks.
    func testTheCommandGuardStaysInFront() throws {
        for line in ["git commit -m wip, teh. ", "ls srcs, teh. ", "cat teh. ", "./run teh, adn. ", "the door is taht; then "] {
            XCTAssertEqual(try typed(line), line)
        }
        XCTAssertEqual(try typed("the door is taht; then ", guarded: false), "the door is that; then ")
    }

    /// Elsewhere the mark has ended the word already, and what stands in the field is not looked at again.
    ///
    /// Fails without: the terminal in `init`.
    func testOnlyInATerminal() {
        var buffer = KeystrokeBuffer(text: "did we do this befroe?", appBundleId: "com.example.chat")
        XCTAssertEqual(WordBeforeAMark(endOf: buffer), WordBeforeAMark(endOf: WordBeforeAMark(endOf: buffer).typed))
        XCTAssertEqual(WordBeforeAMark(endOf: buffer).marks, "")
        XCTAssertEqual(WordBeforeAMark(endOf: buffer).typed, buffer)
        buffer = KeystrokeBuffer(text: buffer.text, appBundleId: "com.apple.Terminal")
        XCTAssertEqual(WordBeforeAMark(endOf: buffer).marks, "?")
        XCTAssertEqual(WordBeforeAMark(endOf: buffer).typed.text, "did we do this befroe")
        XCTAssertEqual(WordBeforeAMark(endOf: buffer).typed.typingRun, buffer.typingRun)
    }

    // MARK: The second look

    private final class Reader: ReplyReading {
        var isReady = true, serverStart = "1"
        var secondLook: SecondLook.Limits? = SecondLook.Limits(none: 0.5, some: 0.6, much: 0.9, split: 0.8)
        private(set) var asked: [String] = []

        func reply(to word: SecondLook.Word, deadline: DispatchTime) -> SecondLook.Reply? {
            asked.append(word.sentence)
            return SecondLook.Reply(pieces: [.init(text: " companies", logprob: -0.01), .init(text: word.behind, logprob: -0.1)], isWhole: true)
        }
    }

    /// The word in front of the last one was left. It gets its second look when that one is finished, with or without a mark, and the mark is
    /// typed again behind the two.
    ///
    /// Fails without: the marks handed on to `secondLook`, in the text that comes back and in the count of the keys.
    func testTheSecondLookAtTheWordInFront() throws {
        for (text, right, keys) in [
            ("we met the compnies here? ", "we met the companies here? ", 21),
            ("we met the compnies there. ", "we met the companies there. ", 23),
            // Two keys more than a terminal is given for it
            ("we met the compnies there... ", "we met the compnies there... ", 0),
        ] {
            let typist = try typist(), reader = Reader()
            typist.corrector.wordJudge = ScriptedJudge(confirm: { _, _, _ in .notSure }) { _, _ in .notSure }
            typist.secondLook = SecondLook(reader: reader, pauseAfterFailure: 0)
            typist.type(text)
            XCTAssertEqual(typist.field, right)
            XCTAssertEqual(typist.buffer.text, right)
            XCTAssertEqual(reader.asked, [String(text.prefix { !".?".contains($0) })], "the model reads the line as it was at the end of the word")
            if let last = typist.lastKeys {
                XCTAssertEqual(LiveFix(word: last.back, meant: last.typed).keys, keys)
                typist.delete()
                XCTAssertEqual(typist.field, text)
            } else {
                XCTAssertEqual(keys, 0)
            }
        }
        // And in front of Return
        let typist = try typist()
        typist.corrector.wordJudge = ScriptedJudge(confirm: { _, _, _ in .notSure }) { _, _ in .notSure }
        typist.secondLook = SecondLook(reader: Reader(), pauseAfterFailure: 0)
        typist.type("we met the compnies there?")
        typist.pressReturn(sendsTheMessage: true)
        XCTAssertEqual(typist.lastLine, "we met the companies there?")
    }

    /// A word that is right costs no more than before, and one that is not costs two keys more for each mark.
    func testTheKeys() throws {
        let typist = try typist()
        typist.type("we leave tommorow, ")
        let keys = try XCTUnwrap(typist.lastKeys), one = LiveFix(word: keys.back, meant: keys.typed)
        XCTAssertEqual(one.keys, LiveFix(word: "tommorow", meant: "tomorrow").keys + 2)
        XCTAssertTrue(one.isTypedSoonEnough(at: .oneByOne(inPieces: false)))
    }

    /// The app's own part, which a test cannot load (see `OverlayCallsTests`).
    ///
    /// Fails without: each of these lines in the app's code.
    func testTheAppDoesWhatTheTypistDoes() throws {
        let app = try RepositoryFiles.code(of: "Sources/WriteRight/EventTapController.swift")
        for (from, to) in [("private func liveCorrection(", "private func placeLeftAlone("), ("private func correctionBeforeReturn(", "private func mayTakeASecondLook(")] {
            let part = try XCTUnwrap(RepositoryFiles.part(of: app, from: from, to: to))
            for line in ["let last = WordBeforeAMark(endOf: buffer)", "let typedText = last.typed.text", ".map { LiveFix($0, behind: last.marks) }", "?? secondLook(in: allowed.text, upTo: last, onScreen: allowed.onScreen, before: latest"] {
                XCTAssertTrue(part.contains(line), line)
            }
        }
        for line in ["learner.earlier(by: last.marks.count) {", "learner.decide(on: allowed.text, buffer: last.typed) {", "in: text, buffer: last.typed, marks: last.marks, asking: $0"] {
            XCTAssertTrue(app.contains(line), line)
        }
    }
}
