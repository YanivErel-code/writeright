import Foundation
import XCTest
@testable import WriteRightCore

/// The instant typo fixer when several real words are equally close to what was typed: who is
/// asked, what is done with the answer, and what happens when there is none.
///
/// The words come from the macOS spell checker of the machine the tests run on, as in the other
/// fixer tests. "peece" is one letter away from both "piece" and "peace".
final class WordChoiceJudgeTests: XCTestCase {
    private let cake = "she cut the cake and gave me the biggest peece"
    private let painting = "he sold the painting as his finest pieace"
    private let war = "after the war they finally signed the peece"

    /// The text after the fixer has looked at its last word, as the app would leave it.
    private func fixed(_ text: String, _ corrector: FastTypoCorrector) -> String {
        corrector.resetCapsLockStreak()
        guard let span = corrector.correctTrailingSpan(in: text, allowFieldStartCapitalization: false) else {
            return text
        }
        return String(text.dropLast(span.oldLength)) + span.replacement
    }

    private func corrector(with judge: WordChoiceJudge?) -> FastTypoCorrector {
        let corrector = FastTypoCorrector()
        corrector.wordJudge = judge
        return corrector
    }

    // MARK: - Piece or peace

    func testCloseWordsFollowTheJudgeInBothMeanings() {
        let judge = ScriptedJudge { candidates, textBefore in
            XCTAssertTrue(candidates.contains("piece") && candidates.contains("peace"), "\(candidates)")
            return .sure(textBefore.hasSuffix("the") ? "peace" : "piece")
        }
        let fixer = corrector(with: judge)
        XCTAssertEqual(fixed(cake, fixer), "she cut the cake and gave me the biggest piece")
        XCTAssertEqual(fixed(war, fixer), "after the war they finally signed the peace")
        // Another spelling of the same slip
        XCTAssertEqual(fixed(painting, fixer), "he sold the painting as his finest piece")
    }

    func testCloseWordsWithTheRecordedModel() throws {
        let recording = try JudgeRecording.load(from: TypoContextBenchmarkTests.recordingURL())
        let fixer = corrector(with: ModelWordJudge(scorer: RecordedScorer(recording), timeLimit: 30, pauseAfterFailure: 0))
        XCTAssertEqual(fixed(cake, fixer), "she cut the cake and gave me the biggest piece")
        XCTAssertEqual(fixed(painting, fixer), "he sold the painting as his finest piece")
        // Here the model prefers "peace", but only about 60 to 1: likely, not sure. The spell
        // checker's own first guess for this sentence is "peace" too, and the two together are
        // enough. What must never come out is "piece".
        XCTAssertEqual(fixed(war, fixer), "after the war they finally signed the peace")
    }

    /// The spell checker's first choice is "peace" whatever the sentence; its guess list, which follows the sentence,
    /// starts with "piece" after the cake.
    func testWithoutAJudgeTheGuessThatFollowsTheSentenceIsTaken() {
        let fixer = corrector(with: nil)
        XCTAssertNotEqual(fixed(cake, fixer), "she cut the cake and gave me the biggest peace")
        XCTAssertNotEqual(fixed(painting, fixer), "he sold the painting as his finest peace")
        XCTAssertEqual(fixed(war, fixer), "after the war they finally signed the peace")
    }

    // MARK: - When the judge is asked

    func testJudgeIsAskedOnlyWhenSeveralWordsAreClose() {
        let probe = JudgeProbe(ScriptedJudge { _, _ in .sure("piece") })
        let fixer = corrector(with: probe)

        // One close word: corrected as before, nobody asked
        XCTAssertEqual(fixed("she has ten years of experiance", fixer), "she has ten years of experience")
        // The hand-made table decides on its own where no other word is close
        XCTAssertEqual(fixed("we were all there definately", fixer), "we were all there definitely")
        // A correct word, and an unknown word with a capital letter
        XCTAssertEqual(fixed("we went for a long walk", fixer), "we went for a long walk")
        XCTAssertEqual(fixed("did you already invite Thandiwe", fixer), "did you already invite Thandiwe")
        XCTAssertTrue(probe.all.isEmpty, "asked about: \(probe.all.map(\.candidates))")

        XCTAssertEqual(fixed(cake, fixer), "she cut the cake and gave me the biggest piece")
        XCTAssertEqual(probe.all.count, 1)
        XCTAssertEqual(probe.last?.textBefore, "she cut the cake and gave me the biggest")
        XCTAssertTrue(probe.last?.candidates.contains("peace") == true)
    }

    func testOnlyTheCurrentSentenceWithoutTheWordIsHandedOver() {
        let probe = JudgeProbe(ScriptedJudge { _, _ in .notSure })
        let fixer = corrector(with: probe)
        _ = fixed("My account number is in the letter. She cut the cake and gave me the biggest peece", fixer)
        XCTAssertEqual(probe.last?.textBefore, "She cut the cake and gave me the biggest")
    }

    func testUnsureAnswerLeavesTheWordAsTyped() {
        // Without a judge this sentence is corrected (see above); a judge that has read it and is
        // not sure weighs more.
        let fixer = corrector(with: ScriptedJudge { _, _ in .notSure })
        XCTAssertEqual(fixed(war, fixer), war)
        XCTAssertEqual(fixed(cake, fixer), cake)
    }

    func testAnswerThatIsNotOneOfTheCandidatesIsIgnored() {
        for verdict in [WordChoiceVerdict.sure("pizza"), .likely("pizza")] {
            let fixer = corrector(with: ScriptedJudge { _, _ in verdict })
            XCTAssertEqual(fixed(cake, fixer), cake)
            XCTAssertEqual(fixed(war, fixer), war)
        }
    }

    func testJudgeThatWasNotAskedMeansTheRuleForNoJudge() {
        let fixer = corrector(with: ScriptedJudge { _, _ in .unavailable })
        XCTAssertEqual(fixed(cake, fixer), fixed(cake, corrector(with: nil)))
        XCTAssertEqual(fixed(war, fixer), "after the war they finally signed the peace")
    }

    /// On a slow or busy Mac the answer does not come within 80 ms. That is no word about the word: it is repaired by its
    /// letters, with one word to choose ("temprature") and with several ("winnig"). Where they leave a doubt it stays as typed,
    /// and the check of the sentence shows it.
    ///
    /// Fails without: `.gaveUp` beside `.unavailable` in `FastTypoCorrector.correctWord`, and `leavingNoDoubt` there.
    func testAfterAnAnswerThatCameTooLateTheLettersDecide() {
        let late = corrector(with: ScriptedJudge(confirm: { _, _, _ in .gaveUp }) { _, _ in .gaveUp }), none = corrector(with: nil)
        for (text, right) in [
            ("please put it on the calender", "please put it on the calendar"), ("let me know who is winnig", "let me know who is winning"),
            ("please check the room temprature", "please check the room temperature"), ("he sent teh", "he sent the"),
        ] {
            XCTAssertEqual(fixed(text, late), right)
            XCTAssertEqual(fixed(text, none), right)
        }
        // Without a model these are changed, and nobody would see them again; with one the check of the sentence does
        for text in [war, "write code in nodejs"] {
            XCTAssertEqual(fixed(text, late), text)
            XCTAssertNotEqual(fixed(text, none), text)
        }
        // An answer that is not sure is one: the word stays
        let unsure = corrector(with: ScriptedJudge(confirm: { _, _, _ in .notSure }) { _, _ in .notSure })
        XCTAssertEqual(fixed("please check the room temprature", unsure), "please check the room temprature")
        XCTAssertEqual(fixed("let me know who is winnig", unsure), "let me know who is winnig")
    }

    func testLikelyAnswerNeedsTheSpellCheckersFirstGuessToAgree() {
        // The spell checker's list of guesses follows the sentence: it starts with "piece" after
        // the cake and with "peace" after the war.
        let piece = corrector(with: ScriptedJudge { _, _ in .likely("piece") })
        XCTAssertEqual(fixed(cake, piece), "she cut the cake and gave me the biggest piece")
        XCTAssertEqual(fixed(war, piece), war)
        let peace = corrector(with: ScriptedJudge { _, _ in .likely("peace") })
        XCTAssertEqual(fixed(war, peace), "after the war they finally signed the peace")
        XCTAssertEqual(fixed(cake, peace), cake)

        // An ordinary typo with a rare word just as close ("wining"): the model leans to
        // "winning" without being sure, and that is enough together with the first guess.
        let probe = JudgeProbe(ScriptedJudge { _, _ in .likely("winning") })
        XCTAssertEqual(
            fixed("let me know who is winnig", corrector(with: probe)),
            "let me know who is winning"
        )
        XCTAssertEqual(probe.all.count, 1)
        XCTAssertTrue(probe.last?.candidates.contains("wining") == true, "\(probe.last?.candidates ?? [])")

        // Next to a word the spell checker never offers, its first guess proves nothing
        let rich = corrector(with: ScriptedJudge { _, _ in .likely("rich") })
        XCTAssertEqual(fixed("after the sale he was suddenly bich", rich), "after the sale he was suddenly bich")
    }

    func testFirstLookNeverAsksTheJudge() {
        let probe = JudgeProbe(ScriptedJudge { _, _ in .notSure })
        let fixer = corrector(with: probe)
        // Before the app knows whether the text may be corrected at all, it only asks "could there
        // be something to fix?". The sentence must not go to the model for that.
        XCTAssertTrue(fixer.wouldCorrectTrailingSpan(in: cake, allowFieldStartCapitalization: false))
        XCTAssertTrue(fixer.mayCorrectTrailingSpan(in: cake, allowFieldStartCapitalization: false))
        XCTAssertFalse(fixer.mayCorrectTrailingSpan(in: "she cut the cake and gave me the biggest piece", allowFieldStartCapitalization: false))
        XCTAssertTrue(probe.all.isEmpty)
        // The decision itself asks, and here the answer is "not sure"
        XCTAssertNil(fixer.correctTrailingSpan(in: cake, allowFieldStartCapitalization: false))
        XCTAssertEqual(probe.all.count, 1)
    }

    func testWordsTheSpellCheckerNeverOffersAreAmongTheCandidates() {
        XCTAssertTrue(UnofferedWords.oneEditFrom("sht").contains("shit"))
        XCTAssertTrue(UnofferedWords.oneEditFrom("damm").contains("damn"))
        XCTAssertFalse(UnofferedWords.oneEditFrom("shit").contains("shit"))

        let probe = JudgeProbe(ScriptedJudge { candidates, _ in candidates.contains("shit") ? .sure("shit") : .notSure })
        let fixer = corrector(with: probe)
        XCTAssertEqual(fixed("this whole plan is a load of sht", fixer), "this whole plan is a load of shit")
        // The spell checker's own guesses are still there to choose from
        XCTAssertTrue((probe.last?.candidates.count ?? 0) >= 3, "\(probe.last?.candidates ?? [])")
        // And without a judge such a word is no longer turned into a neighbour
        XCTAssertEqual(fixed("this whole plan is a load of sht", corrector(with: nil)), "this whole plan is a load of sht")
    }

    func testWithoutAJudgeAWordNextToANeverOfferedOneIsLeftAlone() {
        // The spell checker's first choice and its first guess agree here ("rich"), which is the
        // rule for changing a word without a judge. But it never offers the word that is just as
        // close, so their agreeing proves nothing.
        XCTAssertTrue(UnofferedWords.oneEditFrom("bich").contains("bitch"))
        XCTAssertEqual(fixed("honestly my day was a real bich", corrector(with: nil)), "honestly my day was a real bich")
        XCTAssertEqual(
            fixed("honestly my day was a real bich", corrector(with: ScriptedJudge { _, _ in .unavailable })),
            "honestly my day was a real bich"
        )
        // With a judge that is sure, either word can come out
        let fixer = corrector(with: ScriptedJudge { candidates, _ in candidates.contains("rich") ? .sure("rich") : .notSure })
        XCTAssertEqual(fixed("after the sale he was suddenly bich", fixer), "after the sale he was suddenly rich")
    }

    func testCapitalOnlyGuessIsTakenOnlyWhereTheSpellCheckerPutsItFirst() {
        let probe = JudgeProbe(ScriptedJudge { candidates, _ in candidates.contains("clear") ? .sure("clear") : .notSure })
        let fixer = corrector(with: probe)
        // "France" is the first thing offered: taken as before, nobody asked
        XCTAssertEqual(fixed("what is the capital of france", fixer), "what is the capital of France")
        XCTAssertTrue(probe.all.isEmpty)
        // "clea": a name is offered too, but after "clear" and "clean". It may be the name typed
        // without its capital or a slip for "clear", and nothing but the capital is ever written
        // over what may be a name.
        XCTAssertEqual(fixed("let me say it again just to be clea", fixer), "let me say it again just to be clea")
        XCTAssertEqual(
            fixed("let me say it again just to be clea", corrector(with: nil)),
            "let me say it again just to be clea"
        )
    }

    func testNameTypedWithoutItsCapitalNeverBecomesAnotherWord() {
        // The spell checker knows these as names, and each is one letter away from a very common
        // word: and, him, you, me. "Ann", "Kim" and "Lou" are somewhere in its list of guesses;
        // "Mel" is not, it is its first choice.
        let sentences = [
            "ask ann", "I will ask ann", "we had dinner with ann",
            "ask kim", "I will ask kim", "we had dinner with kim",
            "ask lou", "I will ask lou", "we had dinner with lou",
            "ask mel", "I will ask mel", "we had dinner with mel"
        ]
        let common = ["ann": "and", "kim": "him", "lou": "you", "mel": "me"]
        func allowed(_ sentence: String) -> Set<String> {
            let name = String(sentence.suffix(3))
            return [sentence, String(sentence.dropLast(3)) + name.capitalized]
        }

        // Without a model, and with a model that was not asked or gave up
        for judge in [nil, ScriptedJudge { _, _ in .unavailable }, ScriptedJudge { _, _ in .gaveUp }] as [WordChoiceJudge?] {
            let fixer = corrector(with: judge)
            for sentence in sentences {
                XCTAssertTrue(allowed(sentence).contains(fixed(sentence, fixer)), "\(sentence) -> \(fixed(sentence, fixer))")
            }
        }
        // A model that is sure of the common word, or leans to it: in front of a name it has
        // never seen, "him" and "you" are what a language model expects
        for sure in [true, false] {
            let probe = JudgeProbe(ScriptedJudge { candidates, _ in
                guard let word = candidates.first(where: { common.values.contains($0) }) else { return .notSure }
                return sure ? .sure(word) : .likely(word)
            })
            let fixer = corrector(with: probe)
            for sentence in sentences {
                XCTAssertTrue(allowed(sentence).contains(fixed(sentence, fixer)), "\(sentence) -> \(fixed(sentence, fixer))")
            }
            XCTAssertFalse(probe.all.isEmpty, "the model was asked, and its answer was not taken")
        }
        // A model that is sure of the name gives it its capital
        let named = corrector(with: ScriptedJudge { candidates, _ in
            candidates.contains("Kim") ? .sure("Kim") : .notSure
        })
        XCTAssertEqual(fixed("we had dinner with kim", named), "we had dinner with Kim")
    }

    func testCleaningAWholeSentenceAsksOnlyAFewTimes() {
        let probe = JudgeProbe(ScriptedJudge { _, _ in .notSure })
        let fixer = corrector(with: probe)
        let line = Array(repeating: "we think the peece is on the way", count: 12).joined(separator: " and ") + " "
        _ = fixer.applyLiveCorrectionsToSentence(line)
        XCTAssertEqual(probe.all.count, FastTypoCorrector.judgeQuestionsPerSentence)
        // A single word afterwards is asked about again
        _ = fixed(cake, fixer)
        XCTAssertEqual(probe.all.count, FastTypoCorrector.judgeQuestionsPerSentence + 1)

        // A judge that takes its time is asked even less: no new question once 70 ms are spent
        let slow = JudgeProbe(ScriptedJudge { _, _ in
            Thread.sleep(forTimeInterval: 0.04)
            return .notSure
        })
        _ = corrector(with: slow).applyLiveCorrectionsToSentence(line)
        XCTAssertEqual(slow.all.count, 2)
        // What the sentence waited for the judge. (The whole call is not timed: the spell
        // checker is a service of the system, and how fast it answers depends on what else the
        // machine is doing.)
        XCTAssertLessThan(slow.all.map(\.milliseconds).reduce(0, +), 250)
    }

    // MARK: - The confidence rule

    private func score(_ word: String, _ token: Int, _ logProbability: Double, tokens: Int = 1) -> NextWordScore {
        NextWordScore(word: word, firstToken: token, tokenCount: tokens, firstTokenLogProbability: logProbability)
    }

    func testRuleNeedsAClearLead() {
        let never: (String) -> Double? = { word in
            XCTFail("no need to look up \(word)")
            return nil
        }
        // About 100,000 to 1
        XCTAssertEqual(
            ModelWordJudge.verdict(scores: [score("piece", 1, -0.0001), score("peace", 2, -11.5)], restOfWord: never),
            .sure("piece")
        )
        // About 60 to 1: the leader is probably right. Not enough to change text on the model's
        // word alone, enough together with the spell checker's first guess.
        XCTAssertEqual(
            ModelWordJudge.verdict(scores: [score("peace", 2, -0.016), score("piece", 1, -4.1)], restOfWord: never),
            .likely("peace")
        )
        // Just below and just above the two margins
        XCTAssertEqual(
            ModelWordJudge.verdict(scores: [score("then", 1, -0.001), score("than", 2, -3.99)], restOfWord: never),
            .notSure
        )
        XCTAssertEqual(
            ModelWordJudge.verdict(scores: [score("then", 1, -0.001), score("than", 2, -4.01)], restOfWord: never),
            .likely("then")
        )
        XCTAssertEqual(
            ModelWordJudge.verdict(scores: [score("then", 1, -0.001), score("than", 2, -6.99)], restOfWord: never),
            .likely("then")
        )
        XCTAssertEqual(
            ModelWordJudge.verdict(scores: [score("then", 1, -0.001), score("than", 2, -7.01)], restOfWord: never),
            .sure("then")
        )
        // Nothing measurable at all
        XCTAssertEqual(
            ModelWordJudge.verdict(scores: [score("then", 1, -.infinity), score("than", 2, -.infinity)], restOfWord: never),
            .notSure
        )
    }

    func testLongerWordIsLookedUpOnlyWhenItCouldMatter() {
        var lookedUp: [String] = []
        func verdict(_ scores: [NextWordScore], rest: [String: Double]) -> WordChoiceVerdict {
            lookedUp = []
            return ModelWordJudge.verdict(scores: scores) { word in
                lookedUp.append(word)
                return rest[word]
            }
        }
        // "anther" starts like "an...", a very common beginning, so its first token leads. The
        // whole word is next to impossible here.
        let another = [score("another", 10, -3.3), score("anther", 20, -0.04, tokens: 2)]
        XCTAssertEqual(verdict(another, rest: ["anther": -25.2]), .sure("another"))
        XCTAssertEqual(lookedUp, ["anther"])
        // The same picture where the longer word is the one that fits: "pet peeve"
        let peeve = [score("piece", 10, -4.0), score("peace", 11, -12.0), score("peeve", 20, -0.02, tokens: 2)]
        XCTAssertEqual(verdict(peeve, rest: ["peeve": -0.2]), .notSure)
        // A short word and a longer one that begin with the same token
        let shared = [score("pee", 20, -0.001), score("peeve", 20, -0.001, tokens: 2), score("peace", 11, -9.0)]
        XCTAssertEqual(verdict(shared, rest: ["peeve": -0.3]), .notSure)
        XCTAssertEqual(verdict(shared, rest: ["peeve": -9.0]), .sure("pee"))
        // Far enough behind by its first token already: not looked up
        let far = [score("request", 10, -0.0001), score("retest", 20, -12.9, tokens: 2)]
        XCTAssertEqual(verdict(far, rest: [:]), .sure("request"))
        XCTAssertEqual(lookedUp, [])
        // Needed and not answered
        XCTAssertEqual(verdict(another, rest: [:]), .unavailable)
        // A longer word that turns out to be a real rival, but not a close one: likely
        let coming = [score("coming", 10, -0.2), score("combing", 20, -1.9, tokens: 2)]
        XCTAssertEqual(verdict(coming, rest: ["combing": -3.5]), .likely("coming"))
        XCTAssertEqual(verdict(coming, rest: ["combing": -1.0]), .notSure)
        XCTAssertEqual(verdict(coming, rest: ["combing": -9.0]), .sure("coming"))
        // Once the answer can be "likely" at best, a rival four behind is not looked up any more
        let settled = [score("coming", 10, -0.2), score("coaming", 11, -5.0), score("combing", 20, -4.6, tokens: 2)]
        XCTAssertEqual(verdict(settled, rest: [:]), .likely("coming"))
        XCTAssertEqual(lookedUp, [])
    }

    func testLeaderMustBeASingleTokenWordAndLookUpsAreLimited() {
        var lookUps = 0
        let rest: (String) -> Double? = { _ in
            lookUps += 1
            return -20
        }
        // Only words the model spells in several pieces: no leader it knows as a word
        XCTAssertEqual(
            ModelWordJudge.verdict(scores: [score("chidden", 1, -0.1, tokens: 2), score("chilean", 2, -3, tokens: 2)], restOfWord: rest),
            .notSure
        )
        XCTAssertEqual(lookUps, 0)
        // Five longer rivals close by: more look-ups than a key press may wait for
        var crowded = [score("the", 1, -2.0)]
        for index in 0..<5 {
            crowded.append(score("rare\(index)", 10 + index, -2.0, tokens: 2))
        }
        // The ones looked up are far behind; the others are only known by an upper bound. That
        // is no longer "sure", and it is not "not sure" either: the leader is still the one word
        // the model clearly knows here.
        XCTAssertEqual(ModelWordJudge.verdict(scores: crowded, restOfWord: rest), .likely("the"))
        XCTAssertEqual(lookUps, ModelWordJudge.maximumFollowUps)
        // A rival that is looked up and is close still means "not sure"
        lookUps = 0
        XCTAssertEqual(ModelWordJudge.verdict(scores: crowded, restOfWord: { _ in
            lookUps += 1
            return -1
        }), .notSure)
        XCTAssertEqual(lookUps, 1)
    }

    /// A scorer whose answers and delays a test sets.
    private final class FixedScorer: NextWordScoring {
        var scores: [NextWordScore]?
        var delay: TimeInterval = 0
        var calls = 0
        var isReady = true
        var asking = WordAsking.plain
        /// How probable whole words are, and which of them were asked about.
        var words: [String: Double] = [:]
        var wordsAsked: [String] = []

        /// With an answer: "piece", and not "peace" or what was typed.
        init(answers: Bool = false) { if answers { answer() } }

        func answer() {
            scores = [("piece", 1, -0.0001), ("peace", 2, -11.5)].map {
                NextWordScore(word: $0.0, firstToken: $0.1, tokenCount: 1, firstTokenLogProbability: $0.2)
            }
            words = ["piece": -1, "peece": -20]
        }

        func wordLogProbability(of word: String, after textBefore: String, deadline: DispatchTime) -> Double? {
            wordsAsked.append(word)
            return words[word]
        }

        func firstTokenScores(of candidates: [String], after textBefore: String, deadline: DispatchTime) -> [NextWordScore]? {
            calls += 1
            if delay > 0 { Thread.sleep(forTimeInterval: delay) }
            return scores
        }

        func restOfWordLogProbability(of candidate: String, after textBefore: String, deadline: DispatchTime) -> Double? {
            nil
        }
    }

    /// Fails without: the look for a word in front, and with more than one asked for.
    func testJudgeNeedsAWordInFront() {
        let scorer = FixedScorer(answers: true)
        let judge = ModelWordJudge(scorer: scorer)
        XCTAssertEqual(judge.choose(among: ["piece", "peace"], after: "", insteadOf: "peece"), .unavailable)
        XCTAssertEqual(judge.choose(among: ["piece", "peace"], after: "- - ...", insteadOf: "peece"), .unavailable)
        XCTAssertEqual(scorer.calls, 0, "nothing to judge from: the model is not even asked")
        XCTAssertEqual(judge.choose(among: ["piece", "peace"], after: "biggest", insteadOf: "peece"), .sure("piece"))
        XCTAssertEqual(scorer.calls, 1)
        // One candidate is nothing to choose from
        XCTAssertEqual(judge.choose(among: ["piece"], after: "me the biggest", insteadOf: "peece"), .unavailable)
    }

    /// "cola" fits better than the other words close to "colab", and the model knows "colab" too. How far ahead a word has to be of
    /// what was typed is for the letters to say: a letter too many, letters swapped, a word of three letters.
    ///
    /// Fails without: the comparison with the word as it was typed, and each of the three leads.
    func testAWordTheModelKnowsStaysAsTyped() {
        let scorer = FixedScorer(), judge = ModelWordJudge(scorer: scorer)
        for asking in [WordAsking.plain, .inReply, .inReplyOfTheLargeReader] {
            scorer.asking = asking
            for (typed, meant, lead) in [("frmo", "from", 12.0), ("colab", "cola", 5), ("lihgt", "light", 2)] {
                for (ahead, comesIn) in [(lead - 0.1, false), (lead + 0.1, true)] {
                    scorer.words = [meant: -12.7, typed: -12.7 - ahead]
                    for (behind, verdict) in [(9, WordChoiceVerdict.sure(meant)), (asking.likelyMargin + 0.1, .likely(meant))] {
                        scorer.scores = [score(meant, 1, -0.01), score("other", 2, -0.01 - behind)]
                        XCTAssertEqual(
                            judge.choose(among: [meant, "other"], after: "open it in a", insteadOf: typed), comesIn ? verdict : .notSure,
                            "\(typed), \(ahead) ahead"
                        )
                    }
                    XCTAssertEqual(
                        judge.confirm(meant, after: "open it in a", insteadOf: typed), comesIn ? .sure(meant) : .notSure, "\(typed), \(ahead) ahead"
                    )
                }
            }
        }
    }

    /// A capital is no other word.
    func testANameIsNotComparedWithItselfInSmallLetters() {
        let scorer = FixedScorer(), judge = ModelWordJudge(scorer: scorer)
        scorer.asking = .inReply
        scorer.scores = [score("Kim", 1, -0.01), score("him", 2, -9)]
        XCTAssertEqual(judge.choose(among: ["Kim", "him"], after: "we had dinner with", insteadOf: "kim"), .sure("Kim"))
        XCTAssertEqual(scorer.wordsAsked, [])
    }

    /// A model finds "teh" likely too: it is not asked about a word that was a slip for certain.
    func testASettledSlipIsNotComparedWithTheTypedWord() {
        let scorer = FixedScorer(), judge = ModelWordJudge(scorer: scorer)
        scorer.scores = [score("the", 1, -0.01), score("tech", 2, -9)]
        scorer.words = ["the": -2, "teh": -2.1]
        XCTAssertEqual(judge.choose(among: ["the", "tech"], after: "we went to", insteadOf: "teh"), .notSure)
        scorer.wordsAsked = []
        XCTAssertEqual(judge.choose(among: ["the", "tech"], after: "we went to", insteadOf: nil), .sure("the"))
        XCTAssertEqual(scorer.wordsAsked, [])
    }

    func testWithoutAnAnswerAboutTheTypedWordTheJudgeGaveUp() {
        for words in [[:], ["cola": -12.7]] {
            let scorer = FixedScorer(), judge = ModelWordJudge(scorer: scorer)
            scorer.asking = .inReply
            scorer.scores = [score("cola", 1, -0.01), score("collar", 2, -9)]
            scorer.words = words
            XCTAssertEqual(judge.choose(among: ["cola", "collar"], after: "open it in a", insteadOf: "colab"), .gaveUp)
            let other = ModelWordJudge(scorer: scorer)
            XCTAssertEqual(other.confirm("cola", after: "open it in a", insteadOf: "colab"), .gaveUp)
        }
    }

    /// Only one word is close to "temprature", and only "sensible" to "ansible".
    ///
    /// Fails without: the question to the judge before such a word is changed.
    func testAWordWithOneCloseWordIsChangedOnlyIfTheJudgeDoesNotKnowIt() {
        final class Judge: WordChoiceJudge {
            var verdict = WordChoiceVerdict.notSure
            func choose(among candidates: [String], after textBefore: String, insteadOf typed: String?) -> WordChoiceVerdict { .notSure }
            func confirm(_ word: String, after textBefore: String, insteadOf typed: String) -> WordChoiceVerdict { verdict }
        }
        let judge = Judge(), probe = JudgeProbe(judge)
        let fixer = corrector(with: probe)
        let typed = "please check the room temprature", right = "please check the room temperature"
        XCTAssertEqual(fixed(typed, fixer), typed)
        XCTAssertEqual(probe.confirmed.map(\.candidates), [["temperature"]])
        XCTAssertEqual(probe.confirmed.first?.textBefore, "please check the room")
        XCTAssertEqual(probe.confirmed.first?.typed, "temprature")
        for verdict in [WordChoiceVerdict.sure("temperature"), .unavailable, .gaveUp] {
            judge.verdict = verdict
            XCTAssertEqual(fixed(typed, fixer), right)
        }

        // Nobody is asked about the hand-made table, a capital, a correct word, or for a first look
        probe.forgetAll()
        judge.verdict = .notSure
        XCTAssertEqual(fixed("we were all there definately", fixer), "we were all there definitely")
        XCTAssertEqual(fixed("what is the capital of france", fixer), "what is the capital of France")
        XCTAssertEqual(fixed("we went for a long walk", fixer), "we went for a long walk")
        XCTAssertTrue(fixer.wouldCorrectTrailingSpan(in: typed, allowFieldStartCapitalization: false))
        // And not while a sentence is cleaned for a model, which reads all of it
        XCTAssertEqual(fixer.applyLiveCorrectionsToSentence(typed + " "), "Please check the room temperature ")
        XCTAssertEqual(probe.confirmed.count, 0)
    }

    func testAfterNoAnswerTheJudgeIsNotAskedAgainForAWhile() {
        let scorer = FixedScorer()
        let judge = ModelWordJudge(scorer: scorer, timeLimit: 0.08, pauseAfterFailure: 0.3)
        // Asked, and no answer: the judge gave up
        XCTAssertEqual(judge.choose(among: ["piece", "peace"], after: "me the biggest", insteadOf: "peece"), .gaveUp)
        XCTAssertEqual(scorer.calls, 1)
        // The server answers again, but nothing is sent while the pause lasts. Nobody is asked
        // and nobody waits, which is "unavailable"
        scorer.answer()
        XCTAssertEqual(judge.choose(among: ["piece", "peace"], after: "me the biggest", insteadOf: "peece"), .unavailable)
        XCTAssertEqual(scorer.calls, 1)
        Thread.sleep(forTimeInterval: 0.35)
        XCTAssertEqual(judge.choose(among: ["piece", "peace"], after: "me the biggest", insteadOf: "peece"), .sure("piece"))
        XCTAssertEqual(scorer.calls, 2)
    }

    /// A Mac that is too slow for the model: each question it does not answer in time costs a wait.
    ///
    /// Fails without: the longer pause after a second failure in a row, its limit, and the end of the row with an answer.
    func testThePauseGrowsWithEveryFailureInARow() {
        let first = ModelWordJudge.defaultPauseAfterFailure
        XCTAssertEqual([1, 2, 3, 4, 50].map { ModelWordJudge.pause(afterFailuresInARow: $0, first: first) }, [10, 60, 360, 360, 360])

        let scorer = FixedScorer(), judge = ModelWordJudge(scorer: scorer, pauseAfterFailure: 0.05)
        func verdict(after seconds: TimeInterval = 0, answers: Bool = false) -> WordChoiceVerdict {
            Thread.sleep(forTimeInterval: seconds)
            if answers { scorer.answer() } else { scorer.scores = nil }
            return judge.choose(among: ["piece", "peace"], after: "me the biggest", insteadOf: "peece")
        }
        XCTAssertEqual(verdict(), .gaveUp)
        XCTAssertEqual(verdict(after: 0.06), .gaveUp, "asked again after the short pause")
        XCTAssertEqual(verdict(after: 0.06, answers: true), .unavailable, "the second pause is longer")
        XCTAssertEqual(verdict(after: 0.25, answers: true), .sure("piece"))
        // That was in time: the next failure is a first one
        XCTAssertEqual(verdict(), .gaveUp)
        XCTAssertEqual(verdict(after: 0.06, answers: true), .sure("piece"))
    }

    /// Somebody takes the faster model because the other one is too slow here: it is asked at once.
    ///
    /// Fails without: the end of a pause with another start of the server.
    func testAnotherStartOfTheServerEndsThePause() {
        StubServer.reset { _ in .failure(.cannotConnectToHost) }
        var key = "the first start"
        let judge = ModelWordJudge(scorer: LlamaNextWordScorer(
            endpoint: { LlamaNextWordScorer.Endpoint(port: 18999, apiKey: key) }, protocolClasses: [StubServer.self]
        ), timeLimit: 5)
        func ask() -> WordChoiceVerdict { judge.choose(among: fourWords, after: "she cut the cake and gave me the biggest", insteadOf: "peece") }
        XCTAssertEqual(ask(), .gaveUp)
        StubServer.reset(Self.friendlyServer)
        XCTAssertEqual(ask(), .unavailable)
        key = "another start"
        XCTAssertEqual(ask(), .sure("piece"))
    }

    func testAnswerThatComesAfterTheLimitIsNotUsed() {
        let scorer = FixedScorer(answers: true)
        scorer.delay = 0.06
        let judge = ModelWordJudge(scorer: scorer, timeLimit: 0.02, pauseAfterFailure: 0)
        XCTAssertEqual(judge.choose(among: ["piece", "peace"], after: "me the biggest", insteadOf: "peece"), .gaveUp)
        scorer.delay = 0
        XCTAssertEqual(judge.choose(among: ["piece", "peace"], after: "me the biggest", insteadOf: "peece"), .sure("piece"))
    }

    // MARK: - What the judge is given

    func testSentenceInFrontOfTheWord() {
        func front(_ text: String, _ word: String) -> String? {
            WordChoiceContext.sentenceInFront(ofTrailingWord: word, in: text)
        }
        XCTAssertEqual(front("she cut the cake and gave me the biggest peece", "peece"), "she cut the cake and gave me the biggest")
        // Earlier sentences and lines stay behind
        XCTAssertEqual(front("My back is killing me. Is there anything to recieve", "recieve"), "Is there anything to")
        XCTAssertEqual(front("She said \"no way!\" and then we left for the paek", "paek"), "and then we left for the")
        XCTAssertEqual(front("first line\nsecond line of the peece", "peece"), "second line of the")
        // An abbreviation does not end the sentence
        XCTAssertEqual(front("bring fruit, e.g. a ripe paer", "paer"), "bring fruit, e.g. a ripe")
        // Nothing to judge from: first word of the text or line, or glued to a quote
        XCTAssertNil(front("peece", "peece"))
        XCTAssertNil(front("the list:\npeece", "peece"))
        XCTAssertNil(front("he called it a \"peece", "peece"))
        XCTAssertNil(front("Done. peece", "peece"))
        XCTAssertNil(front("something else", "peece"))
        // Of a very long sentence only the end
        let long = (1...40).map { "w\($0)" }.joined(separator: " ")
        let kept = front(long + " peece", "peece")
        XCTAssertEqual(kept, (17...40).map { "w\($0)" }.joined(separator: " "))
        XCTAssertEqual(ModelWordJudge.wordCount(kept ?? ""), WordChoiceContext.maximumWords)
    }

    // MARK: - The request to the local server

    /// Answers the scorer's requests inside the test process: no socket, no server.
    private final class StubServer: URLProtocol {
        indirect enum Reply {
            case json(status: Int, body: String)
            case failure(URLError.Code)
            case silence
            /// The reply after this many seconds: a server that is busy or slow
            case after(TimeInterval, Reply)
        }

        struct Seen {
            let url: URL
            let authorization: String?
            let body: [String: Any]
        }

        private static let lock = NSLock()
        nonisolated(unsafe) private static var handler: (Seen) -> Reply = { _ in .silence }
        nonisolated(unsafe) private static var seen: [Seen] = []

        static func reset(_ newHandler: @escaping (Seen) -> Reply) {
            lock.lock(); defer { lock.unlock() }
            handler = newHandler
            seen = []
        }

        static var requests: [Seen] {
            lock.lock(); defer { lock.unlock() }
            return seen
        }

        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

        override func startLoading() {
            var data = request.httpBody ?? Data()
            if let stream = request.httpBodyStream {
                stream.open()
                var buffer = [UInt8](repeating: 0, count: 4096)
                while stream.hasBytesAvailable {
                    let count = stream.read(&buffer, maxLength: buffer.count)
                    if count <= 0 { break }
                    data.append(buffer, count: count)
                }
                stream.close()
            }
            let item = Seen(
                url: request.url!,
                authorization: request.value(forHTTPHeaderField: "Authorization"),
                body: ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any]) ?? [:]
            )
            Self.lock.lock()
            Self.seen.append(item)
            let reply = Self.handler(item)
            Self.lock.unlock()

            send(reply)
        }

        private func send(_ reply: Reply) {
            switch reply {
            case .json(let status, let body):
                let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: Data(body.utf8))
                client?.urlProtocolDidFinishLoading(self)
            case .failure(let code):
                client?.urlProtocol(self, didFailWithError: URLError(code))
            case .silence:
                break // a server that has accepted the request and says nothing
            case .after(let seconds, let later):
                Thread.sleep(forTimeInterval: seconds)
                send(later)
            }
        }

        override func stopLoading() {}
    }

    private static let tokens: [String: [Int]] = [
        " piece": [6347], " peace": [8118], " pence": [135253], " peeve": [78207, 560]
    ]

    /// A server that tokenizes four words and finds "piece" overwhelmingly probable.
    private static func friendlyServer(_ seen: StubServer.Seen) -> StubServer.Reply {
        if seen.url.path == "/tokenize" {
            let ids = tokens[seen.body["content"] as? String ?? ""] ?? [99]
            return .json(status: 200, body: "{\"tokens\":\(ids)}")
        }
        if seen.body["post_sampling_probs"] as? Bool == true {
            return .json(status: 200, body: """
            {"completion_probabilities":[{"id":6347,"token":" piece","prob":0.9999,"top_probs":[
            {"id":6347,"token":" piece","prob":0.99993},{"id":8118,"token":" peace","prob":0.00001},
            {"id":78207,"token":" pee","prob":0.00005},{"id":135253,"token":" pence","prob":0.00001}]}]}
            """)
        }
        let known: [Int: Double] = [560: -7.4757, 6347: -0.0001]
        let forced = Int((seen.body["logit_bias"] as? [[Double]])?.first?.first ?? 0), logprob = known[forced, default: -20]
        return .json(status: 200, body: """
        {"completion_probabilities":[{"id":\(forced),"token":"ve","logprob":\(logprob),"top_logprobs":[{"id":1,"token":",","logprob":-1.45}]}]}
        """)
    }

    private func stubbedScorer(port: Int = 18999, key: String = "test-key", asking: WordAsking = .plain) -> LlamaNextWordScorer {
        LlamaNextWordScorer(
            endpoint: { LlamaNextWordScorer.Endpoint(port: port, apiKey: key, asking: asking) },
            protocolClasses: [StubServer.self]
        )
    }

    private let fourWords = ["piece", "peace", "pence", "peeve"]

    func testRequestHoldsTheSentenceInFrontAndNothingElse() throws {
        StubServer.reset(Self.friendlyServer)
        let scorer = stubbedScorer()
        let deadline = DispatchTime.now() + 5
        let sentence = "she cut the cake and gave me the biggest"
        let scores = try XCTUnwrap(scorer.firstTokenScores(of: fourWords, after: sentence, deadline: deadline))

        XCTAssertEqual(scores.map(\.word), fourWords)
        XCTAssertEqual(scores.map(\.firstToken), [6347, 8118, 135253, 78207])
        XCTAssertEqual(scores.map(\.tokenCount), [1, 1, 1, 2])
        XCTAssertEqual(scores[0].firstTokenLogProbability, log(0.99993), accuracy: 1e-9)
        XCTAssertEqual(scores[1].firstTokenLogProbability, log(0.00001), accuracy: 1e-9)

        let requests = StubServer.requests
        XCTAssertEqual(requests.map(\.url.path), ["/tokenize", "/tokenize", "/tokenize", "/tokenize", "/completion"])
        for request in requests {
            XCTAssertEqual(request.url.host, "127.0.0.1")
            XCTAssertEqual(request.url.port, 18999)
            XCTAssertEqual(request.authorization, "Bearer test-key")
        }
        let completion = try XCTUnwrap(requests.last?.body)
        // The sentence as it stands, as a plain prompt: no chat format, no instructions, and one
        // token to evaluate. The typed word itself is not in it.
        XCTAssertEqual(completion["prompt"] as? String, sentence)
        XCTAssertEqual(completion["n_predict"] as? Int, 1)
        XCTAssertEqual(completion["top_k"] as? Int, 4)
        XCTAssertEqual(completion["n_probs"] as? Int, 4)
        XCTAssertEqual((completion["logit_bias"] as? [[Double]])?.map { Int($0[0]) }, [6347, 8118, 135253, 78207])
        XCTAssertNil(completion["messages"])
        XCTAssertFalse(String(describing: completion).contains("peece"))

        // Asked again, the words are not looked up again
        XCTAssertNotNil(scorer.firstTokenScores(of: fourWords, after: "After the war they signed the", deadline: deadline))
        XCTAssertEqual(StubServer.requests.count, 6)

        // The rest of a longer word: its first token goes after the sentence, the next is forced
        XCTAssertEqual(
            try XCTUnwrap(scorer.restOfWordLogProbability(of: "peeve", after: sentence, deadline: deadline)),
            -7.4757, accuracy: 1e-9
        )
        let followUp = try XCTUnwrap(StubServer.requests.last?.body)
        XCTAssertEqual((followUp["prompt"] as? [Any])?.first as? String, sentence)
        XCTAssertEqual((followUp["prompt"] as? [Any])?.last as? Int, 78207)
        XCTAssertEqual((followUp["logit_bias"] as? [[Double]])?.map { Int($0[0]) }, [560])
        XCTAssertEqual(scorer.restOfWordLogProbability(of: "piece", after: sentence, deadline: deadline), 0)
    }

    /// The reader goes on with a reply that begins with the sentence. The word as typed is not in it either.
    func testAModelIsAskedInItsOwnWay() throws {
        StubServer.reset(Self.friendlyServer)
        let scorer = stubbedScorer(asking: .inReply)
        let deadline = DispatchTime.now() + 5
        XCTAssertNotNil(scorer.firstTokenScores(of: fourWords, after: "the biggest", deadline: deadline))
        let asked = "<|im_start|>user\n<|im_end|>\n<|im_start|>assistant\nthe biggest"
        XCTAssertEqual(StubServer.requests.last?.body["prompt"] as? String, asked)
        XCTAssertNotNil(scorer.restOfWordLogProbability(of: "peeve", after: "the biggest", deadline: deadline))
        XCTAssertEqual((StubServer.requests.last?.body["prompt"] as? [Any])?.first as? String, asked)
    }

    /// The whole word: every one of its tokens is forced, the first one too.
    ///
    /// Fails without: the first token in the sum, or the tokens in front of the one that is asked about.
    func testHowProbableAWholeWordIs() throws {
        StubServer.reset { seen in
            seen.url.path == "/tokenize" ? Self.friendlyServer(seen) : .json(status: 200, body: "{\"completion_probabilities\":[{\"id\":560,\"logprob\":-7}]}")
        }
        let scorer = stubbedScorer(asking: .inReply)
        XCTAssertNil(scorer.wordLogProbability(of: "peeve", after: "the biggest", deadline: .now() + 5), "an answer about another token")
        StubServer.reset { seen in
            guard seen.url.path == "/completion" else { return Self.friendlyServer(seen) }
            let token = Int(((seen.body["logit_bias"] as? [[Double]])?.first?.first) ?? 0)
            return .json(status: 200, body: "{\"completion_probabilities\":[{\"id\":\(token),\"logprob\":\(token == 560 ? -0.5 : -7)}]}")
        }
        XCTAssertEqual(try XCTUnwrap(scorer.wordLogProbability(of: "peeve", after: "the biggest", deadline: .now() + 5)), -7.5, accuracy: 1e-9)
        let prompts = StubServer.requests.filter { $0.url.path == "/completion" }.map { ($0.body["prompt"] as? [Any]) ?? [] }
        let asked = WordAsking.inReply.opening + "the biggest"
        XCTAssertEqual(prompts.map { $0.first as? String }, [asked, asked])
        XCTAssertEqual(prompts.map { $0.dropFirst().compactMap { $0 as? Int } }, [[], [78207]])
    }

    /// Each model is believed from its own margins on.
    func testTheMarginsAreThoseOfTheModel() {
        let scorer = FixedScorer(), judge = ModelWordJudge(scorer: scorer)
        func verdict(behind: Double, _ asking: WordAsking) -> WordChoiceVerdict {
            scorer.asking = asking
            scorer.scores = [score("then", 1, -0.01), score("than", 2, -0.01 - behind)]
            scorer.words = ["then": -2, "thn": -20]
            return judge.choose(among: ["then", "than"], after: "me the biggest", insteadOf: "thn")
        }
        for asking in [WordAsking.plain, .inReply] {
            XCTAssertEqual(verdict(behind: asking.sureMargin + 0.01, asking), .sure("then"))
            XCTAssertEqual(verdict(behind: asking.sureMargin - 0.01, asking), .likely("then"))
            XCTAssertEqual(verdict(behind: asking.likelyMargin + 0.01, asking), .likely("then"))
            XCTAssertEqual(verdict(behind: asking.likelyMargin - 0.01, asking), .notSure)
        }
        XCTAssertEqual(verdict(behind: 6, .plain), .likely("then"))
        XCTAssertEqual(verdict(behind: 6, .inReply), .sure("then"))
    }

    func testJudgeWithTheLocalServerDecidesBetweenTheWords() {
        StubServer.reset(Self.friendlyServer)
        let judge = ModelWordJudge(scorer: stubbedScorer(), timeLimit: 5, pauseAfterFailure: 0)
        XCTAssertEqual(judge.choose(among: fourWords, after: "she cut the cake and gave me the biggest", insteadOf: "peece"), .sure("piece"))
    }

    func testRequestsNeverGoThroughAProxy() {
        // A system proxy or a proxy script could hand a loopback request, and with it the
        // sentence, to another machine. The session must carry an empty proxy table of its own.
        let session = stubbedScorer().session
        let proxies = session.configuration.connectionProxyDictionary
        XCTAssertNotNil(proxies, "no proxy table of its own: the system's proxies would apply")
        XCTAssertEqual(proxies?.count, 0)
        // And nothing is kept: no cache, no cookies
        XCTAssertNil(session.configuration.urlCache)
        XCTAssertNil(session.configuration.httpCookieStorage)
    }

    /// A busy Mac wakes the thread that waits too late. That is not the judge's doing, and it does not happen every time: a
    /// test of the limit may try again, and holds the judge to it once.
    private static let triesOnABusyMac = 8

    func testSlowServerNeverHoldsAKeyPressLongerThanTheLimit() {
        let limit = ModelWordJudge.defaultTimeLimit
        var probe = JudgeProbe(ScriptedJudge { _, _ in .notSure }), fixer = corrector(with: nil), result = "", took = 0.0
        for _ in 1...Self.triesOnABusyMac {
            StubServer.reset { _ in .silence }
            probe = JudgeProbe(ModelWordJudge(scorer: stubbedScorer()))
            fixer = corrector(with: probe)
            // The spell checker's own first start is not what is timed here
            XCTAssertEqual(fixed("we went for a long walk", fixer), "we went for a long walk")
            XCTAssertTrue(probe.all.isEmpty)
            let start = Date()
            result = fixed(war, fixer)
            took = Date().timeIntervalSince(start)
            if took < limit + 0.12, (probe.last?.milliseconds ?? .infinity) / 1000 < limit + 0.03 { break }
        }

        // The wait for the model ends at the limit, and this word is left as typed, because its letters
        // leave a doubt: nothing is lost, nothing is thrown, and nothing is typed behind the keys
        // pressed while waiting. (Without a model this sentence would be corrected.)
        XCTAssertEqual(result, war)
        XCTAssertLessThan(took, limit + 0.12)
        let waited = (probe.last?.milliseconds ?? .infinity) / 1000
        XCTAssertGreaterThan(waited, ModelWordJudge.defaultTimeLimit * 0.8, "it did wait for the server")
        XCTAssertLessThan(waited, ModelWordJudge.defaultTimeLimit + 0.03, "and gave up at the limit")
        XCTAssertEqual(probe.last?.verdict, .gaveUp)
        let sent = StubServer.requests.count
        XCTAssertEqual(sent, 1)

        // The next words do not wait at all, and nothing is sent after the request that hung.
        // Nobody waited for them, so they are decided as without a model.
        XCTAssertEqual(fixed(war, fixer), "after the war they finally signed the peace")
        XCTAssertLessThan(probe.last?.milliseconds ?? .infinity, 5)
        XCTAssertEqual(probe.last?.verdict, .unavailable)
        XCTAssertEqual(fixed(cake, fixer), fixed(cake, corrector(with: nil)))
        XCTAssertEqual(StubServer.requests.count, sent)
    }

    func testTimeLimitIsForAllRequestsOfOneDecisionTogether() {
        // Every single answer comes inside the limit, after 60 ms. A decision needs five of them
        // here (four words to look up, then the question), and the limit holds for all of them
        // together: the wait ends during the second one.
        var verdict = WordChoiceVerdict.notSure, seconds = 0.0
        for _ in 1...Self.triesOnABusyMac {
            StubServer.reset { seen in .after(0.06, Self.friendlyServer(seen)) }
            let judge = ModelWordJudge(scorer: stubbedScorer(), pauseAfterFailure: 0)
            let start = DispatchTime.now().uptimeNanoseconds
            verdict = judge.choose(among: fourWords, after: "she cut the cake and gave me the biggest", insteadOf: "peece")
            seconds = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000_000
            if seconds < ModelWordJudge.defaultTimeLimit + 0.02 { break }
            Thread.sleep(forTimeInterval: 0.06) // the answer nobody waits for
        }
        XCTAssertEqual(verdict, .gaveUp)
        XCTAssertGreaterThan(seconds, ModelWordJudge.defaultTimeLimit * 0.8)
        XCTAssertLessThan(seconds, ModelWordJudge.defaultTimeLimit + 0.02, "the second answer alone would come after 120 ms")
        XCTAssertLessThanOrEqual(StubServer.requests.count, 2, "the question itself was never sent")
        // Let the stub finish the answer nobody waits for any more
        Thread.sleep(forTimeInterval: 0.06)
    }

    func testServerThatIsDownOrBrokenGivesNoAnswer() {
        let question = "she cut the cake and gave me the biggest"
        func verdict(_ handler: @escaping (StubServer.Seen) -> StubServer.Reply) -> WordChoiceVerdict {
            StubServer.reset(handler)
            return ModelWordJudge(scorer: stubbedScorer(), timeLimit: 5, pauseAfterFailure: 0)
                .choose(among: fourWords, after: question, insteadOf: "peece")
        }
        // Nothing listening
        XCTAssertEqual(verdict { _ in .failure(.cannotConnectToHost) }, .gaveUp)
        XCTAssertEqual(verdict { _ in .failure(.networkConnectionLost) }, .gaveUp)
        // Wrong key, or a server that fails
        XCTAssertEqual(verdict { _ in .json(status: 401, body: "{\"error\":\"Invalid API Key\"}") }, .gaveUp)
        XCTAssertEqual(verdict { _ in .json(status: 500, body: "{}") }, .gaveUp)
        // Not JSON, and JSON of another shape
        XCTAssertEqual(verdict { _ in .json(status: 200, body: "<html>") }, .gaveUp)
        XCTAssertEqual(verdict { seen in
            seen.url.path == "/tokenize" ? Self.friendlyServer(seen) : .json(status: 200, body: "{\"content\":\" piece\"}")
        }, .gaveUp)
        // An answer about other tokens than the ones asked about (a server that ignores the bias)
        XCTAssertEqual(verdict { seen in
            seen.url.path == "/tokenize" ? Self.friendlyServer(seen) : .json(status: 200, body: """
            {"completion_probabilities":[{"id":5,"prob":0.6,"top_probs":[{"id":5,"token":" the","prob":0.6},{"id":6347,"token":" piece","prob":0.4}]}]}
            """)
        }, .gaveUp)
        // Probabilities that do not add up to everything there was to choose from
        XCTAssertEqual(verdict { seen in
            seen.url.path == "/tokenize" ? Self.friendlyServer(seen) : .json(status: 200, body: """
            {"completion_probabilities":[{"id":6347,"prob":0.2,"top_probs":[{"id":6347,"token":" piece","prob":0.2}]}]}
            """)
        }, .gaveUp)

        // The fixer on top of such a judge leaves the word it asked about as typed, where its letters leave
        // a doubt, and decides the following ones as without a model, without asking again for a while
        StubServer.reset { _ in .failure(.cannotConnectToHost) }
        let fixer = corrector(with: ModelWordJudge(scorer: stubbedScorer()))
        XCTAssertEqual(fixed(war, fixer), war)
        let sent = StubServer.requests.count
        XCTAssertEqual(fixed(war, fixer), "after the war they finally signed the peace")
        XCTAssertEqual(fixed(cake, fixer), fixed(cake, corrector(with: nil)))
        XCTAssertEqual(StubServer.requests.count, sent)
    }

    func testNothingIsSentWhenTheAppsServerIsNotRunning() {
        StubServer.reset(Self.friendlyServer)
        var running = false
        let scorer = LlamaNextWordScorer(
            endpoint: { running ? LlamaNextWordScorer.Endpoint(port: 18999, apiKey: "test-key") : nil },
            protocolClasses: [StubServer.self]
        )
        let judge = ModelWordJudge(scorer: scorer)
        XCTAssertEqual(judge.choose(among: fourWords, after: "she cut the cake and gave me the biggest", insteadOf: "peece"), .unavailable)
        XCTAssertNil(scorer.firstTokenScores(of: fourWords, after: "she cut the cake and gave me the biggest", deadline: .now() + 1))
        XCTAssertTrue(StubServer.requests.isEmpty)
        // Having nobody to ask is not a failure: once the server runs (or has finished the
        // sentence it was proofreading), the very next word is asked about.
        running = true
        XCTAssertEqual(judge.choose(among: fourWords, after: "she cut the cake and gave me the biggest", insteadOf: "peece"), .sure("piece"))
    }

    @MainActor
    func testOnlyTheAppsOwnRunningServerWithTheMeasuredModelIsAsked() {
        // A manager that has started nothing has nowhere to send a sentence, whatever is
        // listening on its port.
        let stateFolder = TestStateFolder(named: "writeright-judge-test")
        defer { stateFolder.remove() }
        let manager = LlamaServerManager(
            port: AppSettings.defaultServerPort + 2,
            modelPath: "/nonexistent/writeright-gemma3-270m-gec-Q4_K_M.gguf",
            binaryPath: "/nonexistent/llama-server",
            stateDirectory: stateFolder.path
        )
        XCTAssertNil(manager.wordJudgeEndpoint)
        XCTAssertTrue(LlamaServerManager.isMeasuredJudgeModel(path: "/models/writeright-gemma3-270m-gec-Q4_K_M.gguf"))
        XCTAssertFalse(LlamaServerManager.isMeasuredJudgeModel(path: "/models/gemma-3-1b-it-Q4_K_M.gguf"))
        XCTAssertFalse(LlamaServerManager.isMeasuredJudgeModel(path: "/writeright-gemma3-270m-gec/other-model.gguf"))

        // The rule on its own: a running server of the app's, with a key, and the measured model
        let measured = "/models/writeright-gemma3-270m-gec-Q4_K_M.gguf"
        func endpoint(serving: Bool, key: String, model: String) -> Int? {
            LlamaServerManager.wordJudgeEndpoint(isServing: serving, port: 18999, apiKey: key, modelPath: model)?.port
        }
        XCTAssertEqual(endpoint(serving: true, key: "k", model: measured), 18999)
        XCTAssertEqual(
            LlamaServerManager.wordJudgeEndpoint(isServing: true, port: 18999, apiKey: "k", modelPath: measured)?.apiKey, "k"
        )
        // Not serving: starting, stopped, or Apple Intelligence chosen as the engine
        XCTAssertNil(endpoint(serving: false, key: "k", model: measured))
        // Another model, on which the confidence rule was never measured
        XCTAssertNil(endpoint(serving: true, key: "k", model: "/models/gemma-3-1b-it-Q4_K_M.gguf"))
        XCTAssertNil(endpoint(serving: true, key: "", model: measured))
    }
}
