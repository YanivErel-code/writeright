import Foundation

/// A short memory of the instant fixes WriteRight just made, kept for one purpose: to notice when
/// the person rejects one of them, that is, puts their own word back and goes on writing.
///
/// A rejection is the only thing WriteRight learns a word from, so what counts as one is narrow on
/// purpose. Somebody who types "teh" twenty times a day must get "the" every time; somebody who
/// writes a word of their own must not see it changed a second time.
///
/// What counts:
///
/// 1. **Delete right after a fix**, which puts the typed word back (the key listener does that),
///    followed by a letter or a digit: the person kept the word and went on writing. Only plain
///    Delete counts; Option-Delete asks for the word to go. Delete again, a mark that ends a word
///    or closes something, or a key that moves the caret decides nothing: those are the keys of
///    somebody who only wanted to take a space back. A mark that opens or joins what comes next
///    (a bracket, a dash, a slash) keeps the fix away until WriteRight quits and learns nothing.
///    Return counts half, and that half cannot complete a word by itself.
///    A word that was put back and fixed once more is left alone when it is put back a second
///    time in the same place, and that counts half.
/// 2. **The same word typed again in the same place.** The fix is gone and the word as it was
///    typed stands where it stood, after the same text. It is left alone there. It counts in full
///    when the person began to delete right after the fix. It counts half when they came back to
///    it later or after a click, because deleting a few words and typing them again, slip
///    included, is something people do without meaning anything by it. For the same reason that
///    half is not given to a slip of the built-in list, to a line begun again from its first word,
///    or to a new message that begins like the last one. A word typed alone where it was fixed
///    twice already is left there the third time, and that counts half.
/// 3. **Dismiss** on a suggestion that changes one word and nothing else: half.
///
/// A word is learned at two halves. A word from the built-in list of common slips needs twice as
/// much. A change of capital letters only, a single letter or a pair of words is never learned; a
/// clear rejection of such a change keeps it away until WriteRight quits. A lesson is taken back
/// when the word is removed or changed within `takeBackWindow` (`takeBack`).
///
/// What is kept: the word as typed, what it was changed into, the app, the time, and fingerprints
/// of the text that stood in front. The text in front itself is not kept. The fixes are in memory
/// only: at most `capacity` of them, each for `lifetime` seconds, and none once secure keyboard
/// entry starts (`forgetRecent`). The counts of halves are kept for `countingTime`, for at most
/// `countedWordsCapacity` words; the caller stores them (`pending`), so that a word that is put
/// back once a day is learned although WriteRight was quit in between. Nothing here goes to a log.
///
/// The type reads no clock and no other app: the caller passes the time and the text.
public struct RejectionMemory {

    // MARK: - Limits

    /// How many fixes are remembered at once.
    public static let capacity = 20
    /// How long a fix is remembered, in seconds.
    public static let lifetime: TimeInterval = 180
    /// For how many words rejections are counted at once.
    public static let countedWordsCapacity = 64
    /// How long a rejection that was not enough by itself waits for the next one, in seconds.
    /// A word that is used once a day has to be learnable; two things that happened weeks apart
    /// are not one decision.
    public static let countingTime: TimeInterval = 7 * 24 * 60 * 60
    /// After a clear rejection taught a word: for this long, removing or changing that word takes
    /// the lesson back. It is what somebody does who pressed Delete for another reason.
    public static let takeBackWindow: TimeInterval = 30
    /// After a click, the same place is only recognised with this many words in front of the word.
    public static let wordsNeededInFrontAfterAClick = 2
    /// How often a word is fixed in one place before it is left there when it is typed alone.
    public static let fixesInOnePlace = 2
    /// The longest word that is learned.
    public static let longestWord = 30

    static let fullRejection = 2
    static let halfRejection = 1

    /// How much rejection a word needs before it is learned, in halves.
    static func rejectionNeeded(for word: String) -> Int {
        // Keeping a slip of the built-in list is possible, but it takes two clear rejections on
        // two occasions.
        isKnownSlip(word) ? 2 * fullRejection : fullRejection
    }

    /// True for the slips of the built-in list ("teh"): typos beyond doubt.
    static func isKnownSlip(_ word: String) -> Bool {
        FastTypoCorrector.curatedSlips[word.lowercased()] != nil
    }

    /// Whether a word that came back without Delete, somewhat later, may count at all. Typing a
    /// word again proves little: people delete a few words and type them again with the same slip
    /// in them, and everybody types the first word of a sentence in lower case a second time. So
    /// it counts for a word of one's own only: not for a change that is never learned, and not for
    /// a slip of the built-in list.
    private static func typingItAgainCounts(original: String, replacement: String) -> Bool {
        learnableWord(original: original, replacement: replacement, fromAnInstantFix: true) != nil
            && !isKnownSlip(original)
    }

    // MARK: - What the caller sees

    /// A key press, as far as it matters here.
    public enum Key: Equatable, Sendable {
        /// Delete (Backspace) alone: one character goes.
        case backspace
        /// Option-Delete: the word in front of the caret goes.
        case wordDelete
        case space
        /// A letter or a digit: the next word is being written.
        case wordCharacter
        /// Return or Enter, also with Command or Control (which sends a message in many apps).
        case lineEnd
        /// A mark that opens or joins what is written next: a bracket, a dash, a slash, "@".
        case joiningMark
        /// Everything else: marks that end a word or close something, arrows, shortcuts, Tab, Escape.
        case other

        /// The marks that end a word or close something. Right after Delete they are the keys of
        /// somebody who wanted the space gone.
        static let closingMarks: Set<Character> = [
            ".", ",", "?", "!", ";", ":", ")", "]", "}", "\"", "'", "\u{2019}", "\u{201D}", "\u{2026}",
        ]

        /// - Parameter typed: the character the key produces. It is only needed while a put-back
        ///   word waits for its next key (`awaitsNextKey`); without it a text key counts as `.other`.
        public static func classify(
            keyCode: Int64,
            command: Bool,
            control: Bool,
            option: Bool,
            typed: String?
        ) -> Key {
            if keyCode == 36 || keyCode == 76 { return .lineEnd }
            if command || control { return .other }
            if keyCode == 51 { return option ? .wordDelete : .backspace }
            guard let typed, typed.count == 1, let character = typed.first else { return .other }
            if character == " " { return .space }
            if character.isLetter || character.isNumber { return .wordCharacter }
            if closingMarks.contains(character) { return .other }
            return (character.isPunctuation || character.isSymbol) ? .joiningMark : .other
        }
    }

    /// What the caller has to do after a rejection.
    public enum Outcome: Equatable, Sendable {
        /// Put this word (lower case) into the personal dictionary for good.
        case learn(String)
        /// Leave this text alone until WriteRight quits and learn nothing: a change of capital
        /// letters was undone.
        case ignoreUntilQuit(String)
        /// The word learned a moment ago was removed or changed after all: take it out again.
        case takeBack(String)
        /// This word (lower case) was left as it was typed where it had been fixed before, and
        /// that was not enough to learn it. The person is told, so that a typo that was left in
        /// this way does not go unnoticed.
        case leftAsTyped(String)
    }

    /// A rejection that was not enough to learn a word, as the caller stores it.
    public struct Pending: Equatable, Sendable {
        /// How much was counted, in halves.
        public let points: Int
        /// How much of it cannot complete a word by itself (Return right after Delete).
        public let weakPoints: Int
        /// When the first of these rejections was counted.
        public let since: Date

        public init(points: Int, weakPoints: Int = 0, since: Date) {
            self.points = points
            self.weakPoints = weakPoints
            self.since = since
        }
    }

    /// The answer to "may this word be fixed now?".
    public struct Review: Equatable, Sendable {
        /// False: leave the word as it was typed.
        public let fixAllowed: Bool
        public let outcome: Outcome?
    }

    // MARK: - State

    private enum State {
        /// The fix stands, as far as is known.
        case replaced
        /// Delete put the typed word back, and nothing has confirmed that it is wanted.
        case restored
        /// The person rejected the fix here. This place is left alone; it is not counted twice.
        case rejected
    }

    /// How much rejection was counted for a word, in halves.
    private struct Tally: Equatable {
        var points = 0
        /// The part that came from Return right after Delete. Somebody who only wanted the space
        /// gone before sending presses the same keys, so these never complete a word by themselves.
        var weakPoints = 0
    }

    /// What a clear rejection added, so that it can be taken back.
    private struct Confirmation {
        let time: Date
        let word: String
        let before: Tally
        let learned: Bool
    }

    private struct Fix {
        let id: Int
        let original: String
        let replacement: String
        let app: String
        let time: Date
        /// Fingerprint of the text in front of the word, as the fix was computed from it.
        var place: Int
        /// The typing run of the keystroke buffer, nil when the buffer did not hold the word.
        let run: Int?
        /// Where the word starts in the keystroke buffer, and a fingerprint of what the buffer
        /// holds before it. Both mean something only within `run`.
        var wordStart: Int
        var typedFront: Int
        /// False when the word was typed where WriteRight could not see that it was shown on
        /// screen. Such a word is never saved or shown, whatever is done with its fix.
        let mayBeLearned: Bool
        var state: State = .replaced
        /// The first key after the fix was Delete: the person reacted to the fix itself.
        var deletedAtOnce = false
        /// Plain Delete put the word back. False when the key listener put it back for
        /// Option-Delete, the key that asks for the word to go.
        var putBackOnRequest = false
        /// A letter of the words in front was deleted since: what follows is a sentence typed again.
        var frontDeleted = false
        /// After Delete put the word back, the person deleted into it: what stands there now was
        /// typed by them.
        var wordDeletedInto = false
        /// Delete put this word back in this place once before, and it was fixed again.
        var putBackHereBefore = false
        /// How many times this word was fixed in this place, this time included.
        var timesFixedHere = 1
        var confirmation: Confirmation?
        /// Where it stood before the fix with the number `by` changed a word in front of it (`wordInFrontChanged`).
        var stoodAt: (by: Int, place: Int, wordStart: Int, typedFront: Int)?
    }

    private struct Count {
        /// When the first of these rejections was counted.
        let since: Date
        var tally = Tally()
        /// Fingerprints of the sentences whose suggestion was dismissed: a sentence counts once.
        var sentences: Set<Int> = []
        var lastUse = 0
    }

    private var fixes: [Fix] = []
    /// Those of the line the key seen last has ended.
    private var lineJustEnded: [Fix] = []
    private var nextID = 0
    private var latestFix: Int?
    /// The number of the last fix of a sentence. All words of one have the same.
    private var sentenceFix: Int?
    /// What stays as it was typed, whichever fix has something to say to it: one memory for the instant fixer, the second look and the fix
    /// of the sentence.
    private struct Kept {
        let word: String
        /// The word in front of it, where it is meant only there.
        var behind: String?
        /// Where it was typed. Only on that line; nil: everywhere, until WriteRight quits.
        var app: String?
    }
    private var kept: [Kept] = []
    /// The app whose line the key seen last has ended.
    private var appOfTheLineJustEnded: String?
    /// The fix whose first following key has not been seen yet.
    private var fixAwaitingFirstKey: Int?
    /// The fix that Delete undid, while the key after it has not been seen yet.
    private var undoAwaitingNextKey: (id: Int, app: String, run: Int)?
    /// The fix whose word was put back by the key seen last, plain Delete or Option-Delete.
    private var justPutBack: (id: Int, run: Int)?
    /// Delete is about to take away the mark after a word that was learned a moment ago: a
    /// letter typed onto the word next changes it, and the lesson is taken back.
    private var wordEndWatch: (id: Int, app: String, run: Int)?
    /// Option-Delete was pressed after a word that was learned a moment ago, and this many words
    /// still stand between the caret and that word.
    private var wordDeleteChain: (id: Int, app: String, wordsLeft: Int)?
    /// The key seen last was a plain Delete.
    private var lastKeyWasPlainDelete = false
    private var counts: [String: Count] = [:]
    private var useCounter = 0

    /// - Parameter pending: the rejections counted before WriteRight was quit (see `pending`).
    public init(pending: [String: Pending] = [:]) {
        let newest = pending.filter { $0.value.points > 0 }
            .sorted { $0.value.since > $1.value.since }
            .prefix(Self.countedWordsCapacity)
        for (word, kept) in newest {
            let weak = min(max(kept.weakPoints, 0), kept.points)
            counts[word] = Count(since: kept.since, tally: Tally(points: kept.points, weakPoints: weak))
        }
    }

    /// The rejections that were not enough to learn a word yet. The caller stores them and hands
    /// them back at the next start. Only the word, the count and the time of the first rejection:
    /// nothing of the text.
    public var pending: [String: Pending] {
        counts.mapValues { Pending(points: $0.tally.points, weakPoints: $0.tally.weakPoints, since: $0.since) }
    }

    /// Goes up whenever `pending` changes.
    public private(set) var pendingRevision = 0

    /// How many fixes are remembered right now.
    public var fixCount: Int { fixes.count }
    /// For how many words rejections are being counted.
    public var countedWordCount: Int { counts.count }
    /// True while the character of the next key matters: a word that Delete put back waits for
    /// the key that follows, or the mark after a word learned a moment ago was just taken away.
    /// Only then does the caller have to say which character a key types.
    public var awaitsNextKey: Bool { undoAwaitingNextKey != nil || wordEndWatch != nil }

    /// The word Delete has just put back, as it was typed, until a key says what it is. A space
    /// says nothing yet. Nil when the caret went somewhere else meanwhile.
    public func wordJustPutBack(in buffer: KeystrokeBuffer) -> String? {
        guard let last = justPutBack, last.run == buffer.typingRun else { return nil }
        return fixes.first(where: { $0.id == last.id })?.original
    }

    // MARK: - An instant fix is about to be made

    /// Asked right before the word at the end of `text` is changed. Either the fix goes ahead and
    /// is remembered, or the word stood here before, was changed and was put back: then it is left
    /// alone.
    ///
    /// - Parameters:
    ///   - text: the text the fix was computed from, ending with `original`: the text in front of
    ///     the caret as read from an editable text element, or the typed line in a terminal.
    ///   - buffer: the keystroke buffer, as it is before the fix.
    ///   - mayBeLearned: false for a word typed in a terminal that does not let other apps read
    ///     what it shows. It may have been typed at a prompt that hides its input, so it is never
    ///     saved: a clear rejection keeps the change away until WriteRight quits, and no more.
    public mutating func review(
        original: String,
        replacement: String,
        text: String,
        buffer: KeystrokeBuffer,
        mayBeLearned: Bool = true,
        now: Date = Date()
    ) -> Review {
        let review = review(
            original: original, replacement: replacement, text: text, buffer: buffer,
            mayBeLearned: mayBeLearned, aFixIsAboutToBeMade: true, now: now
        )
        if !review.fixAllowed { keep(original, in: buffer.appBundleId) }
        return review
    }

    /// Asked about every finished word that may need a fix, before anybody has decided which: does
    /// the word at the end of `text` stand where it was fixed before, because the person put it
    /// back? Then the answer is the same as from `review`, and it is counted the same way.
    ///
    /// This cannot wait for the next fix. The local model chooses some of the fixes, and it does
    /// not answer every time: it may be busy with a sentence, late, or not sure. Without a fix
    /// `review` is never called, and a word typed again in its place would count for nothing.
    ///
    /// Nil when there is nothing to say: the fixer decides, and `review` is asked about its fix.
    public mutating func reviewWordPutBack(in text: String, buffer: KeystrokeBuffer, now: Date = Date()) -> Review? {
        forgetOld(now: now)
        // The fix made in this place, not the one made last: a newer fix elsewhere may end in the
        // same letters ("nad" and "snad"), or may have given the same word nothing but a capital.
        guard let fix = fixes.last(where: {
            $0.app == buffer.appBundleId && text.hasSuffix($0.original)
                && $0.place == Self.place(after: text.dropLast($0.original.count))
        }) else { return nil }
        let review = review(
            original: fix.original, replacement: fix.replacement, text: text, buffer: buffer,
            mayBeLearned: fix.mayBeLearned, aFixIsAboutToBeMade: false, now: now
        )
        if !review.fixAllowed { keep(fix.original, in: buffer.appBundleId) }
        return review.fixAllowed ? nil : review
    }

    /// - Parameter aFixIsAboutToBeMade: false when this is only the question whether the word was
    ///   put back here: then nothing new is remembered.
    private mutating func review(
        original: String,
        replacement: String,
        text: String,
        buffer: KeystrokeBuffer,
        mayBeLearned: Bool,
        aFixIsAboutToBeMade: Bool,
        now: Date
    ) -> Review {
        forgetOld(now: now)
        let app = buffer.appBundleId
        let run = buffer.typingRun

        let front = text.hasSuffix(original) ? String(text.dropLast(original.count)) : text
        let place = Self.place(after: front)
        let realWordsInFront = Self.realWordCount(in: front)
        // The words that stand in front on the same line.
        let lineInFront = String(front.reversed().prefix(while: { !$0.isNewline }).reversed())
        let realWordsInFrontOnThisLine = Self.realWordCount(in: lineInFront)

        let bufferHoldsWord = buffer.text.hasSuffix(original)
        let wordStart = bufferHoldsWord ? buffer.text.count - original.count : 0
        // What was typed in front of the word since the buffer last lost track of the text.
        let typedInFront = bufferHoldsWord
            ? String(buffer.text.dropLast(original.count))
            : String(buffer.text.reversed().drop(while: { !$0.isWhitespace }).reversed())
        let typedFront = bufferHoldsWord ? Self.fingerprint(typedInFront) : 0
        let onlyTheWordWasTyped = !typedInFront.contains(where: { $0.isLetter || $0.isNumber })

        let typingItAgainCounts = Self.typingItAgainCounts(original: original, replacement: replacement)
        let learnable = Self.learnableWord(original: original, replacement: replacement, fromAnInstantFix: true) != nil
        // A word that was written on from, come back to and typed again. With nothing typed in
        // front this is a line begun again, which proves nothing. Unless the field shows older
        // words in front on this line: then the caret was set there with a click, and the line
        // was not begun here. A terminal's line is never read for that.
        let comingBackCounts = typingItAgainCounts
            && (!onlyTheWordWasTyped
                || (!buffer.isTerminalApp && realWordsInFrontOnThisLine >= Self.wordsNeededInFrontAfterAClick))
        var putBackHereBefore = false
        var fixedHereBefore = 0
        search: for index in fixes.indices.reversed() {
            let fix = fixes[index]
            guard fix.app == app, fix.original == original, fix.place == place else { continue }
            fixedHereBefore = max(fixedHereBefore, fix.timesFixedHere)
            let sameRun = fix.run != nil && fix.run == run
            if sameRun && fix.frontDeleted {
                // The words in front were deleted and typed again as well. That is a sentence
                // written a second time, with the same slip in it, not a word put back.
                break search
            }
            let weight: Int
            if sameRun && bufferHoldsWord && fix.wordStart == wordStart && fix.typedFront == typedFront {
                // Typed without a break since the fix: the fix was deleted and the word typed again.
                switch fix.state {
                case .rejected:
                    return Review(fixAllowed: false, outcome: nil)
                case .replaced:
                    if fix.deletedAtOnce {
                        // The first key after the fix was Delete, and it went on until the fix
                        // was gone: that was aimed at the fix.
                        guard learnable else { break search }
                        weight = Self.fullRejection
                    } else {
                        // Written on, and come back to later.
                        guard comingBackCounts else { break search }
                        weight = Self.halfRejection
                    }
                case .restored where !fix.putBackOnRequest:
                    // The key listener put the word back for Option-Delete, which nobody presses
                    // to get a word back. Typed again by hand it is a word come back to; with only
                    // the space removed it is fixed again.
                    guard fix.wordDeletedInto, comingBackCounts else { break search }
                    weight = Self.halfRejection
                case .restored:
                    if fix.wordDeletedInto {
                        // Delete put the word back, the person deleted into it and typed it again.
                        weight = Self.fullRejection
                    } else if fix.putBackHereBefore {
                        // Put back a second time in the same place: it stays there. Somebody who
                        // only changed the mark after the word twice pressed the same keys, so
                        // this counts half, and nothing for a slip of the built-in list. A change
                        // that is never learned is kept away until WriteRight quits, as before.
                        weight = !learnable ? Self.fullRejection : (typingItAgainCounts ? Self.halfRejection : 0)
                    } else {
                        // Delete put the word back and only the space after it was removed: the
                        // keys of somebody who wanted the space gone, not the fix. Fix it again,
                        // once.
                        putBackHereBefore = true
                        break search
                    }
                }
            } else {
                // After a click, an arrow key or a shortcut the keys no longer tell where the
                // caret is. Only the text read from the field does, and never in a terminal. It
                // must show words in front that were there before: when they were typed just now
                // as well, this is a new message that begins like the last one.
                guard !buffer.isTerminalApp,
                      realWordsInFront >= Self.wordsNeededInFrontAfterAClick,
                      onlyTheWordWasTyped
                else { continue }
                if fix.state == .rejected {
                    return Review(fixAllowed: false, outcome: nil)
                }
                guard typingItAgainCounts else { continue }
                weight = Self.halfRejection
            }
            return leaveAlone(at: index, weight: weight, run: run, now: now)
        }

        // The word typed alone, right after a click or at the start of a line, where it was fixed
        // twice already: somebody selects the fix and types the word over it, again and again.
        // With no words in front that looks like a new message that begins with the same slip, so
        // it is fixed twice; the third time it is left, and that counts half.
        if fixedHereBefore >= Self.fixesInOnePlace, onlyTheWordWasTyped, !buffer.isTerminalApp,
           let index = fixes.lastIndex(where: { $0.app == app && $0.original == original && $0.place == place })
        {
            if fixes[index].state == .rejected {
                // Left here before: it stays, and it is not counted twice.
                return Review(fixAllowed: false, outcome: nil)
            }
            if typingItAgainCounts {
                return leaveAlone(at: index, weight: Self.halfRejection, run: run, now: now)
            }
        }

        guard aFixIsAboutToBeMade else { return Review(fixAllowed: true, outcome: nil) }
        nextID += 1
        // One fix per place: an older one for the same word here has been dealt with above.
        fixes.removeAll { $0.app == app && $0.original == original && $0.place == place }
        var fix = Fix(
            id: nextID,
            original: original,
            replacement: replacement,
            app: app,
            time: now,
            place: place,
            run: bufferHoldsWord ? run : nil,
            wordStart: wordStart,
            typedFront: typedFront,
            mayBeLearned: mayBeLearned
        )
        fix.putBackHereBefore = putBackHereBefore
        fix.timesFixedHere = fixedHereBefore + 1
        fixes.append(fix)
        if fixes.count > Self.capacity {
            fixes.removeFirst(fixes.count - Self.capacity)
        }
        latestFix = nextID
        fixAwaitingFirstKey = nextID
        return Review(fixAllowed: true, outcome: nil)
    }

    /// The word stays as typed in the place of `fixes[index]` from now on, and the rejection is
    /// counted. One that was made in unbroken typing can be taken back (`takeBack`), whether it
    /// taught the word or only counted; one that was not enough to learn the word is said
    /// (`leftAsTyped`), so that somebody who left a typo this way can see it and repair it.
    private mutating func leaveAlone(at index: Int, weight: Int, run: Int, now: Date) -> Review {
        fixes[index].state = .rejected
        let fix = fixes[index]
        let word = fix.mayBeLearned
            ? Self.learnableWord(original: fix.original, replacement: fix.replacement, fromAnInstantFix: true)
            : nil
        let before = word.flatMap { counts[$0]?.tally } ?? Tally()
        var outcome = count(fix, weight: weight, now: now)
        if let word, weight > 0 {
            if fix.run == run {
                fixes[index].confirmation = Confirmation(
                    time: now, word: word, before: before, learned: outcome == .learn(word)
                )
            }
            if weight == Self.halfRejection, outcome == nil {
                outcome = .leftAsTyped(word)
            }
        }
        return Review(fixAllowed: false, outcome: outcome)
    }

    /// The fix that was just let through changes a word with more behind it (`SecondLook`). What was fixed there stands behind another text from
    /// now on, and its place goes along: typed again there, the word is known as before.
    /// - Parameter text: what stands in front of the caret. Like the buffer, it ends with `fix.original`.
    mutating func wordInFrontChanged(_ fix: LiveFix, in text: String, buffer: KeystrokeBuffer) {
        if let latestFix { wordInFrontChanged(fix, by: latestFix, in: text, buffer: buffer) }
    }

    private mutating func wordInFrontChanged(_ fix: LiveFix, by id: Int, in text: String, buffer: KeystrokeBuffer) {
        guard !fix.behind.isEmpty, text.hasSuffix(fix.original), buffer.text.hasSuffix(fix.original) else { return }
        let end = buffer.text.count - fix.behind.count
        for index in fixes.indices where fixes[index].app == buffer.appBundleId && fixes[index].run == buffer.typingRun {
            let old = fixes[index]
            guard old.id != id, old.wordStart > end, Self.fingerprint(String(buffer.text.prefix(old.wordStart))) == old.typedFront else { continue }
            let changed = fix.meant + String(fix.behind.prefix(old.wordStart - end))
            // (a fix of the sentence may change several words in front of this one)
            if old.stoodAt?.by != id { fixes[index].stoodAt = (id, old.place, old.wordStart, old.typedFront) }
            fixes[index].place = Self.place(after: text.dropLast(fix.original.count) + changed)
            fixes[index].wordStart += fix.meant.count - fix.word.count
            fixes[index].typedFront = Self.fingerprint(String(buffer.text.dropLast(fix.original.count)) + changed)
        }
    }

    /// Asked at Return about the word in front of it, right after `noteKey(.lineEnd)`: was it fixed in this place before, and stands
    /// there as it was typed again? Then it stays. A space may fix such a word once more, because Delete takes that back. What was sent
    /// with Return nobody takes back.
    public func wordCameBack(atTheEndOf text: String) -> Bool {
        lineJustEnded.contains { text.hasSuffix($0.original) && $0.place == Self.place(after: text.dropLast($0.original.count)) }
            || appOfTheLineJustEnded.map { cameBack(atTheEndOf: text, in: $0) } ?? false
    }

    // MARK: - What was put back, for every kind of fix

    /// The person put it back on this line, or typed it again: nothing else changes it there, neither while typing nor at Return.
    private mutating func keep(_ text: String, in app: String) {
        keep(SentenceByItself.words(of: text, behind: "").map { Kept(word: $0.word.lowercased(), app: app) })
    }

    private mutating func keep(_ more: [Kept]) {
        kept += more
        if kept.count > 200 { kept.removeFirst(kept.count - 200) }
    }

    /// The words of a fix of the sentence, each behind the one in front of it. Where they are to stay until WriteRight quits (`app` is nil),
    /// of two words with a slipped space only the first: "ar" stands in front of "eon" in every sentence.
    private static func words(of fix: SentenceByItself.Fix, in app: String?) -> [Kept] {
        let text = fix.front + fix.keys.original
        return fix.steps.flatMap { step in
            SentenceByItself.words(of: step.word, behind: String(text.dropLast(step.original.count))).prefix(app == nil ? 1 : .max)
                .map { Kept(word: $0.word.lowercased(), behind: lastWord(of: $0.front), app: app) }
        }
    }

    private static func lastWord(of text: String) -> String { SentenceByItself.words(of: text, behind: "").last?.word.lowercased() ?? "" }

    /// Whether `word` is to stay as it was typed behind `front`: it was put back on this line, whichever fix had changed it, or it was changed
    /// in this place before. Where it stands there as it was typed, the person has typed it again. (Not if the words in front were typed
    /// again too, as in `review`.)
    func cameBack(_ word: String, after front: String, in app: String) -> Bool {
        let small = word.lowercased(), behind = Self.lastWord(of: front)
        return kept.contains { $0.word == small && ($0.behind ?? behind) == behind && ($0.app ?? app) == app }
            || (fixes + lineJustEnded).contains {
                $0.app == app && $0.original == word && !$0.frontDeleted && $0.place == Self.place(after: front)
            }
    }

    /// The same for the last word of `text`.
    func cameBack(atTheEndOf text: String, in app: String) -> Bool {
        SentenceByItself.lastWord(of: text).map { cameBack($0.word, after: $0.front, in: app) } ?? false
    }

    /// Whether Delete took a fix of the sentence back from the last word of `text`, behind the same word, since WriteRight started.
    func isLeftInTheSentence(atTheEndOf text: String) -> Bool {
        guard let last = SentenceByItself.lastWord(of: text) else { return false }
        return kept.contains { $0.app == nil && $0.word == last.word.lowercased() && $0.behind == Self.lastWord(of: last.front) }
    }

    // MARK: - Delete put the typed word back

    /// The key listener undid its latest fix because Delete was pressed right after it. Nothing is
    /// learned yet: that depends on the next key (`noteKey`).
    public mutating func noteUndo(
        original: String,
        replacement: String,
        buffer: KeystrokeBuffer,
        now: Date = Date()
    ) {
        forgetOld(now: now)
        keep(original, in: buffer.appBundleId)
        guard let id = latestFix,
              let index = fixes.firstIndex(where: { $0.id == id }),
              fixes[index].original == original,
              fixes[index].replacement == replacement,
              fixes[index].app == buffer.appBundleId,
              fixes[index].state == .replaced
        else { return }
        fixes[index].state = .restored
        wordInFrontCameBack(from: id)
        justPutBack = (id, buffer.typingRun)
        // Option-Delete asks for the word to go. The key listener puts the typed word back for it
        // all the same, but that is not the person saying "my word back": nothing waits for the
        // next key, and the word counts as put back by nobody.
        guard lastKeyWasPlainDelete else { return }
        fixes[index].putBackOnRequest = true
        fixes[index].deletedAtOnce = true
        undoAwaitingNextKey = (id, buffer.appBundleId, buffer.typingRun)
    }

    /// The words behind the one that was changed by the fix `id` stand where they stood before.
    private mutating func wordInFrontCameBack(from id: Int) {
        for k in fixes.indices {
            guard let old = fixes[k].stoodAt, old.by == id else { continue }
            (fixes[k].place, fixes[k].wordStart, fixes[k].typedFront) = (old.place, old.wordStart, old.typedFront)
            fixes[k].stoodAt = nil
        }
    }

    // MARK: - A fix of the sentence that goes in by itself (`SentenceByItself`)

    /// The fix is about to be made. Its words are remembered like that of an instant fix: typed again there, they are left alone by the instant
    /// fixer and the second look too. It teaches nothing: they may be words everybody uses. And the places of the words behind it go along.
    /// - Parameter buffer: as it is before the fix.
    mutating func noteSentenceFix(_ fix: SentenceByItself.Fix, buffer: KeystrokeBuffer, now: Date) {
        forgetOld(now: now)
        keep(Self.words(of: fix, in: buffer.appBundleId))
        guard buffer.text.hasSuffix(fix.keys.original) else { return }
        nextID += 1
        var text = fix.front + fix.keys.original, typed = buffer
        for step in fix.steps {
            remember(wordsOf: step, in: text, buffer: typed, id: nextID, now: now)
            wordInFrontChanged(step, by: nextID, in: text, buffer: typed)
            text = text.dropLast(step.original.count) + step.replacement
            typed.replaceTrailingWord(oldLength: step.original.count, with: step.replacement, delimiter: "")
        }
        sentenceFix = nextID
    }

    /// Delete took it back right away: everything stands where it stood, and stays so.
    /// - Parameter buffer: as it was before the fix.
    mutating func noteSentenceUndo(_ fix: SentenceByItself.Fix, buffer: KeystrokeBuffer, now: Date) {
        forgetOld(now: now)
        keep(Self.words(of: fix, in: nil))
        for step in fix.steps { keep(step.word, in: buffer.appBundleId) }
        guard let id = sentenceFix else { return }
        sentenceFix = nil
        wordInFrontCameBack(from: id)
        fixes.removeAll { $0.id == id }
        for step in fix.steps { remember(wordsOf: step, in: fix.front + fix.keys.original, buffer: buffer, id: id, now: now) }
    }

    /// - Parameter text: what stands in front of the caret. Like the buffer, it ends with `step.original`.
    private mutating func remember(wordsOf step: LiveFix, in text: String, buffer: KeystrokeBuffer, id: Int, now: Date) {
        let front = String(text.dropLast(step.original.count)), typedFront = String(buffer.text.dropLast(step.original.count))
        for (word, before) in SentenceByItself.words(of: step.word, behind: "") {
            let place = Self.place(after: front + before)
            fixes.removeAll { $0.app == buffer.appBundleId && $0.original == word && $0.place == place }
            var fix = Fix(
                id: id, original: word, replacement: step.meant, app: buffer.appBundleId, time: now, place: place, run: buffer.typingRun,
                wordStart: typedFront.count + before.count, typedFront: Self.fingerprint(typedFront + before), mayBeLearned: false
            )
            fix.state = .rejected
            fixes.append(fix)
        }
        if fixes.count > Self.capacity { fixes.removeFirst(fixes.count - Self.capacity) }
    }

    // MARK: - Every key

    /// One key press, seen before the key listener changes `buffer` for it.
    public mutating func noteKey(_ key: Key, buffer: KeystrokeBuffer, now: Date = Date()) -> Outcome? {
        forgetOld(now: now)
        let app = buffer.appBundleId
        let run = buffer.typingRun
        var outcome: Outcome?
        lastKeyWasPlainDelete = key == .backspace
        lineJustEnded = []
        if let ended = appOfTheLineJustEnded {
            kept.removeAll { $0.app == ended }
            appOfTheLineJustEnded = nil
        }
        if key != .wordDelete {
            wordDeleteChain = nil
        }
        if key != .space {
            justPutBack = nil
        }

        if let watch = wordEndWatch {
            wordEndWatch = nil
            // The mark after the learned word was taken away, and now a letter is typed onto the
            // word: it was given an ending, so it was changed and not kept.
            if key == .wordCharacter, watch.app == app, watch.run == run,
               let index = fixes.firstIndex(where: { $0.id == watch.id })
            {
                outcome = takeBack(at: index, now: now)
            }
        }

        var putBackFix: Int?
        if let waiting = undoAwaitingNextKey {
            let sameSpot = waiting.app == app && waiting.run == run
            // A space changes nothing yet: after "word." comes a space and then the next word.
            if !(key == .space && sameSpot) {
                undoAwaitingNextKey = nil
                if sameSpot {
                    putBackFix = waiting.id
                }
                if sameSpot, let index = fixes.firstIndex(where: { $0.id == waiting.id }) {
                    if key == .wordCharacter {
                        outcome = confirmUndo(at: index, now: now)
                    } else if key == .joiningMark {
                        // A bracket, a dash, a slash: the person goes on writing, but a mark is
                        // less than a word. The fix stays away until WriteRight quits, as Delete
                        // always did, and nothing is saved.
                        fixes[index].state = .rejected
                        outcome = .ignoreUntilQuit(fixes[index].original)
                    }
                }
            }
        }

        if let id = fixAwaitingFirstKey {
            fixAwaitingFirstKey = nil
            if key == .backspace, let index = fixes.firstIndex(where: { $0.id == id }), fixes[index].app == app {
                fixes[index].deletedAtOnce = true
            }
        }

        switch key {
        case .backspace:
            if let takenBack = noteDeletion(in: buffer, now: now) {
                outcome = takenBack
            }
        case .wordDelete:
            if let takenBack = noteWordDeletion(in: buffer, now: now) {
                outcome = takenBack
            }
        case .lineEnd:
            outcome = noteLineEnd(in: buffer, putBackFix: putBackFix, now: now)
            // A new line, or a message that was sent: whatever is typed next stands somewhere else.
            lineJustEnded = fixes.filter { $0.app == app }
            appOfTheLineJustEnded = app
            fixes.removeAll { $0.app == app }
        case .space, .wordCharacter, .joiningMark, .other:
            break
        }
        return outcome
    }

    /// Return is about to end the line. What Return itself may still fix there is not remembered,
    /// so a word that was put back and stands at the end of the line is counted here.
    private mutating func noteLineEnd(in buffer: KeystrokeBuffer, putBackFix: Int?, now: Date) -> Outcome? {
        let app = buffer.appBundleId
        let run = buffer.typingRun
        for fix in fixes.reversed() where fix.app == app && fix.run == run && !fix.frontDeleted {
            let learnable = Self.learnableWord(
                original: fix.original, replacement: fix.replacement, fromAnInstantFix: true
            ) != nil
            let halfCounts = Self.typingItAgainCounts(original: fix.original, replacement: fix.replacement)
            // Come back to later: as in `review`, only with something typed in front.
            let comingBackCounts = halfCounts
                && buffer.text.dropLast(fix.original.count).contains(where: { $0.isLetter || $0.isNumber })
            let weight: Int
            // Return right after Delete. Somebody who only wanted the space gone before sending
            // presses the same keys, so it counts half, and such halves alone never teach a word.
            var weak = false
            if fix.id == putBackFix {
                // Delete put the word back and the line was ended as it stood.
                guard halfCounts else { continue }
                weight = Self.halfRejection
                weak = !fix.putBackHereBefore
            } else if Self.wordStands(fix, atTheEndOf: buffer.text[...]) {
                // The word stands again where it stood, and the line ends with it.
                switch fix.state {
                case .rejected:
                    continue
                case .replaced where fix.deletedAtOnce:
                    guard learnable else { continue }
                    weight = Self.fullRejection
                case .replaced:
                    guard comingBackCounts else { continue }
                    weight = Self.halfRejection
                case .restored where !fix.putBackOnRequest:
                    // Put back for Option-Delete: only a word typed again by hand counts.
                    guard fix.wordDeletedInto, comingBackCounts else { continue }
                    weight = Self.halfRejection
                case .restored where fix.wordDeletedInto:
                    weight = Self.fullRejection
                case .restored:
                    // Delete, the space taken away, Return.
                    guard halfCounts else { continue }
                    weight = Self.halfRejection
                    weak = !fix.putBackHereBefore
                }
            } else {
                continue
            }
            return count(fix, weight: weight, weak: weak, now: now)
        }
        return nil
    }

    /// True when `text` ends with the word of `fix` as it was typed, in the place where it stood.
    private static func wordStands(_ fix: Fix, atTheEndOf text: Substring) -> Bool {
        text.count == fix.wordStart + fix.original.count
            && text.hasSuffix(fix.original)
            && fingerprint(String(text.dropLast(fix.original.count))) == fix.typedFront
    }

    /// Delete is about to remove the last character of the buffer.
    private mutating func noteDeletion(in buffer: KeystrokeBuffer, now: Date) -> Outcome? {
        let app = buffer.appBundleId
        let run = buffer.typingRun
        let length = buffer.text.count
        let removesPartOfAWord = !(buffer.text.last?.isWhitespace ?? false)

        for index in fixes.indices where fixes[index].app == app && fixes[index].run == run {
            let fix = fixes[index]
            if length <= fix.wordStart {
                // In front of the word. A space alone says nothing; a letter of the words there,
                // or a character this buffer never saw, does.
                if removesPartOfAWord {
                    fixes[index].frontDeleted = true
                }
                continue
            }
            // The mark right after a word that was learned a moment ago. Once it is gone, the
            // next key tells: a letter typed onto the word changes it (`noteKey`).
            if fix.confirmation != nil, length == fix.wordStart + fix.original.count + 1,
               Self.wordStands(fix, atTheEndOf: buffer.text.dropLast())
            {
                wordEndWatch = (fix.id, app, run)
                continue
            }
            // The last letter of the word that Delete put back, with nothing typed after it.
            guard fix.state != .replaced, Self.wordStands(fix, atTheEndOf: buffer.text[...]) else { continue }
            if let confirmation = fix.confirmation {
                guard now.timeIntervalSince(confirmation.time) <= Self.takeBackWindow else { continue }
                // The word was learned, and now the word itself is being deleted: Delete was
                // pressed for another reason, and the word that came back is not wanted.
                return takeBack(at: index, now: now)
            }
            fixes[index].wordDeletedInto = true
        }
        return nil
    }

    /// Option-Delete is about to remove the word in front of the caret. When that is a word that
    /// was learned a moment ago, or when one Option-Delete after the other reaches it, the lesson
    /// is taken back. The key listener forgets the typed text at Option-Delete, so the words
    /// between the caret and the learned word are counted at the first one.
    private mutating func noteWordDeletion(in buffer: KeystrokeBuffer, now: Date) -> Outcome? {
        let app = buffer.appBundleId
        if let chain = wordDeleteChain, chain.app == app {
            guard let index = fixes.firstIndex(where: { $0.id == chain.id }) else {
                wordDeleteChain = nil
                return nil
            }
            if chain.wordsLeft > 0 {
                wordDeleteChain?.wordsLeft -= 1
                return nil
            }
            wordDeleteChain = nil
            return takeBack(at: index, now: now)
        }
        let text = buffer.text
        for index in fixes.indices.reversed() where fixes[index].app == app && fixes[index].run == buffer.typingRun {
            let fix = fixes[index]
            let wordEnd = fix.wordStart + fix.original.count
            guard fix.confirmation != nil, text.count >= wordEnd else { continue }
            let end = text.index(text.startIndex, offsetBy: wordEnd)
            guard Self.wordStands(fix, atTheEndOf: text[..<end]) else { continue }
            let after = text[end...]
            var wordsAfter = after.split(whereSeparator: { $0.isWhitespace }).count
            // A mark or an ending typed onto the word goes together with the word.
            if let next = after.first, !next.isWhitespace {
                wordsAfter -= 1
            }
            if wordsAfter <= 0 {
                return takeBack(at: index, now: now)
            }
            wordDeleteChain = (fix.id, app, wordsAfter - 1)
            return nil
        }
        return nil
    }

    /// The word that was learned a moment ago was removed or changed: what was counted for it is
    /// given back, and the caller takes the word out again. Should the same word be typed in this
    /// place once more after all, that is a rejection again.
    private mutating func takeBack(at index: Int, now: Date) -> Outcome? {
        guard let confirmation = fixes[index].confirmation,
              now.timeIntervalSince(confirmation.time) <= Self.takeBackWindow
        else { return nil }
        fixes[index].state = .restored
        fixes[index].putBackOnRequest = true
        fixes[index].wordDeletedInto = true
        fixes[index].confirmation = nil
        setTally(confirmation.before, for: confirmation.word, now: now)
        return confirmation.learned ? .takeBack(confirmation.word) : nil
    }

    private mutating func confirmUndo(at index: Int, now: Date) -> Outcome? {
        fixes[index].state = .rejected
        let fix = fixes[index]
        let word = Self.learnableWord(original: fix.original, replacement: fix.replacement, fromAnInstantFix: true)
        let before = word.flatMap { counts[$0]?.tally } ?? Tally()
        let outcome = count(fix, weight: Self.fullRejection, now: now)
        if let word {
            fixes[index].confirmation = Confirmation(
                time: now,
                word: word,
                before: before,
                learned: outcome == .learn(word)
            )
        }
        return outcome
    }

    // MARK: - A suggestion was dismissed

    /// Dismiss was pressed on a suggestion for `original`. It counts when the suggestion changes
    /// one word into another and nothing else, when that word is not an ordinary dictionary word
    /// (keeping "their" from ever being changed again would switch a real check off), and once for
    /// each sentence.
    public mutating func noteDismissal(
        original: String,
        corrected: String,
        isKnownWord: (String) -> Bool,
        now: Date = Date()
    ) -> Outcome? {
        forgetOld(now: now)
        guard let word = Self.singleWordChange(original: original, corrected: corrected),
              !isKnownWord(word)
        else { return nil }
        let sentence = Self.fingerprint(original)
        guard counts[word]?.sentences.contains(sentence) != true else { return nil }
        return add(Self.halfRejection, to: word, sentence: sentence, now: now)
    }

    /// The word a suggestion changes, lower case, when all the suggestion does is replace that one
    /// word by one other word, and the change is one that can be learned.
    public static func singleWordChange(original: String, corrected: String) -> String? {
        let segments = WordDiff.diff(original: original, corrected: corrected)
        let changed = segments.indices.filter { segments[$0].kind != .unchanged }
        guard changed.count == 2,
              changed[1] == changed[0] + 1,
              segments[changed[0]].kind == .removed,
              segments[changed[1]].kind == .added
        else { return nil }
        let from = segments[changed[0]].text.trimmingCharacters(in: .punctuationCharacters)
        let to = segments[changed[1]].text.trimmingCharacters(in: .punctuationCharacters)
        return learnableWord(original: from, replacement: to, fromAnInstantFix: false)
    }

    // MARK: - Forgetting

    /// Secure keyboard entry has started: forget every recent fix. The counts of rejections stay;
    /// they hold words that were rejected in ordinary text fields before.
    /// - Parameter butNotWhatWasPutBack: it was only a fix that was not made after all. What the person put back on this line stays so.
    public mutating func forgetRecent(butNotWhatWasPutBack: Bool = false) {
        if !butNotWhatWasPutBack { kept.removeAll { $0.app != nil } }
        fixes.removeAll()
        lineJustEnded = []
        latestFix = nil
        sentenceFix = nil
        fixAwaitingFirstKey = nil
        undoAwaitingNextKey = nil
        wordEndWatch = nil
        wordDeleteChain = nil
        lastKeyWasPlainDelete = false
    }

    /// Drops the fixes that are older than `lifetime` and the counts that are older than
    /// `countingTime`.
    public mutating func forgetOld(now: Date = Date()) {
        func isOld(_ time: Date, after limit: TimeInterval) -> Bool {
            let age = now.timeIntervalSince(time)
            return age > limit || age < -1 // the clock was set back: nothing can be told from it
        }
        if counts.contains(where: { isOld($0.value.since, after: Self.countingTime) }) {
            counts = counts.filter { !isOld($0.value.since, after: Self.countingTime) }
            pendingRevision &+= 1
        }
        guard !fixes.isEmpty else { return }
        fixes.removeAll { isOld($0.time, after: Self.lifetime) }
        if let waiting = undoAwaitingNextKey, !fixes.contains(where: { $0.id == waiting.id }) {
            undoAwaitingNextKey = nil
        }
        if let watch = wordEndWatch, !fixes.contains(where: { $0.id == watch.id }) {
            wordEndWatch = nil
        }
    }

    // MARK: - Counting

    /// The word to learn when a change of `original` into `replacement` is rejected, in the form
    /// the dictionary keeps it in (`PersonalWords.dictionaryForm`).
    /// Nil for the changes that are never learned: a single letter, a pair of words, and a change
    /// of capital letters only ("i" to "I", the start of a sentence, the Caps Lock repair). Nil
    /// also for what is not a word: only letters, with apostrophes or hyphens, and not longer than
    /// `longestWord`, so that an address, a path or a key is never saved. A suggestion must also
    /// put one word in the place of one; an instant fix may have split the word in two.
    static func learnableWord(original: String, replacement: String, fromAnInstantFix: Bool) -> String? {
        guard original.count >= 2,
              original.count <= longestWord,
              original.contains(where: { $0.isLetter }),
              original.allSatisfy({ $0.isLetter || $0 == "'" || $0 == "\u{2019}" || $0 == "-" }),
              !replacement.isEmpty,
              fromAnInstantFix || !replacement.contains(where: { $0.isWhitespace }),
              original.lowercased() != replacement.lowercased()
        else { return nil }
        // The instant fixer changes a word with capitals inside only to repair Caps Lock
        // ("WHA" to "What"). That is not a word of the person's own.
        if fromAnInstantFix, original.dropFirst().contains(where: { $0.isUppercase }) { return nil }
        return PersonalWords.dictionaryForm(of: original)
    }

    private mutating func count(_ fix: Fix, weight: Int, weak: Bool = false, now: Date) -> Outcome? {
        guard weight > 0 else { return nil }
        guard fix.mayBeLearned, let word = Self.learnableWord(
            original: fix.original,
            replacement: fix.replacement,
            fromAnInstantFix: true
        ) else {
            // Never learned. A clear rejection still keeps the change away until WriteRight
            // quits, as Delete always did.
            return weight >= Self.fullRejection ? .ignoreUntilQuit(fix.original) : nil
        }
        return add(weight, weak: weak, to: word, sentence: nil, now: now)
    }

    private mutating func add(_ weight: Int, weak: Bool = false, to word: String, sentence: Int?, now: Date) -> Outcome? {
        var count = counts[word] ?? Count(since: now)
        let needed = Self.rejectionNeeded(for: word)
        count.tally.points += weight
        if weak {
            count.tally.weakPoints += weight
        }
        pendingRevision &+= 1
        if count.tally.points >= needed, count.tally.points > count.tally.weakPoints {
            counts[word] = nil
            return .learn(word)
        }
        if count.tally.points == count.tally.weakPoints, count.tally.points >= needed {
            // Nothing but Return right after Delete: these wait for a rejection of another kind
            // and do not pile up.
            count.tally = Tally(points: needed - Self.halfRejection, weakPoints: needed - Self.halfRejection)
        }
        if let sentence {
            count.sentences.insert(sentence)
        }
        useCounter += 1
        count.lastUse = useCounter
        counts[word] = count
        if counts.count > Self.countedWordsCapacity,
           let oldest = counts.min(by: { $0.value.lastUse < $1.value.lastUse })?.key
        {
            counts[oldest] = nil
        }
        return nil
    }

    private mutating func setTally(_ tally: Tally, for word: String, now: Date) {
        pendingRevision &+= 1
        guard tally.points > 0 else {
            counts[word] = nil
            return
        }
        var count = counts[word] ?? Count(since: now)
        count.tally = tally
        useCounter += 1
        count.lastUse = useCounter
        counts[word] = count
    }

    /// A place in a text: the fingerprint of the words in front of it, however they are spaced.
    ///
    /// What is read from a field is a window that ends at the caret, and the same word is asked about with nothing behind it and with one
    /// or two words behind it (`SecondLook`). So only so much of the text counts as is there each time: where the window begins must not
    /// decide whether a place is recognised.
    static func place(after front: some StringProtocol) -> Int {
        let near = String(decoding: Array(front.utf16.suffix(lengthOfAPlace)), as: UTF16.self)
        return fingerprint(near.split(whereSeparator: { $0.isWhitespace }).joined(separator: " "))
    }

    /// In UTF-16 units, as the window is measured: of its 240 (`AccessibilityContext.caretContext`) up to `SecondLook.furthestBack` stand
    /// behind the word, and the word itself.
    static let lengthOfAPlace = 150

    /// How many of the words of `text` hold a letter or a digit.
    private static func realWordCount(in text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace })
            .filter { $0.contains(where: { $0.isLetter || $0.isNumber }) }
            .count
    }

    /// A number that stands for a piece of text while WriteRight runs. It is different in every
    /// run of the app, and the text cannot be read back from it.
    static func fingerprint(_ text: String) -> Int {
        var hasher = Hasher()
        hasher.combine(text)
        return hasher.finalize()
    }
}
