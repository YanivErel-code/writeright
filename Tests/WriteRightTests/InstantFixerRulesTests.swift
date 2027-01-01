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
        func choose(among candidates: [String], after textBefore: String, insteadOf typed: String?) -> WordChoiceVerdict { .sure(candidates[0]) }
        func confirm(_ word: String, after textBefore: String, insteadOf typed: String) -> WordChoiceVerdict { .sure(word) }
    }

    // MARK: - What was typed

    func testPlainSlipsAreMendedWithAndWithoutAJudge() {
        for (typed, meant) in [
            ("teh", "the"), ("recieve", "receive"), ("tommorow", "tomorrow"), ("definately", "definitely"), ("wierd", "weird"),
            ("becuase", "because"), ("thier", "their"), ("dont", "don't"), ("im", "I'm"), ("helath", "health"), ("temprature", "temperature"),
            ("knowlege", "knowledge"), ("explaination", "explanation"), ("governement", "government"), ("langauge's", "language's"),
        ] {
            for judge in [nil, Eager()] as [WordChoiceJudge?] { XCTAssertEqual(fixed("he wrote \(typed)", judge), "he wrote \(meant)") }
            XCTAssertEqual(fixed(typed), meant, "the first word of a line")
        }
        XCTAssertEqual(fixed("send me your adress"), "send me your address")
    }

    /// A model that has read much finds "teh" likely too, and is not sure of "nto" beside "into". That these were slips is settled.
    ///
    /// Fails without: the nil for the typed word in `wordOfTheTable`, its word where the model is in doubt, and `contraction` with each
    /// of its parts.
    func testASettledSlipIsMendedWhateverTheModelKnows() {
        for (typed, meant) in [
            ("teh", "the"), ("nto", "not"), ("jsut", "just"), ("realy", "really"), ("soem", "some"), ("liek", "like"), ("waht", "what"),
            ("fomr", "from"), ("tiem", "time"), ("belive", "believe"), ("potatos", "potatoes"), ("dont", "don't"), ("Teh", "The"),
            ("theyll", "they'll"), ("weve", "we've"), ("shes", "she's"), ("itll", "it'll"), ("mustnt", "mustn't"), ("neednt", "needn't"),
            ("Theyll", "They'll"), ("did'nt", "didn't"),
        ] {
            let probe = JudgeProbe(ScriptedJudge { _, _ in .notSure })
            for judge in [nil, probe] as [WordChoiceJudge?] { XCTAssertEqual(fixed("so he wrote \(typed)", judge), "so he wrote \(meant)") }
            XCTAssertTrue(probe.all.allSatisfy { $0.typed == nil } && probe.confirmed.isEmpty, "asked about \(typed) itself")
        }
        // Words of their own, and "whose" without its last letter
        for word in ["well", "shell", "its", "whos", "don't"] { XCTAssertNil(FastTypoCorrector.contraction(word), word) }
        XCTAssertEqual(FastTypoCorrector.contraction("iv'e"), "I've")
        XCTAssertEqual(fixed("the hows and whys, so hows"), "the hows and whys, so hows", "a word as well, for macOS")
    }

    /// Fails without: the letters for the choice between contractions, and the lead they need.
    func testBetweenContractionsTheLettersDecide() {
        func nearest(_ typed: String, _ words: String...) -> String? { FastTypoCorrector.contractionByItsLetters(among: words, typed: typed) }
        XCTAssertEqual(nearest("dosn't", "don't", "doesn't"), "doesn't")
        XCTAssertNil(nearest("din't", "don't", "didn't"), "both are as near")
        XCTAssertNil(nearest("wont", "want", "won't", "wont"))
        XCTAssertNil(nearest("lihgt", "light", "list"))
        XCTAssertNil(nearest("lihgt"))
        // The model is only asked whether it was a slip
        let probe = JudgeProbe(Eager())
        XCTAssertEqual(fixed("so he wrote it dosn't", probe), "so he wrote it doesn't")
        XCTAssertEqual(probe.confirmed.map(\.candidates), [["doesn't"]])
        XCTAssertTrue(probe.all.isEmpty)
    }

    /// Fails without: each of the rules for a word with an 's.
    func testAnSAtTheEndStaysWhereItWas() {
        for judge in [nil, Eager()] as [WordChoiceJudge?] {
            for (typed, meant) in [
                ("freind's", "friend's"), ("goverment's", "government's"), ("ther's", "there's"), ("taht's", "that's"), ("usa's", "USA's"),
                ("dont's", "dont's"), ("youre's", "youre's"), ("isnt's", "isnt's"), ("hsa's", "hsa's"), ("teh's", "teh's"),
            ] { XCTAssertEqual(fixed("so he wrote \(typed)", judge), "so he wrote \(meant)") }
        }
        XCTAssertEqual(FastTypoCorrector.wordsInUse(among: ["uses", "others", "there's"], closeTo: "ther's"), ["there's"])
    }

    /// Fails without: the look into the British dictionary.
    func testBritishSpellingStays() {
        for word in ["colour", "favourite", "organise", "minimised", "jewellery", "pyjamas", "behaviour", "centre"] {
            for judge in [nil, Eager()] as [WordChoiceJudge?] { XCTAssertEqual(fixed("he wrote \(word)", judge), "he wrote \(word)") }
        }
    }

    /// "Favourte" is "favourite": the guesses are American, and the letters say which of the two it was.
    ///
    /// Fails without: each part of the look for the British way, and each kind of `GrammarGuardData.british`.
    func testASlipInBritishSpellingDoesNotComeOutAmerican() {
        func words(_ typed: String, _ guesses: String...) -> [String] {
            FastTypoCorrector.wordsInUse(among: guesses, closeTo: typed) {
                ["colour", "favourite", "behaviour", "realised", "organisation", "metre", "metres", "analysed", "travelled", "licence", "neighbour", "centre",
                 "travelling", "theatre"]
                    .contains($0)
            }
        }
        for (typed, american, british) in [
            ("coluor", "color", "colour"), ("favourte", "favorite", "favourite"), ("realsied", "realized", "realised"), ("meetre", "meter", "metre"),
            ("meetres", "meters", "metres"), ("organistaion", "organization", "organisation"), ("analysd", "analyzed", "analysed"),
            ("travellled", "traveled", "travelled"), ("liicence", "license", "licence"),
        ] { XCTAssertEqual(words(typed, american), [british]) }
        XCTAssertEqual(words("coluor", "collar", "color"), ["colour"], "in its place")
        XCTAssertEqual(words("neighbur", "neighbor", "neigh"), [], "nobody knows")
        XCTAssertEqual(words("centr", "center", "cents", "cent"), [])
        // American after all
        XCTAssertEqual(words("favorte", "favorite"), ["favorite"])
        XCTAssertEqual(words("colro", "color"), ["color"])
        XCTAssertEqual(words("behavoir", "behavior"), ["behavior"])
        XCTAssertEqual(words("colorr", "color"), ["color"])
        XCTAssertEqual(words("traveing", "traveling"), ["traveling"], "two slips from the other one")
        XCTAssertEqual(words("honuor", "honor"), ["honor"], "no word of the British dictionary, here")
        XCTAssertEqual(words("theatr", "theater", "theatre"), ["theater", "theatre"], "both are in use")
        for (text, meant) in [("her favourte", "her favourite"), ("he finally realsied", "he finally realised"), ("her favorte", "her favorite")] {
            for judge in [nil, Eager()] as [WordChoiceJudge?] { XCTAssertEqual(fixed(text, judge), meant) }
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
    /// The stop of a short form ends no sentence.
    ///
    /// Fails without: `GrammarGuardData.endsWithAnAbbreviation`, and each of its two ways to see one.
    func testNoCapitalBehindAShortForm() {
        for text in [
            "can we do 10 a.m. instead", "dinner is at 8 p.m. with", "we live in the U.S. but", "she has a Ph.D. in", "Acme Inc. has", "on 3 Sept. we", "fruit (e.g. apples", "pens, etc. and",
        ] {
            XCTAssertEqual(fixed(text), text)
        }
        for (typed, meant) in [("it is late. we", "it is late. We"), ("go home. but", "go home. But"), ("wait... then", "wait... Then"), ("is it you? yes", "is it you? Yes")] {
            XCTAssertEqual(fixed(typed), meant)
        }
    }

    /// The right word is too far from the typed one to be seen here, and a wrong one is near. The check of the sentence mends them.
    ///
    /// Fails without: the two cases in front of the spell checker.
    func testWhatIsTwoWordsAndAPluralInYsStay() {
        for word in ["infact", "alot", "aswell", "partys", "strawberrys", "factorys", "storys"] {
            for judge in [nil, Eager()] as [WordChoiceJudge?] { XCTAssertEqual(fixed("we have two \(word)", judge), "we have two \(word)") }
        }
    }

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
        // Its first choice, where that is not among them
        XCTAssertEqual(FastTypoCorrector.wordsInUse(among: ["impotent"], firstChoice: "important", closeTo: "importent"), ["impotent", "important"])
        let probe = JudgeProbe(Eager())
        _ = fixed("this is importent", probe)
        XCTAssertTrue(probe.last?.candidates.contains("important") == true)
        XCTAssertEqual(FastTypoCorrector.wordsInUse(among: ["light"], firstChoice: "light", closeTo: "lihgt"), ["light"])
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
        XCTAssertNil(plain("acidemia", "academia"), "a word of the old dictionary")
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
            (.notSure, "want"), (.sure("gnu"), "want"), (.gaveUp, "want"), (.unavailable, "want"),
        ] {
            XCTAssertEqual(after(verdict).text, "nobody here knows \(word)", "\(verdict)")
            XCTAssertEqual(after(verdict).asked.last?.textBefore, "nobody here knows")
            XCTAssertNil(after(verdict).asked.last?.typed, "that it was a slip is settled")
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
