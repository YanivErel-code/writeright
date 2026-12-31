import XCTest
@testable import WriteRightCore

// GrammarGuard for a model that was measured (`MeasuredModel`): which kinds of change it may make
// beyond the common rules, and what stays out of its reach. The sentences are made up.

private typealias Kind = GrammarGuard.Kind

private func offer(
    _ typed: String, _ reply: String, _ latitude: GrammarGuard.Latitude, words: Set<String> = [], without kind: GrammarGuard.Kind? = nil,
    typoFixes: [String: String] = [:]
) -> String {
    GrammarGuard.review(
        original: typed, proposed: reply, personalDictionary: words, latitude: latitude, typoFixes: typoFixes, dictionaryQuestions: nil,
        kinds: latitude.kinds.subtracting(kind.map { [$0] } ?? [])
    ).text
}

final class GrammarGuardMeasuredTests: XCTestCase {
    private let measured: [GrammarGuard.Latitude] = [.measuredLarger, .measuredSmall]

    // MARK: What is let through

    /// Every kind: the larger model may do it, and it is this kind that lets it (without it the text
    /// stays as it was).
    private static let letThrough: [(Kind, typed: String, reply: String)] = [
        (.oneSlip, "Put it on hte shelf.", "Put it on the shelf."),
        (.oneSlip, "I want ot leave early.", "I want to leave early."),
        (.oneSlip, "Hte kettle is on.", "The kettle is on."),
        (.oneSlip, "This si our shed.", "This is our shed."),
        (.oneSlip, "He wore a bron coat.", "He wore a brown coat."),
        (.otherWord, "The kids fee tired after school.", "The kids feel tired after school."),
        (.otherWord, "My shoes were at the font door.", "My shoes were at the front door."),
        (.soundAlike, "Please do not stair at the baker.", "Please do not stare at the baker."),
        (.soundAlike, "We saw a dear in the garden.", "We saw a deer in the garden."),
        (.soundAlike, "I loss my umbrella on the tram.", "I lost my umbrella on the tram."),
        (.soundAlike, "He wants to cell his bike.", "He wants to sell his bike."),
        (.apostrophe, "Were out of flour again.", "We're out of flour again."),
        (.apostrophe, "I think its open now.", "I think it's open now."),
        (.seriousOrSeries, "It was a series mistake.", "It was a serious mistake."),
        (.seriousOrSeries, "We watched a serious of short films.", "We watched a series of short films."),
        (.seriousOrSeries, "The new serious starts in autumn.", "The new series starts in autumn."),
        (.smallWord, "The class starts in Tuesday.", "The class starts on Tuesday."),
        (.smallWord, "It it cold in here.", "It is cold in here."),
        (.howItIsDone, "The move went smooth.", "The move went smoothly."),
        (.howItIsDone, "That was a clearly answer.", "That was a clear answer."),
        (.whoseItIs, "I found my brothers jacket.", "I found my brother's jacket."),
        (.whoseItIs, "We met at my aunts wedding.", "We met at my aunt's wedding."),
        (.missingSpace, "We can waitfor the bus.", "We can wait for the bus."),
        (.missingSpace, "Hang it nextto the mirror.", "Hang it next to the mirror."),
        (.missingSpace, "Where did-we park?", "Where did we park?"),
        (.doubledWord, "They live at at the harbor.", "They live at the harbor."),
        (.doubledWord, "The soup is is ready.", "The soup is ready."),
        (.sentenceCapital, "we painted the hall on Sunday.", "We painted the hall on Sunday."),
        (.properCapital, "They got married in august.", "They got married in August."),
    ]

    static var sentences: [(String, String)] { letThrough.map { ($0.typed, $0.reply) } }

    func testEveryKindOfRepairTheLargerModelMayMake() {
        for (kind, typed, reply) in Self.letThrough {
            XCTAssertEqual(offer(typed, reply, .measuredLarger), reply, "\(kind) is not let through")
            XCTAssertEqual(offer(typed, reply, .measuredLarger, without: kind), typed, "\(kind) is not what lets it through")
        }
        XCTAssertEqual(Set(Self.letThrough.map(\.0)), Set(Kind.allCases), "a kind without a sentence")
    }

    /// The small one: the kinds it was counted to be right in, and no other.
    func testTheSmallModelMayMakeOnlyTheRepairsItIsRightIn() {
        let kinds: Set<Kind> = [.missingSpace, .doubledWord, .seriousOrSeries, .whoseItIs, .soundAlike, .howItIsDone, .properCapital]
        XCTAssertEqual(GrammarGuard.Latitude.measuredSmall.kinds, kinds)
        for (kind, typed, reply) in Self.letThrough {
            XCTAssertEqual(offer(typed, reply, .measuredSmall), kinds.contains(kind) ? reply : typed, "\(kind)")
        }
    }

    /// Every other model is checked as before: none of it is let through.
    func testNoOtherModelMayMakeThem() {
        XCTAssertTrue(GrammarGuard.Latitude.strict.kinds.isEmpty)
        XCTAssertTrue(GrammarGuard.Latitude.wide.kinds.isEmpty)
        for (kind, typed, reply) in Self.letThrough {
            XCTAssertEqual(offer(typed, reply, .strict), typed, "\(kind)")
        }
    }

    /// The capital of a sentence alone is a repair; so is any of these beside the common ones.
    func testTheyStandBesideTheCommonRepairs() {
        XCTAssertEqual(
            offer("i loss my umbrela on hte tram, so im wet.", "I lost my umbrella on the tram, so I'm wet.", .measuredLarger),
            "I lost my umbrella on the tram, so I'm wet."
        )
    }

    // MARK: What no model may do

    private func assertLeft(_ typed: String, _ reply: String, words: Set<String> = [], _ message: String = "", line: UInt = #line) {
        for latitude in measured {
            XCTAssertEqual(offer(typed, reply, latitude, words: words), typed, "\(latitude) \(message)", line: line)
        }
    }

    func testCodesNumbersAndAddressesStay() {
        assertLeft("The parcel 4QX771ZR09 is at gate 17.", "The parcel 4QX771ZR90 is at gate 71.")
        assertLeft("Look at https://exampel.com/teh first.", "Look at https://example.com/the first.")
        assertLeft("Write to mira@exmaple.com today.", "Write to mira@example.com today.")
        assertLeft("Run it with --verbsoe set.", "Run it with --verbose set.")
        assertLeft("It is in ~/Dcouments/taxes now.", "It is in ~/Documents/taxes now.")
        assertLeft("We paid $18.40 for it.", "We paid $18.90 for it.")
        assertLeft("Ask for NSE at the desk.", "Ask for SEN at the desk.")
    }

    func testWordsOfThePersonalDictionaryStay() {
        for word in ["hte", "wodk", "nextto", "brothers"] {
            let reply = ["hte": "the", "wodk": "work", "nextto": "next to", "brothers": "brother's"][word]!
            assertLeft("Hang the \(word) mirror up.", "Hang the \(reply) mirror up.", words: [word], word)
        }
    }

    /// A word the dictionary does not know at the start of a sentence may be a name.
    func testANameNobodyKnowsStays() {
        assertLeft("Solveig is bringing the salad.", "Solving is bringing the salad.")
        assertLeft("Solveig brought the salad.", "Solving brought the salad.")
        assertLeft("Solveig salad again today.", "Solving salad again today.", "more than one slip away")
        assertLeft("Brenn is late again.", "Brent is late again.")
        assertLeft("Tavel, can you call the plumber?", "Travel, can you call the plumber?")
        assertLeft("Tavel has the keys.", "Travel has the keys.")
        assertLeft("Yesterday Tavel had the keys.", "Yesterday Travel had the keys.")
        assertLeft("Ask Rosne about it.", "Ask Rosen about it.")
        assertLeft("We met Hsi at noon.", "We met his at noon.")
        assertLeft("Bron coats are cheap here.", "Brown coats are cheap here.", "not a word sentences open with")
        // What sentences open with, and one slip in a word that does not stand like a name, are repaired
        XCTAssertEqual(offer("Tehre is a bus at nine.", "There is a bus at nine.", .measuredLarger), "There is a bus at nine.")
        XCTAssertEqual(offer("Pleese close the window.", "Please close the window.", .measuredLarger), "Please close the window.")
        XCTAssertEqual(offer("Unfortunatly, it rained.", "Unfortunately, it rained.", .measuredLarger), "Unfortunately, it rained.")
        XCTAssertEqual(offer("However, Itt rained.", "However, It rained.", .measuredLarger), "However, Itt rained.")
    }

    /// Uncommon names where names stand, and every word the spell checker thinks of for them.
    func testNoSuggestionForANameIsTaken() {
        let places = [
            "% is late.", "%, can you help me?", "% called me at noon.", "% and I agree on it.", "% will come later.", "% Berg is here.",
            "%'s bike is new.", "% probably knows it.",
        ]
        var proposals = 0
        for name in ["Solveig", "Ilse", "Elif", "Joost", "Fenna", "Ngozi", "Chidi", "Parisa", "Aroha", "Tane", "Dov", "Gidon", "Cem", "Defne"] {
            for word in Set(Lexicon.shared.suggestions(for: name.lowercased()) + Lexicon.shared.suggestions(for: name))
            where word != name.lowercased() && word.count > 1 {
                for place in places {
                    proposals += 1
                    assertLeft(
                        place.replacingOccurrences(of: "%", with: name),
                        place.replacingOccurrences(of: "%", with: word.prefix(1).uppercased() + word.dropFirst())
                    )
                }
            }
        }
        XCTAssertGreaterThan(proposals, 100)
    }

    func testShortNamesAndInitialsStay() {
        assertLeft("ask noa about it", "ask nao about it")
        assertLeft("the aws bill is high", "the was bill is high")
        assertLeft("give it to eda later", "give it to dea later")
        for latitude in measured {
            XCTAssertEqual(offer("i will ask kat", "i will ask at", latitude, typoFixes: ["kat": "at"]), "i will ask kat")
        }
        assertLeft("the arg is missing", "the rag is missing")
        assertLeft("the idk is on him", "the kid is on him")
        assertLeft("the config is gone", "the confit is gone")
        XCTAssertEqual(offer("i saw tis at the door", "i saw its at the door", .measuredSmall), "i saw tis at the door")
    }

    func testWordsThatTurnTheMeaningStay() {
        assertLeft("Take a note of it.", "Take a not of it.")
        assertLeft("It is not here.", "It is now here.")
        assertLeft("I can come on Monday.", "I can't come on Monday.")
        assertLeft("He never eats meat.", "He ever eats meat.")
        assertLeft("She told him to wait.", "She told her to wait.")
        assertLeft("The letter is to my aunt.", "The letter is from my aunt.")
        assertLeft("We have more chairs.", "We have fewer chairs.")
        assertLeft("They won the game.", "They own the game.", "a word with a twin")
    }

    func testNoWordIsAddedOrTakenAway() {
        assertLeft("She is manager of the shop.", "She is the new manager of the shop.")
        assertLeft("Bring the blue folder.", "Bring the folder.")
        assertLeft("Close the window please.", "Kindly close the window please.")
        assertLeft("The bread is very dry.", "The bread is rather dry.")
    }

    func testAnotherLanguageStays() {
        assertLeft("wir gehen heute in die stadt", "wire green haute in die stand")
        assertLeft("ni idea de eso, luego te digo", "in idea de eso, lego te dig")
        assertLeft("toda raba le kulam", "today rabbi le kulam")
    }

    // MARK: Where a kind ends

    func testSeriesAndSeriousOnlyWhereTheOtherFits() {
        assertLeft("He was serius about it.", "He was series about it.")
        assertLeft("We watched a series of talks.", "We watched a serious of talks.")
        assertLeft("The series was too long.", "The serious was too long.")
        assertLeft("The burn is serious enough.", "The burn is series enough.")
        assertLeft("They are very serious people.", "They are very series people.")
    }

    func testPiecePeaceAndTheOtherPairsStayAMatterOfTheSentence() {
        assertLeft("I want some peace and quiet.", "I want some piece and quiet.")
        assertLeft("She ate a piece of cake.", "She ate a peace of cake.")
        assertLeft("They moved their piano.", "They moved there piano.")
        XCTAssertEqual(offer("She ate a peace of cake.", "She ate a piece of cake.", .measuredLarger), "She ate a piece of cake.")
    }

    func testTwoWaysOfWritingOneWordStay() {
        assertLeft("The colour is too dark.", "The color is too dark.")
        assertLeft("He travelled by train.", "He traveled by train.")
        assertLeft("We cancelled the visit.", "We canceled the visit.")
        assertLeft("The theatre is new.", "The theater is new.")
        assertLeft("We must organise it.", "We must organize it.")
        assertLeft("The grey wall is wet.", "The gray wall is wet.")
        assertLeft("She ran towards the gate.", "She ran toward the gate.")
        assertLeft("She has a driving licence.", "She has a driving license.")
        assertLeft("Drive slow past the school.", "Drive slowly past the school.")
        assertLeft("He works hard every day.", "He works hardly every day.")
    }

    /// What a text says twice is what the thing is called; and a letter beside the right key at the
    /// start of a word is not a slip the dictionary can vouch for.
    func testAnUnknownWordThatIsNoPlainSlipStays() {
        assertLeft("The bron coat and the bron hat are new.", "The brown coat and the brown hat are new.")
        assertLeft("It was rery cold.", "It was very cold.")
    }

    func testItsAndItsWithAnApostropheWhereTheSentenceIsPlain() {
        assertLeft("It's raining again.", "Its raining again.")
        assertLeft("The goat shook its beard.", "The goat shook it's beard.")
        assertLeft("Were you at home?", "We're you at home?")
    }

    func testAnotherFirstLetterIsAnotherWord() {
        assertLeft("The bed is in the hall.", "The red is in the hall.")
        assertLeft("I lost my hat again.", "I lost my cat again.")
        XCTAssertEqual(offer("Use whither spoon you like.", "Use thither spoon you like.", .measuredLarger), "Use whither spoon you like.")
    }

    func testWhatTheVerbNeedsStays() {
        assertLeft("Advise me on the paint.", "Advice me on the paint.")
        assertLeft("Do not lay the blame on him.", "Do not lie the blame on him.")
        assertLeft("I wonder why Nora choose it.", "I wonder why Nora chooses it.", "it may be \"chose\"")
        assertLeft("She teached him to juggle.", "She reached him to juggle.")
        XCTAssertEqual(offer("She teached him to juggle.", "She taught him to juggle.", .measuredLarger), "She taught him to juggle.")
        XCTAssertNotEqual(offer("We watched a alive show.", "We watched an live show.", .measuredLarger), "We watched an live show.")
        XCTAssertEqual(offer("He was given free rain here.", "He was given free reign here.", .measuredLarger), "He was given free rain here.")
        XCTAssertEqual(offer("He was given free rain here.", "He was given free rein here.", .measuredLarger), "He was given free rein here.")
    }

    func testAPluralStaysAPlural() {
        assertLeft("Three drivers coats are missing.", "Three driver's coats are missing.")
        assertLeft("The dogs bowl over everyone.", "The dog's bowl over everyone.")
        assertLeft("My sisters often visit.", "My sister's often visit.")
        assertLeft("All teachers rooms were cold.", "All teacher's rooms were cold.")
        assertLeft("The boys went home.", "The boy's went home.")
    }

    func testNamesOfMachinesAndProjectsAreNotTakenApart() {
        assertLeft("Restart the server buildat first.", "Restart the server build at first.")
        assertLeft("Push it to the branch fixfor today.", "Push it to the branch fix for today.")
        assertLeft("The buildat page and the buildat list are new.", "The build at page and the build at list are new.", "twice")
        assertLeft("The dogbark woke me up.", "The dog bark woke me up.", "no small word in it")
        assertLeft("We ate at hasan yesterday.", "We ate at has an yesterday.")
        assertLeft("The nightshift is short.", "The night shift is short.", "a word")
        assertLeft("Iindoor plants need light.", "I indoor plants need light.")
        assertLeft("Dinner is allmost ready.", "Dinner is all most ready.")
        assertLeft("The cutof is on Friday.", "The cut of is on Friday.")
        assertLeft("I am on-call this week.", "I am on call this week.")
        assertLeft("The check-in was quick.", "The check in was quick.")
        // Two small words, or "the" at the end, are no name
        XCTAssertEqual(offer("Restart the server withthe new key.", "Restart the server with the new key.", .measuredLarger), "Restart the server with the new key.")
    }

    func testWhatStandsTwiceByRightStays() {
        assertLeft("Please log in in the morning.", "Please log in the morning.")
        assertLeft("She turned the lamp on on Monday.", "She turned the lamp on Monday.")
        assertLeft("What it is is a mess.", "What it is a mess.")
        assertLeft("If you can can the peaches, do.", "If you can the peaches, do.")
        assertLeft("I know that that is wrong.", "I know that is wrong.")
        assertLeft("He had had enough of it.", "He had enough of it.")
        assertLeft("It was very very cold.", "It was very cold.")
        assertLeft("It is is is broken.", "It is is broken.", "three times")
        XCTAssertEqual(offer("Can can you carry the bucket?", "Can you carry the bucket?", .measuredLarger), "Can you carry the bucket?")
    }

    func testASmallLetterAtTheStartStaysWithoutAClosingMark() {
        assertLeft("on my way, five more minutes", "On my way, five more minutes")
        assertLeft("see you there", "See you there.")
        assertLeft("ok fine.", "Ok fine.", "too short to call it a sentence")
        assertLeft("they said it may march on.", "they said it may March on.")
    }

    /// The last word of a text without a closing mark may not be finished.
    func testTheWordBeingTypedIsNotExchanged() {
        assertLeft("I wonder whether", "I wonder weather")
        assertLeft("She ordered the comp", "She ordered the computer")
        assertLeft("we need more informati", "we need more information")
        assertLeft("the room had a stair", "the room had a stare")
        assertLeft("the kids fee", "the kids feel")
        XCTAssertEqual(offer("the rent went up by ten dollar", "the rent went up by ten dollars", .measuredLarger), "the rent went up by ten dollars")
        XCTAssertEqual(offer("we will talk tomorow", "we will talk tomorrow", .measuredLarger), "we will talk tomorrow")
    }

    func testAPieceOfABrokenWordIsNotAWord() {
        assertLeft("Is it still ava ilable?", "Is it still Ava ilable?")
        assertLeft("What are you doing toni ght?", "What are you doing Toni ght?")
        assertLeft("The dog hasan old leash.", "The dog Hasan old leash.")
        XCTAssertEqual(offer("Is it still ava ilable?", "Is it still available?", .measuredLarger), "Is it still available?")
    }

    func testTechnicalWordsAndHalfWordsStay() {
        assertLeft("Install numpy before lunch.", "Install bumpy before lunch.")
        assertLeft("Check the semver of it.", "Check the server of it.")
        assertLeft("Move tha box over.", "Move the box over.")
        for latitude in measured {
            XCTAssertEqual(offer("Send the ctx along.", "Send the cox along.", latitude, typoFixes: ["ctx": "cox"]), "Send the ctx along.")
            XCTAssertEqual(offer("Show me the kpi list.", "Show me the koi list.", latitude, typoFixes: ["kpi": "koi"]), "Show me the kpi list.")
        }
        assertLeft("Start the testrig again.", "Start the testing again.")
        XCTAssertEqual(offer("Start the testting again.", "Start the testing again.", .measuredLarger), "Start the testing again.")
        XCTAssertEqual(
            offer("Move tha box over.", "Move the box over.", .measuredLarger, typoFixes: ["tha": "the"]), "Move tha box over."
        )
    }

    /// Two who came to the same short word by themselves: the typo fixer and the model.
    func testAShortWordTheTypoFixerReadsTheSame() {
        XCTAssertEqual(offer("The door wqs open.", "The door was open.", .measuredLarger), "The door wqs open.")
        XCTAssertEqual(offer("The door wqs open.", "The door was open.", .measuredLarger, typoFixes: ["wqs": "was"]), "The door was open.")
        XCTAssertEqual(offer("The door wqs open.", "The door was open.", .measuredLarger, typoFixes: ["wqs": "wash"]), "The door wqs open.")
    }

    /// The more kinds, the more questions: a long text with all of them stays within the limits of
    /// one review and is still done in good time.
    func testALongTextStaysWithinTheLimits() {
        let typed = Self.letThrough.map(\.typed).joined(separator: " "), reply = Self.letThrough.map(\.reply).joined(separator: " ")
        let original = [typed, typed].joined(separator: "\n"), proposed = [reply, reply].joined(separator: "\n")
        Lexicon.shared.forgetEverything()
        let before = Lexicon.shared.questions
        let result = GrammarGuard.review(original: original, proposed: proposed, personalDictionary: [], latitude: .measuredLarger)
        XCTAssertLessThanOrEqual(
            Lexicon.shared.questions - before, 2 * GrammarGuard.dictionaryQuestionsForOneReview(words: GrammarGuard.tokenize(original).count)
        )
        XCTAssertNotEqual(result.text, original)
        // With hardly any questions left everything stays as typed
        Lexicon.shared.forgetEverything()
        let poor = GrammarGuard.review(
            original: original, proposed: proposed, personalDictionary: [], latitude: .measuredLarger, dictionaryQuestions: 5
        )
        XCTAssertEqual(poor.text, original)
    }

    // MARK: Found with sentences from daily use

    /// "Are you" asks: the verb is no slip for the noun in front of it. For every model.
    func testAVerbIsHeldByTheWordItAsks() {
        for (typed, reply) in [
            ("The lamp are you sure it works?", "The lamp is you sure it works?"),
            ("The kettle do we need a new one?", "The kettle does we need a new one?"),
            ("The boxes is it safe to lift them?", "The boxes are it safe to lift them?"),
            ("The tickets was I meant to bring them?", "The tickets were I meant to bring them?"),
        ] {
            for latitude in measured + [.strict, .wide] { XCTAssertEqual(offer(typed, reply, latitude), typed, "\(latitude)") }
        }
        for (typed, reply) in [
            ("The lamp are broken.", "The lamp is broken."), ("What does you want?", "What do you want?"),
            ("The boxes is heavy.", "The boxes are heavy."), ("You was late.", "You were late."),
        ] {
            for latitude in measured + [.strict] { XCTAssertEqual(offer(typed, reply, latitude), reply, "\(latitude)") }
        }
    }

    /// The last word of a chat line without a full stop: a verb behind "a piece of" is no unfinished word.
    func testAVerbWrittenForItsNounIsRepairedAlsoAtTheVeryEnd() {
        for latitude in measured {
            XCTAssertEqual(offer("she gave me a good piece of advise", "she gave me a good piece of advice", latitude), "she gave me a good piece of advice")
            XCTAssertEqual(offer("now take a deep breathe", "now take a deep breath", latitude), "now take a deep breath")
            XCTAssertEqual(offer("what would you advise", "what would you advice", latitude), "what would you advise")
            XCTAssertEqual(offer("I wonder whether", "I wonder weather", latitude), "I wonder whether")
        }
    }

    /// Neither of the two models knows what "jgio" is; the place and the keys say it.
    func testTheQuestionWordIsWrittenForAModelThatTakesItForAName() async throws {
        func meant(_ text: String, _ words: Set<String> = []) -> String {
            GrammarGuard.withTheQuestionWordThatWasMeant(in: text, personalDictionary: words)
        }
        XCTAssertEqual(meant("hi, jgio do I turn this off?"), "hi, how do I turn this off?")
        XCTAssertEqual(meant("jgio can i print two pages"), "how can i print two pages")
        for right in [
            "hi, gila do you want to come?", "gila is the one who called", "ask jgio do I need it", "Jgio do I need a coat?",
            "how do I turn this off?", "hi, what do I bring?", "hi, marta do I need a coat?", "hi, joost do I need a coat?", "so, now can I go?",
        ] {
            XCTAssertEqual(meant(right), right)
        }
        XCTAssertEqual(meant("jgio do I start it?", ["jgio"]), "jgio do I start it?")

        // (`reader` is given the word as it was typed)
        for model in [MeasuredModel.larger, .small] {
            let result = try await GrammarProofreader.suggestion(
                for: "hi, jgio do I turn this off?", engine: .measuredModel(model), personalDictionary: [], typoFixer: { $0 },
                // as the models answer: they leave what they are given
                ask: { text, _ in GrammarProofreader.Answer(content: text.replacingOccurrences(of: "hi,", with: "Hi,"), finishReason: "stop", latencyMs: 1) }
            )
            XCTAssertEqual(result?.corrected, "Hi, how do I turn this off?", "\(model)")
        }
    }
}
