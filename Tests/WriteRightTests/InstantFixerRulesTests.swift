import XCTest
@testable import WriteRightCore

/// Which words the instant fixer leaves as typed, and which word may come in for a slip.
///
/// The lists of guesses are handed in where that is possible: the one of macOS changes from one minute to the next.
final class InstantFixerRulesTests: XCTestCase {
    private func fixed(_ text: String, _ judge: WordChoiceJudge? = nil) -> String {
        let fixer = FastTypoCorrector()
        fixer.wordJudge = judge
        guard let span = fixer.correctTrailingSpan(in: text, allowFieldStartCapitalization: false) else { return text }
        return String(text.dropLast(span.oldLength)) + span.replacement
    }

    /// Takes the first word it is asked about, whatever that is, and says so of a single one too.
    private final class Eager: WordChoiceJudge {
        func choose(among candidates: [String], after textBefore: String, insteadOf typed: String) -> WordChoiceVerdict { .sure(candidates[0]) }
        func confirm(_ word: String, after textBefore: String, insteadOf typed: String) -> WordChoiceVerdict { .sure(word) }
    }

    // MARK: - What was typed

    func testPlainSlipsAreMendedWithAndWithoutAJudge() {
        for (typed, meant) in [
            ("teh", "the"), ("recieve", "receive"), ("tommorow", "tomorrow"), ("definately", "definitely"), ("wierd", "weird"),
            ("becuase", "because"), ("thier", "their"), ("dont", "don't"), ("im", "I'm"), ("helath", "health"), ("temprature", "temperature"),
            ("knowlege", "knowledge"), ("explaination", "explanation"), ("governement", "government"), ("langauge's", "language's"),
        ] {
            XCTAssertEqual(fixed("he wrote \(typed)"), "he wrote \(meant)")
            XCTAssertEqual(fixed(typed), meant, "the first word of a line")
        }
        XCTAssertEqual(fixed("send me your adress"), "send me your address")
    }

    /// Fails without: the look into the British dictionary.
    func testBritishSpellingStays() {
        for word in ["colour", "favourite", "organise", "minimised", "jewellery", "pyjamas", "behaviour", "centre"] {
            for judge in [nil, Eager()] as [WordChoiceJudge?] { XCTAssertEqual(fixed("he wrote \(word)", judge), "he wrote \(word)") }
        }
    }

    /// Initials, names of tools, and words macOS has a meaning for though its spell checker does not know them.
    ///
    /// Fails without: each of the two lists of words, and the rule for short words.
    func testWordsOfAnotherKindStay() {
        for word in ["scala", "oauth", "earing"] { XCTAssertEqual(fixed("he wrote \(word)", Eager()), "he wrote \(word)") }
        for word in ["gpt", "usa", "uae", "seo", "ocr", "otc", "cors", "lua", "edm", "abap", "roblox", "flexbox", "playtesting", "saskia", "bulgogi"] {
            XCTAssertEqual(fixed("he wrote \(word)"), "he wrote \(word)")
            XCTAssertEqual(fixed(word), word)
        }
    }

    // MARK: - What may come in

    /// Fails without: each part of `FastTypoCorrector.wordsInUse`.
    func testOnlyWordsInUseComeIn() {
        func words(_ typed: String, _ guesses: String...) -> [String] { FastTypoCorrector.wordsInUse(among: guesses, closeTo: typed) }
        XCTAssertEqual(words("flexbox", "flex box", "flex-box"), [], "nobody asked for a space or a hyphen")
        XCTAssertEqual(words("ramen", "Ram\u{E9}n", "Raman", "rumen", "raven"), ["rumen", "raven"])
        XCTAssertEqual(words("friday", "Friday"), [], "the same word with its capital")
        XCTAssertEqual(fixed("we will meet on friday"), "we will meet on Friday")
        XCTAssertEqual(words("neccessery", "accessory", "necessary"), ["necessary"], "two slips, but of the cheapest")
        XCTAssertEqual(words("wht", "whit", "what"), ["what"], "words hardly anybody writes")
        XCTAssertEqual(words("doesnt", "doesn't", "dent"), ["doesn't"])
        XCTAssertEqual(words("promt", "promo", "prom", "prompt", "poem"), ["promo", "prom", "prompt"], "in the order they came")
        // Two slips, if the word is long and nothing else is offered
        XCTAssertEqual(words("beleiveing", "believing"), ["believing"])
        XCTAssertEqual(words("beleiveing", "believing", "leveling"), [])
        XCTAssertEqual(words("frendz", "friend"), [])
        XCTAssertEqual(words("nessesarryly", "necessarily"), [], "three")
    }

    /// Fails without: each part of `FastTypoCorrector.plainWord`.
    func testWithoutAnybodyToAskTheLettersHaveToBePlain() {
        func plain(_ typed: String, _ words: String...) -> String? { FastTypoCorrector.plainWord(among: words, typed: typed) }
        XCTAssertNil(plain("lihgt"))
        XCTAssertEqual(plain("lihgt", "light", "list"), "light")
        XCTAssertEqual(plain("acress", "across", "acres", "access"), "across", "the first one, though another is a little nearer")
        // Another one is clearly nearer
        XCTAssertEqual(plain("adress", "dress", "address", "dares"), "address")
        XCTAssertNil(plain("fuell", "full", "fuel"), "in a longer word")
        XCTAssertNil(plain("stoping", "sloping", "stopping", "stooping"), "two of them are")
        XCTAssertNil(plain("wimdow", "winnow", "window"), "but not one of the likeliest slips")
        XCTAssertNil(plain("bnext", "next"), "a letter more at the edge")
        XCTAssertNil(plain("lanterna", "lantern"))
        XCTAssertEqual(plain("nextt", "next"), "next", "a key that was hit twice")
        // Short words: only the small ones of every sentence, and of three letters only with the letters of the word
        XCTAssertEqual(plain("hte", "the"), "the")
        XCTAssertEqual(plain("thsi", "this"), "this")
        XCTAssertEqual(plain("whta", "what"), "what")
        XCTAssertEqual(plain("wjat", "what"), "what")
        XCTAssertNil(plain("thn", "then"))
        XCTAssertNil(plain("tabl", "table"))
        XCTAssertNil(plain("abap", "asap"))
        XCTAssertNil(plain("zorbel", "corbel"), "much doubt")
    }

    /// Fails without: each of the reasons in `Slip.doubt`.
    func testWhatTheLettersLeaveOpen() {
        func doubt(_ typed: String, _ meant: String) -> Slip.Doubt { Slip.doubt(that: meant, wasMeantBy: typed) }
        XCTAssertEqual(doubt("helath", "health"), .none)
        XCTAssertEqual(doubt("knowlege", "knowledge"), .none)
        XCTAssertEqual(doubt("windpw", "window"), .some, "the key beside")
        XCTAssertEqual(doubt("explaination", "explanation"), .some)
        // Another letter altogether: only in a long word
        XCTAssertEqual(doubt("winkow", "window"), .much)
        XCTAssertEqual(doubt("passpord", "passport"), .some)
        XCTAssertEqual(doubt("frmo", "from"), .much, "a short word")
        XCTAssertEqual(doubt("chatbots", "chatbot"), .much, "the s was meant")
        XCTAssertEqual(doubt("lanternss", "lanterns"), .none)
        XCTAssertEqual(doubt("acidemia", "academia"), .much, "a word of the old dictionary")
        XCTAssertEqual(doubt("musci", "music"), .none, "where the short ones are as good as any letters")
    }

    // MARK: - The hand-made table

    /// "I have no idea wnat": the table says "want".
    ///
    /// Fails without: the question about a word of the table, and each of its answers.
    func testAWordOfTheTableFollowsTheSentenceWhereAnotherWordIsClose() {
        func after(_ verdict: WordChoiceVerdict) -> (text: String, asked: JudgeProbe) {
            let probe = JudgeProbe(ScriptedJudge { candidates, _ in
                XCTAssertEqual(candidates.first, "want")
                XCTAssertTrue(candidates.contains("what"), "\(candidates)")
                return verdict
            })
            return (fixed("nobody here knows wnat", probe), probe)
        }
        for (verdict, word) in [
            (WordChoiceVerdict.sure("what"), "what"), (.sure("want"), "want"), (.likely("want"), "want"), (.likely("what"), "wnat"),
            (.notSure, "wnat"), (.sure("gnu"), "wnat"), (.gaveUp, "want"), (.unavailable, "want"),
        ] {
            XCTAssertEqual(after(verdict).text, "nobody here knows \(word)", "\(verdict)")
            XCTAssertEqual(after(verdict).asked.last?.textBefore, "nobody here knows")
        }
        XCTAssertEqual(fixed("nobody here knows wnat"), "nobody here knows want")

        // Nobody is asked where there is no sentence yet, for a word with an apostrophe, for a first look, or while a whole sentence
        // is cleaned for a model, which reads all of it
        let probe = JudgeProbe(ScriptedJudge { _, _ in .notSure }), fixer = FastTypoCorrector()
        XCTAssertEqual(fixed("wnat", probe), "want")
        XCTAssertEqual(fixed("they say he cant", probe), "they say he can't")
        fixer.wordJudge = probe
        XCTAssertTrue(fixer.wouldCorrectTrailingSpan(in: "nobody here knows wnat", allowFieldStartCapitalization: false))
        XCTAssertEqual(fixer.applyLiveCorrectionsToSentence("nobody here knows wnat "), "Nobody here knows want ")
        XCTAssertTrue(probe.all.isEmpty && probe.confirmed.isEmpty)
    }
}
