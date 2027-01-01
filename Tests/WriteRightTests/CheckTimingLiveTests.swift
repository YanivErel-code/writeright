import Foundation
import XCTest
@testable import WriteRightCore

/// Where the time of one sentence check goes, with a real model server. Opt-in like every live test:
///
///     WRITERIGHT_LIVE_TESTS=1 WRITERIGHT_LIVE_PORT=18520 \
///       swift test --disable-keychain --filter CheckTimingLiveTests
///
/// `WRITERIGHT_LIVE_MODEL` names the model file, and `WRITERIGHT_LIVE_AS=compactReader` (or `largeReader`) one that is
/// still in training.
/// It prints the times and holds the model to almost nothing: how fast a check is depends on the Mac.
/// Reading the field is not in it, because that asks another app.
final class CheckTimingLiveTests: XCTestCase {
    /// Made up for this test, from short to long, most of them with a mistake.
    static let sentences = [
        "She have two cats.",
        "we was late for the bus",
        "The boxes is still in the hall.",
        "He dont like the new lamp in the kitchen.",
        "I has put your letter on the table by the door.",
        "My sister and me is going to paint the fence on Friday.",
        "The soup were too salty, so we ate bread and cheese insted.",
        "If it rain tomorrow we can play cards in the garage with the children.",
        "The man which repaired our roof said that the old tiles was better than the new ones.",
        "Yesterday I go to the market and buyed six apples, a bag of rice and the tea that you likes so much.",
    ]

    struct Times {
        var fixer = 0.0, model = 0.0, total = 0.0
        /// Everything that is neither the typo fixer nor the model: the check of the reply, mostly.
        var check: Double { total - fixer - model }
    }

    static func milliseconds(since start: UInt64) -> Double {
        Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
    }

    /// From the last key to the moment the offer is ready to be shown, the way the app does it, with
    /// the text of the field at hand.
    @MainActor
    func testWhereTheTimeOfACheckGoes() async throws {
        let server = try await LiveModelServer.start(for: self, asksAboutWords: false)
        let engine = GrammarProofreader.Engine.measuredModel(try XCTUnwrap(LiveModelServer.measuredModel(), "which model is this?"))
        let model = GivableReply(), whole = LocalGrammarLLM(), corrector = FastTypoCorrector(), access = WordJudgeAccess()
        let address = server.endpoint, wordJudge = LiveModelServer.wordJudge(at: server.endpoint)
        let whomToAsk: () -> LlamaNextWordScorer.Endpoint? = {
            guard wordJudge != nil else { return nil }
            return WordJudgeAccess.onMainThread { access.endpoint(suggestionsOn: true, server: wordJudge) }
        }
        let judge = RememberingWordJudge(ModelWordJudge(scorer: LlamaNextWordScorer(endpoint: whomToAsk)), server: whomToAsk)
        corrector.wordJudge = judge
        let dictionary = AppSettings.defaultPersonalDictionary
        let sentenceCheck = SentenceCheck()

        /// - Parameter asBefore: wait, then ask for the reply in one piece, with nothing kept.
        /// - Returns: the parts, and the time from the key to the offer.
        func check(_ text: String, _ pace: CheckPace, asBefore: Bool = false) async -> (Times, Double) {
            if asBefore { judge.forget(); corrector.forgetLastSentence() }
            var times = Times(), shownAfter = 0.0
            let start = DispatchTime.now().uptimeNanoseconds
            await withCheckedContinuation { ended in
                sentenceCheck.begin(
                    pace,
                    read: { _ in .sentence(text, text) },
                    ask: { sentence in
                        let asked = DispatchTime.now().uptimeNanoseconds
                        defer { times.total = Self.milliseconds(since: asked) }
                        return try await GrammarProofreader.suggestion(
                            for: sentence, engine: engine, personalDictionary: dictionary,
                            typoFixer: { typed in
                                let start = DispatchTime.now().uptimeNanoseconds
                                defer { times.fixer += Self.milliseconds(since: start) }
                                return access.whileCleaningForProofread {
                                    GrammarProofreader.typoFixed(typed, by: corrector, personalDictionary: dictionary)
                                }
                            },
                            ask: { sent, examples in
                                let start = DispatchTime.now().uptimeNanoseconds
                                defer { times.model += Self.milliseconds(since: start) }
                                return try await access.whileProofreading(isTypingCheck: true) {
                                    if asBefore {
                                        return try await whole.reply(to: sent, port: address.port, apiKey: address.apiKey, includeFewShot: examples, plainly: engine.asksPlainly)
                                    }
                                    return try await model.reply(to: sent, port: address.port, apiKey: address.apiKey, includeFewShot: examples, plainly: engine.asksPlainly)
                                }
                            }
                        )
                    },
                    show: { _, _ in shownAfter = Self.milliseconds(since: start); ended.resume() },
                    showNothing: { shownAfter = Self.milliseconds(since: start); ended.resume() }
                )
            }
            return (times, shownAfter)
        }

        func line(_ name: String, _ checks: [(Times, Double)]) {
            func median(_ part: ((Times, Double)) -> Double) -> Double { checks.map(part).sorted()[checks.count / 2] }
            print("[timing] " + name.padding(toLength: 34, withPad: " ", startingAt: 0) + String(
                format: "fixer %5.1f   model %5.1f   check %4.1f   together %5.1f   from the key to the offer %5.0f ms",
                median { $0.0.fixer }, median { $0.0.model }, median { $0.0.check }, median { $0.0.total }, median { $0.1 }
            ))
        }
        /// Each time as if it were the first: nothing about the words is remembered.
        func checks(_ sentence: String, _ pace: CheckPace, times: Int = 7) async -> [(Times, Double)] {
            var all: [(Times, Double)] = []
            for _ in 0..<times {
                judge.forget()
                corrector.forgetLastSentence()
                all.append(await check(sentence, pace))
            }
            return all
        }
        /// Somebody writes the sentence and rests after each word.
        func wordByWord(_ sentence: String, asBefore: Bool) async -> [(Times, Double)] {
            judge.forget()
            corrector.forgetLastSentence()
            var all: [(Times, Double)] = [], typed = ""
            for word in sentence.split(separator: " ") {
                typed += word + " "
                guard typed.count > 12 else { continue }
                all.append(await check(typed, asBefore ? CheckPace(ask: 0.35, show: 0.35) : .afterWord, asBefore: asBefore))
            }
            return all
        }

        line("the first after a start", [await check(Self.sentences[3], .afterWord)])
        for sentence in Self.sentences {
            line("\(sentence.split(separator: " ").count) words, then a space", await checks(sentence, .afterWord))
        }
        // Somebody who types so fast that the signs come as soon as they ever do
        for sentence in Self.sentences {
            line("\(sentence.split(separator: " ").count) words, typed fast", await checks(sentence, .after(typed: " ", quietTime: WritingRhythm.shortest)))
        }
        let long = Self.sentences.dropFirst(5).joined(separator: " ")
        line("\(long.split(separator: " ").count) words, then a space", await checks(long, .afterWord, times: 3))
        for sentence in [Self.sentences[4], Self.sentences[9], Self.sentences.dropFirst(7).joined(separator: " ")] {
            let count = sentence.split(separator: " ").count
            line("\(count) words, one by one, before", await wordByWord(sentence, asBefore: true))
            line("\(count) words, one by one, now", await wordByWord(sentence, asBefore: false))
        }
        for sentence in [Self.sentences[4], Self.sentences[9]] {
            line("\(sentence.split(separator: " ").count) words, then a full stop", await checks(sentence, .afterClosingMark))
        }
        try await Task.sleep(for: .seconds(20))
        line("after a rest of 20 s", [await check(Self.sentences[3], .afterWord)])
    }

    /// A reader is asked about a word as if in the middle of its reply (`WordAsking.inReply`). What stands
    /// in front of the sentence is written in the app and must be what the template in its file makes of it.
    ///
    /// Fails without: a model of another family, or a template that adds something (a start token, a system
    /// message, an empty piece of thinking).
    @MainActor
    func testTheOpeningOfAWordQuestionIsTheOneInTheModelFile() async throws {
        try XCTSkipUnless(LiveModelServer.measuredModel()?.isReader == true, "Only a reader is asked in the format of a chat")
        let server = try await LiveModelServer.start(for: self).endpoint
        var request = URLRequest(url: try XCTUnwrap(URL(string: "http://127.0.0.1:\(server.port)/apply-template")))
        request.httpMethod = "POST"
        request.setValue("Bearer \(server.apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["messages": [["role": "user", "content": ""]]])
        let (data, _) = try await URLSession.shared.data(for: request)
        let answer = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        XCTAssertEqual(answer?["prompt"] as? String, server.asking.opening)
    }

    /// The word that is finished next must find the model free. The question about it has 80 ms.
    /// Any key gives a check up, and a word has one letter and its space at least: its question comes no
    /// sooner than one key later. Two keys of a fast writer are some 60 ms apart.
    ///
    /// Fails without: a reply that is asked for word by word. `LocalGrammarLLM` asks for it in one
    /// piece, and the server went on with a request that was cancelled.
    @MainActor
    func testARequestThatWasGivenUpLeavesTheModelFree() async throws {
        let server = try await LiveModelServer.start(for: self)
        let address = server.endpoint
        let scorer = LlamaNextWordScorer(endpoint: { address })
        let long = Self.sentences.dropFirst(3).joined(separator: " ")
        func question() -> Double {
            let start = DispatchTime.now().uptimeNanoseconds
            XCTAssertNotNil(scorer.firstTokenScores(of: ["table", "stable"], after: "I put it on the", deadline: .now() + 2))
            return Self.milliseconds(since: start)
        }
        /// How long a question about a word takes right after a request was given up.
        func waitAfterGivingUp(_ ask: @escaping @Sendable () async throws -> Void) async throws -> Double {
            var slowest = 0.0
            for wait in [15, 40, 80, 120] {
                _ = question()
                let request = Task.detached { try await ask() }
                try await Task.sleep(for: .milliseconds(wait))
                request.cancel()
                try await Task.sleep(for: .milliseconds(60))
                slowest = max(slowest, question())
                _ = await request.result
                try await Task.sleep(for: .milliseconds(400))
            }
            return slowest
        }
        _ = question()
        let free = question()
        let whole = LocalGrammarLLM(), inPieces = GivableReply()
        let port = address.port, key = address.apiKey
        let before = try await waitAfterGivingUp { _ = try await whole.reply(to: long, port: port, apiKey: key, includeFewShot: false, plainly: false) }
        let now = try await waitAfterGivingUp { _ = try await inPieces.reply(to: long, port: port, apiKey: key, includeFewShot: false, plainly: false) }
        print(String(format: "[timing] a question about a word: %.0f ms; right after a request was given up: %.0f ms in one piece, %.0f ms word by word", free, before, now))
        XCTAssertLessThan(now, 80)

        // And the reply is the same, in about the same time.
        for sentence in Self.sentences {
            let one = try await whole.reply(to: sentence, port: port, apiKey: key, includeFewShot: false, plainly: false)
            let other = try await inPieces.reply(to: sentence, port: port, apiKey: key, includeFewShot: false, plainly: false)
            XCTAssertEqual(one.content, other.content)
            XCTAssertEqual(one.finishReason, other.finishReason)
        }
    }
}
