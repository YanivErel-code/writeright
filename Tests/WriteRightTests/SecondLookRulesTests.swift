import XCTest
@testable import WriteRightCore

/// What the second look at a word must leave alone: what was put back, what the instant fixer leaves alone too, and places where the keys of a
/// fix would hit something else.
final class SecondLookRulesTests: XCTestCase {
    /// Makes of a word what a test wrote down, whatever stands around it, and writes the word behind it as it was typed.
    private final class Reader: ReplyReading {
        var isReady = true, serverStart = "1"
        var secondLook: SecondLook.Limits? = SecondLook.Limits(none: 0.5, some: 0.5, much: 0.5, split: 0.5)
        var makes: [String: String] = [:]
        private(set) var asked: [String] = []

        func reply(to word: SecondLook.Word, deadline: DispatchTime) -> SecondLook.Reply? {
            asked.append(word.typed)
            let text = (word.front.isEmpty ? "" : " ") + (makes[word.typed] ?? word.typed) + word.behind
            return SecondLook.Reply(pieces: [.init(text: text, logprob: -0.01)], isWhole: true)
        }
    }

    /// - Parameter sure: what the instant fixer makes of a word. It leaves every other one.
    private func typist(app: String = "com.example.chat", sure: [String: String] = [:], makes: [String: String]) throws -> (Typist, Reader) {
        let name = "writeright-second-rules-\(UUID().uuidString)", defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        let typist = Typist(settings: AppSettings(defaults: defaults), app: app), reader = Reader()
        typist.corrector.wordJudge = ScriptedJudge(confirm: { word, _, typed in sure[typed] == word ? .sure(word) : .notSure }) { words, _ in
            words.first { sure.values.contains($0) }.map { .sure($0) } ?? .notSure
        }
        reader.makes = makes
        typist.secondLook = SecondLook(reader: reader, pauseAfterFailure: 0)
        return (typist, reader)
    }

    private let terminal = "com.apple.Terminal"

    // MARK: A word that was put back

    /// What stands in front in the field: nothing, and more than is read of it, also in signs of several units and in lines that are mostly space.
    private let fronts = [
        "", String(repeating: "This is a longer letter to the people who met us last week. ", count: 6),
        "Well done to all of you " + String(repeating: "\u{1F389}\u{1F44D}\u{1F3FD} ", count: 60),
        "A list of it\n" + String(repeating: "\n                    - one", count: 12) + "\n",
    ]

    /// Every way to put a word back, and then the next words are typed, or Return is pressed. With more text in front than is read of it, the
    /// window began elsewhere then, and the word was changed again.
    ///
    /// Fails without: `lengthOfAPlace` in `RejectionMemory.place`.
    func testAWordThatWasPutBackStaysHoweverLongTheTextIs() throws {
        for (k, front) in fronts.enumerated() {
            func start(instantly: Bool = true) throws -> Typist {
                let (typist, _) = try typist(sure: instantly ? ["compnies": "companies"] : [:], makes: ["compnies": "companies"])
                typist.click(caretAfter: front)
                return typist
            }
            let left = front + "We met the compnies there are good "

            let again = try start()
            again.type("We met the compnies there ")
            XCTAssertEqual(again.field, front + "We met the companies there ")
            again.delete("companies there ".count)
            again.type("compnies there are good ")
            XCTAssertEqual(again.field, left, "typed again, \(k)")

            let atOnce = try start()
            atOnce.type("We met the compnies ")
            atOnce.wait(5)
            atOnce.delete("companies ".count)
            atOnce.type("compnies there are good ")
            XCTAssertEqual(atOnce.field, left, "typed again at once, \(k)")

            let sent = try start()
            sent.type("We met the compnies there ")
            sent.delete("companies there ".count)
            sent.type("compnies there")
            sent.pressReturn(sendsTheMessage: true)
            XCTAssertTrue(sent.lastLine.hasSuffix("We met the compnies there"), "typed again and sent, \(k)")

            let twice = try start()
            twice.type("We met the compnies ")
            for _ in 0..<2 {
                twice.delete(2)
                twice.type(" ")
            }
            twice.type("there are good ")
            XCTAssertEqual(twice.field, left, "put back twice with Delete, \(k)")

            let clicked = try start()
            clicked.type("We met the compnies there ")
            clicked.click(caretAfter: front + "We met the ")
            clicked.type("compnies there are good ")
            XCTAssertEqual(clicked.field, left, "typed over the fix after a click, \(k)")

            let second = try start(instantly: false)
            second.type("We met the compnies there ")
            XCTAssertEqual(second.fixes, ["compnies>companies"])
            second.type("are ")
            second.delete("companies there are ".count)
            second.type("compnies there are good ")
            XCTAssertEqual(second.field, left, "changed by the second look and typed again, \(k)")
        }
    }

    /// As much as counts of a text is there each time: in front of the longest word that is learned, with the most behind it that is taken back.
    func testAPlaceIsShorterThanWhatIsReadOfAField() throws {
        let code = try RepositoryFiles.code(of: "Sources/WriteRight/AccessibilityContext.swift")
        let call = try XCTUnwrap(RepositoryFiles.part(of: code, from: "func caretContext(maxUTF16Length: Int = ", to: ","))
        let window = try XCTUnwrap(Int(call.split(separator: " ").last ?? ""))
        XCTAssertLessThanOrEqual(RejectionMemory.lengthOfAPlace + SecondLook.furthestBack + RejectionMemory.longestWord, window)
    }

    /// Return changed the word, and it was typed again with other words behind it: it was meant so. Another word there, and the same word in
    /// another place, are looked at as ever.
    ///
    /// Fails without: `place` in `decideBeforeReturn`.
    func testReturnKnowsItsWordWhateverStandsBehindIt() throws {
        let (typist, _) = try typist(makes: [:])
        let whole = fronts[1] + "We met the compnies"
        func text(behind: String) -> String { String(String((whole + behind).suffix(240)).dropLast(behind.count)) }
        func fixed(_ text: String) -> Bool { typist.learner.decideBeforeReturn(on: text) { (8, "compnies", "companies") } != nil }
        XCTAssertTrue(fixed(text(behind: "")))
        XCTAssertFalse(fixed(text(behind: " there are")))
        XCTAssertTrue(fixed(text(behind: "") + "x"))
        XCTAssertTrue(fixed("And then we met the compnies"))
    }

    /// The word behind was changed first and then the one in front of it. Typed again as it was, the one behind stays, and Delete after the
    /// second change brings back the place as well as the word.
    ///
    /// Fails without: `wordInFrontChanged`, and the old places in `noteUndo`.
    func testTheWordBehindKeepsItsPlace() throws {
        for front in fronts {
            let (typist, _) = try typist(sure: ["therre": "there"], makes: ["compnies": "companies"])
            typist.click(caretAfter: front)
            typist.type("We met the compnies therre are g")
            XCTAssertEqual(typist.fixes, ["therre>there", "compnies>companies"])
            typist.delete("there are g".count)
            typist.type("therre are good ")
            XCTAssertEqual(typist.field, front + "We met the companies therre are good ")

            let (other, _) = try self.typist(sure: ["therre": "there"], makes: ["compnies": "companies"])
            other.click(caretAfter: front)
            other.type("We met the compnies therre are ")
            other.delete()
            XCTAssertEqual(other.field, front + "We met the compnies there are ")
            // (This letter says that the word is meant)
            other.type("g")
            other.delete("there are g".count)
            other.type("therre are good ")
            XCTAssertEqual(other.field, front + "We met the compnies therre are good ")
        }
    }

    // MARK: What the instant fixer leaves alone too

    /// Fails without: each of the conditions in `comingIn`, and that it is asked.
    func testWhatKeepsAWordAtItsEndKeepsItLater() throws {
        for (typed, meant, comesIn) in [
            // A letter in front makes a name
            ("vnext", "next", nil), ("dtype", "type", nil), ("egift", "gift", nil), ("zfile", "file", nil), ("eshop", "shop", nil), ("tgroup", "group", nil),
            ("sschool", "school", "school"),
            // British words: the one that was typed, or none
            ("neighbur", "neighbor", nil), ("honur", "honor", nil), ("colurs", "colors", nil), ("centr", "center", nil), ("theatr", "theater", nil),
            ("favourte", "favorite", "favourite"), ("organistion", "organization", "organisation"), ("apologsed", "apologized", "apologised"),
            ("organizaton", "organization", "organization"), ("colrs", "colors", "colors"), ("fidl", "field", "field"),
            ("theatrs", "theaters", nil), ("cancelld", "canceled", "cancelled"), ("labur", "labor", nil), ("travelld", "traveled", "travelled"), ("tyrs", "tires", "tyres"),
            // "four" and "filled" are other words, and not how "for" and "filed" are written in Britain
            ("foir", "for", "for"), ("fipled", "filed", "filed"), ("lettes", "letters", "letters"),
            ("infact", "intact", nil), ("shti", "shut", nil), ("compnies", "companies", "companies"),
        ] as [(String, String, String?)] {
            XCTAssertEqual(FastTypoCorrector.comingIn(meant, for: typed), comesIn, "\(typed), read as \(meant)")
            let (typist, reader) = try typist(makes: [typed: meant])
            typist.type("We saw the \(typed) there ")
            XCTAssertEqual(typist.field, "We saw the \(comesIn ?? typed) there ", typed)
            XCTAssertEqual(reader.asked, [typed])
        }
        // A name without its capitals, where the instant fixer did not put them in
        XCTAssertNil(FastTypoCorrector.comingIn("airbag", for: "airtag"))
    }

    // MARK: In a terminal

    /// "whatis" is a command. In a chat the first word is looked at, and in a terminal the second one.
    ///
    /// Fails without: `inTerminal` in `wordsLeft`.
    func testTheFirstWordOfALineStaysInATerminal() throws {
        for line in ["whatis grep now ", "  whatis grep now "] {
            let (typist, reader) = try typist(app: terminal, makes: ["whatis": "what is"])
            typist.type(line)
            XCTAssertEqual(typist.field, line)
            XCTAssertEqual(reader.asked, [])
            XCTAssertFalse(typist.corrector.mayTakeASecondLook(in: line.trimmingCharacters(in: .whitespaces), inTerminal: true))
        }
        let (second, _) = try typist(app: terminal, makes: ["whatis": "what is"])
        second.type("tell me whatis grep ")
        XCTAssertEqual(second.field, "tell me what is grep ")
        let (chat, _) = try typist(makes: ["whatis": "what is"])
        chat.isMultiLine = false
        chat.type("whatis grep ")
        XCTAssertEqual(chat.field, "what is grep ")
    }

    /// An editor in the terminal that begins a new line by itself and indents it: there are more characters behind the word than were typed.
    /// And a terminal that does not say what it shows.
    ///
    /// Fails without: `standsInOnePiece`, and `onScreen` being there at all.
    func testWhereTheTerminalShowsTheWordsApartNothingIsTakenBack() throws {
        func field(after text: String = "what they told us was alot of ", _ set: (Typist) -> Void) throws -> String {
            let (typist, reader) = try typist(app: terminal, makes: ["alot": "a lot"])
            set(typist)
            typist.type(text)
            XCTAssertEqual(reader.asked.isEmpty, typist.fixes.isEmpty)
            return typist.field
        }
        let left = "what they told us was alot of ", put = "what they told us was a lot of "
        XCTAssertEqual(try field { _ in }, put)
        XCTAssertEqual(try field { $0.screen = { "$ cat notes\nalot is there\n> \($0)   \n  12 lines" } }, put)
        for apart in ["\n    ", "\n", "  ", " \n "] {
            XCTAssertEqual(try field { $0.screen = { "there is alot of it\n" + $0.replacingOccurrences(of: "alot of", with: "alot\(apart)of") } }, left, apart)
        }
        XCTAssertEqual(try field { $0.terminalShowsItsText = false }, left)
    }

    /// Fails without: whole words in `standsInOnePiece`, and the way out where they stand apart.
    func testStandsInOnePiece() {
        let word = SecondLook.Word(typed: "alot", front: "was", behind: " of work")
        for (screen, stands) in [
            ("it was alot of work", true), ("alot of work", true), ("it was alot of work and", true), ("zalot of work", false), ("it was alot of works", false),
            ("it was alot\n of work", false), ("alot of work, alot of  work", false), ("alot of, alot of work, ballot", true), ("", false), ("nothing", false),
            // Which of the places is the one that was just typed, nobody says
            ("alot\n    of work\nalot of work", false), ("alot of work\nalot of it", true),
        ] { XCTAssertEqual(SecondLook.standsInOnePiece(word, in: screen), stands, screen) }
    }

    // MARK: What is kept

    /// The last words that no dictionary knows are somebody's text. They go when checking is switched off, when the instant fixer is, and when
    /// secure keyboard entry begins.
    ///
    /// Fails without: `forgetUnknownWords`, in each of the places that call it.
    func testTheUnknownWordsAreForgotten() throws {
        for forget in [
            { $0.corrector.forgetLastSentence() }, { $0.secureInputStarts() }, { $0.learner.forgetRecent() },
            { $0.settings.liveTypoAutoCorrect = false; $0.wait(1) },
        ] as [(Typist) -> Void] {
            let (typist, _) = try typist(makes: [:])
            typist.type("We met the compnies there ")
            XCTAssertEqual(typist.corrector.unknownWords, ["compnies there": true])
            typist.wait(1)
            XCTAssertEqual(typist.corrector.unknownWords, ["compnies there": true])
            forget(typist)
            XCTAssertEqual(typist.corrector.unknownWords, [:])
        }
    }

    /// A password is typed like a sentence: at a prompt that shows nothing of it, in a terminal that does not say what it shows, and in a field
    /// that cannot be read.
    ///
    /// Fails without: the words put back in `mayTakeASecondLook`, and the way out for a terminal that says nothing in front of `wordsLeft`.
    func testNothingTypedAtAHiddenPromptIsKept() throws {
        let hidden = "my korrekt horsse batry there "
        let (prompt, asked) = try typist(app: terminal, makes: ["horsse": "horse"])
        prompt.screen = { _ in "Password:" }
        let (silent, askedThere) = try typist(app: terminal, makes: ["horsse": "horse"])
        silent.terminalShowsItsText = false
        for typist in [prompt, silent] {
            typist.type(hidden)
            XCTAssertEqual(typist.field, hidden)
            XCTAssertEqual(typist.corrector.unknownWords, [:])
        }
        XCTAssertEqual(asked.asked + askedThere.asked, [])
        XCTAssertTrue(prompt.corrector.mayTakeASecondLook(in: "korrekt horsse batry"))
        XCTAssertEqual(prompt.corrector.unknownWords, [:])
    }

    // MARK: In the Playground

    /// Fails without: the second look there, `mayBeFixed` in front of Return, and the call in the app's code.
    func testThePlaygroundLooksAgainToo() throws {
        let corrector = FastTypoCorrector(), reader = Reader(), second = SecondLook(reader: reader)
        reader.makes = ["alot": "a lot", "compnies": "companies"]
        func look(_ text: String, beforeReturn: Bool = false) -> LiveFix? {
            corrector.secondLook(in: text, asking: second, personalDictionary: [], before: .now() + 60, beforeReturn: beforeReturn)
        }
        XCTAssertEqual(look("We have alot of"), LiveFix(word: "alot", meant: "a lot", behind: " of"))
        XCTAssertEqual(look("We met the compnies there", beforeReturn: true), LiveFix(word: "compnies", meant: "companies", behind: " there"))
        XCTAssertNil(look("compnies there", beforeReturn: true))
        XCTAssertNil(look("We have a lot of"))
        reader.isReady = false
        XCTAssertNil(look("We have alot of"))
        let code = try RepositoryFiles.code(of: "Sources/WriteRight/PlaygroundTab.swift")
        let part = try XCTUnwrap(RepositoryFiles.part(of: code, from: "private func handleTextChanged(", to: "recordCorrection("))
        XCTAssertTrue(part.contains("?? controller.secondLookInThePlayground(at: beforeDelim, before: latest, beforeReturn: lastChar == \"\\n\")"))
        XCTAssertTrue(part.contains("beforeDelim.dropLast(fix.original.count)) + fix.replacement + String(lastChar)"))
    }
}
