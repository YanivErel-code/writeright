import XCTest
@testable import WriteRightCore

// The names of companies in the check of the sentence (GrammarGuardCompanies.swift), however sure the model was. All sentences are made up.

final class GrammarGuardCompaniesTests: XCTestCase {
    /// What is offered when the model is certain of every word it wrote.
    private func offer(_ typed: String, _ reply: String) -> String { SureModel.review(typed, reply).text }

    private func assertStays(_ cases: [(typed: String, reply: String)], line: UInt = #line) {
        for (typed, reply) in cases {
            XCTAssertEqual(offer(typed, reply), typed, "for \"\(reply)\"", line: line)
            // The models that do not say how sure they are, and Apple Intelligence
            for latitude in [GrammarGuard.Latitude.strict, .wide, .measuredLarger] {
                let byTheRules = GrammarGuard.review(original: typed, proposed: reply, personalDictionary: [], latitude: latitude).text
                XCTAssertEqual(byTheRules, typed, "by the rules, for \"\(reply)\"", line: line)
            }
        }
    }

    private func assertRepaired(_ cases: [(typed: String, right: String)], line: UInt = #line) {
        for (typed, right) in cases { XCTAssertEqual(offer(typed, right), right, "from \"\(typed)\"", line: line) }
    }

    /// Ramp is a company with a card, and it had become a "ram card".
    ///
    /// Fails without: `hasACompanysThingBehind`, `losesACompanysThing` and `splitsACompany`.
    func testARampCardIsARampCardInEverySentence() {
        for sentence in [
            "%@", "why was my %@ declined", "the %@ was declined again", "I paid with the %@", "can you order a new %@ for him", "i lost my %@ in the taxi",
            "is the %@ working for you", "send the bill to the %@", "%@ or cash", "we got a %@, and it works", "my %@'s limit is too low", "a %@ of your own",
        ] {
            for reply in [
                "ram card", "rams card", "lamp card", "ramps card", "ramped card", "romp card", "map card", "and card", "up card", "r amp card", "ramp car",
                "ramp cart", "rampart", "ramp up card", "ramp a card", "ramp's card", "ramp-card", "card",
            ] {
                let typed = sentence.replacingOccurrences(of: "%@", with: "ramp card")
                XCTAssertEqual(offer(typed, sentence.replacingOccurrences(of: "%@", with: reply)), typed, "for \"\(reply)\"")
            }
        }
        assertStays([
            ("the chase account is closed", "the chaise account is closed"), ("our brex card", "our bred card"),
            ("a square reader and a square account", "a squire reader and a squire account"), ("open the slack app", "open the black app"),
            ("the wise transfer is late", "the wide transfer is late"), ("a lime scooter", "a line scooter"),
            ("a new ramp card for him", "a new ramp a card for him"), ("the ring doorbell rings", "the bring doorbell rings"), ("my target order", "my targeted order"),
            ("the bill invoice", "the will invoice"), ("nest thermostat", "next thermostat"),
        ])
    }

    /// Fails without: `nameUnlikeAnyWord` in `losesItsCompany`.
    func testANameThatIsNoWordIsNeverAnotherWord() {
        assertStays([
            ("we use brex for that", "we use bred for that"), ("we use Brex for that", "we use Bred for that"), ("klarna is late", "karma is late"),
            ("klarna's fees went up", "karma's fees went up"), ("is it on zillow?", "is it on willow?"), ("(venmo) is fine", "(venom) is fine"),
            ("i asked \"revolut\" about it", "i asked \"revolt\" about it"), ("they have deel in spain", "they have deal in spain"),
            ("the carta site is down", "the cart site is down"), ("i paid for it with citi", "i paid for it with city"),
            ("we have three chromebooks", "we have three chromosomes"), ("ask okta about it", "ask okra about it"),
            ("we left for gusto and sumup", "we left for gusto and sum up"), ("fiverr is fine", "fever is fine"),
        ])
        assertStays([("we send it with inpost here", "we send it with in post here"), ("we left sumup for that", "we left sum up for that")])
        // Of its own kind it may be more than one, and two words of it are one
        assertRepaired([("we have two jeep here", "we have two jeeps here"), ("we eat at wendys today", "we eat at Wendy's today")])
    }

    /// Fails without: `wordsInFrontOfACompany`, `movesToACompany` and the last line of `losesItsCompany`.
    func testANameThatIsAWordAsWellStaysWhereItCanBeTheName() {
        assertStays([
            ("i paid with chase", "i paid with chaise"), ("we moved everything to slack", "we moved everything to black"),
            ("they bought it at target", "they bought it at tarred"), ("we switched to ramp in march", "we switched to ram in march"),
            ("have you tried wish", "have you tried with"), ("did you hear back from bolt", "did you hear back from bold"),
            ("ramp is down again", "ram is down again"), ("discover keeps calling me", "discovery keeps calling me"),
            ("it is on mint", "it is on mind"), ("we use ring here", "we use bring here"),
        ])
    }

    /// Most of these names are words first. Each of these repairs was lost when every name was left alone.
    ///
    /// Fails without: the first line and the exceptions of `losesItsCompany`, and `standsWhereNoCompanyDoes`.
    func testTheRepairsOfThoseWordsLive() {
        assertRepaired([
            ("shell be there at five", "she'll be there at five"), ("i think shell like it", "i think she'll like it"),
            ("i bill be late", "i will be late"), ("i would lime to see it", "i would like to see it"),
            ("see the nest message", "see the next message"), ("see the nest payment", "see the next payment"),
            ("he chase the dog", "he chases the dog"), ("my dog chase the ball", "my dog chases the ball"),
            ("i meet him nest week", "i meet him next week"), ("it feels lime a dream", "it feels like a dream"),
            ("we discover it last week", "we discovered it last week"), ("a wise range of things", "a wide range of things"),
            ("the boots of the economy", "the boost of the economy"), ("i need to clover it up", "i need to cover it up"),
            ("it was very downy", "it was very down"), ("he bill customers every month", "he bills customers every month"),
            ("we need to chase payment now", "we need to chase the payment now"), ("we drove home form the office", "we drove home from the office"),
        ])
    }

    /// Fails without: `CompanyNames.nearAWord` in `losesItsCompany`, and with these names among those that are no word.
    func testANameNearAWordStaysBesideItsThingsOnly() {
        assertStays([
            ("the amd processor is fast", "the and processor is fast"), ("the chanel store", "the channel store"), ("a bilt card", "a built card"),
            ("the lyrica prescription", "the lyrics prescription"),
        ])
        assertRepaired([
            ("salt amd pepper", "salt and pepper"), ("turn to chanel five", "turn to channel five"), ("it is bilt to last", "it is built to last"),
            ("read the lyrica of it", "read the lyrics of it"),
            ("our mobil app is slow", "our mobile app is slow"), ("open the chanel link", "open the channel link"),
            ("how kong will it take", "how long will it take"), ("i wii email you", "i will email you"), ("we bilt apps for years", "we built apps for years"),
            ("is the shop still opel", "is the shop still open"), ("have you eaton already", "have you eaten already"),
            ("please sit dawn", "please sit down"), ("dell me when you are ready", "tell me when you are ready"),
        ])
    }

    /// Fails without: `isPartOfACompanyName`, and for the boots `isACompanyInTwoWords`.
    func testTheWordsOfALongerNameStayTogether() {
        assertStays([
            ("my wells fargo account", "my well fargo account"), ("we went to best buy", "we went to best boy"),
            ("the home depot's hours", "the home depth's hours"), ("i like barnes & noble", "i like barns & noble"),
            ("ask capital one about it", "ask capitol one about it"), ("a bank of america branch", "a back of america branch"),
        ])
        // (a bird as well, in one word)
        assertStays([("my red wing boots", "my redwing boots")])
        // and not where one of them is missing, or a mark stands between
        assertRepaired([("all is wells, fargo", "all is well, fargo"), ("the best car to buy", "the best cars to buy")])
    }

    /// Capitals are another question: they come where they came before, and nowhere else.
    func testANameGetsItsCapitalAsBefore() {
        XCTAssertEqual(offer("i drive a toyota to work", "I drive a Toyota to work"), "I drive a Toyota to work")
        XCTAssertEqual(offer("i paid with ramp yesterday", "i paid with Ramp yesterday"), "i paid with ramp yesterday")
    }

    /// Fails without: the names in `unknownWords`, in `isAWordOfItsOwn` and in `withdrawRepairsNextToAnotherLanguage`.
    func testANameIsNoWordNobodyCouldRead() {
        for name in ["qualtrics", "xfinity", "klaviyo", "hubspot"] {
            let review = GrammarGuard.review(original: "then \(name) recieved it", proposed: "then \(name) received it", personalDictionary: [])
            XCTAssertEqual(review.text, "then \(name) received it", "the word beside a name is no other language")
        }
        XCTAssertEqual(GrammarGuard.unknownWords(in: "we moved from brex to klarna and zorbik", personalDictionary: []), ["zorbik"])
        XCTAssertTrue(GrammarGuard.isAWordOfItsOwn(GrammarGuard.tokenize("klarna")[0]))
    }
}
