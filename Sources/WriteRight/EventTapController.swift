import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Combine
import os
import WriteRightCore

/// A check was asked for and the model that would answer is not there. Not the same as "no mistakes".
struct ModelNotRunning: LocalizedError {
    var errorDescription: String? { "the language model is not running." }
}

@MainActor
public final class EventTapController: ObservableObject, KeyTapClient {
    @Published public private(set) var isAccessibilityGranted: Bool = false
    @Published public private(set) var isTapActive: Bool = false
    /// Set while macOS hides the typing from WriteRight (see `HiddenTypingNotice`).
    @Published public private(set) var hiddenTyping: HiddenTypingNotice?
    @Published public private(set) var frontmostAppName: String = ""
    @Published public private(set) var frontmostBundleId: String = ""
    @Published public private(set) var typosFixedCount: Int = 0
    @Published public private(set) var grammarFixesCount: Int = 0
    @Published public var lastLatencyMs: Int?
    @Published public private(set) var recentRecords: [CorrectionRecord] = []
    /// Instant fixes that were held back, with the reason. Never holds typed text.
    @Published public private(set) var skipLog = SkipLog()

    public let settings: AppSettings
    public let llamaManager: LlamaServerManager
    public let downloader: ModelDownloader
    public let corrector = FastTypoCorrector()
    private let localModel = GivableReply()
    public let appleEngine = AppleFoundationGrammarEngine()
    public let replacer = TextReplacer()
    public let floatingPill = FloatingPillPanelController()

    private var buffer = KeystrokeBuffer()
    /// Learns the words whose fix the person rejects (WordLearning.swift, WordLearner).
    private lazy var learner = WordLearner.announcing(settings: settings, corrector: corrector, on: floatingPill)
    private let inputSource = InputSourceMonitor()
    private var lastAutoCorrection: LastAutoCorrection?
    private var dismissedOriginals: Set<String> = []
    private var keyTap: KeyTap?
    /// The app the last correction was sent to.
    private var correctedBundleId: String?
    /// Return waits for letters (`returnInIPadApp`). Nobody else types anything then, or lets the keys go: the message would be cut.
    private(set) var returnIsWaiting = false
    private var permissionTimer: Timer?
    /// The check of the sentence that is typed or clicked into: when it asks, and when it shows.
    private let sentenceCheck = SentenceCheck()
    private let answers = SentenceAnswers()
    /// What of the answer is sure goes in without a key press.
    private let byItself = SentenceByItself()
    /// A paste, an undo or an arrow key changed the line, and nobody knows how: nothing of it is fixed by itself. Until the next line.
    private var lineWasEdited = false
    /// How fast the person goes on after a word.
    private var rhythm = WritingRhythm()
    private var appObserver: NSObjectProtocol?
    private var pauseObserver: AnyCancellable?
    private var answersObserver: AnyCancellable?
    private var globalScrollMonitor: Any?
    private var localScrollMonitor: Any?
    private var lastStandingSkipNote: [SkipReason: Date] = [:]
    /// Whether the instant fixer may put its question to the grammar model right now (see `init`).
    private let judgeAccess = WordJudgeAccess()
    private var rememberingJudge: RememberingWordJudge?
    /// Asks the same model about a word that was left, when there are words behind it.
    private var secondLook: SecondLook?
    /// What happened to each word and sentence, in a file, while somebody has that switched on (DebugLog.swift).
    let debug = DebugLog.shared

    nonisolated static let delimiterSet: Set<String> = [" ", ".", ",", "?", "!", ";", ":"]
    private static let maxOnDemandCharacters = 1500
    private static let navigationKeyCodes: Set<Int64> = [115, 116, 119, 121, 123, 124, 125, 126]

    public init(settings: AppSettings, llamaManager: LlamaServerManager, downloader: ModelDownloader? = nil) {
        self.settings = settings
        self.llamaManager = llamaManager
        self.downloader = downloader ?? ModelDownloader()

        // When several real words are equally close to a mistyped one, the instant fixer asks the
        // local model which of them the sentence calls for. Only the app's own running server is
        // ever asked (`wordJudgeEndpoint` is nil otherwise, and with Apple Intelligence or another
        // model); not while grammar suggestions are switched off, and not while the server is
        // busy proofreading. `WordJudgeAccess` holds those rules. The fixer is called on the main
        // thread, where the event tap and all proofreading run.
        let whomToAsk: () -> LlamaNextWordScorer.Endpoint? = { [weak self] in
            WordJudgeAccess.onMainThread {
                guard let self else { return nil }
                return self.judgeAccess.endpoint(
                    suggestionsOn: self.settings.floatingGrammarPill,
                    server: self.llamaManager.wordJudgeEndpoint
                )
            }
        }
        let scorer = LlamaNextWordScorer(endpoint: whomToAsk)
        let judge = RememberingWordJudge(ModelWordJudge(scorer: scorer), server: whomToAsk)
        secondLook = SecondLook(reader: scorer)
        rememberingJudge = judge
        corrector.wordJudge = judge
        tellDebugLogWhereItIs()
        byItself.onLeft = { [debug] in debug.byItself($0, $1, leftBecause: $2) }

        bindExternalPillCallbacks()
        replacer.send = { [weak self] keys, pace in
            guard let self, let keyTap = self.keyTap else { return false }
            self.correctedBundleId = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            return keyTap.send(keys, pace: pace)
        }
        replacer.holdOn = { [weak self] in self?.keyTap?.holdOn() ?? false }

        updateFrontmostApp(NSWorkspace.shared.frontmostApplication)
        // If that is a terminal, nothing is known about the line the person is on (WriteRight may
        // have been restarted by an update in the middle of it).
        buffer.startUnknownLine()
        appObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            Task { @MainActor [weak self] in
                self?.handleAppSwitch(app)
            }
        }

        pauseObserver = settings.$isEnabled.combineLatest(settings.$ignoredApps, settings.$floatingGrammarPill)
            .receive(on: DispatchQueue.main) // they are published before they are set
            .sink { [weak self] _, _, _ in self?.tellListenerWhetherPaused() }
        // Another dictionary, another model or another start of it: the answers so far hold no more.
        answersObserver = settings.$personalDictionary.map { _ in () }
            .merge(with: llamaManager.$state.removeDuplicates().map { _ in () })
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.forgetAnswers() }

        globalScrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleScrollEvent()
            }
        }
        localScrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handleScrollEvent()
            }
            return event
        }
    }

    isolated deinit {
        stop()
        if let appObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(appObserver)
        }
        if let globalScrollMonitor {
            NSEvent.removeMonitor(globalScrollMonitor)
        }
        if let localScrollMonitor {
            NSEvent.removeMonitor(localScrollMonitor)
        }
    }

    public func start() {
        AccessibilityContext.configureMessagingTimeout()
        refreshAccessibilityAndTap()
        if isAccessibilityGranted {
            inspectFocusedField(.afterMove, preferAXField: true)
        }
        permissionTimer?.invalidate()
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshAccessibilityAndTap()
            }
        }
    }

    public func stop() {
        permissionTimer?.invalidate()
        permissionTimer = nil
        giveUpCheck()
        forgetAnswers()
        floatingPill.hideAll()
        teardownTap()
    }

    public func clearHistory() {
        recentRecords.removeAll()
        skipLog.clear()
    }

    /// True while a suggestion card or badge is on screen.
    public var isShowingSuggestion: Bool {
        floatingPill.isVisible
    }

    /// Adds a row to the "not corrected" list. Called from inside the key listener, so the change
    /// to published state is made after the key has been passed on.
    private func noteSkip(_ reason: SkipReason) {
        debug.left(reason)
        let appLabel = frontmostAppName
        DispatchQueue.main.async { [weak self] in
            self?.skipLog.note(reason, appName: appLabel)
        }
    }

    /// For states that last (secure keyboard entry, an input method): one note every ten seconds
    /// instead of one for every key.
    private func noteStandingSkip(_ reason: SkipReason) {
        let now = Date()
        if let last = lastStandingSkipNote[reason], now.timeIntervalSince(last) < 10 { return }
        lastStandingSkipNote[reason] = now
        noteSkip(reason)
    }

    public func recordCorrection(original: String, corrected: String, kind: CorrectionKind, appName: String) {
        let rec = CorrectionRecord(original: original, corrected: corrected, kind: kind, appName: appName)
        recentRecords.insert(rec, at: 0)
        if recentRecords.count > 100 {
            recentRecords.removeLast(recentRecords.count - 100)
        }
        switch kind {
        case .liveTypo:
            typosFixedCount += 1
        case .grammarFix:
            grammarFixesCount += 1
        }
    }

    public func refreshAccessibilityAndTap() {
        let trusted = AccessibilityContext.isTrusted(prompt: false) && KeyTap.isAllowed
        if trusted != isAccessibilityGranted {
            isAccessibilityGranted = trusted
        }
        if trusted && keyTap == nil {
            keyTap = KeyTap(client: self)
            isTapActive = keyTap != nil
        } else if !trusted && keyTap != nil {
            floatingPill.hideAll()
            teardownTap()
        } else if trusted, let keyTap, !keyTap.isEnabled {
            // macOS switches a listener off when it was slow to answer, and tells it so with an
            // event. That event can be missed. Without this check the listener would then stay
            // off, and nothing would be corrected in any app, until WriteRight is restarted.
            keyTap.enable()
            listenerWasOff()
        }
        tellListenerWhetherPaused()
        // The notification about a changed keyboard layout can be missed as well.
        inputSource.refresh()
        refreshHiddenTyping()
        debug.timePasses()
    }

    /// "Paused means off": the listener then lets every key go on without a look at it.
    private func tellListenerWhetherPaused() {
        let front = NSWorkspace.shared.frontmostApplication
        keyTap?.setPaused(!settings.isEnabled || settings.isAppIgnored(front?.bundleIdentifier))
        keyTap?.setReturnOvertakes(AccessibilityContext.isMadeForIPad(front))
        if !mayKeepAnswers {
            // First the check: its answer would come after the others are gone.
            giveUpCheck()
            forgetAnswers()
        }
    }

    private var hiddenTypingWatch = HiddenTypingWatch()
    private static let statusLog = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "WriteRight",
        category: "status"
    )

    /// While an app holds secure keyboard entry, no key press reaches this class at all, so nothing
    /// in the key path can notice it. Looked at here, on the timer, instead.
    private func refreshHiddenTyping() {
        learner.tidy(secureInputOn: IsSecureEventInputEnabled())
        let on = settings.isEnabled && IsSecureEventInputEnabled()
        let holder = on ? AccessibilityContext.secureInputHolder() : nil
        let began = hiddenTypingWatch.update(
            secureInputOn: on,
            holderBundleId: holder?.bundleIdentifier,
            holderName: holder?.localizedName,
            holderIsPaused: settings.isAppIgnored(holder?.bundleIdentifier)
        )
        let notice = hiddenTypingWatch.notice
        guard notice != hiddenTyping else { return }
        hiddenTyping = notice
        guard let notice else {
            Self.statusLog.notice("typing is visible again")
            return
        }
        // App names only, as everywhere in the log.
        Self.statusLog.notice(
            "typing is hidden by \(notice.appName.isEmpty ? "an app" : notice.appName, privacy: .public)\(notice.isTerminal ? " (Secure Keyboard Entry)" : "", privacy: .public)"
        )
        if began {
            // One row in "Not Corrected" when it begins, not one for every look.
            debug.left(.secureInput)
            skipLog.note(.secureInput, appName: notice.appName.isEmpty ? frontmostAppName : notice.appName)
        }
    }

    private func bindExternalPillCallbacks() {
        floatingPill.model.onApply = { [weak self] in
            self?.applyCurrentSuggestion()
        }
        floatingPill.model.onDismiss = { [weak self] in
            self?.dismissCurrentSuggestion()
        }
        // The window was moved or resized under a suggestion: look at the field again.
        floatingPill.onSurroundingsChanged = { [weak self] in
            self?.inspectFocusedField(.afterMove, preferAXField: true)
        }
    }

    /// Keys were typed that this buffer did not see. In a terminal the words typed next may be the
    /// middle of a command, so the line counts as edited until Return; elsewhere start clean.
    private func forgetLineAfterMissedKeys() {
        if buffer.isTerminalApp {
            buffer.invalidateLine()
        } else {
            buffer.reset()
        }
    }

    /// True while a terminal is in front and a line is being typed or edited there. A restart of
    /// WriteRight at that moment would forget what the line began with.
    var hasOpenTerminalLine: Bool {
        // Without a working listener, or while macOS hides the typing, WriteRight knows nothing
        // about the line: there is nothing a restart could lose, and no Return that would ever
        // be seen to end the wait.
        guard isTapActive, hiddenTyping == nil else { return false }
        return buffer.isTerminalApp && (!buffer.text.isEmpty || buffer.lineTainted)
    }

    private func updateFrontmostApp(_ app: NSRunningApplication?) {
        let bid = app?.bundleIdentifier ?? ""
        if bid == Bundle.main.bundleIdentifier {
            return
        }
        frontmostBundleId = bid
        frontmostAppName = app?.localizedName ?? "App"
        buffer.reset(appBundleId: bid)
        wakeAccessibilityIfChecking(app)
    }

    /// Chromium and Electron apps only expose their text once asked to. Do not ask an app WriteRight
    /// is paused in (or any app while WriteRight is switched off): paused means it is left alone.
    private func wakeAccessibilityIfChecking(_ app: NSRunningApplication?) {
        guard settings.isEnabled, !settings.isAppIgnored(app?.bundleIdentifier) else { return }
        AccessibilityContext.enableManualAccessibilityIfNeeded(for: app)
    }

    private func handleAppSwitch(_ app: NSRunningApplication?) {
        guard let app else { return }
        tellListenerWhetherPaused()
        if app.bundleIdentifier != correctedBundleId {
            keyTap?.dropOwnKeys()
        }
        if app.bundleIdentifier == Bundle.main.bundleIdentifier {
            floatingPill.hideAll()
            return
        }
        frontmostBundleId = app.bundleIdentifier ?? ""
        frontmostAppName = app.localizedName ?? "App"
        buffer.startSomewhere(appBundleId: frontmostBundleId)
        replacer.terminal.forget()
        lastAutoCorrection = nil
        anotherTextBegins()
        giveUpCheck()
        floatingPill.hideAll()
        wakeAccessibilityIfChecking(app)
        // Inspect whatever editable text box is focused in the newly activated app
        inspectFocusedField(.afterAppSwitch, preferAXField: true)
    }

    private func handleScrollEvent() {
        let activeBundleId = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        if activeBundleId == Bundle.main.bundleIdentifier { return }
        // The signs go at the first turn of the wheel, and every turn pushes the next look at
        // the field back until the text rests (`SignBoard.scrolled`).
        floatingPill.scrolled()
    }

    private func teardownTap() {
        keyTap?.stop()
        keyTap = nil
        isTapActive = false
    }

    func listenerWasOff() {
        // Keys typed while the listener was off never reached the buffer, so it no longer matches
        // the text on screen. Start clean instead of counting Backspaces from stale text.
        forgetLineAfterMissedKeys()
        lastAutoCorrection = nil
        noteSkip(.listenerRestarted)
    }

    /// The word stays as typed. The learner has noted a fix that was never made, and it is about to
    /// be told of this key a second time: what it remembers of the last minutes is no longer true.
    func correctionCameTooLate() {
        learner.forgetRecent(butNotWhatWasPutBack: true)
        noteSkip(.tookTooLong)
    }

    /// Mouse clicks: keep clicks inside our hover card / compact badge intact;
    /// clicking into any external field re-inspects that field so underlines + badge appear right away!
    func mouseWentDown() {
        rhythm.interrupted()
        if floatingPill.containsScreenPoint(NSEvent.mouseLocation) {
            return
        }
        let activeBundleId = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? frontmostBundleId
        if activeBundleId == Bundle.main.bundleIdentifier {
            return
        }
        buffer.startSomewhere(appBundleId: activeBundleId)
        replacer.terminal.forget()
        lastAutoCorrection = nil
        anotherTextBegins()
        giveUpCheck()
        floatingPill.hideAll()
        if settings.isEnabled && settings.floatingGrammarPill && !settings.isAppIgnored(activeBundleId) {
            inspectFocusedField(.afterClick, preferAXField: true)
        }
    }

    /// Every key press, in the order the keys go on. While this runs, `KeyTap` keeps the key and
    /// all later ones waiting if it asked for a decision; `mayAct` is false when it did not.
    func decide(on event: CGEvent, mayAct: Bool) -> KeyDecision {
        guard settings.isEnabled else {
            return .pass
        }

        let activeBundleId = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? frontmostBundleId
        if activeBundleId == Bundle.main.bundleIdentifier {
            return .pass
        }

        if settings.isAppIgnored(activeBundleId) {
            return .pass
        }

        if IsSecureEventInputEnabled() {
            buffer.reset(appBundleId: activeBundleId)
            learner.forgetRecent()
            floatingPill.hideAll()
            noteStandingSkip(.secureInput)
            return .pass
        }

        if buffer.appBundleId != activeBundleId {
            buffer.startSomewhere(appBundleId: activeBundleId)
            replacer.terminal.forget()
            frontmostBundleId = activeBundleId
            frontmostAppName = NSWorkspace.shared.frontmostApplication?.localizedName ?? "App"
        }

        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        let flags = event.flags
        let hasCmd = flags.contains(.maskCommand)
        let hasCtrl = flags.contains(.maskControl)
        let hasAlt = flags.contains(.maskAlternate)
        let hasShift = flags.contains(.maskShift)
        debug.keyPressed(at: event.timestamp)
        learner.noteKeyDown(event, buffer: buffer, plainLayout: inputSource.isPlainKeyboardLayout)

        if mayAct && buffer.isTerminalApp { replacer.terminal.look(in: buffer.appBundleId) }

        // Nothing of WriteRight lies over the text while it changes, and the card stays shut for
        // a moment after any key.
        let effect = TypedKey.effect(keyCode: keyCode, command: hasCmd, control: hasCtrl, option: hasAlt, shift: hasShift)
        floatingPill.keyPressed(effect)
        if effect == .changesText {
            // The sentence the model may be working on is an older one now. Before anything else: the
            // word this key finishes may need the model too, and never waits behind a sentence.
            giveUpCheck()
            rhythm.keyPressed(isSpace: keyCode == 49, at: WritingRhythm.time(ofEvent: event.timestamp))
        } else {
            rhythm.interrupted()
        }
        // The question about the sentence goes on below the letters of the next word. A key that may have a question of its own ends it.
        if mayAct || effect == .leavesText { byItself.giveUp() }

        // 1. Global hotkey: Option+Shift+Space (Fix Now / Apply active suggestion)
        if mayAct && keyCode == 49 && hasAlt && hasShift && !hasCmd && !hasCtrl {
            if floatingPill.hasActiveSuggestion {
                return acceptSuggestion()
            }
            return KeyDecision(answer: .swallow) { [weak self] in
                self?.triggerOnDemandGrammarFix()
            }
        }

        // 2. Accept active suggestion: Option+Tab
        if mayAct && keyCode == 48 && hasAlt && !hasShift && !hasCmd && !hasCtrl && floatingPill.hasActiveSuggestion {
            return acceptSuggestion()
        }

        // 3. Escape dismisses popped card (keeping Escape passed through to vim/codex/agy)
        if keyCode == 53 {
            if floatingPill.isCardPopped {
                floatingPill.hideCardOnly()
            }
            // In a terminal it may end the writing (vim: the letters that follow are commands) or empty the line (a chat program)
            if buffer.isTerminalApp, !buffer.text.isEmpty {
                invalidateTypedText(in: activeBundleId)
                lastAutoCorrection = nil
                lineWasEdited = true
            }
            return .pass
        }

        // Command or Control shortcuts alter editor/terminal state -> reset buffer & inspect after
        if hasCmd || hasCtrl {
            // One that may go to another tab: with Command, and Control-Tab.
            if hasCmd || keyCode == 48 { replacer.terminal.forget() }
            let emptiesTheLine = buffer.isTerminalApp && hasCtrl && !hasCmd && (keyCode == 8 || keyCode == 32)
            if buffer.isTerminalApp {
                // Ctrl+C and Ctrl+U leave an empty prompt. Any other shortcut (history search, paste,
                // word kills, completion) leaves a line this app has not seen in full.
                if emptiesTheLine {
                    buffer.startFreshLine()
                } else {
                    buffer.invalidateLine()
                }
            } else {
                buffer.reset(appBundleId: activeBundleId)
            }
            lastAutoCorrection = nil
            giveUpCheck()
            // (Saving and copying change nothing)
            if hasCtrl || keyCode != 1 && keyCode != 8 { lineWasEdited = true }
            if emptiesTheLine { anotherTextBegins() }
            floatingPill.hideAll()
            // After Cmd+V paste or Cmd+Z undo in a regular app, re-check the field cleanly
            if hasCmd && (keyCode == 9 || keyCode == 6) {
                inspectFocusedField(.afterPaste, preferAXField: true)
            }
            return .pass
        }

        // Arrow & navigation keys
        if Self.navigationKeyCodes.contains(keyCode) || keyCode == 117 {
            invalidateTypedText(in: activeBundleId)
            lastAutoCorrection = nil
            lineWasEdited = true
            if !buffer.isTerminalApp {
                inspectFocusedField(.afterMove, preferAXField: true)
            }
            return .pass
        }

        // Return (36) or Enter (76), and plain Tab (48) below
        if keyCode == 36 || keyCode == 76 {
            if mayAct, !buffer.text.isEmpty, AccessibilityContext.isMadeForIPad(NSWorkspace.shared.frontmostApplication) {
                // There it overtakes the letters in front of it. It waits, with all behind it, until they are in the text.
                return KeyDecision(answer: .replaceAndHold([], KeyTap.longestHoldAtReturn)) { [self] in
                    returnIsWaiting = true
                    Task { @MainActor in
                        await returnInIPadApp(activeBundleId)
                        returnIsWaiting = false
                        keyTap?.release()
                    }
                }
            }
            let inTerminal = buffer.isTerminalApp
            if mayAct, let (fix, noteIt) = fixBeforeReturn(in: activeBundleId),
               let keys = replacer.keys(replacing: fix.original, with: fix.replacement, inTerminal: inTerminal, beforeReturn: true)
            {
                // Return itself goes on behind these, and the keys pressed since behind it.
                return KeyDecision(answer: .replace(keys, pace: replacer.pace(inTerminal: inTerminal), thenEvent: true)) { [self] in
                    noteIt()
                    lineEnded()
                }
            }
            debug.wordStays()
            lineEnded()
            return .pass
        }
        if keyCode == 48 {
            if buffer.isTerminalApp {
                buffer.invalidateLine() // Tab completion: the shell wrote part of this line
            } else {
                buffer.reset(appBundleId: activeBundleId)
            }
            corrector.resetCapsLockStreak()
            lastAutoCorrection = nil
            giveUpCheck()
            floatingPill.hideAll()
            return .pass
        }

        // Backspace (51)
        if keyCode == 51 {
            if mayAct,
               let last = lastAutoCorrection,
               last.appBundleId == activeBundleId,
               Date().timeIntervalSince(last.timestamp) < 4.0,
               let keys = replacer.keys(
                   replacing: last.correctedWord + last.delimiter,
                   with: last.originalWord + last.delimiter,
                   inTerminal: buffer.isTerminalApp
               )
            {
                return KeyDecision(answer: .replace(keys, pace: replacer.pace(inTerminal: buffer.isTerminalApp), thenEvent: false)) { [self] in
                    correctedBundleId = activeBundleId
                    lastAutoCorrection = nil
                    debug.putBack(last.correctedWord, last.originalWord)
                    let toDrop = last.correctedWord.count + last.delimiter.count
                    if let fix = last.ofTheSentence {
                        // It stays as it was typed from now on
                        var before = buffer
                        before.replaceTrailingWord(oldLength: toDrop, with: fix.keys.word, delimiter: fix.keys.behind)
                        learner.noteSentenceUndo(fix, buffer: before)
                    } else {
                        learner.noteUndo(original: last.originalWord, replacement: last.correctedWord, buffer: buffer)
                    }
                    buffer.replaceTrailingWord(oldLength: toDrop, with: last.originalWord, delimiter: last.delimiter)
                    // In place of the check that was scheduled with the fix. This one leaves the word
                    // alone that is being put back (`wordsJustPutBack`): what it is, the next key says.
                    // The signs of the sentence's other mistakes went with this key, and Option-Tab is
                    // held until a check has answered.
                    inspectFocusedField(.insideWord, preferAXField: !buffer.isTerminalApp)
                }
            }
            lastAutoCorrection = nil
            if hasAlt {
                invalidateTypedText(in: activeBundleId) // Option+Delete removes a whole word
            } else {
                buffer.handleBackspace()
            }
            floatingPill.hideOverlaysOnly()
            inspectFocusedField(.insideWord, preferAXField: !buffer.isTerminalApp)
            return .pass
        }

        // With an input method active (Japanese, Chinese, Korean...) the keys pressed are not the text
        // in the document. Never track them or inject Backspaces into a live composition.
        if !inputSource.isPlainKeyboardLayout {
            buffer.reset(appBundleId: activeBundleId)
            lastAutoCorrection = nil
            floatingPill.hideOverlaysOnly()
            noteStandingSkip(.inputMethod)
            if !buffer.isTerminalApp {
                inspectFocusedField(.insideWord, preferAXField: true)
            }
            return .pass
        }

        guard let typed = KeyTap.typedText(of: event) else {
            // The first half of an accented letter. The signs went with it and the check was given up.
            inspectFocusedField(.insideWord, preferAXField: !buffer.isTerminalApp)
            return .pass
        }

        // Control characters and function keys (F-keys, Help, Clear... arrive as private-use code
        // points) are not text.
        if typed.unicodeScalars.allSatisfy({ $0.value < 32 || $0.value == 127 || (0xF700...0xF8FF).contains($0.value) }) {
            inspectFocusedField(.insideWord, preferAXField: !buffer.isTerminalApp)
            return .pass
        }

        // Word boundary delimiter -> Tier 1 live typo, Caps-Lock & sentence-start capitalization
        if Self.delimiterSet.contains(typed) {
            var liveSpan: LiveFix?
            if mayAct && settings.liveTypoAutoCorrect {
                switch liveCorrection(afterDelimiter: typed, in: activeBundleId) {
                case .fix(let span): liveSpan = span
                case .heldBack(let reason): noteSkip(reason)
                case .nothingToFix: break
                }
            }
            let inTerminal = buffer.isTerminalApp
            // One change for a key: what is sure of the sentence waits for the next word if this one was mended.
            let sentenceFix = mayAct && liveSpan == nil && (typed == " " || !inTerminal) ? sentenceFixBetweenWords(in: activeBundleId) : nil
            if let span = liveSpan ?? sentenceFix?.keys,
               let keys = replacer.keys(replacing: span.original, with: span.replacement, inTerminal: inTerminal)
            {
                // The delimiter is not typed again: the key itself goes on behind these.
                return KeyDecision(answer: .replace(keys, pace: replacer.pace(inTerminal: inTerminal), thenEvent: true)) { [self] in
                    lastAutoCorrection = LastAutoCorrection(
                        originalWord: span.word,
                        correctedWord: span.meant,
                        delimiter: span.behind + typed,
                        timestamp: Date(),
                        appBundleId: activeBundleId,
                        ofTheSentence: sentenceFix
                    )
                    if let sentenceFix {
                        learner.noteSentenceFix(sentenceFix, buffer: buffer)
                        noteSentenceFix(sentenceFix, delimiter: typed, in: activeBundleId)
                    } else {
                        noteLiveFix(span, delimiter: typed, in: activeBundleId)
                    }
                    // The person's next key waits for these.
                    rhythm.interrupted()
                    let typingTime = keys.reduce(0) { $0 + $1.pauseAfter }
                    inspectFocusedField(pace(afterTyping: typed).later(by: typingTime), preferAXField: !inTerminal)
                    askAboutTheSentence(after: typed)
                }
            }

            debug.wordStays()
            lastAutoCorrection = nil
            buffer.append(typed)
            inspectFocusedField(pace(afterTyping: typed), preferAXField: !buffer.isTerminalApp)
            askAboutTheSentence(after: typed)
            return .pass
        }

        // Regular printable character
        lastAutoCorrection = nil
        floatingPill.hideOverlaysOnly()
        buffer.append(typed)
        inspectFocusedField(.insideWord, preferAXField: !buffer.isTerminalApp)
        return .pass
    }

    /// The keys of a fix are on their way: the record of what was typed follows, and the history.
    private func noteLiveFix(_ span: LiveFix, delimiter: String, in bundleId: String, kind: CorrectionKind = .liveTypo) {
        correctedBundleId = bundleId
        if kind == .liveTypo { debug.fixed(span) }
        if buffer.text.hasSuffix(span.original) {
            buffer.replaceTrailingWord(oldLength: span.original.count, with: span.replacement, delimiter: delimiter)
        } else {
            // The fix was computed from the text in the field, which reaches further back
            // than the keystroke log does
            buffer.reset(appBundleId: bundleId)
            buffer.append(span.replacement + delimiter)
        }
        recordCorrection(original: span.word, corrected: span.meant, kind: kind, appName: frontmostAppName)
    }

    /// What is put right in front of Return, and what is to be done once its keys are on their way.
    private func fixBeforeReturn(in bundleId: String) -> (fix: LiveFix, noteIt: () -> Void)? {
        let latest = DispatchTime.now() + SentenceByItself.longestHoldAtReturn, line = buffer.text
        var span: LiveFix?
        if settings.liveTypoAutoCorrect {
            switch correctionBeforeReturn(in: bundleId) {
            case .fix(let fix): span = fix
            case .heldBack(let reason): noteSkip(reason)
            case .nothingToFix: break
            }
        }
        let sentence = sentenceFixBeforeReturn(after: span, in: bundleId, before: latest)
        guard let whole = sentence?.whole ?? span else { return nil }
        return (whole, { [self] in
            if let span { noteLiveFix(span, delimiter: "", in: bundleId) }
            guard let sentence else { return }
            noteSentenceFix(sentence.fix, delimiter: "", in: bundleId)
            byItself.noteChangedByReturn(line)
        })
    }

    /// Return in an app that was made for the iPad, while it waits in front of every key behind it: first for the letters that are still
    /// on their way, then for those of its own fix.
    private func returnInIPadApp(_ bundleId: String) async {
        guard let keyTap else { return }
        let holdOn = { keyTap.holdOn(for: KeyTap.longestHoldAtReturn) }
        if let letters = ReturnInIPadApps.letters(typed: buffer.text, behind: keyTap.ownKeysSent) {
            await ReturnInIPadApps.arrival(of: letters, holdOn: holdOn)
        }
        // As long as for any other decision: the spell checker or the app may take their time.
        if keyTap.holdOn(for: KeyTap.patience), let (fix, noteIt) = fixBeforeReturn(in: bundleId) {
            if let keys = replacer.keys(replacing: fix.original, with: fix.replacement, inTerminal: false, beforeReturn: true),
               keys.count <= LettersOnTheirWay.mostKeysBeforeReturn,
               let letters = ReturnInIPadApps.letters(after: fix.original, becomes: fix.replacement, keys: keys.count),
               NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundleId,
               holdOn(), replacer.send(keys, replacer.pace(inTerminal: false))
            {
                noteIt()
                await ReturnInIPadApps.arrival(of: letters, holdOn: holdOn)
            } else {
                learner.forgetRecent(butNotWhatWasPutBack: true) // (it has noted a fix that is not made)
            }
        }
        debug.wordStays()
        lineEnded()
        // Return has gone on by itself, and perhaps letters of the next message behind it.
        if !holdOn() { forgetLineAfterMissedKeys() }
    }

    /// Return or Enter goes on: a line was sent, or a new one begins. Delete behind it takes nothing back.
    private func lineEnded() {
        byItself.lineEnded()
        lineWasEdited = false
        buffer.submitLine()
        corrector.resetCapsLockStreak()
        lastAutoCorrection = nil
        giveUpCheck()
        floatingPill.lineEnded()
    }

    /// The key is swallowed, and all later ones wait until the suggestion is in the text.
    private func acceptSuggestion() -> KeyDecision {
        KeyDecision(answer: .swallowAndHold(KeyTap.longestHold)) { [self] in
            debug.suggestionIsTaken(by: .optionTab)
            Task { @MainActor in
                await applySuggestionNow()
                keyTap?.release()
            }
        }
    }

    /// The caret moved, or text was removed in a way a single Backspace does not describe: what was
    /// typed so far is no longer the text before the caret.
    private func invalidateTypedText(in bundleId: String) {
        if buffer.isTerminalApp {
            buffer.invalidateLine() // may now be a recalled or edited command line
        } else {
            buffer.reset(appBundleId: bundleId)
        }
        buffer.markCursorMoved()
        corrector.resetCapsLockStreak()
    }

    /// `.heldBack`: there was something to fix, and it was left alone for this reason.
    private typealias LiveCorrection = LiveCorrectionSteps.Outcome<LiveFix, SkipReason>
    /// Text that may be corrected, whether a capital at its very start is wanted, in a terminal the last of what it shows, and
    /// `AccessibilityContext.CaretContext.offersAList`.
    private typealias CorrectableText = (text: String, fieldStartCapital: Bool, onScreen: String?, offersAList: Bool)

    /// The correction for the word just typed. A correction is typed as Backspaces followed by the
    /// new word, so it is only made with positive proof of what those Backspaces will delete:
    ///
    /// - In a terminal, the line must be echoed on screen (a password prompt echoes nothing).
    /// - Everywhere else, the focused element must be an editable text element (not a password
    ///   field, canvas, list, game view or remote screen), and the fix is computed from the text
    ///   read back from that element right before the caret, not from this app's own record of
    ///   keystrokes, which goes stale on every click, arrow key, paste or autocomplete. If that
    ///   text cannot be read, or does not yet end with the word just typed, nothing is changed.
    ///
    /// The order of the steps is `LiveCorrectionSteps.run`: everything before `decide` asks
    /// nobody (`wouldCorrectTrailingSpan` and `mayCorrectTrailingSpan` never show the sentence to
    /// the model). That only happens in `correctTrailingSpan`, once the gate is open and the
    /// learner has not found that the person put this word back here before.
    private func liveCorrection(afterDelimiter delimiter: String, in bundleId: String) -> LiveCorrection {
        // In a terminal a dot, colon or comma is far more often part of a file name, host, URL or
        // token than the end of a sentence, so only Space ends a word there. Once it follows, a word
        // in front of such a mark is looked at as well (`WordBeforeAMark`).
        if buffer.isTerminalApp && delimiter != " " { return .nothingToFix }
        // "i.e.", "e.g.", "a.m.": a single letter followed by a dot is an abbreviation, not a word
        if delimiter == ".", (buffer.trailingToken?.count ?? 0) <= 1 { return .nothingToFix }

        let dictionary = settings.personalDictionary
        let heldBack = placeLeftAlone(in: bundleId, guardsCommands: settings.smartTerminalCommandGuard)
        let inTerminal = buffer.isTerminalApp
        let last = WordBeforeAMark(endOf: buffer)
        let typedText = last.typed.text
        let streakBefore = corrector.capsLockStreakActive
        debug.word(typedText, endedBy: delimiter, fixer: corrector)
        // (Whatever becomes of it. The log has nothing of a command but that it was one.)
        if let heldBack, inTerminal { debug.left(heldBack) }
        let latest = DispatchTime.now() + SecondLook.longestHold
        let lettersSettleAFirstWord = FastTypoCorrector.lettersSettleAFirstWord(
            before: last.marks.isEmpty ? delimiter : String(last.marks.prefix(1)), isLookedAtAgain: looksAgain
        )

        return LiveCorrectionSteps.run(
            heldBackHere: heldBack,
            wouldFix: {
                corrector.wouldCorrectTrailingSpan(
                    in: typedText,
                    allowFieldStartCapitalization: false,
                    personalDictionary: dictionary
                )
            },
            // On the keystroke log. Most words need no fix, and then no other app is queried.
            firstLook: {
                corrector.mayCorrectTrailingSpan(
                    in: typedText,
                    allowFieldStartCapitalization: !inTerminal,
                    personalDictionary: dictionary,
                    lettersSettleAFirstWord: lettersSettleAFirstWord
                ) || mayTakeASecondLook(in: typedText)
            },
            gate: {
                inTerminal ? terminalGate(typedText) : editableFieldGate()
            },
            // The learner first: a word the person put back here is left alone, and the model is not
            // asked about it. It also sees every fix before it is made, the ones the model chose too.
            decide: { allowed in
                learner.earlier(by: last.marks.count) {
                    learner.decide(on: allowed.text, buffer: last.typed) {
                        corrector.correctTrailingSpan(
                            in: allowed.text,
                            allowFieldStartCapitalization: allowed.fieldStartCapital,
                            personalDictionary: dictionary,
                            resumingCapsLockStreak: streakBefore,
                            lettersSettleAFirstWord: lettersSettleAFirstWord
                        )
                    }.map { LiveFix($0, behind: last.marks) } ?? secondLook(in: allowed.text, upTo: last, onScreen: allowed.onScreen, before: latest)
                }
            }
        )
    }

    /// Places where words are left alone on purpose. It is said in the "not corrected" list,
    /// but only when there was something to fix, so the list does not fill up with every word.
    private func placeLeftAlone(in bundleId: String, guardsCommands: Bool) -> SkipReason? {
        if !settings.autoCorrectInCodeEditors && AppSettings.isCodeEditor(bundleId) { return .codeEditor }
        guard let reason = buffer.commandGuardReason(guardEnabled: guardsCommands) else { return nil }
        return reason == .editedLine ? .editedLine : .commandLine
    }

    /// The correction for the word right in front of Return or Enter, by the same steps and behind the same gates as above. What
    /// Return sends nobody takes back, so there are more words it leaves alone (`WordBeforeReturn`), and a line that reads as a
    /// command stays in a terminal whatever the setting says.
    private func correctionBeforeReturn(in bundleId: String) -> LiveCorrection {
        // With an input method the keys pressed are not the text
        guard inputSource.isPlainKeyboardLayout else { return .nothingToFix }
        let dictionary = settings.personalDictionary
        let last = WordBeforeAMark(endOf: buffer)
        let typedText = last.typed.text
        let inTerminal = buffer.isTerminalApp
        // There all that is known of the line is what was typed. Elsewhere the field says what stands in front of the word.
        if inTerminal && !WordBeforeReturn.mayBeFixed(in: typedText) { return .nothingToFix }
        debug.word(typedText, endedBy: "\r", fixer: corrector)
        let mayFix = { [corrector] in corrector.mayFixBeforeReturn(in: typedText, personalDictionary: dictionary) }
        let latest = DispatchTime.now() + SecondLook.longestHold

        return LiveCorrectionSteps.run(
            heldBackHere: placeLeftAlone(in: bundleId, guardsCommands: true),
            wouldFix: mayFix,
            firstLook: { mayFix() || mayTakeASecondLook(in: typedText) },
            gate: {
                inTerminal ? terminalGate(typedText) : editableFieldGate(beforeReturn: true)
            },
            decide: { allowed in
                // Return may choose from the list, and every key changes what it offers
                allowed.offersAList ? debug.returnMayChoose(behind: allowed.text) : learner.decideBeforeReturn(on: allowed.text) {
                    corrector.fixBeforeReturn(in: allowed.text, personalDictionary: dictionary)
                }.map { LiveFix($0, behind: last.marks) }
                    ?? secondLook(in: allowed.text, upTo: last, onScreen: allowed.onScreen, before: latest, beforeReturn: true)
            }
        )
    }

    /// Whether a word was left that the one just finished may explain (`SecondLook`). Nobody is asked.
    private func mayTakeASecondLook(in typedText: String) -> Bool {
        secondLook?.isReady == true && corrector.mayTakeASecondLook(
            in: typedText, personalDictionary: settings.personalDictionary, inTerminal: buffer.isTerminalApp
        )
    }

    /// The last of the steps, when the word just finished stays as it is.
    private func secondLook(
        in text: String, upTo last: WordBeforeAMark, onScreen: String?, before latest: DispatchTime, beforeReturn: Bool = false
    ) -> LiveFix? {
        secondLook.flatMap {
            learner.secondLook(
                in: text, buffer: last.typed, marks: last.marks, asking: $0, for: corrector, personalDictionary: settings.personalDictionary,
                before: latest, pace: replacer.keyPace(inTerminal: buffer.isTerminalApp), onScreen: onScreen, beforeReturn: beforeReturn
            )
        }
    }

    /// There is a model that looks once more at a word that was left.
    var looksAgain: Bool { secondLook?.isReady == true }

    /// The same for the Playground, where no keys are sent and nothing is remembered of what was put back.
    func secondLookInThePlayground(at text: String, before latest: DispatchTime, beforeReturn: Bool) -> LiveFix? {
        secondLook.flatMap {
            corrector.secondLook(in: text, asking: $0, personalDictionary: settings.personalDictionary, before: latest, beforeReturn: beforeReturn)
        }
    }

    /// A line the terminal does not show may be a password: it is neither corrected nor shown to
    /// the model.
    private func terminalGate(_ typedText: String) -> LiveCorrectionSteps.Gate<CorrectableText, SkipReason> {
        let onScreen = AccessibilityContext.focusedElementTextTail(maxUTF16Length: 6000)
        guard terminalDisplaysTypedLine(typedText, onScreen: onScreen) else {
            corrector.resetCapsLockStreak()
            return .closed(.notOnScreen)
        }
        if buffer.trailingWordMayBeCut, !buffer.trailingWordStandsAlone(inVisibleTail: onScreen) { return .closed(.editedLine) }
        return .open((text: typedText, fieldStartCapital: false, onScreen: onScreen, offersAList: false))
    }

    private func editableFieldGate(beforeReturn: Bool = false) -> LiveCorrectionSteps.Gate<CorrectableText, SkipReason> {
        let caret = AccessibilityContext.caretContext(looksForAList: beforeReturn)
        guard caret.kind == .editableText,
              let textBeforeCaret = caret.textBeforeCaret,
              let typedWord = buffer.trailingWordForCorrection(),
              textBeforeCaret.hasSuffix(typedWord)
        else {
            corrector.resetCapsLockStreak()
            return .closed(.fieldNotReadable)
        }
        debug.fieldShows(textBeforeCaret)
        // A leading capital at the start of a field only where the field really starts here, and
        // only in multi-line text: not in a search box, address bar, user-name or file-name field.
        return .open((
            text: textBeforeCaret,
            fieldStartCapital: caret.reachesFieldStart && caret.isMultiLineText,
            onScreen: nil,
            offersAList: caret.offersAList
        ))
    }

    /// Terminals do not echo secrets (sudo / ssh password prompts, `read -s`), yet those keystrokes still
    /// reach the keystroke buffer. Before a terminal line is rewritten, sent to the grammar model or
    /// shown in a suggestion card, make sure the terminal is actually displaying what was typed.
    /// Always true outside terminals, where the text comes from the focused field itself.
    private func terminalDisplaysTypedLine(_ typed: String) -> Bool {
        !buffer.isTerminalApp || terminalDisplaysTypedLine(typed, onScreen: AccessibilityContext.focusedElementTextTail(maxUTF16Length: 6000))
    }

    private func terminalDisplaysTypedLine(_ typed: String, onScreen: String?) -> Bool {
        debug.terminalShows(onScreen, typed: typed)
        if let onScreen { return KeystrokeBuffer.isTypedTextEchoed(typed, inVisibleTail: onScreen) }
        // This terminal does not expose its text: fall back to what was just run.
        learner.noteLineNotSeenOnScreen(buffer: buffer)
        return !buffer.mayPromptForSecret
    }

    /// The suggestion for a text from the engine that is in use, or nil when there is none.
    /// - Parameters:
    ///   - leavingAlone: words this one check treats as words of the personal dictionary.
    ///   - isTypingCheck: nobody asked for it, and the next key gives it up.
    public func proofreadText(
        _ text: String,
        leavingAlone: Set<String> = [],
        isTypingCheck: Bool = false
    ) async throws -> GrammarCheckResult? {
        if isTypingCheck { try await judgeAccess.untilFreeForATypingCheck() }
        // Checking may be switched off while the model works, and a Fix Now works without suggestions.
        defer { if !mayKeepAnswers { forgetAnswers() } }
        let conditions = try answerConditions(leavingAlone: leavingAlone)
        return try await answers.answer(
            to: text,
            under: conditions,
            mayKeep: { mayKeepAnswers && conditions == (try? answerConditions(leavingAlone: leavingAlone)) },
            find: { try await newAnswer(to: text, under: conditions, isTypingCheck: isTypingCheck) }
        )
    }

    /// The engine that is in use, and what else an answer depends on.
    private func answerConditions(leavingAlone: Set<String>) throws -> SentenceAnswers.Conditions {
        let withApple = llamaManager.isUsingAppleIntelligence
        // Only ever send text to the server process this app started and is still running
        guard withApple || llamaManager.isServing else { throw ModelNotRunning() }
        return SentenceAnswers.Conditions(
            engine: withApple
                ? .appleIntelligence
                : .localModel(served: llamaManager.modelPath, chosen: settings.modelPath, measured: llamaManager.measuredModel),
            serverKey: withApple ? "" : llamaManager.apiKey,
            personalDictionary: settings.personalDictionary.union(leavingAlone),
            ignoredWords: corrector.sessionIgnoredWords
        )
    }

    /// - Returns: the suggestion, and whether the next one for this text may be better.
    private func newAnswer(
        to text: String,
        under conditions: SentenceAnswers.Conditions,
        isTypingCheck: Bool
    ) async throws -> (answer: GrammarCheckResult?, mayGetBetter: Bool) {
        let personalDictionary = conditions.personalDictionary
        if conditions.engine == .appleIntelligence {
            appleEngine.prewarmStandby()
            return (try await appleEngine.proofread(text, personalDictionary: personalDictionary), false)
        }
        let corrector = self.corrector
        let localModel = self.localModel
        let judgeAccess = self.judgeAccess
        let serverPort = llamaManager.port
        // Without one the fixer never asks about a word, and then no answer is better than this one.
        let hasWordJudge = llamaManager.wordJudgeEndpoint != nil
        var mayGetBetter = false
        // Every step from here to the suggestion (the typo fixer first for some models,
        // what is sent and how, the check of the reply) is GrammarProofreader.suggestion.
        let result = try await GrammarProofreader.suggestion(
            for: text,
            engine: conditions.engine,
            personalDictionary: personalDictionary,
            // This sentence is on its way to the model in any case, so the fixer may ask it about a
            // word of it, whatever the switch for suggestions says.
            typoFixer: { typed in
                let before = corrector.wordsWithoutAnswer
                defer { if hasWordJudge, corrector.wordsWithoutAnswer != before { mayGetBetter = true } }
                return judgeAccess.whileCleaningForProofread {
                    GrammarProofreader.typoFixed(typed, by: corrector, personalDictionary: personalDictionary)
                }
            },
            ask: { sent, withExamples in
                try await judgeAccess.whileProofreading(isTypingCheck: isTypingCheck) {
                    try await localModel.reply(
                        to: sent, port: serverPort, apiKey: conditions.serverKey, includeFewShot: withExamples,
                        plainly: conditions.engine.asksPlainly
                    )
                }
            }
        )
        return (result, mayGetBetter)
    }

    // MARK: Fixes of the sentence that go in by themselves (`SentenceByItself`)

    /// The limits of the model that is in use. Nil: nothing goes in by itself.
    private var sureFixes: SureFixes? {
        guard settings.fixesGrammarAsYouType, settings.floatingGrammarPill, llamaManager.isServing, !llamaManager.isUsingAppleIntelligence else { return nil }
        return llamaManager.measuredModel?.sureFixes
    }

    /// Another field, or another place in this one.
    private func anotherTextBegins() {
        lineWasEdited = false
        byItself.forget()
    }

    /// The places where the instant fixes leave words alone, and every line that was changed in another way than by typing on at its end.
    private func mayFixTheSentence(in bundleId: String, guardsCommands: Bool) -> Bool {
        inputSource.isPlainKeyboardLayout && !buffer.lineTainted && !lineWasEdited && placeLeftAlone(in: bundleId, guardsCommands: guardsCommands) == nil
    }

    /// Some time has gone by since the key: whether the same line is still being typed, with nothing since but letters of the next word.
    private func isStillTyping(behind asked: String, in bundleId: String) -> Bool {
        buffer.appBundleId == bundleId && buffer.text.hasPrefix(asked) && NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundleId
            && settings.isEnabled && !settings.isAppIgnored(bundleId) && !IsSecureEventInputEnabled()
    }

    /// What stands in front of the caret, where that may be changed: by the same proof as for an instant fix (`liveCorrection`), and only
    /// where nothing follows on the line. `isWhole`: it begins where the field does.
    private func textToFix(beforeReturn: Bool = false) -> (text: String, isWhole: Bool)? {
        let typed = buffer.text
        if buffer.isTerminalApp {
            // (Whether the first word is the end of another one: `SentenceByItself.fix` leaves that one alone)
            return terminalDisplaysTypedLine(typed) ? (typed, true) : nil
        }
        let caret = AccessibilityContext.caretContext(maxUTF16Length: 800, looksForAList: beforeReturn)
        guard caret.kind == .editableText, !caret.offersAList, let text = caret.textBeforeCaret.map(SentenceByItself.plain),
              !AccessibilityContext.lineGoesOnBehindTheCaret()
        else { return nil }
        debug.fieldShows(text)
        return (text, caret.reachesFieldStart)
    }

    /// Behind a shortcut: all that stands in the field was typed since, as after Command-A and Delete. Then the line is a new one. Looked for
    /// at its first words only, and not where the field is slow to read.
    /// - Parameter key: the one that is being handled. It is not in the field yet.
    private func fieldWasEmptied(before key: String) -> Bool {
        guard !buffer.isTerminalApp, !sentenceCheck.readingIsSlow, buffer.text.split(whereSeparator: \.isWhitespace).count < 3,
              let front = sentenceCheck.lookAtAWord({ textToFix() }), front.isWhole
        else { return false }
        return SentenceByItself.isAllTyped(front.text, typed: buffer.text, key: key)
    }

    /// The word is finished, and the key goes on: asks about the sentence, and puts in what is sure of the answer.
    private func askAboutTheSentence(after typed: String) {
        let bundleId = buffer.appBundleId, asked = buffer.text
        if lineWasEdited, sureFixes != nil, fieldWasEmptied(before: typed) { anotherTextBegins() }
        guard sureFixes != nil, typed == " " || !buffer.isTerminalApp,
              mayFixTheSentence(in: bundleId, guardsCommands: settings.smartTerminalCommandGuard)
        else { return }
        let justPutBack = learner.wordsJustPutBack(in: buffer)
        byItself.wordEnded(
            beside: sentenceCheck,
            read: { [weak self] in
                guard let self, self.isStillTyping(behind: asked, in: bundleId), let front = self.textToFix() else { return nil }
                // Letters of the next word may be there already
                let since = self.buffer.text.dropFirst(asked.count)
                guard front.text.hasSuffix(since) else { return nil }
                return SentenceByItself.sentence(atTheEndOf: String(front.text.dropLast(since.count)), typed: asked, isWhole: front.isWhole)
            },
            ask: { [weak self] text in
                try await self?.debug.askedAhead(text, typed: asked) { try await self?.proofreadText(text, leavingAlone: justPutBack, isTypingCheck: true) }
            },
            answered: { [weak self] in self?.putTheSentenceRight(ifStillAt: asked, in: bundleId) }
        )
    }

    /// The answer is there. If no letter has been typed since, now is the moment with the least to take back; if one has, it is the end of
    /// that word.
    private func putTheSentenceRight(ifStillAt asked: String, in bundleId: String) {
        guard let limits = sureFixes else { return }
        byItself.tellsWhatStays(limits)
        guard byItself.hasAFix(limits), buffer.text == asked, !returnIsWaiting, let keyTap else { return }
        keyTap.whileKeysWait { [weak self] in
            guard let self, self.isStillTyping(behind: asked, in: bundleId), self.buffer.text == asked,
                  let fix = self.sentenceFixBetweenWords(in: bundleId)
            else { return }
            let inTerminal = self.buffer.isTerminalApp
            guard let keys = self.replacer.keys(replacing: fix.keys.original, with: fix.keys.replacement, inTerminal: inTerminal),
                  self.replacer.send(keys, self.replacer.pace(inTerminal: inTerminal))
            else { return }
            self.lastAutoCorrection = LastAutoCorrection(
                originalWord: fix.keys.word, correctedWord: fix.keys.meant, delimiter: fix.keys.behind,
                timestamp: Date(), appBundleId: bundleId, ofTheSentence: fix
            )
            self.learner.noteSentenceFix(fix, buffer: self.buffer)
            self.noteSentenceFix(fix, delimiter: "", in: bundleId)
            // (no key was pressed that took the signs of the old words off the screen)
            self.floatingPill.hideOverlaysOnly()
            let typingTime = keys.reduce(0) { $0 + $1.pauseAfter }
            self.inspectFocusedField(self.pace(afterTyping: " ").later(by: typingTime), preferAXField: !inTerminal)
        }
    }

    private func noteSentenceFix(_ fix: SentenceByItself.Fix, delimiter: String, in bundleId: String) {
        debug.wordStays()
        for step in fix.steps { debug.byItself(step.word, step.meant) }
        noteLiveFix(fix.keys, delimiter: delimiter, in: bundleId, kind: .grammarFix)
        byItself.noteMade()
    }

    private func sentenceFixBetweenWords(in bundleId: String) -> SentenceByItself.Fix? {
        guard let limits = sureFixes, byItself.hasAFix(limits),
              mayFixTheSentence(in: bundleId, guardsCommands: settings.smartTerminalCommandGuard), let front = textToFix()
        else { return nil }
        return sentenceFix(in: front.text, typed: buffer, limits: limits, at: .betweenWords)
    }

    private func sentenceFix(in text: String, typed: KeystrokeBuffer, limits: SureFixes, at moment: SentenceByItself.Moment) -> SentenceByItself.Fix? {
        byItself.fix(
            in: text, buffer: typed, limits: limits, at: moment, pace: replacer.keyPace(inTerminal: typed.isTerminalApp),
            cameBack: { [learner] in learner.cameBack($0, after: $1, in: typed.appBundleId) }
        )
    }

    /// The last moment: what is sure of the whole line. The model is asked about it and waited for, but not beyond `latest`. A line that
    /// reads as a command stays in a terminal whatever the setting says.
    /// - Parameter span: the fix of the last word, which goes in first.
    /// - Returns: the fix, and both as one.
    private func sentenceFixBeforeReturn(
        after span: LiveFix?, in bundleId: String, before latest: DispatchTime
    ) -> (fix: SentenceByItself.Fix, whole: LiveFix)? {
        guard let limits = sureFixes, buffer.wordCount > 1, mayFixTheSentence(in: bundleId, guardsCommands: true),
              let front = textToFix(beforeReturn: true), span == nil || front.text.hasSuffix(span!.original)
        else { return nil }
        var text = front.text, typed = buffer
        if let span {
            text = String(text.dropLast(span.original.count)) + span.replacement
            typed.replaceTrailingWord(oldLength: span.original.count, with: span.replacement, delimiter: "")
        }
        guard let sentence = SentenceByItself.sentence(atTheEndOf: text, typed: typed.text, isWhole: front.isWhole),
              let conditions = try? answerConditions(leavingAlone: [])
        else { return nil }
        if let known = answers.known(sentence, under: conditions) {
            byItself.remember(known, about: sentence)
        } else {
            giveUpCheck()
            let port = llamaManager.port, localModel = self.localModel
            byItself.askBeforeReturn(about: sentence, before: latest, debug: { [debug, buffer] in debug.askedAtReturn(sentence, typed: buffer.text) }) { text in
                try await GrammarProofreader.suggestion(
                    for: text, engine: conditions.engine, personalDictionary: conditions.personalDictionary, typoFixer: { $0 },
                    ask: { sent, withExamples in
                        try await localModel.reply(
                            to: sent, port: port, apiKey: conditions.serverKey, includeFewShot: withExamples, plainly: conditions.engine.asksPlainly
                        )
                    }
                )
            }
        }
        guard let fix = sentenceFix(in: text, typed: typed, limits: limits, at: .beforeReturn) else { return nil }
        let whole = span.map { LiveFix.both($0, fix.keys, in: front.text) } ?? fix.keys
        return SentenceByItself.isShortEnough(whole, at: replacer.keyPace(inTerminal: buffer.isTerminalApp), .beforeReturn) ? (fix, whole) : nil
    }

    /// Nothing of the check under way is shown any more, its request is cancelled, and the model is
    /// free for the next question.
    func giveUpCheck() {
        sentenceCheck.giveUp()
        judgeAccess.giveUpTypingCheck()
    }

    /// Only while the text somebody types is checked in any case.
    private var mayKeepAnswers: Bool {
        isAccessibilityGranted && settings.isEnabled && settings.floatingGrammarPill
    }

    /// The last answers hold sentences somebody wrote. Nothing of them stays once checking is off.
    private func forgetAnswers() {
        answers.forget()
        byItself.forget()
        rememberingJudge?.forget()
        corrector.forgetLastSentence()
    }

    /// What was read in the field, for the suggestion that is shown for it.
    private struct FieldReading {
        let context: FocusedContext
        /// Where the sentence stands in the field; nil when it comes from the keystroke log.
        let sentenceRange: NSRange?
    }

    /// How soon a check asks and shows after this character. The Playground asks here too.
    func pace(afterTyping typed: String) -> CheckPace {
        .after(typed: typed, quietTime: rhythm.quietTime)
    }

    /// Checks the sentence at the cursor in place of the check under way, at this pace: it is read
    /// from the text field (in a terminal from the keys that were typed), the model is asked, and
    /// underlines and badge come up when the person pauses (`SentenceCheck`).
    public func inspectFocusedField(_ pace: CheckPace, preferAXField: Bool) {
        giveUpCheck()
        // Without the permission nothing is read, even where macOS would still answer until WriteRight
        // is quit.
        debug.checksNeed(permission: isAccessibilityGranted, isEnabled: settings.isEnabled, suggestions: settings.floatingGrammarPill, model: llamaManager.state.isReady)
        guard isAccessibilityGranted, settings.isEnabled, settings.floatingGrammarPill, llamaManager.state.isReady else { return }
        llamaManager.stayAwake(isWriting: pace.isOfWriting, settings: settings)

        let typed = buffer.text
        // Read now, not when the check runs: Option-Tab may be pressed in between, and what it
        // applies must not change the word that was put back a moment before.
        let justPutBack = learner.wordsJustPutBack(in: buffer)

        sentenceCheck.debug = debug.check(typed: typed)
        sentenceCheck.begin(
            pace,
            read: { [weak self] toShow in
                self?.lookAtField(preferAXField: preferAXField, typed: typed, toShow: toShow) ?? .leaveAlone
            },
            ask: { [weak self] sentence in
                do {
                    return try await self?.proofreadText(sentence, leavingAlone: justPutBack, isTypingCheck: true)
                } catch is ModelNotRunning {
                    return nil
                }
            },
            show: { [weak self] result, field in self?.show(result, for: field) },
            showNothing: { [weak self] in self?.floatingPill.hideSuggestion() }
        )
    }

    /// - Parameters:
    ///   - typed: what the keystroke log held when the check was started.
    ///   - toShow: something is about to be shown, so it is asked where things are, too.
    private func lookAtField(preferAXField: Bool, typed: String, toShow: Bool) -> SentenceCheck.Look<FieldReading> {
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        DebugCheck.looks(at: .app)
        guard !front.isEmpty, front != Bundle.main.bundleIdentifier, !settings.isAppIgnored(front) else { return .leaveAlone }
        // The checks may have been switched off, or the permission taken away, since the last key.
        DebugCheck.looks(at: .switches)
        guard isAccessibilityGranted, settings.isEnabled, settings.floatingGrammarPill else { return .leaveAlone }

        // It says so for a password field and while Secure Input is on, and has read no text then.
        let context = AccessibilityContext.captureFocusedContext(readsPlaces: toShow)
        DebugCheck.looks(at: .secureField)
        guard !context.isSecureField else { return .leaveAlone }

        var draft = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        var range: NSRange?
        if preferAXField,
           !context.isTerminalApp,
           let fullVal = context.fullValue,
           let extracted = WordDiff.extractActiveSentence(from: fullVal, caretUTF16Location: context.caretUTF16Location)
        {
            draft = extracted.sentence
            range = extracted.range
            debug.fieldShows(draft)
        } else {
            DebugCheck.looks(at: .commandLine)
            guard !buffer.isShellCommandLine(guardEnabled: settings.smartTerminalCommandGuard) else { return .leaveAlone }
            DebugCheck.looks(at: .typedSince)
            guard buffer.text == typed, buffer.appBundleId == front else { return .leaveAlone }
            // The keystroke log is used as the draft only where it is known to be text on screen:
            // an echoing terminal, or a real text element whose value just cannot be read. Never
            // for a remote screen, VM window or canvas, where it could be a password.
            debug.fieldShows(nil)
            DebugCheck.looks(at: .onScreen)
            if context.isTerminalApp {
                guard terminalDisplaysTypedLine(typed) else { return .leaveAlone }
            } else {
                guard AccessibilityContext.isEditableTextElement(role: context.elementRole, element: context.element) else {
                    return .leaveAlone
                }
            }
        }

        DebugCheck.looks(at: .dismissed)
        guard draft.count >= 4 else { return .tooShort }
        guard !dismissedOriginals.contains(draft) else { return .leaveAlone }
        return .sentence(draft, FieldReading(context: context, sentenceRange: range))
    }

    /// Shows the underlines and the badge for a suggestion in the field that was read just now.
    private func show(_ result: GrammarCheckResult, for field: FieldReading) {
        lastLatencyMs = result.latencyMs
        // It would take a picture out of the message, or a mention that stands there as one.
        guard TextChange.changes(from: result.original, to: result.corrected) != nil else {
            DebugCheck.doesNotShow(because: .picture)
            return floatingPill.hideSuggestion()
        }
        let context = field.context
        let spans = WordDiff.issueSpans(original: result.original, corrected: result.corrected)

        var spanRects: [CGRect] = []
        var sentenceHighlightRects: [CGRect] = []
        var around = FieldSurroundings(context: context)
        if context.isTerminalApp {
            // `lookAtField` has just seen the terminal show this line. Where it does not say where the line is,
            // there is the badge in the title bar and no underline.
            around.line = TerminalScreen.place(of: result.original, flagged: spans.map(\.rangeInSentence), in: around)
            spanRects = around.line?.flagged ?? []
        } else if let el = context.element, let baseRange = field.sentenceRange {
            let absRanges = spans.map {
                NSRange(location: baseRange.location + $0.rangeInSentence.location, length: $0.rangeInSentence.length)
            }
            spanRects = AccessibilityContext.screenRectsForUTF16Ranges(
                absRanges,
                in: el,
                fullText: context.fullValue,
                clippedTo: context.elementScreenFrame
            )
            let wholeRects = AccessibilityContext.screenRectsForUTF16Ranges(
                [baseRange],
                in: el,
                fullText: context.fullValue,
                clippedTo: context.elementScreenFrame
            )
            // Use whole-sentence highlight when it sits cleanly on a single line
            if let first = wholeRects.first, first.height <= 38 {
                sentenceHighlightRects = [first]
            }
        }

        let suggestion = GrammarSuggestion(
            original: result.original,
            corrected: result.corrected,
            diffs: WordDiff.diff(original: result.original, corrected: result.corrected),
            issueSpans: spans,
            sentenceRangeInField: field.sentenceRange,
            sourceAppBundleId: context.appBundleId,
            isTerminalBuffer: context.isTerminalApp,
            latencyMs: result.latencyMs
        )
        bindExternalPillCallbacks()
        floatingPill.presentSuggestion(
            suggestion,
            spanRects: spanRects,
            sentenceHighlightRects: sentenceHighlightRects,
            around: around
        )
    }

    public func dismissCurrentSuggestion() {
        if let suggestion = floatingPill.currentSuggestion {
            // Bounded: dismissed sentences are not kept in memory for the life of the process
            if dismissedOriginals.count >= 100 {
                dismissedOriginals.removeAll()
            }
            dismissedOriginals.insert(suggestion.original)
            learner.noteDismissal(original: suggestion.original, corrected: suggestion.corrected, from: suggestion.sourceAppBundleId)
        }
        floatingPill.hideAll()
    }

    public func applyCurrentSuggestion() {
        guard let keyTap else { return }
        keyTap.whileKeysWait { [weak self] in
            await self?.applySuggestionNow()
        }
    }

    /// To be called while `keyTap` holds the keys.
    private func applySuggestionNow() async {
        guard let suggestion = floatingPill.suggestionToApply() else { return }
        let context = await contextToTypeInto()
        if let source = suggestion.sourceAppBundleId, source != context.appBundleId {
            // Focus moved to another app since the suggestion was made: never type into it.
            floatingPill.hideAll()
            return
        }
        let currentBuf = buffer.text
        let moved = buffer.cursorMoved

        floatingPill.hideAll()
        dismissedOriginals.remove(suggestion.original)

        let outcome = await replacer.applyFullSuggestion(
            suggestion,
            currentBufferText: currentBuf,
            cursorMoved: moved,
            context: context,
            brokenOff: { [weak self] in self?.suggestionWasBrokenOff(context) }
        )

        debug.applied(suggestion.original, suggestion.corrected, outcome)
        if outcome == .done {
            if let plan = KeystrokeBuffer.tailReplacementPlan(
                buffer: currentBuf,
                original: suggestion.original,
                corrected: suggestion.corrected
            ) {
                buffer.replaceText(with: plan.newBufferText)
            } else {
                let hadTrailingSpace = currentBuf.hasSuffix(" ")
                buffer.replaceText(with: suggestion.corrected + (hadTrailingSpace && !suggestion.corrected.hasSuffix(" ") ? " " : ""))
            }
            buffer.cursorMoved = false
            recordCorrection(
                original: suggestion.original,
                corrected: suggestion.corrected,
                kind: .grammarFix,
                appName: context.appName
            )
            floatingPill.showToast("Fixed", style: .success, near: context, duration: 1.2)
        } else {
            saysItIsCopied(outcome, near: context)
        }
    }

    /// What is in the field that a suggestion is to be put into. An app that was made for the iPad gets a second if it is busy: there every
    /// other way would replace the whole sentence.
    private func contextToTypeInto() async -> FocusedContext {
        var context = AccessibilityContext.captureFocusedContext()
        let began = ReturnInIPadApps.now
        while context.fullValue == nil, !context.isSecureField, ReturnInIPadApps.now - began < 1,
              AccessibilityContext.isMadeForIPad(NSWorkspace.shared.frontmostApplication), keyTap?.holdOn() == true
        {
            await ReturnInIPadApps.pause()
            context = AccessibilityContext.captureFocusedContext()
        }
        return context
    }

    /// A suggestion that did not go in, or not all of it.
    private func saysItIsCopied(_ outcome: TextChange.Outcome, near context: FocusedContext, duration: TimeInterval = 1.8) {
        guard outcome == .partly else { return floatingPill.showToast("Correction copied. Press ⌘V to paste.", near: context, duration: duration) }
        // With the whole sentence pasted behind it, it would stand there twice.
        invalidateTypedText(in: context.appBundleId)
        floatingPill.showToast("Only partly corrected. The whole sentence is copied.", style: .problem, near: context, duration: 3)
    }

    /// Another app came to the front while the keys of a suggestion were being sent: the rest of them
    /// was not meant for it. The corrected sentence is on the clipboard.
    private func suggestionWasBrokenOff(_ context: FocusedContext) {
        floatingPill.showToast("Correction copied. Press ⌘V to paste.", near: context, duration: 3.0)
    }

    public func triggerOnDemandGrammarFix() {
        if floatingPill.hasSuggestionOnScreen {
            applyCurrentSuggestion()
            return
        }

        guard llamaManager.state.isReady else {
            let ctx = AccessibilityContext.captureFocusedContext()
            floatingPill.showToast(llamaManager.state.notReadyHint, style: .problem, near: ctx)
            return
        }

        let context = AccessibilityContext.captureFocusedContext()
        guard !context.isSecureField else { return }

        // 1. Direct AX selected text
        if let sel = context.selectedText?.trimmingCharacters(in: .whitespacesAndNewlines), sel.count >= 3 {
            runImmediateFix(text: sel, sentenceRange: nil, context: context, isBufferReplacement: false)
            return
        }

        // 2. Active sentence in focused non-terminal AX text field (Gmail, Notes, Mail, Slack)
        if !context.isTerminalApp,
           let fullVal = context.fullValue,
           let extracted = WordDiff.extractActiveSentence(from: fullVal, caretUTF16Location: context.caretUTF16Location)
        {
            runImmediateFix(text: extracted.sentence, sentenceRange: extracted.range, context: context, isBufferReplacement: false)
            return
        }

        // 3. Current tracked typing buffer (Terminal / CLI prompts)
        let bufTrimmed = buffer.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if bufTrimmed.count >= 3
            && !buffer.isShellCommandLine(guardEnabled: settings.smartTerminalCommandGuard)
            && terminalDisplaysTypedLine(buffer.text)
        {
            runImmediateFix(text: bufTrimmed, sentenceRange: nil, context: context, isBufferReplacement: true)
            return
        }

        // 4. Fallback: try Cmd+C for selected text
        replacer.captureSelectionViaCopyCommand { [weak self] copied in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let rawCopied = copied ?? ""
                let copied = rawCopied.trimmingCharacters(in: .whitespacesAndNewlines)
                guard copied.count >= 3 else {
                    self.floatingPill.showToast("Type a sentence or select text first.", near: context)
                    return
                }
                let updatedCtx = FocusedContext(
                    appBundleId: context.appBundleId,
                    appName: context.appName,
                    isSecureField: false,
                    isTerminalApp: context.isTerminalApp,
                    element: context.element,
                    elementRole: context.elementRole,
                    selectedText: rawCopied,
                    fullValue: context.fullValue,
                    caretUTF16Location: context.caretUTF16Location,
                    isValueSettable: context.isValueSettable,
                    isSelectedTextSettable: context.isSelectedTextSettable,
                    elementScreenFrame: context.elementScreenFrame,
                    caretRect: context.caretRect,
                    windowFrame: context.windowFrame
                )
                self.runImmediateFix(
                    text: copied,
                    sentenceRange: nil,
                    context: updatedCtx,
                    isBufferReplacement: false,
                    reusesCapturedContext: true
                )
            }
        }
    }

    private func runImmediateFix(
        text: String,
        sentenceRange: NSRange?,
        context: FocusedContext,
        isBufferReplacement: Bool,
        reusesCapturedContext: Bool = false
    ) {
        // The model returns at most a few hundred words. A longer passage would come back cut off.
        guard text.count <= Self.maxOnDemandCharacters else {
            floatingPill.showToast(
                "Too long to fix in one go. Select up to \(Self.maxOnDemandCharacters) characters.",
                near: context,
                duration: 3.0
            )
            return
        }
        giveUpCheck()
        // (What a terminal shows of the line it has just been asked about: `terminalDisplaysTypedLine`)
        if !isBufferReplacement || !context.isTerminalApp { debug.fieldShows(isBufferReplacement ? nil : text) }
        llamaManager.stayAwake(isWriting: true, settings: settings)
        // Every way this ends takes the message away or puts another one in its place
        floatingPill.showToast("Checking…", style: .working, near: context, duration: GivableReply.longestReply)

        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                guard let result = try await self.debug.askedFor(text, { try await self.proofreadText(text) }) else {
                    let answer = await GrammarProofreader.nothingToOffer(
                        for: text, personalDictionary: self.settings.personalDictionary
                    )
                    self.floatingPill.showToast(
                        answer.shortMessage, style: answer.isClean ? .success : .info, near: context,
                        duration: answer.isClean ? 1.8 : 3.0
                    )
                    return
                }
                self.lastLatencyMs = result.latencyMs
                let diffs = WordDiff.diff(original: result.original, corrected: result.corrected)
                let spans = WordDiff.issueSpans(original: result.original, corrected: result.corrected)
                guard !self.returnIsWaiting else { return self.floatingPill.hideAll() } // (the message is being sent)
                let suggestion = GrammarSuggestion(
                    original: result.original,
                    corrected: result.corrected,
                    diffs: diffs,
                    issueSpans: spans,
                    sentenceRangeInField: sentenceRange,
                    sourceAppBundleId: context.appBundleId,
                    isTerminalBuffer: context.isTerminalApp,
                    latencyMs: result.latencyMs
                )

                self.floatingPill.hideAll()

                // Whatever is typed from now on waits until the correction is in the text, and what
                // was typed before is noted first.
                self.keyTap?.hold()
                defer { self.keyTap?.release() }
                await withCheckedContinuation { noted in
                    DispatchQueue.main.async { noted.resume() }
                }

                // The model took a while. Apply against what is on screen NOW, not the snapshot taken
                // before the request: the user may have kept typing or switched apps meanwhile.
                let liveContext = await self.contextToTypeInto()
                guard liveContext.appBundleId == context.appBundleId else {
                    self.replacer.copyToClipboard(suggestion.corrected)
                    self.floatingPill.showToast("Correction copied. Press ⌘V to paste.", near: liveContext, duration: 2.0)
                    return
                }
                // A selection captured with ⌘C is not visible through Accessibility, so that one path
                // keeps the context it was captured with.
                let applyContext = reusesCapturedContext ? context : liveContext
                let liveBuffer = self.buffer.text
                let outcome = await self.replacer.applyFullSuggestion(
                    suggestion,
                    currentBufferText: isBufferReplacement ? liveBuffer : "",
                    cursorMoved: isBufferReplacement ? self.buffer.cursorMoved : true,
                    context: applyContext,
                    brokenOff: { [weak self] in self?.suggestionWasBrokenOff(applyContext) }
                )

                self.debug.applied(suggestion.original, suggestion.corrected, outcome, by: .askedFor)
                if outcome == .done {
                    if isBufferReplacement {
                        self.buffer.replaceText(with: KeystrokeBuffer.tailReplacementPlan(
                            buffer: liveBuffer,
                            original: suggestion.original,
                            corrected: suggestion.corrected
                        )?.newBufferText ?? suggestion.corrected)
                        self.buffer.cursorMoved = false
                    }
                    self.recordCorrection(
                        original: suggestion.original,
                        corrected: suggestion.corrected,
                        kind: .grammarFix,
                        appName: context.appName
                    )
                    self.floatingPill.showToast("Fixed · \(result.latencyMs) ms", style: .success, near: context, duration: 1.4)
                } else {
                    self.saysItIsCopied(outcome, near: context, duration: 2)
                }
            } catch {
                self.floatingPill.showToast("The check did not work", style: .problem, near: context)
            }
        }
    }
}
