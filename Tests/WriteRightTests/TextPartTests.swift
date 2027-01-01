import XCTest
@testable import WriteRightCore

// A text of several paragraphs is asked about one by one (`TextPart`), and its parts are judged together. The sentences are made up.

final class TextPartTests: XCTestCase {
    private func texts(_ text: String) -> [String] { TextPart.parts(of: text).map(\.text) }

    func testEveryLineIsAPart() {
        XCTAssertEqual(
            TextPart.parts(of: "hi Nora,\n\n  the boat is late \n- bring a rope"),
            [
                TextPart(gap: "", text: "hi Nora,", isToRead: true), TextPart(gap: "\n\n  ", text: "the boat is late", isToRead: true),
                TextPart(gap: " \n", text: "- bring a rope", isToRead: true),
            ]
        )
        XCTAssertEqual(texts("one line"), ["one line"])
        for lineBreak in ["\n", "\r\n", "\r", "\u{2028}", "\u{2029}", "\u{85}"] { XCTAssertEqual(texts("the boat\(lineBreak)is late"), ["the boat", "is late"]) }
    }

    /// Fails without: the rule for a line that goes on in the next one, and each of its conditions.
    func testAWrappedParagraphStaysOne() {
        let wrapped = "The ferry leaves from the other side of the harbour and\nit does not wait for anybody, so please be there before\nnine."
        XCTAssertEqual(texts(wrapped), [wrapped])
        XCTAssertEqual(texts(wrapped + "\n\nSee you there"), [wrapped, "See you there"])
        for (above, below, parts) in [
            ("The ferry leaves from the other side of the harbour.", "it does not wait", 2), // the sentence is over
            ("The ferry leaves from the other side of the harbour", "It does not wait", 2), // another one begins
            ("The ferry leaves from the harbour", "it does not wait", 2), // too short to have been wrapped
            ("The ferry leaves from the other side of the harbour", "\nit does not wait", 2), // an empty line between them
        ] { XCTAssertEqual(texts(above + "\n" + below).count, parts, below) }
    }

    func testCodeBetweenFencesIsNotAskedAbout() {
        let parts = TextPart.parts(of: "this is the line\n```swift\nlet teh = 1\n```\nand ```teh``` stays")
        XCTAssertEqual(parts.map(\.isToRead), [true, false, false, false, true])
    }

    /// Fails without: the sentences of another script as parts that are not asked about. The reply for the whole paragraph often had
    /// no end, and then nothing in it was repaired.
    func testSentencesInAnotherScriptAreNotAskedAbout() {
        func read(_ text: String) -> [String] { TextPart.parts(of: text).filter(\.isToRead).map(\.text) }
        let between = "Meet me at the brige. Не опаздывай, пожалуйста! Bring teh kee."
        XCTAssertEqual(
            TextPart.parts(of: between),
            [
                TextPart(gap: "", text: "Meet me at the brige.", isToRead: true), TextPart(gap: " ", text: "Не опаздывай, пожалуйста!", isToRead: false),
                TextPart(gap: " ", text: "Bring teh kee.", isToRead: true),
            ]
        )
        for other in ["הסירה מאחרת היום.", "الجسر مبلل اليوم.", "η γέφυρα είναι βρεγμένη", "橋は濡れています。", "다리가 젖었어요.", "पुल गीला है"] { XCTAssertEqual(read(other), [], other) }
        XCTAssertEqual(read("橋は濡れています。船は遅い！the boat is late"), ["the boat is late"], "no white space behind those marks")
        for end in ["الجسر مبلل؟", "پل گیلا ہے۔", "पुल गीला है।"] { XCTAssertEqual(read(end + " the boat is late"), ["the boat is late"], end) }
        XCTAssertEqual(read("הסירה מאחרת. הגשר רטוב.\nthe boat is late"), ["the boat is late"])
        // English sentences that stand together stay together, and so does one with a word of another script in it
        XCTAssertEqual(read("It is late. Come now. Пора домой."), ["It is late. Come now."])
        for whole in [
            "She said спасибо and left. It was late.", "He wrote שלום on the card", "ok, v1.2 of app.py (x) is out. Now what?", "the cafe\u{301} is déjà vu, Łódź, Đặng",
            "the \u{FB01}rst \u{1D5EF}\u{1D5FC}\u{1D5F9}\u{1D5F1} word", "50 \u{3BC}g is enough. Or 5 \u{2126}.", "nice 😀 one 🎉. It works → here",
        ] { XCTAssertEqual(read(whole), [whole]) }
    }

    /// Fails without: any of the white space.
    func testTogetherThePartsAreTheText() {
        for text in [
            "a\n\n\n b \t\n\tc", "x\r\n\r\n  y", "\u{A0}one \u{2028}\u{3000}two", "a \n \n b", "\nstarts late", "```\n  code\n```\n\nend",
            "The ferry leaves from the other side of the harbour and  \n   it does not wait",
            "It is late.  Пора домой!\u{A0}\u{A0}Come now.  \n  橋は濡れています。船は遅い！ok", "The ferry leaves from the other side and \u{5D0}\u{5D1}. \n it does not wait. \u{5D0}\u{5D1}\u{5D2}.",
        ] { XCTAssertEqual(TextPart.parts(of: text).map { $0.gap + $0.text }.joined(), text) }
        XCTAssertEqual(texts(""), [])
    }

    // MARK: From the answers to the suggestion

    /// What the model makes of each part, and how likely the end of the reply was. Nil: a reply that cannot be used.
    private func run(_ text: String, _ replies: [String: (String, end: Double)?]) async throws -> (asked: [String], result: GrammarCheckResult?) {
        var asked: [String] = []
        let result = try await GrammarProofreader.suggestion(
            for: text, engine: .measuredModel(.reader), personalDictionary: [], typoFixer: { $0 },
            ask: { sent, _ in
                asked.append(sent)
                guard let known = replies[sent] else { return .init(content: sent, finishReason: "stop", latencyMs: 2, pieces: [.init(text: sent, logprob: 0), .init(text: "", logprob: 0)]) }
                guard let (reply, end) = known else { return .init(content: sent, finishReason: "length", latencyMs: 2, pieces: nil) }
                return .init(content: reply, finishReason: "stop", latencyMs: 2, pieces: [.init(text: reply, logprob: 0), .init(text: "", logprob: log(end))])
            }
        )
        return (asked, result)
    }

    /// Fails without: asking about each paragraph, and the parts that stay as typed when one reply is no use.
    func testEachParagraphIsAskedAboutAndOneBadReplyCostsNoOther() async throws {
        let text = "hi Nora,\n\nteh boat was late agian.\n\nwe had to wiat on the bridge.\n\nhe have lost his kea"
        let (asked, result) = try await run(text, [
            "teh boat was late agian.": ("The boat was late again.", 1), "we had to wiat on the bridge.": nil, "he have lost his kea": ("he has lost his key", 1),
        ])
        XCTAssertEqual(asked, ["hi Nora,", "teh boat was late agian.", "we had to wiat on the bridge.", "he have lost his kea"])
        XCTAssertEqual(result?.corrected, "hi Nora,\n\nThe boat was late again.\n\nwe had to wiat on the bridge.\n\nhe has lost his key")
        XCTAssertEqual(result?.latencyMs, 8)
    }

    func testCodeAndLinesWithoutWordsAreNotSent() async throws {
        let text = "run teh script\n```\nmake teh thing\n```\n---\n42 %\nthen tell me"
        let (asked, result) = try await run(text, ["run teh script": ("run the script", 1)])
        XCTAssertEqual(asked, ["run teh script", "then tell me"])
        XCTAssertEqual(result?.corrected, "run the script\n```\nmake teh thing\n```\n---\n42 %\nthen tell me")
        let nothing = try await run("teh boat is late\nwe wait", ["teh boat is late": nil, "we wait": nil])
        XCTAssertNil(nothing.result)
    }

    func testWhatIsInAnotherScriptStaysAndTheEnglishAroundItIsRepaired() async throws {
        let (asked, result) = try await run("teh boat is late. Мост мокрый. we had to wiat", [
            "teh boat is late.": ("The boat is late.", 1), "we had to wiat": ("we had to wait", 1),
        ])
        XCTAssertEqual(asked, ["teh boat is late.", "we had to wiat"])
        XCTAssertEqual(result?.corrected, "The boat is late. Мост мокрый. we had to wait")
        let nothing = try await run("Мост мокрый. Лодка опаздывает.", [:])
        XCTAssertEqual(nothing.asked, [])
        XCTAssertNil(nothing.result)
    }

    /// Fails without: the end of a part as the likelihood of the line break behind it.
    func testAWordAtTheEndOfALineIsLeftOutOnlyWhenTheModelWasSureOfTheEnd() async throws {
        for (end, offered) in [(0.95, "we met at the lake\nit was cold"), (0.3, nil)] as [(Double, String?)] {
            let (_, result) = try await run("we met at the lake at\nit was cold", ["we met at the lake at": ("we met at the lake", end)])
            XCTAssertEqual(result?.corrected, offered)
        }
    }

    /// Fails without: the look at whether the check was given up, before each part.
    func testACheckThatWasGivenUpAsksNoMore() async throws {
        let asked = Counter()
        let check = Task {
            try await GrammarProofreader.suggestion(
                for: "the boat is late\nthe bridge is wet\nthe lake is cold", engine: .measuredModel(.reader), personalDictionary: [], typoFixer: { $0 },
                ask: { _, _ in
                    await asked.add()
                    withUnsafeCurrentTask { $0?.cancel() }
                    return nil
                }
            )
        }
        do {
            _ = try await check.value
            XCTFail("it was given up")
        } catch { XCTAssertTrue(error is CancellationError) }
        let count = await asked.count
        XCTAssertEqual(count, 1)
    }

    private actor Counter {
        var count = 0
        func add() { count += 1 }
    }

    // MARK: How sure the model was

    /// Fails without: the place of each part in the text, what was cut off behind one, and the end of the last one.
    func testThePartsKeepTheirConfidence() throws {
        func reply(_ list: [(String, Double)], _ text: String) throws -> ReplyConfidence {
            try XCTUnwrap(ReplyConfidence(pieces: list.map { .init(text: $0.0, logprob: log($0.1)) }, text: text))
        }
        let first = try reply([("the", 0.9), (" boat", 0.8), ("\n\n", 0.5), ("", 0.4)], "the boat")
        let second = try reply([("is", 0.7), (" late", 0.6), (".", 0.9), ("", 0.3)], "is late.")
        let both = try XCTUnwrap(ReplyConfidence(parts: [("", first), ("\n\n", second)]))
        XCTAssertEqual(both.text, "the boat\n\nis late.")
        for (word, sure) in [0.9, 0.8, 0.7, 0.6].enumerated() { XCTAssertEqual(both.ofWords(word...word), sure, accuracy: 1e-9) }
        XCTAssertEqual(both.ofMarks(behind: 3), 0.9, accuracy: 1e-9)
        // The first part ended after "boat" with 0.5, and the next one begins with "is"
        XCTAssertEqual(both.ofWhatFollows(word: 1), 0.5 * 0.7, accuracy: 1e-9)
        XCTAssertEqual(both.ofWhatFollows(word: 3, behindItsMarks: true), 0.3, accuracy: 1e-9)
        XCTAssertEqual(ReplyConfidence(parts: [("", second)]), second)
        XCTAssertNil(ReplyConfidence(parts: []))
    }
}
