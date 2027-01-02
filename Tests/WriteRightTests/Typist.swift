import XCTest
@testable import WriteRightCore

/// Stands in for the key listener. It types into the real `KeystrokeBuffer`, `FastTypoCorrector`,
/// `AppSettings` and `WordLearner`, and follows `EventTapController.handleEvent` branch by branch,
/// with key codes and modifier keys: the learner sees every key first, a shortcut, an arrow key,
/// Tab and Option-Delete make the buffer lose track, a fix is asked about right before it is made,
/// and Delete within four seconds of a fix puts the typed word back (also with Option held, as
/// in the app).
///
/// Left out is what cannot run in a test: the event tap, the keys sent to the other app, and the
/// Accessibility read. In its place `field` holds what stands in the text field in front of the
/// caret, which is what that read returns.
final class Typist {
    private(set) var app: String
    let settings: AppSettings
    let corrector = FastTypoCorrector()
    let learner: WordLearner
    /// Asked about words that were left, when there is one.
    var secondLook: SecondLook?
    private(set) var buffer: KeystrokeBuffer
    /// Puts in what is sure of the sentence, when there is somebody to ask (`sentences`).
    let byItself = SentenceByItself()
    /// What the check of the sentence answers. Nil: there is none.
    var sentences: ((String) -> GrammarCheckResult?)?
    var limits = SureFixes(limits: Dictionary(uniqueKeysWithValues: GrammarGuard.ChangeClass.allCases.map { ($0, .init(0.9, 0.9, 0.9, beforeReturn: 0.9)) }))
    /// So many letters of the next word are typed before the answer comes.
    var lettersUntilTheAnswer = 0
    /// What the check was asked about.
    private(set) var asked: [String] = []
    private var openQuestion: (typed: String, letters: Int)?
    private var lineWasEdited = false
    private var lastSentenceFix: SentenceByItself.Fix?
    /// The text in front of the caret.
    var field = ""
    /// The messages shown to the person.
    private(set) var notices: [String] = []
    /// Every instant fix that was made, as "typed>changed".
    private(set) var fixes: [String] = []
    /// False for a terminal that does not let other apps read what it shows.
    var terminalShowsItsText = true
    /// What such a terminal shows when `field` was typed there. (As a rule just that.)
    var screen: (_ typed: String) -> String = { $0 }
    /// How fast the program in such a terminal takes keys.
    var pace = KeyPace.oneByOne(inPieces: false)
    private var keyPace: KeyPace { buffer.isTerminalApp ? pace : isMadeForIPad ? .appForIPad : .app }
    /// The app was made for the iPad: Return waits there until the keys of a fix are in the text.
    var isMadeForIPad = false
    /// The field offers a list to choose from (`AccessibilityContext.CaretContext.offersAList`).
    var offersAList = false
    /// False for a field of one line, where no capital is wanted at the start.
    var isMultiLine = true
    /// False while an input method (Japanese, Chinese, Korean...) is active.
    var plainKeyboardLayout = true
    /// True: the decision about the next fix takes longer than a key waits, and the word stays as typed.
    var nextFixComesTooLate = false
    /// The app in front is paused, WriteRight is, or secure keyboard entry is on: no key is looked at.
    var isLeftAlone = false
    /// False for a field that takes text and does not tell other apps which.
    var fieldCanBeRead = true
    /// What can be read in the field when `field` was typed there: dots, where it takes a password.
    var shows: (_ typed: String) -> String = { $0 }
    var debug: DebugLog?
    private(set) var now = Date(timeIntervalSinceReferenceDate: 820_000_000)
    private var lastFix: (original: String, corrected: String, delimiter: String, time: Date, app: String)?
    /// What the keys of the last fix took back and typed.
    private(set) var lastKeys: (back: String, typed: String)?

    private static let delimiters: Set<String> = [" ", ".", ",", "?", "!", ";", ":"]
    private static let navigationKeys: Set<Int64> = [115, 116, 119, 121, 123, 124, 125, 126]

    /// - Parameter knowsWord: stands in for the macOS dictionary, which differs from Mac to Mac.
    ///   Pass `WordLearner.macOSDictionaryKnows` to use the real one.
    init(
        settings: AppSettings,
        app: String = "com.example.notes",
        knowsWord: @escaping (String) -> Bool = { ["setting", "their", "home"].contains($0) }
    ) {
        self.app = app
        self.settings = settings
        self.buffer = KeystrokeBuffer(appBundleId: app)
        self.learner = WordLearner(settings: settings, corrector: corrector, isKnownWord: knowsWord)
        learner.onNotice = { [unowned self] in self.notices.append($0) }
        byItself.onLeft = { [unowned self] in self.debug?.byItself($0, $1, leftBecause: $2) }
    }

    var learned: [String] { settings.learnedWords.keys.sorted() }

    func wait(_ seconds: TimeInterval) {
        now += seconds
        // The timer of the app.
        learner.tidy(secureInputOn: false, now: now)
    }

    /// Time that goes by while a key is being handled: the local model is asked. No timer runs then.
    func theModelTakes(_ seconds: TimeInterval) {
        now += seconds
    }

    // MARK: - Keys

    func type(_ text: String) {
        for character in text {
            keyDown(keyCode: 0, typed: String(character))
        }
    }

    /// Delete; with `option` it takes the whole word in front of the caret.
    func delete(_ times: Int = 1, option: Bool = false) {
        for _ in 0..<times {
            keyDown(keyCode: 51, typed: "\u{7F}", option: option)
        }
    }

    /// What was sent or stands in the line above, as it was when Return went on.
    private(set) var lastLine = ""

    func pressReturn(sendsTheMessage: Bool = false, command: Bool = false) {
        keyDown(keyCode: 36, typed: "\r", command: command)
        lastLine = field.components(separatedBy: "\n").last ?? ""
        field = sendsTheMessage ? "" : field + "\n"
    }

    func tab() {
        keyDown(keyCode: 48, typed: "\t")
    }

    func escape() {
        keyDown(keyCode: 53, typed: "\u{1B}")
    }

    /// An arrow key. `caretAfter` is the text in front of the caret afterwards.
    func arrow(caretAfter text: String? = nil) {
        keyDown(keyCode: 123, typed: nil)
        if let text { field = text }
    }

    /// A shortcut with Command (undo by default). `fieldAfter` is what stands in front of the caret then.
    func shortcut(keyCode: Int64 = 6, fieldAfter text: String? = nil) {
        keyDown(keyCode: keyCode, typed: "z", command: true)
        if let text { field = text }
    }

    /// A click into the text: the keystroke buffer starts again. `caretAfter` is the text that
    /// stands in front of the caret from then on.
    func click(caretAfter text: String? = nil) {
        buffer.reset(appBundleId: app)
        lastFix = nil
        anotherTextBegins()
        if let text { field = text }
    }

    /// Another app comes to the front with the mouse: no key is seen for it.
    func switchApp(to other: String, field text: String = "") {
        app = other
        anotherTextBegins()
        field = text
    }

    /// The timer that looks for secure keyboard entry.
    func secureInputStarts() {
        learner.tidy(secureInputOn: true, now: now)
    }

    /// One key press, handled in the order of `EventTapController.handleEvent`.
    func keyDown(keyCode: Int64, typed: String?, command: Bool = false, control: Bool = false, option: Bool = false) {
        if isLeftAlone { return field += typed ?? "" }
        if buffer.appBundleId != app {
            buffer.reset(appBundleId: app)
        }
        // `WordLearner.noteKeyDown`: the character is read only while it matters, and never with
        // an input method active.
        let key: RejectionMemory.Key
        if learner.awaitsNextKey && !plainKeyboardLayout {
            key = .other
        } else {
            key = .classify(
                keyCode: keyCode,
                command: command,
                control: control,
                option: option,
                typed: learner.awaitsNextKey ? typed : nil
            )
        }
        learner.noteKey(key, buffer: buffer, now: now)

        // Only a letter leaves the question about the sentence standing
        if keyCode != 0 || command || control || Self.delimiters.contains(typed ?? "") { openQuestion = nil }

        if keyCode == 53 { // Escape is passed through; the last fix is not forgotten, but in a terminal
            if buffer.isTerminalApp, !buffer.text.isEmpty {
                invalidateTypedText()
                lastFix = nil
                lineWasEdited = true
            }
            return
        }

        if command || control {
            if buffer.isTerminalApp {
                if control && !command && (keyCode == 8 || keyCode == 32) {
                    buffer.startFreshLine()
                } else {
                    buffer.invalidateLine()
                }
            } else {
                buffer.reset(appBundleId: app)
            }
            lastFix = nil
            lineWasEdited = true
            if buffer.isTerminalApp && control && !command && (keyCode == 8 || keyCode == 32) { anotherTextBegins() }
            return
        }

        if Self.navigationKeys.contains(keyCode) || keyCode == 117 {
            invalidateTypedText()
            lastFix = nil
            lineWasEdited = true
            return
        }

        if keyCode == 36 || keyCode == 76 || keyCode == 48 {
            if keyCode == 48 {
                if buffer.isTerminalApp { buffer.invalidateLine() } else { buffer.reset(appBundleId: app) }
            } else {
                let line = buffer.text
                let span = settings.liveTypoAutoCorrect ? correctionBeforeReturn() : nil
                let sentence = sentenceFixBeforeReturn(after: span)
                if let whole = sentence?.whole ?? span {
                    if let span { make(span, delimiter: "") }
                    if let sentence {
                        tell(sentence.fix)
                        make(sentence.fix.keys, delimiter: "", ofTheSentence: true)
                        byItself.noteChangedByReturn(line)
                    }
                    lastKeys = (whole.original, whole.replacement)
                }
                debug?.wordStays()
                byItself.lineEnded()
                lineWasEdited = false
                buffer.submitLine()
            }
            corrector.resetCapsLockStreak()
            lastFix = nil
            return
        }

        if keyCode == 51 {
            if let last = lastFix, last.app == app, now.timeIntervalSince(last.time) < 4.0 {
                // Right after a fix: the typed word comes back.
                lastFix = nil
                debug?.putBack(last.corrected, last.original)
                let toDrop = last.corrected.count + last.delimiter.count
                if let fix = lastSentenceFix {
                    lastSentenceFix = nil
                    var before = buffer
                    before.replaceTrailingWord(oldLength: toDrop, with: fix.keys.word, delimiter: fix.keys.behind)
                    learner.noteSentenceUndo(fix, buffer: before, now: now)
                } else {
                    learner.noteUndo(original: last.original, replacement: last.corrected, buffer: buffer, now: now)
                }
                buffer.replaceTrailingWord(oldLength: toDrop, with: last.original, delimiter: last.delimiter)
                field.removeLast(min(toDrop, field.count))
                field += last.original + last.delimiter
                return
            }
            lastFix = nil
            if option {
                invalidateTypedText()
                // What Option-Delete does in a text field: the spaces and the word in front go.
                while field.last?.isWhitespace == true { field.removeLast() }
                while let last = field.last, !last.isWhitespace { field.removeLast() }
            } else {
                buffer.handleBackspace()
                if !field.isEmpty { field.removeLast() }
            }
            return
        }

        if !plainKeyboardLayout {
            buffer.reset(appBundleId: app)
            lastFix = nil
            if let typed { field += typed }
            return
        }

        guard let typed, !typed.isEmpty else { return }
        if typed.unicodeScalars.allSatisfy({ $0.value < 32 || $0.value == 127 || (0xF700...0xF8FF).contains($0.value) }) {
            return
        }

        if Self.delimiters.contains(typed), settings.liveTypoAutoCorrect, let fix = liveCorrection(afterDelimiter: typed) {
            if nextFixComesTooLate {
                // `EventTapController.correctionCameTooLate`, and then the key is reported once more.
                nextFixComesTooLate = false
                debug?.left(.tookTooLong)
                learner.forgetRecent(butNotWhatWasPutBack: true)
                learner.noteKey(key, buffer: buffer, now: now)
                lastFix = nil
                buffer.append(typed)
                field += typed
                return
            }
            lastFix = (fix.word, fix.meant, fix.behind + typed, now, app)
            lastSentenceFix = nil
            make(fix, delimiter: typed)
            askAboutTheSentence(after: typed)
            return
        }
        if Self.delimiters.contains(typed), typed == " " || !buffer.isTerminalApp, let fix = sentenceFixBetweenWords() {
            note(fix, delimiter: typed)
            askAboutTheSentence(after: typed)
            return
        }
        if Self.delimiters.contains(typed) { debug?.wordStays() }
        lastFix = nil
        buffer.append(typed)
        field += typed
        if Self.delimiters.contains(typed) {
            askAboutTheSentence(after: typed)
        } else if let question = openQuestion {
            openQuestion = (question.typed, question.letters - 1)
            if question.letters <= 1 { theAnswerComes() }
        }
    }

    // MARK: - The sentence, as in `EventTapController`

    private func anotherTextBegins() {
        lineWasEdited = false
        openQuestion = nil
        byItself.forget()
    }

    private func mayFixTheSentence(guardsCommands: Bool) -> Bool {
        sentences != nil && settings.fixesGrammarAsYouType && settings.floatingGrammarPill && plainKeyboardLayout && !buffer.lineTainted && !lineWasEdited
            && buffer.commandGuardReason(guardEnabled: guardsCommands) == nil && (settings.autoCorrectInCodeEditors || !AppSettings.isCodeEditor(app))
    }

    private func textToFix() -> String? {
        guard buffer.isTerminalApp else {
            guard fieldCanBeRead else { return nil }
            debug?.fieldShows(shows(field))
            return String(shows(field).suffix(800))
        }
        if case .open = terminalGate(buffer.text) { return buffer.text }
        return nil
    }

    private func askAboutTheSentence(after typed: String) {
        if lineWasEdited, sentences != nil, !buffer.isTerminalApp, buffer.text.split(whereSeparator: \.isWhitespace).count < 3,
           let front = textToFix(), front.count < 800, SentenceByItself.isAllTyped(front, typed: buffer.text, key: typed)
        {
            anotherTextBegins()
        }
        guard typed == " " || !buffer.isTerminalApp, mayFixTheSentence(guardsCommands: settings.smartTerminalCommandGuard) else { return }
        openQuestion = (buffer.text, lettersUntilTheAnswer)
        if lettersUntilTheAnswer == 0 { theAnswerComes() }
    }

    private func theAnswerComes() {
        guard let question = openQuestion, let front = textToFix() else { return }
        openQuestion = nil
        let since = buffer.text.dropFirst(question.typed.count)
        guard front.hasSuffix(since),
              let text = SentenceByItself.sentence(atTheEndOf: String(front.dropLast(since.count)), typed: question.typed, isWhole: front.count < 800),
              SentenceByItself.isASentence(text)
        else { return }
        asked.append(text)
        byItself.remember(sentences?(text), about: text)
        byItself.tellsWhatStays(limits)
        if since.isEmpty, let fix = sentenceFixBetweenWords() { note(fix, delimiter: "") }
    }

    private func sentenceFixBetweenWords() -> SentenceByItself.Fix? {
        guard byItself.hasAFix(limits), mayFixTheSentence(guardsCommands: settings.smartTerminalCommandGuard), let text = textToFix() else { return nil }
        return sentenceFix(in: text, typed: buffer, at: .betweenWords)
    }

    private func sentenceFix(in text: String, typed: KeystrokeBuffer, at moment: SentenceByItself.Moment) -> SentenceByItself.Fix? {
        byItself.fix(in: text, buffer: typed, limits: limits, at: moment, pace: keyPace, cameBack: { learner.cameBack($0, after: $1, in: app) })
    }

    private func note(_ fix: SentenceByItself.Fix, delimiter: String) {
        lastFix = (fix.keys.word, fix.keys.meant, fix.keys.behind + delimiter, now, app)
        lastSentenceFix = fix
        learner.noteSentenceFix(fix, buffer: buffer, now: now)
        tell(fix)
        make(fix.keys, delimiter: delimiter, ofTheSentence: true)
        byItself.noteMade()
    }

    private func tell(_ fix: SentenceByItself.Fix) {
        debug?.wordStays()
        for step in fix.steps { debug?.byItself(step.word, step.meant) }
    }

    private func sentenceFixBeforeReturn(after span: LiveFix?) -> (fix: SentenceByItself.Fix, whole: LiveFix)? {
        guard !offersAList, buffer.wordCount > 1, mayFixTheSentence(guardsCommands: true), let front = textToFix() else { return nil }
        var text = front, typed = buffer
        if let span {
            text = String(text.dropLast(span.original.count)) + span.replacement
            typed.replaceTrailingWord(oldLength: span.original.count, with: span.replacement, delimiter: "")
        }
        guard let sentence = SentenceByItself.sentence(atTheEndOf: text, typed: typed.text, isWhole: front.count < 800) else { return nil }
        if SentenceByItself.isASentence(sentence) {
            asked.append(sentence)
            byItself.remember(sentences?(sentence), about: sentence)
        }
        guard let fix = sentenceFix(in: text, typed: typed, at: .beforeReturn) else { return nil }
        let whole = span.map { LiveFix.both($0, fix.keys, in: front) } ?? fix.keys
        return SentenceByItself.isShortEnough(whole, at: keyPace, .beforeReturn) ? (fix, whole) : nil
    }

    /// `EventTapController.noteLiveFix`, and the keys of the fix.
    private func make(_ fix: LiveFix, delimiter: String, ofTheSentence: Bool = false) {
        if !ofTheSentence { debug?.fixed(fix) }
        fixes.append("\(fix.word)>\(fix.meant)")
        if buffer.text.hasSuffix(fix.original) {
            buffer.replaceTrailingWord(oldLength: fix.original.count, with: fix.replacement, delimiter: delimiter)
        } else {
            buffer.reset(appBundleId: app)
            buffer.append(fix.replacement + delimiter)
        }
        lastKeys = (fix.original, fix.replacement)
        field.removeLast(min(fix.original.count, field.count))
        field += fix.replacement + delimiter
    }

    private func invalidateTypedText() {
        if buffer.isTerminalApp {
            buffer.invalidateLine()
        } else {
            buffer.reset(appBundleId: app)
        }
        buffer.markCursorMoved()
        corrector.resetCapsLockStreak()
    }

    /// `EventTapController.liveCorrection`, without its Accessibility read: the same steps in the
    /// same order.
    private func liveCorrection(afterDelimiter delimiter: String) -> LiveFix? {
        if buffer.isTerminalApp && delimiter != " " { return nil }
        if delimiter == ".", (buffer.trailingToken?.count ?? 0) <= 1 { return nil }
        let dictionary = settings.personalDictionary
        let inTerminal = buffer.isTerminalApp
        let last = WordBeforeAMark(endOf: buffer), typedText = last.typed.text
        let streakBefore = corrector.capsLockStreakActive
        debug?.word(typedText, endedBy: delimiter, fixer: corrector)
        if let reason = buffer.commandGuardReason(guardEnabled: settings.smartTerminalCommandGuard) { debug?.left("\(reason)") }
        let lettersSettleAFirstWord = FastTypoCorrector.lettersSettleAFirstWord(
            before: last.marks.isEmpty ? delimiter : String(last.marks.prefix(1)), isLookedAtAgain: secondLook?.isReady == true
        )

        let outcome: LiveCorrectionSteps.Outcome<LiveFix, String> =
            LiveCorrectionSteps.run(
                heldBackHere: buffer.commandGuardReason(guardEnabled: settings.smartTerminalCommandGuard).map { "\($0)" },
                wouldFix: {
                    corrector.wouldCorrectTrailingSpan(
                        in: typedText, allowFieldStartCapitalization: false, personalDictionary: dictionary
                    )
                },
                firstLook: {
                    corrector.mayCorrectTrailingSpan(
                        in: typedText, allowFieldStartCapitalization: !inTerminal, personalDictionary: dictionary,
                        lettersSettleAFirstWord: lettersSettleAFirstWord
                    ) || mayTakeASecondLook(in: typedText)
                },
                gate: {
                    inTerminal ? terminalGate(typedText) : editableFieldGate()
                },
                decide: { (allowed: (text: String, fieldStartCapital: Bool)) in
                    learner.earlier(by: last.marks.count) {
                        learner.decide(on: allowed.text, buffer: last.typed, now: now) {
                            corrector.correctTrailingSpan(
                                in: allowed.text,
                                allowFieldStartCapitalization: allowed.fieldStartCapital,
                                personalDictionary: dictionary,
                                resumingCapsLockStreak: streakBefore,
                                lettersSettleAFirstWord: lettersSettleAFirstWord
                            )
                        }.map { LiveFix($0, behind: last.marks) } ?? secondLook(in: allowed.text, upTo: last)
                    }
                }
            )
        if case .heldBack(let reason) = outcome { debug?.left(reason) }
        guard case .fix(let fix) = outcome else { return nil }
        return fix
    }

    /// `EventTapController.correctionBeforeReturn`, in the same way.
    private func correctionBeforeReturn() -> LiveFix? {
        guard plainKeyboardLayout else { return nil }
        let last = WordBeforeAMark(endOf: buffer)
        let dictionary = settings.personalDictionary, typedText = last.typed.text, inTerminal = buffer.isTerminalApp
        if inTerminal && !WordBeforeReturn.mayBeFixed(in: typedText) { return nil }
        debug?.word(typedText, endedBy: "\r", fixer: corrector)
        let mayFix = { [corrector] in corrector.mayFixBeforeReturn(in: typedText, personalDictionary: dictionary) }
        let outcome: LiveCorrectionSteps.Outcome<LiveFix, String> =
            LiveCorrectionSteps.run(
                heldBackHere: buffer.commandGuardReason(guardEnabled: true).map { "\($0)" },
                wouldFix: mayFix,
                firstLook: { mayFix() || mayTakeASecondLook(in: typedText) },
                gate: { inTerminal ? terminalGate(typedText) : editableFieldGate() },
                decide: { (allowed: (text: String, fieldStartCapital: Bool)) in
                    offersAList ? debug?.returnMayChoose(behind: allowed.text) : learner.decideBeforeReturn(on: allowed.text) {
                        corrector.fixBeforeReturn(in: allowed.text, personalDictionary: dictionary)
                    }.map { LiveFix($0, behind: last.marks) } ?? secondLook(in: allowed.text, upTo: last, beforeReturn: true)
                }
            )
        if case .heldBack(let reason) = outcome { debug?.left(reason) }
        guard case .fix(let fix) = outcome else { return nil }
        return fix
    }

    private func mayTakeASecondLook(in typedText: String) -> Bool {
        secondLook?.isReady == true && corrector.mayTakeASecondLook(
            in: typedText, personalDictionary: settings.personalDictionary, inTerminal: buffer.isTerminalApp
        )
    }

    private func secondLook(in text: String, upTo last: WordBeforeAMark, beforeReturn: Bool = false) -> LiveFix? {
        secondLook.flatMap {
            learner.secondLook(
                in: text, buffer: last.typed, marks: last.marks, asking: $0, for: corrector, personalDictionary: settings.personalDictionary,
                before: .now() + 60, pace: keyPace, onScreen: buffer.isTerminalApp && terminalShowsItsText ? screen(field) : nil, beforeReturn: beforeReturn, now: now
            )
        }
    }

    /// `terminalDisplaysTypedLine`: without the terminal's text, it goes by the last command.
    private func terminalGate(_ typedText: String) -> LiveCorrectionSteps.Gate<(text: String, fieldStartCapital: Bool), String> {
        debug?.terminalShows(terminalShowsItsText ? screen(field) : nil, typed: typedText)
        if !terminalShowsItsText {
            learner.noteLineNotSeenOnScreen(buffer: buffer)
            guard !buffer.mayPromptForSecret else {
                corrector.resetCapsLockStreak()
                return .closed("not on screen")
            }
        } else if !KeystrokeBuffer.isTypedTextEchoed(typedText, inVisibleTail: screen(field)) {
            corrector.resetCapsLockStreak()
            return .closed("not on screen")
        }
        return .open((text: typedText, fieldStartCapital: false))
    }

    private func editableFieldGate() -> LiveCorrectionSteps.Gate<(text: String, fieldStartCapital: Bool), String> {
        let textBeforeCaret = String(decoding: Array(shows(field).utf16.suffix(240)), as: UTF16.self)
        guard fieldCanBeRead, let typedWord = buffer.trailingWordForCorrection(), textBeforeCaret.hasSuffix(typedWord) else {
            corrector.resetCapsLockStreak()
            return .closed("field not readable")
        }
        debug?.fieldShows(textBeforeCaret)
        return .open((text: textBeforeCaret, fieldStartCapital: isMultiLine && field.utf16.count <= 240))
    }
}
