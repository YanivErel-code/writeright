import XCTest
@testable import WriteRightCore

/// What may be a password: nothing of it, and nothing that was made of it, gets into the debug log.
@MainActor
final class DebugLogHiddenTests: XCTestCase {
    private static let terminal = "com.apple.Terminal"

    /// Sure of every word, and of the second look: as much as anybody can have to say about what was typed.
    private final class Reader: ReplyReading {
        var isReady = true, serverStart = "1"
        var secondLook: SecondLook.Limits? = SecondLook.Limits(none: 0.5, some: 0.6, much: 0.9, split: 0.8)
        func reply(to word: SecondLook.Word, deadline: DispatchTime) -> SecondLook.Reply? {
            word.typed == "compnies" ? .init(pieces: [.init(text: " companies", logprob: log(0.9)), .init(text: " there", logprob: -1)], isWhole: true) : nil
        }
    }

    private enum Place: CaseIterable {
        case promptThatCanBeRead, promptThatCannot, promptNobodyKnows, fieldThatCannotBeRead, passwordField, dots, commandLine
    }

    private func desk(at place: Place, isSure: Bool = true) async throws -> DebugLogDesk {
        let isTerminal = [.promptThatCanBeRead, .promptThatCannot, .promptNobodyKnows, .commandLine].contains(place)
        let desk = try DebugLogDesk(self, app: isTerminal ? Self.terminal : "com.example.notes"), typist = desk.typist
        typist.corrector.wordJudge = ScriptedJudge(confirm: { word, _, _ in isSure ? .sure(word) : .notSure }) { words, _ in isSure ? .sure(words[0]) : .notSure }
        typist.secondLook = SecondLook(reader: Reader(), pauseAfterFailure: 0)
        switch place {
        case .promptThatCanBeRead, .promptThatCannot:
            await desk.type("sudo ls\n")
            typist.screen = { _ in "% sudo ls\nPassword:" }
            typist.terminalShowsItsText = place == .promptThatCanBeRead
        case .promptNobodyKnows: typist.terminalShowsItsText = false
        case .fieldThatCannotBeRead: typist.fieldCanBeRead = false
        case .passwordField:
            typist.fieldCanBeRead = false
            desk.endsAt = .secureField
        case .dots: typist.shows = { String($0.map { _ in "•" }) }
        case .commandLine: await desk.type("export SECRET ")
        }
        return desk
    }

    /// Every line but the first says when, where, what ended the word, what became of it and why. Nothing else, whatever was typed.
    @discardableResult private func holdsNothing(_ desk: DebugLogDesk, of words: [String], _ about: String, file: StaticString = #filePath, line: UInt = #line) throws -> Set<String> {
        desk.box.log.switchOff()
        let typed = desk.box.text.split(separator: "\n").filter { !$0.contains("\"kind\":\"start\"") }.joined(separator: "\n")
        for word in words { XCTAssertNil(typed.range(of: word, options: .caseInsensitive), "\(word), \(about)\n\(typed)", file: file, line: line) }
        let allowed: Set = ["time", "kind", "app", "id", "endedBy", "at", "done", "why", "by", "askedFor", "note", "wordsNotSeenOnScreen", "checksGivenUpBefore"]
        for written in try desk.box.lines() where !["start", "sign"].contains(written["kind"] as? String) {
            XCTAssertEqual(Set(written.keys).subtracting(allowed), [], about, file: file, line: line)
            for key in [written["endedBy"], written["at"]].compactMap({ $0 as? String }) {
                XCTAssertTrue(["Space", "Return", "a mark"].contains(key), "\(key), \(about)", file: file, line: line)
            }
            for (name, value) in written where value is NSNumber { XCTAssertEqual(value as? Bool, true, "a number: \(name), \(about)", file: file, line: line) }
        }
        return Set(try desk.box.lines().compactMap { $0["kind"] as? String })
    }

    private static let passwords = [
        "sunshne ", "sunshne hous ", "my sunshne hous is ", "Sunshne Hous ", "SUNSHNE hous ", "sunshne! ", "(hous) sunshne? ", "sunshne,hous. ", "stapel teh sunshne",
    ]
    private static let traces = ["sunsh", "shine", "hous", "stap", "compan", "compn"]

    /// Fails without: `DebugHidden.leaves`, or `hides` in front of any of the lines.
    func testNothingOfAPasswordIsWritten() async throws {
        var kinds: Set<String> = []
        for place in Place.allCases {
            // ("export SECRET my ..." is a sentence for the guard, and the terminal shows it)
            for (number, password) in Self.passwords.enumerated() where place != .commandLine || !password.hasPrefix("my") {
                let desk = try await desk(at: place, isSure: number.isMultiple(of: 2))
                desk.typist.type(password)
                await desk.pause()
                desk.typist.type("hous")
                desk.typist.pressReturn()
                await desk.pause()
                kinds.formUnion(try holdsNothing(desk, of: Self.traces, "“\(password)” at \(place), a pause, “hous” and Return"))
            }
        }
        XCTAssertTrue(kinds.isSuperset(of: ["word", "fix", "check", "no check"]), "\(kinds)")
    }

    /// The fix of a word goes in, Delete takes it back, and the same word is typed once more.
    ///
    /// Fails without: `hides` in `fixed` and in `putBack`.
    func testNothingOfAPasswordAfterDelete() async throws {
        var fixes = 0
        for place in Place.allCases {
            let desk = try await desk(at: place)
            desk.typist.type("sunshne hous ")
            desk.typist.delete()
            desk.typist.type("hous ")
            desk.typist.delete(5)
            desk.typist.type("hous ")
            await desk.pause()
            fixes += desk.typist.fixes.count
            try holdsNothing(desk, of: Self.traces, "at \(place)")
        }
        XCTAssertGreaterThan(fixes, 0, "there was something to write")
    }

    /// Fails without: `terminalShows` in front of the second look.
    func testNothingOfAPasswordInASecondLook() async throws {
        var fixes: [String] = []
        for place in Place.allCases {
            let desk = try await desk(at: place, isSure: false)
            desk.typist.type("\(place == .commandLine ? "" : "we met the ")compnies there ")
            fixes += desk.typist.fixes
            desk.typist.delete()
            await desk.pause()
            try holdsNothing(desk, of: Self.traces, "at \(place)")
        }
        XCTAssertEqual(fixes.filter { $0 == "compnies>companies" }, [], "there is no second look where the text cannot be read")
        // Where a terminal shows the last words, and not the line as it was typed, there is one
        let desk = try await desk(at: .promptThatCanBeRead, isSure: false)
        desk.typist.screen = { "% " + $0.replacingOccurrences(of: "we met", with: "met we") }
        desk.typist.type("we met the compnies there ")
        XCTAssertEqual(desk.typist.fixes, ["compnies>companies"])
        try holdsNothing(desk, of: Self.traces, "a line that is not on screen in one piece")
    }

    /// A fix of the sentence that goes in by itself, why one does not, and the answers they come from.
    ///
    /// Fails without: `hides` in `byItself`.
    func testNothingOfAPasswordInTheSentence() async throws {
        var fixes: [String] = []
        // ("export SECRET so the key ..." is a sentence for the guard, and the terminal shows it)
        for place in Place.allCases where place != .commandLine {
            for isSure in [true, false] {
                let desk = try await desk(at: place), typist = desk.typist
                typist.sentences = { SentenceByItselfTests.answer($0, $0.replacingOccurrences(of: " it ", with: " is ").replacingOccurrences(of: "compny", with: "company")) }
                if !isSure { typist.limits = SureFixes(limits: [:]) }
                typist.type("so the key it at the compny there ")
                typist.delete()
                typist.type("sunshne")
                typist.pressReturn()
                fixes += typist.fixes
                try holdsNothing(desk, of: Self.traces + ["key"], "at \(place)")
            }
        }
        XCTAssertTrue(fixes.contains("it>is"), "there was something to write: \(fixes)")
    }

    /// Two passwords that differ in nothing but their length leave the same lines.
    ///
    /// Fails without: the notes in the place of counts, what `write` does about a hidden check, or `hides` in front of "too short to check".
    func testTheLogDoesNotTellHowLongAPasswordIs() async throws {
        for place in Place.allCases {
            var told: [[String]] = []
            for password in ["zqkvz", "zqkvzqkvzqkvz"] {
                let desk = try await desk(at: place)
                await desk.type(password)
                await desk.wait(1)
                desk.box.log.switchOff()
                told.append(try desk.box.lines().map { line in line.filter { $0.key != "time" }.map { "\($0)=\($1)" }.sorted().joined(separator: ", ") })
            }
            XCTAssertEqual(told[0], told[1], "\(place)")

            // Letter by letter: the pause behind one is long enough for the question only, and that behind the next for the answer too
            let slow = try await desk(at: place)
            if place != .commandLine { slow.typist.type("we go to the ") }
            slow.modelTakes = 0.3
            let before = try slow.box.lines().count
            for (number, letter) in "zqkvzqkv".enumerated() {
                await slow.type(String(letter))
                await slow.wait(number.isMultiple(of: 2) ? 0.4 : 1)
            }
            XCTAssertLessThanOrEqual(try slow.box.lines().count - before, 3, "\(place)")
            XCTAssertFalse(slow.box.text.contains("given up"), "\(place)")
            XCTAssertFalse(slow.box.text.contains("too short"), "\(place)")
        }
    }

    /// A word of a password stands somewhere on screen, or begins like one that does. That is good enough for the check in front of the model.
    ///
    /// Fails without: `DebugHidden.isShown`.
    func testWordsOfAPasswordThatStandOnScreenByChance() async throws {
        let screen = "% ls\nmoonlight.txt  open house notes.md\nthe door is open now\n% sudo ls\nPassword:"
        for password in ["moonZ", "moon", "house", "house notes", "open door now", "the door", "door is open", "open the house now"] {
            let desk = try DebugLogDesk(self, app: Self.terminal)
            desk.typist.screen = { _ in screen }
            await desk.type(password)
            await desk.wait(1)
            try holdsNothing(desk, of: ["moon", "house", "door", "open"], password)
        }
        XCTAssertTrue(KeystrokeBuffer.isTypedTextEchoed("open the house now", inVisibleTail: screen), "the check in front of the model lets it through")
    }

    /// Fails without: each of the rules of `isShown`.
    func testWhatATerminalShows() {
        for (typed, screen, isShown) in [
            // A line of one word, or of none
            ("teh", "% teh", false), ("", "% ", false),
            // A short one, by itself behind its prompt
            ("we met", "~/notes % we met", true), ("we met", "│ > we met       │", true), ("we met", "% we met\nnext line", true), ("we met ", "> we met █", true), ("we met", "% we met?", true),
            ("we met", "here we met", false), ("we met", "% we met here", false), ("we met", "% we meta", false),
            // A longer one
            ("we met him at home", "> we met him at home\n\n  ? for help", true), ("we met him at home", "we met her at home", false),
            ("we met him at", "% we met him attend", false), ("we met him at home", "% awe met him at home", false), ("we met him at home", "home at him met we", false),
            // Broken by the terminal: between two words, inside one, inside a frame
            ("we met him at home", "> we met him\n  at home", true), ("we met him at home", "> we met him at ho\nme", true),
            ("we met him at home", "│ we met him at ho │\n│ me              │", true), ("we met him at home", "we met him atho me", false),
            ("we met him at home", "we met him atho\nme", false),
            // The beginning of a long one has gone out of sight
            ("one two three four five six seven eight nine ten eleven twelve thirteen", "two three four five six seven eight nine ten eleven twelve thirteen", true),
            ("one two three four five six seven eight nine ten eleven twelve thirteen", "three four five six seven eight nine ten eleven twelve thirteen", false),
        ] { XCTAssertEqual(DebugHidden.isShown(typed, on: screen), isShown, "“\(typed)” on “\(screen)”") }
    }

    /// Fails without: `isMasked`.
    func testDotsInThePlaceOfLetters() {
        for dots in ["•", "••••••", "*****", "●● ●●", "•••d"] { XCTAssertTrue(DebugHidden.isMasked(dots), dots) }
        for text in ["", "i", "ok", "• milk", "*really*", "Yo ", "3 pm"] { XCTAssertFalse(DebugHidden.isMasked(text), text) }
    }

    /// The other side of it: an ordinary line in a terminal is in the log, its first word as soon as there is a second one.
    ///
    /// Fails without: the waiting of a word that was looked at and left.
    func testAnOrdinaryLineInATerminalIsWritten() async throws {
        let desk = try DebugLogDesk(self, app: Self.terminal), typist = desk.typist
        typist.screen = { "% ls\nnotes.md\n% " + $0 }
        desk.replies = ["hous prices go up and she go home": "House prices go up and she goes home"]
        await desk.type("hous ")
        await desk.wait(1)
        XCTAssertFalse(desk.box.text.contains("hous"))
        await desk.type("prices go up and she go home")
        await desk.wait(1)
        XCTAssertEqual(try desk.box.told("word", fields: ["word", "done", "why"]), ["hous, left, no model to ask, and the letters leave a doubt"])
        XCTAssertEqual(try desk.box.lines("check").last?["text"] as? String, "hous prices go up and she go home")
        XCTAssertNil(try desk.box.lines("check").last?["note"])

        // The shell writes something behind a line that is short. The word was looked at then, left, and is seen with the words behind it
        let short = try DebugLogDesk(self, app: Self.terminal)
        short.typist.corrector.wordJudge = ScriptedJudge(confirm: { _, _, _ in .notSure }) { _, _ in .notSure }
        short.typist.screen = { "% " + $0 + ($0.count < 12 ? "  press tab" : "") }
        short.typist.type("that hous ")
        XCTAssertEqual(try short.box.lines("word").count, 0)
        short.typist.type("price went up")
        await short.pause()
        XCTAssertEqual(try short.box.told("word", fields: ["word", "done", "why"]), ["hous, left, the model is not sure"])
    }

    /// What a later version puts into a line is left out of one that hides its words, without anybody thinking of it.
    ///
    /// Fails without: `DebugHidden.leaves` in `DebugLine.json`, or with a name in `saysOfSomethingHidden` that is not meant to be there.
    func testAFieldThatIsAddedLaterIsLeftOut() throws {
        let typed: DebugFields = [
            "word": .text("sunshne"), "endedBy": .text("!"), "couldBe": .list([.text("sunshine")]), "model": .text("sure of sunshine"), "modelMs": .part(20),
            "done": .text("left"), "why": .text("the model is not sure"), "from": .text("sunshne"), "to": .text("sunshine"), "at": .text("?"), "by": .text("the typo fixer"),
            "soundsLike": .text("sunshine"), "letters": .number(7), "askedFor": .yes(true), "message": .text("“sunshne” is in your dictionary now"),
        ]
        for kind in DebugLine.Kind.allCases {
            let line = DebugLine(time: Date(), kind: kind, app: nil, hidden: .notSeen, fields: typed)
            let written = try XCTUnwrap(JSONSerialization.jsonObject(with: line.json(DebugLine.clock())) as? [String: Any])
            XCTAssertTrue(Set(written.keys).isSubset(of: ["time", "kind", "endedBy", "at", "done", "why", "by", "askedFor", "note"]), "\(kind): \(written)")
            XCTAssertEqual(written["note"] as? String, DebugHidden.notSeen.rawValue)
            for key in ["endedBy", "at"] { XCTAssertTrue([nil, "a mark"].contains(written[key] as? String), "\(kind)") }
            XCTAssertTrue(kind.saysOfSomethingHidden.isDisjoint(with: ["word", "text", "sent", "reply", "offered", "changes", "takenBack", "typed", "behindIt", "tookMs"]))
        }
    }

    /// Before anybody has looked, after the log was switched off, and in another app than the one of the last look, nothing is known to stand on
    /// screen.
    ///
    /// Fails without: the way out at the top of `hides`.
    func testWithoutALookNothingIsWritten() throws {
        let box = try DebugLogBox(self, isSeen: false)
        box.log.fixed(LiveFix(word: "sunshne", meant: "sunshine"))
        box.log.fieldShows("what is typed here")
        box.app = (name: "Chat", id: "com.example.chat")
        box.log.applied("sunshne", "sunshine", .done)
        box.app = (name: "Notes", id: "com.example.notes")
        box.log.switchOff()
        box.log.switchOn()
        box.log.byItself("sunshne", "sunshine")
        XCTAssertEqual(try box.lines("fix", "by itself").count, 3)
        XCTAssertFalse(box.text.contains("sunsh"))
        box.log.fieldShows("what is typed here")
        box.log.applied("sunshne", "sunshine", .done)
        XCTAssertEqual(try box.told("fix", fields: ["from", "to"]).last, "sunshne, sunshine")
    }

    /// Delete takes back a fix whose words were hidden. By then something was seen on screen again.
    ///
    /// Fails without: `fixWas`, in `fixed` and in `byItself`.
    func testWhatIsPutBackStaysHidden() throws {
        for fixes in [{ $0.fixed(LiveFix(word: "sunshne", meant: "sunshine")) }, { $0.byItself("my sunshne", "my sunshine") }] as [(DebugLog) -> Void] {
            let box = try DebugLogBox(self)
            box.log.fieldShows(nil)
            fixes(box.log)
            box.log.fieldShows("what is typed here")
            box.log.putBack("sunshine", "sunshne")
            XCTAssertEqual(try box.lines("put back").count, 1)
            XCTAssertFalse(box.text.contains("sunsh"))
        }
    }
}
