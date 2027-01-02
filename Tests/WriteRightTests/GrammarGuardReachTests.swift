import XCTest
@testable import WriteRightCore

// How far a word may be from the one that was typed, and when the spell checker's word is offered in place of the model's
// (GrammarGuardReach.swift). All sentences, names and codes are made up.

final class GrammarGuardReachTests: XCTestCase {
    typealias Class = GrammarGuard.ChangeClass
    typealias Reach = GrammarGuard.Reach

    private let standard = MeasuredModel.newest.thresholds

    /// The misspelt and the rare words of these tests, with the lists macOS had for them on one evening. Its lists change, and what is
    /// made of one must not (`Lexicon.handedIn`). One test asks the Mac it runs on.
    private static let lists: [String: [String]] = [
        "cucumbre": ["cucumber"], "lavendar": ["lavender"], "marmalaed": ["marmalade"], "singapoer": ["singapore"], "lanterrns": ["lanterns", "lantern's"],
        "rinosseros": ["rhinoceros"], "arhcitect": ["architect"], "zebbrraa": ["zebras"], "mandoline": ["mandolin", "mandolins", "mandolin's"],
        "xlamp": ["clamp", "lamp", "glamp"], "vgarden": ["garden"], "ladderq": ["ladders", "ladder", "ladder's"], "gardn": ["garden"], "cucumwer": ["cucumber"],
        "restaurante": ["restaurants", "restaurant", "restaurant's"], "importante": ["important", "importance", "importunate"], "problema": ["problems", "problem"],
        "acidemia": ["academia", "academy", "academe"], "standups": ["standup"], "headcounts": ["headcount", "headhunts", "headcounter"], "clickbaity": ["clickbait"],
        "microdosing": ["macrodosing"], "reskilling": ["reselling", "respelling", "deskilling"], "crudites": ["crudities"],
        "overexuberant": ["overexubernt"], "complament": ["complement", "compliment"], "jgio": ["jig", "jgin", "jggo"],
        "byicle": [], "glimbrel": [], "zorbelk": [], "zorbelkin": [], "nosotros": [], "wirklich": [], "lantxrn": [], "cucabbrage": [],
    ]
    /// No words, and the spell checker of macOS took them for some.
    private static let accepted: Set<String> = ["overexubernt", "cuucmbre", "jgin", "jggo"]

    override func invokeTest() {
        Lexicon.$handedIn.withValue(Lexicon(lists: Self.lists, accepting: Self.accepted)) { super.invokeTest() }
    }

    private func review(_ typed: String, _ reply: String, _ doubts: [String: Double] = [:], of everything: Double = 1) -> GrammarGuard.Review {
        SureModel.review(typed, reply, doubts, of: everything)
    }

    /// The model is certain, and nothing is offered.
    private func assertStays(_ cases: [(typed: String, reply: String)], line: UInt = #line) {
        for (typed, reply) in cases { XCTAssertEqual(review(typed, reply).text, typed, "for \"\(reply)\"", line: line) }
    }

    // MARK: How far

    func testHowFarTwoWordsAre() {
        let cases: [(Reach, [(String, String)])] = [
            // Another form of the word, also one with the wrong ending, and a contraction: whatever letters they share
            (.sameWord, [("go", "went"), ("buyed", "bought"), ("dont", "don't"), ("well", "we'll"), ("is", "are"), ("five", "fifth")]),
            (.oneSlip, [("gardn", "garden"), ("gadren", "garden"), ("lamb", "lamp")]),
            // One slip or two by their letters, and the mix-up everybody knows
            (.mixedUp, [("than", "then"), ("to", "too"), ("your", "you're"), ("there", "their"), ("write", "right"), ("rain", "reign")]),
            // Forms of one word, and nobody mixes them up by their sound
            (.oneSlip, [("i", "me"), ("who", "whom")]),
            // Nothing but the letter at the edge goes. Not where it is missing, or stands inside
            (.edgeSlip, [("xlamp", "lamp"), ("lampz", "lamp"), ("lampp", "lamp"), ("xtub", "tub")]),
            (.oneSlip, [("lam", "lamp"), ("amp", "lamp"), ("laamp", "lamp"), ("lmap", "lamp"), ("zub", "tub")]),
            (.twoSlips, [("byicle", "bicycle"), ("fence", "fender"), ("there", "the"), ("xxlamp", "lamp")]),
            // The hand lay beside the keys
            (.twoSlips, [("jgio", "how"), ("gpisr", "house")]),
            (.threeSlips, [("zebbrraa", "zebra"), ("wheilbbarow", "wheelbarrow")]),
            // Three slips leave nothing of a short word
            (.further, [("sock", "lamp"), ("ladder", "leader's"), ("cucumbre", "cabbage"), ("lantern", "lamp")]),
        ]
        for (reach, pairs) in cases {
            for (typed, proposed) in pairs { XCTAssertEqual(GrammarGuard.reach(from: typed, to: proposed), reach, "\(typed) -> \(proposed)") }
        }
    }

    /// Fails without: the hand-made table in `measureReaches`.
    func testASlipOfTheHandMadeTableNeedsNoSureModel() {
        for (typed, proposed) in [("yes I underssad it", "yes I understand it"), ("it is omn the table", "it is on the table")] {
            XCTAssertEqual(review(typed, proposed, of: 0.2).text, proposed)
        }
        XCTAssertEqual(review("yes I underssad it", "yes I understood it", of: 0.5).text, "yes I underssad it", "another word than that of the table")
    }

    func testSlipsAreCounted() {
        for (typed, meant, slips) in [
            ("", "", 0), ("", "abc", 3), ("abc", "", 3), ("lamp", "lamp", 0), ("lmap", "lamp", 1), ("lam", "lamp", 1), ("lampp", "lamp", 1), ("lomp", "lamp", 1),
            // Something comes between the two that changed places
            ("byicle", "bicycle", 2), ("ca", "abc", 2), ("sock", "lamp", 4),
        ] {
            XCTAssertEqual(GrammarGuard.slips(from: typed, to: meant), slips, "\(typed) -> \(meant)")
            XCTAssertEqual(GrammarGuard.slips(from: meant, to: typed), slips, "\(meant) -> \(typed)")
        }
    }

    /// The table: the further, the more is asked. Each change is kept at the limit of its class and reach, and dropped just
    /// below it. Where the limit is `never` it is dropped however sure the model was.
    func testEveryReachHasItsLimit() throws {
        let cases: [(Class, Reach, typed: String, right: String, word: String)] = [
            (.unknownToKnown, .oneSlip, "we sat in the gardn", "we sat in the garden", "garden"),
            (.unknownToKnown, .edgeSlip, "we sat by the xlamp there", "we sat by the lamp there", "lamp"),
            (.unknownToKnown, .twoSlips, "the byicle is red", "the bicycle is red", "bicycle"),
            (.unknownToKnown, .threeSlips, "we saw a zebbrraa there", "we saw a zebra there", "zebra"),
            (.unknownToKnown, .listed, "the rinosseros sleeps in the shade", "the rhinoceros sleeps in the shade", "rhinoceros"),
            (.unknownToKnown, .sameWord, "we buyed a lamp", "we bought a lamp", "bought"),
            (.otherWord, .oneSlip, "please writ a note", "please write a note", "write"),
            (.otherWord, .twoSlips, "we painted the fender", "we painted the fence", "fence"),
            (.otherWord, .further, "we bought a carnation at the fair", "we bought a carriage at the fair", "carriage"),
            (.meaningTurner, .oneSlip, "I do now know her", "I do not know her", "not"),
            (.meaningTurner, .mixedUp, "we sat there and ate there lunch", "we sat there and ate their lunch", "their"),
            (.meaningTurner, .twoSlips, "we sat by the door", "we sat on the door", "on"),
            (.meaningTurner, .further, "we waited for her", "we waited with her", "with"),
            (.wordForm, .sameWord, "she go to school by bus", "she goes to school by bus", "goes"),
        ]
        for (changeClass, reach, typed, right, word) in cases {
            let limit = standard[changeClass, reach], isNever = limit == GrammarGuard.Thresholds.never
            let enough = review(typed, right, [word: min(1, limit + 0.001)]), tooLittle = review(typed, right, [word: min(1, limit - 0.001)])
            XCTAssertEqual(enough.text, isNever ? typed : right)
            XCTAssertEqual(tooLittle.text, typed)
            for result in [enough, tooLittle] {
                XCTAssertEqual(result.changes.map(\.changeClass), [changeClass], typed)
                XCTAssertEqual(result.changes.map(\.reach), [reach], typed)
            }
            XCTAssertEqual(tooLittle.changes.map(\.reason), [isNever ? .notClose : .notSure], typed)
        }
    }

    func testTheFurtherTheMoreIsAsked() {
        for changeClass in [Class.unknownToKnown, .otherWord, .meaningTurner] {
            let limits = [Reach.oneSlip, .twoSlips, .threeSlips, .further].map { standard[changeClass, $0] }
            XCTAssertEqual(limits, limits.sorted(), changeClass.rawValue)
            XCTAssertLessThan(limits[0], limits[1], changeClass.rawValue)
        }
        XCTAssertLessThanOrEqual(standard[.unknownToKnown, .edgeSlip], standard[.unknownToKnown, .twoSlips])
        XCTAssertLessThanOrEqual(standard[.unknownToKnown, .listed], standard[.unknownToKnown, .twoSlips], "the spell checker thinks so too")
    }

    /// "xlamp" may be the name of a setting, and "laamp" is a misspelt lamp. So the model has to be surer of the first, as of a word two slips
    /// away.
    func testAWordThatOnlyLosesTheLetterAtItsEdgeIsDoubtful() {
        let plain = standard[.unknownToKnown, .oneSlip], edge = standard[.unknownToKnown, .edgeSlip], sure = (plain + edge) / 2
        XCTAssertLessThan(plain, edge)
        for (typed, slip, right) in [
            ("turn the xlamp setting on", "turn the laamp setting on", "turn the lamp setting on"), ("we use vgarden for that", "we use gadren for that", "we use garden for that"),
            ("the ladderq is here", "the laddder is here", "the ladder is here"),
        ] {
            XCTAssertEqual(review(slip, right, of: sure).text, right)
            let doubtful = review(typed, right, of: sure)
            XCTAssertEqual(doubtful.text, typed)
            XCTAssertEqual(doubtful.changes.map(\.reason), [.notSure], typed)
            XCTAssertEqual(review(typed, right, of: edge + 0.001).text, right)
        }
        // A word of its own has no other limit for it
        XCTAssertEqual(review("we sat by the clamp", "we sat by the lamp").changes.map(\.reach), [.edgeSlip])
        XCTAssertEqual(standard[.otherWord, .edgeSlip], standard[.otherWord])
    }

    /// "blx" is as near to "box" as to three other words, and may be a name. Not so a slip of the hand-made table.
    func testAShortWordInNoDictionaryIsDoubtful() {
        for table in MeasuredModel.allCases.compactMap(\.thresholds) {
            let plain = table[.unknownToKnown, .oneSlip], short = table[.unknownToKnown, .shortWord], between = (plain + short) / 2
            XCTAssertLessThan(plain, short)
            func offer(_ typed: String, _ right: String, _ word: String, _ sure: Double) -> GrammarGuard.Review { SureModel.review(typed, right, [word: sure], thresholds: table) }
            for (typed, right, word) in [("put it in the blx now", "put it in the box now", "box"), ("we saw the mooj", "we saw the moon", "moon")] {
                XCTAssertEqual(offer(typed, right, word, between).text, typed)
                XCTAssertEqual(offer(typed, right, word, between).changes.map(\.reach), [.shortWord])
                XCTAssertEqual(offer(typed, right, word, short + 0.001).text, right)
            }
            XCTAssertEqual(offer("put it on teh shelf", "put it on the shelf", "the", between).text, "put it on the shelf")
            XCTAssertEqual(offer("we left tehm there", "we left them there", "them", between).text, "we left them there")
            XCTAssertEqual(offer("we sat in the gardn", "we sat in the garden", "garden", between).text, "we sat in the garden")
        }
    }

    func testALimitForAReachAndForAWholeClass() {
        var table = GrammarGuard.Thresholds(table: [.otherWord: .init(0.5, [.further: 0.9])])
        XCTAssertEqual(table[.otherWord], 0.5)
        XCTAssertEqual(table[.otherWord, .further], 0.9)
        XCTAssertEqual(table[.otherWord, .twoSlips], 0.5, "the usual one where there is no other")
        XCTAssertEqual(table[.otherWord, nil], 0.5)
        XCTAssertEqual(table[.capital, .oneSlip], GrammarGuard.Thresholds.never)
        table[.otherWord] = 0.7
        XCTAssertEqual(Reach.allCases.map { table[.otherWord, $0] }, Reach.allCases.map { _ in 0.7 }, "turned as a whole")
    }

    /// Only a word put for another one has a reach.
    func testWhatHasNoReach() {
        for (typed, right) in [
            ("I want go home", "I want to go home"), ("we went to the the shop", "we went to the shop"), ("put it inthe box", "put it in the box"),
            ("the air port is closed", "the airport is closed"), ("the shop opens on monday", "the shop opens on Monday"),
        ] {
            let result = review(typed, right)
            XCTAssertEqual(result.text, right)
            XCTAssertEqual(result.changes.map(\.reach), [nil], typed)
        }
    }

    /// The writer's own letters are not far from themselves, whatever two words they make.
    func testASpaceInTheWrongPlaceIsNotFar() {
        for (typed, right) in [("fi xthe lamp", "fix the lamp"), ("bu tI went home", "but I went home"), ("i fI had a lamp", "if I had a lamp")] {
            let result = review(typed, right)
            XCTAssertEqual(result.text, right)
            XCTAssertEqual(result.changes.map(\.reach), [.sameWord, .sameWord], typed)
        }
    }

    /// A rare word that is right, and the everyday word the model knows better.
    func testARareWordThatIsRightStays() {
        for (typed, reply) in [
            ("the minaret is old", "the minute is old"), ("we saw the lamp beside the umbrella", "we saw the lamp beside the umbrage"),
            ("the fife is out of tune", "the fire is out of tune"), ("we ate a quince", "we ate a quiche"),
        ] {
            let result = review(typed, reply, of: standard[.otherWord, .oneSlip] - 0.01)
            XCTAssertEqual(result.text, typed)
            XCTAssertEqual(result.changes.map(\.reason), [.notSure])
        }
        // One that no dictionary has, and the list points to several or to none
        assertStays([("she paid me a complament", "she paid me a comparison"), ("the glimbrel is on the shelf", "the glass is on the shelf")])
        XCTAssertEqual(review("the glimbrel is on the shelf", "the glass is on the shelf").changes.map(\.reason), [.notClose])
    }

    // MARK: The nearest spelling

    func testTheNearestSpellingComesInForAWordThatIsFarOff() throws {
        for (typed, reply, offered) in [
            ("the cucumbre is in the box", "the cabbage is in the box", "the cucumber is in the box"),
            ("we planted lavendar by the door", "we planted ladders by the door", "we planted lavender by the door"),
            // the capitals of the typed word, of the start of a sentence, and of a town
            ("we need bread. Marmalaed too", "we need bread. Mustard too", "we need bread. Marmalade too"),
            ("marmalaed for me please", "Mustard for me please", "Marmalade for me please"),
            ("we flew to singapoer in winter", "we flew to single in winter", "we flew to Singapore in winter"),
            // the marks around it stay, and what stands beside it is repaired by itself
            ("we ate (cucumbre), then left", "we ate (cabbage), then left", "we ate (cucumber), then left"),
            ("teh cucumbre is in the box", "the cabbage is in the box", "the cucumber is in the box"),
            // the model's word is no word at all, near or far
            ("the cucumbre is in the box", "the cucabbrage is in the box", "the cucumber is in the box"),
            ("the lanterrns is red", "the lantxrn is red", "the lanterns is red"),
            // somebody with a strange name is in the sentence, and it is English all the same
            ("we gave Zorbelkin a cucumbre", "we gave Zorbelkin a cabbage", "we gave Zorbelkin a cucumber"),
        ] {
            // However sure the model was of its own word
            for sure in [0.05, 0.6, 1] {
                let word = try XCTUnwrap(GrammarGuard.tokenize(reply).first { !typed.contains($0.core) && $0.lower != "the" }).core
                XCTAssertEqual(review(typed, reply, [word: sure]).text, offered)
            }
        }
    }

    /// The list of changes names what is offered, and not what the model wrote.
    func testTheChangeNamesTheWordThatIsOffered() throws {
        let result = review("the cucumbre is in the box", "the cabbage is in the box", ["cabbage": 0.25])
        XCTAssertEqual(result.changes.count, 1)
        let change = try XCTUnwrap(result.changes.first)
        XCTAssertEqual([change.from, change.to], ["cucumbre", "cucumber"])
        XCTAssertEqual(change.changeClass, .unknownToKnown)
        XCTAssertEqual(change.reach, .nearest)
        XCTAssertEqual(change.reason, .spelling)
        XCTAssertEqual(try XCTUnwrap(change.confidence), 0.25, accuracy: 1e-9, "the model's, of its own word")
        XCTAssertTrue(change.kept)
    }

    func testTheModelsWordStaysWhereItIsSureOrTheListHasItToo() {
        // Two slips, and sure
        XCTAssertEqual(review("the byicle is red", "the bicycle is red").text, "the bicycle is red")
        XCTAssertEqual(review("the lanterrns is red", "the lantern is red", ["lantern": standard[.unknownToKnown, .twoSlips] + 0.001]).text, "the lantern is red")
        XCTAssertEqual(review("the lanterrns is red", "the lantern is red", ["lantern": standard[.unknownToKnown, .twoSlips] - 0.001]).text, "the lanterns is red")
        // In the front of the list
        XCTAssertEqual(review("the rinosseros sleeps", "the rhinoceros sleeps", ["rhinoceros": standard[.unknownToKnown, .listed]]).text, "the rhinoceros sleeps")
        // The list has "architect", and the sentence calls for more of it
        let longer = review("the arhcitect of the house is old", "the architecture of the house is old")
        XCTAssertEqual(longer.text, "the architecture of the house is old")
        XCTAssertEqual(longer.changes.map(\.reach), [.listed])
    }

    func testOnlyOneWordThatIsClearlyNearIsTheNearest() {
        XCTAssertEqual(GrammarGuard.theNearest(in: ["cucumber"], to: "cucumbre"), "cucumber")
        XCTAssertEqual(GrammarGuard.theNearest(in: ["lanterns", "lantern's"], to: "lanterrns"), "lanterns", "a possessive makes no doubt")
        XCTAssertEqual(GrammarGuard.theNearest(in: ["cuucmbre", "cucumber"], to: "cucumbre"), "cucumber", "what is no word makes no doubt either")
        for (list, typed, why) in [
            ([], "cucumbre", "an empty list"), (["complement", "compliment"], "complament", "two are as near"), (["cabbages"], "cucumbre", "none is near"),
            (["cucumber"], "cucumwer", "one slip, and not a likely one"), (["lamp"], "lammp", "a short word may be anything"), (["cucumbber"], "cucumbre", "no word"),
            (["cuucmbre"], "cucumbre", "no word, whatever the spell checker says"),
        ] as [([String], String, String)] {
            XCTAssertNil(GrammarGuard.theNearest(in: list, to: typed), why)
        }
    }

    /// Nobody is asked how sure he is of the nearest spelling, so a rare word that is right must not have one.
    func testNoNearestSpellingForARareWordThatIsRight() {
        for (typed, reply) in [
            // the list has nothing but what the spell checker takes for a word, or what nobody uses
            ("an overexuberant goat ate the hat", "an exuberant goat ate the hat"), ("we are microdosing the tomatoes", "we are microwaving the tomatoes"),
            ("they pay for reskilling now", "they pay for rescuing now"), ("bring the crudites out", "bring the cruise out"),
            // the word is in the old dictionary
            ("she wrote a book about acidemia", "she wrote a book about anemia"),
            // the list only takes the letter at its edge away
            ("two standups a day are enough", "two standards a day are enough"), ("send me the headcounts tonight", "send me the headlines tonight"),
            ("that title is clickbaity again", "that title is clickable again"), ("we bought a mandoline for the kitchen", "we bought a mandate for the kitchen"),
        ] {
            for sure in [0.05, 0.5, 0.8] { XCTAssertEqual(review(typed, reply, of: sure).text, typed, "for \"\(reply)\" at \(sure)") }
        }
    }

    /// The same with the spell checker of the Mac this runs on.
    func testTheListOfThisMac() {
        Lexicon.$handedIn.withValue(nil) {
            XCTAssertEqual(review("the cucumbre is in the box", "the cabbage is in the box").text, "the cucumber is in the box")
            XCTAssertEqual(review("an overexuberant goat ate the hat", "an exuberant goat ate the hat", of: 0.5).text, "an overexuberant goat ate the hat")
        }
    }

    /// The list of macOS for "jgio" has "how" in it or not, and macOS takes "jgio" for a word or not, as the day goes. Neither matters where
    /// the model is certain.
    func testAHandBesideTheKeys() {
        for lists in [["jgio": []], ["jgio": ["jig", "how"]], [:]] as [[String: [String]]] {
            for accepted in [[], ["jgio"]] as [Set<String>] {
                Lexicon.$handedIn.withValue(Lexicon(lists: lists, accepting: accepted)) {
                    XCTAssertEqual(review("jgio do we open it", "how do we open it").text, "how do we open it")
                    XCTAssertEqual(review("jgio do we open it", "how do we open it", of: standard[.unknownToKnown, .listed] - 0.01).text, "jgio do we open it")
                }
            }
        }
    }

    /// Names, codes, commands and passwords are no misspelt words for the spell checker either.
    func testNoNearestSpellingForWhatTheShieldKeeps() {
        assertStays([
            ("I asked Cucumbre about it", "I asked Cabbage about it"), ("Cucumbre is late again", "Cabbage is late again"), ("Hello,\nthe box is here.\nThanks,\nLavendar", "Hello,\nthe box is here.\nThanks,\nLadder"),
            ("the password is cucumbre here", "the password is cabbage here"), ("log in to lanterrns now", "log in to lanes now"),
            ("rm -rf cucumbre and tell me", "rm -rf cabbage and tell me"), ("run `mv cucumbre box` now", "run `mv cabbage box` now"),
            ("open cucumbre.txt first", "open cabbage.txt first"), ("ask @cucumbre about it", "ask @cabbage about it"), ("the CUCUMBRE box is here", "the CABBAGE box is here"),
        ])
        // The model made two words of it, or one of two
        assertStays([("the cucumbre is in the box", "the cold cabbage is in the box"), ("the cucumbre re is in the box", "the cabbage is in the box")])
        XCTAssertEqual(
            SureModel.review("the cucumbre is in the box", "the cabbage is in the box", words: ["cucumbre"]).text, "the cucumbre is in the box", "the user's own word"
        )
    }

    /// The dictionary of this language has nothing to say to another one.
    func testNoNearestSpellingInAnotherLanguage() {
        assertStays([
            ("el restaurante tiene mesas rojas", "el rest tiene mesas rojas"), ("la problema es importante para nosotros", "la program es imported para nosotros"),
            ("das Problem ist wirklich interessant heute", "das Problem ist wirklich internal heute"),
            // another word nobody knows, which the model changed or left alone
            ("cucumbre marmalaed", "cabbage mustard"), ("the lavendar blooms by the old zorbelk", "the ladder blooms by the old zorbelk"),
        ])
    }

    /// The list is the slow part: it is asked for when a word is not near, and a few times in one review at most.
    func testTheListIsAskedForOnlyWhenItIsNeeded() {
        func lists(_ typed: String, _ reply: String) -> Int {
            Lexicon.shared.forgetEverything()
            _ = review(typed, reply)
            return Lexicon.shared.suggestionLists
        }
        XCTAssertEqual(lists("we sat in teh gardn by the lkae", "we sat in the garden by the lake"), 0)
        XCTAssertEqual(lists("the xlamp is red", "the lamp is red"), 0, "near enough")
        XCTAssertEqual(lists("the minaret is old", "the minute is old"), 0, "a word of its own")
        XCTAssertEqual(lists("the cucumbre is in the box", "the cabbage is in the box"), 1)
        let words = (0..<26).map { k in "cucum" + String(Character(UnicodeScalar(97 + k)!)) + "brezz" }
        // (what macOS says about each of them changes from one hour to the next)
        let unknown = Lexicon(lists: Dictionary(uniqueKeysWithValues: words.map { ($0, []) }))
        let typed = words.map { "the \($0) is here." }.joined(separator: " "), reply = words.map { _ in "the cabbage is here." }.joined(separator: " ")
        let most = GrammarGuard.suggestionListsForOneReview(words: words.count * 4)
        XCTAssertLessThan(most, words.count)
        Lexicon.$handedIn.withValue(unknown) {
            XCTAssertEqual(lists(typed, reply), most)
            XCTAssertEqual(review(typed, reply).text, typed, "what nobody was asked about stays")
        }
    }

    // MARK: Small gaps

    /// The key beside the apostrophe, and the accent that looks like one.
    func testAnotherMarkTypedForTheApostrophe() {
        for (typed, right) in [
            ("I can;t come", "I can't come"), ("it;s late and I;m tired", "it's late and I'm tired"), ("Don;t wait for me", "Don't wait for me"),
            ("I CAN;T COME", "I CAN'T COME"), ("we didn\u{B4}t see it", "we didn't see it"), ("well, (that;s all)", "well, (that's all)"),
            ("don;t wiat for me", "Don't wait for me."),
        ] {
            XCTAssertEqual(review(typed, right).text, right)
        }
        let limit = standard[.apostrophe]
        XCTAssertEqual(review("I can;t come", "I can't come", ["can't": limit + 0.001]).changes.map(\.changeClass), [.apostrophe])
        XCTAssertEqual(review("I can;t come", "I can't come", ["can't": limit - 0.001]).text, "I can;t come")
        assertStays([
            // the model wrote something else, and it is no contraction
            ("I can;t come", "I can come"), ("I can;t come", "I cannot come"), ("we;ll see", "well see"), ("we ate;then we left", "we ate then we left"),
            ("set a;b here", "set a'b here"), ("the lamp;s here", "the lamp's here"),
            // a machine is spoken to
            ("run ls;cd first", "run ls'cd first"), ("grep -v can;t notes.txt", "grep -v can't notes.txt"),
        ])
    }

    /// A misspelt "you" says nothing that could be turned round. But it has to be clear which word it was, and a "no" and a number have
    /// to be certain always.
    func testAMisspeltWordThatSaysWhoOrWhichWay() throws {
        func classes(_ typed: String, _ right: String) -> [Class?] { review(typed, right).changes.map(\.changeClass) }
        for (typed, right, word) in [
            ("can yuo open the box", "can you open the box", "you"), ("we left tehm there", "we left them there", "them"), ("we came bcak adn slept", "we came back and slept", "and"),
            // whatever it is, it is the same person
            ("they gave it to mz aunt", "they gave it to my aunt", "my"),
        ] {
            let result = Lexicon.$handedIn.withValue(Lexicon(lists: ["mz": []])) { review(typed, right, [word: standard[.unknownToKnown, typed.contains("mz") ? .shortWord : .oneSlip] + 0.001]) }
            XCTAssertEqual(result.text, right)
            XCTAssertEqual(Set(result.changes.map(\.changeClass)), [.unknownToKnown], typed)
        }
        for (typed, reply) in [
            ("the lamp is nto red", "the lamp is not red"), ("we have fuor lamps", "we have four lamps"), ("we left wihtout them", "we left without them"), ("can u open the box", "can you open the box"),
            // he or she, her or he, your or our, of or off, from or for
            ("hse has the red lamp", "he has the red lamp"), ("hse has the red lamp", "she has the red lamp"), ("shhe has the red lamp", "he has the red lamp"), ("we saw hre at noon", "we saw her at noon"),
            ("we saw oyur lamp", "we saw your lamp"), ("a cup ofr tea", "a cup of tea"), ("a letter fom her", "a letter from her"),
        ] {
            let limits = SureModel.limits(for: typed), result = review(typed, reply, of: limits[.meaningTurner] - 0.01)
            XCTAssertEqual(result.text, typed)
            XCTAssertEqual(result.changes.map(\.changeClass), [.meaningTurner], typed)
            let limit = limits[.meaningTurner, try XCTUnwrap(result.changes.first).reach]
            XCTAssertEqual(review(typed, reply, of: limit + 0.001).text, reply)
        }
        // Further off a misspelt word is no more than that, and "never" stays "never"
        for (typed, reply) in [("we saw zorbelk there", "we saw him there"), ("we saw hre there", "we saw them there")] {
            XCTAssertEqual(classes(typed, reply), [.unknownToKnown], typed)
        }
        assertStays([("we couldnt come", "we could come")])
    }

    /// A letter may be meant as one, or stand for "and", and nobody can tell without the model being sure.
    func testALetterIsAWordOfItsOwn() {
        for (typed, reply) in [
            ("salt n pepper on the shelf", "salt in pepper on the shelf"), ("the n on my keyboard is loose", "the in on my keyboard is loose"), ("write a t here", "write a it here"),
            ("nine o clock is fine", "nine of clock is fine"), ("plan o is ready", "plan on is ready"), ("let n = 5 here", "let in = 5 here"), ("count from n to 9", "count from in to 9"),
            ("press s or t now", "press is or t now"), ("the letter \"n\" is missing", "the letter \"in\" is missing"), ("a cup o tea", "a cup of tea"),
        ] {
            let result = review(typed, reply, of: SureModel.limits(for: typed)[.meaningTurner] - 0.01)
            XCTAssertEqual(result.text, typed)
            XCTAssertEqual(result.changes.map(\.changeClass), [.meaningTurner], typed)
        }
        XCTAssertEqual(review("a cup o tea", "a cup of tea", of: SureModel.limits(for: "a cup o tea")[.meaningTurner] + 0.01).text, "a cup of tea")
    }
}
