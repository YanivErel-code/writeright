import XCTest
@testable import WriteRightCore

/// Suggestions people saw or missed, and the neighbours of each: what must be offered and what
/// must not.
final class GrammarGuardSentencesTests: XCTestCase {
    private func offered(_ typed: String, _ reply: String) -> String? {
        let text = GrammarGuard.offer(original: typed, proposed: reply)
        return text == typed ? nil : text
    }

    // MARK: "its" in front of a possessive

    func testItsInFrontOfAPossessiveGetsItsApostrophe() {
        for (typed, reply) in [
            ("Its his bike", "It's his bike."),
            ("its my turn", "It's my turn."),
            ("Sorry, its my fault", "Sorry, it's my fault."),
            ("I think its their car", "I think it's their car."),
            ("tell her its ours", "Tell her it's ours."),
            ("Its time to go", "It's time to go."),
            ("I think its time we left", "I think it's time we left."),
        ] {
            XCTAssertEqual(offered(typed, reply), reply, typed)
        }
    }

    func testAPossessiveItsStays() {
        for (typed, reply) in [
            ("The dog wagged its tail.", "The dog wagged it's tail."),
            ("The shop lost its licence.", "The shop lost it's licence."),
            ("Its time has come.", "It's time has come."),
        ] {
            XCTAssertNil(offered(typed, reply), typed)
        }
    }

    func testAPossessivePronounIsNeverExchanged() {
        XCTAssertNil(offered("Its his bike", "Its my bike."))
        XCTAssertNil(offered("It is his bike", "It is my bike."))
        XCTAssertNil(offered("Hers was much bigger.", "Her was much bigger."))
        XCTAssertNil(offered("Ours is on the left.", "Our is on the left."))
        XCTAssertNil(offered("Yours arrived first.", "Your arrived first."))
        // The apostrophe is offered, the wrong person is not
        XCTAssertEqual(offered("Its his bike", "It's my bike."), "It's his bike.")
    }

    // MARK: "Im", "hed"

    func testAContractionTypedWithACapitalGetsItsApostrophe() {
        for (typed, reply) in [
            ("Im not ready yet.", "I'm not ready yet."),
            ("It's late and Im tired.", "It's late and I'm tired."),
            ("Ive seen it.", "I've seen it."),
            ("Hes on the phone.", "He's on the phone."),
            ("He said hed call later.", "He said he'd call later."),
            ("You shouldve asked.", "You should've asked."),
        ] {
            XCTAssertEqual(offered(typed, reply), reply, typed)
        }
    }

    // MARK: Forms

    func testNeverDoesNotCallForABaseForm() {
        XCTAssertNil(offered("Its owner never came back.", "Its owner never come back."))
        XCTAssertEqual(offered("He did never came back.", "He did never come back."), "He did never come back.")
    }

    func testYoureInPlaceOfYourDoesNotMakeAVerbOfTheNoun() {
        XCTAssertNil(offered("It's you're turn now.", "It's you're turning now."))
        XCTAssertNil(offered("Is you're train at 5:20?", "Is you're training at 5:20?"))
    }

    // MARK: Words that sound alike

    func testACommonWordDoesNotBecomeItsRareNeighbour() {
        for (typed, reply) in [
            ("we will proceed with the launch", "We will precede with the launch."),
            ("the effect was minor", "The effect was miner."),
            ("I have access to the folder", "I have excess to the folder."),
            ("the meeting is later today", "The meeting is latter today."),
            ("we were here an hour ago", "We were here an our ago."),
            ("they will emigrate next year", "They will immigrate next year."),
            ("she goes to college", "She goes to collage."),
        ] {
            XCTAssertNil(offered(typed, reply), typed)
        }
    }

    func testPieceAndPeace() {
        XCTAssertNil(offered("a piece of cake", "A peace of cake."))
        XCTAssertEqual(offered("a peace of cake", "A piece of cake."), "A piece of cake.")
        XCTAssertEqual(offered("it gives me piece of mind", "It gives me peace of mind."), "It gives me peace of mind.")
    }

    func testAnObjectAtTheEndStaysAnObject() {
        XCTAssertNil(offered("this cake is for you and me", "This cake is for you and I."))
        XCTAssertNil(offered("she told him", "She told he."))
        XCTAssertEqual(offered("My brother and me went home.", "My brother and I went home."), "My brother and I went home.")
    }

    // MARK: Spelling

    func testSeriusIsSeriousAndNotSeries() {
        XCTAssertNil(offered("Are you serius about moving?", "Are you series about moving?"))
        XCTAssertEqual(offered("Are you serius about moving?", "Are you serious about moving?"), "Are you serious about moving?")
        XCTAssertNil(offered("The new series starts on Monday.", "The new serious starts on Monday."))
    }

    func testAKeyNextToTheRightOne() {
        for (typed, reply) in [
            ("Thanks for yohr help.", "Thanks for your help."),
            ("We met last yime.", "We met last time."),
            ("The bkue one is mine.", "The blue one is mine."),
            ("Stop by ecery week.", "Stop by every week."),
        ] {
            XCTAssertEqual(offered(typed, reply), reply, typed)
        }
        XCTAssertTrue(Slip.keysAreNeighbours("h", "u") && Slip.keysAreNeighbours("h", "y") && Slip.keysAreNeighbours("n", "h"))
        XCTAssertFalse(Slip.keysAreNeighbours("a", "p"))
    }

    func testHalfOfASplitWordIsNotRepairedAlone() {
        XCTAssertNil(offered("Pad the stri ng with zeros.", "Pad the stir ng with zeros."))
        XCTAssertNil(offered("Your confirma tion came.", "Your confirm tion came."))
    }

    func testAnAbbreviationDoesNotEndTheSentence() {
        XCTAssertNil(offered("They close at 9:00 p.m. on weekends.", "They close at 9:00 p.m. On weekends."))
        // A capital is offered together with a repair, so only a text with one shows the rule
        XCTAssertEqual(
            offered("They close at 9:00 p.m. on weeekends.", "They close at 9:00 p.m. On weekends."),
            "They close at 9:00 p.m. on weekends."
        )
    }

    func testAWordTypedTwice() {
        XCTAssertEqual(offered("The lease ends, so we we need to decide.", "The lease ends, so we need to decide."), "The lease ends, so we need to decide.")
        XCTAssertNil(offered("Please log in in the morning.", "Please log in the morning."))
    }

    func testThreeLettersWithOneLeftOut() {
        XCTAssertEqual(offered("Read it in your spare tme.", "Read it in your spare time."), "Read it in your spare time.")
        for (typed, reply) in [
            ("Put it in the tmp folder.", "Put it in the temp folder."),
            ("ask the usr first", "Ask the user first."),
            ("the src is on the server", "The source is on the server."),
            ("tbh it was fine", "Tub it was fine."),
            ("rn we are at home", "Run we are at home."),
        ] {
            XCTAssertNil(offered(typed, reply), typed)
        }
    }

    func testAShortWordIsRepairedWhenTheTypoFixerAndTheModelAgree() async throws {
        for (typed, fixed) in [("hte", "the"), ("ofr", "for"), ("abd", "and"), ("tge", "the")] {
            let text = "We waited \(typed) whole day.", now = "We waited \(fixed) whole day."
            XCTAssertEqual(GrammarGuard.offer(original: text, proposed: now), text, typed)
            XCTAssertEqual(GrammarGuard.offer(original: text, proposed: now, typoFixes: [typed: fixed]), now, typed)
            // The other word of the two is not what they agreed on
            XCTAssertEqual(GrammarGuard.offer(original: text, proposed: now, typoFixes: [typed: "tea"]), text, typed)
            let result = try await GrammarProofreader.suggestion(
                for: text, engine: .bundledModel, personalDictionary: [], typoFixer: { _ in now },
                ask: { sent, _ in GrammarProofreader.Answer(content: sent, finishReason: "stop", latencyMs: 1) }
            )
            XCTAssertEqual(result?.corrected, now, typed)
        }
        // A word of the personal dictionary stays, whoever agrees
        XCTAssertEqual(
            GrammarGuard.offer(original: "ask hte team", proposed: "ask the team", personalDictionary: ["hte"], typoFixes: ["hte": "the"]),
            "ask hte team"
        )
        XCTAssertEqual(GrammarProofreader.typoFixes(from: "Hte cat, teh dog", to: "The cat, the dog"), ["hte": "the", "teh": "the"])
        XCTAssertEqual(GrammarProofreader.typoFixes(from: "eachother went", to: "each other went"), [:])
    }

    func testALetterInFrontOfAWordIsAName() {
        XCTAssertNil(offered("vnext is ready to ship", "Next is ready to ship."))
        XCTAssertNil(offered("We moved it to vnext.", "We moved it to next."))
        XCTAssertEqual(offered("Close the rdoor.", "Close the door."), "Close the door.")
        XCTAssertEqual(offered("Close tthe door.", "Close the door."), "Close the door.")
    }

    // MARK: A repair that needs no model

    func testItsInFrontOfAPossessiveIsRepairedWithoutTheModel() async throws {
        let certain = GrammarGuard.withCertainApostrophes
        XCTAssertEqual(certain("Its his bike"), "It's his bike")
        XCTAssertEqual(certain("I think its ours, and its my turn"), "I think it's ours, and it's my turn")
        for text in [
            "The dog wagged its tail.", "It's his bike", "Its history is long.", "its hers.example.com now", "see docs/its his",
            "the bits his brother sold", "its, my friend, over", "Its mineral content is high.",
        ] {
            XCTAssertEqual(certain(text), text)
        }
        // The model exchanges the owner, as the bundled one does, or does not answer at all
        for answer in ["It's my bike.", "Its my bike.", nil] as [String?] {
            let result = try await GrammarProofreader.suggestion(
                for: "Its his bike", engine: .bundledModel, personalDictionary: [], typoFixer: { $0 },
                ask: { sent, _ in
                    XCTAssertEqual(sent, "It's his bike")
                    return answer.map { GrammarProofreader.Answer(content: $0, finishReason: "stop", latencyMs: 1) }
                }
            )
            print("CERTAIN| \(answer ?? "no answer") -> \(result?.corrected ?? "nothing")")
            XCTAssertTrue(["It's his bike", "It's his bike."].contains(result?.corrected ?? ""), "\(answer ?? "no answer"): \(result?.corrected ?? "nothing")")
        }
    }

    func testTheInstantFixerLeavesALetterInFrontOfAWordAlone() {
        let fixer = FastTypoCorrector()
        let fixed = { (text: String) in fixer.applyLiveCorrectionsToSentence(text, personalDictionary: []) }
        XCTAssertEqual(fixed("vnext is ready "), "Vnext is ready ")
        XCTAssertEqual(fixed("we moved it to vnext today "), "We moved it to vnext today ")
        XCTAssertEqual(fixed("close the rdoor now "), "Close the rdoor now ", "nor is it mended by letters alone")
        XCTAssertEqual(fixed("close tthe door now "), "Close the door now ")
        XCTAssertTrue(Slip.isALetterInFront(of: "next", typed: "vnext"))
        XCTAssertFalse(Slip.isALetterInFront(of: "door", typed: "rdoor"))
        XCTAssertFalse(Slip.isALetterInFront(of: "the", typed: "tthe"))
        XCTAssertFalse(Slip.isALetterInFront(of: "as", typed: "was"))
    }

    // MARK: Two keys hit at once

    func testTwoKeysHitAtOnceInAShortWord() {
        for (typed, reply) in [
            ("Tell me jhow it works.", "Tell me how it works."),
            ("Tell me hjow it works.", "Tell me how it works."),
            ("This is rfor you.", "This is for you."),
            ("We are nmot late.", "We are not late."),
        ] {
            XCTAssertEqual(offered(typed, reply), reply, typed)
        }
        // It does not make another word the likelier one
        XCTAssertEqual(offered("I think thut is fine.", "I think that is fine."), "I think that is fine.")
        XCTAssertEqual(offered("Entry is rfee today.", "Entry is free today."), "Entry is free today.")
        XCTAssertNil(offered("Entry is rfee today.", "Entry is fee today."))
        // A letter from elsewhere on the keyboard is no such slip, and neither is another word
        XCTAssertNil(offered("We ship vnext today.", "We ship next today."))
        XCTAssertNil(offered("Tell me phow it works.", "Tell me how it works."))
        XCTAssertNil(offered("They wear hats.", "They ear hats."))
        XCTAssertNil(offered("Tell me jgiw it works.", "Tell me when it works."))
    }

    // MARK: Nothing to offer is not the same as no mistakes

    func testUnknownWordsAreNamed() async {
        func answer(_ text: String, _ words: Set<String> = []) async -> GrammarProofreader.NothingToOffer {
            await GrammarProofreader.nothingToOffer(for: text, personalDictionary: words)
        }
        let one = await answer("The xkvb is on the table.")
        XCTAssertEqual(one.unknownWords, ["xkvb"])
        XCTAssertEqual(one.message, "No correction found, but WriteRight does not know “xkvb”.")
        XCTAssertEqual(one.shortMessage, "WriteRight does not know “xkvb”")
        let atTheStart = await answer("Xkvb is on the table, and the xkvb is red.")
        XCTAssertEqual(atTheStart.unknownWords, ["xkvb"])
        let two = await answer("The xkvb and the qwrtz are on the table.")
        XCTAssertEqual(two.message, "No correction found, but WriteRight does not know “xkvb” and “qwrtz”.")
        let three = await answer("The xkvb, the qwrtz and the zzgh are on the table.")
        XCTAssertEqual(three.message, "No correction found, but WriteRight does not know “xkvb”, “qwrtz” and 1 more word.")
        for clean in [
            "The lamp is on the table.", "It's late, and I'm tired.", "We met kristin at noon.", "Ask Xkvb about it.",
            "Run kubectl apply again.", "See https://shop.example.com/xkvb for more.", "The code is XKVB-2231.",
            "Mail me at xkvb@example.com tonight.", "tbh I like it.", "The mgmt team met at noon.", "The colour is grey.",
        ] {
            let result = await answer(clean)
            XCTAssertTrue(result.isClean, "\(clean): \(result.unknownWords)")
            XCTAssertEqual(result.message, "No mistakes found.")
            XCTAssertEqual(result.shortMessage, "No mistakes found")
        }
        let learned = await answer("The xkvb is on the table.", ["xkvb"])
        XCTAssertTrue(learned.isClean, "a word of the personal dictionary is known")
    }

    // MARK: A question word with the hand beside the keys

    func testAQuestionWordTypedWithTheHandBesideTheKeys() {
        for (typed, reply) in [
            ("hi, jgio do I turn this off?", "Hi, how do I turn this off?"),
            ("jiow would you say it?", "How would you say it?"),
            ("Thanks, whrsn is the meeting?", "Thanks, when is the meeting?"),
            ("ewhu did she leave?", "Why did she leave?"),
        ] {
            XCTAssertEqual(offered(typed, reply), reply, typed)
        }
        // The same letters where no question word belongs, and words the hand did not lie beside
        for (typed, reply) in [
            ("I met jgio at noon.", "I met how at noon."),
            ("Ask jgio do I need it.", "Ask how do I need it."),
            ("jgio works well.", "How works well."),
            ("vnext is the new name.", "What is the new name."),
            ("xkvb do I need?", "What do I need?"),
            ("marta did the review.", "What did the review."),
            // Everyday words
            ("Show is the best part.", "How is the best part."),
            ("Aghast is the crowd.", "What is the crowd."),
        ] {
            XCTAssertNil(offered(typed, reply), typed)
        }
        XCTAssertTrue(Slip.handLayBeside(typed: "jgio", meant: "how"))
        XCTAssertFalse(Slip.handLayBeside(typed: "jgio", meant: "when"))
        XCTAssertFalse(Slip.handLayBeside(typed: "vnext", meant: "when"))
        XCTAssertTrue(Lexicon.shared.inBothDictionaries("show"))
        XCTAssertFalse(Lexicon.shared.inBothDictionaries("xkvb"))
        // Two letters are missing
        XCTAssertFalse(Slip.handLayBeside(typed: "wwhh", meant: "what"))
        // Too few letters to tell
        XCTAssertFalse(Slip.handLayBeside(typed: "jio", meant: "how"))
    }

    func testTheSamplesOfThePlaygroundPassTheCheck() {
        XCTAssertEqual(offered(PlaygroundSamples.grammar, PlaygroundSamples.grammarCorrected), PlaygroundSamples.grammarCorrected)
        let words = AppSettings.defaultPersonalDictionary
        let fixed = GrammarProofreader.typoFixed(PlaygroundSamples.typos, by: FastTypoCorrector(), personalDictionary: words)
        XCTAssertEqual(
            GrammarGuard.offer(
                original: PlaygroundSamples.typos, proposed: PlaygroundSamples.typosCorrected, personalDictionary: words,
                typoFixes: GrammarProofreader.typoFixes(from: PlaygroundSamples.typos, to: fixed)
            ),
            PlaygroundSamples.typosCorrected
        )
    }
}
