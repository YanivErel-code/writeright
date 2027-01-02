import XCTest
@testable import WriteRightCore

// What the check by confidence leaves as typed, however sure the model was (GrammarGuardShield.swift), and the repairs that have
// to get past it. All sentences, names and codes are made up.

final class GrammarGuardShieldTests: XCTestCase {
    private func offer(_ typed: String, _ reply: String, _ doubts: [String: Double] = [:], of everything: Double = 1) -> String {
        SureModel.review(typed, reply, doubts, of: everything).text
    }

    /// The model is all but certain, and nothing is offered.
    private func assertStays(_ cases: [(typed: String, reply: String)], of everything: Double = 0.99, line: UInt = #line) {
        for (typed, reply) in cases { XCTAssertEqual(offer(typed, reply, of: everything), typed, "for \"\(reply)\"", line: line) }
    }

    private func assertRepaired(_ cases: [(typed: String, right: String)], of everything: Double = 0.99, line: UInt = #line) {
        for (typed, right) in cases { XCTAssertEqual(offer(typed, right, of: everything), right, "from \"\(typed)\"", line: line) }
    }

    // MARK: Names

    /// The dictionary takes most of them in small letters as well.
    func testANameInsideASentenceStays() {
        assertStays([
            ("I asked Hollis about it", "I asked Holds about it"), ("I asked Mark about it", "I asked Mary about it"),
            ("I talked to Grace about it", "I talked to Grade about it"), ("we met Rose at the lake", "we met Ross at the lake"),
            ("I asked Peter about it", "I asked Pewter about it"), ("send it to Tanaka first", "send it to Tank first"),
            ("we use Slack for that", "we use Black for that"), ("put it in Notion please", "put it in Motion please"),
            ("Mark's bike is here", "Make's bike is here"),
        ])
        XCTAssertEqual(
            offer("teh meeting with Underwood is at 3 pm", "the meeting with Undergrowth is at 3 pm"), "the meeting with Underwood is at 3 pm"
        )
        // What is missing its apostrophe is no other name
        assertRepaired([("we took Peters car", "we took Peter's car"), ("move it to Fridays list", "move it to Friday's list")])
    }

    /// A full stop that ends no sentence, the last line of a letter, and the name a message opens with.
    func testANameAtTheStartOfASentenceStays() {
        assertStays([
            ("the house on St. Hollvik road", "the house on St. Holland road"), ("we live near Mt. Hollvik now", "we live near Mt. Holland now"),
            ("ask Capt. Tarnow about it", "ask Capt. Tomorrow about it"), ("ask Sgt. Tarnow about it", "ask Sgt. Tomorrow about it"),
            ("the talk by E. Tarnow is good", "the talk by E. Tomorrow is good"), ("the talk by J.R. Tarnow is good", "the talk by J.R. Tomorrow is good"),
            ("Hello,\nthe box is here.\nThanks,\nHollvik", "Hello,\nthe box is here.\nThanks,\nHolland"),
            ("Hello,\nthe box is here.\nMark", "Hello,\nthe box is here.\nMake"),
            ("Tarnow, can you call me", "Tomorrow, can you call me"), ("Hollis, can you call me back", "Holds, can you call me back"),
            ("Dr Tarnow is late", "Do Tarnow is late"),
        ])
        assertRepaired([
            ("Hello,\nthe box is here.\nThansk,\nHollvik", "Hello,\nthe box is here.\nThanks,\nHollvik"), ("Helo, can you call me", "Hello, can you call me"),
            ("Hopefuly, it works", "Hopefully, it works"), ("Tommorow, we leave", "Tomorrow, we leave"), ("we did it. Tehn we left", "we did it. Then we left"),
            ("Th cracked screen is new", "The cracked screen is new"),
        ])
        // It may be a name, and the model has to be as sure as of a word that is right
        XCTAssertEqual(offer("Tarnowe is late", "Tarnished is late", of: 0.5), "Tarnowe is late")
        XCTAssertEqual(offer("Jonn is late", "John is late"), "Jonn is late")
    }

    /// "Mark is late" -> "So Mark is late", with the capital of the name.
    func testANameBehindANewFirstWordKeepsItsCapital() {
        XCTAssertEqual(offer("Mark is late again", "So mark is late again"), "So Mark is late again")
        XCTAssertEqual(offer("Will you come", "So will you come"), "So will you come")
    }

    // MARK: A sentence turned round

    func testANegationWithoutItsApostropheStaysOne() {
        let cases = [
            ("I couldnt find it", "I could find it"), ("she hasnt seen it", "she has seen it"), ("we havent paid", "we have paid"), ("they arent here", "they are here"),
            ("you mustnt open it", "you must open it"), ("I wont pay for it", "I want pay for it"), ("I couldn't find it", "I could find it"),
            ("i cant come", "i can come"), ("I hadnt seen it", "I had seen it"), ("I coudnt find it", "I could find it"),
        ]
        assertStays(cases)
        assertStays(cases, of: 0.4)
        assertRepaired([
            ("I couldnt find it", "I couldn't find it"), ("I couldnt find it", "I could not find it"), ("I wont to go home", "I want to go home"),
            ("I cna come", "I can come"), ("we hav paid", "we have paid"),
        ])
    }

    func testNoWordBecomesItsOpposite() {
        assertStays([
            ("he is not student here", "he is a student here"), ("we have no time", "we have the time"), ("nobody came", "somebody came"),
            ("I can't go home", "I can go home"), ("I cannot go home", "I can go home"), ("I can go home", "I can't go home"),
            ("it is impossible to do", "it is possible to do"), ("she is unable to come", "she is able to come"), ("I disagree with that", "I agree with that"),
            ("it is a useless lamp", "it is a useful lamp"), ("it is a useful lamp", "it is a useless lamp"), ("I didn't see it", "I saw it"),
            ("it is possible to do", "it is impossible to do"), ("I agree with that", "I disagree with that"),
        ])
        assertRepaired([
            ("I do now know her", "I do not know her"), ("I no him well", "I know him well"), ("I no what it is", "I know what it is"),
            ("make a not of it", "make a note of it"),
            ("I don't know nothing about it", "I don't know anything about it"), ("I can not come", "I cannot come"),
        ])
        let result = SureModel.review("he is not student here", "he is a student here")
        XCTAssertEqual(result.changes.map(\.reason), [.turnedRound])
    }

    func testAnotherNumberDayOrPerson() {
        assertStays([
            ("the train leaves at 3 pm today", "the train leaves at 3 am today"), ("the 10 am train is full", "the 10 pm train is full"),
            ("the bag is 20 kg in total", "the bag is 20 km in total"), ("take 5 mg of it", "take 5 ml of it"), ("it costs 40 euros now", "it costs 40 dollars now"),
            ("it takes five hours by car", "it takes five days by car"), ("we meet on monday at the lake", "we meet on Sunday at the lake"),
            ("we meet in june at the lake", "we meet in July at the lake"), ("the fifth floor is closed", "the fourth floor is closed"),
            ("we need fifteen chairs", "we need fifty chairs"), ("we paid 5 million for it", "we paid 5 billion for it"), ("this is his bike", "this is my bike"),
        ])
        assertRepaired([
            ("it takes 5 minute by car", "it takes 5 minutes by car"), ("we meet on mondya", "we meet on Monday"), ("on the fith floor", "on the fifth floor"),
            ("we have to dogs", "we have two dogs"), ("the five of May", "the fifth of May"), ("him went home", "he went home"),
            ("we met in Febuary there", "we met in February there"), ("see you Wendesday then", "see you Wednesday then"),
        ])
    }

    /// One small word makes a sentence say who did it, or a statement a question.
    func testWhoDidItAndWhatIsAsked() {
        for (typed, reply) in [
            ("she asked to leave", "she was asked to leave"), ("she was asked to leave", "she asked to leave"), ("he was paid 10 euros", "he paid 10 euros"),
            ("will call him later", "you will call him later"),
        ] {
            for model in MeasuredModel.allCases {
                let limit = SureModel.limits(for: typed, of: model)[.meaningTurner]
                XCTAssertEqual(SureModel.review(typed, reply, of: limit - 0.01, thresholds: model.thresholds).text, typed)
                XCTAssertEqual(SureModel.review(typed, reply, of: limit, thresholds: model.thresholds).text, reply)
            }
        }
        assertStays([("I can go now", "can I go now"), ("he will come.", "will he come.")])
        // These say the same as before: a small word like any other
        for (typed, right) in [
            ("I can come too?", "can I come too?"), ("where I can find it?", "where can I find it?"), ("am on my way", "I am on my way"),
            ("we tired now", "we are tired now"),
        ] {
            let result = SureModel.review(typed, right)
            XCTAssertEqual(result.text, right)
            XCTAssertTrue(Set(result.changes.compactMap(\.changeClass)).isDisjoint(with: [.meaningTurner]), typed)
        }
    }

    /// Words that are right without their apostrophe: another word, and not a slip.
    func testWellAndShellAreWords() {
        assertStays([("the shell is broken", "the she'll is broken"), ("the well is dry", "the we'll is dry"), ("we were late", "we we're late")], of: 0.55)
        assertRepaired([("I think its cold", "I think it's cold"), ("I dont mind", "I don't mind")], of: 0.55)
        assertRepaired([("well be there soon", "we'll be there soon")])
    }

    // MARK: Things with names

    func testPasswordsAndHostsStay() {
        let cases = [
            ("log in to buildbox now", "log in to build box now"), ("the host is webadmin here", "the host is web admin here"),
            ("the password is blukettle here", "the password is blue kettle here"), ("connect to lakeserver first", "connect to lake server first"),
            ("my user name is tlarsen here", "my user name is Larsen here"), ("ask dhollvik about the repo", "ask holland about the repo"),
        ]
        assertStays(cases)
        // What stands behind "the password is" is the password, whatever it looks like
        assertStays([("the password is marble here", "the password is marvel here"), ("log in as tmarble now", "log in as marble now")])
        assertRepaired([
            ("the server is donw", "the server is down"), ("restart the servre please", "restart the server please"), ("put it inthe repo", "put it in the repo"),
            ("we have icecream here", "we have ice cream here"), ("the password is wrogn", "the password is wrong"),
            ("add my husb and to the account", "add my husband to the account"),
        ])
    }

    func testTheNameOfACommandStays() {
        for (typed, reply, wanted) in [
            ("rsync -avz --delete ./dist/ deploy@203.0.113.7:/srv/www/", "Run -avz --delete ./dist/ deploy@203.0.113.7:/srv/www/", nil),
            ("sudo rm -rf ./build and tel me", "sure rm -rf ./build and tell me", "sudo rm -rf ./build and tell me"),
            ("grep -r foo src and tel me", "great -r foo src and tell me", "grep -r foo src and tell me"),
            ("we use sudo for that", "we use sumo for that", nil), ("the repo is here", "the report is here", nil),
        ] as [(String, String, String?)] {
            XCTAssertEqual(offer(typed, reply, of: 0.97), wanted ?? typed)
        }
        XCTAssertEqual(offer("teh fix is this\ngit push origin main", "The fix is this\nGit push origin main"), "The fix is this\ngit push origin main")
    }

    func testNoWordComesOrGoesInACommand() {
        let cases = [
            ("sudo rm -r ./a ./b", "sudo rm -r ./a and ./b"), ("cp -r a ./b", "cp -r ./b"), ("grep -v it notes.txt", "grep -v notes.txt"),
            ("mv a.txt b.txt now", "mv a.txt to b.txt now"), ("run git push origin main today", "run git push to origin main today"),
            ("SELECT name FROM users WHERE id = 5", "SELECT the name FROM users WHERE id = 5"), ("kill -9 server", "kill -9 the server"),
            ("mv notes old && ls", "mv notes to old && ls"), ("run `git push origin main` today", "run `git push to origin main` today"),
            ("docker stop web", "docker stop the web"), ("go build ./cmd now", "go build the ./cmd now"),
            ("cat ./notes big list", "cat ./notes big the list"), ("go build ./cmd server tools", "go build ./cmd server the tools"),
            ("press `open old back door` now", "press `open old the back door` now"),
        ]
        assertStays(cases)
        assertStays(cases, of: 0.71)
        assertRepaired([
            ("we leave 5 pm", "we leave at 5 pm"), ("the box is ready for for KX4471", "the box is ready for KX4471"),
            ("git is great and it easy to use", "git is great and it is easy to use"), ("go clean room now", "go clean the room now"), ("rm -rf bulid", "rm -rf build"),
        ])
    }

    // MARK: Letters and spaces

    /// The letters of the writer with the space in its place are no other word, whatever capitals they have.
    func testASpaceInTheWrongPlaceBesideACapital() {
        assertRepaired([
            ("well d Iid it", "well I did it"), ("yesterday d Iid not sleep", "yesterday I did not sleep"), ("I called butI got no answer", "I called but I got no answer"),
            ("if Ihad time I would", "if I had time I would"), ("bu tI went home", "but I went home"), ("o nMonday we met", "on Monday we met"),
            ("i fI had a car", "if I had a car"), ("then Ib ooked a room", "then I booked a room"), ("is that all Is hould do", "is that all I should do"),
            ("he is late andI'm not", "he is late and I'm not"),
        ])
        // An identifier is not taken apart, and a country is no "I ran"
        assertStays([("call getName first", "call get Name first"), ("he lives in Iran now", "he lives in I ran now")])
    }

    /// The apostrophe at the edge of the typed word is the one inside the new word, and does not stand there twice.
    func testAnApostropheOnTheWrongSideOfTheSpace() {
        assertRepaired([
            ("I don' tbuy the idea", "I don't buy the idea"), ("in today' sbuild it is back", "in today's build it is back"), ("I' dlike to go", "I'd like to go"),
            ("we were at home butI 'll call", "we were at home but I'll call"), ("he said 'dont' to me", "he said 'don't' to me"),
        ])
        XCTAssertEqual(offer("I don' tbuy the idea", "I don't buy the idea", ["buy": 0.3]), "I don' tbuy the idea")
        XCTAssertEqual(offer("I don\u{2019} tbuy the idea", "I don't buy the idea"), "I don\u{2019}t buy the idea")
    }

    func testOtherSlipsOfTheShiftKeyAndTheSpaceBar() {
        assertRepaired([
            ("THe cat is here", "The cat is here"), ("WHere are you", "Where are you"), ("we use youtub", "we use YouTube"),
            ("open powerpont first", "open PowerPoint first"),
            ("more easy than that", "easier than that"), ("we went to teh the shop", "we went to the shop"), ("I want to ot go", "I want to go"),
        ])
        assertStays([("we sell PCs here", "we sell pcs here")])
    }

    /// A word broken in two by a mark or a line break is not left with one half.
    func testAWordBrokenByAMark() {
        assertStays([
            ("he was all. ready at home", "he was already at home"), ("I saw some, thing in the lake", "I saw something in the lake"),
            ("I will be there to. morrow at nine", "I will be there tomorrow at nine"), ("can any. one help me", "can anyone help me"),
            ("he was all\nready at home", "he was already at home"), ("we stay with. in the hour", "we stay within the hour"),
            ("it rained be. cuze it was cold", "it rained because it was cold"),
        ])
    }

    /// "ih it time" -> "it is time" moved every word up by one: both or neither.
    func testAWordLeftOutAndOneAddedAroundTheSameWord() {
        let typed = "I think ih it time to go", right = "I think it is time to go"
        assertRepaired([(typed, right)])
        XCTAssertEqual(offer(typed, right, ["it": 0.2]), typed)
        XCTAssertEqual(offer(typed, right, ["is": 0.2]), typed)
    }

    func testTwoWordsAddedAtTheStartOfALine() {
        assertRepaired([
            ("hello all\ncoming home soon", "hello all\nI am coming home soon"), ("coming home soon", "I am coming home soon"),
            ("I want\ngo home now", "I want it to\ngo home now"),
        ])
        XCTAssertEqual(offer("hello all\ncoming home soon", "hello all I am coming home soon"), "hello all\ncoming home soon", "on which line?")
    }

    /// The model is sure of the line break, and not of the word behind it.
    func testAWordLeftOutBesideALineBreak() {
        for (typed, reply, word) in [
            ("call me when you land\nthat bus is slow", "call me when you land\nbus is slow", "bus"),
            ("I waited for you\nand we went home", "I waited for you\nwe went home", "we"),
            ("wait for\nthe train", "wait\nthe train", "the"),
        ] {
            XCTAssertEqual(offer(typed, reply, [word: 0.4]), typed)
        }
    }

    // MARK: A text without a right word

    func testATextInWhichEveryWordIsMisspelt() {
        assertRepaired([
            ("tahnk yuo", "thank you"), ("waht hapened", "what happened"), ("helo thre", "hello there"), ("plese hlep", "please help"),
            ("wehn wil lyou cmoe", "when will you come"), ("i nthe hosue", "in the house"),
        ])
        // All of it or nothing: it may be another language
        XCTAssertEqual(offer("tahnk yuo", "thank you", ["you": 0.5]), "tahnk yuo")
        XCTAssertEqual(offer("waht hapened", "what happened", of: 0.5), "waht hapened")
        assertStays([("qwopal zimtor", "opal zimtor"), ("buildbox", "building")])
    }
}
