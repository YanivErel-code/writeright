import XCTest
@testable import WriteRightCore

/// The last answers are kept so that nothing is asked twice, and only as long as they hold.
final class AnswerMemoryTests: XCTestCase {
    /// Fails without: comparing the conditions, in `answer` and in `remember`.
    func testAnAnswerHoldsUnderItsConditionsOnly() {
        var memory = AnswerMemory<String, String, String?>(capacity: 8)
        memory.remember("We were late.", to: "We was late.", under: "model A")
        memory.remember(nil, to: "All is well.", under: "model A")
        XCTAssertEqual(memory.answer(to: "We was late.", under: "model A"), .some("We were late."))
        XCTAssertEqual(memory.answer(to: "All is well.", under: "model A"), .some(nil), "nothing to offer is an answer too")
        XCTAssertEqual(memory.answer(to: "We was early.", under: "model A"), nil)

        XCTAssertEqual(memory.answer(to: "We was late.", under: "model B"), nil)
        XCTAssertEqual(memory.count, 0, "what was written is dropped, and not only passed over")

        // Asked under the old conditions, answered under the new ones
        memory.remember("new", to: "a", under: "model B")
        memory.remember("old", to: "b", under: "model A")
        XCTAssertEqual(memory.answer(to: "b", under: "model B"), nil)
        XCTAssertEqual(memory.answer(to: "a", under: "model B"), .some("new"))
        memory.forget()
        XCTAssertEqual(memory.count, 0)
    }

    /// Fails without: the bound.
    func testOnlyTheLastFewAreKept() {
        var memory = AnswerMemory<Int, Int, Int>(capacity: 3)
        for number in 1...5 { memory.remember(number * 10, to: number, under: 0) }
        memory.remember(31, to: 3, under: 0)
        XCTAssertEqual(memory.count, 3)
        XCTAssertEqual((1...5).map { memory.answer(to: $0, under: 0) }, [nil, nil, 31, 40, 50])
    }

    /// Fails without: the memory in front of the judge, its key, and what is not remembered.
    func testAJudgeIsAskedOnceAboutAWordInTheSameSentence() {
        var asked = 0
        var verdict = WordChoiceVerdict.sure("piece")
        var server: LlamaNextWordScorer.Endpoint? = .init(port: 1, apiKey: "first start")
        let judge = RememberingWordJudge(ScriptedJudge { _, _ in asked += 1; return verdict }, server: { server })
        func choose(_ before: String = "I ate a") -> WordChoiceVerdict { judge.choose(among: ["piece", "peace"], after: before, insteadOf: "peece") }

        XCTAssertEqual(choose(), .sure("piece"))
        verdict = .notSure
        XCTAssertEqual(choose(), .sure("piece"))
        XCTAssertEqual(asked, 1)
        XCTAssertEqual(choose("they made"), .notSure)
        XCTAssertEqual(asked, 2)

        // Another start of the server: maybe another model.
        server = .init(port: 1, apiKey: "second start")
        XCTAssertEqual(choose(), .notSure)
        XCTAssertEqual(asked, 3)

        // No answer is not remembered as one.
        verdict = .gaveUp
        XCTAssertEqual(choose("a new"), .gaveUp)
        verdict = .likely("piece")
        XCTAssertEqual(choose("a new"), .likely("piece"))
        XCTAssertEqual(asked, 5)

        // Nobody may be asked: then the memory does not answer in place of the model either.
        server = nil
        verdict = .unavailable
        XCTAssertEqual(choose("a new"), .unavailable)
    }

    /// Fails without: the typed word as a part of the question, or the memory for a word with one close to it.
    func testAnotherTypedWordIsAnotherQuestion() {
        final class Judge: WordChoiceJudge {
            var asked: [String] = []
            func choose(among candidates: [String], after textBefore: String, insteadOf typed: String?) -> WordChoiceVerdict {
                asked.append(typed ?? "a slip"); return .sure(candidates[0])
            }
            func confirm(_ word: String, after textBefore: String, insteadOf typed: String) -> WordChoiceVerdict {
                asked.append("only \(typed)"); return .notSure
            }
        }
        let inner = Judge()
        let judge = RememberingWordJudge(inner, server: { .init(port: 1, apiKey: "k") })
        for _ in 1...2 {
            for typed in ["peece", "pieace", nil] {
                XCTAssertEqual(judge.choose(among: ["piece", "peace"], after: "I ate a", insteadOf: typed), .sure("piece"))
            }
            for typed in ["colab", "colaa"] { XCTAssertEqual(judge.confirm("cola", after: "I drank a", insteadOf: typed), .notSure) }
        }
        XCTAssertEqual(inner.asked, ["peece", "pieace", "a slip", "only colab", "only colaa"])
    }

    /// Fails without: the bound, and `forget`.
    func testAJudgeRemembersAFewAnswersAndForgetsThem() {
        var asked: [String] = []
        let judge = RememberingWordJudge(
            ScriptedJudge { _, before in asked.append(before); return .notSure },
            server: { .init(port: 1, apiKey: "k") }
        )
        func choose(_ number: Int) { _ = judge.choose(among: ["piece", "peace"], after: "slice number \(number) is a", insteadOf: "peece") }
        for number in 1...100 { choose(number) }
        XCTAssertEqual(asked.count, 100)
        for number in 61...100 { choose(number) }
        XCTAssertEqual(asked.count, 100, "the last 40 are known")
        choose(60)
        XCTAssertEqual(asked.count, 101, "no more than 40 are kept")
        judge.forget()
        choose(100)
        XCTAssertEqual(asked.count, 102)
    }
}

/// Which answers of a sentence check are kept (`SentenceAnswers`).
@MainActor
final class SentenceAnswersTests: XCTestCase {
    private let answers = SentenceAnswers()
    private var asked = 0

    private func conditions(
        _ engine: GrammarProofreader.Engine = .measuredModel(.small), key: String = "first start",
        words: Set<String> = [], ignored: Set<String> = []
    ) -> SentenceAnswers.Conditions {
        .init(engine: engine, serverKey: key, personalDictionary: words, ignoredWords: ignored)
    }

    /// Asks as the app does.
    private func answer(
        _ text: String, under conditions: SentenceAnswers.Conditions? = nil,
        found: String? = "better", mayGetBetter: Bool = false, mayKeep: Bool = true
    ) async throws -> String? {
        try await answers.answer(
            to: text, under: conditions ?? self.conditions(), mayKeep: { mayKeep },
            find: {
                asked += 1
                let result = found.map { GrammarCheckResult(original: text, corrected: $0, latencyMs: 40) }
                return (result, mayGetBetter)
            }
        )?.corrected
    }

    /// The server was late for a word, or busy with a Fix Now: the word stayed as it was, and there was
    /// nothing to offer. The next look at the same text has to find out again.
    ///
    /// Fails without: `mayGetBetter`.
    func testAnAnswerMadeWithoutTheModelIsNotKept() async throws {
        let text = "she cut the cake and gave me the biggest peece"
        var offer = try await answer(text, found: nil, mayGetBetter: true)
        XCTAssertNil(offer)
        XCTAssertEqual(answers.count, 0)
        offer = try await answer(text, found: "piece")
        XCTAssertEqual(offer, "piece")
        offer = try await answer(text, found: "never asked for")
        XCTAssertEqual(offer, "piece")
        XCTAssertEqual(asked, 2)

        // Nothing to offer is kept when the model was heard.
        _ = try await answer("All is well.", found: nil)
        offer = try await answer("All is well.")
        XCTAssertNil(offer)
        XCTAssertEqual(asked, 3)
    }

    /// Fails without: asking `mayKeep` when the answer has come, and `isCancelled` at that moment.
    func testNothingIsKeptOfACheckThatEndsAfterCheckingWasSwitchedOff() async throws {
        let offer = try await answer("we was late", mayKeep: false)
        XCTAssertEqual(offer, "better", "it is used, for a Fix Now without suggestions")
        XCTAssertEqual(answers.count, 0)

        let givenUp = Task { @MainActor in
            withUnsafeCurrentTask { $0?.cancel() }
            return try await answer("we was late")
        }
        _ = try await givenUp.value
        XCTAssertEqual(answers.count, 0)
        _ = try await answer("we was late")
        XCTAssertEqual(answers.count, 1)
        answers.forget()
        XCTAssertEqual(answers.count, 0)
    }

    /// Fails without: each of the four conditions.
    func testAnAnswerHoldsForOneModelOneStartAndTheSameWords() async throws {
        let others = [
            conditions(.appleIntelligence), conditions(.measuredModel(.larger)), conditions(key: "second start"),
            conditions(words: ["tej"]), conditions(ignored: ["tej"]),
        ]
        for other in others {
            answers.forget()
            asked = 0
            _ = try await answer("is tej here")
            _ = try await answer("is tej here", under: other)
            XCTAssertEqual(asked, 2, "\(other)")
            XCTAssertEqual(answers.count, 1)
        }
    }

    /// Fails without: the bound. README names it.
    func testOnlyTheLastEightTextsAreKept() async throws {
        for number in 1...20 { _ = try await answer("sentence number \(number)") }
        XCTAssertEqual(answers.count, 8)
        XCTAssertTrue(try RepositoryFiles.text(of: "README.md").contains("the last 8 checked texts with their answers, the last 40 answers about a mistyped word"))
    }
}
