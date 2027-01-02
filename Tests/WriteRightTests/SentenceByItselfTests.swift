import XCTest
@testable import WriteRightCore

/// What the check of the sentence is sure of goes in without a key press (`SentenceByItself`).
final class SentenceByItselfTests: XCTestCase {
    /// The answer of a model that read `typed` and writes `meant`, as the check lets it through.
    static func answer(_ typed: String, _ meant: String, sure: Double = 0.999) -> GrammarCheckResult? {
        guard typed != meant, let reply = ReplyConfidence(pieces: [.init(text: meant, logprob: log(sure))], text: meant) else { return nil }
        let review = GrammarGuard.review(
            original: typed, proposed: meant, personalDictionary: [], confidence: reply, thresholds: MeasuredModel.newest.thresholds
        )
        return review.text == typed ? nil : GrammarCheckResult(original: typed, corrected: review.text, latencyMs: 1, changes: review.changes)
    }

    private let terminal = "com.apple.Terminal", chat = "com.example.chat"

    /// - Parameter words: what the model puts right, wherever it stands.
    private func typist(app: String = "com.example.chat", sure: Double = 0.999, _ words: [String: String]) throws -> Typist {
        let name = "writeright-sentence-\(UUID().uuidString)", defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        let typist = Typist(settings: AppSettings(defaults: defaults), app: app)
        typist.corrector.wordJudge = ScriptedJudge(confirm: { _, _, _ in .notSure }) { _, _ in .notSure }
        typist.sentences = { text in
            var meant = " " + text + " "
            for (typed, right) in words { meant = meant.replacingOccurrences(of: " \(typed) ", with: " \(right) ") }
            return Self.answer(text, String(meant.dropFirst().dropLast()), sure: sure)
        }
        return typist
    }

    private func pieces(_ typed: String, _ meant: String) throws -> [String] {
        SentencePiece.pieces(of: try XCTUnwrap(Self.answer(typed, meant))).map { "\($0.typed)>\($0.meant)" }
    }

    // MARK: The pieces

    /// Fails without: changes that belong together as one piece, the word in front of one that comes or goes, two words that are one.
    func testASuggestionIsTakenApart() throws {
        XCTAssertEqual(try pieces("the old lamp wa sot there", "the old lamp was not there"), ["wa sot>was not"])
        XCTAssertEqual(try pieces("the key it not in the box and we drove to fast", "the key is not in the box and we drove too fast"), ["it>is", "to>too"])
        XCTAssertEqual(try pieces("they want go home", "they want to go home"), ["want>want to"])
        XCTAssertEqual(try pieces("we put the the book there", "we put the book there"), ["put the>put"])
        XCTAssertEqual(try pieces("we met at the air port today", "we met at the airport today"), ["air port>airport"])
        XCTAssertEqual(try pieces("we met inthe park today", "we met in the park today"), ["inthe>in the"])
    }

    /// Fails without: the style of a suggestion left out of the pieces, and the test that they add up to it.
    func testStyleIsNoPiece() throws {
        XCTAssertEqual(try pieces("the key it not in the box", "The key is not in the box."), ["it>is"])
        let change = GrammarGuard.Change(from: "it", to: "is", kept: true, reason: .sure, changeClass: .meaningTurner, confidence: 1, place: 2)
        func count(_ corrected: String) -> Int {
            SentencePiece.pieces(of: GrammarCheckResult(original: "the key it not there", corrected: corrected, latencyMs: 1, changes: [change])).count
        }
        XCTAssertEqual(count("the key is not there"), 1)
        XCTAssertEqual(count("the keys is not there"), 0, "something changed that no piece tells of")
    }

    // MARK: While typing

    /// Fails without: the fix when the answer comes, and the record of what was typed.
    func testASureFixGoesInByItself() throws {
        for app in [chat, terminal] {
            let typist = try typist(app: app, ["wa sot": "was not"])
            typist.type("The old lamp wa sot ")
            XCTAssertEqual(typist.field, "The old lamp was not ", app)
            XCTAssertEqual(typist.buffer.text, "The old lamp was not ", app)
            XCTAssertEqual(typist.fixes, ["wa sot>was not"], app)
            typist.type("there today ")
            XCTAssertEqual(typist.field, "The old lamp was not there today ", app)
        }
    }

    /// The answer comes while the next word is typed: that word is not touched, and the fix waits for its end.
    ///
    /// Fails without: the question below the letters, the wait for the end of the word, the words behind the piece in the keys.
    func testAWordThatIsBeingTypedIsNotTouched() throws {
        for app in [chat, terminal] {
            let typist = try typist(app: app, ["it not": "is not"])
            typist.lettersUntilTheAnswer = 2
            typist.type("So the key it not in")
            XCTAssertEqual(typist.field, "So the key it not in", app)
            typist.type(" ")
            XCTAssertEqual(typist.field, "So the key is not in ", app)
            XCTAssertEqual(typist.lastKeys?.back, "it not in", app)
        }
    }

    /// Fails without: the limits of the kinds, and a limit for each moment.
    func testWhatIsNotSureStaysAnOffer() throws {
        let typist = try typist(sure: 0.97, ["it": "is"])
        typist.limits = SureFixes(limits: [.meaningTurner: .init(0.995, 0.98, 0.96, beforeReturn: 0.999)])
        typist.type("So the key it not ")
        XCTAssertEqual(typist.fixes, [], "one word behind it")
        typist.type("here ")
        XCTAssertEqual(typist.field, "So the key is not here ")

        let other = try self.typist(sure: 0.97, ["it": "is"])
        other.limits = SureFixes(limits: [.otherWord: .init(0.5, 0.5, 0.5, beforeReturn: 0.5)])
        other.type("So the key it not here ")
        other.pressReturn()
        XCTAssertEqual(other.fixes, [], "a kind without limits")

        let atReturn = try self.typist(sure: 0.97, ["it": "is"])
        atReturn.limits = SureFixes(limits: [.meaningTurner: .init(2, 2, 2, beforeReturn: 0.98)])
        atReturn.type("So the key it not here")
        atReturn.pressReturn()
        XCTAssertEqual(atReturn.lastLine, "So the key it not here")
    }

    /// Fails without: each half of `SureFixes.turnsTheMeaning`, and the question to it.
    func testTheMeaningIsNeverTurned() throws {
        func turns(_ from: String, _ to: String) -> Bool {
            SureFixes.turnsTheMeaning(GrammarGuard.Change(from: from, to: to, kept: true, reason: .sure, changeClass: .meaningTurner, confidence: 1))
        }
        for (from, to) in [("now", "not"), ("not", "now"), ("to", "two"), ("won", "one"), ("he", "she"), ("your", "our"), ("wont", "want"), ("not", "")] { XCTAssertTrue(turns(from, to), "\(from) > \(to)") }
        for (from, to) in [("it", "is"), ("to", "too"), ("sot", "not"), ("nto", "not"), ("dont", "don't"), ("your", "you're"), ("", "the")] { XCTAssertFalse(turns(from, to), "\(from) > \(to)") }
        XCTAssertEqual(try pieces("the car is now here", "the car is not here"), ["now>not"], "the check lets it through as an offer")
        let typist = try typist(["now": "not"])
        typist.type("The car is now here ")
        XCTAssertEqual(typist.fixes, [])
    }

    private func change(_ from: String, _ to: String, _ kind: GrammarGuard.ChangeClass = .meaningTurner) -> GrammarGuard.Change {
        GrammarGuard.Change(from: from, to: to, kept: true, reason: .sure, changeClass: kind, confidence: 1)
    }

    /// The model was 0.9999 sure of most of the first ones.
    ///
    /// Fails without: each condition of `SureFixes.mayTakeAName`, and the question to it.
    func testANameTypedSmallIsNeverAWordForSomebody() throws {
        for (from, to) in [
            ("lou", "you"), ("herb", "her"), ("trey", "them"), ("al", "all"), ("per", "her"), ("kee", "me"), ("kyu", "you"), ("nou", "you"), ("yu", "you"), ("mo", "me"), ("urs", "us"),
            ("tam", "them"), ("dan", "can"), ("tom", "to"), ("les", "less"), ("marta", "most"), ("lou's", "your"), ("hervk", "her"), ("will", "you'll"), ("way", "they"), ("oin", "in"),
        ] {
            XCTAssertTrue(SureFixes.mayTakeAName(change(from, to)), "\(from) > \(to)")
        }
        for (from, to) in [
            ("yuo", "you"), ("hre", "her"), ("thier", "their"), ("thm", "them"), ("mw", "me"), ("ny", "my"), ("yo", "you"), ("fo", "of"), ("om", "on"), ("si", "is"),
            ("nto", "not"), ("it", "is"), ("their", "there"), ("youre", "you're"), ("ive", "I've"), ("iwant", "I want"), ("a", "to"), ("lou", "loud"), ("compny", "company"),
        ] {
            XCTAssertFalse(SureFixes.mayTakeAName(change(from, to)), "\(from) > \(to)")
        }
        for table in MeasuredModel.allCases.map(\.sureFixes) {
            for (name, word) in [("lou", "you"), ("herb", "her"), ("trey", "them"), ("per", "her")] {
                let typist = try typist(sure: 0.9999, [name: word])
                typist.limits = table
                let line = "So they told \(name) it is not on the list we have "
                typist.type(line)
                typist.pressReturn()
                XCTAssertEqual(typist.lastLine, line)
            }
            let typist = try typist(sure: 0.9999, ["al": "all", "yuo": "you"])
            typist.limits = table
            typist.type("Can you ask al what yuo want there ")
            XCTAssertEqual(typist.field, "Can you ask al what you want there ")
        }
    }

    /// Nor by the two fixers of a single word, whatever the model makes of it.
    ///
    /// Fails without: `SureFixes.mayBeSomebody` in `SecondLook.comingIn` and in `FastTypoCorrector`, and each half of it.
    func testNorIsOneThatNobodyKnows() {
        for (typed, meant) in [("kyu", "you"), ("kyu", "me"), ("mwa", "me"), ("kee", "me"), ("hsi", "him"), ("nou", "you"), ("urs", "us")] {
            XCTAssertTrue(SureFixes.mayBeSomebody(typed, insteadOf: meant), "\(typed) > \(meant)")
            XCTAssertNil(FastTypoCorrector.comingIn(meant, for: typed), "\(typed) > \(meant)")
        }
        for (typed, meant) in [("yuo", "you"), ("youe", "you"), ("rhey", "they"), ("yoiu", "you"), ("mnine", "mine"), ("tehy", "they"), ("thier", "their"), ("hsi", "his"), ("hiim", "him"), ("youre", "you're"), ("nou", "not"), ("kyu", "key")] {
            XCTAssertFalse(SureFixes.mayBeSomebody(typed, insteadOf: meant), "\(typed) > \(meant)")
        }
        let corrector = FastTypoCorrector()
        for (typed, meant) in [("nou", nil), ("yoj", "you")] as [(String, String?)] {
            corrector.wordJudge = ScriptedJudge(confirm: { _, _, _ in .sure("you") }) { _, _ in .sure("you") }
            XCTAssertEqual(corrector.correctWord(typed, inSentence: "so they told \(typed)", personalDictionary: []), meant)
        }
    }

    /// Fails without: `SureFixes.addsOrRemovesAWord`, and the kinds that it lets through.
    func testNoWordComesOrGoes() throws {
        for (from, to) in [("if", "if I"), ("can", "can I"), ("", "I"), ("the", ""), ("it is", "is")] { XCTAssertTrue(SureFixes.addsOrRemovesAWord(change(from, to)), "\(from) > \(to)") }
        for (from, to, kind) in [("any thing", "anything", GrammarGuard.ChangeClass.joined), ("upto", "up to", .split), ("its", "it's", .apostrophe), ("it", "is", .meaningTurner)] {
            XCTAssertFalse(SureFixes.addsOrRemovesAWord(change(from, to, kind)), "\(from) > \(to)")
        }
        for (typed, meant, isFixed) in [("if", "if I", false), ("can", "can I", false), ("went home", "went to home", false), ("any thing", "anything", true), ("wa sot", "was not", true)] {
            let typist = try typist(sure: 0.9999, [typed: meant])
            typist.type("It looks as \(typed) clicked it again now ")
            XCTAssertEqual(!typist.fixes.isEmpty, isFixed, "\(typed) > \(meant)")
        }
    }

    /// So sure was the model of 1.3.8 of two words with a slipped space and a wrong letter beside it, at the end of a line. Each model needs as
    /// much as its table has for that, which is less than it needs of one of the two words by itself.
    ///
    /// Fails with: 0.9 and 0.93 for that model, as before, and the limits of the words in place of that of the space.
    func testItNeedsToBeLessSureOfASlippedSpace() throws {
        let borders = try MeasuredModel.allCases.flatMap { model in
            let limits = try XCTUnwrap(model.sureFixes.slippedSpace), turner = try XCTUnwrap(model.sureFixes.limits[.meaningTurner])
            XCTAssertLessThan(limits.beforeReturn, turner.later, "\(model)")
            return [(model, max(limits.beforeReturn, limits.oneBehind), true), (model, min(limits.beforeReturn, limits.oneBehind) - 0.01, false)]
        }
        for (model, sure, isFixed) in borders + [(.compactReader, 0.895, true), (.compactReader, 0.84, false)] {
            let changes = [("wa", "was", GrammarGuard.ChangeClass.otherWord, sure), ("sot", "not", .meaningTurner, 0.9927)].map {
                GrammarGuard.Change(from: $0.0, to: $0.1, kept: true, reason: .sure, changeClass: $0.2, confidence: $0.3)
            }
            let piece = SentencePiece(place: 0..<6, typed: "wa sot", meant: "was not", changes: changes, wordsBehind: 1, wordInFront: "lamp")
            XCTAssertEqual(model.sureFixes.allow(piece, at: .beforeReturn), isFixed, "\(model) \(sure)")
            XCTAssertEqual(model.sureFixes.allow(piece, at: .betweenWords), isFixed, "\(model) \(sure)")
        }
    }

    /// "the soup is to hot": nobody means the word that was typed. Fails without: `SureFixes.mixedUp`, each half of `areOftenMixedUp`, and the limit of the kind
    /// for a model that has none of its own.
    func testItNeedsToBeLessSureOfWordsEverybodyMixesUp() throws {
        for (typed, meant, line, isMixedUp) in [
            ("to", "too", "The soup is to hot for me ", true), ("their", "there", "We can be their at noon ", true), ("hole", "whole", "We saw the hole house today ", true),
            ("a", "an", "We took a umbrella with us ", true), ("an", "a", "We took an lamp with us ", true),
            ("it", "is", "So the key it not here ", false), ("sho", "she", "We know sho is here now ", false), ("cloud", "could", "We cloud go there now ", false),
        ] {
            for model in MeasuredModel.allCases {
                let typist = try typist(sure: 0.9896, [typed: meant])
                typist.limits = model.sureFixes
                typist.type(line)
                XCTAssertEqual(typist.fixes, isMixedUp && model == .compactReader3 ? ["\(typed)>\(meant)"] : [], "\(line)\(model)")
            }
        }
    }

    /// Fails without: each condition of `SentencePiece.isASlippedSpace`, its own limits, and the letters that say "not".
    func testASlippedSpaceIsAKindOfItsOwn() throws {
        func isSlipped(_ typed: String, _ meant: String) -> Bool {
            SentencePiece(place: 0..<typed.count, typed: typed, meant: meant, changes: [], wordsBehind: 0, wordInFront: "").isASlippedSpace
        }
        for (typed, meant) in [("wa sot", "was not"), ("wa snot", "was not"), ("wa slate", "was late"), ("wit hthe", "with the"), ("an dimprove", "and improve"), ("fo rth ekids", "for the kids")] {
            XCTAssertTrue(isSlipped(typed, meant), "\(typed) > \(meant)")
        }
        for (typed, meant) in [("air port", "airport"), ("doe not", "was not"), ("it not", "is not"), ("no wait", "not really"), ("want go", "want to go"), ("the the", "the"), ("its fo rthe", "it for the")] {
            XCTAssertFalse(isSlipped(typed, meant), "\(typed) > \(meant)")
        }
        for (typed, isFixed) in [("wa sot", true), ("wa snot", true), ("wasnt", false)] {
            let typist = try typist(sure: 0.97, [typed: "was not"])
            typist.limits = SureFixes(limits: [:], slippedSpace: .init(0.95, 0.95, 0.95, beforeReturn: 0.95))
            typist.type("The old lamp \(typed) there ")
            XCTAssertEqual(typist.field == "The old lamp was not there ", isFixed, typed)
        }
        let typist = try typist(sure: 0.97, ["wa sot": "was not"])
        typist.limits = SureFixes(limits: Dictionary(uniqueKeysWithValues: GrammarGuard.ChangeClass.allCases.map { ($0, .init(0.9, 0.9, 0.9, beforeReturn: 0.9)) }), slippedSpace: .init(2, 2, 2, beforeReturn: 2))
        typist.type("The old lamp wa sot there ")
        XCTAssertEqual(typist.fixes, [], "its own limit counts, and not that of its changes")
    }

    /// Fails without: the tables of the models, a higher bar with less behind a word and at Return, and nothing
    /// with no word behind it yet.
    func testTheTable() throws { for model in MeasuredModel.allCases { try check(model.sureFixes) } }

    private func check(_ table: SureFixes) throws {
        let slipped = try XCTUnwrap(table.slippedSpace)
        for limits in table.limits.values + [slipped] + [table.mixedUp].compactMap({ $0 }) {
            XCTAssertGreaterThan(limits.atOnce, 1)
            XCTAssertGreaterThanOrEqual(limits.oneBehind, limits.later)
            XCTAssertGreaterThan(limits.beforeReturn, limits.later)
            XCTAssertGreaterThanOrEqual(limits.later, limits == slipped ? 0.85 : 0.9)
        }
        for kind in [GrammarGuard.ChangeClass.otherWord, .wordAdded, .wordRemoved, .capital, .punctuation] { XCTAssertNil(table.limits[kind], "\(kind) did not meet the bar") }
        // The form of a word: never with the model before, and with this one only where it is next to certain
        if let form = table.limits[.wordForm] { XCTAssertGreaterThanOrEqual(form.later, 0.999) }
        for (sure, isFixed) in [(0.97, true), (0.8, false)] {
            let typist = try typist(app: terminal, sure: sure, ["wa sot": "was not"])
            typist.limits = table
            typist.type("The old lamp wa sot ")
            XCTAssertEqual(typist.fixes, [])
            typist.type("there ")
            XCTAssertEqual(typist.fixes, isFixed ? ["wa sot>was not"] : [])
        }
    }

    /// Fails without: the limit for characters, and the lower one for keys in a terminal.
    func testLittleIsTakenBack() throws {
        for (app, words, isFixed) in [
            (chat, "yesterday morning again ", true), (chat, "yesterday morning again and then the other evening too ", false),
            (terminal, "here ", true), (terminal, "yesterday morning again ", false),
        ] {
            let typist = try typist(app: app, [:])
            typist.limits = SureFixes(limits: [.meaningTurner: .init(2, 0.9, 0.9, beforeReturn: 2)])
            typist.sentences = { text in text.hasSuffix(words.trimmingCharacters(in: .whitespaces)) ? Self.answer(text, text.replacingOccurrences(of: " it ", with: " is ")) : nil }
            typist.type("The key it " + words)
            XCTAssertEqual(typist.fixes, isFixed ? ["it>is"] : [], "\(app) \(words)")
        }
    }

    // MARK: Taking it back

    /// Fails without: Delete right behind the fix, and what was taken back staying as it is, at Return too.
    func testWhatIsTakenBackStays() throws {
        for app in [chat, terminal] {
            let typist = try typist(app: app, ["it": "is"])
            typist.type("So the key it ")
            XCTAssertEqual(typist.field, "So the key is ", app)
            typist.delete()
            XCTAssertEqual(typist.field, "So the key it ", app)
            typist.type("not here ")
            XCTAssertEqual(typist.field, "So the key it not here ", app)
            typist.type("today")
            typist.pressReturn()
            XCTAssertEqual(typist.lastLine, "So the key it not here today", app)
            typist.type("And the key it there ")
            typist.pressReturn()
            XCTAssertEqual(typist.lastLine, "And the key it there ", app)
            XCTAssertEqual(typist.fixes.count, 1, app)
        }
    }

    /// Fails without: what went in on a line not going in a second time.
    func testAWordThatIsTypedAgainStays() throws {
        let typist = try typist(["it": "is"])
        typist.type("So the key it ")
        XCTAssertEqual(typist.field, "So the key is ")
        typist.wait(10)
        typist.delete(3)
        typist.type("it not there ")
        typist.pressReturn()
        XCTAssertEqual(typist.lastLine, "So the key it not there ")
        // On the next line it is a slip like any other
        typist.type("So the key it not there ")
        XCTAssertEqual(typist.field, "So the key it not there \nSo the key is not there ")
    }

    /// Fails without: the words the personal dictionary learns from a fix of the sentence.
    func testTheLearnerHearsOfIt() throws {
        let typist = try typist(["compnies": "companies"])
        for (line, rest) in [("Can you ask our compnies ", "here "), ("We will see the compnies ", "there ")] {
            typist.type(line)
            XCTAssertTrue(typist.field.hasSuffix("companies "), line)
            typist.delete()
            typist.type(rest)
            XCTAssertEqual(typist.field.components(separatedBy: "\n").last, line + rest)
            typist.pressReturn()
            typist.wait(5)
        }
        XCTAssertEqual(typist.learned, ["compnies"])
    }

    // MARK: At Return

    /// Fails without: the question about the whole line, and both fixes as one.
    func testALineIsPutRightBeforeItIsSent() throws {
        for app in [chat, terminal] {
            let typist = try typist(app: app, ["it": "is"])
            typist.lettersUntilTheAnswer = 100 // what was asked ahead comes too late
            typist.type("The key it in teh")
            typist.pressReturn()
            XCTAssertEqual(typist.lastLine, "The key is in the", app)
            XCTAssertEqual(typist.lastKeys?.back, "it in teh", app)
            XCTAssertEqual(typist.fixes, ["teh>the", "it>is"], app)
        }
    }

    /// Fails without: each of the tests of `isASentence`, and the line that is sent once more.
    func testWhatReturnLeavesAlone() throws {
        for line in [
            "key it", "from it import that", "So the key it @an", "deploy it staging production", "git commit -m so the key it here",
            "git said the key it here", "The one in $HOME and the key it here",
        ] {
            let typist = try typist(app: terminal, ["it": "is"])
            typist.limits = SureFixes(limits: [.meaningTurner: .init(2, 2, 2, beforeReturn: 0.9)])
            typist.type(line)
            typist.pressReturn()
            XCTAssertEqual(typist.lastLine, line)
            XCTAssertEqual(typist.fixes, [], line)
        }
        let typist = try typist(["it": "is"])
        typist.limits = SureFixes(limits: [.meaningTurner: .init(2, 2, 2, beforeReturn: 0.9)])
        typist.type("The one in $HOME and the key it here")
        typist.pressReturn()
        XCTAssertEqual(typist.lastLine, "The one in $HOME and the key is here", "not in a terminal")
        typist.type("So the key it not here")
        typist.pressReturn()
        XCTAssertEqual(typist.lastLine, "So the key is not here")
        typist.type("So the key it not here")
        typist.pressReturn()
        XCTAssertEqual(typist.lastLine, "So the key it not here", "sent once more, it is meant so")
        typist.type("So the key it not there")
        typist.pressReturn()
        XCTAssertEqual(typist.lastLine, "So the key is not there")
        typist.offersAList = true
        typist.type("So the key it not where")
        typist.pressReturn()
        XCTAssertEqual(typist.lastLine, "So the key it not where", "Return may choose from a list")
    }

    /// Typed more slowly the second time, the answer is there before Return.
    ///
    /// Fails without: the beginnings of that line in `noteChangedByReturn`, and each half of `isTypedOnceMore`.
    func testTheSameLineOnceMoreStays() throws {
        for app in [chat, terminal] {
            let typist = try typist(app: app, ["it": "is"])
            typist.lettersUntilTheAnswer = 100
            typist.type("So the key it not here")
            typist.pressReturn(sendsTheMessage: true)
            XCTAssertEqual(typist.lastLine, "So the key is not here", app)
            typist.lettersUntilTheAnswer = 0
            for _ in 0..<2 {
                typist.type("So the key it not here")
                typist.pressReturn(sendsTheMessage: true)
                XCTAssertEqual(typist.lastLine, "So the key it not here", app)
            }
            typist.type("So the key it on the hook")
            typist.pressReturn(sendsTheMessage: true)
            XCTAssertEqual(typist.lastLine, "So the key is on the hook", "another line that only begins like it")
            typist.lettersUntilTheAnswer = 100
            typist.type("So the key it not")
            typist.pressReturn(sendsTheMessage: true)
            XCTAssertEqual(typist.lastLine, "So the key is not", "a shorter one")
        }
    }

    /// vim takes the letters behind Escape for commands, and a chat program empties its line.
    ///
    /// Fails without: what Escape does in a terminal, for the sentence, the second look, the instant fixer and Delete.
    func testEscapeInATerminalChangesTheLine() throws {
        for shows in [true, false] {
            for keys in [":wq", "dd", " teh end ", "x and the key it gone "] {
                let typist = try typist(app: terminal, ["to": "too", "it": "is"])
                typist.terminalShowsItsText = shows
                typist.lettersUntilTheAnswer = 100
                typist.type("We drove to fast in teh")
                typist.escape()
                typist.lettersUntilTheAnswer = 0
                typist.type(keys)
                typist.pressReturn()
                XCTAssertEqual(typist.lastLine, "We drove to fast in teh" + keys, "\(shows)")
            }
            // Delete behind it is a command as well
            let typist = try typist(app: terminal, ["it": "is"])
            typist.terminalShowsItsText = shows
            typist.type("So the key it ")
            XCTAssertEqual(typist.field, "So the key is ")
            typist.escape()
            typist.delete()
            XCTAssertEqual(typist.field, "So the key is")
            // On an empty line there is nothing to lose
            typist.pressReturn()
            typist.escape()
            typist.type("And the key it ")
            XCTAssertEqual(typist.field, "So the key is\nAnd the key is ")
        }
        // Elsewhere it closes a list or a window, and the text goes on
        let typist = try typist(["it": "is"])
        typist.type("So the key")
        typist.escape()
        typist.type(" it not ")
        XCTAssertEqual(typist.field, "So the key is not ")
        let app = try RepositoryFiles.code(of: "Sources/WriteRight/EventTapController.swift")
        let part = try XCTUnwrap(RepositoryFiles.part(of: app, from: "if keyCode == 53 {", to: "return .pass"))
        for line in ["if buffer.isTerminalApp, !buffer.text.isEmpty {", "invalidateTypedText(in: activeBundleId)", "lastAutoCorrection = nil", "lineWasEdited = true"] { XCTAssertTrue(part.contains(line), line) }
    }

    /// Fails without: `endsWithAPlainWord` at Return, and in front of the question.
    func testReturnAsksForAPlainLastWord() throws {
        for (end, isFixed) in [("here", true), ("here.", true), ("here?!", true), ("\"here\"", true), ("there:wq", false), ("a.txt", false), ("foo_bar", false), ("a/b", false), ("v2", false)] {
            for app in [chat, terminal] {
                let typist = try typist(app: app, ["it": "is"])
                typist.limits = SureFixes(limits: [.meaningTurner: .init(2, 2, 2, beforeReturn: 0.9)])
                typist.type("So the key it \(end)")
                typist.pressReturn()
                XCTAssertEqual(typist.fixes.contains("it>is"), isFixed, "\(app) \(end)")
            }
        }
        XCTAssertTrue(SentenceByItself.endsWithAPlainWord("so the key it on at 5"))
        SentenceByItself().askBeforeReturn(about: "so the key it there:wq", before: .now() + 20) { _ in XCTFail("nothing can come of it"); return nil }
    }

    /// Fails without: the half second in front of Return in a terminal, for both fixes together.
    func testReturnIsNotHeldForLongTyping() throws {
        for (app, isFixed) in [(chat, true), (terminal, false)] {
            let typist = try typist(app: app, ["it": "is"])
            typist.limits = SureFixes(limits: [.meaningTurner: .init(2, 2, 2, beforeReturn: 0.9)])
            typist.type("So the key it not here today")
            typist.pressReturn()
            XCTAssertEqual(typist.fixes, isFixed ? ["it>is"] : [], app)
        }
        let fix = LiveFix(word: String(repeating: "a", count: 11), meant: String(repeating: "b", count: 11))
        XCTAssertTrue(SentenceByItself.isShortEnough(fix, at: .oneByOne(inPieces: false), .beforeReturn))
        XCTAssertFalse(SentenceByItself.isShortEnough(LiveFix(word: fix.word + "aa", meant: fix.meant), at: .oneByOne(inPieces: false), .beforeReturn))
    }

    // MARK: Where it keeps out

    /// Fails without: each of these places in `mayFixTheSentence`, and the test that the words were typed.
    func testWhereItKeepsOut() throws {
        func fixes(app: String = "com.example.chat", _ prepare: (Typist) -> Void) throws -> [String] {
            let typist = try typist(app: app, ["it": "is"])
            prepare(typist)
            typist.type("So the key it not here ")
            typist.pressReturn()
            return typist.fixes
        }
        XCTAssertEqual(try fixes { _ in }, ["it>is"])
        XCTAssertEqual(try fixes(app: terminal) { _ in }, ["it>is"])
        XCTAssertEqual(try fixes(app: terminal) { $0.type("npm run build && ") }, [])
        XCTAssertEqual(try fixes(app: terminal) { $0.type("/") }, [])
        XCTAssertEqual(try fixes(app: terminal) { $0.type("We can see "); $0.arrow() }, [])
        XCTAssertEqual(try fixes(app: terminal) { $0.type("We can see "); $0.tab() }, [])
        XCTAssertEqual(try fixes { $0.type("We can see "); $0.arrow() }, [])
        XCTAssertEqual(try fixes { $0.shortcut(keyCode: 9, fieldAfter: "We can see ") }, [])
        XCTAssertEqual(try fixes { $0.shortcut(keyCode: 9); $0.pressReturn() }, ["it>is"], "the next line is a new one")
        XCTAssertEqual(try fixes { $0.plainKeyboardLayout = false }, [])
        XCTAssertEqual(try fixes { $0.settings.fixesGrammarAsYouType = false }, [])
        XCTAssertEqual(try fixes { $0.settings.floatingGrammarPill = false }, [])
        XCTAssertEqual(try fixes(app: "com.apple.dt.Xcode") { _ in }, [])
        XCTAssertEqual(try fixes(app: "com.apple.dt.Xcode") { $0.settings.autoCorrectInCodeEditors = true }, ["it>is"])
    }

    /// Fails without: the test that every word of the fix was typed here.
    func testWhatSomebodyElseWroteStays() throws {
        let typist = try typist(["it": "is"])
        typist.click(caretAfter: "The key it ")
        typist.type("not here and the door it open ")
        typist.pressReturn()
        XCTAssertEqual(typist.lastLine, "The key it not here and the door is open ")
        // The end of a word that was begun before the click, in a terminal
        for (isCut, isFixed) in [(true, false), (false, true)] {
            var buffer = KeystrokeBuffer(appBundleId: terminal)
            if isCut { buffer.startSomewhere(appBundleId: terminal) }
            buffer.append("ti is on it")
            let byItself = SentenceByItself()
            byItself.remember(Self.answer(buffer.text, "it is on it"), about: buffer.text)
            XCTAssertEqual(byItself.fix(in: buffer.text, buffer: buffer, limits: typist.limits, at: .betweenWords, pace: .app) != nil, isFixed)
        }
        // A text that only ends like the one that was asked about
        let byItself = SentenceByItself()
        byItself.remember(Self.answer("is the key it not here", "is the key is not here"), about: "is the key it not here")
        XCTAssertNotNil(byItself.fix(in: "is the key it not here", buffer: KeystrokeBuffer(text: "is the key it not here"), limits: typist.limits, at: .betweenWords, pace: .app))
        XCTAssertNil(byItself.fix(in: "This the key it not here", buffer: KeystrokeBuffer(text: "This the key it not here"), limits: typist.limits, at: .betweenWords, pace: .app))
        // A field that shows something else than was typed
        let other = try self.typist(["it": "is"])
        other.type("So the key a")
        other.field = "So the key i"
        other.type("t not here ")
        other.pressReturn()
        XCTAssertEqual(other.fixes, [])
    }

    /// Fails without: the line break that must not stand behind the text that was asked about.
    func testNothingIsDoneBehindALineBreak() {
        let text = "so the key it not here", limits = SureFixes(limits: [.meaningTurner: .init(0.9, 0.9, 0.9, beforeReturn: 0.9)])
        for (behind, isFixed) in [(" and we", true), ("\nand we are", false)] {
            let byItself = SentenceByItself(), typed = text + behind
            byItself.remember(Self.answer(text, "so the key is not here"), about: text)
            XCTAssertEqual(byItself.fix(in: typed, buffer: KeystrokeBuffer(text: typed), limits: limits, at: .betweenWords, pace: .app) != nil, isFixed)
        }
    }

    // MARK: The question

    /// Fails without: this limit.
    func testReturnIsHeldForAMomentOnly() {
        XCTAssertLessThanOrEqual(SentenceByItself.longestHoldAtReturn, 0.15)
    }

    /// An app that took long to hand its text over is not asked for it at the end of a word, until a look in a pause was quick.
    ///
    /// Fails without: the time of each look, `readingIsSlow`, and the look of a check that makes up for it.
    @MainActor
    func testASlowAppIsNotReadAtEveryWord() async throws {
        let time = HandClock(), check = SentenceCheck(clock: time.clock), byItself = SentenceByItself()
        var took = 0.005, looks = 0
        func wordEnds() async throws {
            byItself.wordEnded(beside: check, read: { looks += 1; time.spend(took); return "so the key it not" }, ask: { _ in nil }, answered: {})
            try await Task.sleep(for: .seconds(0.1))
        }
        try await wordEnds()
        try await wordEnds()
        XCTAssertEqual(looks, 2)
        took = 0.02
        try await wordEnds()
        XCTAssertEqual(looks, 3, "the first slow one finds out")
        try await wordEnds()
        XCTAssertEqual(looks, 3)
        // A pause: the check looks, and it was quick
        took = 0.005
        let pause = CheckPace(ask: 0.5, show: 1)
        check.begin(pause, read: { _ -> SentenceCheck.Look<Int> in time.spend(took); return .leaveAlone }, ask: { _ -> Int? in nil }, show: { _, _ in }, showNothing: {})
        await time.pass(2)
        try await wordEnds()
        XCTAssertEqual(looks, 4)
        XCTAssertTrue(try RepositoryFiles.code(of: "Sources/WriteRight/EventTapController.swift").contains("byItself.wordEnded(\n            beside: sentenceCheck,"))
    }

    /// The thread the keys wait on is the main one, and the spell checker and the connection have to do without it.
    ///
    /// Fails without: the answer taken on another thread, the end of the waiting, and the pause behind an answer that did not come.
    func testReturnWaitsForTheAnswerAndNotForLong() throws {
        let typed = "so the key it not here", limits = SureFixes(limits: [.meaningTurner: .init(2, 2, 2, beforeReturn: 0.9)])
        var buffer = KeystrokeBuffer(appBundleId: chat)
        buffer.append(typed)
        @Sendable func suggestion(_ text: String, after seconds: TimeInterval) async throws -> GrammarCheckResult? {
            try await GrammarProofreader.suggestion(for: text, model: .newest, personalDictionary: [], ask: { sent in
                try await Task.sleep(for: .seconds(seconds))
                let reply = sent.replacingOccurrences(of: " it ", with: " is ")
                return GrammarProofreader.Answer(content: reply, finishReason: "stop", latencyMs: 1, pieces: [.init(text: reply, logprob: -0.0001)])
            })
        }
        let byItself = SentenceByItself()
        byItself.askBeforeReturn(about: typed, before: .now() + 20) { try await suggestion($0, after: 0.01) }
        XCTAssertEqual(byItself.fix(in: typed, buffer: buffer, limits: limits, at: .beforeReturn, pace: .app)?.keys, LiveFix(word: "it", meant: "is", behind: " not here"))

        let slow = SentenceByItself(), start = Date()
        slow.askBeforeReturn(about: typed, before: .now() + 0.1) { try await suggestion($0, after: 5) }
        XCTAssertLessThan(Date().timeIntervalSince(start), 1)
        XCTAssertNil(slow.fix(in: typed, buffer: buffer, limits: limits, at: .beforeReturn, pace: .app))
        slow.askBeforeReturn(about: typed, before: .now() + 20) { _ in XCTFail("a model that is too slow is left alone for a while"); return nil }
    }

    /// Fails without: the question given up with the next word, and the newest answer alone counting.
    @MainActor
    func testANewQuestionTakesThePlaceOfTheOldOne() async throws {
        let byItself = SentenceByItself(), limits = SureFixes(limits: [.meaningTurner: .init(0.9, 0.9, 0.9, beforeReturn: 0.9)]), check = SentenceCheck()
        var answered: [String] = []
        func ask(_ text: String, _ seconds: TimeInterval, _ result: GrammarCheckResult?) {
            byItself.wordEnded(beside: check, read: { text }, ask: { _ in try await Task.sleep(for: .seconds(seconds)); return result }, answered: { answered.append(text) })
        }
        ask("so the key it", 0.3, Self.answer("so the key it", "so the key is"))
        ask("so the key it not", 0.01, Self.answer("so the key it not", "so the key is not"))
        try await Task.sleep(for: .seconds(0.6))
        XCTAssertEqual(answered, ["so the key it not"])
        XCTAssertTrue(byItself.hasAFix(limits))
        ask("so the key it not here", 0.01, nil)
        try await Task.sleep(for: .seconds(0.3))
        XCTAssertFalse(byItself.hasAFix(limits), "with more to go by it found nothing")
        ask("so the key it", 0.1, Self.answer("so the key it", "so the key is"))
        byItself.giveUp()
        try await Task.sleep(for: .seconds(0.3))
        XCTAssertEqual(answered.count, 2)
        // The text field is a moment behind the keys
        var looks = 0
        byItself.wordEnded(beside: check, read: { looks += 1; return looks == 1 ? nil : "so the key it" }, ask: { _ in nil }, answered: { answered.append("late") })
        try await Task.sleep(for: .seconds(0.3))
        XCTAssertEqual(answered.last, "late")
    }

    // MARK: Text

    /// Fails without: the sentence whose beginning is not there, and the word the field has not taken in yet.
    func testTheSentenceAtTheEnd() {
        func sentence(_ text: String, _ typed: String, _ isWhole: Bool = true) -> String? { SentenceByItself.sentence(atTheEndOf: text, typed: typed, isWhole: isWhole) }
        XCTAssertEqual(sentence("We left.\nThe key it not ", "The key it not "), "The key it not")
        XCTAssertEqual(sentence("the key it not\u{00A0}", "it not "), "the key it not")
        XCTAssertNil(sentence("the key it", "the key it not "))
        XCTAssertNil(sentence("the key it not ", "it not ", false))
        XCTAssertEqual(sentence("left.\nThe key it not ", "it not ", false), "The key it not")
        let byItself = SentenceByItself(), text = "so the key it not here"
        byItself.remember(Self.answer(text, "so the key is not here"), about: text + " today")
        XCTAssertFalse(byItself.hasAFix(SureFixes(limits: [.meaningTurner: .init(0, 0, 0, beforeReturn: 0)])), "an answer about another text")
        byItself.remember(Self.answer(text, "so the key is not here"), about: text)
        XCTAssertTrue(byItself.hasAFix(SureFixes(limits: [.meaningTurner: .init(0, 0, 0, beforeReturn: 0)])))
    }

    /// Fails without: the words both fixes share, whichever reaches further back.
    func testTwoFixesAreOne() {
        func both(_ text: String, _ first: LiveFix, _ second: LiveFix) -> String {
            let one = LiveFix.both(first, second, in: text)
            XCTAssertTrue(text.hasSuffix(one.original))
            return text.dropLast(one.original.count) + one.replacement
        }
        XCTAssertEqual(both("the key it in teh", LiveFix(word: "teh", meant: "the"), LiveFix(word: "it", meant: "is", behind: " in the")), "the key is in the")
        XCTAssertEqual(both("we met compnies there teh", LiveFix(word: "compnies", meant: "companies", behind: " there teh"), LiveFix(word: "teh", meant: "the")), "we met companies there the")
    }

    // MARK: The switch

    /// Fails without: the switch kept, and its first state taken from one place.
    func testTheSwitch() throws {
        let name = "writeright-sentence-\(UUID().uuidString)", defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.fixesGrammarAsYouType, SentenceByItself.isOnAtFirst)
        settings.fixesGrammarAsYouType.toggle()
        XCTAssertEqual(AppSettings(defaults: defaults).fixesGrammarAsYouType, !SentenceByItself.isOnAtFirst)
        let tab = try RepositoryFiles.code(of: "Sources/WriteRight/SettingsTab.swift")
        XCTAssertTrue(tab.contains("Toggle(isOn: $settings.fixesGrammarAsYouType)"))
    }

    /// The app's own part, which a test cannot load (see `OverlayCallsTests`).
    ///
    /// Fails without: each of these lines in the app's code.
    func testTheAppDoesWhatTheTypistDoes() throws {
        let app = try RepositoryFiles.code(of: "Sources/WriteRight/EventTapController.swift")
        func part(_ start: String, _ end: String) throws -> String { try XCTUnwrap(RepositoryFiles.part(of: app, from: start, to: end), start) }
        func holds(_ part: String, _ lines: [String]) { for line in lines { XCTAssertTrue(part.contains(line), line) } }
        holds(app, ["learner.noteSentenceFix(sentenceFix, buffer: buffer)\n                        noteSentenceFix(", "pace: replacer.keyPace(inTerminal: typed.isTerminalApp),", "learner.cameBack($0, after: $1, in: typed.appBundleId)", "originalWord: span.word,", "ofTheSentence: sentenceFix", "originalWord: fix.keys.word, correctedWord: fix.keys.meant, delimiter: fix.keys.behind,", "ofTheSentence: fix\n", "if mayAct || effect == .leavesText { byItself.giveUp() }", "if hasCtrl || keyCode != 1 && keyCode != 8 { lineWasEdited = true }"])
        holds(try part("if Self.navigationKeyCodes.contains(keyCode)", "if keyCode == 36"), ["lineWasEdited = true"])
        holds(try part("private func fixBeforeReturn(", "private func returnInIPadApp("), [
            "DispatchTime.now() + SentenceByItself.longestHoldAtReturn", "sentenceFixBeforeReturn(after: span, in: bundleId, before: latest)",
            "sentence?.whole ?? span", "byItself.noteChangedByReturn(line)",
        ])
        holds(try part("if keyCode == 51 {", "if !inputSource.isPlainKeyboardLayout {"), ["learner.noteSentenceUndo(fix, buffer: before)"])
        holds(try part("private func mayFixTheSentence(", "private func textToFix("), [
            "inputSource.isPlainKeyboardLayout && !buffer.lineTainted && !lineWasEdited", "placeLeftAlone(in: bundleId, guardsCommands: guardsCommands) == nil",
        ])
        holds(try part("private func isStillTyping(", "private func textToFix("), [
            "NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundleId", "settings.isEnabled && !settings.isAppIgnored(bundleId) && !IsSecureEventInputEnabled()",
        ])
        holds(try part("private func textToFix(", "private func askAboutTheSentence("), [
            "terminalDisplaysTypedLine(typed)", "caret.kind == .editableText, !caret.offersAList", "!AccessibilityContext.lineGoesOnBehindTheCaret()",
        ])
        holds(try part("private func putTheSentenceRight(", "private func sentenceFixBetweenWords("), ["keyTap.whileKeysWait {", "self.isStillTyping(behind: asked, in: bundleId), self.buffer.text == asked,", "let fix = self.sentenceFixBetweenWords(in: bundleId)", "self.learner.noteSentenceFix(fix, buffer: self.buffer)\n            self.noteSentenceFix(", "self.floatingPill.hideOverlaysOnly()"])
        holds(try part("private func sentenceFixBeforeReturn(", "func giveUpCheck()"), ["guardsCommands: true", "textToFix(beforeReturn: true)", "before: latest", "SentenceByItself.isShortEnough(whole"])
        let endOfLine = try RepositoryFiles.code(of: "Sources/WriteRight/EndOfLine.swift")
        holds(endOfLine, ["let proposed = lettersProposed(behind: end, in: element,", "CFRange(location: end + proposed, length: 1)"])
        holds(try part("private var sureFixes: SureFixes? {", "private func anotherTextBegins"), ["settings.fixesGrammarAsYouType, settings.floatingGrammarPill, llamaManager.isServing"])
        XCTAssertEqual(app.components(separatedBy: "        anotherTextBegins()\n").count, 3, "a click and another app")
        holds(try part("private func lineEnded() {", "floatingPill.lineEnded()"), ["byItself.lineEnded()", "lineWasEdited = false"])
    }
}
