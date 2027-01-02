import XCTest
@testable import WriteRightCore

// Whose capital it is (`GrammarGuard.capitalsToKeep`). All sentences are made up.

final class GrammarGuardCapitalsTests: XCTestCase {
    /// "he left his keys i": the instant fixer makes "I" of it. What comes in for that is no word I any more.
    ///
    /// Fails without: `capitalsToKeep` in `replaced` and in `joined`.
    func testTheCapitalOfTheWordIStaysBehind() {
        for (typed, right) in [
            ("he left his keys I the kitchen", "he left his keys in the kitchen"),
            ("we waited I the car", "we waited in the car"),
            ("when I rains we stay home", "when it rains we stay home"),
            ("he told I that it was late", "he told me that it was late"),
            ("he felt I'll yesterday", "he felt ill yesterday"),
            ("he felt I\u{2019}ll yesterday", "he felt ill yesterday"),
            ("the cat is I n the garden", "the cat is in the garden"),
            // A letter by itself
            ("we had I nice day", "we had a nice day"),
            ("it was A apple", "it was an apple"),
            ("we met A the park", "we met at the park"),
        ] {
            XCTAssertEqual(SureModel.review(typed, right, [:]).text, right)
        }
    }

    /// Apple Intelligence and the models nobody has measured say "me" for "I" as well.
    ///
    /// Fails without: `capitalsToKeep` in `judgeChange` and in `judge` (two words that are one).
    func testNorWithAnotherModel() {
        for (typed, right) in [
            ("between you and I it was fine", "between you and me it was fine"), ("they told I about the plan", "they told me about the plan"),
            ("the cat is I n the garden", "the cat is in the garden"),
        ] {
            for latitude in [GrammarGuard.Latitude.strict, .wide, .measuredLarger, .measuredSmall] {
                XCTAssertEqual(GrammarGuard.offer(original: typed, proposed: right, personalDictionary: [], latitude: latitude), right)
            }
        }
    }

    /// Fails without: the start of a sentence, the quotation and the model's own capital in `capitalsToKeep`.
    func testWhereASentenceBeginsTheWordKeepsOne() {
        for (typed, reply, right) in [
            ("I the kitchen it is cold", "In the kitchen it is cold", "In the kitchen it is cold"),
            ("I the kitchen it is cold", "in the kitchen it is cold", "In the kitchen it is cold"),
            ("We went out. I the evening it snows", "We went out. in the evening it snows", "We went out. In the evening it snows"),
            ("We went out.\nA the park it snows", "We went out.\nat the park it snows", "We went out.\nAt the park it snows"),
            // The model takes it for the beginning of one
            ("Note: I the kitchen it is cold", "Note: In the kitchen it is cold", "Note: In the kitchen it is cold"),
            ("he said \"I the kitchen it is cold\"", "he said \"in the kitchen it is cold\"", "he said \"In the kitchen it is cold\""),
        ] {
            XCTAssertEqual(SureModel.review(typed, reply, [:]).text, right)
        }
    }

    /// A word that was typed with a capital of its place, or of the writer, hands it on. And the words that always have one get it.
    ///
    /// Fails when: every capital in the middle of a sentence is dropped.
    func testEveryOtherCapitalGoesOver() {
        for (typed, reply, right) in [
            ("Teh shop is closed", "the shop is closed", "The shop is closed"),
            ("we went Their yesterday", "we went there yesterday", "we went There yesterday"),
            ("we leave on A monday", "we leave on a Monday", "we leave on A Monday"),
            ("yesterday i was late", "yesterday I was late", "yesterday I was late"),
            // Still the word I, although the model wrote it small
            ("yesterday Im going home", "yesterday i'm going home", "yesterday I'm going home"),
            ("yesterday Ive been home", "yesterday i\u{2019}ve been home", "yesterday I've been home"),
        ] {
            XCTAssertEqual(SureModel.review(typed, reply, [:]).text, right)
        }
    }

    /// The first word changes its place, or another one comes in front of it. Each of the two is written for the place it has now.
    func testAFirstWordThatMoves() {
        for (typed, right) in [
            ("Where I can go", "Where can I go"), ("What it is", "What is it"), ("Is raining today", "It is raining today"), ("The the shop is closed", "The shop is closed"),
        ] {
            let offered = SureModel.review(typed, right, [:]).text
            XCTAssertTrue([typed, right].contains(offered), offered)
        }
    }
}
