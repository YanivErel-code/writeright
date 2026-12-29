import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Combine
import WriteRightCore

@MainActor
public final class EventTapController: ObservableObject {
    @Published public private(set) var isAccessibilityGranted: Bool = false
    @Published public private(set) var isTapActive: Bool = false
    @Published public private(set) var frontmostAppName: String = ""
    @Published public private(set) var frontmostBundleId: String = ""
    @Published public private(set) var typosFixedCount: Int = 0
    @Published public private(set) var grammarFixesCount: Int = 0
    @Published public var lastLatencyMs: Int?
    @Published public private(set) var recentRecords: [CorrectionRecord] = []

    public let settings: AppSettings
    public let llamaManager: LlamaServerManager
    public let downloader: ModelDownloader
    public let corrector = FastTypoCorrector()
    public let localLLM = LocalGrammarLLM()
    public let appleEngine = AppleFoundationGrammarEngine()
    public let replacer = TextReplacer()
    public let floatingPill = FloatingPillPanelController()

    private var buffer = KeystrokeBuffer()
    private var lastAutoCorrection: LastAutoCorrection?
    private var dismissedOriginals: Set<String> = []
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var permissionTimer: Timer?
    private var grammarDebounceTask: Task<Void, Never>?
    private var appObserver: NSObjectProtocol?
    private var globalScrollMonitor: Any?
    private var localScrollMonitor: Any?

    private static let delimiterSet: Set<String> = [" ", ".", ",", "?", "!", ";", ":"]
    private static let navigationKeyCodes: Set<Int64> = [115, 116, 119, 121, 123, 124, 125, 126]

    public init(settings: AppSettings, llamaManager: LlamaServerManager, downloader: ModelDownloader? = nil) {
        self.settings = settings
        self.llamaManager = llamaManager
        self.downloader = downloader ?? ModelDownloader()

        bindExternalPillCallbacks()

        updateFrontmostApp(NSWorkspace.shared.frontmostApplication)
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
        let trusted = AccessibilityContext.isTrusted(prompt: false)
        if trusted != isAccessibilityGranted {
            isAccessibilityGranted = trusted
        }
        if trusted && eventTap == nil {
            installEventTap()
        } else if !trusted && eventTap != nil {
            teardownTap()
        }
    }

    private func bindExternalPillCallbacks() {
        floatingPill.model.onApply = { [weak self] in
            self?.applyCurrentSuggestion()
        }
        floatingPill.model.onDismiss = { [weak self] in
            self?.dismissCurrentSuggestion()
        }
    }

    private func updateFrontmostApp(_ app: NSRunningApplication?) {
        let bid = app?.bundleIdentifier ?? ""
        if bid == Bundle.main.bundleIdentifier {
            return
        }
        frontmostBundleId = bid
        frontmostAppName = app?.localizedName ?? "App"
        buffer.reset(appBundleId: bid)
        AccessibilityContext.enableManualAccessibilityIfNeeded(for: app)
    }

    private func handleAppSwitch(_ app: NSRunningApplication?) {
        guard let app else { return }
        if app.bundleIdentifier == Bundle.main.bundleIdentifier {
            floatingPill.hideAll()
            return
        }
        frontmostBundleId = app.bundleIdentifier ?? ""
        frontmostAppName = app.localizedName ?? "App"
        buffer.reset(appBundleId: frontmostBundleId)
        lastAutoCorrection = nil
        grammarDebounceTask?.cancel()
        floatingPill.hideAll()
        AccessibilityContext.enableManualAccessibilityIfNeeded(for: app)
        // Inspect whatever editable text box is focused in the newly activated app
        inspectFocusedField(delayMs: 320, preferAXField: true)
    }

    private func handleScrollEvent() {
        let activeBundleId = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        if activeBundleId == Bundle.main.bundleIdentifier { return }
        guard floatingPill.isVisible else { return }
        // Hide stale screen coordinates immediately while scrolling, then re-anchor when scroll settles
        floatingPill.hideOverlaysOnly()
        inspectFocusedField(delayMs: 350, preferAXField: true)
    }

    private func installEventTap() {
        let mask: CGEventMask =
            (1 << CGEventType.keyDown.rawValue)
            | (1 << CGEventType.leftMouseDown.rawValue)
            | (1 << CGEventType.rightMouseDown.rawValue)

        let callback: CGEventTapCallBack = { proxy, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let controller = Unmanaged<EventTapController>.fromOpaque(refcon).takeUnretainedValue()
            return controller.handleEvent(proxy: proxy, type: type, event: event)
        }

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            isTapActive = false
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        self.eventTap = tap
        self.runLoopSource = source
        self.isTapActive = true
    }

    private func teardownTap() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        runLoopSource = nil
        eventTap = nil
        isTapActive = false
    }

    private func handleEvent(
        proxy: CGEventTapProxy,
        type: CGEventType,
        event: CGEvent
    ) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        // Ignore synthetic events posted by WriteRight itself
        if event.getIntegerValueField(.eventSourceUserData) == kWriteRightEventTag {
            return Unmanaged.passUnretained(event)
        }

        // Mouse clicks: keep clicks inside our hover card / compact badge intact;
        // clicking into any external field re-inspects that field so underlines + badge appear right away!
        if type == .leftMouseDown || type == .rightMouseDown {
            if floatingPill.containsScreenPoint(NSEvent.mouseLocation) {
                return Unmanaged.passUnretained(event)
            }
            let activeBundleId = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? frontmostBundleId
            if activeBundleId == Bundle.main.bundleIdentifier {
                return Unmanaged.passUnretained(event)
            }
            buffer.reset(appBundleId: activeBundleId)
            lastAutoCorrection = nil
            grammarDebounceTask?.cancel()
            floatingPill.hideAll()
            if settings.isEnabled && settings.floatingGrammarPill && !settings.isAppIgnored(activeBundleId) {
                inspectFocusedField(delayMs: 240, preferAXField: true)
            }
            return Unmanaged.passUnretained(event)
        }

        guard type == .keyDown else {
            return Unmanaged.passUnretained(event)
        }

        guard settings.isEnabled else {
            return Unmanaged.passUnretained(event)
        }

        let activeBundleId = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? frontmostBundleId
        if activeBundleId == Bundle.main.bundleIdentifier {
            return Unmanaged.passUnretained(event)
        }

        if settings.isAppIgnored(activeBundleId) {
            return Unmanaged.passUnretained(event)
        }

        if IsSecureEventInputEnabled() {
            buffer.reset(appBundleId: activeBundleId)
            floatingPill.hideAll()
            return Unmanaged.passUnretained(event)
        }

        if buffer.appBundleId != activeBundleId {
            buffer.reset(appBundleId: activeBundleId)
            frontmostBundleId = activeBundleId
            frontmostAppName = NSWorkspace.shared.frontmostApplication?.localizedName ?? "App"
        }

        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        let flags = event.flags
        let hasCmd = flags.contains(.maskCommand)
        let hasCtrl = flags.contains(.maskControl)
        let hasAlt = flags.contains(.maskAlternate)
        let hasShift = flags.contains(.maskShift)

        // 1. Global hotkey: Option+Shift+Space (Fix Now / Apply active suggestion)
        if keyCode == 49 && hasAlt && hasShift && !hasCmd && !hasCtrl {
            DispatchQueue.main.async { [weak self] in
                self?.triggerOnDemandGrammarFix()
            }
            return nil
        }

        // 2. Accept active suggestion: Option+Tab
        if keyCode == 48 && hasAlt && !hasShift && !hasCmd && !hasCtrl && floatingPill.hasActiveSuggestion {
            DispatchQueue.main.async { [weak self] in
                self?.applyCurrentSuggestion()
            }
            return nil
        }

        // 3. Escape dismisses popped card (keeping Escape passed through to vim/codex/agy)
        if keyCode == 53 {
            if floatingPill.isCardPopped {
                floatingPill.hideCardOnly()
            }
            return Unmanaged.passUnretained(event)
        }

        // Command or Control shortcuts alter editor/terminal state -> reset buffer & inspect after
        if hasCmd || hasCtrl {
            buffer.reset(appBundleId: activeBundleId)
            lastAutoCorrection = nil
            grammarDebounceTask?.cancel()
            floatingPill.hideAll()
            // After Cmd+V paste or Cmd+Z undo in a regular app, re-check the field cleanly
            if hasCmd && (keyCode == 9 || keyCode == 6) {
                inspectFocusedField(delayMs: 350, preferAXField: true)
            }
            return Unmanaged.passUnretained(event)
        }

        // Arrow & navigation keys
        if Self.navigationKeyCodes.contains(keyCode) {
            buffer.markCursorMoved()
            lastAutoCorrection = nil
            if !buffer.isTerminalApp {
                inspectFocusedField(delayMs: 350, preferAXField: true)
            }
            return Unmanaged.passUnretained(event)
        }

        // Return (36), Enter (76), or plain Tab (48)
        if keyCode == 36 || keyCode == 76 || keyCode == 48 {
            buffer.reset(appBundleId: activeBundleId)
            corrector.resetCapsLockStreak()
            lastAutoCorrection = nil
            grammarDebounceTask?.cancel()
            floatingPill.hideAll()
            return Unmanaged.passUnretained(event)
        }

        // Backspace (51)
        if keyCode == 51 {
            if let last = lastAutoCorrection,
               last.appBundleId == activeBundleId,
               Date().timeIntervalSince(last.timestamp) < 4.0
            {
                lastAutoCorrection = nil
                corrector.ignoreForSession(last.originalWord)
                let toDrop = last.correctedWord.count + last.delimiter.count
                buffer.replaceTrailingWord(oldLength: toDrop, with: last.originalWord, delimiter: last.delimiter)
                replacer.revertAutoCorrection(last)
                return nil
            }
            lastAutoCorrection = nil
            buffer.handleBackspace()
            floatingPill.hideOverlaysOnly()
            inspectFocusedField(delayMs: 350, preferAXField: !buffer.isTerminalApp)
            return Unmanaged.passUnretained(event)
        }

        guard let typed = unicodeString(from: event), !typed.isEmpty else {
            return Unmanaged.passUnretained(event)
        }

        if typed.unicodeScalars.allSatisfy({ $0.value < 32 }) {
            return Unmanaged.passUnretained(event)
        }

        // Word boundary delimiter -> Tier 1 live typo, Caps-Lock & sentence-start capitalization
        if Self.delimiterSet.contains(typed) {
            if settings.liveTypoAutoCorrect
                && !buffer.isShellCommandLine(guardEnabled: settings.smartTerminalCommandGuard)
                && !AccessibilityContext.isFocusedElementSecure(),
               let span = corrector.correctTrailingSpan(
                   in: buffer.text,
                   allowFieldStartCapitalization: !buffer.isTerminalApp,
                   personalDictionary: settings.personalDictionary
               )
            {
                lastAutoCorrection = LastAutoCorrection(
                    originalWord: span.original,
                    correctedWord: span.replacement,
                    delimiter: typed,
                    timestamp: Date(),
                    appBundleId: activeBundleId
                )
                buffer.replaceTrailingWord(oldLength: span.oldLength, with: span.replacement, delimiter: typed)
                let appLabel = frontmostAppName
                DispatchQueue.main.async { [weak self] in
                    self?.recordCorrection(original: span.original, corrected: span.replacement, kind: .liveTypo, appName: appLabel)
                }
                replacer.replaceWordInPlace(oldLength: span.oldLength, replacement: span.replacement, delimiter: typed)
                inspectFocusedField(delayMs: 350, preferAXField: !buffer.isTerminalApp)
                return nil
            }

            lastAutoCorrection = nil
            buffer.append(typed)
            inspectFocusedField(delayMs: 350, preferAXField: !buffer.isTerminalApp)
            return Unmanaged.passUnretained(event)
        }

        // Regular printable character
        lastAutoCorrection = nil
        floatingPill.hideOverlaysOnly()
        buffer.append(typed)
        inspectFocusedField(delayMs: 350, preferAXField: !buffer.isTerminalApp)
        return Unmanaged.passUnretained(event)
    }

    private func unicodeString(from event: CGEvent) -> String? {
        var length = 0
        var chars = [UniChar](repeating: 0, count: 8)
        event.keyboardGetUnicodeString(maxStringLength: chars.count, actualStringLength: &length, unicodeString: &chars)
        guard length > 0 else { return nil }
        return String(utf16CodeUnits: chars, count: length)
    }

    /// Inspects the currently focused text field (via Accessibility AXValue/AXStringForRange,
    /// falling back to KeystrokeBuffer in Terminal), runs local Gemma 4 proofreading,
    /// and shows inline red underlines + bottom-right `[✦ 1]` badge that pop the card on hover!
    public func proofreadText(_ text: String) async throws -> GrammarCheckResult? {
        if llamaManager.isUsingAppleIntelligence {
            appleEngine.prewarmStandby()
            return try await appleEngine.proofread(text, personalDictionary: settings.personalDictionary)
        }
        let isFineTunedGEC = llamaManager.modelPath.lowercased().contains("writeright-gemma3-270m-gec")
            || settings.modelPath.lowercased().contains("writeright-gemma3-270m-gec")
        if isFineTunedGEC {
            // Hybrid Tier-1 + Fine-Tuned 270M zero-shot (~46 ms):
            // Pre-clean unambiguous dictionary/QWERTY slips so pasted drafts & Playground inputs
            // receive the same Hybrid accuracy as live Space-triggered typing.
            let trimmedOrig = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmedOrig.count >= 4 else { return nil }
            let hasTrailingPunct = trimmedOrig.last.map { ".,?!;:".contains($0) } ?? false
            let fed = hasTrailingPunct ? trimmedOrig : (trimmedOrig + " ")
            let cleanedRaw = corrector.applyLiveCorrectionsToSentence(
                fed,
                personalDictionary: settings.personalDictionary
            )
            let preCleaned = hasTrailingPunct
                ? cleanedRaw
                : (cleanedRaw.hasSuffix(" ") ? String(cleanedRaw.dropLast()) : cleanedRaw)

            let llmResult = try await localLLM.proofread(
                preCleaned,
                port: settings.localServerPort,
                includeFewShot: false
            )
            var finalText = llmResult?.corrected ?? preCleaned
            finalText = LocalGrammarLLM.restoreProtectedWords(
                original: trimmedOrig,
                corrected: finalText,
                protectedWords: settings.personalDictionary
            )
            guard finalText != trimmedOrig else { return nil }
            return GrammarCheckResult(
                original: trimmedOrig,
                corrected: finalText,
                latencyMs: llmResult?.latencyMs ?? 1
            )
        }
        guard let rawRes = try await localLLM.proofread(text, port: settings.localServerPort, includeFewShot: true) else {
            return nil
        }
        let protected = LocalGrammarLLM.restoreProtectedWords(
            original: rawRes.original,
            corrected: rawRes.corrected,
            protectedWords: settings.personalDictionary
        )
        guard protected != rawRes.original else { return nil }
        return GrammarCheckResult(original: rawRes.original, corrected: protected, latencyMs: rawRes.latencyMs)
    }

    public func inspectFocusedField(delayMs: Int, preferAXField: Bool) {
        grammarDebounceTask?.cancel()
        guard settings.isEnabled, settings.floatingGrammarPill, llamaManager.state.isReady else { return }

        let snapshotBufText = buffer.text
        let snapshotBundle = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? buffer.appBundleId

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
                draft = snapshotBufText.trimmingCharacters(in: .whitespacesAndNewlines)
            }

            guard draft.count >= 4 else {
                self.floatingPill.hideAll()
                return
            }

            if self.dismissedOriginals.contains(draft) {
                return
            }

            do {
                guard let result = try await self.proofreadText(draft) else {
                    if !Task.isCancelled {
                        self.floatingPill.hideAll()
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

                let badgeRect = AccessibilityContext.alignedBadgeAnchor(
                    elementScreenFrame: context.elementScreenFrame,
                    firstSpanRect: spanRects.first,
                    fallback: context.badgeAnchorRect
                )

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
                    badgeAnchorRect: badgeRect
                )
            } catch {
                // Silent on background check errors
            }
        }
    }

    public func dismissCurrentSuggestion() {
        if let suggestion = floatingPill.currentSuggestion {
            dismissedOriginals.insert(suggestion.original)
        }
        floatingPill.hideAll()
    }

    public func applyCurrentSuggestion() {
        guard let suggestion = floatingPill.currentSuggestion else { return }
        let context = AccessibilityContext.captureFocusedContext()
        let currentBuf = buffer.text
        let moved = buffer.cursorMoved

        floatingPill.hideAll()
        dismissedOriginals.remove(suggestion.original)

        let applied = replacer.applyFullSuggestion(
            suggestion,
            currentBufferText: currentBuf,
            cursorMoved: moved,
            context: context
        )

        if applied {
            let hadTrailingSpace = currentBuf.hasSuffix(" ")
            buffer.text = suggestion.corrected + (hadTrailingSpace && !suggestion.corrected.hasSuffix(" ") ? " " : "")
            buffer.cursorMoved = false
            recordCorrection(
                original: suggestion.original,
                corrected: suggestion.corrected,
                kind: .grammarFix,
                appName: context.appName
            )
            floatingPill.showToast("Fixed ✓", anchorRect: context.badgeAnchorRect, duration: 1.2)
        } else {
            floatingPill.showToast("Fix copied to clipboard (⌘V to paste)", anchorRect: context.badgeAnchorRect)
        }
    }

    public func triggerOnDemandGrammarFix() {
        if floatingPill.hasActiveSuggestion {
            applyCurrentSuggestion()
            return
        }

        guard llamaManager.state.isReady else {
            let ctx = AccessibilityContext.captureFocusedContext()
            floatingPill.showToast("Local AI is still starting...", anchorRect: ctx.badgeAnchorRect)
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
        if bufTrimmed.count >= 3 && !buffer.isShellCommandLine(guardEnabled: settings.smartTerminalCommandGuard) {
            runImmediateFix(text: bufTrimmed, sentenceRange: nil, context: context, isBufferReplacement: true)
            return
        }

        // 4. Fallback: try Cmd+C for selected text
        replacer.captureSelectionViaCopyCommand { [weak self] copied in
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard let copied = copied?.trimmingCharacters(in: .whitespacesAndNewlines), copied.count >= 3 else {
                    self.floatingPill.showToast("Type a sentence or select text first", anchorRect: context.badgeAnchorRect)
                    return
                }
                let updatedCtx = FocusedContext(
                    appBundleId: context.appBundleId,
                    appName: context.appName,
                    isSecureField: false,
                    isTerminalApp: context.isTerminalApp,
                    element: context.element,
                    selectedText: copied,
                    fullValue: context.fullValue,
                    caretUTF16Location: context.caretUTF16Location,
                    isValueSettable: context.isValueSettable,
                    isSelectedTextSettable: context.isSelectedTextSettable,
                    elementScreenFrame: context.elementScreenFrame,
                    anchorRect: context.anchorRect,
                    badgeAnchorRect: context.badgeAnchorRect
                )
                self.runImmediateFix(text: copied, sentenceRange: nil, context: updatedCtx, isBufferReplacement: false)
            }
        }
    }

    private func runImmediateFix(
        text: String,
        sentenceRange: NSRange?,
        context: FocusedContext,
        isBufferReplacement: Bool
    ) {
        let snapshotBuf = buffer.text
        let moved = buffer.cursorMoved

        floatingPill.showToast("Checking grammar...", anchorRect: context.badgeAnchorRect, duration: 8.0)

        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                guard let result = try await self.proofreadText(text) else {
                    self.floatingPill.showToast("Looks good ✓", anchorRect: context.badgeAnchorRect)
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
                let applied = self.replacer.applyFullSuggestion(
                    suggestion,
                    currentBufferText: isBufferReplacement ? snapshotBuf : "",
                    cursorMoved: isBufferReplacement ? moved : true,
                    context: context
                )

                if applied {
                    if isBufferReplacement {
                        self.buffer.text = suggestion.corrected
                        self.buffer.cursorMoved = false
                    }
                    self.recordCorrection(
                        original: suggestion.original,
                        corrected: suggestion.corrected,
                        kind: .grammarFix,
                        appName: context.appName
                    )
                    self.floatingPill.showToast("Fixed ✓ (\(result.latencyMs)ms)", anchorRect: context.badgeAnchorRect, duration: 1.4)
                } else {
                    self.floatingPill.showToast("Fix copied to clipboard (⌘V)", anchorRect: context.badgeAnchorRect, duration: 2.0)
                }
            } catch {
                self.floatingPill.showToast("Local AI error", anchorRect: context.badgeAnchorRect)
            }
        }
    }
}
