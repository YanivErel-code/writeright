import XCTest
@testable import WriteRightCore

// Everyday texts in which a form, a pronoun or a small word was changed although it was right, or was
// left although it was wrong: for each rule the change that is refused now, and the repairs beside it
// that are still made. All sentences are made up.

final class GrammarGuardDailyATests: XCTestCase {
    private let everyModel: [GrammarGuard.Latitude] = [.strict, .wide, .measuredLarger, .measuredSmall]
    private let measured: [GrammarGuard.Latitude] = [.measuredLarger, .measuredSmall]

    private func offer(_ typed: String, _ reply: String, _ latitude: GrammarGuard.Latitude) -> String {
        GrammarGuard.review(original: typed, proposed: reply, personalDictionary: [], latitude: latitude).text
    }

    /// No model may make this change.
    private func assertLeft(_ typed: String, _ reply: String, line: UInt = #line) {
        for latitude in everyModel { XCTAssertEqual(offer(typed, reply, latitude), typed, "\(latitude)", line: line) }
    }

    /// Every model may.
    private func assertMended(_ typed: String, _ reply: String, line: UInt = #line) {
        for latitude in everyModel { XCTAssertEqual(offer(typed, reply, latitude), reply, "\(latitude)", line: line) }
    }

    /// The two measured models may, and no other one.
    private func assertMendedByTheMeasured(_ typed: String, _ reply: String, line: UInt = #line) {
        for latitude in measured { XCTAssertEqual(offer(typed, reply, latitude), reply, "\(latitude)", line: line) }
        for latitude in everyModel where !measured.contains(latitude) { XCTAssertEqual(offer(typed, reply, latitude), typed, "\(latitude)", line: line) }
    }

    // MARK: Who does it

    func testAPronounWithItsOwnVerbIsTheOneWhoDoesIt() {
        assertLeft("every time i text she leaves me on read", "every time i text her leaves me on read")
        assertLeft("when i knock he pretends to be asleep", "when i knock him pretends to be asleep")
        assertLeft("if you wait they give you a discount", "if you wait them give you a discount")
        assertLeft("Once you sign they send the keys by mail.", "Once you sign them send the keys by mail.")
        assertLeft("whenever i cook she never says thanks", "whenever i cook her never says thanks")
        assertLeft("if i complain they will just laugh", "if i complain them will just laugh")
        assertLeft("after i called he apologised", "after i called him apologised")
        assertLeft("she told he was late again", "she told him was late again")
        assertLeft("when you call i answer", "when you call me answer")
        assertLeft("when i call they answer", "when i call them answer")
        assertLeft("when i ask he keys in the code", "when i ask him keys in the code")
    }

    func testAPronounSomethingIsDoneToIsRepaired() {
        assertMended("i told she about the party", "i told her about the party")
        assertMended("please give they my number", "please give them my number")
        assertMended("we saw he at the station", "we saw him at the station")
        assertMended("my boss made they wait outside", "my boss made them wait outside")
        assertMended("let they go", "let them go")
        assertMended("i gave he books", "i gave him books")
        assertMended("i met she parents", "i met her parents")
        assertMended("we found he locked out", "we found him locked out")
        assertMended("when you give they water be careful", "when you give them water be careful")
        assertMended("they invited we to dinner", "they invited us to dinner")
        assertMended("we took they home after the party", "we took them home after the party")
        assertMended("when we took they home it rained", "when we took them home it rained")
    }

    // MARK: Then and than

    func testThenWithNothingToCompareStays() {
        assertLeft("Would Monday be easier then?", "Would Monday be easier than?")
        assertLeft("The rent was lower then.", "The rent was lower than.")
        assertLeft("things were simpler then, i guess", "things were simpler than, i guess")
        assertLeft("it was colder then and we had no heating", "it was colder than and we had no heating")
        assertLeft("ok see you later then thanks", "ok see you later than thanks")
        assertLeft("we were happier then than we are now", "we were happier than than we are now")
        assertLeft("if it gets worse then call the doctor", "if it gets worse than call the doctor")
        assertLeft("if the price is lower then buy two", "if the price is lower than buy two")
        assertLeft("once it is warmer then we can plant the beans", "once it is warmer than we can plant the beans")
        assertLeft("if you are older then you pay more", "if you are older than you pay more")
        assertLeft("when it is later then we'll go home", "when it is later than we'll go home")
    }

    func testThenThatComparesBecomesThan() {
        assertMended("the bus is slower then the train", "the bus is slower than the train")
        assertMended("this one is better then that", "this one is better than that")
        assertMended("she sings better then before", "she sings better than before")
        assertMended("it is worse then when we started", "it is worse than when we started")
        assertMended("i would rather walk then drive", "i would rather walk than drive")
        assertMended("if it takes longer then you think call me", "if it takes longer than you think call me")
        assertMended("if it is bigger then a shoebox it costs more", "if it is bigger than a shoebox it costs more")
        assertMended("i would rather stay then go if you ask me", "i would rather stay than go if you ask me")
        assertMended("if i could i would rather walk then drive", "if i could i would rather walk than drive")
    }

    // MARK: Wishes and questions

    func testAWishAndAQuestionAreNoStatement() {
        assertLeft("everyone have a good weekend", "everyone has a good weekend")
        assertLeft("thanks everyone have a lovely evening", "thanks everyone has a lovely evening")
        assertLeft("Everybody have fun at the lake!", "Everybody has fun at the lake!")
        assertLeft("anyone need a ride to the airport", "anyone needs a ride to the airport")
        assertLeft("hey anybody know a good plumber", "hey anybody knows a good plumber")
        assertLeft("anyone still want tickets for saturday", "anyone still wants tickets for saturday")
    }

    func testAStatementAboutEveryoneIsRepaired() {
        assertMended("everyone want to come with us", "everyone wants to come with us")
        assertMended("everyone have to bring a towel", "everyone has to bring a towel")
        assertMended("everybody have their own desk", "everybody has their own desk")
        assertMended("i think everyone have a key", "i think everyone has a key")
        assertMended("if anyone want to join let me know", "if anyone wants to join let me know")
        assertMended("someone need to feed the cat", "someone needs to feed the cat")
        assertMended("anyone don't know this", "anyone doesn't know this")
    }

    // MARK: Of and have

    func testOfThatBelongsToTheWordBehindItStays() {
        assertLeft("We would of course cover the cost.", "We would have course cover the cost.")
        assertLeft("I could of course be wrong.", "I could have course be wrong.")
        assertLeft("It would of necessity take longer.", "It would have necessity take longer.")
        assertLeft("That might of itself be a problem.", "That might have itself be a problem.")
    }

    func testOfInFrontOfWhatWasDoneIsHave() {
        assertMended("i would of called you", "i would have called you")
        assertMended("she must of been tired", "she must have been tired")
        assertMended("we could of just taken the bus", "we could have just taken the bus")
        assertMended("she could of easily won", "she could have easily won")
        assertMended("you could of at least said hello", "you could have at least said hello")
        assertMended("we should of went home", "we should have gone home")
        assertMended("i should of tell him", "i should have told him")
        assertMended("they must of put it in the garage", "they must have put it in the garage")
        assertMended("we would of all agreed", "we would have all agreed")
        assertMended("I know, I should of.", "I know, I should have.")
        assertMended("i should of but i was too tired", "i should have but i was too tired")
    }

    // MARK: Have and are left out

    func testAQuestionWithoutItsHelperStays() {
        assertLeft("you seen my charger", "you saw my charger")
        assertLeft("hey you done with the shower", "hey you did with the shower")
        assertLeft("you guys eaten already", "you guys ate already")
        assertLeft("mom you seen my blue shirt", "mom you saw my blue shirt")
        assertLeft("anyone seen my keys", "anyone saw my keys")
        assertLeft("they done eating", "they did eating")
        assertLeft("let me know when he done with the printer", "let me know when he did with the printer")
        assertLeft("the kids eaten yet", "the kids ate yet")
        assertLeft("we done here", "we did here")
        assertLeft("the work done here is good", "the work did here is good")
    }

    func testAParticipleInAStatementIsRepaired() {
        assertMended("i done all the dishes", "i did all the dishes")
        assertMended("we seen that film twice", "we saw that film twice")
        assertMended("she gone home at five", "she went home at five")
        assertMended("you done a great job", "you did a great job")
        assertMended("i know what he done", "i know what he did")
        assertMended("look what you done with the kitchen", "look what you did with the kitchen")
        assertMended("you seen him yesterday at the bank", "you saw him yesterday at the bank")
        assertMended("i think you done it wrong", "i think you did it wrong")
        assertMended("the thing you done was mean", "the thing you did was mean")
    }

    // MARK: One thing and many

    func testTheThingBehindItsArticleGetsNoPluralEnding() {
        assertLeft("this is a new idea", "this is a new ideas")
        assertLeft("he told me a funny story", "he told me a funny stories")
        assertLeft("we want a quiet room", "we want a quiet rooms")
        assertLeft("these is a good place", "these is a good places")
        assertLeft("my son needs a new coat", "my son needs a new coats")
        assertLeft("these is my last bottle", "these is my last bottles")
        assertMended("the trouble is my brother need help", "the trouble is my brother needs help")
        assertMended("a dog bark at night", "a dog barks at night")
        assertMended("a new user click the wrong button", "a new user clicks the wrong button")
        assertMended("in the morning a train leave at six", "in the morning a train leaves at six")
        assertMended("i know a friend need help", "i know a friend needs help")
        assertMended("it says a user need a key", "it says a user needs a key")
        assertMended("i have a dogs", "i have a dog")
        assertMendedByTheMeasured("i need a new phones", "i need a new phone")
        assertMendedByTheMeasured("he is a good friends of mine", "he is a good friend of mine")
        assertLeft("we need a new sales office", "we need a new sale office")
    }

    func testAPluralBehindThisStays() {
        assertLeft("can you sign this forms", "can you sign this form")
        assertLeft("what do you think about this pictures", "what do you think about this picture")
        assertLeft("please send this old letters today", "please send this old letter today")
        assertLeft("i like that shoes", "i like that shoe")
        assertMended("can you sign this forms", "can you sign these forms")
        assertMended("this reports is late", "this report is late")
        assertMended("every shoes", "every shoe")
    }

    func testTheseIsOneThing() {
        assertLeft("these is my new address", "these are my new address")
        assertLeft("these was a good idea", "these were a good idea")
        assertLeft("those is the last bottle", "those are the last bottle")
        assertMended("these is my cousins", "these are my cousins")
        assertMended("these was the last seats", "these were the last seats")
        assertMended("these is a few of my books", "these are a few of my books")
        assertMended("these is my old clothes", "these are my old clothes")
        assertMended("these is my brother and sister", "these are my brother and sister")
        assertMended("these is very good", "these are very good")
    }

    func testTheVerbGoesWithTheWordItAsks() {
        assertLeft("the boxes is your dad picking them up", "the boxes are your dad picking them up")
        assertLeft("the chairs is anyone taking those", "the chairs are anyone taking those")
        assertLeft("the tickets is mia bringing them", "the tickets are mia bringing them")
        assertLeft("the tickets is mia coming with us", "the tickets are mia coming with us")
        assertLeft("the batteries is there any left", "the batteries are there any left")
        assertLeft("the lamps is there a cheaper shop", "the lamps are there a cheaper shop")
        assertLeft("the bags is there space for them", "the bags are there space for them")
        assertLeft("your shoes is that where you left them", "your shoes are that where you left them")
        assertLeft("the reason for the delays is that nobody answered", "the reason for the delays are that nobody answered")
        assertLeft("the plates has anybody washed them", "the plates have anybody washed them")
        assertMended("the kids is playing outside", "the kids are playing outside")
        assertMended("the dogs is always chasing them", "the dogs are always chasing them")
        assertMended("the kids is alwys playing outside", "the kids are always playing outside")
        assertMended("the boys is there since noon", "the boys are there since noon")
        assertMended("the keys was there a minute ago", "the keys were there a minute ago")
        assertMended("the kids has someone to play with", "the kids have someone to play with")
        assertMended("they is someone i trust", "they are someone i trust")
        assertMended("do you has this in blue", "do you have this in blue")
    }

    // MARK: The letter i

    func testTheVariableIStays() {
        assertLeft("the loop ends when i is zero", "the loop ends when I am zero")
        assertLeft("if i is not even skip the row", "if I am not even skip the row")
        assertLeft("in the loop i starts at 0", "in the loop I start at 0")
        assertLeft("the index i never reaches ten", "the index I never reach ten")
        assertLeft("run npm i in the folder", "run npm I in the folder")
        assertLeft("the part for i in range is slow", "the part for I in range is slow")
    }

    func testTheWordIIsRepaired() {
        assertMended("i is very tired", "I am very tired")
        assertMended("i is not coming", "I am not coming")
        assertMended("i has a question", "I have a question")
        assertMended("i wants to go home", "I want to go home")
        assertMended("i lives in a small town", "I live in a small town")
        assertMended("when i was three we moved", "when I was three we moved")
        assertMended("with npm i can install it", "with npm I can install it")
        assertMended("the npm i have is old", "the npm I have is old")
    }

    // MARK: A verb without its ending

    func testAVerbWithoutItsEndingIsNoOtherWord() {
        assertLeft("I'm write to ask about my order.", "I'm right to ask about my order.")
        assertLeft("the book is write in french", "the book is right in french")
        assertLeft("we're buy a house", "we're by a house")
        assertLeft("you're lose weight", "you're loose weight")
        assertLeft("i'm meet him at six", "i'm meat him at six")
        assertMended("i think you are write, it is closed", "i think you are right, it is closed")
        assertMended("you are write about the price", "you are right about the price")
        assertMended("the hotel is write next to the bank", "the hotel is right next to the bank")
        assertMended("we are hear to help", "we are here to help")
        assertMended("the shop is buy the station", "the shop is by the station")
        assertMended("that is wear i grew up", "that is where i grew up")
        assertMended("the handle is lose again", "the handle is loose again")
    }

    // MARK: Used to

    func testAThingIsUsedToDoSomething() {
        assertLeft("the shed is used to keep the bikes", "the shed is used to keeping the bikes")
        assertLeft("This form is used to request a refund.", "This form is used to requesting a refund.")
        assertLeft("they are used to open the gate", "they are used to opening the gate")
        assertMended("i am used to get up early", "i am used to getting up early")
        assertMended("she's used to work alone", "she's used to working alone")
        assertMended("he got used to live alone", "he got used to living alone")
        assertMended("my kids are used to share a room", "my kids are used to sharing a room")
        assertMendedByTheMeasured("i'm not used to drive here", "i'm not used to driving here")
    }

    // MARK: Only for a measured model

    func testTheVerbOfAQuestionGoesBackToItsBaseForm() {
        assertMendedByTheMeasured("does the script needs more memory", "does the script need more memory")
        assertMendedByTheMeasured("why did the bus stopped here", "why did the bus stop here")
        assertMendedByTheMeasured("Did the parcel arrived on time?", "Did the parcel arrive on time?")
        assertMendedByTheMeasured("hey did the new driver knew the way", "hey did the new driver know the way")
        assertMendedByTheMeasured("what time did the shop closed", "what time did the shop close")
        assertMendedByTheMeasured("did sarah finished the report", "did sarah finish the report")
        assertMendedByTheMeasured("does the app works offline", "does the app work offline")
        assertMendedByTheMeasured("did the kids liked the new house", "did the kids like the new house")
    }

    func testAQuestionWithItsOwnVerbStays() {
        assertLeft("did the parcel sent on monday arrive", "did the parcel send on monday arrive")
        assertLeft("did the kids lost at the zoo cry", "did the kids lose at the zoo cry")
        assertLeft("does the test results page load", "does the test result page load")
        assertLeft("will the test results change", "will the test result change")
        assertLeft("did the man arrested last night confess", "did the man arrest last night confess")
        assertLeft("did the money raised help", "did the money raise help")
        assertLeft("do the dishes left in the sink", "do the dishes leave in the sink")
        assertLeft("he did the work needed for it", "he did the work need for it")
    }

    func testWhatWasDoneToAThing() {
        assertMendedByTheMeasured("the house was build in 1920", "the house was built in 1920")
        assertMendedByTheMeasured("your order was send this morning", "your order was sent this morning")
        assertMendedByTheMeasured("Breakfast is include.", "Breakfast is included.")
        assertMendedByTheMeasured("the door was lock, so we left", "the door was locked, so we left")
        assertMendedByTheMeasured("the shop is close on sundays", "the shop is closed on sundays")
        assertMendedByTheMeasured("the issue is solve now", "the issue is solved now")
    }

    func testWhatIsToBeDoneAndHowAThingIsStay() {
        assertLeft("all he did was complain about the food", "all he did was complained about the food")
        assertLeft("our plan is leave in may", "our plan is left in may")
        assertLeft("the shop is open on sundays", "the shop is opened on sundays")
        assertLeft("the station is close by the river", "the station is closed by the river")
        assertLeft("there will be demand for more", "there will be demanded for more")
        assertLeft("it was work for two days", "it was worked for two days")
        assertLeft("The clues were surround, coding, and styled.", "The clues were surrounded, coding, and styled.")
        assertLeft("the roads were ice everywhere", "the roads were iced everywhere")
    }
}
