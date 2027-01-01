import XCTest
@testable import WriteRightCore

/// Learning where the local model has a say: it chooses some of the instant fixes, it may be slow
/// or have no answer the next time, and it writes the suggestions.
///
/// "peece" is one letter away from "piece" and from "peace", so the fixer asks the model about it.
/// The sentences are made up, and the model is a stand-in that says what a test tells it to.
final class LearningWithTheModelTests: XCTestCase {
    /// The defaults of the typist made last.
    private var defaults: UserDefaults!

    /// Somebody at the keyboard, and the model that is asked about their words.
    private func typist(app: String = "com.example.notes", model: JudgeProbe) -> Typist {
        defaults = MemoryDefaults()
        let typist = Typist(settings: AppSettings(defaults: defaults), app: app)
        typist.corrector.wordJudge = model
        return typist
    }

    private let learned = ["Will not change “peece” again"]

    /// Fails without: `learner.decide` around the fixer in the last step of the live correction
    /// (the learner has to see a fix the model chose), and the dictionary keeping the fixer from
    /// asking about a learned word.
    func testAFixTheModelChoseIsUndoneAndThenLearned() {
        // At once, and at the end of the time the fixer waits for the model.
        for seconds in [0, 0.079] {
            var typing: Typist?
            let model = JudgeProbe(ScriptedJudge { _, _ in
                typing?.theModelTakes(seconds)
                return .sure("piece")
            })
            let typist = typist(model: model)
            typing = typist

            typist.type("she kept the biggest peece ")
            XCTAssertEqual(typist.field, "She kept the biggest piece ")
            XCTAssertEqual(typist.fixes.last, "peece>piece")
            XCTAssertEqual(model.all.count, 1, "the model chose the word")

            typist.delete()
            XCTAssertEqual(typist.field, "She kept the biggest peece ", "Delete puts the typed word back")
            XCTAssertEqual(typist.notices, [])
            typist.type("o")
            XCTAssertEqual(typist.notices, learned)
            XCTAssertEqual(typist.settings.learnedWords["peece"]?.source, .putBack)

            // From now on it is left alone everywhere, said once, and the model is not asked.
            typist.type("f all. We want the last peece, and the peece's edge. PEECE is a word. ")
            typist.pressReturn()
            typist.type("so is peece. ")
            XCTAssertEqual(
                typist.field,
                "She kept the biggest peece of all. We want the last peece, and the peece's edge. PEECE is a word. \nSo is peece. "
            )
            XCTAssertEqual(typist.notices, learned)
            XCTAssertEqual(model.all.count, 1)
            XCTAssertTrue(AppSettings(defaults: defaults).personalDictionary.contains("peece"), "stored")
        }
    }

    /// The word is deleted and typed again in its place. The second time the model may be busy with
    /// a sentence, too slow, not sure, or lean to the other word. None of that decides whether the
    /// rejection counts, and nobody waits for an answer that is not needed.
    ///
    /// Fails without: `RejectionMemory.reviewWordPutBack`, asked before the fixer.
    func testTheWordTypedAgainIsLeftAloneWhateverTheModelSaysThen() {
        let answersTheSecondTime: [WordChoiceVerdict] = [.unavailable, .gaveUp, .notSure, .sure("piece"), .sure("peace")]
        for second in answersTheSecondTime {
            var asked = 0
            let model = JudgeProbe(ScriptedJudge { _, _ in
                asked += 1
                return asked == 1 ? .sure("piece") : second
            })
            let typist = typist(model: model)
            typist.type("she kept the biggest peece ")
            XCTAssertEqual(typist.field, "She kept the biggest piece ")
            typist.wait(6) // Delete no longer puts the word back by itself
            typist.delete(6)
            typist.type("peece ")
            XCTAssertEqual(typist.field, "She kept the biggest peece ", "\(second)")
            XCTAssertEqual(typist.notices, learned, "\(second)")
            XCTAssertEqual(model.all.count, 1, "asked again although the person has answered: \(second)")
        }
    }

    /// Coming back to the word later counts half, here as well.
    ///
    /// Fails without: `reviewWordPutBack` counting the way `review` does.
    func testComingBackLaterCountsHalfAlsoWhenTheModelHasNoAnswer() {
        var answer = WordChoiceVerdict.sure("piece")
        let typist = typist(model: JudgeProbe(ScriptedJudge { _, _ in answer }))
        typist.type("she kept the biggest peece today ")
        answer = .unavailable
        typist.delete(12)
        XCTAssertEqual(typist.field, "She kept the biggest ")
        typist.type("peece today ")
        XCTAssertEqual(typist.field, "She kept the biggest peece today ")
        XCTAssertEqual(typist.notices, ["Left “peece” as typed"])
        XCTAssertEqual(typist.learned, [])
    }

    /// The same slip was fixed twice in a sentence, and the person goes back to the first one.
    /// It is the fix in that place that counts, not the one made last.
    ///
    /// Fails without: `reviewWordPutBack`, and the search for the place in `review`.
    func testOfTwoFixesOfTheSameWordTheOneInThisPlaceIsMeant() {
        var answer = WordChoiceVerdict.sure("piece")
        let typist = typist(model: JudgeProbe(ScriptedJudge { _, _ in answer }))
        typist.type("she kept the biggest peece and the last peece ")
        XCTAssertEqual(typist.field, "She kept the biggest piece and the last piece ")
        typist.wait(5)
        typist.delete(25)
        XCTAssertEqual(typist.field, "She kept the biggest ")
        answer = .gaveUp
        typist.type("peece ")
        XCTAssertEqual(typist.field, "She kept the biggest peece ")
        XCTAssertEqual(typist.notices, ["Left “peece” as typed"])
    }

    /// Somebody at the keyboard, with a model that names a word the first time it is asked and has no
    /// answer after that.
    private func typistWhoseModelAnswersOnce(_ word: String) -> (typist: Typist, model: JudgeProbe) {
        var asked = 0
        let model = JudgeProbe(ScriptedJudge { _, _ in
            asked += 1
            return asked == 1 ? .sure(word) : .gaveUp
        })
        return (typist(model: model), model)
    }

    /// A newer fix elsewhere whose letters end the word: "nad" and "snad". The word put back here is
    /// noticed all the same, and the model is not asked about it again.
    ///
    /// Fails without: the comparison of the place in `reviewWordPutBack`.
    func testAWordPutBackIsNoticedAfterANewerFixOfAShorterWord() {
        for newer in ["here", "nad"] {
            let (typist, model) = typistWhoseModelAnswersOnce("sand")
            typist.type("we saw the snad wall \(newer) ")
            XCTAssertEqual(typist.field, "We saw the sand wall \(newer == "nad" ? "and" : newer) ")
            typist.click(caretAfter: "We saw the ")
            typist.type("snad ")
            XCTAssertEqual(typist.field, "We saw the snad ")
            XCTAssertEqual(typist.notices, ["Left “snad” as typed"], "after \(newer)")
            XCTAssertEqual(model.all.filter { $0.typed == "snad" }.count, 1, "asked again about a word that was put back, after \(newer)")
        }
    }

    /// A newer fix of the same letters that gave them nothing but a capital, which is never
    /// learned. The fix made here was another one.
    ///
    /// Fails without: the comparison of the place in `reviewWordPutBack`.
    func testAWordPutBackIsNoticedAfterANewerFixThatOnlyMadeACapital() {
        let (typist, model) = typistWhoseModelAnswersOnce("short")
        typist.type("we saw the shont man. shont ")
        XCTAssertEqual(typist.field, "We saw the short man. Shont ")
        let askedSoFar = model.all.count
        typist.click(caretAfter: "We saw the ")
        typist.type("shont ")
        XCTAssertEqual(typist.field, "We saw the shont ")
        XCTAssertEqual(typist.notices, ["Left “shont” as typed"])
        XCTAssertEqual(model.all.count, askedSoFar, "asked again about a word that was put back")
    }

    /// The other way round: here only the capital was made, and the word was changed elsewhere later.
    /// Typed again in small letters at the start of the sentence, it gets its capital again.
    ///
    /// Fails without: the comparison of the place in `reviewWordPutBack`.
    func testACapitalIsMadeAgainAfterTheWordWasChangedElsewhere() {
        var answer = WordChoiceVerdict.gaveUp
        let typist = typist(model: JudgeProbe(ScriptedJudge { _, _ in answer }))
        typist.type("we saw it. shont is on and the ")
        answer = .sure("short")
        typist.type("shont ")
        XCTAssertEqual(typist.field, "We saw it. Shont is on and the short ")
        answer = .gaveUp
        typist.click(caretAfter: "We saw it. ")
        typist.type("shont ")
        XCTAssertEqual(typist.field, "We saw it. Shont ")
        XCTAssertEqual(typist.notices, [])
    }

    /// Somebody who leaves the fix standing has rejected nothing: the same slip in another
    /// sentence is put to the model again and fixed again.
    ///
    /// Fails without: the comparison of the place in `review`.
    func testTheSameSlipInAnotherSentenceIsAskedAboutAndFixedAgain() {
        let model = JudgeProbe(ScriptedJudge { _, _ in .sure("piece") })
        let typist = typist(model: model)
        typist.type("she kept the biggest peece today. We want the last peece ")
        XCTAssertEqual(typist.field, "She kept the biggest piece today. We want the last piece ")
        XCTAssertEqual(model.all.count, 2)
        XCTAssertEqual(typist.notices, [])
        XCTAssertEqual(typist.learned, [])
    }

    /// Delete, and the word is deleted for good: that settles nothing, and the model decides as
    /// before when the slip is typed in that place again.
    ///
    /// Fails without: `reviewWordPutBack` handing on (nil) what `review` would allow.
    func testDeleteThenTheSpaceRemovedIsPutToTheModelAgain() {
        let model = JudgeProbe(ScriptedJudge { _, _ in .sure("piece") })
        let typist = typist(model: model)
        typist.type("she kept the biggest peece ")
        typist.delete(2)
        typist.type(", ")
        XCTAssertEqual(typist.field, "She kept the biggest piece, ")
        XCTAssertEqual(model.all.count, 2)
        XCTAssertEqual(typist.notices, [])
    }

    // MARK: - Suggestions

    private let everyEngine: [GrammarProofreader.Engine] = [.bundledModel, .appleIntelligence, .otherModel(.strict)]

    /// What the app would offer for `text` when the model answers `reply`.
    private func suggestion(
        for text: String,
        reply: String,
        engine: GrammarProofreader.Engine,
        typist: Typist,
        leavingAlone: Set<String> = []
    ) async throws -> String? {
        let corrector = typist.corrector
        let dictionary = typist.settings.personalDictionary.union(leavingAlone)
        return try await GrammarProofreader.suggestion(
            for: text,
            engine: engine,
            personalDictionary: dictionary,
            typoFixer: { GrammarProofreader.typoFixed($0, by: corrector, personalDictionary: dictionary) },
            ask: { _, _ in GrammarProofreader.Answer(content: reply, finishReason: "stop", latencyMs: 5) }
        )?.corrected
    }

    /// Somebody undoes the last fix and stops there. The sentence has another mistake, whose signs
    /// went with the Delete key, so it is checked again. What is offered repairs the other mistake
    /// and leaves the word that was put back: about that one the next key decides.
    ///
    /// Fails without: `WordLearner.wordsJustPutBack`.
    func testTheCheckAfterDeleteFindsTheOtherMistakeAndLeavesTheWordThatWasPutBack() async throws {
        let typist = typist(model: JudgeProbe(ScriptedJudge { _, _ in .sure("piece") }))
        typist.type("she close at nine with the last peece ")
        XCTAssertEqual(typist.field, "She close at nine with the last piece ")
        typist.delete()
        XCTAssertEqual(typist.field, "She close at nine with the last peece ")

        let putBack = typist.learner.wordsJustPutBack(in: typist.buffer)
        for engine in everyEngine {
            let reply = "She closes at nine with the last piece."
            let offered = try await suggestion(for: typist.field, reply: reply, engine: engine, typist: typist, leavingAlone: putBack)
            XCTAssertEqual(offered, "She closes at nine with the last peece", "\(engine)")
            // Any other check would have changed the word a second time.
            let otherwise = try await suggestion(for: typist.field, reply: reply, engine: engine, typist: typist)
            XCTAssertEqual(otherwise, "She closes at nine with the last piece.", "\(engine)")
        }
        XCTAssertEqual(typist.learned, [], "it was left alone, not learned")
    }

    /// The other half of "not changed again": the model turns the learned word into a real one,
    /// in every shape, and what is offered has the word as typed and the other repairs.
    ///
    /// Fails without: `PersonalWords.word` in `GrammarGuard.isProtected` (for "peece's" and the
    /// capitals), and the dictionary the learner writes to being the one the check reads.
    func testALearnedWordIsLeftAloneByEverySuggestion() async throws {
        let model = JudgeProbe(ScriptedJudge { _, _ in .sure("piece") })
        let typist = typist(model: model)
        typist.type("she kept the biggest peece ")

        // Before it is learned, a suggestion repairs it.
        let before = try await suggestion(
            for: "He wants the last peece of the cake.", reply: "He wants the last piece of the cake.",
            engine: .otherModel(.strict), typist: typist
        )
        XCTAssertEqual(before, "He wants the last piece of the cake.")

        typist.delete()
        typist.type("of all. ")
        XCTAssertEqual(typist.notices, learned)
        let askedSoFar = model.all.count

        for engine in everyEngine {
            // Nothing else to repair: nothing is offered.
            for (typed, reply) in [
                ("He wants the last peece of the cake.", "He wants the last piece of the cake."),
                ("The peece's edge is sharp.", "The piece's edge is sharp."),
                ("The peece\u{2019}s edge is sharp.", "The piece\u{2019}s edge is sharp."),
                ("He said PEECE is a word.", "He said PIECE is a word."),
            ] {
                let offered = try await suggestion(for: typed, reply: reply, engine: engine, typist: typist)
                XCTAssertNil(offered, "\(engine): \(typed)")
            }
            // Another word is repaired, and the learned one stays.
            for (typed, reply, expected) in [
                ("He recieved the last peece of it.", "He received the last piece of it.", "He received the last peece of it."),
                ("He recieved the peece's edge.", "He received the piece's edge.", "He received the peece's edge."),
            ] {
                let offered = try await suggestion(for: typed, reply: reply, engine: engine, typist: typist)
                XCTAssertEqual(offered, expected, "\(engine): \(typed)")
            }
        }
        // "recieved" is close to two words, so the cleaning asks about it. About "peece" it does not.
        XCTAssertFalse(
            model.all.dropFirst(askedSoFar).contains { $0.candidates.contains("piece") },
            "the model is asked to choose for a learned word"
        )
    }
}
