import XCTest
@testable import WriteRightCore

/// The names of companies WriteRight knows: the list itself, the instant fixer, and the Dictionary tab.
final class CompanyNamesTests: XCTestCase {
    private typealias Names = CompanyNames

    private func fixed(_ text: String, _ judge: WordChoiceJudge? = nil) -> String {
        let fixer = FastTypoCorrector()
        fixer.wordJudge = judge
        guard let span = fixer.correctTrailingSpan(in: text, allowFieldStartCapitalization: false) else { return text }
        return String(text.dropLast(span.oldLength)) + span.replacement
    }

    /// Takes the first word it is asked about, and is sure of it.
    private final class Eager: WordChoiceJudge {
        func choose(among candidates: [String], after textBefore: String, insteadOf typed: String?) -> WordChoiceVerdict { .sure(candidates[0]) }
        func confirm(_ word: String, after textBefore: String, insteadOf typed: String) -> WordChoiceVerdict { .sure(word) }
    }

    // MARK: The list

    func testEveryNameStandsInTheListOnce() {
        XCTAssertGreaterThan(Names.all.count, 5_000)
        let forms = Names.all.map(PersonalWords.dictionaryForm(of:))
        XCTAssertEqual(Dictionary(grouping: forms, by: { $0 }).filter { $0.value.count > 1 }.keys.sorted(), [], "twice")
        for name in Names.all { XCTAssertTrue(name.count >= 2 && name.contains(where: \.isLetter) && !name.contains("  "), "\"\(name)\"") }
        XCTAssertTrue(Names.ofSeveralWords.values.joined().allSatisfy { (2...6).contains($0.count) })
    }

    func testTheCompaniesPeopleWriteAboutAreThere() {
        for name in [
            "brex", "amex", "venmo", "zelle", "klarna", "deel", "carta", "paypal", "citi", "zillow", "airbnb", "netflix", "openai", "anthropic", "nvidia", "costco", "ikea",
            "doordash", "verizon", "pfizer", "walgreens", "geico", "lufthansa", "siemens", "barclays",
        ] { XCTAssertTrue(Names.unlikeAnyWord.contains(name), name) }
        for name in [
            "ramp", "chase", "stripe", "plaid", "affirm", "chime", "wise", "gusto", "rippling", "square", "target", "slack", "bolt", "mint", "shell", "gap", "bill", "discover",
            "ring", "nest", "visa", "apple", "notion", "zoom", "delta", "uber",
        ] { XCTAssertTrue(Names.thatAreWords.contains(name) || Names.unlikeAnyWord.contains(name), name) }
        for name in ["Wells Fargo", "Bank of America", "Capital One", "Best Buy", "Home Depot", "Cash App", "American Express"] { XCTAssertTrue(Names.all.contains(name), name) }
    }

    /// A word of a table of slips may be no name as well: the table comes first in the fixer, and would go on turning the name into the word.
    func testNoNameIsASlipWithAMeaningOfItsOwn() {
        func letters(_ word: String) -> String { word.lowercased().filter(\.isLetter) }
        for name in Names.unlikeAnyWord {
            for table in [FastTypoCorrector.curatedSlips, GrammarGuardData.contractionsWithoutApostrophe, GrammarGuardData.settledSpellings] {
                if let meant = table[name] { XCTAssertEqual(letters(meant), letters(name), name) }
            }
            XCTAssertNil(GrammarGuardData.writtenAsOne[name], name)
        }
    }

    func testANameIsKnownInTheShapesItIsTypedIn() {
        for word in ["brex", "Brex", "BREX", "brex's", "Brex\u{2019}s", "(brex)", "brex,"] { XCTAssertEqual(Names.nameUnlikeAnyWord(in: word), "brex", word) }
        XCTAssertEqual(Names.nameUnlikeAnyWord(in: "iphones"), "iphone")
        for word in ["bred", "ramp", "chase", "", "s", "'s", "the"] { XCTAssertFalse(Names.isUnlikeAnyWord(word), word) }
    }

    // MARK: The instant fixer

    /// Fails without: the names in `FastTypoCorrector.correctWord`.
    func testTheInstantFixerLeavesACompanyAlone() {
        for name in ["brex", "klarna", "venmo", "fiverr", "citi", "deel", "revolut", "okta", "ubiquiti", "canva", "crumbl", "feetures", "zales", "hulu"] {
            for judge in [nil, Eager()] as [WordChoiceJudge?] {
                for typed in [name, name + "'s"] { XCTAssertEqual(fixed("we paid \(typed)", judge).lowercased(), "we paid \(typed)") }
            }
        }
        // The slips around them are mended as before, and a name near a word is that word as before
        for judge in [nil, Eager()] as [WordChoiceJudge?] {
            XCTAssertEqual(fixed("we paid brex adn", judge), "we paid brex and")
            XCTAssertEqual(fixed("send me your adress", judge), "send me your address")
        }
    }

    /// Fails without: the names in `correctWord`, for the second half.
    func testTheInstantFixerGivesANameItsCapitalAsBeforeAndNoOther() {
        XCTAssertEqual(fixed("i drive a toyota", Eager()), "i drive a Toyota")
        for name in ["brex", "ramp", "chase", "klarna"] { XCTAssertEqual(fixed("i paid with \(name)", Eager()), "i paid with \(name)") }
    }

    /// It is asked at every word while somebody types.
    func testANameIsLookedUpInNoTime() {
        XCTAssertFalse(Names.isUnlikeAnyWord("warm"))
        let words = ["the", "brex", "iphones", "klarna's", "something", "customers"], began = DispatchTime.now().uptimeNanoseconds
        for k in 0..<12_000 { _ = Names.isUnlikeAnyWord(words[k % words.count]) }
        XCTAssertLessThan(Double(DispatchTime.now().uptimeNanoseconds - began) / 12_000 / 1_000, 100, "microseconds for one word")
    }

    // MARK: The Dictionary tab

    func testTheNamesCanBeSearched() {
        XCTAssertEqual(Names.containing("").count, Names.all.count)
        XCTAssertTrue(Names.all.first!.first!.isLetter && Names.all.last!.first!.isNumber, "the ones with a number in front come last")
        XCTAssertEqual(Names.containing("  BREX ").first, "Brex")
        XCTAssertEqual(Names.containing("ramp").first, "Ramp")
        XCTAssertTrue(Names.containing("fargo").contains("Wells Fargo"))
        XCTAssertEqual(Names.containing("zzqx"), [])
        XCTAssertTrue(Names.summary.contains(Names.all.count.formatted()))
    }

    /// A word of the list is a word of one's own like any other when it is typed into "New word".
    func testANameOfTheListCanBeAddedAsAnOwnWord() {
        let settings = AppSettings(defaults: MemoryDefaults()), before = settings.personalDictionary
        XCTAssertFalse(before.contains("brex") || before.contains("chanel"))
        settings.addPersonalWord("Brex")
        settings.addPersonalWord("chanel ")
        XCTAssertEqual(settings.personalDictionary, before.union(["brex", "chanel"]))
        settings.removePersonalWord("brex")
        XCTAssertEqual(settings.personalDictionary, before.union(["chanel"]))
    }
}
