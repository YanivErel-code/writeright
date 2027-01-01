import XCTest
@testable import WriteRightCore

// The measured model that says how sure it was (`MeasuredModel.reader`): how it is recognised, how it is asked,
// and the way from its answer to the suggestion. A stub stands in for it. The sentences are made up.

final class ReaderModelTests: XCTestCase {
    private typealias Engine = GrammarProofreader.Engine

    /// Before its numbers are entered (`scripts/enter_model.sh`) no file is taken for it and none is
    /// offered for download; afterwards both follow from the same lines.
    func testItsNumbersStandInOnePlace() throws {
        let entered = try XCTUnwrap(MeasuredModel.marks[.reader]).last, spec = ModelDownloader.readerModel
        XCTAssertEqual(entered == nil, MeasuredModel.wholeFile[.reader] == nil, "both lines or none")
        XCTAssertEqual(spec?.sizeBytes, entered?.bytes)
        XCTAssertEqual(spec?.sha256, MeasuredModel.wholeFile[.reader])

        let whole = String(repeating: "a", count: 64)
        let made = try XCTUnwrap(ModelDownloader.readerModel(mark: .init(bytes: 419_430_400, samples: "b"), sha256: whole))
        XCTAssertEqual(made.displayName, "WriteRight Qwen3 0.6B (400 MB)")
        XCTAssertEqual(made.approxSizeMB, 400)
        XCTAssertEqual(made.sizeBytes, 419_430_400)
        XCTAssertEqual(made.sha256, whole)
        XCTAssertEqual(
            made.url.absoluteString,
            "https://github.com/YanivErel-code/writeright/releases/download/model-reader-1/writeright-qwen3-0.6b-gec-Q4_K_M.gguf"
        )
        XCTAssertTrue(MeasuredModel.reader.isNamed(in: made.filename))
        XCTAssertTrue(made.terms.contains("Apache License 2.0"))
        // Of two that were entered the second is the one to download
        XCTAssertEqual(ModelDownloader.readerModel(entered: [.init(bytes: 7, samples: "a"), .init(bytes: 419_430_400, samples: "b")], sha256: whole), made)
        XCTAssertNil(ModelDownloader.readerModel(mark: nil, sha256: whole))
        XCTAssertNil(ModelDownloader.readerModel(mark: .init(bytes: 1, samples: "b"), sha256: nil))
    }

    func testAFileIsTakenForItByItsMark() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("reader-\(UUID().uuidString).gguf")
        try Data((0..<400_000).map { UInt8(truncatingIfNeeded: $0 &* 13) }).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        XCTAssertNil(MeasuredModel.recognise(atPath: file.path))
        let mark = MeasuredModel.Mark(bytes: 400_000, samples: try XCTUnwrap(MeasuredModel.sampleChecksum(ofFileAtPath: file.path, bytes: 400_000)))
        XCTAssertEqual(MeasuredModel.recognise(atPath: file.path, among: [.reader: [mark]]), .reader)
        XCTAssertEqual(Engine.localModel(served: file.path, chosen: "", measured: .reader), .measuredModel(.reader))
        XCTAssertTrue(LlamaServerManager.isMeasuredJudgeModel(path: file.path, measured: .reader))
    }

    /// With its name and other contents it is asked in its own way, and trusted as little as any model
    /// nothing is known about.
    func testAFileWithOnlyItsNameIsNotTrusted() throws {
        let path = "/models/writeright-qwen3-0.6b-gec-Q4_K_M.gguf"
        let engine = Engine.localModel(served: path, chosen: path, measured: nil)
        XCTAssertEqual(engine, .unmeasuredReader)
        XCTAssertTrue(engine.asksPlainly)
        XCTAssertFalse(engine.asksWithExamples)
        XCTAssertFalse(engine.typoFixerGoesFirst)
        XCTAssertEqual(engine.latitude, .strict)
        XCTAssertEqual(GrammarGuard.Latitude.forModel(atPath: path), .strict)
        // Nor does its size help it. (These files are empty, and take up no room.)
        let folder = NSTemporaryDirectory() + "writeright-large-\(UUID().uuidString)/"
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: folder) }
        for (name, latitude) in [("writeright-qwen3-0.6b-gec-Q4_K_M.gguf", GrammarGuard.Latitude.strict), ("other.gguf", .wide)] {
            FileManager.default.createFile(atPath: folder + name, contents: nil)
            let file = try FileHandle(forWritingTo: URL(fileURLWithPath: folder + name))
            try file.truncate(atOffset: GrammarGuard.Latitude.bytesOfALargerModel + 1)
            try file.close()
            XCTAssertEqual(GrammarGuard.Latitude.forModel(atPath: folder + name), latitude)
        }
        // The name of the chosen file says nothing about another one that is running
        XCTAssertEqual(Engine.localModel(served: "/models/other.gguf", chosen: path, measured: nil), .otherModel(.strict))
    }

    // MARK: How it is asked

    func testItIsAskedPlainly() {
        let reader = Engine.measuredModel(.reader)
        XCTAssertTrue(reader.asksPlainly)
        XCTAssertFalse(reader.asksWithExamples)
        XCTAssertFalse(reader.typoFixerGoesFirst)
        XCTAssertFalse(reader.leavesRunTogetherWordsToTheModel)
        XCTAssertFalse(reader.asksTheTypoFixerAboutShortWords)
        XCTAssertFalse(reader.takesApostrophesFromTheTypoFixer)
        XCTAssertEqual(reader.latitude, .byConfidence)
        for other in [Engine.appleIntelligence, .bundledModel, .measuredModel(.larger), .measuredModel(.small), .otherModel(.strict), .otherModel(.wide)] {
            XCTAssertFalse(other.asksPlainly)
            XCTAssertNotEqual(other.latitude, .byConfidence)
        }
    }

    func testTheTextIsAllThatIsSent() {
        let question = LocalGrammarLLM.question(" teh lake is cold\n", includeFewShot: false, plainly: true)
        XCTAssertEqual(question["messages"] as? [[String: String]], [["role": "user", "content": "teh lake is cold"]])
        XCTAssertEqual(question["logprobs"] as? Bool, true)
        XCTAssertEqual(question["temperature"] as? Double, 0)
        XCTAssertEqual(question["max_tokens"] as? Int, LocalGrammarLLM.tokenLimit(for: "teh lake is cold"))
    }

    func testEveryOtherModelIsAskedAsBefore() throws {
        for (examples, count) in [(true, 8), (false, 2)] {
            let question = LocalGrammarLLM.question("teh lake is cold", includeFewShot: examples, plainly: false)
            XCTAssertEqual(Set(question.keys), ["model", "temperature", "max_tokens", "stream", "messages"])
            let messages = try XCTUnwrap(question["messages"] as? [[String: String]])
            XCTAssertEqual(messages.count, count)
            XCTAssertEqual(messages.first?["role"], "system")
            XCTAssertEqual(messages.last, ["role": "user", "content": "<text_to_proofread>teh lake is cold</text_to_proofread>"])
        }
    }

    // MARK: From the answer to the suggestion

    private func pieces(_ list: [(String, Double)]) -> [ReplyConfidence.Piece] { (list + [("", 1)]).map { .init(text: $0.0, logprob: log($0.1)) } }

    private func run(
        _ text: String, _ pieces: [ReplyConfidence.Piece]?, content: String? = nil, finish: String = "stop", words: Set<String> = []
    ) async throws -> (sent: String?, offered: String?) {
        var sent: String?
        let result = try await GrammarProofreader.suggestion(
            for: text, engine: .measuredModel(.reader), personalDictionary: words,
            typoFixer: { XCTFail("the typo fixer has no say"); return $0 },
            ask: { asked, withExamples in
                sent = asked
                XCTAssertFalse(withExamples)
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
        // The other measured models are given "how" here before they are asked
        let asTyped = try await run("jgio do I turn this off?", pieces([("How do I turn this off?", 1)]))
        XCTAssertEqual(asTyped.sent, "jgio do I turn this off?")
        XCTAssertEqual(asTyped.offered, "How do I turn this off?")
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

    /// Not a single word of it is in a dictionary. The other engines do not ask about such a text.
    func testATextInWhichEveryWordIsMisspeltIsSent() async throws {
        let every = try await run("tahnk yuo", pieces([("thank", 0.98), (" you", 0.97)]))
        XCTAssertEqual(every.sent, "tahnk yuo")
        XCTAssertEqual(every.offered, "thank you")
        for text in ["buildbox", "KX4471 zimtor"] {
            let one = try await run(text, pieces([("building", 1)]))
            XCTAssertNil(one.sent, "one such word is as likely a name")
        }
        XCTAssertFalse(GrammarGuard.hasSomethingToProofread("tahnk yuo", personalDictionary: []))
    }

    /// The three backticks around a block of code belong to the text. (For every other engine they are cut out of the reply, and
    /// the check puts them back. Here the reply has to stay as the model wrote it.)
    func testABlockOfCodeKeepsItsBackticks() async throws {
        let inOneLine = try await run("run ```make``` on teh laptop", pieces([("run", 1), (" ```", 1), ("make", 1), ("```", 1), (" on the laptop", 0.95)]))
        XCTAssertEqual(inOneLine.offered, "run ```make``` on the laptop")
        let block = try await run("```sh\nmake test\n```\nteh test is brokn", pieces([("the test is broken", 0.95)]))
        XCTAssertEqual(block.sent, "teh test is brokn", "the code is not asked about")
        XCTAssertEqual(block.offered, "```sh\nmake test\n```\nthe test is broken")
        // One the model put around the text is no part of it
        let wrapped = GrammarProofreader.Answer(content: "```\nthe test is broken\n```", finishReason: "stop", latencyMs: 1, pieces: nil)
        XCTAssertEqual(GrammarProofreader.usableText(of: wrapped, sent: "teh test is brokn", keepingFences: true), "the test is broken")
        XCTAssertEqual(LocalGrammarLLM.sanitizeModelOutput("run ```make``` on the laptop", original: "run ```make``` on teh laptop"), "run  on the laptop")
    }
}
