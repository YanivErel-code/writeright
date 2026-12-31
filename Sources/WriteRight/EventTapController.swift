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
    public let localLLM = LocalGrammarLLM()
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
    private var permissionTimer: Timer?
    private var grammarDebounceTask: Task<Void, Never>?
    private var appObserver: NSObjectProtocol?
    private var pauseObserver: AnyCancellable?
    private var globalScrollMonitor: Any?
    private var localScrollMonitor: Any?
    private var lastStandingSkipNote: [SkipReason: Date] = [:]
    /// Whether the instant fixer may put its question to the grammar model right now (see `init`).
    private let judgeAccess = WordJudgeAccess()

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
        corrector.wordJudge = ModelWordJudge(scorer: LlamaNextWordScorer(endpoint: { [weak self] in
            WordJudgeAccess.onMainThread {
                guard let self else { return nil }
                return self.judgeAccess.endpoint(
                    suggestionsOn: self.settings.floatingGrammarPill,
                    server: self.llamaManager.wordJudgeEndpoint
                )
            }
        }))

        bindExternalPillCallbacks()
        replacer.send = { [weak self] keys, pace in
            guard let self, let keyTap = self.keyTap else { return false }
            self.correctedBundleId = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            return keyTap.send(keys, pace: pace)
        }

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

        pauseObserver = settings.$isEnabled.combineLatest(settings.$ignoredApps)
            .receive(on: DispatchQueue.main) // they are published before they are set
            .sink { [weak self] _, _ in self?.tellListenerWhetherPaused() }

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
            inspectFocusedField(delayMs: 400, preferAXField: true)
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
        grammarDebounceTask?.cancel()
        grammarDebounceTask = nil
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
            grammarDebounceTask?.cancel()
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
    }

    /// "Paused means off": the listener then lets every key go on without a look at it.
    private func tellListenerWhetherPaused() {
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        keyTap?.setPaused(!settings.isEnabled || settings.isAppIgnored(front))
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
            self?.inspectFocusedField(delayMs: 350, preferAXField: true)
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
        lastAutoCorrection = nil
        grammarDebounceTask?.cancel()
        floatingPill.hideAll()
        wakeAccessibilityIfChecking(app)
        // Inspect whatever editable text box is focused in the newly activated app
        inspectFocusedField(delayMs: 320, preferAXField: true)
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
        learner.forgetRecent()
        noteSkip(.tookTooLong)
    }

    /// Mouse clicks: keep clicks inside our hover card / compact badge intact;
    /// clicking into any external field re-inspects that field so underlines + badge appear right away!
    func mouseWentDown() {
        if floatingPill.containsScreenPoint(NSEvent.mouseLocation) {
            return
        }
        let activeBundleId = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? frontmostBundleId
        if activeBundleId == Bundle.main.bundleIdentifier {
            return
        }
        buffer.startSomewhere(appBundleId: activeBundleId)
        lastAutoCorrection = nil
        grammarDebounceTask?.cancel()
        floatingPill.hideAll()
        if settings.isEnabled && settings.floatingGrammarPill && !settings.isAppIgnored(activeBundleId) {
            inspectFocusedField(delayMs: 240, preferAXField: true)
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
            frontmostBundleId = activeBundleId
            frontmostAppName = NSWorkspace.shared.frontmostApplication?.localizedName ?? "App"
        }

        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        let flags = event.flags
        let hasCmd = flags.contains(.maskCommand)
        let hasCtrl = flags.contains(.maskControl)
        let hasAlt = flags.contains(.maskAlternate)
        let hasShift = flags.contains(.maskShift)
        learner.noteKeyDown(event, buffer: buffer, plainLayout: inputSource.isPlainKeyboardLayout)

        // Nothing of WriteRight lies over the text while it changes, and the card stays shut for
        // a moment after any key.
        floatingPill.keyPressed(
            TypedKey.effect(keyCode: keyCode, command: hasCmd, control: hasCtrl, option: hasAlt, shift: hasShift)
        )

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
            return .pass
        }

        // Command or Control shortcuts alter editor/terminal state -> reset buffer & inspect after
        if hasCmd || hasCtrl {
            if buffer.isTerminalApp {
                // Ctrl+C and Ctrl+U leave an empty prompt. Any other shortcut (history search, paste,
                // word kills, completion) leaves a line this app has not seen in full.
                if hasCtrl && !hasCmd && (keyCode == 8 || keyCode == 32) {
                    buffer.startFreshLine()
                } else {
                    buffer.invalidateLine()
                }
            } else {
                buffer.reset(appBundleId: activeBundleId)
            }
            lastAutoCorrection = nil
            grammarDebounceTask?.cancel()
            floatingPill.hideAll()
            // After Cmd+V paste or Cmd+Z undo in a regular app, re-check the field cleanly
            if hasCmd && (keyCode == 9 || keyCode == 6) {
                inspectFocusedField(delayMs: 350, preferAXField: true)
            }
            return .pass
        }

        // Arrow & navigation keys
        if Self.navigationKeyCodes.contains(keyCode) || keyCode == 117 {
            invalidateTypedText(in: activeBundleId)
            lastAutoCorrection = nil
            if !buffer.isTerminalApp {
                inspectFocusedField(delayMs: 350, preferAXField: true)
            }
            return .pass
        }

        // Return (36), Enter (76), or plain Tab (48)
        if keyCode == 36 || keyCode == 76 || keyCode == 48 {
            if keyCode == 48 {
                if buffer.isTerminalApp {
                    buffer.invalidateLine() // Tab completion: the shell wrote part of this line
                } else {
                    buffer.reset(appBundleId: activeBundleId)
                }
            } else {
                buffer.submitLine()
            }
            corrector.resetCapsLockStreak()
            lastAutoCorrection = nil
            grammarDebounceTask?.cancel()
            if keyCode == 48 {
                floatingPill.hideAll()
            } else {
                floatingPill.lineEnded()
            }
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
                    learner.noteUndo(original: last.originalWord, replacement: last.correctedWord, buffer: buffer)
                    let toDrop = last.correctedWord.count + last.delimiter.count
                    buffer.replaceTrailingWord(oldLength: toDrop, with: last.originalWord, delimiter: last.delimiter)
                    // In place of the check that was scheduled with the fix. This one leaves the word
                    // alone that is being put back (`wordsJustPutBack`): what it is, the next key says.
                    // The signs of the sentence's other mistakes went with this key, and Option-Tab is
                    // held until a check has answered.
                    inspectFocusedField(delayMs: 350, preferAXField: !buffer.isTerminalApp)
                }
            }
            lastAutoCorrection = nil
            if hasAlt {
                invalidateTypedText(in: activeBundleId) // Option+Delete removes a whole word
            } else {
                buffer.handleBackspace()
            }
            floatingPill.hideOverlaysOnly()
            inspectFocusedField(delayMs: 350, preferAXField: !buffer.isTerminalApp)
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
                inspectFocusedField(delayMs: 350, preferAXField: true)
            }
            return .pass
        }

        guard let typed = KeyTap.typedText(of: event) else {
            return .pass
        }

        // Control characters and function keys (F-keys, Help, Clear... arrive as private-use code
        // points) are not text.
        if typed.unicodeScalars.allSatisfy({ $0.value < 32 || $0.value == 127 || (0xF700...0xF8FF).contains($0.value) }) {
            return .pass
        }

        // Word boundary delimiter -> Tier 1 live typo, Caps-Lock & sentence-start capitalization
        if Self.delimiterSet.contains(typed) {
            var liveSpan: (oldLength: Int, original: String, replacement: String)?
            if mayAct && settings.liveTypoAutoCorrect {
                switch liveCorrection(afterDelimiter: typed, in: activeBundleId) {
                case .fix(let span): liveSpan = span
                case .heldBack(let reason): noteSkip(reason)
                case .nothingToFix: break
                }
            }
            let inTerminal = buffer.isTerminalApp
            if let span = liveSpan,
               let keys = replacer.keys(replacing: span.original, with: span.replacement, inTerminal: inTerminal)
            {
                // The delimiter is not typed again: the key itself goes on behind these.
                return KeyDecision(answer: .replace(keys, pace: replacer.pace(inTerminal: inTerminal), thenEvent: true)) { [self] in
                    correctedBundleId = activeBundleId
                    lastAutoCorrection = LastAutoCorrection(
                        originalWord: span.original,
                        correctedWord: span.replacement,
                        delimiter: typed,
                        timestamp: Date(),
                        appBundleId: activeBundleId
                    )
                    if buffer.text.hasSuffix(span.original) {
                        buffer.replaceTrailingWord(oldLength: span.oldLength, with: span.replacement, delimiter: typed)
                    } else {
                        // The fix was computed from the text in the field, which reaches further back
                        // than the keystroke log does
                        buffer.reset(appBundleId: activeBundleId)
                        buffer.append(span.replacement + typed)
                    }
                    recordCorrection(original: span.original, corrected: span.replacement, kind: .liveTypo, appName: frontmostAppName)
                    let typingMs = Int(keys.reduce(0) { $0 + $1.pauseAfter } * 1000)
                    inspectFocusedField(delayMs: 350 + typingMs, preferAXField: !inTerminal)
                }
            }

            lastAutoCorrection = nil
            buffer.append(typed)
            inspectFocusedField(delayMs: 350, preferAXField: !buffer.isTerminalApp)
            return .pass
        }

        // Regular printable character
        lastAutoCorrection = nil
        floatingPill.hideOverlaysOnly()
        buffer.append(typed)
        inspectFocusedField(delayMs: 350, preferAXField: !buffer.isTerminalApp)
        return .pass
    }

    /// The key is swallowed, and all later ones wait until the suggestion is in the text.
    private func acceptSuggestion() -> KeyDecision {
        KeyDecision(answer: .swallowAndHold(KeyTap.longestHold)) { [self] in
            applySuggestionNow()
            keyTap?.release()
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

    private typealias LiveSpan = (oldLength: Int, original: String, replacement: String)
    /// `.heldBack`: there was something to fix, and it was left alone for this reason.
    private typealias LiveCorrection = LiveCorrectionSteps.Outcome<LiveSpan, SkipReason>
    /// Text that may be corrected, and whether a capital at its very start is wanted.
    private typealias CorrectableText = (text: String, fieldStartCapital: Bool)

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
        // token than the end of a sentence, so only Space ends a word there.
        if buffer.isTerminalApp && delimiter != " " { return .nothingToFix }
        // "i.e.", "e.g.", "a.m.": a single letter followed by a dot is an abbreviation, not a word
        if delimiter == ".", (buffer.trailingToken?.count ?? 0) <= 1 { return .nothingToFix }

        let dictionary = settings.personalDictionary

        // Places where words are left alone on purpose. It is said in the "not corrected" list,
        // but only when there was something to fix, so the list does not fill up with every word.
        var heldBack: SkipReason?
        if !settings.autoCorrectInCodeEditors && AppSettings.isCodeEditor(bundleId) {
            heldBack = .codeEditor
        } else if let guardReason = buffer.commandGuardReason(guardEnabled: settings.smartTerminalCommandGuard) {
            heldBack = (guardReason == .editedLine) ? .editedLine : .commandLine
        }

        let inTerminal = buffer.isTerminalApp
        let typedText = buffer.text
        let streakBefore = corrector.capsLockStreakActive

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
                    personalDictionary: dictionary
                )
            },
            gate: {
                inTerminal ? terminalGate(typedText) : editableFieldGate()
            },
            // The learner first: a word the person put back here is left alone, and the model is not
            // asked about it. It also sees every fix before it is made, the ones the model chose too.
            decide: { allowed in
                learner.decide(on: allowed.text, buffer: buffer) {
                    corrector.correctTrailingSpan(
                        in: allowed.text,
                        allowFieldStartCapitalization: allowed.fieldStartCapital,
                        personalDictionary: dictionary,
                        resumingCapsLockStreak: streakBefore
                    )
                }
            }
        )
    }

    /// A line the terminal does not show may be a password: it is neither corrected nor shown to
    /// the model.
    private func terminalGate(_ typedText: String) -> LiveCorrectionSteps.Gate<CorrectableText, SkipReason> {
        guard terminalDisplaysTypedLine(typedText) else {
            corrector.resetCapsLockStreak()
            return .closed(.notOnScreen)
        }
        if buffer.trailingWordMayBeCut,
           !buffer.trailingWordStandsAlone(inVisibleTail: AccessibilityContext.focusedElementTextTail(maxUTF16Length: 6000))
        {
            return .closed(.editedLine)
        }
        return .open((text: typedText, fieldStartCapital: false))
    }

    private func editableFieldGate() -> LiveCorrectionSteps.Gate<CorrectableText, SkipReason> {
        let caret = AccessibilityContext.caretContext()
        guard caret.kind == .editableText,
              let textBeforeCaret = caret.textBeforeCaret,
              let typedWord = buffer.trailingWordForCorrection(),
              textBeforeCaret.hasSuffix(typedWord)
        else {
            corrector.resetCapsLockStreak()
            return .closed(.fieldNotReadable)
        }
        // A leading capital at the start of a field only where the field really starts here, and
        // only in multi-line text: not in a search box, address bar, user-name or file-name field.
        return .open((text: textBeforeCaret, fieldStartCapital: caret.reachesFieldStart && caret.isMultiLineText))
    }

    /// Terminals do not echo secrets (sudo / ssh password prompts, `read -s`), yet those keystrokes still
    /// reach the keystroke buffer. Before a terminal line is rewritten, sent to the grammar model or
    /// shown in a suggestion card, make sure the terminal is actually displaying what was typed.
    /// Always true outside terminals, where the text comes from the focused field itself.
    private func terminalDisplaysTypedLine(_ typed: String) -> Bool {
        guard buffer.isTerminalApp else { return true }
        if let visibleTail = AccessibilityContext.focusedElementTextTail(maxUTF16Length: 6000) {
            return KeystrokeBuffer.isTypedTextEchoed(typed, inVisibleTail: visibleTail)
        }
        // This terminal does not expose its text: fall back to what was just run.
        learner.noteLineNotSeenOnScreen(buffer: buffer)
        return !buffer.mayPromptForSecret
    }

    /// Inspects the currently focused text field (via Accessibility AXValue/AXStringForRange,
    /// falling back to KeystrokeBuffer in Terminal), runs local Gemma 4 proofreading,
    /// and shows inline red underlines + bottom-right `[✦ 1]` badge that pop the card on hover!
    /// - Parameter leavingAlone: words this one check treats as words of the personal dictionary.
    public func proofreadText(_ text: String, leavingAlone: Set<String> = []) async throws -> GrammarCheckResult? {
        let personalDictionary = settings.personalDictionary.union(leavingAlone)
        if llamaManager.isUsingAppleIntelligence {
            appleEngine.prewarmStandby()
            return try await appleEngine.proofread(text, personalDictionary: personalDictionary)
        }
        // Only ever send text to the server process this app started and is still running
        guard llamaManager.isServing else { throw ModelNotRunning() }
        let serverPort = llamaManager.port
        let serverKey = llamaManager.apiKey
        let corrector = self.corrector
        let localLLM = self.localLLM
        let judgeAccess = self.judgeAccess
        // Every step from here to the suggestion (the typo fixer first for the bundled model,
        // what is sent and how, the check of the reply) is GrammarProofreader.suggestion.
        let engine = GrammarProofreader.Engine.localModel(
            served: llamaManager.modelPath, chosen: settings.modelPath, measured: llamaManager.measuredModel
        )
        return try await GrammarProofreader.suggestion(
            for: text,
            engine: engine,
            personalDictionary: personalDictionary,
            // This sentence is on its way to the model in any case, so the fixer may ask it about a
            // word of it, whatever the switch for suggestions says.
            typoFixer: { typed in
                judgeAccess.whileCleaningForProofread {
                    GrammarProofreader.typoFixed(typed, by: corrector, personalDictionary: personalDictionary)
                }
            },
            ask: { sent, withExamples in
                try await judgeAccess.whileProofreading {
                    try await localLLM.reply(
                        to: sent, port: serverPort, apiKey: serverKey, includeFewShot: withExamples, plainly: engine.asksPlainly
                    )
                }
            }
        )
    }

    public func inspectFocusedField(delayMs: Int, preferAXField: Bool) {
        grammarDebounceTask?.cancel()
        // Without the permission nothing is read, even where macOS would still answer until WriteRight
        // is quit.
        guard isAccessibilityGranted, settings.isEnabled, settings.floatingGrammarPill, llamaManager.state.isReady else { return }

        let snapshotBufText = buffer.text
        let snapshotBundle = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? buffer.appBundleId
        // Read now, not when the check runs: Option-Tab may be pressed in between, and what it
        // applies must not change the word that was put back a moment before.
        let justPutBack = learner.wordsJustPutBack(in: buffer)

        grammarDebounceTask = Task { @MainActor [weak self] in
            if delayMs > 0 {
                try? await Task.sleep(nanoseconds: UInt64(delayMs) * 1_000_000)
            }
            guard !Task.isCancelled, let self else { return }

            let currentFrontBundle = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
            guard !currentFrontBundle.isEmpty,
                  currentFrontBundle != Bundle.main.bundleIdentifier,
                  !self.settings.isAppIgnored(currentFrontBundle)
            else { return }
            guard !AccessibilityContext.isSecureInputActive() else { return }

            let context = AccessibilityContext.captureFocusedContext()
            guard !context.isSecureField else { return }

            var draft: String = ""
            var sentenceRangeInField: NSRange? = nil
            var usedAXValue = false

            if preferAXField,
               !context.isTerminalApp,
               let fullVal = context.fullValue,
               let extracted = WordDiff.extractActiveSentence(
                   from: fullVal,
                   caretUTF16Location: context.caretUTF16Location
               )
            {
                draft = extracted.sentence
                sentenceRangeInField = extracted.range
                usedAXValue = true
            } else {
                guard !self.buffer.isShellCommandLine(guardEnabled: self.settings.smartTerminalCommandGuard) else {
                    return
                }
                guard self.buffer.text == snapshotBufText else { return }
                // The keystroke log is used as the draft only where it is known to be text on screen:
                // an echoing terminal, or a real text element whose value just cannot be read. Never
                // for a remote screen, VM window or canvas, where it could be a password.
                if context.isTerminalApp {
                    guard self.terminalDisplaysTypedLine(snapshotBufText) else { return }
                } else {
                    guard AccessibilityContext.isEditableTextElement(
                        role: context.elementRole,
                        element: context.element
                    ) else { return }
                }
                draft = snapshotBufText.trimmingCharacters(in: .whitespacesAndNewlines)
            }

            guard draft.count >= 4 else {
                self.floatingPill.hideSuggestion()
                return
            }

            if self.dismissedOriginals.contains(draft) {
                return
            }

            do {
                guard let result = try await self.proofreadText(draft, leavingAlone: justPutBack) else {
                    if !Task.isCancelled {
                        self.floatingPill.hideSuggestion()
                    }
                    return
                }
                guard !Task.isCancelled else { return }

                // Verify the user hasn't typed further or switched apps while Gemma 4 ran
                let postFrontBundle = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
                guard postFrontBundle == context.appBundleId else { return }
                if !usedAXValue && (self.buffer.text != snapshotBufText || snapshotBundle != postFrontBundle) {
                    return
                }

                self.lastLatencyMs = result.latencyMs
                let diffs = WordDiff.diff(original: result.original, corrected: result.corrected)
                let spans = WordDiff.issueSpans(original: result.original, corrected: result.corrected)

                var spanRects: [CGRect] = []
                var sentenceHighlightRects: [CGRect] = []
                if usedAXValue,
                   let el = context.element,
                   let baseRange = sentenceRangeInField
                {
                    let absRanges = spans.map {
                        NSRange(
                            location: baseRange.location + $0.rangeInSentence.location,
                            length: $0.rangeInSentence.length
                        )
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
                    diffs: diffs,
                    issueSpans: spans,
                    sentenceRangeInField: sentenceRangeInField,
                    sourceAppBundleId: context.appBundleId,
                    isTerminalBuffer: context.isTerminalApp,
                    latencyMs: result.latencyMs
                )

                self.bindExternalPillCallbacks()
                self.floatingPill.presentSuggestion(
                    suggestion,
                    spanRects: spanRects,
                    sentenceHighlightRects: sentenceHighlightRects,
                    around: context
                )
            } catch is ModelNotRunning {
                if !Task.isCancelled { self.floatingPill.hideSuggestion() }
            } catch {
                // Silent on background check errors
            }
        }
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
            self?.applySuggestionNow()
        }
    }

    /// To be called while `keyTap` holds the keys.
    private func applySuggestionNow() {
        guard let suggestion = floatingPill.suggestionToApply() else { return }
        let context = AccessibilityContext.captureFocusedContext()
        if let source = suggestion.sourceAppBundleId, source != context.appBundleId {
            // Focus moved to another app since the suggestion was made: never type into it.
            floatingPill.hideAll()
            return
        }
        let currentBuf = buffer.text
        let moved = buffer.cursorMoved

        floatingPill.hideAll()
        dismissedOriginals.remove(suggestion.original)

        let applied = replacer.applyFullSuggestion(
            suggestion,
            currentBufferText: currentBuf,
            cursorMoved: moved,
            context: context,
            brokenOff: { [weak self] in self?.suggestionWasBrokenOff(context) }
        )

        if applied {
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
            floatingPill.showToast("Correction copied. Press ⌘V to paste.", near: context)
        }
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
        floatingPill.showToast("Checking…", style: .working, near: context, duration: 8.0)

        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                guard let result = try await self.proofreadText(text) else {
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
                let liveContext = AccessibilityContext.captureFocusedContext()
                guard liveContext.appBundleId == context.appBundleId else {
                    self.replacer.copyToClipboard(suggestion.corrected)
                    self.floatingPill.showToast("Correction copied. Press ⌘V to paste.", near: liveContext, duration: 2.0)
                    return
                }
                // A selection captured with ⌘C is not visible through Accessibility, so that one path
                // keeps the context it was captured with.
                let applyContext = reusesCapturedContext ? context : liveContext
                let liveBuffer = self.buffer.text
                let applied = self.replacer.applyFullSuggestion(
                    suggestion,
                    currentBufferText: isBufferReplacement ? liveBuffer : "",
                    cursorMoved: isBufferReplacement ? self.buffer.cursorMoved : true,
                    context: applyContext,
                    brokenOff: { [weak self] in self?.suggestionWasBrokenOff(applyContext) }
                )

                if applied {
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
                    self.floatingPill.showToast("Correction copied. Press ⌘V to paste.", near: context, duration: 2.0)
                }
            } catch {
                self.floatingPill.showToast("The check did not work", style: .problem, near: context)
            }
        }
    }
}
