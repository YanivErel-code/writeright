import XCTest
@testable import WriteRightCore

/// "Never changed again" for a word of the dictionary, in the shapes a word is typed in: with a
/// possessive ending, in capitals, and when the model rewrites the words around it.
final class PersonalWordsTests: XCTestCase {
    private let dictionary: Set<String> = ["bnext", "teh"]

    private func typist() -> Typist {
        Typist(settings: AppSettings(defaults: MemoryDefaults()))
    }

    func testAWordIsKnownInTheShapesItIsTypedIn() {
        for token in ["bnext", "Bnext", "BNEXT", "bnext,", "(bnext)", "bnext.", "bnext's", "Bnext\u{2019}s", "BNEXT'S", "\u{201C}bnext\u{201D}"] {
            XCTAssertEqual(PersonalWords.word(in: token, of: dictionary), "bnext", token)
        }
        for token in ["next", "bnexts", "bnext-based", "abnext", "", "'", "s", "'s"] {
            XCTAssertNil(PersonalWords.word(in: token, of: dictionary), token)
        }
        XCTAssertEqual(PersonalWords.found(in: "Bnext and bnext's, then teh. Next!", of: dictionary), ["bnext": 2, "teh": 1])

        XCTAssertTrue(PersonalWords.areKept(from: "bnext", in: "Bnext", of: dictionary))
        XCTAssertTrue(PersonalWords.areKept(from: "is it bnext", in: "Is it bnext?", of: dictionary))
        XCTAssertTrue(PersonalWords.areKept(from: "no word of it", in: "anything at all", of: dictionary))
        XCTAssertFalse(PersonalWords.areKept(from: "bnext's", in: "next's", of: dictionary))
        XCTAssertFalse(PersonalWords.areKept(from: "TEH", in: "the", of: dictionary))
        XCTAssertFalse(PersonalWords.areKept(from: "bnext bnext", in: "bnext next", of: dictionary), "as often as before")
    }

    /// Many text fields put a curly apostrophe in where the key types a straight one, and a
    /// terminal or a browser leaves the straight one standing. A word learned in one of them is
    /// left alone in the other.
    ///
    /// Fails without: `dictionaryForm` in `RejectionMemory.learnableWord`.
    func testAWordLearnedWithACurlyApostropheIsLeftAloneWithAStraightOne() {
        // Before it is learned, the fixer changes it.
        let before = typist()
        before.corrector.wordJudge = ScriptedJudge { _, _ in .sure("doesn't") }
        before.type("she dosn't ")
        XCTAssertEqual(before.field, "She doesn't ")

        let typist = typist()
        typist.corrector.wordJudge = ScriptedJudge { _, _ in .sure("doesn't") }
        typist.learner.noteDismissal(original: "She dosn\u{2019}t like it.", corrected: "She doesn\u{2019}t like it.")
        // Half and half, the second time with the other apostrophe: one word.
        typist.learner.noteDismissal(original: "He dosn't care.", corrected: "He doesn't care.")
        XCTAssertEqual(typist.notices, ["Will not change “dosn't” again"])
        XCTAssertEqual(typist.learned, ["dosn't"])

        typist.type("she dosn't ")
        XCTAssertEqual(typist.field, "She dosn't ")
        for typed in ["She dosn't leave tommorow.", "She dosn\u{2019}t leave tommorow."] {
            XCTAssertEqual(
                LocalGrammarLLM.restoreProtectedWords(
                    original: typed,
                    corrected: typed.replacingOccurrences(of: "dosn", with: "doesn").replacingOccurrences(of: "tommorow", with: "tomorrow"),
                    protectedWords: typist.settings.personalDictionary
                ),
                typed.replacingOccurrences(of: "tommorow", with: "tomorrow"),
                "the word as typed, and the other repair"
            )
        }

        // Un-learned with either of them.
        typist.settings.removePersonalWord("dosn\u{2019}t")
        XCTAssertEqual(typist.learned, [])
        XCTAssertFalse(typist.settings.personalDictionary.contains("dosn't"))
    }

    /// The same for a word added in the Dictionary tab, whose own text field puts the curly one in,
    /// and for one an earlier version stored that way.
    ///
    /// Fails without: `dictionaryForm` in `AppSettings.addPersonalWord`, `learnWord`, `unlearnWord`
    /// and `init`.
    func testAWordAddedWithACurlyApostropheIsLeftAloneWithAStraightOne() {
        let added = AppSettings(defaults: MemoryDefaults())
        added.addPersonalWord(" Dosn\u{2019}t ")

        let store = MemoryDefaults()
        store.set(["dosn\u{2019}t"], forKey: "wr.personalDictionary")
        store.set(["dosn\u{2019}t": ["at": Date(), "how": "putBack"] as [String: Any]], forKey: "wr.learnedWords")
        store.set(["shoudn\u{2019}t": ["points": 1, "since": Date()] as [String: Any]], forKey: "wr.pendingRejections")
        let stored = AppSettings(defaults: store)
        XCTAssertEqual(Array(stored.learnedWords.keys), ["dosn't"])
        XCTAssertEqual(Array(stored.pendingRejections.keys), ["shoudn't"])

        for settings in [added, stored] {
            XCTAssertTrue(settings.personalDictionary.contains("dosn't"))
            for token in ["dosn't", "Dosn\u{2019}t", "DOSN'T,", "(dosn\u{2019}t)"] {
                XCTAssertEqual(PersonalWords.word(in: token, of: settings.personalDictionary), "dosn't", token)
            }
            let typist = Typist(settings: settings)
            typist.corrector.wordJudge = ScriptedJudge { _, _ in .sure("doesn't") }
            typist.type("she dosn't ")
            XCTAssertEqual(typist.field, "She dosn't ")
        }
        XCTAssertFalse(added.learnWord("dosn\u{2019}t", source: .putBack), "in the dictionary already")
        XCTAssertTrue(stored.unlearnWord("dosn\u{2019}t"))
        XCTAssertFalse(stored.personalDictionary.contains("dosn't"))
    }

    /// Fails without: the dictionary check in `FastTypoCorrector.correctTrailingSpanInternal`.
    func testALearnedWordWithAPossessiveEndingIsLeftAsTyped() {
        let typist = typist()
        typist.type("we move to bnext ")
        typist.delete()
        typist.type("today. ")
        XCTAssertEqual(typist.learned, ["bnext"])
        typist.wait(200)

        typist.type("So bnext's turn, and (bnext) and bnext! Is nextt ok? ")
        XCTAssertEqual(typist.field, "We move to bnext today. So bnext's turn, and (bnext) and bnext! Is next ok? ")
        XCTAssertEqual(typist.notices, ["Will not change “bnext” again"], "nothing more is said or counted")
        XCTAssertEqual(typist.learner.memory.countedWordCount, 0)
    }

    /// A slip of the built-in list that somebody taught as a word of their own stays theirs in
    /// capitals too. Before, a line in capitals turned it into the word it had been told to leave.
    ///
    /// Fails without: the dictionary check in `FastTypoCorrector.correctTrailingSpanInternal`.
    func testALearnedSlipOfTheBuiltInListIsLeftInCapitalsToo() {
        let typist = typist()
        typist.settings.learnWord("tge", source: .putBack)
        typist.type("the tge is set. see TGE ")
        XCTAssertEqual(typist.field, "The tge is set. See TGE ")

        let other = self.typist()
        other.settings.learnWord("teh", source: .putBack)
        other.type("it is teh one. so TEH is. Teh too ")
        XCTAssertEqual(other.field, "It is teh one. So TEH is. Teh too ")
        XCTAssertEqual(other.learner.memory.countedWordCount, 0)
        XCTAssertEqual(other.notices, [])

        // A word that is not in the dictionary is still repaired in a line typed with Caps Lock.
        let capsLock = self.typist()
        capsLock.type("tHIS IS ")
        XCTAssertEqual(capsLock.field, "This is ")
    }

    /// The answers a model gave for a sentence with a learned word in the review. Whatever it
    /// does, what is shown keeps the word as often as it was typed, and the repairs of the other
    /// words are still offered.
    ///
    /// Fails without: `PersonalWords.word` in `GrammarGuard.isProtected`, and the possessive
    /// ending in it.
    func testASuggestionNeverLosesAWordOfTheDictionary() {
        let answers: [(String, String)] = [
            ("we move to bnext", "We move to the next."),
            ("we move to bnext today", "We move today."),
            ("we move to bnext today", "We move to the next day."),
            ("the bnext release is late", "The next-release is late."),
            ("i think bnext is ready", "I think that next is ready."),
            ("is bnext ready", "Is next ready?"),
            ("bnext is ready", "Next is ready."),
            ("we ship bnext", "We ship next."),
            ("we ship bnext", "We ship it next."),
            ("we move to bnext today", "We move to next today."),
            ("we move to bnext relase today", "We move to next release today."),
            ("Bnext is here", "Next is here."),
            ("we like bnext's speed", "We like next's speed."),
            ("we like bnext's speed", "We like the next speed."),
            ("is it bnext?", "Is it next?"),
            ("we move too bnext today", "We move to next today."),
            ("bnext bnext", "Next next."),
            ("bnext and then bnext", "Next and then bnext."),
        ]
        for (original, answer) in answers {
            let shown = LocalGrammarLLM.restoreProtectedWords(original: original, corrected: answer, protectedWords: dictionary)
            XCTAssertTrue(
                PersonalWords.areKept(from: original, in: shown, of: dictionary),
                "\"\(original)\" answered with \"\(answer)\" is shown as \"\(shown)\""
            )
        }

        func shown(_ original: String, _ answer: String) -> String {
            LocalGrammarLLM.restoreProtectedWords(original: original, corrected: answer, protectedWords: dictionary)
        }
        // The word comes back as typed, and the repair next to it is kept.
        XCTAssertEqual(shown("we move to bnext relase today", "We move to next release today."), "We move to bnext release today.")
        XCTAssertEqual(shown("bnext is hear", "Bnext is here."), "bnext is here.")
        // Nothing but the word was changed (capitals and marks are no repair): nothing to suggest.
        for (original, answer) in [
            ("we like bnext's speed", "We like next's speed."),
            ("we like bnext\u{2019}s speed", "We like next\u{2019}s speed."),
            ("is it bnext?", "Is it next?"),
            ("we move to bnext", "We move to the next."),
            ("we move to bnext today", "We move today."),
            ("we like bnext speed", "We like bnext's speed."),
        ] {
            XCTAssertEqual(shown(original, answer), original)
        }
    }

    /// The cleaning before a sentence is proofread is the instant fixer going over it. It leaves
    /// the word alone too, so what is sent to the model holds it as it was typed.
    ///
    /// Fails without: the dictionary check in `FastTypoCorrector.correctTrailingSpanInternal`.
    func testTheCleaningBeforeProofreadingLeavesAWordOfTheDictionaryAlone() {
        let corrector = FastTypoCorrector()
        for typed in ["It is bnext's turn", "It is BNEXT'S turn", "It is teh one. So TEH is"] {
            XCTAssertEqual(GrammarProofreader.typoFixed(typed, by: corrector, personalDictionary: dictionary), typed)
        }
    }

    /// The fixer may ask the local model which of several close words was meant. About a word of
    /// the dictionary there is nothing to ask, in any shape, and nothing is sent.
    ///
    /// Fails without: the look at the last word before the rules run, in
    /// `FastTypoCorrector.correctTrailingSpanInternal`.
    func testTheModelIsNotAskedAboutAWordOfTheDictionaryInAnyShape() {
        let probe = JudgeProbe(ScriptedJudge { candidates, _ in .sure(candidates[0]) })
        let corrector = FastTypoCorrector()
        corrector.wordJudge = probe
        // "jome" with "'s" is as close to "home's" as to "dome's".
        for (word, typed) in [
            ("peece", "he gave me the biggest peece"),
            ("jome", "we went there by jome's"),
        ] {
            _ = corrector.correctTrailingSpan(in: typed, allowFieldStartCapitalization: false, personalDictionary: [])
            XCTAssertEqual(probe.all.count, 1, "not a word the model is asked about: \(typed)")
            probe.forgetAll()

            XCTAssertNil(corrector.correctTrailingSpan(in: typed, allowFieldStartCapitalization: false, personalDictionary: [word]), typed)
            XCTAssertFalse(corrector.mayCorrectTrailingSpan(in: typed, allowFieldStartCapitalization: false, personalDictionary: [word]), typed)
            XCTAssertEqual(probe.all.count, 0, typed)
        }
    }
}
