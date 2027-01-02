import Synchronization
import XCTest
@testable import WriteRightCore

// How the model is asked, and the way from its answer to the suggestion. A stub stands in for it. The sentences are made up.

final class ReaderModelTests: XCTestCase {
    // MARK: The download

    /// Before its numbers are entered (`scripts/enter_model.sh`) no file is taken for it and none is offered for download; afterwards both
    /// follow from the same lines.
    func testItsNumbersStandInOnePlace() throws {
        let whole = String(repeating: "a", count: 64), file = MeasuredModel.newest.filename
        func mark(_ bytes: Int64, _ samples: String) -> MeasuredModel.Mark { .init(name: file, bytes: bytes, samples: samples) }
        let made = try XCTUnwrap(ModelDownloader.model(.newest, entered: [mark(419_430_400, "b")], sha256: whole))
        XCTAssertEqual(made.displayName, MeasuredModel.newest.name)
        XCTAssertEqual(made.filename, file)
        XCTAssertEqual(made.approxSizeMB, 400)
        XCTAssertEqual(made.sizeBytes, 419_430_400)
        XCTAssertEqual(made.sha256, whole)
        XCTAssertTrue(made.terms.contains("Apache License 2.0"))
        XCTAssertTrue(made.source.hasPrefix("400 MB from github.com, checked before it is installed."), made.source)
        // Of two that were entered the second is the one to download
        XCTAssertEqual(ModelDownloader.model(.newest, entered: [mark(7, "a"), mark(419_430_400, "b")], sha256: whole), made)
        XCTAssertNil(ModelDownloader.model(.newest, entered: [], sha256: whole))
        XCTAssertNil(ModelDownloader.model(.newest, entered: [mark(1, "b")], sha256: nil))
    }

    // MARK: How it is asked

    func testTheTextIsAllThatIsSent() {
        let question = LocalGrammarLLM.question(" teh lake is cold\n")
        XCTAssertEqual(question["messages"] as? [[String: String]], [["role": "user", "content": "teh lake is cold"]])
        XCTAssertEqual(question["logprobs"] as? Bool, true)
        XCTAssertEqual(question["temperature"] as? Double, 0)
        XCTAssertEqual(question["max_tokens"] as? Int, LocalGrammarLLM.tokenLimit(for: "teh lake is cold"))
    }

    // MARK: From the answer to the suggestion

    private func pieces(_ list: [(String, Double)]) -> [ReplyConfidence.Piece] { (list + [("", 1)]).map { .init(text: $0.0, logprob: log($0.1)) } }

    private func run(
        _ text: String, _ pieces: [ReplyConfidence.Piece]?, content: String? = nil, finish: String = "stop", words: Set<String> = [],
        gate: GrammarProofreader.Gate = .grammarGuard
    ) async throws -> (sent: String?, offered: String?) {
        var sent: String?
        let result = try await GrammarProofreader.suggestion(
            for: text, model: .newest, personalDictionary: words, gate: gate,
            ask: { asked in
                sent = asked
                return GrammarProofreader.Answer(
                    content: content ?? (pieces ?? []).map(\.text).joined(), finishReason: finish, latencyMs: 3, pieces: pieces
                )
            }
        )
        if let result { XCTAssertEqual(result.latencyMs, 3) }
        return (sent, result?.corrected)
    }

    func testTheTextGoesOutAsTypedAndTheConfidenceDecides() async throws {
        let sure = try await run("  I sat in the gardn all day ", pieces([("I sat in the", 1), (" gar", 0.9), ("den", 0.7), (" all day", 1), ("\n", 1)]))
        XCTAssertEqual(sure.sent, "I sat in the gardn all day")
        XCTAssertEqual(sure.offered, "I sat in the garden all day")
        let unsure = try await run("I sat in the gardn all day", pieces([("I sat in the", 1), (" gar", 0.5), ("den", 0.5), (" all day", 1)]))
        XCTAssertNil(unsure.offered)
        // But for the question word that is hidden in keys beside it: the models are given that one, and need not be sure of it themselves
        let question = try await run("jgio do I turn this off?", pieces([("how do I turn this off?", 1)]))
        XCTAssertEqual(question.sent, "how do I turn this off?")
        XCTAssertEqual(question.offered, "how do I turn this off?")
    }

    /// How sure a model has to be is fitted to its own answers: the check is told which one it was, and goes by its table.
    ///
    /// Fails without: the running model on its way to the check, and its limits there.
    func testItIsHeldToItsOwnLimits() async throws {
        let typed = "I sat in the gardn", asked = Mutex<[MeasuredModel]>([])
        var gate = GrammarProofreader.Gate.grammarGuard
        let review = gate.review
        gate.review = { original, proposal, words, confidence, model in
            asked.withLock { $0.append(model) }
            return review(original, proposal, words, confidence, model)
        }
        let limit = MeasuredModel.newest.thresholds[.unknownToKnown]
        XCTAssertLessThan(limit, 1)
        for (sure, offered) in [(min(1, limit + 0.01), "I sat in the garden"), (limit - 0.01, nil)] {
            let answer = try await run(typed, pieces([("I sat in the", 1), (" garden", sure)]), gate: gate)
            XCTAssertEqual(answer.offered, offered, "\(sure) sure")
        }
        XCTAssertEqual(asked.withLock { $0 }, [.newest, .newest])
    }

    func testWithoutPiecesThatFitNothingIsOffered() async throws {
        let typed = "I sat in the gardn", right = "I sat in the garden"
        let whole = try await run(typed, pieces([(right, 1)]))
        XCTAssertEqual(whole.offered, right)
        let none = try await run(typed, nil, content: right)
        XCTAssertNil(none.offered)
        let ofAnother = try await run(typed, pieces([("I sat in the garage", 1)]), content: right)
        XCTAssertNil(ofAnother.offered)
        let cutOff = try await run(typed, pieces([(right, 1)]), finish: "length")
        XCTAssertNil(cutOff.offered)
        let anAnswer = try await run("where is teh key", pieces([("Sure, the key is on the hook by the door.", 1)]))
        XCTAssertNil(anAnswer.offered)
    }

    func testAWordThatWasPutBackStays() async throws {
        let reply = pieces([("I like the sound of the lake", 1)])
        let first = try await run("I like teh sound of teh laek", reply)
        XCTAssertEqual(first.offered, "I like the sound of the lake")
        let putBack = try await run("I like teh sound of the laek", reply, words: ["teh"])
        XCTAssertEqual(putBack.offered, "I like teh sound of the lake")
        let nothingToSay = try await run("KX4471 --dry-run", reply)
        XCTAssertNil(nothingToSay.sent, "a text without a word is not sent")
    }

    /// Not a single word of it is in a dictionary.
    func testATextInWhichEveryWordIsMisspeltIsSent() async throws {
        let every = try await run("tahnk yuo", pieces([("thank", 0.98), (" you", 0.97)]))
        XCTAssertEqual(every.sent, "tahnk yuo")
        XCTAssertEqual(every.offered, "thank you")
        let code = try await run("KX4471 zimtor", pieces([("building", 1)]))
        XCTAssertNil(code.sent, "one such word beside a code is as likely a name")
        // One by itself is sent, and a single slip may be put right in it (ShortTextTests)
        let one = try await run("buildbox", pieces([("building", 1)]))
        XCTAssertEqual(one.sent, "buildbox")
        XCTAssertNil(one.offered)
        let slip = try await run("definatly", pieces([("definitely", 0.9)]))
        XCTAssertEqual(slip.offered, "definitely")
    }

    /// The three backticks around a block of code belong to the text.
    func testABlockOfCodeKeepsItsBackticks() async throws {
        let inOneLine = try await run("run ```make``` on teh laptop", pieces([("run", 1), (" ```", 1), ("make", 1), ("```", 1), (" on the laptop", 0.95)]))
        XCTAssertEqual(inOneLine.offered, "run ```make``` on the laptop")
        let block = try await run("```sh\nmake test\n```\nteh test is brokn", pieces([("the test is broken", 0.95)]))
        XCTAssertEqual(block.sent, "teh test is brokn", "the code is not asked about")
        XCTAssertEqual(block.offered, "```sh\nmake test\n```\nthe test is broken")
        // One the model put around the text is no part of it
        let wrapped = GrammarProofreader.Answer(content: "```\nthe test is broken\n```", finishReason: "stop", latencyMs: 1, pieces: nil)
        XCTAssertEqual(GrammarProofreader.usableText(of: wrapped, sent: "teh test is brokn"), "the test is broken")
    }
}
