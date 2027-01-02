import XCTest
@testable import WriteRightCore

/// A word that was left as it was typed, looked at once more when there are words behind it.
final class SecondLookTests: XCTestCase {
    /// Gives the replies a test wrote down: for a sentence as it was typed, what the model writes behind the words in front.
    private final class ScriptedReader: ReplyReading {
        var isReady = true, serverStart = "1"
        var secondLook: SecondLook.Limits? = SecondLook.Limits(none: 0.5, some: 0.6, much: 0.9, split: 0.8)
        var replies: [String: String] = [:]
        var probability = 0.99
        private(set) var asked: [String] = []

        func reply(to word: SecondLook.Word, deadline: DispatchTime) -> SecondLook.Reply? {
            asked.append(word.sentence)
            guard let text = replies[word.sentence] else { return nil }
            return SecondLookTests.reply(text, firstWord: probability)
        }
    }

    /// The first word takes two pieces, as likely together as `firstWord`.
    private static func reply(_ text: String, firstWord: Double, isWhole: Bool = true) -> SecondLook.Reply {
        let end = text.dropFirst().firstIndex(of: " ") ?? text.endIndex, middle = text.index(after: text.startIndex)
        return SecondLook.Reply(pieces: [
            .init(text: String(text[..<middle]), logprob: log(firstWord) / 2), .init(text: String(text[middle..<end]), logprob: log(firstWord) / 2),
            .init(text: String(text[end...]), logprob: log(0.2)),
        ], isWhole: isWhole)
    }

    private func typist(app: String = "com.example.chat", _ replies: [String: String]) throws -> (Typist, ScriptedReader) {
        let name = "writeright-second-\(UUID().uuidString)", defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        let typist = Typist(settings: AppSettings(defaults: defaults), app: app), reader = ScriptedReader()
        // The model is not sure about any word by itself
        typist.corrector.wordJudge = ScriptedJudge(confirm: { _, _, _ in .notSure }) { _, _ in .notSure }
        reader.replies = replies
        typist.secondLook = SecondLook(reader: reader, pauseAfterFailure: 0)
        return (typist, reader)
    }

    private let terminal = "com.apple.Terminal"

    // MARK: At the keys

    /// Fails without: the second look behind the fixer, the words behind the word in the keys of the fix and in the record of what was typed.
    func testAWordThatWasLeftIsFixedWhenTheNextOneIsThere() throws {
        for app in ["com.example.chat", terminal] {
            let (typist, reader) = try typist(app: app, ["We met the compnies there": " companies there"])
            typist.type("We met the compnies ")
            XCTAssertEqual(typist.field, "We met the compnies ")
            XCTAssertEqual(reader.asked, [])
            typist.type("there ")
            XCTAssertEqual(typist.field, "We met the companies there ")
            XCTAssertEqual(typist.buffer.text, "We met the companies there ")
            XCTAssertEqual(typist.fixes, ["compnies>companies"])
            XCTAssertEqual(typist.lastKeys?.back, "compnies there")
            typist.type("and left ")
            XCTAssertEqual(typist.field, "We met the companies there and left ")
            XCTAssertEqual(reader.asked, ["We met the compnies there"], "a word that is right now is not looked at")
        }
    }

    /// Fails without: the second of the two words behind it, and the end of the looking after that.
    func testItIsLookedAtTwiceAndNoMore() throws {
        let (typist, reader) = try typist([
            "The compnies there": " compnies there", "The compnies there are": " companies there", "The compnies there are good": " companies there",
        ])
        typist.type("The compnies there ")
        XCTAssertEqual(typist.field, "The compnies there ")
        typist.type("are ")
        XCTAssertEqual(typist.field, "The companies there are ")
        XCTAssertEqual(reader.asked, ["The compnies there", "The compnies there are"])

        let (other, otherReader) = try self.typist([:])
        other.type("The compnies there are good people ")
        XCTAssertEqual(other.field, "The compnies there are good people ")
        XCTAssertEqual(otherReader.asked, ["The compnies there", "The compnies there are"])
    }

    /// Fails without: the first word of a line, for which the fixer has nothing to go by.
    func testTheFirstWordOfALine() throws {
        let (typist, reader) = try typist(["exsperiance is": "experience is"])
        typist.isMultiLine = false
        typist.type("exsperiance is ")
        XCTAssertEqual(typist.field, "experience is ")
        XCTAssertEqual(reader.asked, ["exsperiance is"])
    }

    /// Fails without: nothing but words behind it, one space between them, and no more of them than `furthestBack` allows.
    func testOnlyWordsMayStandBehindIt() throws {
        for text in ["We met the compnies, there ", "We met the compnies  there ", "We met the compnies (there) ", "We met the compnies 2 ", "We met the compnies incomprehensibilitiesxxxx "] {
            let (typist, reader) = try typist([:])
            typist.type(text)
            XCTAssertEqual(reader.asked, [], text)
            XCTAssertEqual(typist.field, text)
        }
    }

    /// In a terminal every key takes its time. Fails without: `isTypedSoonEnough`.
    func testInATerminalOnlyAShortWayBack() throws {
        for (app, field) in [("com.example.chat", "We met the companies everywhere "), (terminal, "We met the compnies everywhere ")] {
            let (typist, _) = try typist(app: app, ["We met the compnies everywhere": " companies everywhere"])
            typist.type("We met the compnies everywhere ")
            XCTAssertEqual(typist.field, field)
        }
    }

    /// Names, words of companies and tools, words of the person's own, capitals, words of two letters, British spelling.
    ///
    /// Fails without: each of the conditions in `mayBeASlip`.
    func testWordsThatAreNoSlips() throws {
        let (typist, reader) = try typist([:])
        typist.settings.addPersonalWord("compny")
        for word in ["compny", "Compnies", "COMPNIES", "brex", "wealthfront", "doordash", "kubectl", "checkr", "groww", "productiv", "kim", "colour", "website", "compnie's", "xq"] {
            typist.type("we met \(word) there are ")
            typist.pressReturn()
        }
        XCTAssertEqual(reader.asked, [])
        // Put back in small letters, or left so
        for name in ["svetlana", "dmitri", "giovanni"] {
            XCTAssertEqual(typist.corrector.wordsLeft(in: "We met \(name) there"), [], name)
        }
        XCTAssertEqual(typist.corrector.wordsLeft(in: "We met the compnies there").map(\.typed), ["compnies"])
    }

    /// "a very im- portant meeting" became "im- important meeting", and "char- acter" became "char- after". The check of the sentence puts the halves together. Fails without: `isTheSecondHalf`, in
    /// `wordsLeft` and in `correctWord`, and the question whether the two are a word.
    func testTheSecondHalfOfABrokenWordStays() throws {
        // Without a model the letters decide at the first look
        let corrector = try typist([:]).0.corrector, byTheLetters = FastTypoCorrector()
        for (front, half) in [("a very im-", "portant"), ("these are the instruc-", "tions"), ("we saw the Gov-", "ernment"), ("that is the (dif-", "ference"), ("that is a char-", "acter"), ("we have no an-", "swers"), ("it is the com-", "piler")] {
            XCTAssertEqual(corrector.wordsLeft(in: "\(front) \(half) here"), [], half)
            XCTAssertNil(byTheLetters.correctWord(half, inSentence: "\(front) \(half)", personalDictionary: []), half)
        }
        // A hyphen in place of a dash, and one inside of a word
        for front in ["we were late-", "a well-made"] {
            XCTAssertEqual(corrector.wordsLeft(in: "\(front) compnies here").map(\.typed), ["compnies"], front)
            XCTAssertEqual(byTheLetters.correctWord("teh", inSentence: "\(front) teh", personalDictionary: []), "the", front)
        }
    }

    /// "set foo_bar to nul" became "null". Fails without: `isANameFromCode` in `wordsLeft`.
    func testNextToANameFromCodeAnUnknownWordStays() throws {
        let corrector = try typist([:]).0.corrector
        for (line, isLeft) in [("set foo_bar to compnies there", true), ("the compnies in max_2 are", true), ("we _really_ met compnies there", false), ("a _ b compnies there", false)] {
            XCTAssertEqual(corrector.wordsLeft(in: line).isEmpty, isLeft, line)
        }
        XCTAssertFalse(corrector.wordsLeft(in: "set foo_bar to one\nwe met compnies there").isEmpty, "another line")
    }

    /// Fails without: the test of what was typed just now, and of the word that may have begun before a click.
    func testAWordThatWasNotTypedJustNowStays() throws {
        let (typist, reader) = try typist(["We met the compnies there": " companies there"])
        typist.click(caretAfter: "We met the compnies ")
        typist.type("there ")
        XCTAssertEqual(typist.field, "We met the compnies there ")
        // The end of a word typed onto the rest of it
        typist.click(caretAfter: "We met the com")
        typist.type("pnies there ")
        XCTAssertEqual(typist.field, "We met the compnies there ")
        XCTAssertEqual(reader.asked, [])
        // In a terminal nobody knows what stands in front after a click
        var buffer = KeystrokeBuffer()
        buffer.startSomewhere(appBundleId: terminal)
        buffer.append("compnies there")
        let word = SecondLook.Word(typed: "compnies", front: "", behind: " there")
        XCTAssertFalse(SecondLook.wasTyped(word, in: buffer))
        buffer.submitLine()
        buffer.append("compnies there")
        XCTAssertTrue(SecondLook.wasTyped(word, in: buffer))
    }

    /// Fails without: the command guard in front of the second look, and no model where there is none or where it was not measured.
    func testPlacesWhereNothingIsAsked() throws {
        let (typist, reader) = try typist(app: terminal, [:])
        typist.type("git compnies there are ")
        XCTAssertEqual(reader.asked, [])
        let (other, otherReader) = try self.typist([:])
        otherReader.secondLook = nil
        other.type("We met the compnies there ")
        otherReader.secondLook = SecondLook.Limits(none: 0.5, some: 0.5, much: 0.5, split: 0.5)
        otherReader.isReady = false
        other.type("and the compnies there ")
        XCTAssertEqual(otherReader.asked, [])
    }

    /// Delete right behind it puts the word back and nothing else, and who goes on writing then has said that the word is meant.
    ///
    /// Fails without: the words behind the word in `LastAutoCorrection`, and the learner told of the word alone, at the place where it stands.
    func testDeletePutsTheWordBackForGood() throws {
        let (typist, reader) = try typist(["We met the compnies there": " companies there"])
        typist.type("We met the compnies there ")
        XCTAssertEqual(typist.field, "We met the companies there ")
        typist.delete()
        XCTAssertEqual(typist.field, "We met the compnies there ")
        XCTAssertEqual(typist.buffer.text, "We met the compnies there ")
        typist.type("are ")
        XCTAssertEqual(typist.field, "We met the compnies there are ")
        XCTAssertEqual(typist.learned, ["compnies"])
        typist.type("and the compnies there ")
        XCTAssertEqual(typist.field, "We met the compnies there are and the compnies there ")
        XCTAssertEqual(reader.asked.count, 1)
    }

    /// The terminal showed the line this time and did not hand it over the time before: nothing of it may be learned.
    ///
    /// Fails without: `unseenLine` in `decideEarlier`.
    func testNothingIsLearnedFromALineNobodySaw() throws {
        let (typist, _) = try typist(app: terminal, ["We met the compnies there": " companies there"])
        typist.type("We met the compnies there")
        typist.learner.noteLineNotSeenOnScreen(buffer: typist.buffer)
        typist.type(" ")
        XCTAssertEqual(typist.fixes, ["compnies>companies"])
        typist.delete()
        typist.type("are ")
        XCTAssertEqual(typist.learned, [])
    }

    /// Return sends the line, so a sentence has to stand there, as for the word in front of Return.
    ///
    /// Fails without: the second look at Return, and `mayBeFixed` in front of it.
    func testReturn() throws {
        for app in ["com.example.chat", terminal] {
            let replies = ["We met the compnies there": " companies there", "green exsperiance is": " experience is", "Green exsperiance is": " experience is"]
            let (typist, _) = try typist(app: app, replies)
            typist.type("We met the compnies there")
            typist.pressReturn(sendsTheMessage: true)
            XCTAssertEqual(typist.lastLine, "We met the companies there")
            XCTAssertEqual(typist.buffer.lastSubmittedLine, "We met the companies there")
            // Typed the same once more, it was meant so
            typist.type("We met the compnies there")
            typist.pressReturn(sendsTheMessage: true)
            XCTAssertEqual(typist.lastLine, "We met the compnies there")
            typist.type("green exsperiance is")
            typist.pressReturn(sendsTheMessage: true)
            XCTAssertEqual(typist.lastLine.lowercased(), "green exsperiance is")
        }
        // Return may choose from the list, and every key changes what it offers
        let (typist, reader) = try typist(["We met the compnies there": " companies there"])
        typist.offersAList = true
        typist.type("We met the compnies there")
        typist.pressReturn()
        XCTAssertEqual(typist.lastLine, "We met the compnies there")
        XCTAssertEqual(reader.asked, [])
    }

    /// Where Return waits until the keys are in the text, no fix takes more of them than can be waited for.
    ///
    /// Fails without: the pace of `.appForIPad` in `CorrectionKeys.typingTime`.
    func testNoFixInFrontOfReturnTakesTooManyKeys() throws {
        for (behind, keys, isMade) in [("there tomorrow", 39, true), ("there yesterday", 41, false)] {
            for isMadeForIPad in [true, false] {
                let fix = LiveFix(word: "compnies", meant: "companies", behind: " " + behind)
                XCTAssertEqual(fix.keys, keys)
                let (typist, _) = try typist(["We met the compnies \(behind)": " companies \(behind)"])
                typist.isMadeForIPad = isMadeForIPad
                typist.type("We met the compnies \(behind)")
                typist.pressReturn(sendsTheMessage: true)
                XCTAssertEqual(typist.lastLine, "We met the \(isMade || !isMadeForIPad ? "companies" : "compnies") \(behind)")
            }
        }
    }

    /// The app's own part, which a test cannot load (see `OverlayCallsTests`).
    ///
    /// Fails without: each of these lines in the app's code.
    func testTheAppDoesWhatTheTypistDoes() throws {
        let app = try RepositoryFiles.code(of: "Sources/WriteRight/EventTapController.swift")
        for line in [
            "secondLook = SecondLook(reader: scorer)",
            "originalWord: span.word,", "correctedWord: span.meant,", "delimiter: span.behind + typed,",
            "buffer.replaceTrailingWord(oldLength: span.original.count, with: span.replacement, delimiter: delimiter)",
            ") || mayTakeASecondLook(in: typedText)", "firstLook: { mayFix() || mayTakeASecondLook(in: typedText) },",
            "} ?? secondLook(in: allowed.text, upTo: last, onScreen: allowed.onScreen, before: latest)",
            "?? secondLook(in: allowed.text, upTo: last, onScreen: allowed.onScreen, before: latest, beforeReturn: true)",
            "in: typedText, personalDictionary: settings.personalDictionary, inTerminal: buffer.isTerminalApp",
            "before: latest, pace: replacer.keyPace(inTerminal: buffer.isTerminalApp), onScreen: onScreen, beforeReturn: beforeReturn",
            "return .open((text: typedText, fieldStartCapital: false, onScreen: onScreen, offersAList: false))",
        ] { XCTAssertTrue(app.contains(line), line) }
        XCTAssertEqual(app.components(separatedBy: "let latest = DispatchTime.now() + SecondLook.longestHold").count, 3)
    }

    // MARK: The reply

    private func answer(_ reply: String, to word: SecondLook.Word, firstWord: Double = 0.9, isWhole: Bool = true) -> SecondLook.Answer? {
        SecondLook.answer(
            in: Self.reply(reply, firstWord: firstWord, isWhole: isWhole), about: word, limits: SecondLook.Limits(none: 0.1, some: 0.2, much: 0.3, split: 0.4),
            isKnown: FastTypoCorrector().isAWordPeopleUse
        )
    }

    /// Fails without: the product over the pieces of the word and of no other, the limits by the letters, the word that is two.
    func testWhatIsReadInTheReply() throws {
        let word = SecondLook.Word(typed: "compnies", front: "the", behind: " there are")
        let found = try XCTUnwrap(answer(" companies there are", to: word))
        XCTAssertEqual(found.word, "companies")
        XCTAssertEqual(found.probability, 0.9, accuracy: 0.0001)
        XCTAssertEqual(found.limit, 0.1)
        // Marks and capitals of the model do not count, and the word behind may be put right as well
        XCTAssertEqual(answer(" companies, There", to: word)?.word, "companies")
        XCTAssertEqual(answer(" never mind", to: SecondLook.Word(typed: "nevver", front: "oh", behind: " mindd"))?.word, "never")
        XCTAssertNil(answer(" a of people", to: SecondLook.Word(typed: "alot", front: "with", behind: " lot")))
        let two = try XCTUnwrap(answer(" a lot of", to: SecondLook.Word(typed: "alot", front: "with", behind: " of people")))
        XCTAssertEqual(two.word, "a lot")
        XCTAssertEqual(two.limit, 0.4)
    }

    /// How sure a model has to be of a word with a capital or without belongs to that model.
    ///
    /// Fails with: the limits of one model for the other, and without one of the four places where they are asked for.
    func testEachModelHasItsOwnLimits() throws {
        for (model, plain, two, firstIsTwo, first) in [(MeasuredModel.compactReader, 0.6, 0.7, 0.95, 0.98), (.compactReader3, 0.75, 0.8, 0.97, 0.95)] {
            let limits = try XCTUnwrap(model.wordAsking.secondLook)
            func limit(_ reply: String, _ typed: String) -> Double? {
                let word = SecondLook.Word(typed: typed, front: "", behind: " there are")
                return SecondLook.answer(in: Self.reply(reply, firstWord: 0.9), about: word, limits: limits, isKnown: { _ in true })?.limit
            }
            XCTAssertEqual(limit(" companies there are", "compnies"), plain, "\(model)")
            XCTAssertEqual(limit(" a lot there are", "alot"), two, "\(model)")
            XCTAssertEqual(limit(" Thank you there are", "Thankyou"), firstIsTwo, "\(model)")
            XCTAssertEqual(limit(" Change there are", "Chag"), first, "\(model)")
        }
    }

    /// Fails without: each of the reasons to leave the word.
    func testWhatIsNotTakenFromTheReply() {
        let word = SecondLook.Word(typed: "compnies", front: "the", behind: " there are")
        for reply in [" compnies there are", " Compnies there", " companies were", " companies", " big companies there", " Companies there", " people there", " compinies there", "companies there", " compan ies there"] {
            XCTAssertNil(answer(reply, to: word), reply)
        }
        // The word is not over yet: "company" may become "companywide"
        XCTAssertNil(answer(" companies", to: word, isWhole: false))
    }

    /// Fails without: the limit. Below it the word stays.
    func testWhereTheModelIsNotSureTheWordStays() throws {
        let (typist, reader) = try typist(["We met the compnies there": " companies there"])
        reader.probability = 0.49
        typist.type("We met the compnies there ")
        XCTAssertEqual(typist.field, "We met the compnies there ")
    }

    /// Fails without: the pause after an answer that did not come, and its end with another start of the server.
    func testAfterAMissNothingIsAskedForAWhile() {
        let reader = ScriptedReader(), look = SecondLook(reader: reader, pauseAfterFailure: 60)
        let word = SecondLook.Word(typed: "compnies", front: "the", behind: " there")
        func ask(_ seconds: TimeInterval = 5) -> String? { look.meant(by: word, before: .now() + seconds, isKnown: { _ in true }) }
        XCTAssertNil(ask(0.001), "no time left: not asked, and no miss")
        XCTAssertEqual(reader.asked.count, 0)
        XCTAssertNil(ask())
        XCTAssertNil(ask())
        XCTAssertEqual(reader.asked.count, 1)
        reader.serverStart = "2"
        reader.replies = ["the compnies there": " companies there"]
        XCTAssertEqual(ask(), "companies")
    }

    // MARK: The request

    private final class Server: URLProtocol {
        nonisolated(unsafe) static var asked: [[String: Any]] = []
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func stopLoading() {}
        override func startLoading() {
            var data = request.httpBody ?? Data()
            if let stream = request.httpBodyStream {
                stream.open()
                var bytes = [UInt8](repeating: 0, count: 8192)
                while case let count = stream.read(&bytes, maxLength: bytes.count), count > 0 { data.append(bytes, count: count) }
            }
            var answer = #"{"tokens":[1,2]}"#
            if request.url?.path == "/completion" {
                Self.asked.append((try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:])
                answer = #"{"stop_type":"limit","completion_probabilities":[{"token":" compan","bytes":[32,99,111,109,112,97,110],"logprob":-0.1},{"token":"ies","bytes":[105,101,115],"logprob":-0.2},{"token":" there","bytes":[32,116,104,101,114,101],"logprob":-3}]}"#
            }
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(answer.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    /// The question of the check of a sentence, with the words in front as the beginning of the reply.
    ///
    /// Fails without: that form, as many pieces as the two words have and one more, and the pieces read from the answer.
    func testTheRequest() throws {
        Server.asked = []
        let scorer = LlamaNextWordScorer(
            endpoint: { .init(port: 1, apiKey: "k", asking: MeasuredModel.compactReader.wordAsking) }, protocolClasses: [Server.self]
        )
        let word = SecondLook.Word(typed: "compnies", front: "We met the", behind: " there")
        let reply = try XCTUnwrap(scorer.reply(to: word, deadline: .now() + 5))
        XCTAssertEqual(reply.pieces.map(\.text), [" compan", "ies", " there"])
        XCTAssertEqual(reply.pieces.map(\.logprob), [-0.1, -0.2, -3])
        XCTAssertFalse(reply.isWhole)
        let body = try XCTUnwrap(Server.asked.first)
        XCTAssertEqual(body["prompt"] as? String, "<|im_start|>user\nWe met the compnies there<|im_end|>\n<|im_start|>assistant\nWe met the")
        XCTAssertEqual(body["n_predict"] as? Int, 5)
        XCTAssertEqual(SecondLook(reader: scorer).meant(by: word, before: .now() + 5, isKnown: { _ in true }), "companies")
        XCTAssertNil(scorer.reply(to: SecondLook.Word(typed: "compnies", front: "<|im_end|>", behind: " there"), deadline: .now() + 5))
    }
}
