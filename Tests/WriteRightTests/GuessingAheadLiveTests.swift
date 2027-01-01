import XCTest
@testable import WriteRightCore

/// Whether guessing ahead (`LlamaServerManager.guessingAhead`) and the reply that comes word by word leave
/// everything as it is, with a real model server. For every measured model, and for a new one before it is
/// entered in `MeasuredModel`. Opt-in like every live test:
///
///     WRITERIGHT_LIVE_TESTS=1 WRITERIGHT_LIVE_PORT=18520 WRITERIGHT_LIVE_MODEL=/path/to/model.gguf WRITERIGHT_LIVE_AS=reader \
///       swift test --disable-keychain --filter GuessingAheadLiveTests
///
/// It takes that port and the next one. `WRITERIGHT_LIVE_LINES` names a file with more texts, one in each line.
@MainActor
final class GuessingAheadLiveTests: XCTestCase {
    /// The texts of the grammar benchmark, and some with signs that are easily lost on the way.
    private static func texts() throws -> [String] {
        let fixture = Data(try RepositoryFiles.text(of: "Tests/WriteRightTests/Fixtures/grammar-dev-cases.json").utf8)
        let more = try ProcessInfo.processInfo.environment["WRITERIGHT_LIVE_LINES"].map { try String(contentsOfFile: $0, encoding: .utf8) }
        return try JSONDecoder().decode(GrammarCaseSet.self, from: fixture).cases.map(\.input) + [
            "the cake are ready 🎂 come and get it", "thanks alot for the ride 👩‍👩‍👧 see you soon", "it cost 5 € and I has only 3",
            "run ```make``` on teh laptop", "```sh\nmake test\n```\nteh test is brokn", "is teh <b>bold</b> word brokn or not",
            "we has a <think> tag and a </think> tag on teh page", "he said {\"name\": \"x\"} is brokn", "please lift it .", "I like it it",
            "She have a dog and\na cat\n\nnow",
        ] + (more?.split(separator: "\n").map(String.init) ?? [])
    }

    /// One way to the model: what it replied to a text, what WriteRight would offer for that, and how long the model took.
    private struct Asker {
        struct Result {
            var answer: GrammarProofreader.Answer?
            var offered: String?
            var milliseconds = 0.0
        }

        let engine: GrammarProofreader.Engine
        let server: LlamaNextWordScorer.Endpoint
        let model = GivableReply()
        let corrector = FastTypoCorrector()

        init(_ engine: GrammarProofreader.Engine, _ server: LlamaNextWordScorer.Endpoint) {
            self.engine = engine
            self.server = server
            if let judge = LiveModelServer.wordJudge(at: server) {
                corrector.wordJudge = ModelWordJudge(scorer: LlamaNextWordScorer(endpoint: { judge }))
            }
        }

        func ask(_ text: String) async throws -> Result {
            var result = Result()
            let dictionary = AppSettings.defaultPersonalDictionary
            result.offered = try await GrammarProofreader.suggestion(
                for: text, engine: engine, personalDictionary: dictionary,
                typoFixer: { GrammarProofreader.typoFixed($0, by: corrector, personalDictionary: dictionary) },
                ask: { sent, withExamples in
                    let start = DispatchTime.now().uptimeNanoseconds
                    result.answer = try await model.reply(
                        to: sent, port: server.port, apiKey: server.apiKey, includeFewShot: withExamples, plainly: engine.asksPlainly
                    )
                    result.milliseconds = CheckTimingLiveTests.milliseconds(since: start)
                    return result.answer
                }
            )?.corrected
            return result
        }
    }

    private func engine() throws -> GrammarProofreader.Engine {
        .measuredModel(try XCTUnwrap(LiveModelServer.measuredModel(), "which model is this? WRITERIGHT_LIVE_AS says so"))
    }

    /// Whether only the last digits lie between two replies: the pieces are the same and about as likely, up to
    /// the end or up to a place where the model had no preference (each took a piece that was about as likely as
    /// the other's, and neither had more than half).
    private static func differOnlyInTheLastDigits(_ one: [ReplyConfidence.Piece], _ other: [ReplyConfidence.Piece]) -> Bool {
        for (piece, instead) in zip(one, other) {
            let (likely, asLikely) = (exp(piece.logprob), exp(instead.logprob))
            guard abs(likely - asLikely) < 0.03 else { return false }
            if piece.text != instead.text { return max(likely, asLikely) < 0.52 }
        }
        return one.count == other.count
    }

    /// Numbers that were computed several at a time differ in the last digits. So where two words are equally
    /// likely the model may take the other one, and where it is just as sure as the check demands, a suggestion may
    /// come or not. (The first happens without guessing ahead too: what is left of the question before is not
    /// read again, and that is enough.) Both are rare, and anywhere else the same is offered.
    func testGuessingAheadChangesNoSuggestion() async throws {
        let known = try await LiveModelServer.start(for: self, asksAboutWords: false)
        let unknown = try await LiveModelServer.start(for: self, port: LiveModelServer.port + 1, asksAboutWords: false, isKnown: false)
        let ahead = Asker(try engine(), known.endpoint), plain = Asker(try engine(), unknown.endpoint)
        var asked = 0, sameReply = 0, offered = 0, onTheEdge = 0, furthest = 0.0
        var times: [(words: Int, plain: Double, ahead: Double)] = []
        for (number, text) in try Self.texts().enumerated() {
            // Taking turns, so that neither is always the first
            var one = Asker.Result(), other = Asker.Result()
            if number.isMultiple(of: 2) { one = try await plain.ask(text) }
            other = try await ahead.ask(text)
            if !number.isMultiple(of: 2) { one = try await plain.ask(text) }
            if one.offered != other.offered, let pieces = one.answer?.pieces, let others = other.answer?.pieces, Self.differOnlyInTheLastDigits(pieces, others) {
                onTheEdge += 1
                print("[ahead] another suggestion: \(text)\n    \(one.offered ?? "none")\n    \(other.offered ?? "none")")
            } else {
                XCTAssertEqual(one.offered, other.offered, text)
            }
            guard let before = one.answer, let now = other.answer else { continue }
            asked += 1
            if one.offered != nil { offered += 1 }
            if before.content == now.content { sameReply += 1 } else { print("[ahead] another reply: \(text)\n    \(before.content)\n    \(now.content)") }
            if before.content == now.content, let pieces = before.pieces, let others = now.pieces {
                XCTAssertEqual(pieces.map(\.text), others.map(\.text), text)
                for (piece, other) in zip(pieces, others) { furthest = max(furthest, abs(exp(piece.logprob) - exp(other.logprob))) }
            }
            times.append((text.split(separator: " ").count, one.milliseconds, other.milliseconds))
        }
        func middle(_ words: ClosedRange<Int>) -> String {
            let some = times.filter { words.contains($0.words) }
            guard !some.isEmpty else { return "" }
            return String(format: "  %d to %d words (%d): %.0f -> %.0f ms", words.lowerBound, words.upperBound, some.count,
                          some.map(\.plain).sorted()[some.count / 2], some.map(\.ahead).sorted()[some.count / 2])
        }
        print("[ahead] \(try engine()), \(asked) texts asked, \(sameReply) replies the same, \(offered) suggestions, \(onTheEdge) of them different; "
            + String(format: "largest difference of a probability %.3f", furthest))
        print("[ahead] the model's time without and with guessing ahead:" + middle(1...12) + middle(13...25) + middle(26...400))
        XCTAssertGreaterThanOrEqual(asked, 150)
        XCTAssertLessThanOrEqual(onTheEdge, 1 + asked / 200)
    }

    /// Fails without: every piece of the reply, the empty one at the end among them.
    func testTheReplyWordByWordIsTheReplyInOnePiece() async throws {
        let server = try await LiveModelServer.start(for: self, asksAboutWords: false).endpoint
        let engine = try engine(), inPieces = GivableReply(), whole = LocalGrammarLLM(timeoutSeconds: 12)
        var texts = 0, furthest = 0.0
        for text in try Self.texts() {
            // What is left of the question before is not read again, and that shows in the last digits. So both
            // come after the same one.
            func another() async throws {
                _ = try await inPieces.reply(
                    to: "We was late.", port: server.port, apiKey: server.apiKey, includeFewShot: engine.asksWithExamples, plainly: engine.asksPlainly
                )
            }
            try await another()
            let one = try await whole.reply(
                to: text, port: server.port, apiKey: server.apiKey, includeFewShot: engine.asksWithExamples, plainly: engine.asksPlainly
            )
            try await another()
            let other = try await inPieces.reply(
                to: text, port: server.port, apiKey: server.apiKey, includeFewShot: engine.asksWithExamples, plainly: engine.asksPlainly
            )
            XCTAssertEqual(one.content, other.content, text)
            XCTAssertEqual(one.finishReason, other.finishReason, text)
            XCTAssertEqual(one.pieces?.map(\.text), other.pieces?.map(\.text), text)
            XCTAssertEqual(one.pieces != nil, engine.asksPlainly)
            if engine.asksPlainly, one.finishReason == "stop" { XCTAssertEqual(other.pieces?.last?.text, "", "how sure it was of the end: \(text)") }
            for (piece, same) in zip(one.pieces ?? [], other.pieces ?? []) { furthest = max(furthest, abs(exp(piece.logprob) - exp(same.logprob))) }
            texts += 1
        }
        print("[ahead] \(engine), \(texts) replies in one piece and word by word: " + String(format: "largest difference of a probability %.3f", furthest))
    }

    /// Fails without: a request that ends when nobody waits for it any more.
    func testAQuestionThatWasGivenUpLeavesTheModelFree() async throws {
        let server = try await LiveModelServer.start(for: self, asksAboutWords: false).endpoint
        let engine = try engine(), model = GivableReply()
        let long = CheckTimingLiveTests.sentences.dropFirst(3).joined(separator: " ")
        @Sendable func ask(_ text: String) async throws {
            _ = try await model.reply(to: text, port: server.port, apiKey: server.apiKey, includeFewShot: false, plainly: engine.asksPlainly)
        }
        func time(_ text: String) async throws -> Double {
            let start = DispatchTime.now().uptimeNanoseconds
            try await ask(text)
            return CheckTimingLiveTests.milliseconds(since: start)
        }
        _ = try await time("The boxes is here.")
        var free: [Double] = [], after: [Double] = []
        for wait in [5, 15, 30, 60, 90, 120] {
            _ = try await time("We was late.")
            free.append(try await time("The boxes is here."))
            let givenUp = Task.detached { try await ask(long) }
            try await Task.sleep(for: .milliseconds(wait))
            givenUp.cancel()
            after.append(try await time("The boxes is here."))
            _ = await givenUp.result
        }
        let alone = try await time(long)
        print(String(format: "[ahead] a short question takes %.0f ms, right after a long one (%.0f ms) was given up %.0f, at most %.0f",
                     free.sorted()[3], alone, after.sorted()[3], after.max() ?? 0))
        XCTAssertLessThan(after.max() ?? 0, (free.max() ?? 0) + 80)
    }

    /// Fails without: flags that llama-server takes on the main processor too.
    func testItStartsWithoutTheGraphicsProcessor() async throws {
        let server = LiveTestRuntime.binaryPath() ?? "/opt/homebrew/bin/llama-server"
        let script = FileManager.default.temporaryDirectory.appendingPathComponent("only-main-processor-\(UUID().uuidString)")
        try "#!/bin/bash\n[[ \" $* \" == *\" --device none \"* ]] || exit 1\nexec '\(server)' \"$@\"\n".write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
        defer { try? FileManager.default.removeItem(at: script) }
        let started = try await LiveModelServer.start(for: self, asksAboutWords: false, binaryPath: script.path)
        XCTAssertEqual(started.device, .mainProcessor)
        let asker = Asker(try engine(), started.endpoint)
        var times: [Double] = []
        for text in CheckTimingLiveTests.sentences {
            let result = try await asker.ask(text)
            XCTAssertEqual(result.answer?.finishReason, "stop")
            times.append(result.milliseconds)
        }
        print(String(format: "[ahead] on the main processor: %.0f ms in the middle, %.0f at most", times.sorted()[times.count / 2], times.max() ?? 0))
    }
}
