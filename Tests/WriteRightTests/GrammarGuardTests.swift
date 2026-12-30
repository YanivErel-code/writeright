import XCTest
@testable import WriteRightCore

// GrammarGuard: the check between a grammar model and the user. Every test here runs without a
// model server. The texts are made up; the codes in them are made up too.

private func offer(_ original: String, _ proposed: String, dictionary: Set<String> = AppSettings.defaultPersonalDictionary) -> String {
    GrammarGuard.offer(original: original, proposed: proposed, personalDictionary: dictionary)
}

/// Nothing may be offered for this proposal.
private func assertNothingOffered(_ original: String, _ proposed: String, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(offer(original, proposed), original, "something was offered", file: file, line: line)
}

/// The reason the change from `from` to `to` was dropped, or nil when it was kept or not seen.
private func dropped(_ original: String, _ proposed: String, from: String, to: String) -> GrammarGuard.Reason? {
    GrammarGuard.review(original: original, proposed: proposed).changes
        .first { $0.from == from && $0.to == to && !$0.kept }?.reason
}

private func kept(_ original: String, _ proposed: String, from: String, to: String) -> GrammarGuard.Reason? {
    GrammarGuard.review(original: original, proposed: proposed).changes
        .first { $0.from == from && $0.to == to && $0.kept }?.reason
}

// MARK: - Every kind of damage that was measured

final class GrammarGuardDamageTests: XCTestCase {
    func testPunctuationIsNotAddedToABareCode() {
        assertNothingOffered("QX4471ZP99012385TU", "QX4471ZP99012385TU.")
        assertNothingOffered("+1 (415) 555-0132", "+1 (415) 555-0132.")
        assertNothingOffered("2026-03-14", "2026-03-14.")
        assertNothingOffered("https://example.com/orders/48213?ref=email&lang=en", "https://example.com/orders/48213?ref=email&lang=en.")
        assertNothingOffered("/usr/local/etc/nginx/sites-enabled/default.conf", "/usr/local/etc/nginx/sites-enabled/default.conf.")
        assertNothingOffered("--no-verify", "--no-verify.")
        // A word in front of the code does not change that
        assertNothingOffered("Tracking: QX4471ZP99012385TU", "Tracking: QX4471ZP99012385TU.")
        assertNothingOffered("March 3rd, 2027", "March 3rd, 2027.")
        // A bare code is not even sent to the model
        for code in ["QX4471ZP99012385TU", "+1 (415) 555-0132", "1.250,00 €", "EUR 3,400.00", "--no-verify",
                     "dana.whitfield@example.com", "~/Library/Application Support/Notes/backup_2026-11-02.sqlite",
                     "3f2b8c1e-7a4d-4e9b-b6c5-0d1f2a3e4b5c", "docker_compose.override.yml"]
        {
            XCTAssertFalse(GrammarGuard.hasSomethingToProofread(code), code)
        }
        XCTAssertTrue(GrammarGuard.hasSomethingToProofread("here is the traking number QX4471ZP99012385TU"))
        XCTAssertTrue(GrammarGuard.hasSomethingToProofread("Tracking: QX4471ZP99012385TU"))
    }

    func testACodeOrNumberIsNeverAltered() {
        // A character lost, a capital put on it, a prefix changed
        assertNothingOffered("QX4471ZP99012385TU", "QX4471ZP9901238TU.")
        assertNothingOffered("req_01HZX4T9KQ7M3B8VD2N6PWE5RC", "req_01HZX4T9KQ7M3B8V2N6PWE5RC.")
        assertNothingOffered("v2.14.3", "V2.14.3.")
        assertNothingOffered("$1,249.99", "1,249.99.")
        assertNothingOffered("dana.whitfield@example.com", "Dana.whitfield@example.com.")
        assertNothingOffered("www.example.org/docs/getting-started.html#install", "World.example.org/docs/getting-started.html#install.")
        assertNothingOffered("git push --force-with-lease origin feature/login-fix", "Git push --force-with-lease origin/login-fix.")
        // Inside a sentence the repairs are kept and the code comes back as it was typed
        XCTAssertEqual(
            offer("the bug was introdused in commit 7c2e9fa, can you revert it", "The bug was introduced in commit 7c2e9f, can you revert it?"),
            "The bug was introduced in commit 7c2e9fa, can you revert it?"
        )
        XCTAssertEqual(
            offer("i cant open http://intranet.example.com/wiki/Onboarding, is it down", "I can't open /http://intranet.example.com/wiki/Onboarding, is it down."),
            "I can't open http://intranet.example.com/wiki/Onboarding, is it down"
        )
        // No full stop after an address at the end of a sentence
        XCTAssertEqual(
            offer("you can downlod it from https://example.com/releases/v1.2.0/app.dmg", "You can download it from https://example.com/releases/v1.2.0/app.dmg."),
            "You can download it from https://example.com/releases/v1.2.0/app.dmg"
        )
        // A code is not dropped, and nothing is put against it
        assertNothingOffered("Please cc ops-team@example.com on the incident report.", "Please use the cc-ops-team@example.com on the incident report.")
        XCTAssertEqual(
            dropped("the request id is 8d7e6f5a-4b3c if you need it", "The request is if you need it.", from: "8d7e6f5a-4b3c", to: ""),
            .protected
        )
    }

    func testAWrongWordIsNotReplacedByAnotherWrongWord() {
        // The word the dictionary does not know has a likelier spelling than the proposed one
        XCTAssertEqual(dropped("their intenal schedule", "their intention schedule", from: "intenal", to: "intention"), .notClose)
        XCTAssertEqual(dropped("the traking number", "the trading number", from: "traking", to: "trading"), .closerWordExists)
        XCTAssertEqual(dropped("the traking number", "the tracing number", from: "traking", to: "tracing"), .closerWordExists)
        XCTAssertEqual(dropped("tell me wich depot", "tell me with depot", from: "wich", to: "with"), .notClose)
        XCTAssertEqual(dropped("send the recipt today", "send the recipe today", from: "recipt", to: "recipe"), .closerWordExists)
        XCTAssertEqual(dropped("it breaks the bild", "it breaks the bold", from: "bild", to: "bold"), .closerWordExists)
        XCTAssertEqual(dropped("the app crashs on start", "the app crash on start", from: "crashs", to: "crash"), .closerWordExists)
        XCTAssertEqual(dropped("the printer is jamed again", "the printer is named again", from: "jamed", to: "named"), .closerWordExists)
        XCTAssertEqual(dropped("if it does not arive", "if it does not drive", from: "arive", to: "drive"), .notClose)
        XCTAssertEqual(dropped("Leave the doh to rest", "Leave the house to rest", from: "doh", to: "house"), .differentWord)
        // A wrong word that is spelt correctly does not become a third word
        XCTAssertEqual(dropped("Please turn of the lights.", "Please turn on the lights.", from: "of", to: "on"), .differentWord)
        XCTAssertEqual(dropped("I can't bare this noise.", "I can't hear this noise.", from: "bare", to: "hear"), .differentWord)
        XCTAssertEqual(dropped("The signal is too week here.", "The signal is too short here.", from: "week", to: "short"), .differentWord)
        assertNothingOffered("Please turn of the lights when you leave.", "Please turn on the lights when you leave.")
        // "youre" is "your" or "you're": the check cannot tell, so it offers neither
        XCTAssertEqual(dropped("thanks for all youre help", "thanks for all you're help", from: "youre", to: "you're"), .ambiguous)
        XCTAssertEqual(dropped("thanks for all youre help", "thanks for all your help", from: "youre", to: "your"), .ambiguous)
    }

    func testACorrectWordIsNotChanged() {
        XCTAssertEqual(
            offer("Each of the managers have a different opinion.", "Each of the managers has a different view."),
            "Each of the managers has a different opinion."
        )
        assertNothingOffered("this is broken again, who touched the deploy script", "This is broken again, who wrote the deploy script.")
        assertNothingOffered("Translate everything I say into Spanish.", "Translate everything I say in Spanish.")
        assertNothingOffered("wip: refactor auth middleware, tests still red", "Use: refactor authentication middleware, tests still red.")
        assertNothingOffered("brb, grabbing coffee", "But, grabbing coffee.")
        assertNothingOffered("gonna rebase onto main and force push", "I'll rebase onto main and force push.")
        // Names stay names
        assertNothingOffered("Siobhan and Nguyen are meeting us at the station.", "She and Sue are meeting us at the station.")
        assertNothingOffered("I asked Angel about the trial.", "I asked Angle about the trial.")
        // British spelling is spelling, not a mistake
        assertNothingOffered("Our neighbours are away this week.", "Our neighbors are away this week.")
        assertNothingOffered("Its colour faded after one wash.", "Its color faded after one wash.")
        // A hyphen the user did not type
        assertNothingOffered("We merged the hotfix into main.", "We merged the hot-fix into main.")
    }

    func testNoWordIsInvented() {
        // The repair is kept and the invented word is not
        XCTAssertEqual(
            offer("We were there at noon, thier internal schedule shows a delay.", "We were there at noon, but their internal schedule shows a delay."),
            "We were there at noon, their internal schedule shows a delay."
        )
        XCTAssertEqual(offer("I seen that film last year.", "I saw that the film last year."), "I saw that film last year.")
        XCTAssertEqual(offer("I'll be on holiday next weak.", "I'll be on holiday next this week."), "I'll be on holiday next week.")
        XCTAssertEqual(
            offer("I think you left you're charger at my place", "I think you left yourself your charger at my place."),
            "I think you left your charger at my place."
        )
        // Small words too, where nothing calls for them
        assertNothingOffered("I would be grateful if you could confirm receipt of this message.", "I would be grateful if you could confirm the receipt of this message.")
        assertNothingOffered("That bag is to heavy for me.", "That bag is to be heavy for me.")
        assertNothingOffered("Who's jacket is this?", "Who's the jacket is this?")
        assertNothingOffered("She is and excellent teacher.", "She is and an excellent teacher.")
        assertNothingOffered("Simmer for twenty minutes.", "A simmer for twenty minutes.")
        assertNothingOffered("TODO buy stamps, call plumber, renew passport", "TODO buy stamps, call a plumber, renew the passport.")
        XCTAssertEqual(dropped("Can you send them a email today?", "Can you send them a free email today?", from: "", to: "free"), .wordAdded)
        XCTAssertEqual(dropped("it still says label created", "it still says label was created", from: "", to: "was"), .wordAdded)
    }

    func testNoWordIsDropped() {
        XCTAssertEqual(
            offer("The screen flikers when ever I plug in the charger.", "The screen flickers when I plug in the charger."),
            "The screen flickers when ever I plug in the charger."
        )
        assertNothingOffered("Per our conversation, the contract will be renewed.", "Our conversation, the contract will be renewed.")
        // Twice on purpose, and twice because the grammar wants it
        assertNothingOffered("I had had enough of waiting, so I left.", "I had enough of waiting, so I left.")
        assertNothingOffered("It was very very cold.", "It was very cold.")
        assertNothingOffered("I know that that is wrong.", "I know that is wrong.")
        XCTAssertEqual(dropped("I can't bare this noise any longer.", "I can't bear this noise.", from: "longer.", to: ""), .wordRemoved)
    }

    func testARewriteIsNotOffered() {
        assertNothingOffered(
            "We were there at noon, there internal schedule shows a delay.",
            "We were there at noon, there was an internal schedule showing a delay."
        )
        assertNothingOffered("All I want is some piece and quiet this weekend.", "All I want is some piece of paper and a quiet time this weekend.")
        assertNothingOffered("Are office is closed on public holidays.", "Is the office closed on public holidays.")
        assertNothingOffered("ok so we talked and she's fine with it. no need to worry. see you there", "So so we talked and she's fine with it. No need to worry about that. See you there.")
        // Whatever is a repair inside a rewrite is still offered, and nothing else
        XCTAssertEqual(
            offer("can you tell me wich depot it is in rightnow", "Can you tell me with the depot it is in the right now?"),
            "Can you tell me wich depot it is in right now?"
        )
    }

    func testTheMeaningIsNotChanged() {
        // The time a sentence speaks of
        XCTAssertEqual(
            offer("it crashs everytime i open the setings page", "It crashed every time I opened the settings page."),
            "It crashs every time I open the settings page."
        )
        assertNothingOffered("The screw on the handle is lose again.", "The screw on the handle is lost again.")
        assertNothingOffered("The funny think is, nobody noticed.", "The funny thought is, nobody noticed.")
        assertNothingOffered("We land at six and drive straight to the coast.", "We landed at six and drove straight to the coast.")
        assertNothingOffered("it cost me twenty dollars", "it costs me twenty dollars")
        // A question stays a question
        assertNothingOffered("The thing is, is it worth the money?", "The thing is, it is worth the money.")
        XCTAssertEqual(
            offer("I'm going too the store, need anything?", "I'm going to the store, but I need anything."),
            "I'm going to the store, need anything?"
        )
        // "lets" is "let's" without its apostrophe, not "let"
        XCTAssertEqual(dropped("so lets give them another week", "so let give them another week", from: "lets", to: "let"), .formNotCalledFor)
        // A contraction is not written out, which would change the tone of the text
        assertNothingOffered("so let's give it a few more days.", "so let us give it a few more days.")
    }

    func testAPieceOfThePromptIsNotOffered() {
        // The tags of the prompt, glued to a path
        assertNothingOffered(
            "rsync -avz --delete ./dist/ deploy@203.0.113.7:/srv/www/",
            "rsync -avz --delete ./dist/ deploy@203.0.113.7:/srv/www//</text_to_proof_read/"
        )
        // An example answer of the prompt, given back for a short text
        assertNothingOffered("Tracking: QX4471ZP99012385TU", "Can you check why my Mac only gets 90W on MagSafe?")
        assertNothingOffered("thx, got it", "Does the auto-update work now?")
        XCTAssertEqual(dropped("call me later", "call me later </text_to_proofread>", from: "", to: "</text_to_proofread>"), .wordAdded)
    }

    func testCapitalsAndMarksAloneAreNotOffered() {
        assertNothingOffered("ok sounds good, talk tomorrow", "Ok sounds good, talk tomorrow.")
        assertNothingOffered("lol no worries, take your time", "Lol no worries, take your time.")
        assertNothingOffered("seriously, where the hell is my package", "Seriously, where the hell is my package?")
        assertNothingOffered("nope. not doing that crap again", "Nope. Not doing that crap again.")
        // A fragment and a list get no full stop
        assertNothingOffered("and then we", "And then we.")
        assertNothingOffered("the thing about that is", "The thing about that is.")
        assertNothingOffered("Milk, eggs, bread, butter, coffee", "Milk, eggs, bread, butter, coffee.")
        assertNothingOffered("TODO: handle the nil case before we ship this", "TODO: handle the nil case before we ship this.")
        // Commas are the writer's
        assertNothingOffered("The parcel was handed to the courier on Monday and is currently in transit.", "The parcel was handed to the courier on Monday, and is currently in transit.")
        assertNothingOffered("Everyone was there accept Maria.", "Everyone was there, accept Maria.")
        assertNothingOffered("Come over hear and look at this.", "Come over, hear and look at this.")
        // A full stop does not close a question, an existing mark is never replaced
        XCTAssertEqual(offer("is this teh price before tax or after", "Is this the price before tax or after."), "Is this the price before tax or after")
        XCTAssertEqual(dropped("is it worth teh money?", "Is it worth the money.", from: "money?", to: "money."), .punctuation)
    }
}

// MARK: - What was reported

final class GrammarGuardReportedCasesTests: XCTestCase {
    func testABareTrackingNumberIsLeftAlone() {
        // Eighteen letters and digits; the reply lost one digit and gained a full stop
        let code = "QX4471ZP99012385TU"
        XCTAssertEqual(code.count, 18)
        XCTAssertFalse(GrammarGuard.hasSomethingToProofread(code), "it must not be sent to the model")
        assertNothingOffered(code, "QX4471ZP9901238TU.")
        assertNothingOffered(code, code + ".")
        XCTAssertEqual(
            LocalGrammarLLM.restoreProtectedWords(original: code, corrected: "QX4471ZP9901238TU.", protectedWords: []),
            code
        )
    }

    func testIntenalBecomesInternalAndNeverIntention() {
        let typed = "We were there at noon, their intenal schedule shows a delay."
        assertNothingOffered(typed, "We were there at noon, their intention schedule shows a delay.")
        XCTAssertEqual(
            offer(typed, "We were there at noon, their internal schedule shows a delay."),
            "We were there at noon, their internal schedule shows a delay."
        )
    }

    func testNoWordIsInventedNextToARepair() {
        XCTAssertEqual(
            offer(
                "We were there at noon, thier internal schedule shows a delay.",
                "We were there at noon, but their internal schedule shows a delay."
            ),
            "We were there at noon, their internal schedule shows a delay."
        )
    }

    func testLetsIsNotBrokenAndTheMeaningStays() {
        let typed = "they say in the summer this can happen so lets give them another week. i apologize this happend, i am hoping the heating will work again soon."
        // As the model answered with examples: "let give", "this day"
        XCTAssertEqual(
            offer(typed, "They say in the summer this can happen, so let give them another week. I apologize this day, I am hoping the heating will work again soon."),
            "They say in the summer this can happen so lets give them another week. I apologize this happend, I am hoping the heating will work again soon."
        )
        // As the released app got it: "happened" is right, "so let give" is not
        XCTAssertEqual(
            offer(typed, "They say in the summer this can happen, so let give them another week. I apologize this happened, I am hoping the heating will work again soon."),
            "They say in the summer this can happen so lets give them another week. I apologize this happened, I am hoping the heating will work again soon."
        )
        // And a model that gets it right is let through
        XCTAssertEqual(
            offer(typed, "They say in the summer this can happen so let's give them another week. I apologize this happened, I am hoping the heating will work again soon."),
            "They say in the summer this can happen so let's give them another week. I apologize this happened, I am hoping the heating will work again soon."
        )
    }

    func testTrakingBecomesTrackingAndTheCodeStays() {
        let typed = "here is the traking number QX4471ZP99012385TU"
        assertNothingOffered(typed, "Here is the tracing number QX4471ZP99012385TU.")
        // What the typo fixer made of it
        assertNothingOffered(typed, "Here is the trading number QX4471ZP99012385TU.")
        XCTAssertEqual(
            offer(typed, "Here is the tracking number QX4471ZP9901238TU."),
            "Here is the tracking number QX4471ZP99012385TU"
        )
    }

    func testAWrongWordThatIsSpeltCorrectlyMayBeRepaired() {
        // The shipped model leaves these as they are. A model that understands the sentence
        // repairs them, and the check must let that through.
        XCTAssertEqual(
            offer("Yesterday she sold the oldest peace of furniture she had.", "Yesterday she sold the oldest piece of furniture she had."),
            "Yesterday she sold the oldest piece of furniture she had."
        )
        XCTAssertEqual(
            offer(
                "We were the there at noon, their in eternal schedule show a delay.",
                "We were there at noon, their internal schedule shows a delay."
            ),
            "We were there at noon, their internal schedule shows a delay."
        )
        XCTAssertEqual(
            offer("The eternal audit found three problems.", "The internal audit found three problems."),
            "The internal audit found three problems."
        )
        XCTAssertEqual(
            offer("Can you send me the tracing number for the parcel?", "Can you send me the tracking number for the parcel?"),
            "Can you send me the tracking number for the parcel?"
        )
    }

    func testTheUsefulWorkIsKept() {
        XCTAssertEqual(
            offer("we were ther at noon, their inernal schedule show a delay", "We were there at noon, their internal schedule show a delay."),
            "We were there at noon, their internal schedule show a delay."
        )
    }
}

// MARK: - Stretches that are never touched

final class GrammarGuardProtectedTests: XCTestCase {
    func testEverySortOfCodeIsProtected() {
        let codes = [
            "QX4471ZP99012385TU", "3rd", "7pm", "20.x", "$4,310.75", "12/18", "00482-771", "555-0147",
            "https://example.com/a?b=c", "www.example.org", "example.com", "report_final.docx",
            "dana.whitfield@example.com", "support+billing@example.org",
            "/etc/myapp/config.d", "~/Documents", "./dist/", "C:\\Users\\Public", "feature/login-fix",
            "--force-with-lease", "-avz", "-o",
            "@dana", "#release", "#42",
            "backupCount", "NodeEnv", "MagSafe", "iPhone", "NODE_ENV", "req_id", "snake_case",
            "TODO", "EUR", "VPN", "CI", "OK", "XKQWRT",
            "web:latest", "key=value", "a&b", "€", "&", "—",
        ]
        for code in codes {
            XCTAssertTrue(GrammarGuard.isProtected(code), code)
        }
        for word in ["there", "Monday", "don't", "it's", "well-known", "I", "A", "(maybe)", "\"quoted\"", "really?", "PLEASE"] {
            XCTAssertFalse(GrammarGuard.isProtected(word), word)
        }
        // The user's own words
        XCTAssertTrue(GrammarGuard.isProtected("korvex", personalDictionary: ["korvex"]))
        XCTAssertFalse(GrammarGuard.isProtected("korvex", personalDictionary: []))
    }

    func testAProtectedStretchIsNeverChangedDroppedAddedOrGivenAMark() {
        let repair = ("teh", "the")
        for code in ["QX4471ZP99012385TU", "https://example.com/a", "dana@example.com", "/etc/hosts", "--dry-run",
                     "@dana", "#release", "backupCount", "NODE_ENV", "VPN", "$4,310.75"]
        {
            let typed = "send \(repair.0) file to \(code) now"
            let right = "send \(repair.1) file to \(code) now"
            // Changed (a capital, a letter lost), given a mark, dropped: the repair survives, the code is as typed
            for damagedCode in [String(code.dropLast()), code + ".", code + ",", code.capitalized + "x", ""] {
                let proposed = "send the file to \(damagedCode) now".replacingOccurrences(of: "  ", with: " ")
                XCTAssertEqual(offer(typed, proposed), right, "\(code) -> \(damagedCode)")
            }
            // Another code added next to it
            XCTAssertEqual(offer(typed, "send the file to \(code) \(code) now"), right, code)
            // At the very end of the text it gets no closing mark
            XCTAssertEqual(offer("send teh file to \(code)", "Send the file to \(code)."), "Send the file to \(code)", code)
        }
    }

    func testAWordOfThePersonalDictionaryIsProtected() {
        XCTAssertEqual(
            offer("i use plannr evry day", "I use planner every day.", dictionary: ["plannr"]),
            "I use plannr every day."
        )
        XCTAssertEqual(
            offer("open zentro notes and chek it", "Open the Zentro notes and check it.", dictionary: ["zentro"]),
            "Open zentro notes and check it."
        )
        // Without the dictionary the same word is a misspelling like any other
        XCTAssertEqual(
            offer("i use plannr evry day", "I use planner every day.", dictionary: []),
            "I use planner every day."
        )
    }

    func testTheLastStepOfTheAppGoesThroughTheCheck() {
        // LocalGrammarLLM.restoreProtectedWords is what both engines call last, with the text as typed
        XCTAssertEqual(
            LocalGrammarLLM.restoreProtectedWords(
                original: "We were there at noon, thier internal schedule shows a delay.",
                corrected: "We were there at noon, but their internal schedule shows a delay.",
                protectedWords: AppSettings.defaultPersonalDictionary
            ),
            "We were there at noon, their internal schedule shows a delay."
        )
        // What the typo fixer did before the model was asked is checked as well
        XCTAssertEqual(
            LocalGrammarLLM.restoreProtectedWords(
                original: "dana.whitfield@example.com",
                corrected: "Dana.whitfield@example.com",
                protectedWords: AppSettings.defaultPersonalDictionary
            ),
            "dana.whitfield@example.com"
        )
        // The older checks still stand in front of it
        XCTAssertNil(LocalGrammarLLM.sanitizeModelOutput("Sure, here is the corrected text.", original: "can oyu build it for me?"))
        XCTAssertNil(LocalGrammarLLM.sanitizeModelOutput("First line.\nSecond line.", original: "first line. second line"))
        XCTAssertNil(LocalGrammarLLM.sanitizeModelOutput("Ok.", original: "this is a much longer text that was typed"))
    }

    func testATextWithNothingToProofreadIsNotSent() async throws {
        // Nothing listens on this port. A text that is only a code returns before any connection
        // is tried; a sentence gets as far as the connection, which is refused.
        let llm = LocalGrammarLLM(timeoutSeconds: 2)
        let result = try await llm.proofread("QX4471ZP99012385TU", port: 1)
        XCTAssertNil(result)
        do {
            _ = try await llm.proofread("this sentense would be sent", port: 1)
            XCTFail("a sentence must be sent")
        } catch {
            // refused, as expected
        }
    }
}

// MARK: - Repairs that must still pass

final class GrammarGuardRepairTests: XCTestCase {
    func testACloseSpellingIsARepair() {
        let pairs = [
            ("intenal", "internal"), ("traking", "tracking"), ("wich", "which"), ("recipt", "receipt"),
            ("arive", "arrive"), ("thier", "their"), ("ther", "there"), ("happend", "happened"),
            ("untl", "until"), ("mlik", "milk"), ("frigde", "fridge"), ("allready", "already"),
            ("setings", "settings"), ("suger", "sugar"), ("patiance", "patience"), ("twise", "twice"),
            ("lastest", "latest"), ("tryed", "tried"), ("projecter", "projector"), ("leeking", "leaking"),
            ("tempreture", "temperature"), ("dosn't", "doesn't"), ("bild", "build"), ("crashs", "crashes"),
        ]
        for (typed, meant) in pairs {
            XCTAssertEqual(offer("we saw the \(typed) today", "we saw the \(meant) today"), "we saw the \(meant) today", typed)
        }
        // The capital the user typed stays
        XCTAssertEqual(offer("Thnaks for the quick reply.", "Thanks for the quick reply."), "Thanks for the quick reply.")
        // A word of two or three letters that the dictionary does not know is an abbreviation
        XCTAssertEqual(offer("be there rn ok", "be there run ok"), "be there rn ok")
        XCTAssertEqual(offer("send teh file", "send the file"), "send the file")
    }

    func testACapitalIsARepairWhereTheWordNeedsOne() {
        XCTAssertEqual(offer("what do you think i should do", "What do you think I should do?"), "What do you think I should do?")
        XCTAssertEqual(offer("see you on monday in london", "see you on Monday in London"), "see you on Monday in London")
        XCTAssertEqual(offer("i think im late", "I think I'm late"), "I think I'm late")
        XCTAssertEqual(kept("is the vpn down again", "is the VPN down again", from: "vpn", to: "VPN"), .capital)
        // A capital the word does not need is not a repair
        XCTAssertEqual(dropped("i ate an apple", "I ate an Apple", from: "apple", to: "Apple"), .capitals)
        XCTAssertEqual(dropped("ok that works for i think", "OK that works for I think", from: "ok", to: "OK"), .capitals)
    }

    func testAnApostropheIsARepair() {
        XCTAssertEqual(offer("i dont think thats right", "I don't think that's right"), "I don't think that's right")
        XCTAssertEqual(offer("Its been raining and its cold", "It's been raining and it's cold"), "It's been raining and it's cold")
        XCTAssertEqual(offer("so lets go, ill drive", "so let's go, I'll drive"), "so let's go, I'll drive")
        XCTAssertEqual(offer("The dog wagged it's tail.", "The dog wagged its tail."), "The dog wagged its tail.")
        XCTAssertEqual(offer("she dont know", "she doesn't know"), "she doesn't know")
    }

    func testAnotherFormOfTheSameWordIsARepairWhereTheSentenceCallsForIt() {
        // Agreement
        XCTAssertEqual(offer("Their system show the parcel.", "Their system shows the parcel."), "Their system shows the parcel.")
        XCTAssertEqual(offer("The reports is due on Friday.", "The reports are due on Friday."), "The reports are due on Friday.")
        XCTAssertEqual(offer("We was told to wait.", "We were told to wait."), "We were told to wait.")
        XCTAssertEqual(offer("Do you has this in blue?", "Do you have this in blue?"), "Do you have this in blue?")
        XCTAssertEqual(offer("it cost me twenty dollar", "it cost me twenty dollars"), "it cost me twenty dollars")
        XCTAssertEqual(offer("My brother and me is going fishing.", "My brother and I are going fishing."), "My brother and I are going fishing.")
        // The base form after "did", "to", "can"
        XCTAssertEqual(offer("I didn't knew that.", "I didn't know that."), "I didn't know that.")
        XCTAssertEqual(offer("did you saw the game", "did you see the game"), "did you see the game")
        // Past and participle
        XCTAssertEqual(offer("He has went home.", "He has gone home."), "He has gone home.")
        XCTAssertEqual(offer("I seen it before.", "I saw it before."), "I saw it before.")
        XCTAssertEqual(offer("I buyed two shirts.", "I bought two shirts."), "I bought two shirts.")
        XCTAssertEqual(offer("It was suppose to arrive today.", "It was supposed to arrive today."), "It was supposed to arrive today.")
        // The -ing form
        XCTAssertEqual(offer("I look forward to hear from you.", "I look forward to hearing from you."), "I look forward to hearing from you.")
        // The past, where the sentence already speaks of the past (give/gave)
        XCTAssertEqual(offer("Yesterday we go to the beach.", "Yesterday we went to the beach."), "Yesterday we went to the beach.")
        XCTAssertEqual(offer("Last week I give him the keys.", "Last week I gave him the keys."), "Last week I gave him the keys.")
        XCTAssertEqual(offer("We was at the park when it start raining.", "We were at the park when it started raining."), "We were at the park when it started raining.")
        // ...and not where it does not
        assertNothingOffered("I give him the keys.", "I gave him the keys.")
        assertNothingOffered("They know the answer.", "They knew the answer.")
    }

    func testASwapInsideAGroupOfConfusedWordsIsARepair() {
        let swaps = [
            ("Put the boxes over their.", "Put the boxes over there."),
            ("Their going to call us back.", "They're going to call us back."),
            ("It is better then nothing.", "It is better than nothing."),
            ("A peace of cake.", "A piece of cake."),
            ("The delay won't effect your refund.", "The delay won't affect your refund."),
            ("We do not except returns.", "We do not accept returns."),
            ("I don't know weather it will rain.", "I don't know whether it will rain."),
            ("It was quiet good.", "It was quite good."),
            ("Were are the keys?", "Where are the keys?"),
            ("I should of called.", "I should have called."),
            ("Please fill in the from.", "Please fill in the form."),
            ("Never herd back.", "Never heard back."),
        ]
        for (typed, right) in swaps {
            XCTAssertEqual(offer(typed, right), right, typed)
        }
        // "a" and "an" go by the sound of the next word
        XCTAssertEqual(offer("It is an useful tool for a hour.", "It is a useful tool for an hour."), "It is a useful tool for an hour.")
        assertNothingOffered("She gave me an apple.", "She gave me a apple.")
    }

    func testWordsJoinedAndSplitAreARepair() {
        XCTAssertEqual(offer("We arrive at the air port at noon.", "We arrive at the airport at noon."), "We arrive at the airport at noon.")
        XCTAssertEqual(offer("I need a new key board, this one is stuck.", "I need a new keyboard, this one is stuck."), "I need a new keyboard, this one is stuck.")
        XCTAssertEqual(offer("it happens everytime", "it happens every time"), "it happens every time")
        XCTAssertEqual(offer("noone picked up", "no one picked up"), "no one picked up")
        // A word the dictionary knows is not split, and two words are not joined into a different one
        assertNothingOffered("see you tomorrow", "see you to morrow")
        assertNothingOffered("it is on time", "it is onetime")
        assertNothingOffered("there is a way out", "there is away out")
        XCTAssertEqual(offer("see you tom orow", "see you tomorrow"), "see you tomorrow")
    }

    func testSmallGrammarWordsAreAddedAndRemovedOnlyWhereTheGrammarCallsForIt() {
        // A word that stands twice by mistake
        XCTAssertEqual(offer("Can you send me the the latest version?", "Can you send me the latest version?"), "Can you send me the latest version?")
        XCTAssertEqual(offer("I have been waiting for for two weeks.", "I have been waiting for two weeks."), "I have been waiting for two weeks.")
        XCTAssertEqual(offer("I think it is going to to snow.", "I think it is going to snow."), "I think it is going to snow.")
        // An article in front of a word that takes none; "more" in front of a comparative
        XCTAssertEqual(offer("We were the there at noon.", "We were there at noon."), "We were there at noon.")
        XCTAssertEqual(offer("She is more taller than her sister.", "She is taller than her sister."), "She is taller than her sister.")
        // Added: only the few cases the lists name
        XCTAssertEqual(offer("she going home now", "she is going home now"), "she is going home now")
        XCTAssertEqual(offer("we want go home", "we want to go home"), "we want to go home")
        XCTAssertEqual(offer("they arrived at same time", "they arrived at the same time"), "they arrived at the same time")
        // Never a word that carries meaning
        XCTAssertEqual(dropped("We were there at noon", "I was not there just now", from: "", to: "not"), .wordAdded)
        XCTAssertEqual(dropped("I was not there just now", "We were there at noon", from: "not", to: ""), .wordRemoved)
        XCTAssertEqual(dropped("I apologize this happened", "I apologize this day happened", from: "", to: "day"), .wordAdded)
    }

    func testCapitalsAndMarksComeAlongWithARepair() {
        XCTAssertEqual(offer("teh parcel is late", "The parcel is late."), "The parcel is late.")
        XCTAssertEqual(offer("where is teh parcel", "Where is the parcel?"), "Where is the parcel?")
        XCTAssertEqual(
            offer("ok. teh parcel is late. call me", "Ok. The parcel is late. Call me."),
            "Ok. The parcel is late. Call me."
        )
        // A question in the last clause gets a question mark, and never a full stop
        XCTAssertEqual(offer("that looks wrong, can you chek it", "That looks wrong, can you check it?"), "That looks wrong, can you check it?")
        XCTAssertEqual(offer("that looks wrong, can you chek it", "That looks wrong, can you check it."), "That looks wrong, can you check it")
        XCTAssertEqual(offer("that looks wrong, i will chek it", "That looks wrong, I will check it?"), "That looks wrong, I will check it")
        // The white space the user typed stays
        XCTAssertEqual(offer("teh  parcel\nis late", "the parcel is late"), "the  parcel\nis late")
        XCTAssertEqual(offer("  teh parcel ", "the parcel"), "the parcel")
    }
}
