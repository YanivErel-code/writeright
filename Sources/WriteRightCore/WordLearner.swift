import AppKit
import Foundation

/// Learns the words the person does not want changed.
///
/// When a change WriteRight made to a word is rejected (see `RejectionMemory` for what counts),
/// the word goes into the personal dictionary, marked as learned, and the person is told once.
/// Every path that changes text already leaves the words of that dictionary alone, in every shape
/// they are typed in (`PersonalWords`): the instant fixer (`FastTypoCorrector`), which also cleans
/// a sentence before it is proofread, and the check of the model's answer (`GrammarGuard`). So
/// nothing else has to know about learned words. Removing the word in the Dictionary tab un-learns it.
///
/// A rejection that was not enough to learn a word is kept in the settings until the next one
/// (`AppSettings.pendingRejections`), so that quitting WriteRight does not start the count again.
///
/// The key listener calls this at a few points and decides nothing itself.
public final class WordLearner {
    /// A short message for the person: a word was learned, that was taken back, or a word was
    /// left as typed. Set by the app.
    public var onNotice: ((String) -> Void)?

    public private(set) var memory: RejectionMemory
    /// `memory.pendingRevision` as it was when the pending rejections were last stored.
    private var storedRevision: Int

    private let settings: AppSettings
    private let corrector: FastTypoCorrector
    private let isKnownWord: (String) -> Bool
    /// The line that could not be compared with the screen (`noteLineNotSeenOnScreen`).
    private var unseenLine: (app: String, run: Int, length: Int)?
    /// The place behind the word that Return fixed last (`RejectionMemory.place`). Typed the same once more, in the same place, it was meant so.
    private var lineFixedByReturn: Int?
    /// The apps in which that happened since WriteRight started: terminals that do not let other
    /// apps read their text. There are only a handful of such apps.
    private var appsThatCannotBeRead: Set<String> = []

    /// - Parameter isKnownWord: true for a word of the ordinary dictionary. Dismissing a suggestion
    ///   never teaches such a word.
    public init(
        settings: AppSettings,
        corrector: FastTypoCorrector,
        isKnownWord: @escaping (String) -> Bool = WordLearner.macOSDictionaryKnows
    ) {
        self.settings = settings
        self.corrector = corrector
        self.isKnownWord = isKnownWord
        self.memory = RejectionMemory(pending: settings.pendingRejections)
        self.storedRevision = memory.pendingRevision
    }

    public static func learnedNotice(for word: String) -> String {
        "Will not change “\(word)” again"
    }

    public static func takenBackNotice(for word: String) -> String {
        "Will correct “\(word)” again"
    }

    public static func leftAsTypedNotice(for word: String) -> String {
        "Left “\(word)” as typed"
    }

    /// True while the character of the next key matters (see `RejectionMemory.Key.classify`).
    public var awaitsNextKey: Bool { memory.awaitsNextKey }

    // MARK: - Called by the key listener

    /// The decision about the word that was just finished, once it is known that `text` may be
    /// corrected (the last step of `LiveCorrectionSteps`).
    ///
    /// A word the person put back in this place is left alone before the fixer is asked. The fixer
    /// may put its question to the local model, which costs a moment and is not needed then; and
    /// whether the model answers this time must not decide whether the rejection is noticed. Every
    /// other fix, whoever chose it and however long that took, is seen here before it is typed.
    /// - Parameter fixer: the instant fixer's answer for `text`.
    public func decide(
        on text: String,
        buffer: KeystrokeBuffer,
        now: Date = Date(),
        fixer: () -> (oldLength: Int, original: String, replacement: String)?
    ) -> (oldLength: Int, original: String, replacement: String)? {
        corrector.debugWord?.reads(text)
        if leavesAsPutBack(text, buffer: buffer, now: now) || memory.isLeftInTheSentence(atTheEndOf: text) { return nil }
        guard let span = fixer(), allowsFix(span, computedFrom: text, buffer: buffer, now: now) else { return nil }
        return span
    }

    /// The same for a word behind which more was typed since (`SecondLook`). `text` and `buffer` are as they were at the end of that word.
    func decideEarlier(
        on text: String,
        buffer: KeystrokeBuffer,
        typedSince: Int,
        now: Date,
        fixer: () -> (oldLength: Int, original: String, replacement: String)?
    ) -> (oldLength: Int, original: String, replacement: String)? {
        earlier(by: typedSince) {
            decide(on: text, buffer: buffer, now: now) { memory.cameBack(atTheEndOf: text, in: buffer.appBundleId) ? nil : fixer() }
        }
    }

    /// Runs `decide` for the line as it was `typedSince` characters ago. A line that could not be compared with the screen is the same
    /// line there. (`WordBeforeAMark` needs it as well.)
    public func earlier<Found>(by typedSince: Int, _ decide: () -> Found) -> Found {
        if let unseen = unseenLine { unseenLine = (unseen.app, unseen.run, unseen.length - typedSince) }
        defer { if let unseen = unseenLine { unseenLine = (unseen.app, unseen.run, unseen.length + typedSince) } }
        return decide()
    }

    /// The same for the word in front of Return (`WordBeforeReturn`), after that key was noted. A word the person put back is left alone
    /// before the fixer is asked, and a fix that is made is not remembered: the line is gone, and nobody can reject it there.
    public func decideBeforeReturn(
        on text: String,
        fixer: () -> (oldLength: Int, original: String, replacement: String)?
    ) -> (oldLength: Int, original: String, replacement: String)? {
        unseenLine = nil
        corrector.debugWord?.reads(text)
        let line = RejectionMemory.place(after: text)
        guard line != lineFixedByReturn, !memory.wordCameBack(atTheEndOf: text), let span = fixer() else { return nil }
        lineFixedByReturn = line
        return span
    }

    /// A second look changed a word with more behind it: see `RejectionMemory.wordInFrontChanged`.
    func wordInFrontChanged(_ fix: LiveFix, in text: String, buffer: KeystrokeBuffer) {
        memory.wordInFrontChanged(fix, in: text, buffer: buffer)
    }

    /// Whether `word` is to stay behind `front` as it was typed: see `RejectionMemory.cameBack`.
    public func cameBack(_ word: String, after front: String, in app: String) -> Bool {
        memory.cameBack(word, after: front, in: app)
    }

    /// A sure fix of the sentence is about to be made (`SentenceByItself`). `buffer`: as it is before it.
    public func noteSentenceFix(_ fix: SentenceByItself.Fix, buffer: KeystrokeBuffer, now: Date = Date()) {
        memory.noteSentenceFix(fix, buffer: buffer, now: now)
    }

    /// Delete was pressed right after it. Its words stay there as they were typed, and a word nobody knows counts as with a suggestion that
    /// is dismissed.
    /// - Parameter buffer: as it was before the fix.
    public func noteSentenceUndo(_ fix: SentenceByItself.Fix, buffer: KeystrokeBuffer, now: Date = Date()) {
        memory.noteSentenceUndo(fix, buffer: buffer, now: now)
        let front = String(buffer.text.dropLast(fix.keys.original.count))
        noteDismissal(original: front + fix.keys.word, corrected: front + fix.keys.meant, from: buffer.appBundleId, now: now)
    }

    /// True when the word at the end of `text` stands where the person put it back.
    private func leavesAsPutBack(_ text: String, buffer: KeystrokeBuffer, now: Date) -> Bool {
        guard let review = memory.reviewWordPutBack(in: text, buffer: buffer, now: now) else { return false }
        act(on: review.outcome, source: .putBack, now: now)
        return true
    }

    /// Right before an instant fix is typed. False: leave the word as it is, because the person
    /// put it back in this very place.
    /// - Parameter text: the text the fix was computed from (see `RejectionMemory.review`).
    public func allowsFix(
        _ span: (oldLength: Int, original: String, replacement: String),
        computedFrom text: String,
        buffer: KeystrokeBuffer,
        now: Date = Date()
    ) -> Bool {
        let unseen = unseenLine.map {
            $0.app == buffer.appBundleId && $0.run == buffer.typingRun && $0.length == buffer.text.count
        } ?? false
        unseenLine = nil
        let review = memory.review(
            original: span.original,
            replacement: span.replacement,
            text: text,
            buffer: buffer,
            mayBeLearned: !unseen,
            now: now
        )
        act(on: review.outcome, source: .putBack, now: now)
        if !review.fixAllowed {
            // The word stays as typed, so a Caps Lock repair that was about to start did not.
            corrector.resetCapsLockStreak()
        }
        return review.fixAllowed
    }

    /// The line typed in a terminal is about to be changed although it could not be compared
    /// with what the terminal shows, because the terminal does not let other apps read its text.
    /// It may have been typed at a prompt that hides its input. Nothing of such a line is ever
    /// learned: learning saves a word and shows it in a message.
    public func noteLineNotSeenOnScreen(buffer: KeystrokeBuffer) {
        unseenLine = (buffer.appBundleId, buffer.typingRun, buffer.text.count)
        if appsThatCannotBeRead.count < 32 {
            appsThatCannotBeRead.insert(buffer.appBundleId)
        }
    }

    /// Delete was pressed right after an instant fix, and the key listener is putting the typed
    /// word back.
    public func noteUndo(original: String, replacement: String, buffer: KeystrokeBuffer, now: Date = Date()) {
        corrector.resetCapsLockStreak()
        memory.noteUndo(original: original, replacement: replacement, buffer: buffer, now: now)
    }

    /// What a check of the sentence leaves alone besides the words of the dictionary, in the
    /// form the dictionary keeps words in: the word Delete has just put back. The check that
    /// follows Delete is there for the rest of the sentence. What this word is, the next key says.
    public func wordsJustPutBack(in buffer: KeystrokeBuffer) -> Set<String> {
        let putBack = memory.wordJustPutBack(in: buffer) ?? ""
        // A repair of Caps Lock changes two words at once.
        return Set(putBack.split(whereSeparator: { $0.isWhitespace }).map { PersonalWords.dictionaryForm(of: String($0)) })
    }

    /// Every key press, before the key listener handles it.
    public func noteKey(_ key: RejectionMemory.Key, buffer: KeystrokeBuffer, now: Date = Date()) {
        act(on: memory.noteKey(key, buffer: buffer, now: now), source: .putBack, now: now)
    }

    /// Dismiss was pressed on the suggestion for a sentence.
    /// - Parameter app: the app the sentence was typed in. A sentence from a terminal that cannot
    ///   be read teaches nothing, like everything else typed there.
    public func noteDismissal(original: String, corrected: String, from app: String? = nil, now: Date = Date()) {
        if let app, appsThatCannotBeRead.contains(app) { return }
        let outcome = memory.noteDismissal(
            original: original,
            corrected: corrected,
            isKnownWord: isKnownWord,
            now: now
        )
        act(on: outcome, source: .dismissed, now: now)
    }

    /// Called regularly: drops what is too old, and everything recent while secure keyboard entry
    /// is on.
    public func tidy(secureInputOn: Bool, now: Date = Date()) {
        if secureInputOn {
            forgetRecent()
        } else {
            memory.forgetOld(now: now)
        }
        if !settings.liveTypoAutoCorrect { corrector.forgetUnknownWords() }
        storePendingRejections()
    }

    /// - Parameter butNotWhatWasPutBack: see `RejectionMemory.forgetRecent`.
    public func forgetRecent(butNotWhatWasPutBack: Bool = false) {
        memory.forgetRecent(butNotWhatWasPutBack: butNotWhatWasPutBack)
        lineFixedByReturn = nil
        corrector.forgetUnknownWords()
    }

    // MARK: -

    private func act(on outcome: RejectionMemory.Outcome?, source: LearnedWord.Source, now: Date) {
        defer { storePendingRejections() }
        switch outcome {
        case .learn(let word):
            if settings.learnWord(word, source: source, at: now) {
                onNotice?(Self.learnedNotice(for: word))
            }
        case .ignoreUntilQuit(let text):
            corrector.ignoreForSession(text)
        case .takeBack(let word):
            if settings.unlearnWord(word) {
                onNotice?(Self.takenBackNotice(for: word))
            }
        case .leftAsTyped(let word):
            onNotice?(Self.leftAsTypedNotice(for: word))
        case nil:
            break
        }
    }

    /// Writes the rejections that still wait for a second one to the settings, when they changed.
    private func storePendingRejections() {
        guard memory.pendingRevision != storedRevision else { return }
        storedRevision = memory.pendingRevision
        settings.pendingRejections = memory.pending
    }

    /// True when the macOS spelling dictionary knows the word. Main thread only, like every use of
    /// the spell checker in this app.
    public static func macOSDictionaryKnows(_ word: String) -> Bool {
        NSSpellChecker.shared.checkSpelling(
            of: word,
            startingAt: 0,
            language: "en_US",
            wrap: false,
            inSpellDocumentWithTag: 0,
            wordCount: nil
        ).location == NSNotFound
    }
}
