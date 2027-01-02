import XCTest
@testable import WriteRightCore

/// Learning the words somebody does not want changed, as it happens while they type.
///
/// The words are made up. "nexxt" is one the macOS spell checker turns into "next"; "wrold" stands
/// for a real misspelling that is not on the built-in list; "teh" is on that list.
final class WordLearningTests: XCTestCase {
    /// The settings store of the typist made last, to open it a second time as after a restart.
    private var defaults: UserDefaults!

    /// Somebody at the keyboard, with settings of their own: nothing learned yet.
    private func typist(app: String = "com.example.notes") -> Typist {
        defaults = MemoryDefaults()
        return Typist(settings: AppSettings(defaults: defaults), app: app)
    }

    private func assertNothingLearned(_ typist: Typist, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(typist.settings.learnedWords.isEmpty, "learned: \(typist.settings.learnedWords.keys.sorted())", file: file, line: line)
        XCTAssertEqual(typist.settings.personalDictionary, AppSettings.defaultPersonalDictionary, file: file, line: line)
        XCTAssertEqual(typist.notices, [], file: file, line: line)
    }

    // MARK: - Delete right after a fix

    /// What this is for: "nexxt" becomes "next", the word is put back, and it must stay for good.
    ///
    /// Fails without: `RejectionMemory.noteKey` confirming a put-back word on the letter that
    /// follows, `WordLearner.act` storing it, and `AppSettings.learnWord`.
    func testDeleteThenALetterLearnsTheWordForGood() {
        let typist = typist()
        typist.type("we move to nexxt ")
        XCTAssertEqual(typist.field, "We move to next ", "the fixer changes the word, as reported")

        typist.delete()
        XCTAssertEqual(typist.field, "We move to nexxt ", "Delete puts the typed word back")
        assertNothingLearned(typist)

        typist.type("t")
        XCTAssertTrue(typist.settings.personalDictionary.contains("nexxt"))
        XCTAssertEqual(typist.settings.learnedWords["nexxt"]?.source, .putBack)
        XCTAssertEqual(typist.notices, ["Will not change “nexxt” again"])

        // Stored: a new settings object on the same store has it, as after a restart.
        let restarted = AppSettings(defaults: defaults)
        XCTAssertTrue(restarted.personalDictionary.contains("nexxt"))
        XCTAssertNotNil(restarted.learnedWords["nexxt"])

        // Typed again, anywhere, it is left alone, and the person is not told a second time.
        typist.type("oday. Then nexxt again, and nexxt. ")
        XCTAssertEqual(typist.field, "We move to nexxt today. Then nexxt again, and nexxt. ")
        XCTAssertEqual(typist.notices.count, 1)

        // So do the other two paths: the cleaning before a sentence is proofread ...
        XCTAssertEqual(
            typist.corrector.applyLiveCorrectionsToSentence(
                "we move to nexxt today ",
                personalDictionary: restarted.personalDictionary
            ),
            "We move to nexxt today "
        )
        // ... and the check of what the model answered: the other repair is still offered.
        XCTAssertEqual(
            LocalGrammarLLM.restoreProtectedWords(
                original: "we move to nexxt tommorow",
                corrected: "We move to next tomorrow.",
                protectedWords: restarted.personalDictionary
            ),
            "We move to nexxt tomorrow."
        )
    }

    /// Fails without: Delete as the next key ending the wait in `noteKey`. (With the wait still
    /// open, the first letter typed afterwards would teach the word.)
    func testDeleteThenMoreDeletesLearnsNothing() {
        let typist = typist()
        typist.type("we move to nexxt ")
        typist.delete() // the word comes back
        typist.delete(6) // and is deleted, space and all
        XCTAssertEqual(typist.field, "We move to ")
        typist.type("the next one. ")
        assertNothingLearned(typist)
        XCTAssertFalse(typist.corrector.sessionIgnoredWords.contains("nexxt"), "not ignored for the session either")

        // The next time it is corrected like any other slip.
        typist.type("Then nexxt ")
        XCTAssertEqual(typist.field, "We move to the next one. Then next ")
        assertNothingLearned(typist)
    }

    /// Somebody who typed a space too many takes it back and types a comma. Delete brought the
    /// slip back on the way, which they did not ask for: the comma fixes it again.
    ///
    /// Fails without: `review` breaking off for a restored word that was not deleted into.
    func testDeleteThenTheSpaceRemovedIsFixedAgain() {
        let typist = typist()
        typist.type("hello wrold ")
        XCTAssertEqual(typist.field, "Hello world ")
        typist.delete()
        XCTAssertEqual(typist.field, "Hello wrold ")
        typist.delete()
        typist.type(", ")
        XCTAssertEqual(typist.field, "Hello world, ")
        assertNothingLearned(typist)
    }

    /// Whoever wants "nexxt," and not "nexxt " goes the same way at first, and must not go round
    /// in circles: the second time the word is put back in the same place, it stays. Somebody
    /// who only changed the mark twice pressed the same keys, so that is half of what a word
    /// needs, and it is said.
    ///
    /// Fails without: `putBackHereBefore`, which `review` hands on to the second fix in a place,
    /// and the half that the second put-back is worth.
    func testPuttingTheWordBackTwiceInTheSamePlaceLeavesItThereAndCountsHalf() {
        let typist = typist()
        typist.type("we move to nexxt ")
        typist.delete() // the word comes back
        typist.delete() // the space goes
        typist.type(",")
        XCTAssertEqual(typist.field, "We move to next,", "fixed once more")
        assertNothingLearned(typist)

        typist.delete() // back again
        XCTAssertEqual(typist.field, "We move to nexxt,")
        typist.delete() // the comma goes
        typist.type(".")
        XCTAssertEqual(typist.field, "We move to nexxt.", "left alone now")
        XCTAssertEqual(typist.notices, ["Left “nexxt” as typed"])
        XCTAssertEqual(typist.learned, [])

        // Any second rejection teaches it: here the word is typed again where it was fixed.
        typist.type(" Then nexxt is ")
        XCTAssertEqual(typist.field, "We move to nexxt. Then next is ")
        typist.delete(8)
        typist.type("nexxt is ")
        XCTAssertEqual(typist.field, "We move to nexxt. Then nexxt is ")
        XCTAssertEqual(typist.notices, ["Left “nexxt” as typed", "Will not change “nexxt” again"])

        // A slip of the built-in list is left alone there too, and still not learned.
        let slip = self.typist()
        slip.type("it is teh ")
        slip.delete(2)
        slip.type(",")
        slip.delete(2)
        slip.type(".")
        XCTAssertEqual(slip.field, "It is teh.")
        XCTAssertFalse(slip.settings.personalDictionary.contains("teh"))
        XCTAssertEqual(slip.notices, [])
    }

    /// Fails without: `noteKey` confirming only on a letter or a digit. A punctuation mark or
    /// Return right after Delete is what somebody presses who wanted the space gone.
    func testDeleteThenAPunctuationMarkOrReturnLearnsNothing() {
        let first = typist()
        first.type("hello wrold ")
        first.delete()
        first.type(", and so on ")
        assertNothingLearned(first)

        let second = typist()
        second.type("hello wrold ")
        second.delete()
        second.pressReturn()
        second.type("next line ")
        assertNothingLearned(second)
        XCTAssertFalse(second.corrector.sessionIgnoredWords.contains("wrold"))
    }

    /// A message that ends with the word: fix, Delete, Return. That is half. Somebody who only
    /// wanted the mark gone before sending presses the same keys, so messages sent this way never
    /// teach a word by themselves; together with a rejection of another kind they do.
    ///
    /// Fails without: `noteLineEnd` counting half for a put-back word when the line ends, and
    /// `weakPoints` keeping such halves from completing a word.
    func testDeleteThenReturnCountsHalfAndNeverTeachesAlone() {
        let typist = typist()
        for message in ["we move to nexxt.", "is it nexxt?", "so much for nexxt."] {
            typist.type(message)
            XCTAssertTrue(typist.field.hasSuffix("next" + String(message.last!)), "still corrected")
            typist.delete()
            XCTAssertTrue(typist.field.hasSuffix("nexxt" + String(message.last!)))
            typist.pressReturn(sendsTheMessage: true)
            typist.wait(30)
        }
        assertNothingLearned(typist)

        // One rejection of another kind (the word typed again where it was fixed) completes it.
        typist.type("we stay on nexxt and wait ")
        typist.delete(14)
        typist.type("nexxt and wait ")
        XCTAssertEqual(typist.field, "We stay on nexxt and wait ")
        XCTAssertEqual(typist.notices, ["Will not change “nexxt” again"])

        // The other way round as well: first a half of another kind, then Delete and Return.
        let other = self.typist()
        other.type("we stay on nexxt and wait ")
        other.delete(14)
        other.type("nexxt and wait ")
        XCTAssertEqual(other.notices, ["Left “nexxt” as typed"])
        other.pressReturn(sendsTheMessage: true)
        other.type("is it nexxt?")
        other.delete()
        other.pressReturn(sendsTheMessage: true)
        XCTAssertEqual(other.notices, ["Left “nexxt” as typed", "Will not change “nexxt” again"])

        // A slip of the built-in list is not learned this way, however often.
        let slip = self.typist()
        for _ in 1...5 {
            slip.type("it is teh.")
            XCTAssertEqual(slip.field, "It is the.")
            slip.delete()
            slip.pressReturn(sendsTheMessage: true)
            slip.wait(5)
        }
        assertNothingLearned(slip)
    }

    /// The fix is deleted, the word typed again, and Return ends the line. Return does not look
    /// at the word for typos, so nothing asks about it; it is a word put back all the same.
    ///
    /// Fails without: `noteLineEnd` finding the word that stands again at the end of the line.
    func testTheWordTypedAgainAndEndedWithReturnIsLearned() {
        let typist = typist()
        typist.type("we move to nexxt ")
        XCTAssertEqual(typist.field, "We move to next ")
        typist.delete(5) // the first puts "nexxt " back, four more leave "ne"
        typist.type("xxt")
        typist.pressReturn(sendsTheMessage: true)
        XCTAssertEqual(typist.notices, ["Will not change “nexxt” again"])

        // A line that simply ends with a slip teaches nothing.
        let other = self.typist()
        other.type("so teh wrold")
        other.pressReturn(sendsTheMessage: true)
        other.type("so teh wrold")
        other.pressReturn(sendsTheMessage: true)
        assertNothingLearned(other)
    }

    /// The fix came with a full stop. After Delete the natural next key is a space; the word that
    /// follows it confirms.
    ///
    /// Fails without: a space keeping the wait open in `noteKey`.
    func testASpaceAfterDeleteWaitsForTheNextWord() {
        let typist = typist()
        typist.type("we move to nexxt.")
        XCTAssertEqual(typist.field, "We move to next.")
        typist.delete()
        XCTAssertEqual(typist.field, "We move to nexxt.")
        typist.type(" ")
        assertNothingLearned(typist)
        typist.type("T")
        XCTAssertEqual(typist.notices, ["Will not change “nexxt” again"])
    }

    /// Fails without: the run and the app being compared before a put-back word is confirmed. A
    /// click in between means the letter is typed somewhere else, maybe to repair the word.
    func testALetterTypedAfterAClickDoesNotConfirm() {
        let typist = typist()
        typist.type("hello wrold ")
        typist.delete()
        typist.click(caretAfter: "Hello wr")
        typist.type("o")
        assertNothingLearned(typist)
    }

    // MARK: - The same word typed again in the same place

    /// Fails without: the unbroken-typing branch of `review`, and `deletedAtOnce` being set when
    /// the first key after a fix is Delete.
    func testTheWordTypedAgainInTheSamePlaceIsLeftAloneAndLearned() {
        let typist = typist()
        typist.type("we move to nexxt ")
        XCTAssertEqual(typist.field, "We move to next ")

        // Later than the four seconds in which Delete puts the word back by itself.
        typist.wait(6)
        typist.delete(5)
        XCTAssertEqual(typist.field, "We move to ")
        typist.type("nexxt ")
        XCTAssertEqual(typist.field, "We move to nexxt ", "not changed the second time")
        XCTAssertEqual(typist.notices, ["Will not change “nexxt” again"])
        XCTAssertEqual(typist.settings.learnedWords["nexxt"]?.source, .putBack)
    }

    /// What somebody does who does not know that Delete puts the word back: they start deleting
    /// the fix at once, find their own word half deleted, and type the rest again.
    ///
    /// Fails without: `wordDeletedInto` being set in `noteDeletion`, and `review` taking a
    /// restored word that was deleted into and typed again as a full rejection.
    func testDeletingTheFixAtOnceAndTypingTheWordAgain() {
        let typist = typist()
        typist.type("we move to nexxt ")
        typist.delete(5) // meant for "next ": the first puts "nexxt " back, four more leave "ne"
        XCTAssertEqual(typist.field, "We move to ne")
        typist.type("xxt ")
        XCTAssertEqual(typist.field, "We move to nexxt ")
        XCTAssertEqual(typist.notices, ["Will not change “nexxt” again"])
    }

    /// Coming back to the word after typing on counts half: deleting back over a few words and
    /// typing them again, slip included, happens without anybody meaning to keep the slip.
    ///
    /// Fails without: `review` giving half to a fix whose first following key was not Delete.
    func testComingBackLaterCountsHalfAndTheSecondTimeLearns() {
        let typist = typist()
        typist.type("we move to nexxt soon ")
        typist.delete(10)
        XCTAssertEqual(typist.field, "We move to ")
        typist.type("nexxt soon. ")
        XCTAssertEqual(typist.field, "We move to nexxt soon. ", "left alone where it was put back")
        XCTAssertEqual(typist.learned, [])
        XCTAssertEqual(typist.notices, ["Left “nexxt” as typed"], "said, so that a typo left in this way is noticed")

        // Somewhere else it is still corrected ...
        typist.type("Then nexxt again ")
        XCTAssertEqual(typist.field, "We move to nexxt soon. Then next again ")
        // ... and put back a second time, it is learned.
        typist.delete(11)
        typist.type("nexxt again ")
        XCTAssertEqual(typist.field, "We move to nexxt soon. Then nexxt again ")
        XCTAssertEqual(typist.notices, ["Left “nexxt” as typed", "Will not change “nexxt” again"])
    }

    /// Fails without: the half that a word typed again after a click is worth, and the place
    /// being told from the text in front of the caret (`place`).
    func testTheWordTypedOverTheFixAfterAClick() {
        let typist = typist()
        typist.type("we move to nexxt and wait ")
        XCTAssertEqual(typist.field, "We move to next and wait ")

        // The fix is selected with the mouse and typed over.
        typist.click(caretAfter: "We move to ")
        typist.type("nexxt ")
        XCTAssertEqual(typist.field, "We move to nexxt ")
        XCTAssertEqual(typist.learned, [])
        XCTAssertEqual(typist.notices, ["Left “nexxt” as typed"])

        typist.click(caretAfter: "We move to nexxt and wait ")
        typist.type("for nexxt too ")
        XCTAssertEqual(typist.field, "We move to nexxt and wait for next too ")
        typist.click(caretAfter: "We move to nexxt and wait for ")
        typist.type("nexxt ")
        XCTAssertEqual(typist.field, "We move to nexxt and wait for nexxt ")
        XCTAssertEqual(typist.notices, ["Left “nexxt” as typed", "Will not change “nexxt” again"])
    }

    /// Fails without: the terminal branch of the same rule, which goes by the typed line alone.
    func testInATerminalTheTypedLineTellsThePlace() {
        let typist = typist(app: "com.apple.Terminal")
        typist.type("please move to nexxt ")
        XCTAssertEqual(typist.field, "please move to next ")
        typist.wait(6)
        typist.delete(5)
        typist.type("nexxt ")
        XCTAssertEqual(typist.field, "please move to nexxt ")
        XCTAssertEqual(typist.notices, ["Will not change “nexxt” again"])
    }

    /// Some terminals do not let other apps read what they show. A line typed there may stand at
    /// a prompt that hides its input, so no word of it is saved or shown in a message, whatever is
    /// done with its fix. Delete still keeps the change away until WriteRight quits.
    ///
    /// Fails without: `mayBeLearned` (`WordLearner.noteLineNotSeenOnScreen` sets it for the fix
    /// that follows, `RejectionMemory.count` never learns such a word).
    func testNothingIsLearnedWhereTheTerminalCannotBeRead() {
        let typist = typist(app: "com.apple.Terminal")
        typist.terminalShowsItsText = false
        typist.pressReturn() // a prompt of its own: the line before is known
        typist.type("please move to nexxt ")
        XCTAssertEqual(typist.field, "\nplease move to next ")
        typist.delete()
        typist.type("today ")
        XCTAssertEqual(typist.field, "\nplease move to nexxt today ")
        assertNothingLearned(typist)
        XCTAssertNil(defaults.object(forKey: "wr.learnedWords"), "nothing was written to the settings")
        XCTAssertTrue(typist.corrector.sessionIgnoredWords.contains("nexxt"), "kept away until WriteRight quits")

        // The other ways teach nothing there either.
        typist.pressReturn()
        typist.type("so we ship wrold ")
        typist.wait(6)
        typist.delete(6)
        typist.type("wrold ")
        typist.pressReturn()
        assertNothingLearned(typist)
        XCTAssertNil(defaults.object(forKey: "wr.pendingRejections"), "nor is a count kept for later")

        // Dismissed suggestions for lines of that terminal teach nothing either.
        for sentence in ["we ship plonk soon", "is plonk ready?", "so plonk it is"] {
            typist.learner.noteDismissal(
                original: sentence,
                corrected: sentence.replacingOccurrences(of: "plonk", with: "plank"),
                from: "com.apple.Terminal"
            )
        }
        assertNothingLearned(typist)
        // In another app they do.
        typist.learner.noteDismissal(original: "we ship plonk soon", corrected: "we ship plank soon", from: "com.example.notes")
        typist.learner.noteDismissal(original: "is plonk ready?", corrected: "is plank ready?", from: "com.example.notes")
        XCTAssertEqual(typist.notices, ["Will not change “plonk” again"])

        // The same keys in a terminal that can be read teach the word.
        let readable = self.typist(app: "com.apple.Terminal")
        readable.pressReturn()
        readable.type("please move to nexxt ")
        readable.delete()
        readable.type("today ")
        XCTAssertEqual(readable.notices, ["Will not change “nexxt” again"])
    }

    // MARK: - Real slips stay slips

    /// The habit: the same slips in one sentence after the other, with ordinary deleting in
    /// between. Every one is fixed and nothing is learned.
    ///
    /// Fails without: `review` asking for the same place before it leaves a word alone. The place
    /// is told twice over, by the text in front (`place`) and, in unbroken typing, by the position
    /// (`wordStart`, `typedFront`); with both taken out, "wrold" stays in the second sentence.
    func testTheHabitualTypoIsFixedEveryTime() {
        let typist = typist()
        typist.type("I saw teh wrold today. ")
        typist.wait(10)
        typist.type("Then teh wrr")
        typist.delete()
        typist.type("old turned. ")
        typist.wait(10)
        typist.type("After thaa")
        typist.delete()
        typist.type("t teh wrold was quiet. ")
        XCTAssertEqual(
            typist.field,
            "I saw the world today. Then the world turned. After that the world was quiet. "
        )
        assertNothingLearned(typist)
    }

    /// Two messages that begin alike, each with the slip in it. Return sent the first.
    ///
    /// Fails without: Return starting a new typing run (`KeystrokeBuffer.submitLine`) together
    /// with `noteKey` dropping the app's fixes at Return. Each of the two alone still keeps the
    /// messages apart; with both taken out, "wrold" stays in the second message.
    func testTheSameSlipAtTheStartOfTwoMessagesIsFixedInBoth() {
        let typist = typist()
        for _ in 1...3 {
            typist.type("so teh wrold ")
            XCTAssertEqual(typist.field, "So the world ")
            typist.pressReturn(sendsTheMessage: true)
            typist.wait(5)
        }
        assertNothingLearned(typist)
    }

    /// The same, for messages that are sent with a button or a shortcut and not with Return.
    ///
    /// Fails without: `onlyTheWordWasTyped` in `review`.
    func testTheSameOpeningInAMessageSentWithAClickIsFixedAgain() {
        let typist = typist()
        for _ in 1...4 {
            typist.type("so I think teh wrold ")
            XCTAssertEqual(typist.field, "So I think the world ")
            typist.click(caretAfter: "") // sent, and the empty field clicked
            typist.wait(5)
        }
        assertNothingLearned(typist)
    }

    /// A few words deleted and typed again, slip included.
    ///
    /// Fails without: `frontDeleted` (`noteDeletion` sets it when a letter in front of the word
    /// goes, `review` then fixes the word again).
    func testWordsDeletedAndTypedAgainWithTheSlipAreFixedAgain() {
        let typist = typist()
        typist.type("this is one wrold ")
        XCTAssertEqual(typist.field, "This is one world ")
        typist.wait(6)
        typist.delete(10) // back into "one"
        XCTAssertEqual(typist.field, "This is ")
        typist.type("one wrold ")
        XCTAssertEqual(typist.field, "This is one world ")
        assertNothingLearned(typist)
    }

    /// Fails without: `rejectionNeeded` asking twice as much for a word of the built-in list.
    func testASlipFromTheBuiltInListNeedsTwoRejections() {
        let typist = typist()
        typist.type("it is teh ")
        XCTAssertEqual(typist.field, "It is the ")
        typist.delete()
        typist.type("one. ")
        XCTAssertEqual(typist.field, "It is teh one. ")
        assertNothingLearned(typist)
        XCTAssertFalse(typist.corrector.sessionIgnoredWords.contains("teh"))

        // Still corrected.
        typist.type("Say teh ")
        XCTAssertEqual(typist.field, "It is teh one. Say the ")
        // Rejected on a second occasion: now it is learned.
        typist.delete()
        typist.type("word ")
        XCTAssertEqual(typist.field, "It is teh one. Say teh word ")
        XCTAssertEqual(typist.notices, ["Will not change “teh” again"])
    }

    /// One occasion is one rejection, however it goes on.
    ///
    /// Fails without: the `rejected` state, which leaves the place alone and is not counted again.
    func testOneOccasionCountsOnce() {
        let typist = typist()
        typist.type("it is teh ")
        typist.delete()
        typist.type("x")
        // The same place once more: the letter and the space go, and a space is typed again.
        typist.delete(2)
        typist.type(" ")
        XCTAssertEqual(typist.field, "It is teh ", "left alone where it was rejected")
        assertNothingLearned(typist)
    }

    /// Fails without: `learnableWord`, and `count` answering a clear rejection of such a change
    /// with "until WriteRight quits" (what Delete always did) and not with a word to learn.
    func testAChangeOfCapitalLettersIsNeverLearned() {
        // The start of a sentence.
        let sentence = typist()
        sentence.type("hello ")
        XCTAssertEqual(sentence.field, "Hello ")
        sentence.delete()
        sentence.type("there ")
        XCTAssertEqual(sentence.field, "hello there ")
        assertNothingLearned(sentence)
        XCTAssertTrue(sentence.corrector.sessionIgnoredWords.contains("hello"), "kept away until WriteRight quits, as before")

        // A single letter: "i".
        let letter = typist()
        letter.type("so i ")
        XCTAssertEqual(letter.field, "So I ")
        letter.delete()
        letter.type("went ")
        XCTAssertEqual(letter.field, "So i went ")
        assertNothingLearned(letter)

        // The Caps Lock repair.
        let capsLock = typist()
        capsLock.type("ARE YOU ")
        XCTAssertEqual(capsLock.field, "Are you ")
        capsLock.delete()
        capsLock.type("there ")
        XCTAssertEqual(capsLock.field, "ARE YOU there ")
        assertNothingLearned(capsLock)

        // Typed again in lower case in the same place: that is how everybody types the first
        // word of a sentence, and it gets its capital again.
        let again = typist()
        again.type("see you. hello ")
        XCTAssertEqual(again.field, "See you. Hello ")
        again.wait(6)
        again.delete(6)
        again.type("hello there ")
        XCTAssertEqual(again.field, "See you. Hello there ")
        again.delete(12)
        again.type("hello you ")
        XCTAssertEqual(again.field, "See you. Hello you ")
        assertNothingLearned(again)
        XCTAssertFalse(again.corrector.sessionIgnoredWords.contains("hello"))

        // Delete twice in the same place does keep the small letter, until WriteRight quits.
        let twice = typist()
        twice.type("hello ")
        twice.delete(2)
        twice.type(",")
        XCTAssertEqual(twice.field, "Hello,")
        twice.delete(2)
        twice.type(".")
        XCTAssertEqual(twice.field, "hello.")
        assertNothingLearned(twice)
        XCTAssertTrue(twice.corrector.sessionIgnoredWords.contains("hello"))
    }

    /// A line begun again from its first word, with the same slip in that word.
    ///
    /// Fails without: `review` asking for something typed in front before a word that was come
    /// back to later counts (`onlyTheWordWasTyped`).
    func testALineBegunAgainIsFixedAgain() {
        let typist = typist()
        typist.type("wrold is big ")
        XCTAssertEqual(typist.field, "World is big ")
        typist.delete(13)
        XCTAssertEqual(typist.field, "")
        typist.type("wrold is small ")
        XCTAssertEqual(typist.field, "World is small ")
        assertNothingLearned(typist)
    }

    /// The end of a sentence written anew, beginning at a slip of the built-in list.
    ///
    /// Fails without: `typingItAgainCounts`, which takes a slip of the built-in list out of
    /// everything that counts half.
    func testASlipFromTheBuiltInListTypedAgainLaterIsFixedAgain() {
        let typist = typist()
        typist.type("I saw teh cat ")
        XCTAssertEqual(typist.field, "I saw the cat ")
        typist.wait(6)
        typist.delete(8) // "the cat " goes, the words in front stay
        XCTAssertEqual(typist.field, "I saw ")
        typist.type("teh dog ")
        XCTAssertEqual(typist.field, "I saw the dog ")

        // The same after a click: the fix selected and the slip typed over it.
        typist.click(caretAfter: "I saw ")
        typist.type("teh ")
        XCTAssertEqual(typist.field, "I saw the ")
        assertNothingLearned(typist)
    }

    // MARK: - Taking a lesson back

    /// Delete pressed to add an ending to the word: the slip comes back, a letter follows, and
    /// the slip would be learned. Deleting it right away takes that back.
    ///
    /// Fails without: the take-back in `noteDeletion` and `AppSettings.unlearnWord`.
    func testDeletingTheLearnedWordRightAwayTakesItBack() {
        let typist = typist()
        typist.type("hello wrold ")
        typist.delete()
        typist.type("s")
        XCTAssertEqual(typist.field, "Hello wrold s")
        XCTAssertTrue(typist.settings.personalDictionary.contains("wrold"))

        typist.delete(2) // the letter and the space: nothing yet
        XCTAssertTrue(typist.settings.personalDictionary.contains("wrold"))
        typist.delete() // into the word
        XCTAssertFalse(typist.settings.personalDictionary.contains("wrold"))
        XCTAssertTrue(typist.settings.learnedWords.isEmpty)
        XCTAssertEqual(typist.notices, ["Will not change “wrold” again", "Will correct “wrold” again"])

        // And it is corrected again.
        typist.delete(4)
        typist.type("worlds. Big wrold ")
        XCTAssertEqual(typist.field, "Hello worlds. Big world ")
        XCTAssertEqual(typist.notices.count, 2)
    }

    /// Fails without: `takeBackWindow`. Half a minute later the word is the person's own.
    func testAfterHalfAMinuteTheLessonStays() {
        let typist = typist()
        typist.type("we move to nexxt ")
        typist.delete()
        typist.type("s")
        typist.wait(31)
        typist.delete(3)
        XCTAssertTrue(typist.settings.personalDictionary.contains("nexxt"))
        XCTAssertEqual(typist.notices, ["Will not change “nexxt” again"])
    }

    // MARK: - Dismiss

    /// Fails without: `WordLearner.noteDismissal` and the count in `RejectionMemory.noteDismissal`.
    func testDismissingTwiceLearnsTheWord() {
        let typist = typist()
        typist.learner.noteDismissal(original: "we ship nexxt soon", corrected: "we ship next soon")
        assertNothingLearned(typist) // once learns nothing

        typist.learner.noteDismissal(original: "is nexxt ready?", corrected: "is next ready?")
        XCTAssertTrue(typist.settings.personalDictionary.contains("nexxt"))
        XCTAssertEqual(typist.settings.learnedWords["nexxt"]?.source, .dismissed)
        XCTAssertEqual(typist.notices, ["Will not change “nexxt” again"])
        XCTAssertNotNil(AppSettings(defaults: defaults).learnedWords["nexxt"])
    }

    /// Fails without: `singleWordChange` and the `isKnownWord` guard.
    func testDismissalsThatNeverTeach() {
        let typist = typist()
        // Two words changed, in three sentences.
        for sentence in ["we ship nexxt sooon", "they ship nexxt sooon", "you ship nexxt sooon"] {
            typist.learner.noteDismissal(original: sentence, corrected: sentence.replacingOccurrences(of: "nexxt sooon", with: "next soon"))
        }
        // An ordinary word: dismissing "setting" must not stop it from ever being checked.
        for sentence in ["change my setting", "open the setting", "one more setting"] {
            typist.learner.noteDismissal(original: sentence, corrected: sentence + "s")
        }
        // Capital letters only.
        for sentence in ["hello there", "hello again", "hello you"] {
            typist.learner.noteDismissal(original: sentence, corrected: "H" + sentence.dropFirst())
        }
        assertNothingLearned(typist)
    }

    /// Fails without: nothing of ours. It pins what the default check rests on: the macOS
    /// dictionary knows an ordinary word and does not know the made-up one.
    func testTheSystemDictionaryTellsOrdinaryWordsFromMadeUpOnes() {
        XCTAssertTrue(WordLearner.macOSDictionaryKnows("setting"))
        XCTAssertTrue(WordLearner.macOSDictionaryKnows("their"))
        XCTAssertFalse(WordLearner.macOSDictionaryKnows("nexxt"))
    }

    // MARK: - The check after Delete

    /// Delete puts a word back, and nobody knows yet whether it is wanted. The check of the
    /// sentence that follows is made for the other words and leaves this one alone, until a key
    /// says what it is or the caret goes somewhere else.
    ///
    /// Fails without: `RejectionMemory.wordJustPutBack`, set in `noteUndo` for Option-Delete too,
    /// dropped by the next key in `noteKey` and by a new typing run, and gone with its fix.
    func testTheWordPutBackIsLeftOutOfTheCheckUntilAKeySaysWhatItIs() {
        func afterDelete(option: Bool = false, _ next: (Typist) -> Void = { _ in }) -> Set<String> {
            let typist = typist()
            typist.type("we move to nexxt ")
            XCTAssertEqual(typist.learner.wordsJustPutBack(in: typist.buffer), [], "nothing was put back yet")
            typist.delete(option: option)
            XCTAssertEqual(typist.field, "We move to nexxt ")
            next(typist)
            return typist.learner.wordsJustPutBack(in: typist.buffer)
        }
        XCTAssertEqual(afterDelete(), ["nexxt"])
        XCTAssertEqual(afterDelete(option: true), ["nexxt"], "Option-Delete puts it back as well")
        XCTAssertEqual(afterDelete { $0.type(" ") }, ["nexxt"], "a space says nothing yet")
        XCTAssertEqual(afterDelete { $0.wait(60) }, ["nexxt"])

        XCTAssertEqual(afterDelete { $0.type("t") }, [], "it is in the dictionary now")
        XCTAssertEqual(afterDelete { $0.type(" t") }, [])
        XCTAssertEqual(afterDelete { $0.delete() }, [], "only the space was meant: a typo like any other")
        XCTAssertEqual(afterDelete { $0.type(",") }, [])
        XCTAssertEqual(afterDelete { $0.click(caretAfter: "We ") }, [])
        XCTAssertEqual(afterDelete { $0.secureInputStarts() }, [])
        XCTAssertEqual(afterDelete { $0.wait(RejectionMemory.lifetime + 1) }, [], "no longer remembered than the fix")

        // The repair of a line in capitals changes two words at once.
        let capitals = typist()
        capitals.type("so THIS IS ")
        XCTAssertEqual(capitals.fixes.last, "THIS IS>this is")
        capitals.delete()
        XCTAssertEqual(capitals.learner.wordsJustPutBack(in: capitals.buffer), ["this", "is"])
    }

    // MARK: - Forgetting

    /// Fails without: `forgetOld` (the place is forgotten after three minutes) and `forgetRecent`
    /// (secure keyboard entry empties the memory, the put-back word that waits included).
    func testTheMemoryForgetsAfterItsTimeAndOnSecureInput() {
        let late = typist()
        late.type("we move to nexxt ")
        late.wait(RejectionMemory.lifetime + 1)
        late.delete(5)
        late.type("nexxt ")
        XCTAssertEqual(late.field, "We move to next ", "too long ago: fixed like the first time")
        assertNothingLearned(late)

        let secure = typist()
        secure.type("we move to nexxt ")
        secure.delete()
        XCTAssertTrue(secure.learner.awaitsNextKey)
        secure.secureInputStarts()
        XCTAssertEqual(secure.learner.memory.fixCount, 0)
        XCTAssertFalse(secure.learner.awaitsNextKey)
        secure.type("t")
        assertNothingLearned(secure)
    }

    /// The word was never changed, so typing it again rejects nothing.
    ///
    /// Fails without: `learner.forgetRecent()` in `EventTapController.correctionCameTooLate`, which
    /// the typist stands in for.
    func testAFixThatCameTooLateIsNotOneThatWasRejected() {
        let typist = typist()
        typist.type("We move to ")
        typist.nextFixComesTooLate = true
        typist.type("nexxt ")
        XCTAssertEqual(typist.field, "We move to nexxt ")
        XCTAssertEqual(typist.fixes, [])
        typist.delete(6)
        typist.type("nexxt ")
        XCTAssertEqual(typist.fixes, ["nexxt>next"], "fixed like the first time")
        assertNothingLearned(typist)
    }

    /// Fails without: the bound in `RejectionMemory.review`; here seen from the typing side.
    func testTheMemoryIsBounded() {
        let typist = typist()
        for number in 1...30 {
            typist.type("line \(number) has wrold ")
            typist.wait(1)
        }
        XCTAssertEqual(typist.learner.memory.fixCount, RejectionMemory.capacity)
        assertNothingLearned(typist)
    }

    // MARK: - The key listener

    /// The key listener is part of the app, which a test cannot load, so the typist above stands
    /// in for it. This holds the listener to the calls the typist makes: when one of them is lost,
    /// in a merge for instance, this fails.
    ///
    /// Fails without: the calls to `learner` in `EventTapController.swift`.
    func testTheKeyListenerMakesTheCallsTheTypistMakes() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(
            contentsOf: root.appendingPathComponent("Sources/WriteRight/EventTapController.swift"),
            encoding: .utf8
        )
        func position(of text: String, file: StaticString = #filePath, line: UInt = #line) throws -> String.Index {
            try XCTUnwrap(source.range(of: text), "the key listener no longer has: \(text)", file: file, line: line).lowerBound
        }

        // Every key is shown to the learner: after the check for secure input, which lets no key
        // through, and before any key is acted on.
        let secureInput = try position(of: "learner.forgetRecent()\n            floatingPill.hideAll()")
        // The character of a key is not read while an input method is active.
        let everyKey = try position(
            of: "learner.noteKeyDown(event, buffer: buffer, plainLayout: inputSource.isPlainKeyboardLayout)"
        )
        let firstKeyHandled = try position(of: "// 1. Global hotkey")
        XCTAssertLessThan(secureInput, everyKey)
        XCTAssertLessThan(everyKey, firstKeyHandled)

        // Delete right after a fix is reported, and no longer keeps the word away by itself.
        _ = try position(of: "learner.noteUndo(original: last.originalWord, replacement: last.correctedWord, buffer: buffer)")
        XCTAssertFalse(source.contains("corrector.ignoreForSession("))

        // No fix is made without asking: the fixer is called in one place, inside the learner's
        // decision, which is the last step for a terminal and for a text field alike.
        let lastStep = try position(of: "decide: { allowed in")
        let learnerDecides = try position(of: "learner.decide(on: allowed.text, buffer: last.typed) {")
        let fixerIsAsked = try position(of: "corrector.correctTrailingSpan(")
        XCTAssertLessThan(lastStep, learnerDecides)
        XCTAssertLessThan(learnerDecides, fixerIsAsked)
        XCTAssertEqual(source.components(separatedBy: "corrector.correctTrailingSpan(").count, 2, "the fixer is asked in one place only")
        XCTAssertFalse(source.contains("return .fix("), "a fix that the learner is not asked about")

        // After Delete has put a word back, the sentence is checked again: that key took the signs
        // of its other mistakes off the screen, and until a check has answered, Option-Tab is
        // held. The check does not flag the word that was put back. Which word that is, is read
        // when the check is asked for, before a further key can come in between.
        let code = try RepositoryFiles.code(of: "Sources/WriteRight/EventTapController.swift")
        let undone = try XCTUnwrap(RepositoryFiles.part(of: code, from: "learner.noteUndo(", to: "lastAutoCorrection = nil"))
        XCTAssertTrue(undone.contains("""
                                buffer.replaceTrailingWord(oldLength: toDrop, with: last.originalWord, delimiter: last.delimiter)
                                inspectFocusedField(.insideWord, preferAXField: !buffer.isTerminalApp)
            """), "no check follows Delete")

        // A fix that was decided too late is never typed, and the learner is told of its key once
        // more. It must not take the word that stayed for one that was put back.
        let tooLate = try XCTUnwrap(RepositoryFiles.part(of: code, from: "func correctionCameTooLate()", to: "noteSkip("))
        XCTAssertTrue(tooLate.contains("learner.forgetRecent(butNotWhatWasPutBack: true)"))
        let asked = try XCTUnwrap(RepositoryFiles.part(of: code, from: "func inspectFocusedField(", to: "sentenceCheck.begin("))
        XCTAssertTrue(asked.contains("let justPutBack = learner.wordsJustPutBack(in: buffer)"))
        XCTAssertTrue(code.contains("try await self?.proofreadText(sentence, leavingAlone: justPutBack, isTypingCheck: true)"))
        XCTAssertTrue(code.contains("personalDictionary: settings.personalDictionary.union(leavingAlone),"))
        XCTAssertTrue(code.contains("let personalDictionary = conditions.personalDictionary"))

        // The message that says a word was learned comes up while the person types. The check
        // that follows a pause, and Return, leave it on screen.
        let check = source[try position(of: "public func inspectFocusedField(")..<(try position(of: "public func dismissCurrentSuggestion()"))]
        XCTAssertFalse(check.contains("hideAll()"), "a check that finds nothing takes a message away")
        XCTAssertTrue(check.contains("floatingPill.hideSuggestion()"))
        _ = try position(of: "floatingPill.lineEnded()")

        // The typed text is replaced from outside only through `replaceText`, which starts a new
        // typing run: the learner tells places by positions within one run.
        XCTAssertFalse(source.contains("buffer.text = "), "the buffer was written without a new typing run")
        XCTAssertTrue(source.contains("buffer.replaceText(with:"))

        _ = try position(of: "learner.noteDismissal(original: suggestion.original, corrected: suggestion.corrected, from: suggestion.sourceAppBundleId)")
        // A terminal that cannot be read: said before the fallback that lets the fix through.
        let notSeen = try position(of: "learner.noteLineNotSeenOnScreen(buffer: buffer)")
        let fallback = try position(of: "return !buffer.mayPromptForSecret")
        XCTAssertLessThan(notSeen, fallback)
        // The timer that looks for secure input, which is the only thing that notices it.
        _ = try position(of: "learner.tidy(secureInputOn: IsSecureEventInputEnabled())")

        // Where the character of a key is read: only while it matters, and after the question
        // whether an input method is active.
        let glue = try String(
            contentsOf: root.appendingPathComponent("Sources/WriteRight/WordLearning.swift"),
            encoding: .utf8
        )
        let whileItMatters = try XCTUnwrap(glue.range(of: "if awaitsNextKey {")).lowerBound
        let inputMethod = try XCTUnwrap(glue.range(of: "guard plainLayout() else {")).lowerBound
        let characterRead = try XCTUnwrap(glue.range(of: "event.keyboardGetUnicodeString(")).lowerBound
        XCTAssertLessThan(whileItMatters, inputMethod)
        XCTAssertLessThan(inputMethod, characterRead)
        XCTAssertEqual(glue.components(separatedBy: "keyboardGetUnicodeString").count, 2, "read in one place only")

        // The message is placed by the rule that keeps it off the text field, and stays while
        // typing goes on. The field is asked where it is, not what it holds.
        XCTAssertTrue(glue.contains("near: AccessibilityContext.captureFocusedContext(readsText: false)"))
        XCTAssertTrue(glue.contains("outlastsTyping: true"))
    }

    // MARK: - Un-learning

    /// Fails without: the marker leaving with the word (`AppSettings.personalDictionary` didSet).
    func testRemovingALearnedWordFromTheDictionaryUnlearnsIt() {
        let typist = typist()
        typist.type("we move to nexxt ")
        typist.delete()
        typist.type("today. ")
        XCTAssertNotNil(typist.settings.learnedWords["nexxt"])

        // The minus button in the Dictionary tab.
        typist.settings.removePersonalWord("nexxt")
        XCTAssertNil(typist.settings.learnedWords["nexxt"])
        XCTAssertNil(AppSettings(defaults: defaults).learnedWords["nexxt"])
        XCTAssertFalse(AppSettings(defaults: defaults).personalDictionary.contains("nexxt"))

        typist.wait(200)
        typist.type("Then nexxt ")
        XCTAssertEqual(typist.field, "We move to nexxt today. Then next ", "corrected again")

        // And it can be learned anew, with a new message.
        typist.delete()
        typist.type("x")
        XCTAssertEqual(typist.notices, ["Will not change “nexxt” again", "Will not change “nexxt” again"])
    }
}
