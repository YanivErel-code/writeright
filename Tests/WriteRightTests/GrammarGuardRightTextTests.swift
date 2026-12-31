import XCTest
@testable import WriteRightCore

// Right sentences that a measured model was seen to change, or could change by a rule that asks too
// little, each with the change it made; and beside them the mistake that the same rule repairs.
// All sentences are made up.

final class GrammarGuardRightTextTests: XCTestCase {
    private let measured: [GrammarGuard.Latitude] = [.measuredLarger, .measuredSmall]

    private func offer(_ typed: String, _ reply: String, _ latitude: GrammarGuard.Latitude, words: Set<String> = [], fixes: [String: String] = [:]) -> String {
        GrammarGuard.review(original: typed, proposed: reply, personalDictionary: words, latitude: latitude, typoFixes: fixes).text
    }

    /// No measured model may make this change.
    private func assertLeft(_ typed: String, _ reply: String, words: Set<String> = [], fixes: [String: String] = [:], line: UInt = #line) {
        for latitude in measured {
            XCTAssertEqual(offer(typed, reply, latitude, words: words, fixes: fixes), typed, "\(latitude)", line: line)
        }
    }

    /// The larger model may.
    private func assertMended(_ typed: String, _ reply: String, line: UInt = #line) {
        XCTAssertEqual(offer(typed, reply, .measuredLarger), reply, line: line)
    }

    /// Both may.
    private func assertMendedByBoth(_ typed: String, _ reply: String, line: UInt = #line) {
        for latitude in measured { XCTAssertEqual(offer(typed, reply, latitude), reply, "\(latitude)", line: line) }
    }

    // MARK: Series and serious

    func testASeriesStaysASeries() {
        assertLeft("I prefer series to films.", "I prefer serious to films.")
        assertLeft("Are series still made in black and white?", "Are serious still made in black and white?")
        assertLeft("These are series I would watch twice.", "These are serious I would watch twice.")
        assertLeft("He writes series for the radio.", "He writes serious for the radio.")
        assertLeft("Is this series any good?", "Is this serious any good?")
        assertLeft("The two series are linked.", "The two serious are linked.")
        assertLeft("They won the series against the coast team.", "They won the serious against the coast team.")
        assertLeft("It was a series of small errors.", "It was a serious of small errors.")
        assertLeft("They are series 4 machines.", "They are serious 4 machines.")
        assertLeft("They are series two machines.", "They are serious two machines.")
        assertLeft("We compared more series than films.", "We compared more serious than films.")
        assertLeft("The crime series problem is on page nine.", "The crime serious problem is on page nine.")
        assertLeft("I have watched so many series lately.", "I have watched so many serious lately.")
        assertLeft("They bought more series.", "They bought more serious.")
        assertLeft("Did you series fans meet up?", "Did you serious fans meet up?")
        assertLeft("They are series regulars.", "They are serious regulars.")
        assertLeft("We have a series 4 problem.", "We have a serious 4 problem.")
        assertLeft("We have a series two problem.", "We have a serious two problem.")
        assertLeft("They make too series like that one.", "They make too serious like that one.")
    }

    func testWhatIsSeriousStaysSerious() {
        assertLeft("He plays serious roles.", "He plays series roles.")
        assertLeft("We need a serious talk.", "We need a series talk.")
        assertLeft("That was a serious amount of paint.", "That was a series amount of paint.")
        assertLeft("The new serious tone suits him.", "The new series tone suits him.")
        assertLeft("I am in a serious mood.", "I am in a series mood.")
        assertLeft("It was the most serious of the three.", "It was the most series of the three.")
        assertLeft("Is it that serious?", "Is it that series?")
        assertLeft("She became serious about chess.", "She became series about chess.")
        assertLeft("a serious with", "a series with")
    }

    func testSeriesAndSeriousAreExchangedWhereTheSentenceShowsIt() {
        assertMendedByBoth("The leak became series quickly.", "The leak became serious quickly.")
        assertMendedByBoth("Are you series?", "Are you serious?")
        assertMendedByBoth("He has a series back problem.", "He has a serious back problem.")
        assertMendedByBoth("Is something series going on?", "Is something serious going on?")
        assertMendedByBoth("The cut is not very series.", "The cut is not very serious.")
        assertMendedByBoth("The cut looks more series now.", "The cut looks more serious now.")
        assertMendedByBoth("They are very series people.", "They are very serious people.")
        assertMendedByBoth("Her second serious was about bridges.", "Her second series was about bridges.")
        assertMendedByBoth("She sent a serious of postcards.", "She sent a series of postcards.")
        assertMendedByBoth("This serious has nine parts.", "This series has nine parts.")
    }

    // MARK: Words that stand twice

    func testWhatClosesAPhraseMayStandTwice() {
        assertLeft("The heating is on on Mondays.", "The heating is on Mondays.")
        assertLeft("The shed Mira works in in summer is cold.", "The shed Mira works in summer is cold.")
        assertLeft("The house he lives at at present is small.", "The house he lives at present is small.")
        assertLeft("I need something to look at at night.", "I need something to look at night.")
        assertLeft("What did you cut it with with the knife gone?", "What did you cut it with the knife gone?")
        assertLeft("Is Mira in in the mornings?", "Is Mira in the mornings?")
        assertLeft("Come in in a minute.", "Come in a minute.")
        assertLeft("The town she grew up in in the north is empty now.", "The town she grew up in the north is empty now.")
        assertLeft("We walked by by accident.", "We walked by accident.")
        assertLeft("Put your coat on on the way out.", "Put your coat on the way out.")
        assertLeft("I handed it in in the morning.", "I handed it in the morning.")
        assertLeft("We drove by by mistake.", "We drove by mistake.")
        assertLeft("I need these in in May.", "I need these in May.")
        assertLeft("She moved back in in May.", "She moved back in May.")
        assertLeft("Mira is in in the mornings.", "Mira is in the mornings.")
        assertLeft("Is the doctor in in the mornings?", "Is the doctor in the mornings?")
        assertLeft("They want us in in May.", "They want us in May.")
        assertLeft("Customers dial in in the morning.", "Customers dial in the morning.")
    }

    func testTheVerbOfAClauseMayStandBesideTheNext() {
        assertLeft("The money he has has to last until spring.", "The money he has to last until spring.")
        assertLeft("The best there was was sold.", "The best there was sold.")
        assertLeft("Those who can can stay longer.", "Those who can stay longer.")
        assertLeft("What this is is a drill.", "What this is a drill.")
        assertLeft("The price as it is is fair.", "The price as it is fair.")
        assertLeft("The people we have have no keys.", "The people we have no keys.")
        assertLeft("The car my brother has has no roof.", "The car my brother has no roof.")
        assertLeft("I could could I not?", "I could I not?")
        assertLeft("Once you know it it is easy.", "Once you know it is easy.")
        assertLeft("I read this this morning.", "I read this morning.")
        assertLeft("When we can can the plums, call me.", "When we can the plums, call me.")
        assertLeft("What was was good.", "What was good.")
        assertLeft("This this morning was odd.", "This morning was odd.")
    }

    func testAWordTypedTwiceBecomesOne() {
        assertMendedByBoth("There is a hole in in the tent.", "There is a hole in the tent.")
        assertMendedByBoth("The keys are are on the hook.", "The keys are on the hook.")
        assertMendedByBoth("They have have two dogs.", "They have two dogs.")
        assertMendedByBoth("She has has a cold.", "She has a cold.")
        assertMendedByBoth("We will will pay on Friday.", "We will pay on Friday.")
        assertMendedByBoth("The hut is at at the lake.", "The hut is at the lake.")
        assertMendedByBoth("It it snowed all night.", "It snowed all night.")
        assertMendedByBoth("Do you have have a pen?", "Do you have a pen?")
        assertMendedByBoth("We waited and she was was late.", "We waited and she was late.")
        assertMendedByBoth("Is the party at at noon?", "Is the party at noon?")
        assertMendedByBoth("We left at at 15:00.", "We left at 15:00.")
        assertMendedByBoth("This this door sticks.", "This door sticks.")
        assertMendedByBoth("The rent is due by by Friday.", "The rent is due by Friday.")
        assertMendedByBoth("I know the code in in case he forgets.", "I know the code in case he forgets.")
        assertMendedByBoth("When when the bell rings, stop.", "When the bell rings, stop.")
        assertMendedByBoth("I talked about about the roof.", "I talked about the roof.")
    }

    /// A model that drops both of them says something else; and a mark between or around them is a
    /// reason for two.
    func testOneOfTheTwoAlwaysStays() {
        assertLeft("They live at at the harbor.", "They live the harbor.")
        assertLeft("The soup is is ready.", "The soup ready.")
        XCTAssertEqual(offer("They live at the the harbor.", "They live at harbor.", .strict), "They live at the the harbor.")
        assertLeft("He said \"at at\" and laughed.", "He said \"at\" and laughed.")
        assertLeft("If it is, is it ours?", "If it is it ours?")
        assertLeft("The one it was, was red.", "The one it was red.")
        assertLeft("The tea is is is cold.", "The tea is is cold.")
        assertLeft("Will will come later.", "Will come later.")
    }

    // MARK: Uncommon words

    /// Whoever types an uncommon word means it, and the everyday word a letter away is another.
    func testAnUncommonWordStays() {
        assertLeft("She had a stye in her left eye.", "She had a style in her left eye.")
        assertLeft("Planing the door took an hour.", "Planning the door took an hour.")
        assertLeft("The fens are wet all year.", "The pens are wet all year.")
        assertLeft("He bought a sloop from a farmer.", "He bought a stoop from a farmer.")
        assertLeft("The tern dived for fish.", "The teen dived for fish.")
        assertLeft("We saw a grebe on the pond.", "We saw a grebes on the pond.")
        assertLeft("The mare had a foal in May.", "The mare had a foul in May.")
        assertLeft("Put the awl back in the drawer.", "Put the all back in the drawer.")
        assertLeft("He gave the horse free rein.", "He gave the horse free rain.")
        assertLeft("You need to whet the knife.", "You need to wet the knife.")
        assertLeft("Moral courage is rare.", "Morale courage is rare.")
        assertLeft("Do not broach the topic today.", "Do not brooch the topic today.")
        assertLeft("She likes this style.", "She likes this stile.")
        assertLeft("The pens are in the drawer.", "The pews are in the drawer.")
        assertLeft("We ate bao for lunch.", "We ate boa for lunch.")
        // One word and not two everyday ones, and a plural that is none
        assertLeft("She came round for tea.", "She came around for tea.")
        assertLeft("The woman left early.", "The womans left early.")
    }

    func testAnEverydayWordOneSlipAwayIsMended() {
        assertMended("He is form a small town.", "He is from a small town.")
        assertMended("The train stoped twice.", "The train stopped twice.")
        assertMended("Nobody nows the answer.", "Nobody knows the answer.")
        // Two letters, and the words that say who, how many or not, are never exchanged like that
        assertLeft("They go up the hill.", "They do up the hill.")
        assertLeft("I like now what I see.", "I like not what I see.")
        assertLeft("It is hers and mine.", "It is here and mine.")
        assertLeft("They heard no one.", "They heard now one.")
        assertLeft("She gave it to me.", "She gave it to I.")
        // Two letters that changed places, those two and nothing else
        XCTAssertTrue(GrammarGuard.isSwap("hte", "the"))
        for typed in ["hto", "teh1", "htx"] { XCTAssertFalse(GrammarGuard.isSwap(typed, "the"), typed) }
        for typed in ["wxa", "wsu"] { XCTAssertFalse(GrammarGuard.isSwap(typed, "was"), typed) }
    }

    // MARK: Names

    func testNamesTypedSmallStay() {
        assertLeft("teun has the car today", "ten has the car today")
        assertLeft("lunch with teun at noon", "lunch with ten at noon")
        assertLeft("ask daan or me", "ask dan or me")
        assertLeft("thanks bence, that helps", "thanks hence, that helps")
        assertLeft("did nadav call you", "did nada call you")
        assertLeft("we met onur at noon", "we met our at noon")
        assertLeft("onur has the car", "our has the car")
        assertLeft("dor is late again", "door is late again")
        assertLeft("later aitor and i went home", "later actor and i went home")
        assertLeft("is nerea your cousin", "is area your cousin")
        assertLeft("we met joost at the market", "we met joust at the market")
        assertLeft("is joost your cousin", "is joust your cousin")
        assertLeft("joost wants the window seat", "joust wants the window seat")
        // The model that writes a capital has read a name too
        assertLeft("the letter is from jenssen", "the letter is from Jensen")
    }

    func testWhatIsNoNameIsStillMended() {
        assertMended("we met yuor cousin at noon", "we met your cousin at noon")
        assertMended("ask teh guard about it", "ask the guard about it")
        assertMended("my borther and i went home", "my brother and i went home")
        assertMended("thanks evryone, that helps", "thanks everyone, that helps")
        assertMended("did yuo call the plumber", "did you call the plumber")
        assertMended("hte bus is late again", "the bus is late again")
        assertMended("we met tehm at noon", "we met them at noon")
        assertMended("That tabel is wobbly.", "That table is wobbly.")
        assertMended("I will wait for a whlie.", "I will wait for a while.")
    }

    func testInitialsStay() {
        assertLeft("she is on the ehr team", "she is on the her team")
        assertLeft("she is on my ehr team", "she is on my her team")
        assertLeft("what about the aca then", "what about the act then", fixes: ["aca": "act"])
        assertLeft("the ocr is slow", "the orc is slow")
        assertLeft("the bbc has a new show", "the abc has a new show", fixes: ["bbc": "abc"])
        assertLeft("i flew from jfk today", "i flew from afk today", fixes: ["jfk": "afk"])
    }

    func testAWordWithAPartNobodyKnowsStays() {
        assertLeft("Install the erofs-utils first.", "Install the errors-utils first.")
    }

    // MARK: Spaces and hyphens

    func testNamesWrittenAsOneWordStay() {
        for (typed, reply) in [
            ("my-app", "my app"), ("the-lab", "the lab"), ("our-docs", "our docs"), ("to-do", "to do"), ("mychart", "my chart"), ("wetransfer", "we transfer"),
            ("justeat", "just eat"), ("theworks", "the works"), ("ipad", "i pad"), ("ilamp", "i lamp"), ("itai", "it ai"),
        ] {
            assertLeft("I opened \(typed) this morning.", "I opened \(reply) this morning.")
        }
        assertLeft("He is a has-been.", "He is a has been.")
        assertLeft("The catsat on the mat.", "The cats at on the mat.")
        assertLeft("We stayed at Hilltopin yesterday.", "We stayed at Hilltop in yesterday.")
        // A part that is no word, and a word that lost its second letter
        assertLeft("Look inthre again.", "Look in thre again.")
        assertLeft("Dinner is allready cooked.", "Dinner is all ready cooked.")
        // More than a space, a mark in between, a single letter, and words that are one
        assertLeft("Hang it nextto the mirror.", "Hang it next too the mirror.")
        assertLeft("We can waitfor the bus.", "We can wait, for the bus.")
        assertLeft("Hang it nextto the mirror.", "Hang it next the mirror.")
        assertLeft("They ran intox the wall.", "They ran into x the wall.")
        assertLeft("Put it on sthe shelf.", "Put it on s the shelf.")
        assertLeft("Nobody came without a coat.", "Nobody came with out a coat.")
        assertLeft("Where did-we park?", "Where did, we park?")
        assertLeft("Where zqd-we park?", "Where zqd we park?")
        assertLeft("Ask Did-we about it.", "Ask Did we about it.")
    }

    func testTwoWordsWithoutTheirSpaceAreParted() {
        assertMendedByBoth("Most ofthe chairs are new.", "Most of the chairs are new.")
        assertMendedByBoth("ithink we should go", "i think we should go")
        assertMendedByBoth("Look atthe sky.", "Look at the sky.")
        assertMendedByBoth("With-you tomorrow at nine.", "With you tomorrow at nine.")
        assertMendedByBoth("The bus leaves tomorrowat 9:15.", "The bus leaves tomorrow at 9:15.")
        assertMendedByBoth("We fed the catsat 9:00.", "We fed the cats at 9:00.")
        assertMendedByBoth("Restart the server. We can waitfor Tom.", "Restart the server. We can wait for Tom.")
    }

    // MARK: Small words of place

    func testAnotherSmallWordNeedsAReasonBesideIt() {
        assertLeft("The book was read by my son.", "The book was read to my son.")
        assertLeft("We arrived in time.", "We arrived on time.")
        assertLeft("She sat in the bus.", "She sat on the bus.")
        assertLeft("The shop in town is closed.", "The shop is town is closed.")
        assertLeft("I wonder if it is open.", "I wonder it it is open.")
        assertLeft("He is a member of the choir.", "He is a member or the choir.")
        assertLeft("Do you want tea or coffee?", "Do you want tea of coffee?")
        assertLeft("We met on May 4.", "We met in May 4.")
        assertLeft("He came in, Tuesday was quiet.", "He came on, Tuesday was quiet.")
        assertLeft("We arrived to the station.", "We arrived in the station.")
        assertLeft("It runs on 1200 watts.", "It runs in 1200 watts.")
        assertLeft("The lamp runs on 230 volts.", "The lamp runs in 230 volts.")
        assertLeft("The sign is on 5 doors.", "The sign is at 5 doors.")
        assertLeft("The shop it was near burned.", "The shop is was near burned.")
        assertLeft("The shop in town, a ruin.", "The shop is town, a ruin.")
        assertLeft("The beach if the sun shines, the museum if not.", "The beach is the sun shines, the museum if not.")
        assertLeft("I like it the way it is.", "I like if the way it is.")
        assertLeft("Is it the drawer?", "Is in the drawer?")
    }

    func testTheSmallWordThatTheOtherCallsForIsPut() {
        assertMended("The meeting is in Friday.", "The meeting is on Friday.")
        assertMended("We met on April.", "We met in April.")
        assertMended("They moved here on 2019.", "They moved here in 2019.")
        assertMended("The doors open on 9:30.", "The doors open at 9:30.")
        assertMended("The lid it broken.", "The lid is broken.")
        assertMended("He is a member or the choir.", "He is a member of the choir.")
        assertMended("The spoons are it the drawer.", "The spoons are in the drawer.")
        assertMended("We arrived to the station.", "We arrived at the station.")
    }

    // MARK: March

    func testTheBandMarches() {
        assertLeft("After march formation we rested.", "After March formation we rested.")
        assertLeft("They will march on Sunday.", "They will March on Sunday.")
        assertLeft("They came in march formation.", "They came in March formation.")
        assertLeft("We joined the last march.", "We joined the last March.")
        assertLeft("Every march needs a drum.", "Every March needs a drum.")
        assertLeft("We joined the march yesterday.", "We joined the March yesterday.")
        assertLeft("The lease ends in march.", "The lease ends in MARCH.")
        assertMendedByBoth("The lease ends in march.", "The lease ends in March.")
        assertMendedByBoth("It has rained since march.", "It has rained since March.")
        assertMendedByBoth("The fair is on march 9.", "The fair is on March 9.")
        assertMendedByBoth("The fair is on 9 march this year.", "The fair is on 9 March this year.")
    }

    // MARK: Apostrophes

    func testLetsWereAndItsWithoutAnApostropheStay() {
        assertLeft("The blind lets in a lot of light.", "The blind let's in a lot of light.")
        assertLeft("Lets himself in every night, that cat.", "Let's himself in every night, that cat.")
        assertLeft("Were any cups left?", "We're any cups left?")
        assertLeft("Were ready meals cheaper then?", "We're ready meals cheaper then?")
        assertLeft("Its being late annoyed me.", "It's being late annoyed me.")
        assertLeft("Its not knowing was the hard part.", "It's not knowing was the hard part.")
        assertLeft("My id card is new.", "My I'd card is new.")
        assertLeft("They were unable to come.", "They we're unable to come.")
        assertLeft("Were it not for the rain, we would go.", "We're it not for the rain, we would go.")
        assertLeft("Id my sister in the photo, please.", "I'd my sister in the photo, please.")
        assertLeft("The bowl is its, too.", "The bowl is it's, too.")
        assertLeft("It's one of ours.", "Its one of ours.")
        assertMended("Lets just go home.", "Let's just go home.")
        assertMended("Were not ready yet.", "We're not ready yet.")
    }

    func testWhoseItIsNeedsOneOwnerAndHisThing() {
        assertLeft("My savings account is empty.", "My saving's account is empty.")
        assertLeft("The farmers market opens at eight.", "The farmer's market opens at eight.")
        assertLeft("We painted the Woods house.", "We painted the Wood's house.")
        assertLeft("Woods house is for sale.", "Wood's house is for sale.")
        assertLeft("The 3 drivers coats are here.", "The 3 driver's coats are here.")
        assertLeft("The boys, tired from the walk, slept.", "The boy's, tired from the walk, slept.")
        assertLeft("My cousins 4QX77 code expired.", "My cousin's 4QX77 code expired.")
        assertLeft("The neighbors can hear us.", "The neighbor's can hear us.")
        assertLeft("The neighbors are away.", "The neighbor's are away.")
        assertLeft("The neighbors near the park moved.", "The neighbor's near the park moved.")
        assertLeft("The neighbors quickly left.", "The neighbor's quickly left.")
        assertLeft("The neighbors because of whom we moved are gone.", "The neighbor's because of whom we moved are gone.")
        assertLeft("The neighbors though loud are kind.", "The neighbor's though loud are kind.")
        assertLeft("The neighbors aren't home.", "The neighbor's aren't home.")
        assertLeft("My sisters and I left early.", "My sister's and I left early.")
        assertLeft("My cousins, kids and all, came.", "My cousin's, kids and all, came.")
        assertLeft("My cousins painted the shed.", "My cousin's painted the shed.")
        assertLeft("My cousins zqrt and bo came.", "My cousin's zqrt and bo came.")
        assertLeft("The ads budget is small.", "The ad's budget is small.")
        assertLeft("His pass number is wrong.", "His pas's number is wrong.")
        assertMendedByBoth("My cousins bike is gone.", "My cousin's bike is gone.")
        assertMendedByBoth("Mothers car is new.", "Mother's car is new.")
    }

    // MARK: How and what

    func testHowSomebodyIsStays() {
        assertLeft("He died happy.", "He died happily.")
        assertLeft("The sky looks clear.", "The sky looks clearly.")
        assertLeft("She arrived safe and dry.", "She arrived safely and dry.")
        assertLeft("They kept the room quiet.", "They kept the room quietly.")
        assertLeft("The room went quiet.", "The room went quietly.")
        assertLeft("They serve quick lunches.", "They serve quickly lunches.")
        assertLeft("The dog was happy.", "The dog was happily.")
        assertLeft("She came home happy.", "She came home happily.")
        assertLeft("We came from Oslo happy.", "We came from Oslo happily.")
        assertLeft("We used a clearly marked door.", "We used a clear marked door.")
        assertLeft("He spoke very clearly.", "He spoke very clear.")
        assertLeft("He was clearly tired.", "He was clear tired.")
        assertMendedByBoth("They waited happy for the bus.", "They waited happily for the bus.")
        assertMendedByBoth("It was not very clearly.", "It was not very clear.")
        assertMendedByBoth("He spoke gentle to her.", "He spoke gently to her.")
        assertMendedByBoth("She waved frantic for help.", "She waved frantically for help.")
        // The long one is no word, or is another word
        assertLeft("We work late.", "We work lately.")
        assertLeft("It is a nearly thing.", "It is a near thing.")
        XCTAssertFalse(GrammarGuard.sayHowAndWhat("ear", "early"))
        XCTAssertFalse(GrammarGuard.sayHowAndWhat("alone", "alonely"))
    }

    // MARK: What the writer or the app protects

    func testProtectedWordsHoldTheirNeighbors() {
        assertLeft("Where did-we park?", "Where did we park?", words: ["did-we"])
        assertLeft("cat --help on this machine is broken.", "Cat --help on this machine is broken.")
        assertLeft("/tmp is full of old files.", "/Tmp is full of old files.")
        assertLeft("npm is broken on this machine.", "Npm is broken on this machine.", words: ["npm"])
        assertLeft("\"we can go now.\"", "\"We can go now.\"")
        assertLeft("kubectl is not working again.", "Kubectl is not working again.")
    }

    // MARK: A sentence in another language

    func testStrangeWordsAreCountedAsTheyShouldBe() {
        // Names, with a capital or without one, short forms, words of the dictionary of one's own
        assertMended("Ngozi and Nerea recieved the parcel for me.", "Ngozi and Nerea received the parcel for me.")
        assertMended("I recieved it from nigel and karen for the move.", "I received it from nigel and karen for the move.")
        assertMended("idk tbh if we recieved it.", "idk tbh if we received it.")
        XCTAssertEqual(offer("We zorp and blik before we recieve it.", "We zorp and blik before we receive it.", .measuredLarger, words: ["zorp", "blik"]),
                       "We zorp and blik before we receive it.")
        // Too short to tell the language, and more repairs than strange words
        assertMended("Zorp recieved parcels.", "Zorp received parcels.")
        assertMended("The zorp and the blik recieved thier parcels untill noon.", "The zorp and the blik received their parcels until noon.")
        assertLeft("morgen gehen wir recieve schwimmen", "morgen gehen wir receive schwimmen")
    }

    // MARK: A word of the past, a name, a broken word

    func testAWrongPastFormBecomesTheRightVerb() {
        assertLeft("He catched the ball.", "He matched the ball.")
        assertLeft("We goed home.", "We hoed home.")
        assertMended("She refered to the map.", "She referred to the map.")
        assertMended("I tryed it twice.", "I tried it twice.")
        assertMended("Her helpth is good.", "Her health is good.")
        assertMended("He catched the ball.", "He caught the ball.")
        // Not a past form of anything: another first letter may well be a slip
        assertMended("He wsa ready early.", "He was ready early.")
    }

    func testAContractionAtTheStartIsNoName() {
        assertMended("Dont, please.", "Don't, please.")
        assertMended("Theyll be late.", "They'll be late.")
        assertMended("Tomorow, we leave.", "Tomorrow, we leave.")
        assertMended("Male is late again.", "Mail is late again.")
        assertLeft("Elin is late.", "Elan is late.")
        assertLeft("Elin will call.", "Elan will call.")
        assertMended("Shes late again.", "She's late again.")
        assertMended("Their is a bus at nine.", "There is a bus at nine.")
    }

    /// Only what the typo fixer made another word of is put back, and only what may be two words.
    func testRunTogetherWordsArePutBackAsTyped() {
        XCTAssertEqual(GrammarGuard.leavingRunTogetherWords(of: "a cup oftea", in: "a cup often"), "a cup oftea")
        XCTAssertEqual(GrammarGuard.leavingRunTogetherWords(of: "ofthe end", in: "Ofthe end"), "Ofthe end")
        XCTAssertFalse(GrammarGuard.mayBeTwoWords("intoa"))
        XCTAssertTrue(GrammarGuard.mayBeTwoWords("ofthe"))
    }

    /// What the rule for two everyday words takes for granted about the list.
    func testEverydayWordsAreOrdinaryWords() {
        for word in EverydayWords.words {
            XCTAssertTrue(word.count >= 3 && word.allSatisfy(\.isLetter), word)
            XCTAssertFalse(GrammarGuardData.meaningTurners.contains(word), word)
            XCTAssertFalse(FastTypoCorrector.developerLexicon.contains(word), word)
        }
        XCTAssertGreaterThan(EverydayWords.words.count, 1_000)
    }

    func testBothPiecesOfABrokenWordStay() {
        assertLeft("It is comple tely dry.", "It is comply tely dry.")
        assertLeft("It is comple tely dry.", "It is comple tell dry.")
        assertLeft("He is retur ning home.", "He is return ning home.")
        assertLeft("He is retur ning home.", "He is retur king home.")
        // Two words the dictionary knows are no broken word
        assertMended("They fee tired after the walk.", "They feel tired after the walk.")
    }
}
