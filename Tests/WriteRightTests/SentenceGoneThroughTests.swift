import XCTest
@testable import WriteRightCore

/// A sentence that is checked after every word is read by the typo fixer from where it changed.
final class SentenceGoneThroughTests: XCTestCase {
    private func cleaned(_ text: String, by fixer: FastTypoCorrector, keeping words: Set<String> = []) -> String {
        fixer.applyLiveCorrectionsToSentence(text, personalDictionary: words)
    }

    /// Whatever was looked at before, the answer is the one a new fixer gives.
    ///
    /// Fails without: going back to the last word that is still the same, with the text it became
    /// and with the Caps-Lock streak there.
    func testTheAnswerIsTheSameAsFromTheBeginning() {
        let steps = [
            "teh ", "teh boxes ", "teh boxes adn ", "teh boxes adn lids ", "teh boxes adn lids. ",
            "teh boxes adn lids. i ", // a sentence begins, and "i" gets its capital
            "teh boxes adn", "teh boxes a", "teh boxs adn lids ", // going back, and changing a word in front
            "ARE ", "ARE YOU ", "ARE YOU DONE ", "ARE YOU DONE OR NOT ", "ARE YOU here OR NOT ", "ARE ",
            "", "we want o tpackge it ", "we want o tpackge it tonigth, adn then ",
            "the peece ", "the peece of cake ", "the peece of cake adn tea ",
        ]
        let fixer = FastTypoCorrector()
        for text in steps + steps.reversed() {
            XCTAssertEqual(cleaned(text, by: fixer), cleaned(text, by: FastTypoCorrector()), text)
        }
    }

    /// Fails without: starting again when the words that stay as they are have changed.
    func testAWordThatWasJustLearnedIsLeftAlone() {
        let fixer = FastTypoCorrector()
        XCTAssertEqual(cleaned("Then teh box ", by: fixer), "Then the box ")
        XCTAssertEqual(cleaned("Then teh box ", by: fixer, keeping: ["teh"]), "Then teh box ")
        XCTAssertEqual(cleaned("Then teh box ", by: fixer), "Then the box ")
        fixer.ignoreForSession("teh")
        XCTAssertEqual(cleaned("Then teh box ", by: fixer), "Then teh box ")
    }

    /// The model may have been busy when a word was in doubt. The next check asks again.
    ///
    /// Fails without: keeping nothing from a word in doubt on.
    func testAWordInDoubtIsAskedAboutAgain() {
        let probe = JudgeProbe(ScriptedJudge { _, _ in .gaveUp })
        let fixer = FastTypoCorrector()
        fixer.wordJudge = probe
        XCTAssertEqual(cleaned("we ate a peece ", by: fixer), "We ate a peece ")
        XCTAssertEqual(probe.all.count, 1)
        _ = cleaned("we ate a peece of ", by: fixer)
        XCTAssertEqual(probe.all.count, 2)

        fixer.wordJudge = ScriptedJudge { candidates, _ in candidates.contains("piece") ? .sure("piece") : .notSure }
        XCTAssertEqual(cleaned("we ate a peece of cake ", by: fixer), "We ate a piece of cake ")
    }
}
