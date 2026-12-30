import XCTest
@testable import WriteRightCore

/// The short memory of instant fixes, on its own: what it keeps, for how long, and the parts of its
/// rules that need no typing. The clock is the `now` each call is given. How it behaves while
/// somebody types is in `WordLearningTests`.
final class RejectionMemoryTests: XCTestCase {
    private let app = "com.example.notes"
    private let start = Date(timeIntervalSinceReferenceDate: 820_000_000)

    /// The keystroke buffer of somebody who has typed `text` without a break.
    private func buffer(holding text: String, app: String = "com.example.notes") -> KeystrokeBuffer {
        var buffer = KeystrokeBuffer(appBundleId: app)
        buffer.append(text)
        return buffer
    }

    /// The buffer after a click: it was reset, and only `text` has been typed since.
    private func clicked(thenTyped text: String, app: String = "com.example.notes") -> KeystrokeBuffer {
        var buffer = KeystrokeBuffer(appBundleId: app)
        buffer.reset(appBundleId: app)
        buffer.append(text)
        return buffer
    }

    // MARK: - Bounded, forgetful, empty on secure input

    /// Fails without: the `capacity` cut in `review`.
    func testAtMostTwentyFixesAreRemembered() {
        var memory = RejectionMemory()
        for number in 1...25 {
            let text = "sentence number \(number) ends with bnext"
            XCTAssertTrue(memory.review(
                original: "bnext", replacement: "next", text: text, buffer: buffer(holding: text), now: start
            ).fixAllowed)
        }
        XCTAssertEqual(memory.fixCount, RejectionMemory.capacity)
        XCTAssertEqual(RejectionMemory.capacity, 20)

        // The oldest five are gone: the word typed again in the first place is fixed like any other.
        let first = "sentence number 1 ends with bnext"
        XCTAssertTrue(memory.review(
            original: "bnext", replacement: "next", text: first, buffer: clicked(thenTyped: "bnext"), now: start
        ).fixAllowed)
        // The newest is still known: typed again there after a click, it is left alone.
        let newest = "sentence number 25 ends with bnext"
        XCTAssertFalse(memory.review(
            original: "bnext", replacement: "next", text: newest, buffer: clicked(thenTyped: "bnext"), now: start
        ).fixAllowed)
    }

    /// Fails without: `forgetOld`, which every call runs first.
    func testAFixIsForgottenAfterThreeMinutes() {
        var memory = RejectionMemory()
        let text = "we move to bnext"
        _ = memory.review(original: "bnext", replacement: "next", text: text, buffer: buffer(holding: text), now: start)
        XCTAssertEqual(memory.fixCount, 1)

        memory.forgetOld(now: start.addingTimeInterval(RejectionMemory.lifetime - 1))
        XCTAssertEqual(memory.fixCount, 1)
        memory.forgetOld(now: start.addingTimeInterval(RejectionMemory.lifetime + 1))
        XCTAssertEqual(memory.fixCount, 0)
        XCTAssertEqual(RejectionMemory.lifetime, 180)

        // The same through `review`: after the time, the place is not known any more.
        var second = RejectionMemory()
        _ = second.review(original: "bnext", replacement: "next", text: text, buffer: buffer(holding: text), now: start)
        XCTAssertTrue(second.review(
            original: "bnext", replacement: "next", text: text, buffer: clicked(thenTyped: "bnext"),
            now: start.addingTimeInterval(RejectionMemory.lifetime + 1)
        ).fixAllowed)
    }

    /// Fails without: `forgetRecent` emptying the fixes and the word that waits for its next key.
    func testSecureInputEmptiesTheMemory() {
        var memory = RejectionMemory()
        var typed = buffer(holding: "we move to bnext")
        _ = memory.review(original: "bnext", replacement: "next", text: typed.text, buffer: typed, now: start)
        typed.replaceTrailingWord(oldLength: 5, with: "next", delimiter: " ")
        XCTAssertNil(memory.noteKey(.backspace, buffer: typed, now: start))
        memory.noteUndo(original: "bnext", replacement: "next", buffer: typed, now: start)
        XCTAssertTrue(memory.awaitsNextKey)
        XCTAssertEqual(memory.fixCount, 1)

        memory.forgetRecent()
        XCTAssertEqual(memory.fixCount, 0)
        XCTAssertFalse(memory.awaitsNextKey)
        // The letter that would have confirmed the rejection now teaches nothing.
        typed.replaceTrailingWord(oldLength: 5, with: "bnext", delimiter: " ")
        XCTAssertNil(memory.noteKey(.wordCharacter, buffer: typed, now: start))
    }

    /// Fails without: `mayBeLearned` being looked at in `count`. A word that may have been typed
    /// at a hidden prompt is kept away until the app quits when its fix is rejected, and never
    /// handed out as a word to save.
    func testAWordThatMayNotBeLearnedIsOnlyKeptAwayUntilQuit() {
        var memory = RejectionMemory()
        var typed = buffer(holding: "we move to bnext", app: "com.example.terminal")
        XCTAssertTrue(memory.review(
            original: "bnext", replacement: "next", text: typed.text, buffer: typed, mayBeLearned: false, now: start
        ).fixAllowed)
        typed.replaceTrailingWord(oldLength: 5, with: "next", delimiter: " ")
        XCTAssertNil(memory.noteKey(.backspace, buffer: typed, now: start))
        memory.noteUndo(original: "bnext", replacement: "next", buffer: typed, now: start)
        typed.replaceTrailingWord(oldLength: 5, with: "bnext", delimiter: " ")
        XCTAssertEqual(memory.noteKey(.wordCharacter, buffer: typed, now: start), .ignoreUntilQuit("bnext"))
        XCTAssertEqual(memory.countedWordCount, 0)
    }

    // MARK: - The same place, after a click

    /// Fails without: the branch of `review` for a buffer that was reset (a click, an arrow key),
    /// which goes by the text in front as it was read from the field, and counts half.
    func testAfterAClickTheTextInFrontTellsThePlaceAndItCountsHalf() {
        var memory = RejectionMemory()
        let text = "we move to bnext"
        XCTAssertTrue(memory.review(
            original: "bnext", replacement: "next", text: text, buffer: buffer(holding: text), now: start
        ).fixAllowed)

        // A click, the fix selected, the word typed over it.
        let again = memory.review(
            original: "bnext", replacement: "next", text: text, buffer: clicked(thenTyped: "bnext"),
            now: start.addingTimeInterval(10)
        )
        XCTAssertFalse(again.fixAllowed, "left alone in this place")
        XCTAssertEqual(again.outcome, .leftAsTyped("bnext"), "once after a click is half of what a word needs, and it is said")

        // Asked about the same place again: still left alone, and not counted a second time.
        let third = memory.review(
            original: "bnext", replacement: "next", text: text, buffer: clicked(thenTyped: "bnext"),
            now: start.addingTimeInterval(20)
        )
        XCTAssertEqual(third, RejectionMemory.Review(fixAllowed: false, outcome: nil))

        // On another occasion the same happens: now the word is learned.
        let other = "and later on bnext"
        XCTAssertTrue(memory.review(
            original: "bnext", replacement: "next", text: other, buffer: buffer(holding: other),
            now: start.addingTimeInterval(30)
        ).fixAllowed)
        XCTAssertEqual(
            memory.review(
                original: "bnext", replacement: "next", text: other, buffer: clicked(thenTyped: "bnext"),
                now: start.addingTimeInterval(40)
            ),
            RejectionMemory.Review(fixAllowed: false, outcome: .learn("bnext"))
        )
    }

    /// Fails without: `place`, the fingerprint of the text in front, being compared in `review`.
    /// The same slip after other words is another place and is fixed.
    func testAfterAClickOtherWordsInFrontAreAnotherPlace() {
        var memory = RejectionMemory()
        let text = "we move to bnext"
        _ = memory.review(original: "bnext", replacement: "next", text: text, buffer: buffer(holding: text), now: start)
        XCTAssertTrue(memory.review(
            original: "bnext", replacement: "next", text: "and then on bnext",
            buffer: clicked(thenTyped: "bnext"), now: start
        ).fixAllowed)
        // Spaces and line breaks in front make no other place of it.
        XCTAssertFalse(memory.review(
            original: "bnext", replacement: "next", text: "we move\n  to  bnext",
            buffer: clicked(thenTyped: "bnext"), now: start
        ).fixAllowed)
    }

    /// Fails without: `noteKey` dropping the fixes of the app at Return. What is typed after a
    /// sent message or on a new line stands somewhere else.
    func testReturnForgetsTheFixesOfThatApp() {
        var memory = RejectionMemory()
        let notes = buffer(holding: "we move to bnext")
        _ = memory.review(original: "bnext", replacement: "next", text: notes.text, buffer: notes, now: start)
        let mail = buffer(holding: "and then on bnext", app: "com.example.mail")
        _ = memory.review(original: "bnext", replacement: "next", text: mail.text, buffer: mail, now: start)
        XCTAssertEqual(memory.fixCount, 2)

        XCTAssertNil(memory.noteKey(.lineEnd, buffer: notes, now: start))
        XCTAssertEqual(memory.fixCount, 1, "the other app keeps its own")
    }

    /// Fails without: `wordsNeededInFrontAfterAClick`. With one word or none in front, the start
    /// of two messages looks the same, and a slip at the start of both must be fixed in both.
    func testAfterAClickTheSamePlaceNeedsTwoWordsInFront() {
        for text in ["bnext", "to bnext", "( to bnext"] {
            var memory = RejectionMemory()
            _ = memory.review(original: "bnext", replacement: "next", text: text, buffer: buffer(holding: text), now: start)
            XCTAssertTrue(
                memory.review(
                    original: "bnext", replacement: "next", text: text, buffer: clicked(thenTyped: "bnext"), now: start
                ).fixAllowed,
                text
            )
        }
    }

    /// Fails without: the `isTerminalApp` guard in `review`. A terminal's text is never read to
    /// find a place; only an unbroken line of typing counts there.
    func testInATerminalNothingCountsAfterAClick() {
        let text = "we move to bnext"
        var inTerminal = RejectionMemory()
        let terminal = "com.apple.Terminal"
        _ = inTerminal.review(
            original: "bnext", replacement: "next", text: text, buffer: buffer(holding: text, app: terminal), now: start
        )
        XCTAssertTrue(inTerminal.review(
            original: "bnext", replacement: "next", text: text, buffer: clicked(thenTyped: "bnext", app: terminal), now: start
        ).fixAllowed)

        // In a text field the same is the word put back.
        var inField = RejectionMemory()
        _ = inField.review(original: "bnext", replacement: "next", text: text, buffer: buffer(holding: text), now: start)
        XCTAssertFalse(inField.review(
            original: "bnext", replacement: "next", text: text, buffer: clicked(thenTyped: "bnext"), now: start
        ).fixAllowed)
    }

    /// Fails without: `onlyTheWordWasTyped`. A new message that begins like the one before, slip
    /// included, has the same text in front; but there the words in front were typed just now.
    func testTheSameOpeningTypedAgainIsANewMessage() {
        let text = "so we move to bnext"
        var memory = RejectionMemory()
        _ = memory.review(original: "bnext", replacement: "next", text: text, buffer: buffer(holding: text), now: start)
        XCTAssertEqual(
            memory.review(original: "bnext", replacement: "next", text: text, buffer: clicked(thenTyped: text), now: start),
            RejectionMemory.Review(fixAllowed: true, outcome: nil)
        )
        // The caret set into the word and its end typed again is still the word put back.
        var midWord = RejectionMemory()
        _ = midWord.review(original: "bnext", replacement: "next", text: text, buffer: buffer(holding: text), now: start)
        XCTAssertFalse(midWord.review(
            original: "bnext", replacement: "next", text: text, buffer: clicked(thenTyped: "ext"), now: start
        ).fixAllowed)
    }

    /// Fails without: the `fix.app == app` test in `review`.
    func testAnotherAppIsAnotherPlace() {
        var memory = RejectionMemory()
        let text = "we move to bnext"
        _ = memory.review(original: "bnext", replacement: "next", text: text, buffer: buffer(holding: text), now: start)
        XCTAssertTrue(memory.review(
            original: "bnext", replacement: "next", text: text,
            buffer: clicked(thenTyped: "bnext", app: "com.example.mail"), now: start
        ).fixAllowed)
    }

    /// The same text in two apps, and in each its own fix of the same word: another word in the
    /// first, only a capital in the second, later. Put back in the first app, it is the fix made
    /// there that counts, and nothing was put back in the second.
    ///
    /// Fails without: the comparison of the app in `reviewWordPutBack`.
    func testAWordPutBackIsComparedWithTheFixOfItsOwnApp() {
        var memory = RejectionMemory()
        let text = "we saw it. shont"
        _ = memory.review(original: "shont", replacement: "Short", text: text, buffer: buffer(holding: text), now: start)
        let mail = "com.example.mail"
        _ = memory.review(
            original: "shont", replacement: "Shont", text: text, buffer: buffer(holding: text, app: mail), now: start
        )

        XCTAssertNil(memory.reviewWordPutBack(in: text, buffer: clicked(thenTyped: "shont", app: mail), now: start))
        XCTAssertNil(memory.reviewWordPutBack(in: text, buffer: clicked(thenTyped: "shont", app: "com.example.chat"), now: start))
        XCTAssertEqual(
            memory.reviewWordPutBack(in: text, buffer: clicked(thenTyped: "shont"), now: start),
            RejectionMemory.Review(fixAllowed: false, outcome: .leftAsTyped("shont"))
        )
    }

    // MARK: - Dismiss

    /// Fails without: `singleWordChange`, which lets only one word replaced by one other word through.
    func testOnlyASuggestionThatReplacesOneWordCounts() {
        XCTAssertEqual(RejectionMemory.singleWordChange(original: "we ship bnext soon", corrected: "we ship next soon"), "bnext")
        XCTAssertEqual(RejectionMemory.singleWordChange(original: "is it bnext?", corrected: "is it next?"), "bnext")
        XCTAssertEqual(RejectionMemory.singleWordChange(original: "the Orbix build", corrected: "the Orbit build"), "orbix")

        // Two words changed.
        XCTAssertNil(RejectionMemory.singleWordChange(original: "we ship bnext sooon", corrected: "we ship next soon"))
        XCTAssertNil(RejectionMemory.singleWordChange(original: "bnext sooon", corrected: "next soon"))
        // A word added, a word removed, one word made into two.
        XCTAssertNil(RejectionMemory.singleWordChange(original: "we going home", corrected: "we are going home"))
        XCTAssertNil(RejectionMemory.singleWordChange(original: "we are are going", corrected: "we are going"))
        XCTAssertNil(RejectionMemory.singleWordChange(original: "see you alot", corrected: "see you a lot"))
        // Capital letters or punctuation only.
        XCTAssertNil(RejectionMemory.singleWordChange(original: "hello there", corrected: "Hello there"))
        XCTAssertNil(RejectionMemory.singleWordChange(original: "we are done", corrected: "we are done."))
        // A single letter.
        XCTAssertNil(RejectionMemory.singleWordChange(original: "so i went", corrected: "so we went"))
        // Nothing changed.
        XCTAssertNil(RejectionMemory.singleWordChange(original: "all fine", corrected: "all fine"))
    }

    /// Fails without: the count of halves in `noteDismissal` (one for each sentence), the
    /// `isKnownWord` guard, and `forgetRecent` leaving the counts alone.
    func testTheSecondDismissalLearnsTheWord() {
        var memory = RejectionMemory()
        let known: (String) -> Bool = { ["setting", "their"].contains($0) }

        XCTAssertNil(memory.noteDismissal(original: "we ship bnext soon", corrected: "we ship next soon", isKnownWord: known))
        // The same sentence dismissed again says nothing new.
        XCTAssertNil(memory.noteDismissal(original: "we ship bnext soon", corrected: "we ship next soon", isKnownWord: known))
        XCTAssertEqual(memory.countedWordCount, 1)
        // A password field in between does not wipe the count.
        memory.forgetRecent()
        XCTAssertEqual(
            memory.noteDismissal(original: "is bnext ready?", corrected: "is next ready?", isKnownWord: known),
            .learn("bnext")
        )
        XCTAssertEqual(memory.countedWordCount, 0, "a learned word is not counted any further")

        // An ordinary word is never learned this way, however often its suggestion is dismissed.
        for sentence in ["change my setting", "open the setting", "one more setting"] {
            XCTAssertNil(memory.noteDismissal(original: sentence, corrected: sentence + "s", isKnownWord: known))
        }
        XCTAssertEqual(memory.countedWordCount, 0)
    }

    /// WriteRight runs for weeks. Two half rejections that lie weeks apart are not one decision;
    /// a word that is used once a day must still be learnable.
    ///
    /// Fails without: `forgetOld` dropping the counts that are older than `countingTime`.
    func testAHalfRejectionWaitsAWeekForTheSecond() {
        let never: (String) -> Bool = { _ in false }
        var memory = RejectionMemory()
        XCTAssertNil(memory.noteDismissal(
            original: "we ship bnext soon", corrected: "we ship next soon", isKnownWord: never, now: start
        ))
        XCTAssertEqual(memory.countedWordCount, 1)
        // A week and an hour later the first one no longer counts ...
        let later = start.addingTimeInterval(RejectionMemory.countingTime + 3600)
        XCTAssertNil(memory.noteDismissal(
            original: "is bnext ready?", corrected: "is next ready?", isKnownWord: never, now: later
        ))
        XCTAssertEqual(memory.countedWordCount, 1)
        // ... and an hour after that, the second one does.
        XCTAssertEqual(
            memory.noteDismissal(
                original: "so bnext it is", corrected: "so next it is", isKnownWord: never,
                now: later.addingTimeInterval(3600)
            ),
            .learn("bnext")
        )
        XCTAssertEqual(RejectionMemory.countingTime, 7 * 86_400)

        // Within the week it does: two halves that lie 25 hours apart teach the word.
        var daily = RejectionMemory()
        XCTAssertNil(daily.noteDismissal(
            original: "we ship bnext soon", corrected: "we ship next soon", isKnownWord: never, now: start
        ))
        XCTAssertEqual(
            daily.noteDismissal(
                original: "is bnext ready?", corrected: "is next ready?", isKnownWord: never,
                now: start.addingTimeInterval(25 * 3600)
            ),
            .learn("bnext")
        )
    }

    /// Fails without: `rejectionNeeded` asking twice as much for a word of the built-in list.
    func testASlipFromTheBuiltInListNeedsFourDismissals() {
        var memory = RejectionMemory()
        let never: (String) -> Bool = { _ in false }
        var outcomes: [RejectionMemory.Outcome?] = []
        for number in 1...4 {
            outcomes.append(memory.noteDismissal(
                original: "sentence \(number) has teh in it",
                corrected: "sentence \(number) has the in it",
                isKnownWord: never
            ))
        }
        XCTAssertEqual(outcomes, [nil, nil, nil, .learn("teh")])
    }

    /// Fails without: the `countedWordsCapacity` cut in `add`.
    func testRejectionsAreCountedForAtMostSixtyFourWords() {
        var memory = RejectionMemory()
        let letters = Array("abcdefghij")
        for number in 1...80 {
            // Eighty made-up words: "zqabx", "zqacx" ...
            let word = "zq" + String(String(number).compactMap { $0.wholeNumberValue.map { letters[$0] } }) + "x"
            _ = memory.noteDismissal(
                original: "we use \(word) here",
                corrected: "we use something here",
                isKnownWord: { _ in false }
            )
        }
        XCTAssertEqual(memory.countedWordCount, RejectionMemory.countedWordsCapacity)
    }

    // MARK: - What is never learned

    /// Fails without: the rules in `learnableWord`.
    func testChangesThatAreNeverLearned() {
        func word(_ original: String, _ replacement: String) -> String? {
            RejectionMemory.learnableWord(original: original, replacement: replacement, fromAnInstantFix: true)
        }
        XCTAssertEqual(word("bnext", "next"), "bnext")
        XCTAssertEqual(word("bnext", "Next"), "bnext", "a fix that also starts a sentence")
        XCTAssertEqual(word("Teh", "The"), "teh")
        XCTAssertEqual(word("devbox", "dev box"), "devbox", "a word of one's own that was split in two")
        XCTAssertNil(
            RejectionMemory.learnableWord(original: "devbox", replacement: "dev box", fromAnInstantFix: false),
            "a suggestion that makes two words of one is more than a word replaced"
        )
        // A single letter.
        XCTAssertNil(word("i", "I"))
        XCTAssertNil(word("x", "c"))
        // Capital letters only.
        XCTAssertNil(word("hello", "Hello"))
        XCTAssertNil(word("france", "France"))
        XCTAssertNil(word("tHIS", "This"))
        // The Caps Lock repair, also where it fixes a slip on the way.
        XCTAssertNil(word("WHA", "What"))
        XCTAssertNil(word("ARE YOU", "Are you"))
        // A pair of words.
        XCTAssertNil(word("o tpackge", "to package"))
        // Not a word.
        XCTAssertNil(word("12", "13"))
    }

    // MARK: - Keys

    /// Fails without: `Key.classify`. Which key follows a put-back word decides whether it is learned.
    func testWhichKeyIsWhich() {
        func key(_ code: Int64, _ typed: String?, command: Bool = false, control: Bool = false, option: Bool = false)
            -> RejectionMemory.Key
        {
            .classify(keyCode: code, command: command, control: control, option: option, typed: typed)
        }
        XCTAssertEqual(key(51, "\u{7F}"), .backspace)
        XCTAssertEqual(key(51, "\u{7F}", option: true), .wordDelete, "deletes a whole word")
        XCTAssertEqual(key(51, "\u{7F}", command: true), .other)
        XCTAssertEqual(key(36, "\r"), .lineEnd)
        XCTAssertEqual(key(76, "\u{3}"), .lineEnd)
        // Command-Return and Control-Return send a message in many apps.
        XCTAssertEqual(key(36, "\r", command: true), .lineEnd)
        XCTAssertEqual(key(36, "\r", control: true), .lineEnd)
        XCTAssertEqual(key(76, "\u{3}", command: true), .lineEnd)
        XCTAssertEqual(key(49, " "), .space)
        XCTAssertEqual(key(0, "a"), .wordCharacter)
        XCTAssertEqual(key(0, "A"), .wordCharacter)
        XCTAssertEqual(key(18, "1"), .wordCharacter)
        XCTAssertEqual(key(0, "é"), .wordCharacter)
        // Marks that end a word or close something settle nothing ...
        for mark in [".", ",", "?", "!", ";", ":", ")", "]", "}", "\"", "'", "\u{2019}", "\u{201D}"] {
            XCTAssertEqual(key(47, mark), .other, mark)
        }
        // ... and marks that open or join what comes next are told apart from them.
        for mark in ["(", "[", "{", "-", "/", "@", "#", "&", "+", "=", "\u{2014}"] {
            XCTAssertEqual(key(47, mark), .joiningMark, mark)
        }
        XCTAssertEqual(key(0, "a", command: true), .other, "a shortcut")
        XCTAssertEqual(key(0, "a", control: true), .other)
        XCTAssertEqual(key(123, "\u{F702}"), .other, "an arrow key")
        XCTAssertEqual(key(48, "\t"), .other)
        XCTAssertEqual(key(0, nil), .other, "the character was not asked for")
        XCTAssertEqual(key(0, ""), .other)
    }
}
