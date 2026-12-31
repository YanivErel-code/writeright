import XCTest
@testable import WriteRightCore

// Everyday texts, second part: misspelt words where a name could stand, "youre" and "whos", apostrophes the
// larger model leaves out, "mad" and "made", "your gonna", and swearing that was mistyped. For each: what is
// refused or repaired now, and beside it what has to stay as it was. The sentences are made up.

private func offer(_ typed: String, _ reply: String, _ latitude: GrammarGuard.Latitude) -> String {
    GrammarGuard.review(
        original: typed, proposed: reply, personalDictionary: [], latitude: latitude, typoFixes: [:], dictionaryQuestions: nil,
        kinds: latitude.kinds
    ).text
}

final class GrammarGuardDailyBTests: XCTestCase {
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

    // MARK: A misspelt word is not a name

    func testDaysAndMonthsAreNoNames() {
        assertRepaired([
            ("tommorow suits everyone", "tomorrow suits everyone"),
            ("Tomorow is my last day.", "Tomorrow is my last day."),
            ("is wensday too early", "is Wednesday too early"),
            ("Tommorow's lunch is on me.", "Tomorrow's lunch is on me."),
            ("we close early on wensday", "we close early on Wednesday"),
            ("thrusday was sold out", "Thursday was sold out"),
            ("did saterday go well", "did Saturday go well"),
            ("is satuday still on", "is saturday still on"),
            ("febuary is so grey", "February is so grey"),
        ], by: measured)
    }

    /// The typo fixer puts a hyphen into the day; the small model gets it as it was typed.
    func testAMisspeltDayGoesToTheModelAsTyped() {
        XCTAssertEqual(GrammarGuard.leavingRunTogetherWords(of: "ok, wensday then", in: "Ok, wens-day then"), "Ok, wensday then")
        XCTAssertEqual(GrammarGuard.leavingRunTogetherWords(of: "a wellknown song", in: "a well-known song"), "a well-known song")
    }

    func testAWordPlainToSeeThroughItsSlipIsNoName() {
        assertRepaired([
            // Long, and one slip from its first letter to its last
            ("is electricty included", "is electricity included"),
            ("ask vistors to sign the book", "ask visitors to sign the book"),
            // Two letters that changed places
            ("is evneing better for you", "is evening better for you"),
            // It stands there without an article
            ("is brekfast at eight", "is breakfast at eight"),
            ("schol was fun today", "school was fun today"),
            ("trafic is crazy right now", "traffic is crazy right now"),
            ("Delivry was quick.", "Delivery was quick."),
            ("parkng was easy to find", "parking was easy to find"),
        ], by: measured)
    }

    func testWhatStandsInFrontOfAndIIsNotAlwaysAName() {
        assertRepaired([
            ("the lamp was tiney and i sent it back", "the lamp was tiny and i sent it back"),
            ("she got a new jackt and i want one", "she got a new jacket and i want one"),
            ("The hall was drafy and I left early.", "The hall was drafty and I left early."),
            ("it was so noisey and i left", "it was so noisy and i left"),
            ("i cleaned the kitchn and i feel great", "i cleaned the kitchen and i feel great"),
        ], by: [.measuredLarger])
    }

    /// First names from many countries, typed small, with the word a spell checker thinks of first.
    private static let names: [(String, String)] = [
        ("robbe", "robe"), ("signe", "singe"), ("reinder", "reindeer"), ("jelle", "jelly"), ("lasse", "lasso"), ("pelle", "pellet"),
        ("britta", "brit"), ("jette", "jetty"), ("nelle", "nelly"), ("hille", "hill"), ("kjell", "knell"), ("emre", "mere"), ("ayse", "aye"),
        ("defne", "define"), ("rania", "rain"), ("huda", "hud"), ("chidi", "chide"), ("abena", "arena"), ("sipho", "siphon"), ("naledi", "nailed"),
        ("farai", "fare"), ("daiki", "daily"), ("minjun", "minion"), ("linh", "ling"), ("matei", "mate"), ("gergo", "gorge"), ("dragana", "dragon"),
        ("nevena", "novena"), ("petar", "petal"), ("vesna", "vespa"), ("pawel", "panel"), ("juraj", "jury"), ("iker", "inker"), ("unai", "uni"),
        ("leire", "lire"), ("maite", "mate"), ("begona", "begonia"), ("fleur", "flour"), ("wouter", "outer"), ("gijs", "gigs"), ("hidde", "hidden"),
        ("havard", "hazard"), ("eino", "dino"), ("giedre", "girder"), ("egle", "eagle"), ("clemence", "clemency"), ("loic", "logic"), ("maelle", "male"),
        ("gilad", "glad"), ("tomer", "timer"), ("liron", "lion"), ("galit", "gait"), ("stav", "stab"), ("parisa", "praise"), ("shirin", "shrine"),
        ("sana", "sauna"), ("putri", "putrid"), ("agus", "ages"), ("rizky", "risky"), ("joko", "joke"), ("intan", "intone"), ("tane", "tone"),
        ("aroha", "aroma"), ("anong", "among"), ("malee", "male"), ("merel", "merely"), ("jurre", "juror"), ("sundar", "sunday"),
        ("modesto", "modest"), ("bastian", "bastion"),
    ]

    func testNamesTypedSmallStay() {
        XCTAssertGreaterThanOrEqual(Self.names.count, 60)
        for (name, word) in Self.names {
            for text in ["ask % about the van", "is % coming tonight", "% and i are late", "can % and i come over", "% is on the way", "dinner with % and me", "is it % or his brother"] {
                let typed = text.replacingOccurrences(of: "%", with: name)
                assertLeft([(typed, text.replacingOccurrences(of: "%", with: word))], by: measured)
            }
        }
    }

    // MARK: "youre" and "whos"

    func testYoureAndWhos() {
        assertRepaired([
            ("ok youre next in line", "ok you're next in line"),
            ("text me if youre lost", "text me if you're lost"),
            ("Youre always welcome here.", "You're always welcome here."),
            ("they said youre moving out", "they said you're moving out"),
            ("i washed youre jacket", "i washed your jacket"),
            ("youre sister has my charger", "your sister has my charger"),
            ("whos the driver today", "who's the driver today"),
            ("Whos cooking tonight?", "Who's cooking tonight?"),
            ("whos thirsty", "who's thirsty"),
            ("whos at the window", "who's at the window"),
            ("whos home tonight", "who's home tonight"),
            ("whos boots are in the hall", "whose boots are in the hall"),
            ("do you know whos umbrella that is", "do you know whose umbrella that is"),
        ], by: measured)
    }

    func testYoureAndWhosWhereTheSentenceSaysTheOther() {
        assertLeft([
            ("thanks for youre patience", "thanks for you're patience"),
            ("that was not youre plate", "that was not you're plate"),
            ("i think youre late", "i think your late"),
            ("i bet youre thirsty", "i bet your thirsty"),
            ("youre going to be fine", "your going to be fine"),
            ("i dont mind, whos umbrella that is", "i dont mind, who's umbrella that is"),
            ("whos coming on sunday", "whose coming on sunday"),
            ("whos at the window", "whose at the window"),
        ], by: measured)
        // A noun and its verb leave no doubt
        for (typed, reply, right) in [
            ("youre sister has my charger", "you're sister has my charger", "your sister has my charger"),
            ("youre bike was in the rain", "you're bike was in the rain", "your bike was in the rain"),
            ("whos boots are in the hall", "who's boots are in the hall", "whose boots are in the hall"),
            ("whos dad called", "who's dad called", "whose dad called"),
        ] {
            for latitude in measured { XCTAssertEqual(offer(typed, reply, latitude), right) }
        }
        // Of any other model nobody knows whether it can tell
        assertLeft([("ok youre next in line", "ok you're next in line"), ("i washed youre jacket", "i washed your jacket")], by: [.strict, .wide])
    }

    // MARK: Apostrophes the larger model leaves out

    /// The way of the larger model, with the app's own typo fixer and a model that answers `reply`.
    @MainActor private func larger(_ typed: String, reply: String?, finish: String = "stop") async throws -> (sent: String?, offered: String?) {
        let corrector = FastTypoCorrector()
        var sent: String?
        let result = try await GrammarProofreader.suggestion(
            for: typed, engine: .measuredModel(.larger), personalDictionary: [],
            typoFixer: { GrammarProofreader.typoFixed($0, by: corrector, personalDictionary: []) },
            ask: { text, _ in
                sent = text
                return reply.map { GrammarProofreader.Answer(content: $0, finishReason: finish, latencyMs: 1) }
            }
        )
        return (sent, result?.corrected)
    }

    @MainActor func testApostrophesTheLargerModelLeavesOutArePutIn() async throws {
        for (typed, right) in [
            ("i cant open the jar", "i can't open the jar"),
            ("wheres the big ladder", "where's the big ladder"),
            ("Cant wait for the weekend!", "Can't wait for the weekend!"),
            ("lets paint the fence", "let's paint the fence"),
            ("lets eat outside", "let's eat outside"),
            ("i said thats fine and youre welcome", "i said that's fine and you're welcome"),
            ("ok lets start without them", "ok let's start without them"),
            ("i know youre busy", "i know you're busy"),
            ("the bus is late, im still at the stop", "the bus is late, I'm still at the stop"),
        ] {
            let answer = try await larger(typed, reply: typed)
            XCTAssertEqual(answer.offered, right)
            // The model gets the text as it was typed
            XCTAssertEqual(answer.sent, typed)
        }
        // Beside what the model repaired itself
        let both = try await larger("i cant find teh charger", reply: "i cant find the charger")
        XCTAssertEqual(both.offered, "i can't find the charger")
    }

    @MainActor func testWhatIsNoApostropheLeftOut() async throws {
        for typed in [
            "she takes the rope and lets go", "the new key lets guests open the gate", "Lets staff swap shifts.",
            "we were well fed and the shed was warm", "his id card fell in the well", "i got youre letter",
        ] {
            let answer = try await larger(typed, reply: typed)
            XCTAssertNil(answer.offered, typed)
        }
        // Nothing without an answer, nor for one that was cut off
        let none = try await larger("i cant open the jar", reply: nil)
        XCTAssertNil(none.offered)
        let cut = try await larger("i cant open the jar", reply: "i cant", finish: "length")
        XCTAssertNil(cut.offered)
    }

    // MARK: "mad" and "made", "sad" and "said"

    func testHowSomebodyIsWithTheVerbLeftOut() {
        assertLeft([
            ("she mad at the cat", "she made at the cat"),
            ("why you mad about it", "why you made about it"),
            ("they mad because we won", "they made because we won"),
            ("he mad again", "he made again"),
            ("my aunt mad at him", "my aunt made at him"),
            ("he sad today", "he said today"),
            ("she sad about the dog", "she said about the dog"),
        ], by: measured)
        assertRepaired([
            ("he mad a cake for us", "he made a cake for us"),
            ("i mad soup for lunch", "i made soup for lunch"),
            ("she mad him cry", "she made him cry"),
            ("we mad so many sandwiches", "we made so many sandwiches"),
            ("the soup i mad was too salty", "the soup i made was too salty"),
            ("this bowl was mad in Japan", "this bowl was made in Japan"),
            ("he sad it was closed", "he said it was closed"),
            ("she sad no", "she said no"),
        ], by: [.measuredLarger])
    }

    // MARK: "your gonna", "its is"

    func testYouAreWhereYourWasTyped() {
        for (typed, reply, right) in [
            ("your gonna miss the train", "you gonna miss the train", "you're gonna miss the train"),
            ("i bet your going to win", "i bet you going to win", "i bet you're going to win"),
            ("Your not alone.", "You not alone.", "You're not alone."),
            ("your so kind", "you so kind", "you're so kind"),
            ("your always early", "you always early", "you're always early"),
            ("i know your ready", "i know you ready", "i know you're ready"),
            ("your about to be late", "you about to be late", "you're about to be late"),
        ] {
            for latitude in measured { XCTAssertEqual(offer(typed, reply, latitude), right) }
            // Any other model is only kept from it
            for latitude in [GrammarGuard.Latitude.strict, .wide] { XCTAssertEqual(offer(typed, reply, latitude), typed) }
        }
        assertRepaired([
            ("would your not do that", "would you not do that"),
            ("are your going to the game", "are you going to the game"),
            ("where are your staying", "where are you staying"),
            ("your never listen", "you never listen"),
            ("if your like soup", "if you like soup"),
            ("thank your so much", "thank you so much"),
            ("i saw your the other day", "i saw you the other day"),
            ("we need your going forward", "we need you going forward"),
        ], by: everyModel)
    }

    func testItsIs() {
        for (typed, reply, right) in [
            ("its is too dark in here", "it's is too dark in here", "it is too dark in here"),
            ("its is your turn", "it's your turn", "it is your turn"),
            ("i think its was a fox", "i think it's was a fox", "i think it was a fox"),
        ] {
            for latitude in measured { XCTAssertEqual(offer(typed, reply, latitude), right) }
            XCTAssertEqual(offer(typed, reply, .strict), typed)
        }
        assertRepaired([("its been a while", "it's been a while"), ("its your turn", "it's your turn")], by: measured)
    }

    // MARK: Swearing that was mistyped

    func testMistypedSwearingDoesNotBecomeAnotherWord() {
        assertLeft([
            ("this fuckign lock again", "this ducking lock again"),
            ("what a bicth", "what a batch"),
            ("that is bulshit", "that is bullish"),
            ("holy shiit", "holy shift"),
        ], by: everyModel)
        assertRepaired([
            ("this fuckign lock again", "this fucking lock again"),
            ("i cant stond it", "i can't stand it"),
            ("i wrote it dwon", "i wrote it down"),
        ], by: everyModel)
    }

    @MainActor func testTheTypoFixerDoesNotSwapTheFirstKeyOfASwearWord() {
        let corrector = FastTypoCorrector()
        for word in ["fuckign", "fukcing", "bitchign"] { XCTAssertNil(corrector.correctWord(word, inSentence: "this \(word)", personalDictionary: []), word) }
        // The first key next to the right one
        XCTAssertEqual(corrector.correctWord("wuestion", inSentence: "one wuestion", personalDictionary: []), "question")
        XCTAssertEqual(corrector.correctWord("waulity", inSentence: "good waulity", personalDictionary: []), "quality")
    }

    // MARK: "Were the tickets to sell out"

    func testWereTheTenantToLeave() {
        assertLeft([
            ("Were the river to rise, we would move upstairs.", "We're the river to rise, we would move upstairs."),
            ("Were the roof a bit lower, I could reach it.", "We're the roof a bit lower, I could reach it."),
            ("Were a pipe to burst, please call us.", "We're a pipe to burst, please call us."),
        ], by: everyModel)
        assertRepaired([
            ("were a little lost, sorry", "we're a little lost, sorry"),
            ("were the first to arrive", "we're the first to arrive"),
            ("were a small club, we could use some help", "we're a small club, we could use some help"),
            ("were the ones who would clean up", "we're the ones who would clean up"),
        ], by: everyModel)
    }
}
