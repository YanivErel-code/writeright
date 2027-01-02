import XCTest
@testable import WriteRightCore

/// The last word of a line, which Return sends: when it is fixed first, and when it is not.
final class WordBeforeReturnTests: XCTestCase {
    private func typist(app: String = "com.example.chat", judge: WordChoiceJudge? = nil) throws -> Typist {
        let name = "writeright-return-\(UUID().uuidString)", defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        let typist = Typist(settings: AppSettings(defaults: defaults), app: app)
        typist.corrector.wordJudge = judge
        return typist
    }

    private func sent(_ text: String, in app: String = "com.example.chat", offersAList: Bool = false, judge: WordChoiceJudge? = nil) throws -> String {
        let typist = try typist(app: app, judge: judge)
        typist.offersAList = offersAList
        typist.type(text)
        typist.pressReturn(sendsTheMessage: true)
        XCTAssertEqual(typist.buffer.lastSubmittedLine, typist.lastLine, "the record of the line is what was sent")
        XCTAssertEqual(typist.buffer.text, "")
        return typist.lastLine
    }

    private let terminal = "com.apple.Terminal"

    /// Fails without: the fix in front of Return, in a field and in a terminal, and the corrected line in `lastSubmittedLine`.
    func testReturnFixesTheLastWordOfAMessage() throws {
        for app in ["com.example.chat", terminal] {
            XCTAssertEqual(try sent("Please put it on the calender", in: app), "Please put it on the calendar")
            XCTAssertEqual(try sent("Can you look at teh", in: app), "Can you look at the")
            XCTAssertEqual(try sent("No, that is what they didnt", in: app), "No, that is what they didn't")
            XCTAssertEqual(try sent("Please check the room temprature", in: app), "Please check the room temperature")
        }
        // Nothing to fix, a mark or a space behind the word: Return goes on as ever
        for text in ["Please put it on the calendar", "Please put it on the calendar.", "Please put it on the calendar ", ""] {
            XCTAssertEqual(try sent(text), text)
        }
    }

    /// Return also sends searches, names, answers and choices.
    ///
    /// Fails without: two ordinary words in front on the same line, one of them a word that holds sentences together, a word of letters
    /// only, and the list that is open.
    func testReturnLeavesSearchesNamesAndAnswersAlone() throws {
        for text in ["Calender", "Open calender", "The calender", "Report_2 the calender", "V2 2024 the calender", "Shared family calender", "Green garden calender"] {
            XCTAssertEqual(try sent(text), text)
            XCTAssertEqual(try sent(text, in: terminal), text)
        }
        for word in ["calender2", "2calender", "~/calender", "my-calender", "#calender", "\"calender", "calender_x", "@dana calender", ":cal calender"] {
            let text = "Please put it on the " + word
            XCTAssertEqual(try sent(text), text)
        }
        // Two lines: only what stands in front on the same one counts
        XCTAssertFalse(WordBeforeReturn.mayBeFixed(in: "please put it on the\ncalender"))
        XCTAssertTrue(WordBeforeReturn.mayBeFixed(in: "hello\nplease put it on the calender"))
        // Return may choose from the list, and every key changes what it offers
        XCTAssertEqual(try sent("Please put it on the calender", offersAList: true), "Please put it on the calender")
    }

    /// Fails without: the command guard, also with its switch off, and the word that holds sentences together.
    func testReturnNeverChangesACommand() throws {
        let commands = [
            "git checkout calender", "git commit calender", "cat notes calender", "deploy staging calender", "./run the calender", "ls my notes | grep the calender",
            "npm run build the calender", "/help with the calender", "curl example.com calender",
        ]
        for command in commands {
            for guarded in [true, false] {
                let typist = try typist(app: terminal)
                typist.settings.smartTerminalCommandGuard = guarded
                typist.type(command)
                typist.pressReturn(sendsTheMessage: true)
                XCTAssertEqual(typist.lastLine, command, "the switch is for words in front of a space only")
            }
        }
        // A line that was recalled with an arrow key, and one that is not shown
        let recalled = try typist(app: terminal)
        recalled.arrow(caretAfter: "echo ")
        recalled.type("put the calender")
        recalled.pressReturn()
        XCTAssertEqual(recalled.lastLine, "echo put the calender", "enough words in front: it stays because the line was edited")
        let hidden = try typist(app: terminal)
        hidden.terminalShowsItsText = false
        hidden.type("sudo ls")
        hidden.pressReturn(sendsTheMessage: true)
        hidden.type("this is my calender")
        hidden.pressReturn(sendsTheMessage: true)
        XCTAssertEqual(hidden.lastLine, "this is my calender", "it may be a password")
    }

    /// Fails without: the line of Python in `mayBeFixed`.
    func testReturnNeverChangesALineOfPython() throws {
        for line in ["from numpy import arange", "from bisect import insort", "from the_shop import calender"] {
            XCTAssertEqual(try sent(line, in: terminal), line)
        }
        XCTAssertEqual(try sent("It is from the import calender", in: terminal), "It is from the import calendar")
    }

    /// Fails without: `withoutANewCapital`.
    func testReturnAddsNoCapital() throws {
        for text in ["Ok. thanks", "So do i", "We will see you in june", "That is what im"] {
            XCTAssertEqual(try sent(text), text)
        }
        XCTAssertNil(WordBeforeReturn.withoutANewCapital((3, "her", "Her")))
        // At the start of a sentence: the word is mended and stays small
        XCTAssertEqual(WordBeforeReturn.withoutANewCapital((3, "teh", "The"))?.replacement, "the")
        XCTAssertEqual(WordBeforeReturn.withoutANewCapital((3, "Teh", "The"))?.replacement, "The")
        XCTAssertNil(WordBeforeReturn.withoutANewCapital((2, "im", "I'm")))
        XCTAssertNil(WordBeforeReturn.withoutANewCapital((7, "o tpack", "to pack")), "one word for one word")
    }

    /// ⌫ behind a sent line belongs to the next one. And a word that was put back in this line is not fixed again by Return, which
    /// nobody could take back.
    ///
    /// Fails without: no last fix behind Return, `RejectionMemory.wordCameBack`, and the question for it in `decideBeforeReturn`.
    func testReturnIsNotUndoneAndUndoesNothing() throws {
        let typist = try typist()
        typist.type("Please put it on the calender")
        typist.pressReturn()
        XCTAssertEqual(typist.field, "Please put it on the calendar\n")
        typist.delete()
        XCTAssertEqual(typist.field, "Please put it on the calendar")
        XCTAssertEqual(typist.notices, [])
        XCTAssertEqual(typist.learned, [])

        // ⌫ right behind a fix brings the word back with its space gone
        let other = try self.typist()
        other.type("Please put it on the calender ")
        XCTAssertEqual(other.field, "Please put it on the calendar ")
        other.delete()
        other.delete()
        XCTAssertEqual(other.field, "Please put it on the calender")
        other.pressReturn(sendsTheMessage: true)
        XCTAssertEqual(other.lastLine, "Please put it on the calender")
        // Deleted and typed again
        let again = try self.typist()
        again.type("Please put it on the calender ")
        again.wait(6)
        again.delete(9)
        XCTAssertEqual(again.field, "Please put it on the ")
        again.type("calender")
        again.pressReturn(sendsTheMessage: true)
        XCTAssertEqual(again.lastLine, "Please put it on the calender")
        // The next message is another one
        again.type("So it is on the calender")
        again.pressReturn(sendsTheMessage: true)
        XCTAssertEqual(again.lastLine, "So it is on the calendar")
    }

    /// Return changed the word, the person went back and typed it as before: it was meant so. ⌫ cannot say that here.
    ///
    /// Fails without: `lineFixedByReturn` in `decideBeforeReturn`, and its end in `forgetRecent`.
    func testAWordTypedAgainAfterReturnChangedItStays() throws {
        for app in ["com.example.notes", terminal] {
            let typist = try typist(app: app)
            typist.type("The new library is called calender")
            typist.pressReturn()
            XCTAssertEqual(typist.lastLine, "The new library is called calendar")
            guard app != terminal else { continue }
            for _ in 0..<2 {
                typist.wait(3)
                typist.delete(1 + "calendar".count)
                XCTAssertEqual(typist.field, "The new library is called ")
                typist.type("calender")
                typist.pressReturn()
                XCTAssertEqual(typist.lastLine, "The new library is called calender")
            }
            // Another line is looked at as ever
            typist.type("Please put it on the calender")
            typist.pressReturn()
            XCTAssertEqual(typist.lastLine, "Please put it on the calendar")
        }
        // What was typed is forgotten (the switch in Settings, secure keyboard entry): the line with it
        let typist = try typist()
        typist.type("The new library is called calender")
        typist.pressReturn(sendsTheMessage: true)
        typist.learner.forgetRecent()
        typist.type("The new library is called calender")
        typist.pressReturn(sendsTheMessage: true)
        XCTAssertEqual(typist.lastLine, "The new library is called calendar")
    }

    /// The words of the dictionary stay, and so does everything with the switch off or with an input method.
    func testReturnKeepsToTheSettings() throws {
        let own = try typist()
        own.settings.personalDictionary.insert("calender")
        let off = try typist()
        off.settings.liveTypoAutoCorrect = false
        let method = try typist()
        method.plainKeyboardLayout = false
        for typist in [own, off, method] {
            typist.type("Please put it on the calender")
            typist.pressReturn()
            XCTAssertEqual(typist.lastLine, "Please put it on the calender")
        }
    }

    /// The model is asked as in front of a space. What it does not answer in time goes by the letters, where they leave no doubt, and
    /// in front of Return also where there is no model.
    ///
    /// Fails without: the question, and `.decideForGood` in `correctWord`.
    func testReturnAsksTheModel() throws {
        let typed = "Please check the room temprature", right = "Please check the room temperature"
        for (verdict, last) in [(WordChoiceVerdict.sure("temperature"), right), (.notSure, typed), (.gaveUp, right), (.unavailable, right)] {
            let probe = JudgeProbe(ScriptedJudge(confirm: { _, _, _ in verdict }) { _, _ in verdict })
            XCTAssertEqual(try sent(typed, judge: probe), last, "\(verdict)")
            XCTAssertEqual(probe.confirmed.count, 1)
        }
        // Nobody is asked where nothing may be fixed
        let probe = JudgeProbe(ScriptedJudge(confirm: { _, _, _ in .sure("temperature") }) { _, _ in .sure("temperature") })
        for text in ["Temprature", "Room temprature", right] { XCTAssertEqual(try sent(text, judge: probe), text) }
        XCTAssertEqual(probe.confirmed.count + probe.all.count, 0)
        // The letters leave a doubt about this one
        let space = try typist()
        space.type("Write this code in nodejs ")
        XCTAssertEqual(space.field, "Write this code in nodes ")
        XCTAssertEqual(try sent("Write this code in nodejs"), "Write this code in nodejs")
    }

    // MARK: - The keys

    /// Backspaces, letters, Return, each by itself: 20 ms between two of them in a terminal, and 60 ms in front of Return, which a
    /// program would take for part of a pasted text when it follows a letter within 30 ms. A key pressed meanwhile comes behind Return.
    ///
    /// Fails without: `CorrectionKeys.pauseBeforeReturn` in `pauses`.
    func testInATerminalReturnComesAfterTheLettersAndAPause() {
        typealias Queue = KeyDelivery<String, CorrectionKey>
        for (inTerminal, pace, rest) in [(true, 0.020, 0.060), (false, 0, 0)] {
            var queue = Queue(patience: 0.5), out: [(key: String, at: TimeInterval)] = [], now: TimeInterval = 1
            func take(_ steps: [Queue.Step]) {
                for step in steps {
                    if case .send(let key) = step { out.append((key.text ?? "<", now)) }
                    if case .pass(let event) = step { out.append((event, now)) }
                }
            }
            take(queue.arrive("return", .returnKey, at: now))
            XCTAssertTrue(out.isEmpty, "Return waits")
            let keys = CorrectionKeys.replacing("calender", with: "calendar", layout: [:])
            let pauses = CorrectionKeys.pauses(behind: keys.count, inTerminal: inTerminal, beforeReturn: true)
            XCTAssertTrue(queue.answer(1, with: .replace(zip(keys, pauses).map { .init($0, pauseAfter: $1) }, pace: pace, thenEvent: true), at: now))
            take(queue.arrive("x", .press, at: now))
            while let next = queue.secondsToNextStep(at: now) { now += next; take(queue.steps(at: now)) }
            XCTAssertEqual(out.map(\.key), ["<", "<", "a", "r", "return", "x"])
            let gaps = zip(out, out.dropFirst()).map { $1.at - $0.at }
            for (gap, wanted) in zip(gaps, [pace, pace, pace, rest, 0.020]) { XCTAssertEqual(gap, wanted, accuracy: 1e-9) }
        }
        XCTAssertGreaterThan(CorrectionKeys.pauseBeforeReturn, 0.030)
        XCTAssertEqual(CorrectionKeys.pauses(behind: 3, inTerminal: true, beforeReturn: false), [0.02, 0.02, 0.02])
        XCTAssertEqual(CorrectionKeys.pauses(behind: 0, inTerminal: true, beforeReturn: true), [])
    }

    /// The next line is begun while Return waits for its answer, which may be that there is nothing to fix.
    ///
    /// Fails without: the rest behind Return, after an answer and after none.
    func testTheNextKeyKeepsItsDistanceFromAReturnThatWaited() {
        typealias Queue = KeyDelivery<String, CorrectionKey>
        for answered in [true, false] {
            for (kind, rest) in [(Queue.Kind.returnKey, 0.020), (.question, 0)] {
                var queue = Queue(patience: 0.5), out: [(key: String, at: TimeInterval)] = [], now: TimeInterval = 1
                func take(_ steps: [Queue.Step]) {
                    for step in steps { if case .pass(let event) = step { out.append((event, now)) } }
                }
                take(queue.arrive("return", kind, at: now))
                take(queue.arrive("i", .press, at: now))
                if answered { now += 0.005; XCTAssertTrue(queue.answer(1, with: .pass, at: now)); take(queue.steps(at: now)) }
                while let next = queue.secondsToNextStep(at: now) { now += next; take(queue.steps(at: now)) }
                XCTAssertEqual(out.map(\.key), ["return", "i"])
                XCTAssertEqual(out[0].at, answered ? 1.005 : 1.5, accuracy: 1e-9, "Return itself waits for its answer only")
                XCTAssertEqual(out[1].at - out[0].at, rest, accuracy: 1e-9)
            }
        }
        // A key that comes later than that does not wait
        var queue = Queue(patience: 0.5)
        _ = queue.arrive("return", .returnKey, at: 1)
        _ = queue.answer(1, with: .pass, at: 1.005)
        _ = queue.steps(at: 1.005)
        XCTAssertEqual(queue.arrive("i", .press, at: 1.030).count, 2)
    }

    /// The app's own part, which a test cannot load (see `OverlayCallsTests`).
    ///
    /// Fails without: each of these lines in the app's code.
    func testTheAppDoesWhatTheTypistDoes() throws {
        let app = try RepositoryFiles.code(of: "Sources/WriteRight/EventTapController.swift")
        let key = try XCTUnwrap(RepositoryFiles.part(of: app, from: "if keyCode == 36 || keyCode == 76 {", to: "if keyCode == 48 {"))
        XCTAssertTrue(key.contains("if mayAct, let (fix, noteIt) = fixBeforeReturn(in: activeBundleId),"))
        XCTAssertTrue(key.contains("inTerminal: inTerminal, beforeReturn: true)"))
        let found = try XCTUnwrap(RepositoryFiles.part(of: app, from: "private func fixBeforeReturn(", to: "private func returnInIPadApp("))
        XCTAssertTrue(found.contains("if settings.liveTypoAutoCorrect {\n            switch correctionBeforeReturn(in: bundleId) {"))
        XCTAssertTrue(found.contains(#"noteLiveFix(span, delimiter: "", in: bundleId)"#))
        let fix = try XCTUnwrap(key.range(of: "noteIt()")), ended = try XCTUnwrap(key.range(of: "lineEnded()"))
        XCTAssertLessThan(fix.lowerBound, ended.lowerBound, "the record of the line is made before the word in it is mended")
        XCTAssertFalse(key.contains("LastAutoCorrection("), "Delete would change the next line")
        let end = try XCTUnwrap(RepositoryFiles.part(of: app, from: "private func lineEnded() {", to: "floatingPill.lineEnded()"))
        for line in ["buffer.submitLine()", "corrector.resetCapsLockStreak()", "lastAutoCorrection = nil", "giveUpCheck()"] { XCTAssertTrue(end.contains(line), line) }

        let decision = try XCTUnwrap(RepositoryFiles.part(of: app, from: "private func correctionBeforeReturn(", to: "private func terminalGate("))
        for line in [
            "guard inputSource.isPlainKeyboardLayout else { return .nothingToFix }",
            "if inTerminal && !WordBeforeReturn.mayBeFixed(in: typedText) { return .nothingToFix }",
            "heldBackHere: placeLeftAlone(in: bundleId, guardsCommands: true),",
            "inTerminal ? terminalGate(typedText) : editableFieldGate(beforeReturn: true)",
            "allowed.offersAList ? debug.returnMayChoose(behind: allowed.text) : learner.decideBeforeReturn(on: allowed.text) {",
            "corrector.fixBeforeReturn(in: allowed.text, personalDictionary: dictionary)",
        ] { XCTAssertTrue(decision.contains(line), line) }
        XCTAssertTrue(app.contains("AccessibilityContext.caretContext(looksForAList: beforeReturn)"))
        XCTAssertTrue(app.contains("offersAList: caret.offersAList\n"))

        let tap = try RepositoryFiles.code(of: "Sources/WriteRight/KeyTap.swift")
        XCTAssertTrue(tap.contains("case 36, 76: return event.flags.isDisjoint(with: [.maskCommand, .maskControl]) ? .returnKey : .press"))
    }

    /// The Playground shows what WriteRight does elsewhere.
    ///
    /// Fails without: Return among the marks that end a word there, and its own fix.
    func testReturnFixesTheWordInThePlayground() throws {
        let code = try RepositoryFiles.code(of: "Sources/WriteRight/PlaygroundTab.swift")
        let part = try XCTUnwrap(RepositoryFiles.part(of: code, from: "private func handleTextChanged(", to: "recordCorrection("))
        XCTAssertTrue(part.contains(#"" .,?!;:\n".contains(lastChar)"#))
        XCTAssertTrue(part.contains("lastChar == \"\\n\"\n                ? controller.corrector.fixBeforeReturn(in: beforeDelim"))
    }
}
