import XCTest
@testable import WriteRightCore

/// The key sequences that the review of the learning tried, each as a test: the ones that taught
/// a real typo, the ones that never taught a word that was put back every time, and the ones that
/// were right already and have to stay right.
///
/// "nexxt" is a word of the person's own that the fixer turns into "next". "wrold" is a real typo
/// with the right fix ("world"). "teh" is on the built-in list of slips.
final class RejectionSequencesTests: XCTestCase {
    private var defaults: MemoryDefaults!

    private func typist(app: String = "com.example.notes") -> Typist {
        defaults = MemoryDefaults()
        return Typist(settings: AppSettings(defaults: defaults), app: app)
    }

    /// Nothing learned, nothing said, nothing kept away, nothing counted, nothing stored.
    private func assertNothing(_ typist: Typist, _ what: String = "", file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(typist.learned, [], what, file: file, line: line)
        XCTAssertEqual(typist.notices, [], what, file: file, line: line)
        XCTAssertEqual(typist.corrector.sessionIgnoredWords, [], what, file: file, line: line)
        XCTAssertEqual(typist.settings.personalDictionary, AppSettings.defaultPersonalDictionary, what, file: file, line: line)
        XCTAssertEqual(typist.learner.memory.countedWordCount, 0, what, file: file, line: line)
    }

    // MARK: - Option-Delete

    /// Option-Delete is the key for "this word away". The key listener puts the typed word back
    /// for it within four seconds of a fix, as it always did; that is not a rejection.
    ///
    /// Fails without: `noteUndo` asking whether the last key was a plain Delete.
    func testOptionDeleteRightAfterAFixTeachesNothing() {
        let typist = typist()
        typist.type("so the wrold ")
        XCTAssertEqual(typist.field, "So the world ")
        typist.delete(option: true)
        XCTAssertEqual(typist.field, "So the wrold ", "the key listener puts the typed word back, as before")
        XCTAssertFalse(typist.learner.awaitsNextKey, "and nothing waits for the next key")
        typist.type("place ")
        XCTAssertEqual(typist.field, "So the wrold place ")
        assertNothing(typist)

        // The same, and then only the mark after the word is changed, twice: fixed both times.
        let marks = self.typist()
        marks.type("so the wrold ")
        marks.delete(option: true)
        marks.delete()
        marks.type(",")
        XCTAssertEqual(marks.field, "So the world,")
        marks.delete(option: true)
        marks.delete()
        marks.type(".")
        XCTAssertEqual(marks.field, "So the world.")
        assertNothing(marks)

        // With plain Delete the same keys do teach the word.
        let plain = self.typist()
        plain.type("so the wrold ")
        plain.delete()
        plain.type("place ")
        XCTAssertEqual(plain.learned, ["wrold"])
    }

    /// Fails without: `noteWordDeletion`, which takes a lesson back when Option-Delete removes
    /// the word that was learned a moment ago.
    func testOptionDeleteOverTheLearnedWordTakesTheLessonBack() {
        let typist = typist()
        typist.type("so the wrold ")
        typist.delete()
        typist.type("is")
        XCTAssertEqual(typist.learned, ["wrold"])
        typist.wait(2)
        typist.delete(2, option: true) // "is", then the word itself
        XCTAssertEqual(typist.field, "So the ")
        XCTAssertEqual(typist.learned, [])
        XCTAssertEqual(typist.notices, ["Will not change “wrold” again", "Will correct “wrold” again"])
        typist.type("world is ")
        XCTAssertEqual(typist.field, "So the world is ")
        XCTAssertEqual(typist.learner.memory.countedWordCount, 0)

        // Only the word that follows is removed: the learned word stays.
        let kept = self.typist()
        kept.type("we move to nexxt ")
        kept.delete()
        kept.type("is")
        kept.delete(option: true)
        kept.type("was here ")
        XCTAssertEqual(kept.field, "We move to nexxt was here ")
        XCTAssertEqual(kept.learned, ["nexxt"])
        XCTAssertEqual(kept.notices.count, 1)

        // Half a minute later the word is the person's own, whatever key removes it.
        let late = self.typist()
        late.type("we move to nexxt ")
        late.delete()
        late.type("is")
        late.wait(31)
        late.delete(2, option: true)
        XCTAssertEqual(late.learned, ["nexxt"])
    }

    // MARK: - Taking a lesson back

    /// The fix deleted at once and the same slip typed again: learned at once. When the word is
    /// deleted again right away, that is taken back like a lesson from Delete and a letter.
    ///
    /// Fails without: `leaveAlone` noting what a clear rejection added (`Confirmation`).
    func testALessonFromTypingTheWordAgainCanBeTakenBack() {
        let typist = typist()
        typist.type("so the wrold ")
        typist.delete(7) // at once: the first puts the slip back, six more delete it
        XCTAssertEqual(typist.field, "So the ")
        typist.type("wrold was ")
        XCTAssertEqual(typist.field, "So the wrold was ")
        XCTAssertEqual(typist.learned, ["wrold"], "learned at once")

        typist.wait(3)
        typist.delete(8) // "was ", the space, and into the word
        XCTAssertEqual(typist.field, "So the wr")
        XCTAssertEqual(typist.learned, [])
        XCTAssertEqual(typist.notices, ["Will not change “wrold” again", "Will correct “wrold” again"])

        // After half a minute it stays.
        let late = self.typist()
        late.type("so the nexxt ")
        late.delete(7)
        late.type("nexxt was ")
        late.wait(31)
        late.delete(8)
        XCTAssertEqual(late.learned, ["nexxt"])
    }

    /// "Left “wrold” as typed" is said so that a typo left this way is seen. Whoever then deletes
    /// the word and types it right has that count taken back; and a word that the second such
    /// time taught is un-learned when it is deleted right away.
    ///
    /// Fails without: `leaveAlone` noting what a smaller rejection added as well.
    func testAWordLeftAsTypedAndThenRepairedCountsForNothing() {
        let typist = typist()
        typist.type("send it to that wrold now ")
        typist.wait(8)
        typist.delete(10)
        typist.type("wrold today ")
        XCTAssertEqual(typist.notices, ["Left “wrold” as typed"])
        XCTAssertEqual(typist.learner.memory.pending["wrold"]?.points, 1)
        XCTAssertNotNil(defaults.object(forKey: "wr.pendingRejections"))

        typist.wait(3)
        typist.delete(11) // "today " and the word
        XCTAssertNil(typist.learner.memory.pending["wrold"], "the count is given back")
        XCTAssertNil(defaults.object(forKey: "wr.pendingRejections"))
        typist.type("world today ")
        XCTAssertEqual(typist.field, "Send it to that world today ")
        XCTAssertEqual(typist.notices, ["Left “wrold” as typed"], "nothing more is said")
        XCTAssertEqual(typist.learned, [])

        // Learned by the second smaller rejection, and deleted right away.
        let second = self.typist()
        second.type("send it to that wrold now ")
        second.wait(8)
        second.delete(10)
        second.type("wrold today ")
        second.type("and this wrold here ")
        second.wait(8)
        second.delete(11)
        second.type("wrold there ")
        XCTAssertEqual(second.learned, ["wrold"])
        second.wait(3)
        second.delete(8) // "there " and into the word
        XCTAssertEqual(second.learned, [])
        XCTAssertEqual(
            second.notices,
            ["Left “wrold” as typed", "Will not change “wrold” again", "Will correct “wrold” again"]
        )
        XCTAssertEqual(second.learner.memory.pending["wrold"]?.points, 1, "the first time still counts")

        // After half a minute it stays as it is.
        let late = self.typist()
        late.type("send it to that wrold now ")
        late.wait(8)
        late.delete(10)
        late.type("wrold today ")
        late.wait(31)
        late.delete(11)
        XCTAssertEqual(late.learner.memory.pending["wrold"]?.points, 1)
    }

    /// Delete pressed to add an ending to the word just typed: the slip comes back, a letter
    /// follows and teaches it. When the letter and the space are deleted and the ending is typed
    /// onto the word, the word was changed, not kept.
    ///
    /// Fails without: `wordEndWatch` (set in `noteDeletion`, read in `noteKey`).
    func testAnEndingAddedToThePutBackWordTakesTheLessonBack() {
        let typist = typist()
        typist.type("around the wrold ")
        XCTAssertEqual(typist.field, "Around the world ")
        typist.delete()
        typist.type("s")
        XCTAssertEqual(typist.learned, ["wrold"])

        typist.delete(2) // the letter and the space
        XCTAssertEqual(typist.learned, ["wrold"], "nothing yet")
        XCTAssertTrue(typist.learner.awaitsNextKey, "the next key is looked at")
        typist.type("s")
        XCTAssertEqual(typist.learned, [])
        XCTAssertEqual(typist.notices, ["Will not change “wrold” again", "Will correct “wrold” again"])
        XCTAssertFalse(typist.learner.awaitsNextKey)

        // And the slip is corrected again.
        typist.type(" and the wrold again ")
        XCTAssertTrue(typist.field.hasSuffix("and the world again "), typist.field)

        // A mark typed there changes nothing: "nexxt," is still the word.
        let mark = self.typist()
        mark.type("we move to nexxt ")
        mark.delete()
        mark.type("s")
        mark.delete(2)
        mark.type(", and on ")
        XCTAssertEqual(mark.field, "We move to nexxt, and on ")
        XCTAssertEqual(mark.learned, ["nexxt"])
        XCTAssertEqual(mark.notices, ["Will not change “nexxt” again"], "never taken back in between")
    }

    /// A limit the documents name: a word repaired after a click is not seen, so the lesson
    /// stays. It shows in the message and in the Dictionary tab, where it can be removed.
    func testALessonStaysWhenTheWordIsRepairedAfterAClick() {
        let typist = typist()
        typist.type("so the wrold ")
        typist.delete()
        typist.type("s")
        XCTAssertEqual(typist.learned, ["wrold"])
        typist.click(caretAfter: "So the w")
        typist.keyDown(keyCode: 117, typed: nil) // forward delete, twice, then the letters in order
        typist.keyDown(keyCode: 117, typed: nil)
        typist.type("or")
        XCTAssertEqual(typist.learned, ["wrold"])
        XCTAssertEqual(typist.notices, ["Will not change “wrold” again"])
    }

    /// The other limit of the same kind: a word repaired by putting its letter back by hand is
    /// not noticed, and is changed again the next time. The Dictionary tab says so.
    func testRepairingAWordByHandIsNotNoticed() {
        let typist = typist()
        for _ in 1...3 {
            let before = typist.field
            typist.type("we move to nexxt ")
            XCTAssertTrue(typist.field.hasSuffix("ove to next "))
            let start = before + (before.isEmpty ? "We" : "we") + " move to "
            typist.click(caretAfter: start + "nex")
            typist.type("x")
            typist.click(caretAfter: start + "nexxt ")
        }
        XCTAssertEqual(typist.learned, [])
        XCTAssertEqual(typist.fixes.filter { $0.hasPrefix("nexxt>") }.count, 3)
        XCTAssertTrue(LearnedWordsList.howToTeach.contains("Repairing a word by hand is not noticed."))
    }

    // MARK: - The same slip typed again in the same place

    /// Deleting back to a word and typing on from it, slip included, is ordinary rewriting. It
    /// counts half, and the first time the person is told that the word was left as typed.
    ///
    /// Fails without: the `leftAsTyped` outcome.
    func testAWordLeftAsTypedIsSaidTheFirstTime() {
        let typist = typist()
        typist.type("send it to that wrold now ")
        typist.wait(8)
        typist.delete(10)
        typist.type("wrold today ")
        XCTAssertEqual(typist.field, "Send it to that wrold today ")
        XCTAssertEqual(typist.notices, ["Left “wrold” as typed"])
        XCTAssertEqual(typist.learned, [])

        typist.type("and this wrold here ")
        XCTAssertEqual(typist.field, "Send it to that wrold today and this world here ")
        typist.wait(8)
        typist.delete(11)
        typist.type("wrold there ")
        XCTAssertEqual(typist.learned, ["wrold"])
        XCTAssertEqual(typist.notices, ["Left “wrold” as typed", "Will not change “wrold” again"])
    }

    /// The other ways of removing a fix and typing the slip again: all are said, none is silent.
    func testTheOtherWaysOfTypingTheSlipAgainAreSaidToo() {
        // Option-Delete back over two words.
        let wordwise = typist()
        wordwise.type("send it to that wrold now ")
        wordwise.wait(8)
        wordwise.delete(2, option: true)
        XCTAssertEqual(wordwise.field, "Send it to that ")
        wordwise.type("wrold today ")
        XCTAssertEqual(wordwise.field, "Send it to that wrold today ")
        XCTAssertEqual(wordwise.notices, ["Left “wrold” as typed"])
        XCTAssertEqual(wordwise.learned, [])

        // The fix selected with the mouse and typed over.
        let mouse = typist()
        mouse.type("send it to that wrold today ")
        mouse.click(caretAfter: "Send it to that ")
        mouse.type("wrold ")
        XCTAssertEqual(mouse.field, "Send it to that wrold ")
        XCTAssertEqual(mouse.notices, ["Left “wrold” as typed"])

        // Command-Z right after the fix, then the slip again.
        let undo = typist()
        undo.type("send it to that wrold ")
        undo.shortcut(fieldAfter: "Send it to that ")
        undo.type("wrold ")
        XCTAssertEqual(undo.field, "Send it to that wrold ")
        XCTAssertEqual(undo.notices, ["Left “wrold” as typed"])
        XCTAssertEqual(undo.learned, [])
    }

    /// Typed on, come back, the fix deleted and the word typed again: half. The other half may
    /// come the next day, and after WriteRight was quit.
    ///
    /// Fails without: `countingTime` of a week, and the halves being stored
    /// (`AppSettings.pendingRejections`, written by `WordLearner`).
    func testAWordPutBackOnceADayIsLearnedOnTheSecondDay() {
        let typist = typist()
        for day in 1...2 {
            typist.type("so we ship nexxt and then ")
            typist.wait(6)
            typist.delete(14)
            typist.type("nexxt and then ")
            XCTAssertTrue(typist.field.hasSuffix("o we ship nexxt and then "), "day \(day)")
            typist.pressReturn(sendsTheMessage: true)
            XCTAssertEqual(typist.learned, day == 1 ? [] : ["nexxt"], "day \(day)")
            typist.wait(25 * 3600)
        }
        XCTAssertEqual(typist.notices, ["Left “nexxt” as typed", "Will not change “nexxt” again"])
        XCTAssertNil(defaults.object(forKey: "wr.pendingRejections"), "a learned word waits for nothing")

        // Across a restart: one half before, one after.
        let before = self.typist()
        before.type("so we ship nexxt and then ")
        before.wait(6)
        before.delete(14)
        before.type("nexxt and then ")
        let stored = defaults.object(forKey: "wr.pendingRejections") as? [String: [String: Any]]
        XCTAssertEqual(stored?.keys.sorted(), ["nexxt"])
        XCTAssertEqual(stored?["nexxt"]?.keys.sorted(), ["points", "since", "weak"], "the word, a count and the day")
        XCTAssertEqual(stored?["nexxt"]?["points"] as? Int, 1)

        let after = Typist(settings: AppSettings(defaults: defaults))
        after.wait(3600) // the clock of a new typist starts where the first one's started
        after.type("so we ship nexxt and then ")
        after.wait(6)
        after.delete(14)
        after.type("nexxt and then ")
        XCTAssertEqual(after.learned, ["nexxt"])
        XCTAssertEqual(after.notices, ["Will not change “nexxt” again"])
        XCTAssertNil(defaults.object(forKey: "wr.pendingRejections"))

        // More than a week apart they are two separate things, and the stored half is dropped.
        let rare = self.typist()
        for _ in 1...2 {
            rare.type("so we ship nexxt and then ")
            rare.wait(6)
            rare.delete(14)
            rare.type("nexxt and then ")
            rare.pressReturn(sendsTheMessage: true)
            rare.wait(RejectionMemory.countingTime + 3600)
            XCTAssertNil(defaults.object(forKey: "wr.pendingRejections"))
        }
        XCTAssertEqual(rare.learned, [])
    }

    /// The first word typed after a click, with older text in front on the same line. Typing it
    /// again in the same place is a word put back, not a line begun again.
    ///
    /// Fails without: `comingBackCounts` looking at the words that stand in front on the line.
    func testTheFirstWordTypedAfterAClickCanBePutBackByTypingItAgain() {
        let typist = typist()
        typist.field = "Some older text stands here, and "
        typist.click(caretAfter: typist.field)
        typist.type("nexxt and on ")
        XCTAssertEqual(typist.field, "Some older text stands here, and next and on ")
        typist.wait(6)
        typist.delete(12)
        typist.type("nexxt and on ")
        XCTAssertEqual(typist.field, "Some older text stands here, and nexxt and on ")
        XCTAssertEqual(typist.notices, ["Left “nexxt” as typed"])

        typist.type("then nexxt too ")
        XCTAssertTrue(typist.field.hasSuffix("then next too "))
        typist.wait(6)
        typist.delete(9)
        typist.type("nexxt too ")
        XCTAssertEqual(typist.learned, ["nexxt"])

        // A line begun again is still fixed again: the older words stand on another line.
        let line = self.typist()
        line.field = "Some older text stands here.\n"
        line.click(caretAfter: line.field)
        line.type("wrold is big ")
        XCTAssertTrue(line.field.hasSuffix("\nWorld is big "))
        line.wait(6)
        line.delete(13)
        line.type("wrold is small ")
        XCTAssertTrue(line.field.hasSuffix("\nWorld is small "))
        assertNothing(line)
    }

    /// A word typed over its fix after a click, as the first or second word of the field, looks
    /// like a new message that begins with the same slip, so it is fixed again. The third time in
    /// the same place it is left, so that nobody goes round in circles.
    ///
    /// Fails without: `timesFixedHere`, carried from one fix in a place to the next.
    func testAWordTypedOverItsFixAtTheStartOfAFieldIsLeftTheThirdTime() {
        // The first word of the field.
        let first = typist()
        first.type("nexxt is ready ")
        XCTAssertEqual(first.field, "Next is ready ")
        first.wait(6)
        first.click(caretAfter: "") // the fix selected: the caret is at the start
        first.type("nexxt ")
        XCTAssertEqual(first.field, "Next ", "the second time it is fixed again")
        assertNothing(first)
        for _ in 1...3 {
            first.wait(6)
            first.click(caretAfter: "")
            first.type("nexxt ")
            XCTAssertEqual(first.field, "nexxt ", "left from the third time on")
        }
        XCTAssertEqual(first.notices, ["Left “nexxt” as typed"], "said once, counted once")
        XCTAssertEqual(first.learned, [])

        // On another occasion the same happens, and the word is learned.
        first.wait(RejectionMemory.lifetime + 1)
        first.click(caretAfter: "")
        for _ in 1...3 {
            first.type("nexxt ")
            first.wait(6)
            first.click(caretAfter: "")
        }
        XCTAssertEqual(first.learned, ["nexxt"])

        // The second word.
        let second = typist()
        second.type("the nexxt is ready ")
        XCTAssertEqual(second.field, "The next is ready ")
        second.click(caretAfter: "The ")
        second.type("nexxt ")
        XCTAssertEqual(second.field, "The next ")
        second.click(caretAfter: "The ")
        second.type("nexxt ")
        XCTAssertEqual(second.field, "The nexxt ")
        XCTAssertEqual(second.notices, ["Left “nexxt” as typed"])

        // From the third word on it is left the first time, as before.
        let third = typist()
        third.type("so the nexxt is ready ")
        third.click(caretAfter: "So the ")
        third.type("nexxt ")
        XCTAssertEqual(third.field, "So the nexxt ")
        XCTAssertEqual(third.notices, ["Left “nexxt” as typed"])
    }

    /// What the rule above costs, and what it does not: messages that begin with the same words
    /// are fixed every time when the words in front were typed too, and when Return sent them.
    /// Only a slip that is the very first thing typed, three times in three minutes, in messages
    /// sent with a click, is left the third time, and the person is told.
    func testMessagesThatBeginAlikeAreStillFixed() {
        let words = typist()
        for _ in 1...5 {
            words.type("my wrold ")
            XCTAssertEqual(words.field, "My world ")
            words.click(caretAfter: "") // sent with a click, and the empty field clicked
            words.wait(5)
        }
        assertNothing(words, "the slip is the second word, and the first was typed too")

        let sentWithReturn = typist()
        for _ in 1...5 {
            sentWithReturn.type("wrold is here ")
            XCTAssertEqual(sentWithReturn.field, "World is here ")
            sentWithReturn.pressReturn(sendsTheMessage: true)
            sentWithReturn.wait(5)
        }
        assertNothing(sentWithReturn, "Return forgets the place")

        let clicked = typist()
        for round in 1...3 {
            clicked.type("wrold is here ")
            XCTAssertEqual(clicked.field, round < 3 ? "World is here " : "wrold is here ", "round \(round)")
            clicked.click(caretAfter: "")
            clicked.wait(5)
        }
        XCTAssertEqual(clicked.notices, ["Left “wrold” as typed"])
        XCTAssertEqual(clicked.learned, [])
    }

    // MARK: - Return

    /// Command-Return sends a message in many apps. It counts like Return, and like Return it
    /// forgets the places of that message.
    ///
    /// Fails without: `Key.classify` looking at the key code before the Command key.
    func testCommandReturnCountsLikeReturn() {
        let typist = typist()
        typist.type("we stay on nexxt and wait ")
        typist.delete(14)
        typist.type("nexxt and wait ")
        XCTAssertEqual(typist.notices, ["Left “nexxt” as typed"])
        typist.pressReturn(sendsTheMessage: true, command: true)
        typist.type("we move to nexxt.")
        XCTAssertEqual(typist.field, "We move to next.")
        typist.delete()
        typist.pressReturn(sendsTheMessage: true, command: true)
        XCTAssertEqual(typist.learned, ["nexxt"], "Delete, then Command-Return: the second half")

        // The same real slip in three messages sent with Command-Return is fixed every time,
        // also as the first word.
        let slip = self.typist()
        for _ in 1...3 {
            slip.type("wrold is here ")
            XCTAssertEqual(slip.field, "World is here ")
            slip.pressReturn(sendsTheMessage: true, command: true)
            slip.wait(3)
        }
        assertNothing(slip)

        // A message sent with a click on a button: no key is seen, so nothing can count.
        let button = self.typist()
        for _ in 1...4 {
            button.type("we move to nexxt ")
            XCTAssertEqual(button.field, "We move to next ")
            button.delete()
            button.click(caretAfter: "")
            button.wait(10)
        }
        XCTAssertEqual(button.learned, [])
    }

    /// Somebody who only wanted the space or the mark gone before sending presses Delete and
    /// Return too. However often: a real typo is not learned from that.
    ///
    /// Fails without: `weakPoints`.
    func testRemovingTheSpaceBeforeSendingNeverTeachesATypo() {
        let space = typist()
        for message in ["so the wrold ", "and the wrold ", "all the wrold "] {
            space.type(message)
            space.delete(2) // the first puts the slip back, the second takes the space
            space.pressReturn(sendsTheMessage: true)
            space.wait(10)
        }
        XCTAssertEqual(space.learned, [])
        XCTAssertEqual(space.notices, [])
        XCTAssertEqual(space.learner.memory.pending["wrold"]?.points, 1, "it does count, and does not pile up")

        let mark = typist()
        mark.type("so the wrold.")
        mark.delete()
        mark.wait(60)
        mark.pressReturn(sendsTheMessage: true)
        mark.type("and the wrold.")
        mark.delete()
        mark.pressReturn(sendsTheMessage: true)
        XCTAssertEqual(mark.learned, [])
        XCTAssertEqual(mark.notices, [])
    }

    /// The mark after a word changed twice: Delete, Delete, a mark, and the same again. The word
    /// stays as typed there, which is said, and it is not learned from that alone.
    ///
    /// Fails without: the half (not all) that a second put-back in one place is worth.
    func testChangingTheMarkTwiceDoesNotTeachATypo() {
        let typist = typist()
        typist.type("so the wrold ")
        typist.delete(2)
        typist.type(".")
        XCTAssertEqual(typist.field, "So the world.")
        typist.delete(2)
        typist.type("!")
        XCTAssertEqual(typist.field, "So the wrold!")
        XCTAssertEqual(typist.learned, [])
        XCTAssertEqual(typist.notices, ["Left “wrold” as typed"])
        XCTAssertEqual(typist.learner.memory.pending["wrold"]?.points, 1)
    }

    // MARK: - After Delete, the next key

    /// After Delete put a word back, a mark that opens or joins what comes next shows that the
    /// person goes on writing. It keeps the fix away until WriteRight quits, as Delete did before,
    /// and saves nothing. A mark that closes something settles nothing.
    ///
    /// Fails without: `Key.joiningMark` and its branch in `noteKey`.
    func testAfterDeleteAMarkThatOpensOrJoinsKeepsTheFixAwayUntilQuit() {
        for mark in ["(", "-", "/", "@", "["] {
            let typist = typist()
            typist.type("we move to nexxt ")
            typist.delete()
            typist.type(mark + "x and nexxt ")
            XCTAssertEqual(typist.field, "We move to nexxt \(mark)x and nexxt ", mark)
            XCTAssertEqual(typist.corrector.sessionIgnoredWords, ["nexxt"], mark)
            XCTAssertEqual(typist.learned, [], mark)
            XCTAssertEqual(typist.notices, [], mark)
            XCTAssertNil(defaults.object(forKey: "wr.learnedWords"), mark)
            XCTAssertNil(defaults.object(forKey: "wr.pendingRejections"), mark)
        }
        for mark in ["\"", "'", ")", ",", "."] {
            let typist = typist()
            typist.type("we move to nexxt ")
            typist.delete()
            typist.type(mark + " and nexxt ")
            XCTAssertTrue(typist.field.lowercased().hasSuffix(" and next "), mark)
            assertNothing(typist, mark)
        }
        let digit = typist()
        digit.type("we move to nexxt ")
        digit.delete()
        digit.type("2 and nexxt ")
        XCTAssertEqual(digit.learned, ["nexxt"])
    }

    /// With an input method active the keys pressed are not the text. A key pressed then does
    /// not confirm a put-back word.
    ///
    /// Fails without: the key being taken for "other" while an input method is active.
    func testAKeyPressedUnderAnInputMethodConfirmsNothing() {
        let typist = typist()
        typist.type("we move to nexxt ")
        typist.delete()
        XCTAssertTrue(typist.learner.awaitsNextKey)
        typist.plainKeyboardLayout = false
        typist.type("t")
        XCTAssertFalse(typist.learner.awaitsNextKey)
        typist.plainKeyboardLayout = true
        typist.type("oday ")
        assertNothing(typist)
    }

    // MARK: - Dismiss

    /// Dismiss stores a word, never an address, a path, a key or a long run of letters.
    ///
    /// Fails without: `learnableWord` asking for letters only and at most 30 of them.
    func testDismissNeverStoresWhatIsNotAWord() {
        let pairs: [(String, String, String, String)] = [
            ("mail me at pat@exmaple.com today", "mail me at pat@example.com today",
             "so pat@exmaple.com is the one", "so pat@example.com is the one"),
            ("look in /usr/locl/bin first", "look in /usr/local/bin first",
             "then /usr/locl/bin again", "then /usr/local/bin again"),
            ("open exmaple.com/a now", "open example.com/a now",
             "is exmaple.com/a up", "is example.com/a up"),
            ("use key tk-abc123xyz9 for the call", "use key tk-abc123xyz for the call",
             "then try tk-abc123xyz9 once more", "then try tk-abc123xyz once more"),
            ("log in to box01 first", "log in to box first",
             "is box01 up again", "is box up again"),
            ("it is a qwertyuiopasdfghjklzxcvbnmqwertyuiopasdfgh thing", "it is a qwerty thing",
             "one qwertyuiopasdfghjklzxcvbnmqwertyuiopasdfgh more", "one qwerty more"),
        ]
        for (first, firstFixed, second, secondFixed) in pairs {
            defaults = MemoryDefaults()
            let typist = Typist(
                settings: AppSettings(defaults: defaults), knowsWord: WordLearner.macOSDictionaryKnows
            )
            typist.learner.noteDismissal(original: first, corrected: firstFixed, from: "com.example.notes")
            typist.learner.noteDismissal(original: second, corrected: secondFixed, from: "com.example.notes")
            assertNothing(typist, first)
            XCTAssertNil(defaults.object(forKey: "wr.learnedWords"), first)
            XCTAssertNil(defaults.object(forKey: "wr.pendingRejections"), first)
        }

        // A word, also one with a hyphen or an apostrophe inside, still is.
        XCTAssertEqual(RejectionMemory.singleWordChange(original: "we ship nexxt soon", corrected: "we ship next soon"), "nexxt")
        XCTAssertEqual(RejectionMemory.singleWordChange(original: "the pre-nexxt build", corrected: "the pre-next build"), "pre-nexxt")
        XCTAssertEqual(RejectionMemory.singleWordChange(original: "it is nexxt's turn", corrected: "it is next's turn"), "nexxt's")
        XCTAssertEqual(RejectionMemory.longestWord, 30)
    }

    // MARK: - Rules that no test held before

    /// Another word typed in the place of a fix says nothing about the word that was fixed there.
    ///
    /// Fails without: `review` comparing the word itself.
    func testAnotherWordInThePlaceOfAFixCountsForNothing() {
        let typist = typist()
        typist.type("so the wrold ")
        typist.wait(6)
        typist.delete(6)
        typist.type("teh ")
        XCTAssertEqual(typist.field, "So the the ")
        assertNothing(typist)
    }

    /// A sentence deleted and typed again, slip included, and ended with Return.
    ///
    /// Fails without: `!fix.frontDeleted` in `noteLineEnd`.
    func testWordsDeletedAndTypedAgainThenReturnCountForNothing() {
        let typist = typist()
        typist.type("this is one wrold ")
        typist.wait(6)
        typist.delete(10)
        typist.type("one wrold")
        typist.pressReturn(sendsTheMessage: true)
        assertNothing(typist)
    }

    /// A line begun again from its first word and ended with Return, twice.
    ///
    /// Fails without: the "something typed in front" guard in `noteLineEnd`.
    func testALineBegunAgainAndEndedWithReturnCountsForNothing() {
        let typist = typist()
        for _ in 1...2 {
            typist.type("nexxt is big ")
            XCTAssertEqual(typist.field, "Next is big ")
            typist.wait(6)
            typist.delete(12)
            typist.type("nexxt")
            typist.pressReturn(sendsTheMessage: true)
        }
        assertNothing(typist)
    }

    /// A new message that begins like the last one, typed in full and ended with Return right
    /// after the slip. The place is the same by its position in the typed text; the run is not.
    ///
    /// Fails without: `fix.run == run` in `noteLineEnd`.
    func testTheSameOpeningTypedAgainAfterAClickAndEndedWithReturnCountsForNothing() {
        let typist = typist()
        typist.type("so we like wrold ")
        XCTAssertEqual(typist.field, "So we like world ")
        typist.click(caretAfter: "")
        typist.type("so we like wrold")
        typist.pressReturn(sendsTheMessage: true)
        assertNothing(typist)
    }

    /// Delete, the space taken away, Return: half, not all of what a word needs.
    ///
    /// Fails without: the half for that case in `noteLineEnd`.
    func testDeleteThenTheSpaceRemovedThenReturnCountsHalf() {
        let typist = typist()
        typist.type("we move to nexxt ")
        typist.delete(2)
        typist.pressReturn(sendsTheMessage: true)
        XCTAssertEqual(typist.learned, [])
        XCTAssertEqual(typist.learner.memory.pending["nexxt"]?.points, 1)
        XCTAssertEqual(typist.learner.memory.pending["nexxt"]?.weakPoints, 1)
    }

    /// The fix deleted later than the four seconds, but as the first key after it, the word typed
    /// again and the line ended with Return: a clear rejection.
    ///
    /// Fails without: the full weight for a word typed again at once in `noteLineEnd`.
    func testTheWordTypedAgainAtOnceAndEndedWithReturnIsLearnedAtOnce() {
        let typist = typist()
        typist.type("we move to nexxt ")
        typist.wait(6)
        typist.delete(5)
        typist.type("nexxt")
        typist.pressReturn(sendsTheMessage: true)
        XCTAssertEqual(typist.learned, ["nexxt"])
    }

    /// One occasion is one rejection, also when Return ends the line in the same place.
    ///
    /// Fails without: a rejected place being skipped in `noteLineEnd`.
    func testARejectedPlaceIsNotCountedAgainAtReturn() {
        let typist = typist()
        typist.type("it is teh ")
        typist.delete()
        typist.type("x")
        typist.delete(2)
        typist.pressReturn(sendsTheMessage: true)
        XCTAssertEqual(typist.learned, [], "a slip of the built-in list needs two occasions")
        XCTAssertEqual(typist.learner.memory.pending["teh"]?.points, 2)
    }

    /// A lesson that is taken back gives back what it had counted.
    ///
    /// Fails without: `setTally` in `takeBack`.
    func testATakeBackGivesTheCountBack() {
        let typist = typist()
        typist.type("it is teh ")
        typist.delete()
        typist.type("x")
        XCTAssertEqual(typist.learner.memory.pending["teh"]?.points, 2)
        typist.delete(3) // the letter, the space, and into the word
        XCTAssertNil(typist.learner.memory.pending["teh"])
        XCTAssertNil(defaults.object(forKey: "wr.pendingRejections"))

        // One later occasion is then one occasion, and not enough for a slip of the list.
        typist.delete(2)
        typist.type("the one. Say teh ")
        typist.delete()
        typist.type("word ")
        XCTAssertEqual(typist.learned, [])
        XCTAssertEqual(typist.notices, [])
    }

    /// After a take-back the place is open again: the same word typed there once more is a
    /// rejection again.
    ///
    /// Fails without: `takeBack` setting the fix back to "put back and deleted into".
    func testAfterATakeBackTheWordTypedThereAgainIsLearnedAgain() {
        let typist = typist()
        typist.type("we move to nexxt ")
        typist.delete()
        typist.type("t")
        typist.delete(3)
        XCTAssertEqual(typist.learned, [])
        typist.type("t ")
        XCTAssertEqual(typist.field, "We move to nexxt ")
        XCTAssertEqual(typist.learned, ["nexxt"])
        XCTAssertEqual(typist.notices.count, 3)
    }

    /// A space alone, deleted in front of the word, says nothing.
    ///
    /// Fails without: `removesPartOfAWord` in `noteDeletion`.
    func testASpaceDeletedInFrontOfTheWordIsNotASentenceTypedAgain() {
        let typist = typist()
        typist.type("we move to nexxt soon ")
        typist.delete(11) // "next soon " and the space in front
        XCTAssertEqual(typist.field, "We move to")
        typist.type(" nexxt soon ")
        XCTAssertEqual(typist.field, "We move to nexxt soon ")
        XCTAssertEqual(typist.notices, ["Left “nexxt” as typed"])
    }

    // MARK: - Checked in the review and found right

    func testTheReportedCaseInItsMainVariants() {
        // Delete, then typing on.
        var t = typist()
        t.type("we move to nexxt ")
        XCTAssertEqual(t.field, "We move to next ")
        t.delete()
        t.type("today ")
        XCTAssertEqual(t.learned, ["nexxt"])

        // The fix deleted (after the four seconds) and the word typed again.
        t = typist()
        t.type("we move to nexxt ")
        t.wait(6)
        t.delete(5)
        t.type("nexxt today ")
        XCTAssertEqual(t.field, "We move to nexxt today ")
        XCTAssertEqual(t.learned, ["nexxt"])

        // The very first word of a field.
        t = typist()
        t.type("nexxt ")
        XCTAssertEqual(t.field, "Next ")
        t.delete()
        t.type("is ")
        XCTAssertEqual(t.field, "nexxt is ")
        XCTAssertEqual(t.learned, ["nexxt"])

        // With a comma, and at the start of a sentence.
        t = typist()
        t.type("we move to nexxt,")
        t.delete()
        t.type(" then ")
        XCTAssertEqual(t.learned, ["nexxt"])
        t = typist()
        t.type("it works. nexxt ")
        XCTAssertEqual(t.field, "It works. Next ")
        t.delete()
        t.type("is here. nexxt is ")
        XCTAssertEqual(t.field, "It works. nexxt is here. nexxt is ")
        XCTAssertEqual(t.learned, ["nexxt"])

        // Two spaces and a long pause before the next word.
        t = typist()
        t.type("we move to nexxt ")
        t.delete()
        t.type("  ")
        t.wait(100)
        t.type("x")
        XCTAssertEqual(t.learned, ["nexxt"])

        // With a capital letter it is never changed in the first place.
        t = typist()
        t.type("we move to Nexxt and NEXXT ")
        XCTAssertEqual(t.field, "We move to Nexxt and NEXXT ")
        XCTAssertEqual(t.fixes, ["we>We"])

        // A terminal that can be read.
        t = typist(app: "com.apple.Terminal")
        t.type("please move to nexxt ")
        t.delete()
        t.type("today ")
        XCTAssertEqual(t.learned, ["nexxt"])

        // In a terminal, coming back later twice within the hour.
        t = typist(app: "com.apple.Terminal")
        t.type("please move to nexxt and wait ")
        t.wait(6)
        t.delete(14)
        t.type("nexxt and wait ")
        t.pressReturn()
        t.wait(600)
        t.type("so is nexxt ready now ")
        t.wait(6)
        t.delete(15)
        t.type("nexxt ready now ")
        XCTAssertEqual(t.learned, ["nexxt"])
    }

    func testSequencesThatTeachNothing() {
        var t = typist()
        t.type("so the wrold ")
        t.delete()
        t.wait(181)
        t.type("now ")
        assertNothing(t, "Delete, three minutes, a letter")

        t = typist()
        t.type("so the wrold ")
        t.delete(2, option: true)
        t.type("place ")
        assertNothing(t, "Option-Delete twice")

        t = typist()
        t.type("so the wrold ")
        t.delete()
        t.arrow()
        t.type("x")
        assertNothing(t, "Delete, an arrow key, a letter")

        t = typist()
        t.type("so the wrold ")
        t.delete()
        t.click(caretAfter: "So the wrold ")
        t.type("now ")
        assertNothing(t, "Delete, a click, typing")

        t = typist()
        t.type("so the wrold ")
        t.delete()
        t.tab()
        t.type("now ")
        assertNothing(t, "Delete, Tab, typing")

        t = typist()
        t.type("so the wrold ")
        t.delete()
        t.escape()
        t.type("now ")
        assertNothing(t, "Delete, Escape, typing")

        t = typist()
        t.type("so the wrold ")
        t.delete()
        t.shortcut(keyCode: 9, fieldAfter: "So the wrold pasted ")
        t.type("now ")
        assertNothing(t, "Delete, a paste, typing")

        t = typist()
        t.type("so the wrold ")
        t.delete()
        t.switchApp(to: "com.example.mail")
        t.type("now ")
        assertNothing(t, "Delete, another app, typing")

        t = typist()
        for _ in 1...3 {
            t.type("the new wrold is here ")
            XCTAssertEqual(t.field, "The new world is here ")
            t.pressReturn(sendsTheMessage: true)
            t.wait(3)
        }
        assertNothing(t, "the same slip in three messages sent with Return")

        t = typist()
        t.type("the new wrold ")
        t.click(caretAfter: "")
        t.type("the new wrold ")
        XCTAssertEqual(t.field, "The new world ")
        assertNothing(t, "two fields of one app")

        t = typist()
        t.type("the new wrold ")
        t.switchApp(to: "com.example.mail", field: "The new ")
        t.type("wrold ")
        XCTAssertEqual(t.field, "The new world ")
        assertNothing(t, "two apps, even with the same words in front")

        t = typist()
        t.type("so the wrold is big ")
        t.delete(40) // held down
        t.type("so the wrold is big ")
        XCTAssertEqual(t.field, "So the world is big ")
        assertNothing(t, "the whole line deleted and typed again")

        t = typist()
        t.type("so the wrold ")
        t.delete(40) // at once: the first one puts the slip back
        t.type("so the wrold ")
        XCTAssertEqual(t.field, "So the world ")
        assertNothing(t, "the whole line deleted at once and typed again")

        t = typist()
        t.type("so the wrold ")
        t.delete(7)
        t.type("world ")
        assertNothing(t, "the fix deleted at once, the word typed right")

        t = typist()
        t.type("TEH WROLD IS ")
        t.delete()
        t.type("x ")
        XCTAssertEqual(t.learned, [])
        XCTAssertEqual(t.notices, [])
    }

    /// What learning writes: the word in the dictionary, its marker, and nothing of the text
    /// around it. What the memory keeps: no text in front.
    func testWhatIsWrittenAndWhatIsKept() throws {
        let typist = typist()
        typist.type("we move to nexxt ")
        typist.delete()
        typist.type("today and some more follows here ")

        let stored = try XCTUnwrap(defaults.object(forKey: "wr.learnedWords") as? [String: [String: Any]])
        XCTAssertEqual(Array(stored.keys), ["nexxt"])
        XCTAssertEqual(stored["nexxt"]?.keys.sorted(), ["at", "how"])
        XCTAssertEqual((defaults.object(forKey: "wr.personalDictionary") as? [String])?.contains("nexxt"), true)
        XCTAssertNil(defaults.object(forKey: "wr.pendingRejections"))

        let memory = String(reflecting: typist.learner.memory)
        XCTAssertTrue(memory.contains("nexxt"))
        for piece in ["move", "today", "follows", "We "] {
            XCTAssertFalse(memory.contains(piece), piece)
        }
    }
}
