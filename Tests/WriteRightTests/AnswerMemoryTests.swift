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
        func choose(_ before: String = "I ate a") -> WordChoiceVerdict { judge.choose(among: ["piece", "peace"], after: before) }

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
        judge.forget()
    }
}
