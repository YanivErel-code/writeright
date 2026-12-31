import XCTest
@testable import WriteRightCore

// What two people found who wrote everyday texts without knowing the rules: names of tools taken for words,
// "ofline" read as "online", a missing apostrophe read as a plural, clear misspellings kept because they could be
// names. Beside each the sentences that must stay as they are. The sentences are made up.

private func offer(_ typed: String, _ reply: String, _ latitude: GrammarGuard.Latitude) -> String {
    GrammarGuard.review(
        original: typed, proposed: reply, personalDictionary: [], latitude: latitude, typoFixes: [:], dictionaryQuestions: nil,
        kinds: latitude.kinds
    ).text
}

final class GrammarGuardFreshTextsTests: XCTestCase {
    private let measured: [GrammarGuard.Latitude] = [.measuredLarger, .measuredSmall]
    private let everyModel: [GrammarGuard.Latitude] = [.strict, .wide, .measuredLarger, .measuredSmall]

    private func assertRepaired(
        _ pairs: [(String, String)], by latitudes: [GrammarGuard.Latitude], file: StaticString = #filePath, line: UInt = #line
    ) {
        for (typed, right) in pairs {
            for latitude in latitudes { XCTAssertEqual(offer(typed, right, latitude), right, "\(latitude)", file: file, line: line) }
        }
    }

    private func assertLeft(
        _ pairs: [(String, String)], by latitudes: [GrammarGuard.Latitude], file: StaticString = #filePath, line: UInt = #line
    ) {
        for (typed, wrong) in pairs {
            for latitude in latitudes { XCTAssertEqual(offer(typed, wrong, latitude), typed, "\(latitude)", file: file, line: line) }
        }
    }

    func testToolsKeepTheirNames() {
        assertLeft([
            ("restart uvicorn after the change", "restart unicorn after the change"),
            ("swap moment for dayjs in the app", "swap moment for days in the app"),
            ("add a hono route for logins", "add a hone route for logins"),
        ], by: everyModel)
        let fixer = FastTypoCorrector()
        for text in ["restart uvicorn", "swap moment for dayjs", "add a hono"] {
            XCTAssertNil(fixer.correctTrailingSpan(in: text, allowFieldStartCapitalization: false, personalDictionary: []), text)
        }
    }

    func testOflineIsOfflineAndNothingElse() {
        assertLeft([
            ("does the map work ofline too", "does the map work online too"),
            ("she was ofline all day", "she was of line all day"),
        ], by: everyModel)
        assertRepaired([("she was ofline all day", "she was offline all day")], by: everyModel)
        XCTAssertEqual(FastTypoCorrector().correctTrailingSpan(in: "she was ofline", allowFieldStartCapitalization: false, personalDictionary: [])?.replacement, "offline")
    }

    /// "of" and "line" are two words, and the model may read it that way; it is told what was meant, or put right.
    func testAModelThatReadsItOtherwiseIsPutRight() {
        XCTAssertEqual(GrammarGuard.leavingRunTogetherWords(of: "is it ofline, or oftea", in: "is it offline, or often"), "is it offline, or oftea")
        XCTAssertEqual(GrammarGuard.withSettledWords(in: "Is there an online version?", for: "is there an ofline version?"), "Is there an offline version?")
        XCTAssertEqual(GrammarGuard.withSettledWords(in: "The docs, online too.", for: "The docs, ofline too."), "The docs, offline too.")
        // Another number of words: nobody can tell which stands for which
        XCTAssertEqual(GrammarGuard.withSettledWords(in: "it was of line", for: "it was ofline"), "it was of line")
        XCTAssertEqual(GrammarGuard.withSettledWords(in: "I read the form", for: "I read the form"), "I read the form")
    }

    /// The same through the way the app goes, whatever the model answers.
    @MainActor func testTheAppPutsRightWhatTheModelReadsOtherwise() async throws {
        for engine in [GrammarProofreader.Engine.measuredModel(.larger), .measuredModel(.small)] {
            for reply in ["does the map work online too", "does the map work ofline too"] {
                let result = try await GrammarProofreader.suggestion(
                    for: "does the map work ofline too", engine: engine, personalDictionary: [], typoFixer: { $0 },
                    ask: { _, _ in GrammarProofreader.Answer(content: reply, finishReason: "stop", latencyMs: 1) }
                )
                XCTAssertEqual(result?.corrected, "does the map work offline too", "\(engine): \(reply)")
            }
        }
    }

    /// A word of the fixer's own list is a misspelling, wherever a name could stand.
    func testAClearMisspellingIsNoName() {
        assertRepaired([
            ("what a realy good plan", "what a really good plan"),
            ("did you read the artical yet", "did you read the article yet"),
            ("is the relase out", "is the release out"),
            ("the shop is allready closed", "the shop is already closed"),
        ], by: measured)
        // Far from the word that was meant, or known to macOS with a capital ("Occassion")
        assertRepaired([
            ("i think it was definatly him", "i think it was definitely him"),
            ("do you rember the name", "do you remember the name"),
            ("we usaly eat at six", "we usually eat at six"),
            ("it was a special occassion for us", "it was a special occasion for us"),
        ], by: everyModel)
        // Too short to be sure of
        XCTAssertFalse(FastTypoCorrector.isSettled("ont", as: "not"))
        XCTAssertFalse(FastTypoCorrector.isSettled("artical", as: "vertical"))
        // The sentence decides
        XCTAssertFalse(FastTypoCorrector.isSettled("youre", as: "you're"))
        XCTAssertFalse(FastTypoCorrector.isSettled("wheather", as: "weather"))
    }

    /// Nobody may type a word of the dictionary and get another one from the list.
    func testNoWordOfTheListIsAWordOfItsOwn() {
        // "slower" is taken out again where the list is used; "stoping" is a word of miners
        let known: Set<String> = ["slower", "stoping"]
        for (typed, meant) in FastTypoCorrector.curatedSlips where typed.count >= 5 && !known.contains(typed) && !meant.contains("'") {
            XCTAssertFalse(Lexicon.shared.inBothDictionaries(typed), typed)
        }
    }

    // MARK: "this weeks numbers"

    func testAMissingApostropheIsNoPlural() {
        assertLeft([
            ("this weeks numbers are in", "these weeks numbers are in"),
            ("this months rent is late", "these months rent is late"),
            ("that guys dog barked again", "those guys dog barked again"),
            ("this guys an expert", "these guys an expert"),
            ("that cars making a noise", "those cars making a noise"),
        ], by: everyModel)
        assertRepaired([
            ("this weeks numbers are in", "this week's numbers are in"),
            ("this months rent is late", "this month's rent is late"),
        ], by: measured)
        assertRepaired([
            ("this shoes look nice", "these shoes look nice"),
            ("i like that shoes", "i like those shoes"),
            ("this files need to be sorted", "these files need to be sorted"),
            ("this boxes contain the plates we bought", "these boxes contain the plates we bought"),
            ("this kids over there", "these kids over there"),
            ("i bought this boots two weeks ago", "i bought these boots two weeks ago"),
        ], by: everyModel)
    }

    // MARK: Half of a repair

    func testTheVerbOfAQuestionTakesNoS() {
        assertLeft([
            ("can you explain how does this script work?", "can you explain how does this script works?"),
            ("how does he keep doing that", "how does he keeps doing that"),
        ], by: measured)
        assertLeft([
            ("What he need for the trip?", "What he needs for the trip?"),
            ("What this button do?", "What this button does?"),
            ("Where she work?", "Where she works?"),
        ], by: everyModel)
        assertRepaired([
            ("what he need is a break", "what he needs is a break"),
            ("he always leave early", "he always leaves early"),
        ], by: everyModel)
    }

    func testOfCourseIsNotTakenApart() {
        for latitude in everyModel {
            XCTAssertEqual(offer("She might of course change her plans.", "She might have chosen to change her plans.", latitude), "She might of course change her plans.", "\(latitude)")
        }
        assertRepaired([("she might of changed her plans", "she might have changed her plans")], by: everyModel)
    }

    func testOneWrongTenseIsNotTradedForAnother() {
        assertLeft([
            ("two days ago i have ordered a lamp", "two days ago i had ordered a lamp"),
            ("last week we have been in rome", "last week we had been in rome"),
        ], by: everyModel)
        assertRepaired([("yesterday i have a meeting", "yesterday i had a meeting")], by: everyModel)
    }

    // MARK: Repairs that the check held back

    func testOneOfMany() {
        assertRepaired([
            ("One of my friend moved to Spain.", "One of my friends moved to Spain."),
            ("one of the feature is gone", "one of the features is gone"),
        ], by: measured)
        assertLeft([("one of my family is ill", "one of my families is ill"), ("a photo of my friend", "a photo of my friends")], by: measured)
    }

    func testWhatSomebodyUsedToDo() {
        assertRepaired([
            ("I use to live there", "I used to live there"),
            ("it was fun and we use to go every year", "it was fun and we used to go every year"),
        ], by: measured)
        assertLeft([
            ("the script I use to deploy", "the script I used to deploy"),
            ("what do you use to clean it", "what do you used to clean it"),
            ("i use to much salt", "i used to much salt"),
        ], by: measured)
    }

    func testExitedAndExcited() {
        assertRepaired([
            ("i am really exited about the trip", "i am really excited about the trip"),
            ("im so exited", "im so excited"),
            ("i ment the other one", "i meant the other one"),
            ("we are at the airpot", "we are at the airport"),
            ("we met lastnight", "we met last night"),
        ], by: measured)
        assertLeft([
            ("he exited the app", "he excited the app"),
            ("the process was exited to save memory", "the process was excited to save memory"),
        ], by: measured)
    }
}
