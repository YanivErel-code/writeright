import AppKit
import ServiceManagement
import SwiftUI
import WriteRightCore

private enum MainTab: String, CaseIterable, Identifiable {
    case playground = "Playground"
    case settings = "Settings"
    case dictionary = "Dictionary"
    case history = "History"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .playground: return "sparkles.rectangle.stack"
        case .settings: return "slider.horizontal.3"
        case .dictionary: return "book.closed"
        case .history: return "clock.arrow.circlepath"
        }
    }
}

/// NSTextView-backed Playground editor that renders red underlines + pink sentence tint
/// and notifies when the user hovers over any underlined word so the Hover Suggestion Card pops right below it!
private final class HoverablePlaygroundTextView: NSTextView {
    var issueSpans: [IssueSpan] = []
    var flaggedSentenceRange: NSRange?
    var onHoverIssueRect: ((CGRect) -> Void)?
    /// Applies the current suggestion; returns false when there is none.
    var onApplyShortcut: (() -> Bool)?
    private var hoverTrackingArea: NSTrackingArea?

    /// In other apps the event tap handles ⌥Tab. It stays out of WriteRight's own window, so the
    /// shortcut shown on the card is handled here.
    override func keyDown(with event: NSEvent) {
        if OwnWindowShortcut.isApplySuggestion(keyCode: event.keyCode, modifierFlags: event.modifierFlags),
           onApplyShortcut?() == true
        {
            return
        }
        super.keyDown(with: event)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea {
            removeTrackingArea(hoverTrackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        guard !issueSpans.isEmpty,
              let layoutManager,
              let textContainer,
              let window
        else { return }

        let viewPoint = convert(event.locationInWindow, from: nil)
        let containerPoint = NSPoint(
            x: viewPoint.x - textContainerOrigin.x,
            y: viewPoint.y - textContainerOrigin.y
        )

        var fraction: CGFloat = 1.0
        let charIdx = layoutManager.characterIndex(
            for: containerPoint,
            in: textContainer,
            fractionOfDistanceBetweenInsertionPoints: &fraction
        )
        guard fraction < 1.0 else { return }

        // Check if hovered character is inside any red-underlined IssueSpan or the pink-highlighted sentence
        var matchedRange: NSRange?
        for span in issueSpans {
            if NSLocationInRange(charIdx, span.rangeInSentence) {
                matchedRange = span.rangeInSentence
                break
            }
        }
        if matchedRange == nil, let sentRange = flaggedSentenceRange, NSLocationInRange(charIdx, sentRange) {
            matchedRange = issueSpans.first?.rangeInSentence ?? sentRange
        }

        guard let targetRange = matchedRange else { return }
        let glyphRange = layoutManager.glyphRange(forCharacterRange: targetRange, actualCharacterRange: nil)
        var rectInContainer = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
        rectInContainer.origin.x += textContainerOrigin.x
        rectInContainer.origin.y += textContainerOrigin.y

        let rectInWindow = convert(rectInContainer, to: nil)
        let screenRect = window.convertToScreen(rectInWindow)
        onHoverIssueRect?(screenRect)
    }

    func applyIssueHighlights(spans: [IssueSpan], sentenceRange: NSRange?) {
        self.issueSpans = spans
        self.flaggedSentenceRange = sentenceRange
        guard let layoutManager, let textStorage else { return }

        let fullRange = NSRange(location: 0, length: textStorage.length)
        layoutManager.removeTemporaryAttribute(.underlineStyle, forCharacterRange: fullRange)
        layoutManager.removeTemporaryAttribute(.underlineColor, forCharacterRange: fullRange)
        layoutManager.removeTemporaryAttribute(.backgroundColor, forCharacterRange: fullRange)

        let pinkTint = NSColor(calibratedRed: 0.94, green: 0.24, blue: 0.30, alpha: 0.13)
        if let sent = sentenceRange, sent.location >= 0, sent.location + sent.length <= textStorage.length {
            layoutManager.addTemporaryAttribute(.backgroundColor, value: pinkTint, forCharacterRange: sent)
        }

        let redColor = NSColor(calibratedRed: 0.89, green: 0.14, blue: 0.20, alpha: 0.96)
        for span in spans {
            let r = span.rangeInSentence
            guard r.location >= 0, r.location + r.length <= textStorage.length else { continue }
            layoutManager.addTemporaryAttribute(.underlineStyle, value: NSUnderlineStyle.thick.rawValue, forCharacterRange: r)
            layoutManager.addTemporaryAttribute(.underlineColor, value: redColor, forCharacterRange: r)
            layoutManager.addTemporaryAttribute(.backgroundColor, value: pinkTint, forCharacterRange: r)
        }
    }
}

private struct PlaygroundEditorView: NSViewRepresentable {
    @Binding var text: String
    var issueSpans: [IssueSpan]
    var flaggedSentenceRange: NSRange?
    var onUserTextChange: (_ old: String, _ new: String) -> Void
    var onHoverIssueRect: (CGRect) -> Void
    var onApplyShortcut: () -> Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = true
        scroll.backgroundColor = .textBackgroundColor

        let tv = HoverablePlaygroundTextView(frame: .zero)
        tv.isRichText = false
        tv.isEditable = true
        tv.isSelectable = true
        tv.allowsUndo = true
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.font = .systemFont(ofSize: 16)
        tv.textColor = .labelColor
        tv.backgroundColor = .textBackgroundColor
        tv.textContainerInset = NSSize(width: 10, height: 12)
        tv.autoresizingMask = [.width]
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.textContainer?.widthTracksTextView = true
        tv.delegate = context.coordinator
        tv.string = text
        tv.onHoverIssueRect = onHoverIssueRect
        tv.onApplyShortcut = onApplyShortcut

        scroll.documentView = tv
        context.coordinator.textView = tv
        return scroll
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let tv = scrollView.documentView as? HoverablePlaygroundTextView else { return }
        tv.onHoverIssueRect = onHoverIssueRect
        tv.onApplyShortcut = onApplyShortcut

        if tv.string != text {
            context.coordinator.isProgrammaticUpdate = true
            let selected = tv.selectedRange()
            // A live fix changes the word in front of the caret, often by a character ("dont" ->
            // "don't"): keep the caret behind the same character instead of at the same offset.
            let caret = TextEditMath.caretAfterTextChange(old: tv.string, new: text, caret: selected.location)
            tv.string = text
            tv.setSelectedRange(NSRange(location: caret, length: 0))
            context.coordinator.lastText = text
            context.coordinator.isProgrammaticUpdate = false
        }
        tv.applyIssueHighlights(spans: issueSpans, sentenceRange: flaggedSentenceRange)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: PlaygroundEditorView
        weak var textView: HoverablePlaygroundTextView?
        var isProgrammaticUpdate = false
        var lastText: String

        init(_ parent: PlaygroundEditorView) {
            self.parent = parent
            self.lastText = parent.text
        }

        func textDidChange(_ notification: Notification) {
            guard !isProgrammaticUpdate, let tv = textView else { return }
            let old = lastText
            let new = tv.string
            lastText = new
            parent.text = new
            parent.onUserTextChange(old, new)
        }
    }
}

public struct PlaygroundAndSettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var llamaManager: LlamaServerManager
    @ObservedObject var controller: EventTapController
    @ObservedObject var downloader: ModelDownloader
    @ObservedObject var updates: UpdateController

    @State private var selectedTab: MainTab = .playground
    @State private var playgroundText: String = ""
    @State private var playgroundSuggestion: GrammarSuggestion?
    @State private var playgroundStatus: String = "Type below or load a sample — hover any red-underlined word or the [✦ 1] badge to pop the fix card."
    @State private var isCheckingPlayground = false
    @State private var playgroundDebounceTask: Task<Void, Never>?

    @State private var newWordText: String = ""
    @State private var launchAtLogin: Bool = (SMAppService.mainApp.status == .enabled)
    @State private var availableModels: [String] = AppSettings.availableModels()
    @State private var appleIntelligenceReady: Bool = false
    @State private var appleIntelligenceStatus: String = "Checking..."

    private let hoverSampleSentence = "hi, jgio do I change my setting?"
    private let typoSampleSentence = "i want an app omn my mac that will check my grammer and coreect my mistakes can oyu build it for me and install it on my mac to tetst it out?"

    init(
        settings: AppSettings,
        llamaManager: LlamaServerManager,
        controller: EventTapController,
        updates: UpdateController
    ) {
        self.settings = settings
        self.llamaManager = llamaManager
        self.controller = controller
        self.downloader = controller.downloader
        self.updates = updates
    }

    public var body: some View {
        VStack(spacing: 0) {
            statusHeader
            updateBanner
            Divider()
            TabView(selection: $selectedTab) {
                playgroundTab
                    .tabItem { Label(MainTab.playground.rawValue, systemImage: MainTab.playground.icon) }
                    .tag(MainTab.playground)

                settingsTab
                    .tabItem { Label(MainTab.settings.rawValue, systemImage: MainTab.settings.icon) }
                    .tag(MainTab.settings)

                dictionaryTab
                    .tabItem { Label(MainTab.dictionary.rawValue, systemImage: MainTab.dictionary.icon) }
                    .tag(MainTab.dictionary)

                historyTab
                    .tabItem { Label(MainTab.history.rawValue, systemImage: MainTab.history.icon) }
                    .tag(MainTab.history)
            }
            .padding(16)
            Divider()
            HStack {
                Text("WriteRight · \(AppSettings.appAttribution)")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                Spacer()
                Text("100% Local · Private")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 7)
            .background(Color(nsColor: .controlBackgroundColor))
        }
        .frame(minWidth: 700, minHeight: 540)
        .onAppear {
            controller.refreshAccessibilityAndTap()
            availableModels = AppSettings.availableModels()
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
            if settings.engineMode == .appleIntelligence {
                Task {
                    let ready = await AppleFoundationGrammarEngine.probeAvailability(forceRefresh: true)
                    appleIntelligenceReady = ready
                    appleIntelligenceStatus = AppleFoundationGrammarEngine.availabilityDescription
                }
            }
        }
        .onChange(of: llamaManager.state) { _, _ in
            if settings.engineMode == .appleIntelligence {
                appleIntelligenceReady = AppleFoundationGrammarEngine.isAvailable
                appleIntelligenceStatus = AppleFoundationGrammarEngine.availabilityDescription
            }
        }
    }

    private var statusHeader: some View {
        let headline = AppStatusHeadline.make(
            accessibilityGranted: controller.isAccessibilityGranted,
            isEnabled: settings.isEnabled,
            hiddenTyping: controller.hiddenTyping
        )
        let dotColor: Color = {
            switch headline.tone {
            case .active: return .green
            case .paused: return .gray
            case .needsPermission, .typingHidden: return .orange
            }
        }()
        return VStack(spacing: 10) {
            HStack(spacing: 12) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 10, height: 10)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(headline.title)
                            .font(.system(size: 13, weight: .semibold))
                        Text(headline.detail)
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                }

                Spacer()

                if !controller.isAccessibilityGranted {
                    Button("Grant Accessibility Permission...") {
                        AccessibilityContext.openAccessibilitySettings()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                } else {
                    Label("\(controller.typosFixedCount) typos · \(controller.grammarFixesCount) grammar", systemImage: "checkmark.seal.fill")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.green)
                }
            }

            HStack(spacing: 10) {
                aiStatusIndicator
                Spacer()
                Text("Hover underline / [✦ 1] to pop  ·  ⌥Tab apply  ·  ⌥⇧Space fix now  ·  ⌫ undo typo")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    /// A strip under the header, shown only when there is something to say about updates: the
    /// one-time question, a new version, the progress of an update, or its failure.
    @ViewBuilder
    private var updateBanner: some View {
        if updates.isAvailable {
            if !updates.preferenceAsked {
                bannerRow(icon: "arrow.triangle.2.circlepath", tint: .blue) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Keep WriteRight up to date?")
                            .font(.system(size: 12, weight: .semibold))
                        Text("It can look for a new version on github.com once a day. Nothing about you or your typing is sent.")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                } buttons: {
                    Button("Not Now") { updates.setPreference(.manual) }
                    Button("Just Tell Me") { updates.setPreference(.notify) }
                    Button("Update Automatically") { updates.setPreference(.automatic) }
                        .buttonStyle(.borderedProminent)
                }
            } else if updates.phase.newerVersion != nil || updates.phase.isBusy {
                bannerRow(icon: "arrow.down.circle.fill", tint: .blue) {
                    updateProgressText
                } buttons: {
                    if updates.phase.action != nil {
                        Button(updates.phase.buttonTitle) { updates.performAction() }
                            .buttonStyle(.borderedProminent)
                    }
                }
            } else if case .failed = updates.phase {
                bannerRow(icon: "exclamationmark.triangle.fill", tint: .orange) {
                    updateProgressText
                } buttons: {
                    Button("Try Again") { updates.performAction() }
                }
            }
        }
    }

    private var updateProgressText: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(updates.phase.statusLine(currentVersion: updates.currentVersion))
                .font(.system(size: 12, weight: .medium))
                .fixedSize(horizontal: false, vertical: true)
            if updates.phase.isBusy {
                if let progress = updates.phase.progress {
                    ProgressView(value: progress)
                        .frame(maxWidth: 260)
                } else {
                    ProgressView()
                        .progressViewStyle(.linear)
                        .frame(maxWidth: 260)
                }
            }
        }
    }

    private func bannerRow<Content: View, Buttons: View>(
        icon: String,
        tint: Color,
        @ViewBuilder content: () -> Content,
        @ViewBuilder buttons: () -> Buttons
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundColor(tint)
            content()
            Spacer(minLength: 8)
            buttons()
                .controlSize(.small)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 8)
        .background(tint.opacity(0.08))
    }

    @ViewBuilder
    private var aiStatusIndicator: some View {
        HStack(spacing: 6) {
            switch llamaManager.state {
            case .ready(let modelName):
                Image(systemName: "cpu.fill")
                    .foregroundColor(.green)
                Text("\(modelName) · 100% Local Ready")
                    .font(.system(size: 12, weight: .medium))
                if let ms = controller.lastLatencyMs {
                    Text("(\(ms)ms)")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
            case .downloading(_, _):
                ProgressView(value: downloader.progress)
                    .frame(width: 110)
                Text(downloader.statusLine)
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                Button("Cancel") { downloader.cancel() }
                    .controlSize(.small)
            case .starting:
                ProgressView()
                    .controlSize(.small)
                Text("Starting Local AI on 127.0.0.1:\(String(llamaManager.port))...")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            case .stopped:
                Image(systemName: "bolt.slash")
                    .foregroundColor(.secondary)
                Text("Local AI Stopped")
                    .font(.system(size: 12))
                Button("Start") {
                    Task { await llamaManager.ensureReady(engineMode: settings.engineMode, settings: settings, downloader: downloader) }
                }
                .controlSize(.small)
            case .failed(let msg):
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundColor(.red)
                Text(msg)
                    .font(.system(size: 11.5))
                    .foregroundColor(.red)
                    .lineLimit(1)
                Button("Retry") {
                    Task { await llamaManager.ensureReady(engineMode: settings.engineMode, settings: settings, downloader: downloader) }
                }
                .controlSize(.small)
            }
        }
    }

    private var playgroundTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Live Hover-to-Pop Playground")
                        .font(.headline)
                    Text("Hover over any red-underlined word or the bottom-right [✦ 1] badge to pop the suggestion card.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button("Load Hover Sample") {
                    controller.floatingPill.hideCardOnly()
                    playgroundText = hoverSampleSentence
                    runPlaygroundGrammarCheck(immediately: true)
                }
                Button("Load Typo Sample") {
                    controller.floatingPill.hideCardOnly()
                    playgroundText = typoSampleSentence
                    runPlaygroundGrammarCheck(immediately: true)
                }
                Button("Check Now") {
                    runPlaygroundGrammarCheck(immediately: true)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(red: 0.07, green: 0.65, blue: 0.41))
                .disabled(playgroundText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !llamaManager.state.isReady)
            }

            ZStack(alignment: .bottomTrailing) {
                PlaygroundEditorView(
                    text: $playgroundText,
                    issueSpans: playgroundSuggestion?.issueSpans ?? [],
                    flaggedSentenceRange: playgroundSuggestion?.sentenceRangeInField,
                    onUserTextChange: { oldValue, newValue in
                        handlePlaygroundTextChanged(oldValue: oldValue, newValue: newValue)
                    },
                    onHoverIssueRect: { screenRect in
                        popPlaygroundHoverCard(near: screenRect)
                    },
                    onApplyShortcut: {
                        guard let suggestion = playgroundSuggestion else { return false }
                        applyPlaygroundSuggestion(suggestion)
                        return true
                    }
                )
                .frame(minHeight: 190)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color.secondary.opacity(0.28), lineWidth: 1)
                )

                // Bottom-right [✦ 1] badge inside Playground (pops card on hover or click!)
                if playgroundSuggestion != nil {
                    playgroundBadgeButton
                        .padding(12)
                }
            }

            HStack {
                if isCheckingPlayground {
                    ProgressView().controlSize(.small)
                }
                Text(playgroundStatus)
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
                if !playgroundText.isEmpty {
                    Button("Clear") {
                        playgroundText = ""
                        playgroundSuggestion = nil
                        controller.floatingPill.hideCardOnly()
                        playgroundStatus = "Cleared."
                    }
                    .controlSize(.small)
                }
            }

            Spacer()
        }
    }

    private var playgroundBadgeButton: some View {
        Button(action: {
            let mouse = NSEvent.mouseLocation
            popPlaygroundHoverCard(near: CGRect(x: mouse.x - 34, y: mouse.y - 16, width: 68, height: 32))
        }) {
            HStack(spacing: 6) {
                ZStack {
                    Circle()
                        .fill(Color(red: 0.06, green: 0.65, blue: 0.44))
                        .frame(width: 22, height: 22)
                    Image(systemName: "sparkles")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.white)
                }
                ZStack(alignment: .topTrailing) {
                    Circle()
                        .fill(Color(red: 0.87, green: 0.14, blue: 0.24))
                        .frame(width: 22, height: 22)
                        .overlay(
                            Text("1")
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundColor(.white)
                        )
                    Circle()
                        .fill(Color(red: 0.36, green: 0.33, blue: 0.88))
                        .frame(width: 7, height: 7)
                        .overlay(Circle().stroke(Color.white, lineWidth: 1))
                        .offset(x: 2, y: -2)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.14), radius: 6, x: 0, y: 2)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering {
                let mouse = NSEvent.mouseLocation
                popPlaygroundHoverCard(near: CGRect(x: mouse.x - 34, y: mouse.y - 16, width: 68, height: 32))
            }
        }
    }

    private func popPlaygroundHoverCard(near triggerScreenRect: CGRect) {
        guard let suggestion = playgroundSuggestion else { return }
        controller.floatingPill.popPlaygroundCard(
            suggestion: suggestion,
            triggerScreenRect: triggerScreenRect,
            onApply: {
                applyPlaygroundSuggestion(suggestion)
            },
            onDismiss: {
                playgroundSuggestion = nil
                controller.floatingPill.hideCardOnly()
                playgroundStatus = "Dismissed suggestion."
            }
        )
    }

    /// Used by the card's button and by ⌥Tab in the editor.
    private func applyPlaygroundSuggestion(_ suggestion: GrammarSuggestion) {
        if let range = suggestion.sentenceRangeInField,
           range.location >= 0,
           range.location + range.length <= (playgroundText as NSString).length
        {
            playgroundText = (playgroundText as NSString).replacingCharacters(in: range, with: suggestion.corrected)
        } else {
            playgroundText = suggestion.corrected
        }
        controller.recordCorrection(
            original: suggestion.original,
            corrected: suggestion.corrected,
            kind: .grammarFix,
            appName: "Playground"
        )
        playgroundSuggestion = nil
        controller.floatingPill.hideCardOnly()
        playgroundStatus = "Applied grammar fix ✓"
    }

    private var settingsTab: some View {
        Form {
            Section("Correction Behavior") {
                Toggle("Enable WriteRight globally", isOn: $settings.isEnabled)
                Toggle("Auto-fix obvious typos as I type (on Space / punctuation)", isOn: $settings.liveTypoAutoCorrect)
                Toggle("Also auto-fix in code editors (VS Code, Xcode, JetBrains...); off keeps code untouched", isOn: $settings.autoCorrectInCodeEditors)
                    .disabled(!settings.liveTypoAutoCorrect)
                Toggle("Show red underlines & [✦ 1] hover badge after typing pause", isOn: $settings.floatingGrammarPill)
                Toggle("Smart Terminal Command Guard (skip shell commands & /slash commands, fix English prompts in agy & codex)", isOn: $settings.smartTerminalCommandGuard)
                Toggle("Launch WriteRight at Login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in
                        do {
                            if enabled {
                                try SMAppService.mainApp.register()
                            } else {
                                try SMAppService.mainApp.unregister()
                            }
                        } catch {
                            launchAtLogin = (SMAppService.mainApp.status == .enabled)
                        }
                    }
            }

            Section("Local AI Engine (100% On-Device)") {
                Picker("Engine Mode", selection: $settings.engineMode) {
                    ForEach(GrammarEngineMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .onChange(of: settings.engineMode) { _, newMode in
                    Task {
                        if newMode == .appleIntelligence {
                            let ready = await AppleFoundationGrammarEngine.probeAvailability(forceRefresh: true)
                            appleIntelligenceReady = ready
                            appleIntelligenceStatus = AppleFoundationGrammarEngine.availabilityDescription
                        }
                        await llamaManager.ensureReady(engineMode: newMode, settings: settings, downloader: downloader)
                    }
                }

                if settings.engineMode == .appleIntelligence {
                    LabeledContent("Apple Intelligence (0 MB)") {
                        HStack(spacing: 8) {
                            Text(appleIntelligenceStatus)
                                .font(.caption)
                                .foregroundColor(appleIntelligenceReady ? .green : .secondary)
                            if !appleIntelligenceReady {
                                Button("Re-check") {
                                    Task {
                                        let ready = await AppleFoundationGrammarEngine.probeAvailability(forceRefresh: true)
                                        appleIntelligenceReady = ready
                                        appleIntelligenceStatus = AppleFoundationGrammarEngine.availabilityDescription
                                        if ready && settings.engineMode == .appleIntelligence {
                                            await llamaManager.ensureReady(
                                                engineMode: settings.engineMode,
                                                settings: settings,
                                                downloader: downloader
                                            )
                                        }
                                    }
                                }
                                .controlSize(.small)
                            }
                        }
                    }
                }

                if settings.engineMode == .localGGUF {
                    if !availableModels.isEmpty {
                        Picker("Local GGUF Model", selection: $settings.modelPath) {
                            ForEach(availableModels, id: \.self) { path in
                                Text(AppSettings.displayName(forModelPath: path)).tag(path)
                            }
                        }
                        .onChange(of: settings.modelPath) { _, newPath in
                            Task {
                                await llamaManager.restart(
                                    modelPath: newPath,
                                    port: settings.localServerPort,
                                    engineMode: settings.engineMode,
                                    settings: settings,
                                    downloader: downloader
                                )
                            }
                        }
                    }

                    let hasGemma1B = availableModels.contains { $0.localizedCaseInsensitiveContains("gemma-3-1b") }
                    if !downloader.isDownloading && !hasGemma1B {
                        Button("Download Gemma 3 1B — Higher Accuracy (769 MB)") {
                            Task {
                                if let path = await downloader.download(ModelDownloader.defaultLiteModel) {
                                    availableModels = AppSettings.availableModels()
                                    // Still the local engine? Then use the new model now. After a switch
                                    // to Apple Intelligence it is only kept for later.
                                    guard settings.engineMode == .localGGUF else { return }
                                    settings.modelPath = path
                                    await llamaManager.restart(
                                        modelPath: path,
                                        port: settings.localServerPort,
                                        engineMode: settings.engineMode,
                                        settings: settings,
                                        downloader: downloader
                                    )
                                }
                            }
                        }
                    }
                }

                // Shown for either engine: a download keeps running after a switch to Apple
                // Intelligence, and must stay visible and cancellable.
                if downloader.isDownloading {
                    HStack {
                        ProgressView(value: downloader.progress)
                        Text(downloader.isWaitingForNetwork
                             ? "Waiting for a network connection..."
                             : "\(Int(downloader.downloadedMB))/\(Int(downloader.totalMB)) MB")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Button("Cancel") { downloader.cancel() }
                    }
                }

                LabeledContent("Server Endpoint") {
                    Text(llamaManager.isUsingAppleIntelligence ? "Apple FoundationModels (In-Process)" : "http://127.0.0.1:\(String(llamaManager.port)) (this app only)")
                        .font(.system(.body, design: .monospaced))
                        .foregroundColor(.secondary)
                }
            }

            Section("Updates") {
                HStack(alignment: .top) {
                    updateProgressText
                    Spacer()
                    if updates.phase.action != nil {
                        Button(updates.phase.buttonTitle) { updates.performAction() }
                    }
                }
                if let before = updates.updatedFromVersion {
                    Text("Updated from version \(before) to \(updates.currentVersion).")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                if updates.isAvailable {
                    Picker("New versions", selection: Binding(
                        get: { updates.preference },
                        set: { updates.setPreference($0) }
                    )) {
                        ForEach(UpdatePreference.allCases, id: \.self) { choice in
                            Text(choice.title).tag(choice)
                        }
                    }
                    Text("A check fetches one small file from github.com and sends nothing about you or what you type. A new version is installed only when it is signed with this project's update key. Automatic installs wait until you have not typed for half a minute.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }

            Section("Paused Apps") {
                if settings.ignoredApps.isEmpty {
                    Text("No apps are paused. You can pause any app from the menu bar.")
                        .foregroundColor(.secondary)
                } else {
                    ForEach(Array(settings.ignoredApps).sorted(), id: \.self) { bundleId in
                        HStack {
                            Text(bundleId)
                                .font(.system(.body, design: .monospaced))
                            Spacer()
                            Button("Resume") {
                                settings.toggleIgnoredApp(bundleId)
                            }
                            .controlSize(.small)
                        }
                    }
                }
            }

            Section("About") {
                LabeledContent("Author") {
                    Text(AppSettings.appAttribution)
                        .foregroundColor(.secondary)
                }
                LabeledContent("Version") {
                    Text(updates.currentVersion)
                        .foregroundColor(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var dictionaryTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Personal Dictionary")
                .font(.headline)
            Text("Words here are never auto-corrected while you type.")
                .font(.caption)
                .foregroundColor(.secondary)

            HStack {
                TextField("Add a word (e.g., product name or acronym)", text: $newWordText)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { addPersonalWord() }
                Button("Add") { addPersonalWord() }
                    .disabled(newWordText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            List {
                ForEach(Array(settings.personalDictionary).sorted(), id: \.self) { word in
                    HStack {
                        Text(word)
                            .font(.system(.body, design: .monospaced))
                        Spacer()
                        Button(role: .destructive) {
                            settings.removePersonalWord(word)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }

    private var historyTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Recent Fixes (Session Only)")
                        .font(.headline)
                    Text("Kept in memory only — never written to disk.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button("Clear") { controller.clearHistory() }
                    .disabled(controller.recentRecords.isEmpty && controller.skipLog.records.isEmpty)
            }

            if controller.recentRecords.isEmpty {
                ContentUnavailableView(
                    "No fixes yet this session",
                    systemImage: "checkmark.bubble",
                    description: Text("Type in the Playground or any app to see live typo and grammar fixes here.")
                )
            } else {
                List(controller.recentRecords) { rec in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(rec.kind.rawValue)
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    (rec.kind == .liveTypo ? Color.blue : Color.green).opacity(0.15),
                                    in: Capsule()
                                )
                            Text(rec.appName)
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Spacer()
                            Text(rec.timestamp, style: .time)
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                        HStack(alignment: .top, spacing: 6) {
                            Text(rec.original)
                                .strikethrough()
                                .foregroundColor(.red.opacity(0.8))
                            Text("→")
                                .foregroundColor(.secondary)
                            Text(rec.corrected)
                                .fontWeight(.medium)
                                .foregroundColor(Color(red: 0.05, green: 0.62, blue: 0.36))
                        }
                        .font(.system(size: 12.5))
                    }
                    .padding(.vertical, 2)
                }
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            if !controller.skipLog.records.isEmpty {
                skippedList
            }
        }
    }

    /// Why an instant fix was not made. Shows the reason, the app and the time; never the text.
    private var skippedList: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Not Corrected (Session Only)")
                .font(.headline)
            Text("Times WriteRight saw something it could fix and left it alone, and why. The words themselves are not kept.")
                .font(.caption)
                .foregroundColor(.secondary)
            List(controller.skipLog.records) { skip in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(skip.reason.title)
                            .font(.system(size: 12.5, weight: .medium))
                        if skip.count > 1 {
                            Text("×\(skip.count)")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.orange.opacity(0.15), in: Capsule())
                        }
                        Text(skip.appName)
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Spacer()
                        Text(skip.lastSeen, style: .time)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    Text(skip.reason.explanation)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 2)
            }
            .frame(minHeight: 120, maxHeight: 190)
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }

    private func addPersonalWord() {
        settings.addPersonalWord(newWordText)
        newWordText = ""
    }

    private func handlePlaygroundTextChanged(oldValue: String, newValue: String) {
        controller.floatingPill.hideCardOnly()

        // Live typo, Caps-Lock & sentence-start fix right inside the Playground when user appends a delimiter
        if settings.liveTypoAutoCorrect,
           newValue.count == oldValue.count + 1,
           newValue.hasPrefix(oldValue),
           let lastChar = newValue.last,
           " .,?!;:".contains(lastChar)
        {
            let beforeDelim = String(newValue.dropLast())
            if let span = controller.corrector.correctTrailingSpan(
                in: beforeDelim,
                allowFieldStartCapitalization: true,
                personalDictionary: settings.personalDictionary
            ) {
                let updated = String(beforeDelim.dropLast(span.oldLength)) + span.replacement + String(lastChar)
                playgroundText = updated
                controller.recordCorrection(
                    original: span.original,
                    corrected: span.replacement,
                    kind: .liveTypo,
                    appName: "Playground"
                )
                playgroundStatus = "Auto-fixed \"\(span.original)\" → \"\(span.replacement)\""
            }
        }

        runPlaygroundGrammarCheck(immediately: false)
    }

    private func runPlaygroundGrammarCheck(immediately: Bool) {
        playgroundDebounceTask?.cancel()
        guard let extracted = WordDiff.extractActiveSentence(from: playgroundText, caretUTF16Location: nil),
              extracted.sentence.split(whereSeparator: { $0.isWhitespace }).count >= 3
        else {
            playgroundSuggestion = nil
            return
        }
        guard llamaManager.state.isReady else {
            playgroundStatus = llamaManager.state.notReadyHint
            return
        }

        let sentence = extracted.sentence
        let baseRange = extracted.range

        playgroundDebounceTask = Task { @MainActor in
            if !immediately {
                try? await Task.sleep(nanoseconds: 350_000_000)
            }
            guard !Task.isCancelled else { return }
            isCheckingPlayground = true
            playgroundStatus = "Checking grammar locally..."
            defer { isCheckingPlayground = false }

            do {
                if let res = try await controller.proofreadText(sentence) {
                    guard !Task.isCancelled else { return }
                    controller.lastLatencyMs = res.latencyMs
                    let localSpans = WordDiff.issueSpans(original: res.original, corrected: res.corrected)
                    let absSpans = localSpans.map {
                        IssueSpan(
                            rangeInSentence: NSRange(
                                location: baseRange.location + $0.rangeInSentence.location,
                                length: $0.rangeInSentence.length
                            ),
                            originalText: $0.originalText,
                            replacementText: $0.replacementText
                        )
                    }
                    playgroundSuggestion = GrammarSuggestion(
                        original: res.original,
                        corrected: res.corrected,
                        diffs: WordDiff.diff(original: res.original, corrected: res.corrected),
                        issueSpans: absSpans,
                        sentenceRangeInField: baseRange,
                        sourceAppBundleId: Bundle.main.bundleIdentifier,
                        isTerminalBuffer: false,
                        latencyMs: res.latencyMs
                    )
                    playgroundStatus = "Ready (\(res.latencyMs)ms) — hover any red-underlined word or [✦ 1] to pop the fix card."
                } else {
                    playgroundSuggestion = nil
                    playgroundStatus = "Looks great — no grammar issues found ✓"
                }
            } catch {
                playgroundStatus = "Grammar check failed: \(error.localizedDescription)"
            }
        }
    }
}
