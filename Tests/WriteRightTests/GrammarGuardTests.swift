import XCTest
@testable import WriteRightCore

// GrammarGuard: the check between the model and the user. Every test here runs without a
// model server, with a model that is sure of everything it says: what is not offered here is never
// offered. The texts are made up; the codes in them are made up too.

private func offer(_ original: String, _ proposed: String, dictionary: Set<String> = AppSettings.defaultPersonalDictionary) -> String {
    SureModel.review(original, proposed, words: dictionary).text
}

private func hasSomethingToRead(_ text: String) -> Bool { GrammarGuard.hasSomethingToRead(text, personalDictionary: AppSettings.defaultPersonalDictionary) }

/// Nothing may be offered for this proposal.
private func assertNothingOffered(_ original: String, _ proposed: String, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(offer(original, proposed), original, "something was offered", file: file, line: line)
}

/// The reason the change from `from` to `to` was dropped, or nil when it was kept or not seen.
private func dropped(_ original: String, _ proposed: String, from: String, to: String) -> GrammarGuard.Reason? {
    SureModel.review(original, proposed).changes
        .first { $0.from == from && $0.to == to && !$0.kept }?.reason
}

private func kept(_ original: String, _ proposed: String, from: String, to: String) -> GrammarGuard.Reason? {
    SureModel.review(original, proposed).changes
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
            XCTAssertFalse(hasSomethingToRead(code), code)
        }
        XCTAssertTrue(hasSomethingToRead("here is the traking number QX4471ZP99012385TU"))
        XCTAssertTrue(hasSomethingToRead("Tracking: QX4471ZP99012385TU"))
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

    func testWhatStaysHoweverSureTheModelIs() {
        XCTAssertEqual(dropped("their intenal schedule", "their intention schedule", from: "intenal", to: "intention"), .notClose)
        assertNothingOffered("wip: refactor auth middleware, tests still red", "Use: refactor authentication middleware, tests still red.")
        assertNothingOffered("gonna rebase onto main and force push", "I'll rebase onto main and force push.")
        // Names stay names
        assertNothingOffered("Siobhan and Nguyen are meeting us at the station.", "She and Sue are meeting us at the station.")
        assertNothingOffered("I asked Angel about the trial.", "I asked Angle about the trial.")
        // British spelling is spelling, not a mistake
        assertNothingOffered("Our neighbours are away this week.", "Our neighbors are away this week.")
        assertNothingOffered("Its colour faded after one wash.", "Its color faded after one wash.")
        // A hyphen the user did not type
        assertNothingOffered("We merged the hotfix into main.", "We merged the hot-fix into main.")
        // A word said twice on purpose
        assertNothingOffered("It was very very cold.", "It was very cold.")
        // A contraction is not written out, which would change the tone of the text
        assertNothingOffered("so let's give it a few more days.", "so let us give it a few more days.")
    }

    func testAWordOfItsOwnDoesNotComeInOrGo() {
        XCTAssertEqual(dropped("Can you send them a email today?", "Can you send them a free email today?", from: "", to: "free"), .wordAdded)
        XCTAssertEqual(dropped("I can't bare this noise any longer.", "I can't bear this noise.", from: "longer.", to: ""), .wordRemoved)
        assertNothingOffered("Per our conversation, the contract will be renewed.", "Our conversation, the contract will be renewed.")
        // The repair beside it is kept
        XCTAssertEqual(
            offer("The screen flikers when ever I plug in the charger.", "The screen flickers when I plug in the charger."),
            "The screen flickers when ever I plug in the charger."
        )
        XCTAssertEqual(
            offer("I'm going too the store, need anything?", "I'm going to the store, but I need anything."),
            "I'm going to the store, need anything?"
        )
    }

    func testAPieceOfThePromptIsNotOffered() {
        // The tags of the prompt, glued to a path
        assertNothingOffered(
            "rsync -avz --delete ./dist/ deploy@203.0.113.7:/srv/www/",
            "rsync -avz --delete ./dist/ deploy@203.0.113.7:/srv/www//</text_to_proof_read/"
        )
        // An example answer of the prompt, given back for a short text
        assertNothingOffered("Tracking: QX4471ZP99012385TU", "Can you check why my Mac only gets 90W on MagSafe?")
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
        XCTAssertFalse(hasSomethingToRead(code), "it must not be sent to the model")
        assertNothingOffered(code, "QX4471ZP9901238TU.")
        assertNothingOffered(code, code + ".")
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

    func testASentenceWithThreeMistakesIsPutRight() {
        let typed = "they say in the summer this can happen so lets give them another week. i apologize this happend, i am hoping the heating will work again soon."
        XCTAssertEqual(
            offer(typed, "They say in the summer this can happen so let's give them another week. I apologize this happened, I am hoping the heating will work again soon."),
            "They say in the summer this can happen so let's give them another week. I apologize this happened, I am hoping the heating will work again soon."
        )
    }

    func testTrakingBecomesTrackingAndTheCodeStays() {
        let typed = "here is the traking number QX4471ZP99012385TU"
        XCTAssertEqual(
            offer(typed, "Here is the tracking number QX4471ZP9901238TU."),
            "Here is the tracking number QX4471ZP99012385TU"
        )
    }

    func testAWrongWordThatIsSpeltCorrectlyMayBeRepaired() {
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
        // Without the dictionary the same word is a misspelling like any other
        XCTAssertEqual(
            offer("i use plannr evry day", "I use planner every day.", dictionary: []),
            "I use planner every day."
        )
    }

    func testProtectedWordsHoldTheirNeighbors() {
        XCTAssertEqual(offer("Where did-we park?", "Where did we park?", dictionary: ["did-we"]), "Where did-we park?")
        XCTAssertEqual(offer("npm is broken on this machine.", "Npm is broken on this machine.", dictionary: ["npm"]), "npm is broken on this machine.")
        assertNothingOffered("cat --help on this machine is broken.", "Cat --help on this machine is broken.")
        assertNothingOffered("/tmp is full of old files.", "/Tmp is full of old files.")
        assertNothingOffered("kubectl is not working again.", "Kubectl is not working again.")
    }

    func testNamesWrittenAsOneWordStay() {
        for (typed, reply) in [
            ("my-app", "my app"), ("the-lab", "the lab"), ("our-docs", "our docs"), ("mychart", "my chart"), ("wetransfer", "we transfer"), ("justeat", "just eat"),
            ("ipad", "i pad"),
        ] { assertNothingOffered("I opened \(typed) this morning.", "I opened \(reply) this morning.") }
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

    func testAnotherFormOfTheSameWordIsARepair() {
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
        // The past
        XCTAssertEqual(offer("Yesterday we go to the beach.", "Yesterday we went to the beach."), "Yesterday we went to the beach.")
        XCTAssertEqual(offer("Last week I give him the keys.", "Last week I gave him the keys."), "Last week I gave him the keys.")
        XCTAssertEqual(offer("We was at the park when it start raining.", "We were at the park when it started raining."), "We were at the park when it started raining.")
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
        XCTAssertEqual(offer("It is an useful tool for a hour.", "It is a useful tool for an hour."), "It is a useful tool for an hour.")
    }

    func testWordsJoinedAndSplitAreARepair() {
        XCTAssertEqual(offer("We arrive at the air port at noon.", "We arrive at the airport at noon."), "We arrive at the airport at noon.")
        XCTAssertEqual(offer("I need a new key board, this one is stuck.", "I need a new keyboard, this one is stuck."), "I need a new keyboard, this one is stuck.")
        XCTAssertEqual(offer("it happens everytime", "it happens every time"), "it happens every time")
        XCTAssertEqual(offer("noone picked up", "no one picked up"), "no one picked up")
        XCTAssertEqual(offer("see you tom orow", "see you tomorrow"), "see you tomorrow")
    }

    func testSmallGrammarWordsComeInAndGo() {
        // A word that stands twice by mistake
        XCTAssertEqual(offer("Can you send me the the latest version?", "Can you send me the latest version?"), "Can you send me the latest version?")
        XCTAssertEqual(offer("I have been waiting for for two weeks.", "I have been waiting for two weeks."), "I have been waiting for two weeks.")
        XCTAssertEqual(offer("I think it is going to to snow.", "I think it is going to snow."), "I think it is going to snow.")
        // An article in front of a word that takes none; "more" in front of a comparative
        XCTAssertEqual(offer("We were the there at noon.", "We were there at noon."), "We were there at noon.")
        XCTAssertEqual(offer("She is more taller than her sister.", "She is taller than her sister."), "She is taller than her sister.")
        // Added
        XCTAssertEqual(offer("she going home now", "she is going home now"), "she is going home now")
        XCTAssertEqual(offer("we want go home", "we want to go home"), "we want to go home")
        XCTAssertEqual(offer("they arrived at same time", "they arrived at the same time"), "they arrived at the same time")
        // Never a word of its own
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
