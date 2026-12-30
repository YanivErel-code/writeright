import XCTest
@testable import WriteRightCore

// GrammarGuard: the rules that read the words around a change. Every case here is one a review
// of the first version found: a half of a change that got through without its other half, a
// form or a swap the sentence did not call for, a name or a code taken for a misspelt word, a
// mark put on the wrong kind of sentence. The texts are made up.

private func offer(_ original: String, _ proposed: String) -> String {
    GrammarGuard.offer(original: original, proposed: proposed, personalDictionary: AppSettings.defaultPersonalDictionary)
}

private func assertNothingOffered(_ original: String, _ proposed: String, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(offer(original, proposed), original, "something was offered", file: file, line: line)
}

private func assertOffered(_ original: String, _ proposed: String, _ expected: String, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(offer(original, proposed), expected, file: file, line: line)
}

// MARK: - Changes that stand or fall together

final class GrammarGuardGroupedChangeTests: XCTestCase {
    /// "your" -> "you are" is one change of two words. Judged apart, the first half ("you") was
    /// kept and the second ("are") refused: the app offered "You right".
    func testAContractionWrittenOutIsOneChange() {
        assertOffered("your right, we should leave early", "You are right, we should leave early.", "You are right, we should leave early.")
        assertOffered("Your going to like the new office.", "You are going to like the new office.", "You are going to like the new office.")
        assertOffered("whats the quickest way to the station", "What is the quickest way to the station?", "What is the quickest way to the station?")
        assertOffered("Your an expert if you can read that chart.", "You are an expert if you can read that chart.", "You are an expert if you can read that chart.")
        assertOffered("its there fault not ours", "It is their fault, not ours.", "It is their fault not ours.")
    }

    /// A contraction that was right is not written out for the writer, and no half of it stays.
    func testACorrectContractionIsNotWrittenOutAndNotHalved() {
        assertNothingOffered("Let's meet at noon.", "Let us meet at noon.")
        assertNothingOffered("I can't open the file.", "I can not open the file.")
    }

    /// A contraction that was wrong as typed may come back repaired and written out.
    func testAWrongContractionMayComeBackWrittenOut() {
        assertOffered("She don't have a key to the office.", "She does not have a key to the office.", "She does not have a key to the office.")
        assertOffered("The total dosn't match the invoice.", "The total does not match the invoice.", "The total does not match the invoice.")
        assertNothingOffered("They don't have a key.", "They does not have a key.")
    }

    /// A form that is only right next to a word the check refuses goes with that word: nobody
    /// wrote "Thank!" or "Thank for the lift".
    func testAFormThatLeansOnARefusedWordIsRefusedWithIt() {
        assertNothingOffered("Thanks!", "Thank you!")
        assertNothingOffered("Thanks for the lift, it saved me an hour.", "Thank you for the lift, it saved me an hour.")
        assertNothingOffered("Kind regards and thanks for all the advice.", "Kind regards and thank you for all the advice.")
        assertNothingOffered("There is no chance their side wins by Sunday.", "There is no chance their side will win by Sunday.")
        assertNothingOffered("We stay in the here and now.", "We stay in here and now.")
    }

    /// A spelling repair does not lean on its neighbours: it stays when the word invented next
    /// to it is dropped.
    func testARepairThatStandsByItselfStays() {
        assertOffered(
            "I asked at the desk, thier printer is broken.",
            "I asked at the desk, but their printer is broken.",
            "I asked at the desk, their printer is broken."
        )
    }

    /// An addition reads the words next to it as repaired: "she wokring" gets its "is" when the
    /// model also repaired "wokring", and "we wnat go" its "to".
    func testAnAdditionReadsTheRepairedWordInFrontOfIt() {
        assertOffered("she wokring from home today", "she is working from home today", "she is working from home today")
        assertOffered("we wnat go home", "we want to go home", "we want to go home")
    }
}

// MARK: - Number and time

final class GrammarGuardNumberAndTenseTests: XCTestCase {
    /// An -s is taken off or put on only where a word next to it calls for it.
    func testNumberIsChangedOnlyWhereAWordCallsForIt() {
        assertNothingOffered("How long it takes depends on the traffic.", "How long it takes depend on the traffic.")
        assertNothingOffered("Shopping list: wash car, walk dog, buy stamp", "Shopping list: wash cars, walk dogs, buy stamps.")
        assertNothingOffered("the parcel weighs nine pounds", "The parcel weighs nine pound.")
        assertNothingOffered("send two thousand euros", "Send two thousands euro.")
        assertNothingOffered("thirty percent of the seats are taken", "Thirty percents of the seats are taken.")
        // Wanted
        assertOffered("Their system show the parcel.", "Their system shows the parcel.", "Their system shows the parcel.")
        assertOffered("She walk to work every day.", "She walks to work every day.", "She walks to work every day.")
        assertOffered("They walks to work every day.", "They walk to work every day.", "They walk to work every day.")
        assertOffered("I have two cat and a dog.", "I have two cats and a dog.", "I have two cats and a dog.")
        assertOffered("The reports is due on Friday.", "The reports are due on Friday.", "The reports are due on Friday.")
        assertOffered("Each of the managers have a different view.", "Each of the managers has a different view.", "Each of the managers has a different view.")
        assertOffered("I bought two shirts and one of them don't fit.", "I bought two shirts and one of them doesn't fit.", "I bought two shirts and one of them doesn't fit.")
        assertOffered("What time does the shops close?", "What time do the shops close?", "What time do the shops close?")
    }

    /// "every children needs": what is wrong is the noun. The verb is not bent to fit it.
    func testTheVerbIsNotBentToAWrongNoun() {
        assertNothingOffered("Every students gets a locker.", "Every students get a locker.")
    }

    /// A word that ends in "s" and is not the plural or the s-form of the word without it.
    func testAWordIsNotCutDownToAnotherWord() {
        assertNothingOffered("she lost her glasses and the news is good", "She lost her glass and the new is good.")
        assertNothingOffered("what does it cost", "What doe it cost?")
        assertNothingOffered("many thanks and kind regards", "Many thank and kind regard.")
    }

    /// "My brother and I" are two.
    func testAnAndBeforeIMakesItPlural() {
        assertNothingOffered("My sister and me is going fishing.", "My sister and I am going fishing.")
        assertOffered("My sister and me is going fishing.", "My sister and I are going fishing.", "My sister and I are going fishing.")
    }

    /// A verb is moved into the past only by its own clause, not by a "was" somewhere else.
    func testThePastNeedsASignInTheVerbsOwnClause() {
        assertNothingOffered("I was told that you want the green one.", "I was told that you wanted the green one.")
        assertNothingOffered("I did the dishes and now I watch a film.", "I did the dishes and now I watched a film.")
        assertNothingOffered("Do you know where the charger is?", "Do you know where the charger was?")
        // A misspelt word the reply itself turns into "were" is no sign of the past
        assertOffered(
            "The sky looks grey and the roads where icy last time.",
            "The sky looked grey and the roads were icy last time.",
            "The sky looks grey and the roads were icy last time."
        )
        // Wanted
        assertOffered("Yesterday we go to the beach.", "Yesterday we went to the beach.", "Yesterday we went to the beach.")
        assertOffered("Last week I give him the keys.", "Last week I gave him the keys.", "Last week I gave him the keys.")
        assertOffered("We was at the park when it start raining.", "We were at the park when it started raining.", "We were at the park when it started raining.")
        assertOffered("I went to the shop and buy some milk.", "I went to the shop and bought some milk.", "I went to the shop and bought some milk.")
        assertOffered("The driver say he left it at the gate.", "The driver said he left it at the gate.", "The driver said he left it at the gate.")
    }

    /// "to" is followed by the base form, "have" by the participle directly.
    func testAfterToAndAfterHave() {
        assertNothingOffered("I want to go home", "I want to going home.")
        assertNothingOffered("I have to take the early train", "I have to taken the early train.")
        assertOffered("I look forward to hear from you.", "I look forward to hearing from you.", "I look forward to hearing from you.")
        assertOffered("He has went home.", "He has gone home.", "He has gone home.")
        assertOffered("I have already eat lunch.", "I have already eaten lunch.", "I have already eaten lunch.")
    }
}

// MARK: - Words the dictionary does not know

final class GrammarGuardUnknownWordTests: XCTestCase {
    /// A word of small letters that is a code, a host or a login is not a misspelt word.
    func testACodeOfSmallLettersIsNotRepaired() {
        assertNothingOffered("deadbeef", "Deadbeat.")
        assertNothingOffered("cafebabe", "cafe babe")
        assertNothingOffered("buildbox", "build box.")
        assertNothingOffered("log in as webadmin", "log in as web admin")
        assertOffered("ssh into buildbox and restart teh agent", "ssh into build box and restart the agent", "ssh into buildbox and restart the agent")
        assertNothingOffered("the key is abcd efgh ijkl mnop", "The key is abed edge kill mop.")
        XCTAssertFalse(GrammarGuard.hasSomethingToProofread("deadbeef", personalDictionary: []))
        XCTAssertFalse(GrammarGuard.hasSomethingToProofread("buildbox", personalDictionary: []))
        XCTAssertTrue(GrammarGuard.hasSomethingToProofread("ssh into buildbox", personalDictionary: []))
    }

    /// A name typed small gets its capital or stays. It is not made another name or a word.
    func testANameTypedSmallIsNotMadeAnotherWord() {
        assertNothingOffered("marta", "Martha.")
        assertNothingOffered("send it to kristin", "send it to Kristen")
        assertNothingOffered("pay me back on venmo", "pay me back on venom")
        XCTAssertFalse(GrammarGuard.hasSomethingToProofread("marta", personalDictionary: []))
    }

    /// Capitals are put on a word only where a list says the word is written so.
    func testCapitalsOnlyFromTheList() {
        assertNothingOffered("run npm install then npx tsc", "Run NPM install then NPX TSC.")
        assertOffered("is the vpn down again", "is the VPN down again", "is the VPN down again")
    }

    /// One word becomes two only where a list says so.
    func testAWordIsSplitOnlyFromTheList() {
        assertOffered("it happens everytime", "it happens every time", "it happens every time")
        assertOffered("thanks alot for the help", "thanks a lot for the help", "thanks a lot for the help")
        assertNothingOffered("restart the taskrunner", "restart the task runner")
    }

    /// Another language is not misspelt English.
    func testAnotherLanguageIsLeftAlone() {
        assertNothingOffered("boker tov everyone", "Broker tov everyone")
        assertNothingOffered("bitte nicht vergessen", "Bite night vergessen")
        assertOffered("toda raba, see you tomorow", "Today raba, see you tomorrow.", "toda raba, see you tomorrow.")
    }

    /// Two misspelt English words next to each other are still repaired.
    func testTwoMisspeltWordsSideBySideAreRepaired() {
        assertOffered("I found a bug in the serach funtion.", "I found a bug in the search function.", "I found a bug in the search function.")
        assertOffered("I found a bug in the serach funtion.", "I found a bug in the search funtion.", "I found a bug in the search funtion.")
    }
}

// MARK: - Small words

final class GrammarGuardSmallWordTests: XCTestCase {
    /// The same word twice can be right: only a few small words are taken for a slip.
    func testAWordStandingTwiceIsNotAlwaysASlip() {
        assertNothingOffered("Please turn it on on Monday.", "Please turn it on Monday.")
        assertNothingOffered("What it is is a mess.", "What it is a mess.")
        assertNothingOffered("you should not not answer him", "You should not answer him.")
        assertNothingOffered("I gave her her coat back", "I gave her coat back.")
        assertNothingOffered("please log in in the morning", "Please log in the morning.")
        assertOffered("Can you send me the the latest version?", "Can you send me the latest version?", "Can you send me the latest version?")
        assertOffered("I have been waiting for for two weeks.", "I have been waiting for two weeks.", "I have been waiting for two weeks.")
    }

    func testAnArticleIsRemovedOnlyInFrontOfAWordThatTakesNone() {
        assertNothingOffered("plan a is cheaper than plan b", "Plan is cheaper than plan b.")
        assertOffered("We were the there at noon.", "We were there at noon.", "We were there at noon.")
    }

    func testToAndBeAreAddedOnlyInFrontOfAVerb() {
        assertNothingOffered("she wanted help with the form", "She wanted to help with the form.")
        assertNothingOffered("I am going home after lunch", "I am going to home after lunch.")
        assertNothingOffered("they bring food every week", "They are bring food every week.")
        assertNothingOffered("we will to some extent agree", "We will some extent agree.")
        assertOffered("she going home now", "she is going home now", "she is going home now")
        assertOffered("we want go home", "we want to go home", "we want to go home")
    }
}

// MARK: - Words that are mistaken for each other

final class GrammarGuardConfusableTests: XCTestCase {
    /// The sentence the owner reported: "their" in front of a noun phrase is not "they're".
    func testTheirIsNotMadeTheyAreInFrontOfANoun() {
        assertOffered(
            "We were the there at noon, their in eternal schedule show a delay.",
            "We were there at noon, they're in eternal schedule show a delay.",
            "We were there at noon, their in eternal schedule show a delay."
        )
        assertOffered("Their going to call us back.", "They're going to call us back.", "They're going to call us back.")
    }

    /// A swap is kept in the direction the words around it call for, and refused in the other.
    func testASwapIsRefusedWhereTheWordsAroundCallForTheTypedWord() {
        assertNothingOffered("their house is big", "there house is big")
        assertNothingOffered("there is a problem", "their is a problem")
        assertNothingOffered("She is taller than me", "She is taller then me")
        assertNothingOffered("We ate and then left", "We ate and than left")
        assertNothingOffered("I would have gone", "I would of gone")
        assertNothingOffered("your coat is here", "you're coat is here")
        assertNothingOffered("I want to go too", "I want to go to")
        assertNothingOffered("I need two tickets", "I need too tickets.")
        assertNothingOffered("we waited for hours", "We waited four hours.")
        assertNothingOffered("please accept the terms", "Please except the terms.")
        assertNothingOffered("I know the answer", "I no the answer.")
        assertNothingOffered("Its colour faded after one wash.", "It's colour faded after one wash.")
        assertNothingOffered("The bus stood stationary for an hour.", "The bus stood stationery for an hour.")
        assertNothingOffered("the parked stationary van blocked us", "the parked stationery van blocked us")
        assertNothingOffered("the build passed last night", "The build past last night.")
        assertNothingOffered("all users lose their settings", "All users loose their settings.")
        assertNothingOffered("turn the heating off before you leave", "Turn the heating of before you leave.")
        assertNothingOffered("we were here an hour ago", "We were hear and hour ago.")
        assertNothingOffered("you're welcome to use it", "Your welcome to use it.")
        // Wanted
        assertOffered("There car is parked outside.", "Their car is parked outside.", "Their car is parked outside.")
        assertOffered("I think their is a problem.", "I think there is a problem.", "I think there is a problem.")
        assertOffered("It is better then nothing.", "It is better than nothing.", "It is better than nothing.")
        assertOffered("I should of called.", "I should have called.", "I should have called.")
        assertOffered("Is that you're coat?", "Is that your coat?", "Is that your coat?")
        assertOffered("Your welcome.", "You're welcome.", "You're welcome.")
        assertOffered("I have to much work.", "I have too much work.", "I have too much work.")
        assertOffered("We went too the park.", "We went to the park.", "We went to the park.")
        assertOffered("The dog wagged it's tail.", "The dog wagged its tail.", "The dog wagged its tail.")
        assertOffered("Its been raining and its cold", "It's been raining and it's cold", "It's been raining and it's cold")
        assertOffered("I bought some stationary for school.", "I bought some stationery for school.", "I bought some stationery for school.")
        assertOffered("The funny think is, nobody noticed.", "The funny thing is, nobody noticed.", "The funny thing is, nobody noticed.")
    }

    /// An apostrophe goes into a listed contraction and nowhere else, and never comes out.
    func testAnApostropheOnlyInAContraction() {
        assertNothingOffered("the cats are in the garden", "The cat's are in the garden.")
        assertNothingOffered("I can't come and he won't either", "I cant come and he wont either.")
        assertNothingOffered("it went well, thanks", "It went we'll, thanks.")
        assertNothingOffered("open a shell and check the user id", "Open a she'll and check the user I'd.")
    }

    /// A given name at the start of a sentence is not swapped for the word it looks like.
    func testANameAtTheStartOfASentenceStays() {
        assertNothingOffered("Angel will join the call", "Angle will join the call.")
    }
}

// MARK: - What kind of sentence it is

final class GrammarGuardSentenceKindTests: XCTestCase {
    /// A question does not get a full stop. Where the model put one, the repair is kept and
    /// the mark left out.
    func testAQuestionGetsNoFullStop() {
        assertOffered("whats the plan for teh weekend", "What's the plan for the weekend.", "What's the plan for the weekend")
        assertOffered("any word on teh delivery", "Any word on the delivery.", "Any word on the delivery")
        assertOffered("so what do you make of teh offer", "So what do you make of the offer.", "So what do you make of the offer")
        assertOffered("hey are you joining tomorow", "Hey are you joining tomorrow.", "Hey are you joining tomorrow")
    }

    /// The question is read behind "so", "hey", "ok but".
    func testAQuestionBehindALeadInGetsItsMark() {
        assertOffered("so what do you make of teh offer", "So what do you make of the offer?", "So what do you make of the offer?")
        assertOffered("hey are you joining tomorow", "Hey are you joining tomorrow?", "Hey are you joining tomorrow?")
        assertOffered("and how is teh new flat", "And how is the new flat?", "And how is the new flat?")
        assertOffered("ok but why did it fial", "Ok but why did it fail?", "Ok but why did it fail?")
        assertOffered("do you have teh keys", "Do you have the keys?", "Do you have the keys?")
        assertOffered("have they sent teh parcel", "Have they sent the parcel?", "Have they sent the parcel?")
    }

    /// "do", "have", "don't" open an order as often as a question: no question mark on an order,
    /// and an order keeps its full stop.
    func testAnOrderGetsNoQuestionMark() {
        assertOffered("do it now and dont wait", "Do it now and don't wait?", "Do it now and don't wait")
        assertOffered("have fun at the partey", "Have fun at the party?", "Have fun at the party")
        assertOffered("dont touch the servr", "Don't touch the server.", "Don't touch the server.")
    }

    /// Where the check cannot tell a question from a statement, it adds no mark at all.
    func testNoMarkWhereItCannotTell() {
        assertOffered("you coming to teh party", "You coming to the party.", "You coming to the party")
    }

    /// A question mark alone is a repair where the writer began the question with a capital.
    func testAQuestionMarkAloneIsARepairOnAWrittenQuestion() {
        assertOffered("Would you send it before the holidays", "Would you send it before the holidays?", "Would you send it before the holidays?")
        assertNothingOffered("how many grams are in a kilo", "How many grams are in a kilo?")
        assertNothingOffered("Please send it before the holidays", "Please send it before the holidays?")
    }
}
