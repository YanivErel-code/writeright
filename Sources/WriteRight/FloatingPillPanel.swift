import AppKit
import SwiftUI
import WriteRightCore

/// What a short message over another app is about. It picks the symbol, so a failure never wears
/// the tick of a success.
public enum ToastStyle: Equatable, Sendable {
    case success
    case info
    case working
    case problem
}

@MainActor
public final class FloatingPillModel: ObservableObject {
    @Published public var suggestion: GrammarSuggestion?
    @Published public var statusToast: String?
    @Published public var toastStyle: ToastStyle = .info
    @Published public var issueCount: Int = 1
    public var onApply: (() -> Void)?
    public var onDismiss: (() -> Void)?
    public var onBadgeClick: (() -> Void)?
}

/// The colours of the pieces that float over other apps. They sit on somebody else's document, so
/// they are fixed here instead of following that app.
enum FloatingStyle {
    /// The red of the underlines WriteRight draws, dark enough for white digits on it.
    static let mistake = Color(red: 0.86, green: 0.14, blue: 0.21)
    static let surface = Color(nsColor: .windowBackgroundColor)
    static let hairline = Color.primary.opacity(0.14)
}

extension View {
    /// The shadow of a piece that floats over other apps. Its panel is only a few points larger
    /// than the piece. On macOS 26 a wide shadow ends at the panel's edge as a grey rectangle on a
    /// white page, so there it is narrow enough to fade out before that edge.
    @ViewBuilder
    func floatingShadow(opacity: Double, radius: CGFloat, y: CGFloat) -> some View {
        if #available(macOS 27.0, *) {
            shadow(color: Color.black.opacity(opacity), radius: radius, x: 0, y: y)
        } else {
            shadow(color: Color.black.opacity(opacity), radius: 2, x: 0, y: 1)
        }
    }
}

/// The small badge that says "there is a suggestion here": a spark and the number of suggestions.
/// Used over other apps and inside the Playground.
struct SuggestionBadge: View {
    let count: Int

    /// Close to a capsule. A rounded rectangle is used because it draws cleanly over the text view
    /// of the Playground too.
    private var outline: RoundedRectangle {
        RoundedRectangle(cornerRadius: 13, style: .continuous)
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "sparkle")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
            Text("\(max(1, count))")
                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .frame(minWidth: 20, minHeight: 20)
                .background(FloatingStyle.mistake, in: Capsule())
        }
        // Three points around the count: the badge is 26 points high, which fits a title bar.
        .padding(.leading, 8)
        .padding(.trailing, 3)
        .padding(.vertical, 3)
        .background(FloatingStyle.surface, in: outline)
        .overlay(outline.strokeBorder(FloatingStyle.hairline, lineWidth: 1))
        .floatingShadow(opacity: 0.16, radius: 6, y: 2)
        .contentShape(outline)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(count <= 1 ? "1 suggestion" : "\(count) suggestions")
    }
}

private struct CompactBadgeView: View {
    @ObservedObject var model: FloatingPillModel

    var body: some View {
        Button(action: { model.onBadgeClick?() }) {
            SuggestionBadge(count: model.issueCount)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows the suggested correction")
        .padding(FloatingPillPanelController.badgePadding)
    }
}

/// The two buttons of the suggestion card. The card sits in a panel that never becomes the key
/// window, where system buttons are drawn greyed out; these keep their colours.
private struct CardButtonStyle: ButtonStyle {
    let isPrimary: Bool
    let isHovering: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: isPrimary ? .semibold : .regular))
            .foregroundStyle(isPrimary ? Color.white : Color.primary)
            .padding(.horizontal, 12)
            .frame(minHeight: 28)
            .background(background(isPressed: configuration.isPressed), in: Capsule())
            .contentShape(Capsule())
    }

    private func background(isPressed: Bool) -> Color {
        if isPrimary {
            return Color.accentColor.opacity(isPressed ? 0.75 : (isHovering ? 0.9 : 1))
        }
        return Color.primary.opacity(isPressed ? 0.16 : (isHovering ? 0.12 : 0.07))
    }
}

/// How high the sentence of a suggestion card would be if nothing limited it.
private struct SentenceHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct HoverSuggestionCardView: View {
    @ObservedObject var model: FloatingPillModel
    @State private var isHoveringSentence = false
    @State private var sentenceHeight: CGFloat = 0
    @State private var isHoveringApply = false
    @State private var isHoveringDismiss = false

    var body: some View {
        Group {
            if let suggestion = model.suggestion {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Correct the sentence")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        Text("WriteRight, on this Mac · \(suggestion.latencyMs) ms")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 12)

                    // The sentence itself is a button: clicking the correction applies it. A very
                    // long one scrolls between the heading and the buttons, which stay in place.
                    ScrollView(.vertical) {
                        Button(action: { model.onApply?() }) {
                            Self.diffText(suggestion.diffs)
                                .font(.system(size: 15))
                                .lineSpacing(2)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 7)
                                .background(
                                    isHoveringSentence ? Color.accentColor.opacity(0.10) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                )
                                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .onHover { isHoveringSentence = $0 }
                        .accessibilityLabel("Apply the correction: \(suggestion.corrected)")
                        .help("Click to apply")
                        .background(GeometryReader { proxy in
                            Color.clear.preference(key: SentenceHeightKey.self, value: proxy.size.height)
                        })
                        // Room for the last line to come clear of the fade below.
                        .padding(.bottom, isSentenceCut ? Self.fadeHeight - 7 : 0)
                    }
                    .onPreferenceChange(SentenceHeightKey.self) { sentenceHeight = $0 }
                    // As high as the sentence, up to the limit.
                    .frame(maxHeight: Self.sentenceMaxHeight)
                    .fixedSize(horizontal: false, vertical: true)
                    // A sentence that goes on below fades out, so that it does not look complete.
                    .mask {
                        VStack(spacing: 0) {
                            Rectangle()
                            LinearGradient(
                                colors: [.black, .black.opacity(isSentenceCut ? 0 : 1)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            .frame(height: Self.fadeHeight)
                        }
                    }
                    .padding(.horizontal, 6)

                    HStack(spacing: 8) {
                        Button(action: { model.onDismiss?() }) {
                            Text("Dismiss")
                        }
                        .buttonStyle(CardButtonStyle(isPrimary: false, isHovering: isHoveringDismiss))
                        .onHover { isHoveringDismiss = $0 }

                        Spacer(minLength: 8)

                        Button(action: { model.onApply?() }) {
                            HStack(spacing: 7) {
                                Text("Apply")
                                Text("⌥Tab")
                                    .font(.system(size: 11, weight: .medium))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1.5)
                                    .background(Color.white.opacity(0.22), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                            }
                            .lineLimit(1)
                            .fixedSize()
                        }
                        .buttonStyle(CardButtonStyle(isPrimary: true, isHovering: isHoveringApply))
                        .onHover { isHoveringApply = $0 }
                        .accessibilityLabel("Apply")
                        .accessibilityHint("Option Tab")
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 2)
                    .padding(.bottom, 12)
                }
                .frame(width: 390, alignment: .leading)
                .background(FloatingStyle.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(FloatingStyle.hairline, lineWidth: 1)
                )
                .floatingShadow(opacity: 0.20, radius: 16, y: 6)
                .padding(8)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Seven and a half lines: the half line, fading out, shows that there is more to scroll to.
    static let sentenceMaxHeight: CGFloat = 166
    static let fadeHeight: CGFloat = 20

    private var isSentenceCut: Bool { sentenceHeight > Self.sentenceMaxHeight + 0.5 }

    /// The sentence with its changes marked: what goes is struck through and grey, what comes is
    /// semibold and in the accent colour. Weight and the line through the text carry the meaning;
    /// the colour only helps.
    static func diffText(_ segments: [DiffSegment]) -> Text {
        var result = Text("")
        var previous: DiffSegment?
        for segment in segments {
            // "hi" replaced by "Hi" arrives as two segments with nothing between them.
            if let previous, Self.needsGap(between: previous, and: segment) {
                result = result + Text(" ")
            }
            switch segment.kind {
            case .unchanged:
                result = result + Text(segment.text).foregroundColor(.primary)
            case .removed:
                result = result + Text(segment.text)
                    .strikethrough(true, color: .secondary)
                    .foregroundColor(.secondary)
            case .added:
                result = result + Text(segment.text)
                    .fontWeight(.semibold)
                    .foregroundColor(.accentColor)
            }
            previous = segment
        }
        return result
    }

    static func needsGap(between first: DiffSegment, and second: DiffSegment) -> Bool {
        guard first.kind != .unchanged, second.kind != .unchanged, first.kind != second.kind else { return false }
        guard let last = first.text.last, let next = second.text.first else { return false }
        return !last.isWhitespace && !next.isWhitespace
    }
}

private struct StatusToastView: View {
    @ObservedObject var model: FloatingPillModel

    var body: some View {
        Group {
            if let toast = model.statusToast {
                HStack(spacing: 8) {
                    symbol
                    Text(toast)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.primary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.regularMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(FloatingStyle.hairline, lineWidth: 1))
                .floatingShadow(opacity: 0.18, radius: 10, y: 4)
                .padding(8)
                .accessibilityElement(children: .combine)
            }
        }
        .fixedSize()
    }

    @ViewBuilder
    private var symbol: some View {
        switch model.toastStyle {
        case .success:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .info:
            Image(systemName: "info.circle.fill").foregroundStyle(.secondary)
        case .working:
            Image(systemName: "ellipsis.circle.fill").foregroundStyle(.secondary)
        case .problem:
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        }
    }
}

private final class NonActivatingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// What the pointer is on in the Playground, WriteRight's own window: there the editor reports the
/// flagged word under the pointer, and no underline panel floats over it.
private struct PlaygroundPointer {
    let word: CGRect
}

/// Shows the underlines, the badge, the card and the short messages over the app in front.
///
/// What is on screen is decided by `SignBoard` (WriteRightCore), where each decision is tested:
/// which key takes the signs away, what scrolling does, when a suggestion may be shown, when
/// Option-Tab applies. Where a piece goes is decided by `OverlayPlacement`. This class carries
/// both out: it tells the board what happened and makes the panels show what the board says
/// (`render`).
@MainActor
public final class FloatingPillPanelController {
    public let model = FloatingPillModel()
    public let underlineOverlay = UnderlineOverlayPanelController()

    /// Called when the field of the current suggestion has to be looked at again: its window
    /// was moved or resized, the text was scrolled, the field grew. The signs have been taken
    /// off the screen. The owner waits a moment, and every further call pushes the look back.
    public var onSurroundingsChanged: (() -> Void)?

    private let badgePanel: NonActivatingPanel
    private let badgeHosting: NSHostingView<CompactBadgeView>

    private let cardPanel: NonActivatingPanel
    private let cardHosting: NSHostingView<HoverSuggestionCardView>

    private let toastPanel: NonActivatingPanel
    private let toastHosting: NSHostingView<StatusToastView>

    /// What is on screen, and what each thing that happens does to it.
    private var board = SignBoard()
    /// The underlines the board may show.
    private var underlines: (spans: [CGRect], sentence: [CGRect], tinted: Bool)?

    private var activeTriggerRect: CGRect?
    private var hoverHideWorkItem: DispatchWorkItem?
    private var hoverWaitWorkItem: DispatchWorkItem?
    private var hoverWaitDue: TimeInterval?
    private var toastHideWorkItem: DispatchWorkItem?
    private var lastHoverEvalTime: TimeInterval = 0
    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var spaceObserver: NSObjectProtocol?
    private var displayObserver: NSObjectProtocol?

    /// The field of the current suggestion and what is around it: where its pieces may go.
    private var placer: OverlayPlacer?
    /// The same for the message on screen.
    private var toastPlacer: OverlayPlacer?
    private var playgroundPointer: PlaygroundPointer?
    private let windowWatcher = WindowFrameWatcher()
    private let fieldWatcher = FieldWatcher()
    private let lineWatcher = TypedLineWatcher()
    /// The field as it was when it was last found changed. A suggestion is shown only once the
    /// field is the same at two looks in a row.
    private var fieldWhenItChanged: FieldWatch?
    /// The slow second look at the place the badge was given, and at the message's.
    private var badgeConfirmation: Task<Void, Never>?
    private var toastConfirmation: Task<Void, Never>?

    /// The transparent room around each piece inside its panel, for the shadow. A piece keeps at
    /// least this distance from the text field, so not even its shadow lies on it; the placement
    /// rule uses the same numbers.
    static let badgePadding = OverlayPieces.badgeShadowRoom
    static let cardPadding = OverlayPieces.cardShadowRoom
    static let toastPadding = OverlayPieces.messageShadowRoom

    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// True while a suggestion is shown via red underlines, badge, or popped hover card.
    public var isVisible: Bool {
        board.signsOnScreen
    }

    public var isCardPopped: Bool {
        board.card != nil
    }

    /// True while Option-Tab is WriteRight's key: a suggestion has a sign on screen, or its
    /// signs stepped aside for typing or scrolling and the next check's answer is awaited. In
    /// the second case the key is held, and what the check brings back is applied.
    public var hasActiveSuggestion: Bool {
        model.suggestion != nil && board.takesOptionTab(at: Self.now)
    }

    /// True while a suggestion can be applied as it stands: it has a sign on screen.
    public var hasSuggestionOnScreen: Bool {
        model.suggestion != nil && board.signsOnScreen
    }

    public var currentSuggestion: GrammarSuggestion? {
        model.suggestion
    }

    /// The suggestion to apply now, when Option-Tab or the card asks for it. Nil while its signs
    /// are away: then it is applied as soon as the next check has brought it back, and not at
    /// all if that check finds nothing.
    public func suggestionToApply() -> GrammarSuggestion? {
        guard let suggestion = model.suggestion else { return nil }
        return board.applyAsked(at: Self.now) == .applyNow ? suggestion : nil
    }

    public init() {
        self.badgeHosting = NSHostingView(rootView: CompactBadgeView(model: model))
        self.badgePanel = Self.makePanel(contentRect: CGRect(x: 0, y: 0, width: 64, height: 38), contentView: badgeHosting)
        // It goes with the key that is pressed, and macOS would take a fifth of a second to fade it out over the next letters.
        badgePanel.animationBehavior = .none

        self.cardHosting = NSHostingView(rootView: HoverSuggestionCardView(model: model))
        self.cardPanel = Self.makePanel(contentRect: CGRect(x: 0, y: 0, width: 410, height: 150), contentView: cardHosting)

        self.toastHosting = NSHostingView(rootView: StatusToastView(model: model))
        self.toastPanel = Self.makePanel(contentRect: CGRect(x: 0, y: 0, width: 220, height: 48), contentView: toastHosting)
        // A message is only read. A click where it lies belongs to the app under it.
        toastPanel.ignoresMouseEvents = true

        model.onBadgeClick = { [weak self] in
            guard let self, self.model.suggestion != nil, let badge = self.board.badge else { return }
            // A click is as deliberate as it gets: no waiting.
            self.popCard(trigger: badge)
        }

        installMouseHoverMonitors()
        installSpaceObservers()
    }

    isolated deinit {
        if let globalMouseMonitor {
            NSEvent.removeMonitor(globalMouseMonitor)
        }
        if let localMouseMonitor {
            NSEvent.removeMonitor(localMouseMonitor)
        }
        if let spaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver)
        }
        if let displayObserver {
            NotificationCenter.default.removeObserver(displayObserver)
        }
    }

    private static func makePanel(contentRect: CGRect, contentView: NSView) -> NonActivatingPanel {
        let p = NonActivatingPanel(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isFloatingPanel = true
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.becomesKeyOnlyIfNeeded = true
        p.contentView = contentView
        return p
    }

    private func installMouseHoverMonitors() {
        // A released button counts too: a suggestion that arrived during a drag waits for it.
        let released: Set<NSEvent.EventType> = [.leftMouseUp, .rightMouseUp, .otherMouseUp]
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.mouseMoved, .leftMouseDragged, .leftMouseUp, .rightMouseUp, .otherMouseUp]
        ) { [weak self] event in
            let wasReleased = released.contains(event.type)
            Task { @MainActor [weak self] in
                if wasReleased {
                    self?.mouseButtonReleased()
                } else {
                    self?.handleMouseMoved(NSEvent.mouseLocation)
                }
            }
        }
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handleMouseMoved(NSEvent.mouseLocation)
            }
            return event
        }
    }

    /// The panels are on every Space, so on a swipe to another Space or to another full-screen
    /// window of the same app they would stay where they were, over a window they do not belong
    /// to. No key, click or scroll tells of that; these two notices do.
    private func installSpaceObservers() {
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.surroundingsChanged()
            }
        }
        displayObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.surroundingsChanged()
            }
        }
    }

    /// True for a click on the badge or the card themselves, which is WriteRight's own.
    public func containsScreenPoint(_ point: NSPoint) -> Bool {
        board.ownsClick(at: point)
    }

    // MARK: - From the board to the screen

    /// Makes the panels show what the board says, and nothing else. Called after everything
    /// that changes the board. It asks no other app anything.
    private func render() {
        if board.underlinesShown, let underlines {
            if !underlineOverlay.isVisible {
                underlineOverlay.show(
                    spanRects: underlines.spans,
                    sentenceHighlightRects: underlines.sentence,
                    tinted: underlines.tinted
                )
            }
        } else {
            underlines = nil
            if underlineOverlay.isVisible {
                underlineOverlay.hide()
            }
        }

        show(board.badge, in: badgePanel, padding: Self.badgePadding)
        if board.badge == nil {
            badgeConfirmation?.cancel()
            badgeConfirmation = nil
        }

        show(board.card, in: cardPanel, padding: Self.cardPadding)
        if board.card == nil {
            hoverHideWorkItem?.cancel()
            hoverHideWorkItem = nil
            activeTriggerRect = nil
        }

        show(board.message, in: toastPanel, padding: Self.toastPadding)
        if board.message == nil {
            toastHideWorkItem?.cancel()
            toastHideWorkItem = nil
            toastConfirmation?.cancel()
            toastConfirmation = nil
            toastPlacer = nil
            if model.statusToast != nil {
                model.statusToast = nil
            }
        }

        fieldWatcher.countsCharacters = board.watchesCharacters
        if !board.watchesField {
            fieldWatcher.stop()
        }
        if !board.signsOnScreen {
            lineWatcher.stop()
        }
        if !board.hasSuggestion {
            if model.suggestion != nil {
                model.suggestion = nil
            }
            placer = nil
            fieldWhenItChanged = nil
            windowWatcher.stop()
        }
        DebugLog.shared.onScreen(board.signsOnScreen, card: board.card != nil, message: model.statusToast)
    }

    /// - Parameter body: the piece as it is seen; nil takes the panel off the screen.
    private func show(_ body: CGRect?, in panel: NSPanel, padding: CGFloat) {
        guard let body else {
            if panel.isVisible {
                panel.orderOut(nil)
            }
            return
        }
        let frame = body.insetBy(dx: -padding, dy: -padding)
        if panel.frame != frame {
            panel.setFrame(frame, display: true)
        }
        if !panel.isVisible {
            panel.orderFrontRegardless()
        }
    }

    private func carryOut(_ actions: [SignBoard.Action]) {
        for action in actions {
            switch action {
            case .checkAgain:
                onSurroundingsChanged?()
            case .forgetSuggestion:
                // `render` has dropped it and stopped the watching.
                break
            case .placeMessageAgain:
                guard let toastPlacer else { break }
                placeToast(
                    with: OverlayPlacer(surroundings: toastPlacer.surroundings.readAgain()),
                    outlastsTyping: board.messageOutlastsTyping
                )
            }
        }
    }

    // MARK: - Showing a suggestion

    /// Shows the red underlines and the badge for a suggestion in the field of `asChecked`.
    ///
    /// The badge goes beside the field, never into it (see `OverlayPlacement`); when no place is
    /// free and underlines mark the mistake, there is no badge. The card does not open here: it
    /// waits for the pointer to move onto a flagged word or the badge. While the text is being
    /// scrolled or a mouse button is held, nothing is shown yet.
    func presentSuggestion(
        _ suggestion: GrammarSuggestion,
        spanRects: [CGRect],
        sentenceHighlightRects: [CGRect] = [],
        around asChecked: FieldSurroundings
    ) {
        cancelHoverWork()
        playgroundPointer = nil
        underlines = nil
        // The field as it is now. The check took a moment: the box may have grown by a line,
        // its window may have moved, or more text may have come in since the field was read
        // for it. Then the places of its words are those of before, and it is checked again.
        var surroundings = asChecked.readAgain()
        if let line = surroundings.line {
            // In a terminal it is the line that moves, with everything above it.
            surroundings.asRead = FieldWatch(frame: line.frame, characters: nil)
        }
        var fieldChanged = FieldWatch.moved(from: asChecked.field, to: surroundings.field)
        if let before = fieldWhenItChanged, let now = surroundings.asRead,
           before.hasChanged(frame: now.frame, characters: now.characters)
        {
            fieldChanged = true
            // A line that has grown because more was typed has not moved: its upper edge is where it was.
            if let line = surroundings.line, let was = before.frame, abs(was.maxY - line.frame.maxY) >= 1 { lineWatcher.lineMoved() }
        }
        let line = surroundings.line
        let keepsOffTheLine = line != nil && lineWatcher.lineIsRestless
        if keepsOffTheLine {
            // A program writes on and on and pushes the line along, and signs beside it would flash. The badge in the
            // title bar says that there is a suggestion, until the line has come to rest.
            surroundings.line = nil
            fieldChanged = false
        }
        fieldWhenItChanged = fieldChanged ? surroundings.asRead : nil
        let arrival = board.suggestionArrives(
            at: Self.now,
            buttonHeld: NSEvent.pressedMouseButtons != 0,
            fieldChanged: fieldChanged
        )
        model.suggestion = suggestion
        model.issueCount = 1
        switch arrival {
        case .apply:
            render()
            model.onApply?()
            return
        case .later(let checkAgain):
            DebugLog.shared.signsWait()
            render()
            if checkAgain {
                onSurroundingsChanged?()
            }
            return
        case .show:
            break
        }

        // Only rectangles that are one line of text, in the part of the field that can be seen,
        // get an underline or a tint.
        let drawable = UnderlineGeometry.drawable(
            spans: keepsOffTheLine ? [] : spanRects,
            sentence: sentenceHighlightRects,
            caret: surroundings.caret,
            within: surroundings.field
        )
        let underlined = !drawable.spans.isEmpty
        // In a terminal nothing red lies behind the words either: there the text is all the person looks at.
        underlines = underlined
            ? (spans: drawable.spans, sentence: drawable.sentence, tinted: surroundings.line == nil)
            : nil
        if underlineOverlay.isVisible {
            // An earlier suggestion's: `render` draws the new ones.
            underlineOverlay.hide()
        }

        let placer = OverlayPlacer(surroundings: surroundings, flagged: drawable.spans)
        self.placer = placer
        let place = badgePlace(with: placer, underlinesShown: underlined)
        DebugLog.shared.signs(underlines: drawable.spans.count, badge: place)
        let actions = board.signsPlaced(underlines: underlined, badge: place?.frame, pointer: NSEvent.mouseLocation)
        render()
        carryOut(actions)
        guard board.hasSuggestion else { return }

        if let place {
            confirmBadge(place, with: placer, underlinesShown: underlined)
        }
        if let pid = surroundings.pid {
            windowWatcher.watch(pid: pid) { [weak self] in
                self?.surroundingsChanged()
            }
        }
        if let line {
            lineWatcher.watch(
                suggestion.original,
                flagged: suggestion.issueSpans.map(\.rangeInSentence),
                at: line,
                in: surroundings,
                waitsForRest: keepsOffTheLine,
                badge: { [weak self] in self?.board.badge },
                onMove: { [weak self] now in
                    self?.fieldChanged(to: FieldWatch(frame: now?.frame, characters: nil))
                }
            )
        } else {
            watchField(of: surroundings)
        }
    }

    private func badgePlace(with placer: OverlayPlacer, underlinesShown: Bool) -> OverlayPlacement.Result? {
        badgeHosting.layoutSubtreeIfNeeded()
        let padding = Self.badgePadding
        let fitting = badgeHosting.fittingSize
        let body = CGSize(width: max(40, fitting.width - 2 * padding), height: max(22, fitting.height - 2 * padding))
        return placer.badge(
            size: body,
            underlinesShown: underlinesShown,
            keepOff: board.others(than: .badge),
            probe: placer.makeProbe()
        )
    }

    /// A browser answers a row of quick questions with guesses, so a place can look free with a
    /// button on it. The place the badge was given is looked at again, slowly and without
    /// holding anything up. Only a place both looks agree on is kept: otherwise the badge moves
    /// on, a few times at most, and then goes if underlines mark the mistake anyway
    /// (`PlaceTrial`).
    private func confirmBadge(_ place: OverlayPlacement.Result, with placer: OverlayPlacer, underlinesShown: Bool) {
        badgeConfirmation?.cancel()
        badgeConfirmation = nil
        guard let probe = placer.makeProbe(slow: true) else { return }
        let given = place.frame
        badgeConfirmation = Task { @MainActor [weak self] in
            let found = await probe.lookAgainSlowly(given)
            guard let self, !Task.isCancelled, self.board.badge == given else { return }
            var next = placer
            let verdict = next.trial.secondLook(at: given, calledFree: place.isClear, found: found, mustBeShown: !underlinesShown)
            guard verdict != .stays else { return }
            self.placer = next
            let again = verdict == .movesOn ? self.badgePlace(with: next, underlinesShown: underlinesShown) : nil
            DebugLog.shared.badgeMoves(to: again)
            let actions = self.board.badgeMoved(to: again?.frame)
            self.render()
            self.carryOut(actions)
            if let again, self.board.badge == again.frame {
                self.confirmBadge(again, with: next, underlinesShown: underlinesShown)
            }
        }
    }

    /// While something of WriteRight stands where the field can reach it, the field is looked at
    /// a few times a second (`SignBoard.watchesField`): when it has moved or grown, or got more text
    /// without a key press, the signs go and it is checked again, and a message moves out of its
    /// way. In a terminal the line that is typed is watched instead (`TypedLineWatcher`).
    private func watchField(of surroundings: FieldSurroundings) {
        guard board.watchesField, surroundings.field != nil, let pid = surroundings.pid, let element = surroundings.element else {
            return
        }
        fieldWatcher.watch(pid: pid, element: element, asRead: surroundings.asRead) { [weak self] now in
            self?.fieldChanged(to: now)
        }
    }

    /// The pointer is on a flagged word, or on the badge, in the Playground. The card opens as it
    /// does over other apps: after a moment, outside the editor.
    ///
    /// - Parameters:
    ///   - triggerScreenRect: the word or the badge, on screen.
    ///   - editorScreenFrame: the Playground's editor, which the card stays out of.
    ///   - atOnce: true for a click.
    public func popPlaygroundCard(
        suggestion: GrammarSuggestion,
        triggerScreenRect: CGRect,
        editorScreenFrame: CGRect?,
        atOnce: Bool = false,
        onApply: @escaping () -> Void,
        onDismiss: @escaping () -> Void
    ) {
        hoverHideWorkItem?.cancel()
        hoverHideWorkItem = nil
        if playgroundPointer == nil || !board.hasSuggestion {
            // The Playground takes over: nothing floats over another app from here on, and
            // nothing of another app's is still looked at.
            board.suggestionInOwnWindow()
        }
        model.suggestion = suggestion
        model.issueCount = 1
        model.onApply = onApply
        model.onDismiss = onDismiss
        playgroundPointer = PlaygroundPointer(word: triggerScreenRect)
        render()
        placer = OverlayPlacer(
            surroundings: FieldSurroundings(
                pid: nil,
                element: nil,
                field: editorScreenFrame,
                window: nil,
                caret: nil
            )
        )
        if atOnce {
            cancelHoverWait()
            if board.card == nil {
                popCard(trigger: triggerScreenRect)
            }
        } else {
            pointer(at: NSEvent.mouseLocation, moved: true)
        }
    }

    /// A suggestion appeared in the Playground. Until the pointer moves, nothing opens.
    public func pointerRestsNow() {
        board.pointerRests(at: NSEvent.mouseLocation)
    }

    // MARK: - Hiding

    public func hideCardOnly() {
        cancelHoverWork()
        playgroundPointer = nil
        board.cardClosed(pointer: NSEvent.mouseLocation)
        render()
    }

    /// Takes the underlines, the badge and the card off the screen and keeps the suggestion: the
    /// text is being changed or scrolled, so their places no longer hold. They come back when the
    /// next check has answered. Until then Option-Tab is held for that answer.
    public func hideOverlaysOnly() {
        cancelHoverWork()
        board.signsStepAside(at: Self.now)
        render()
    }

    /// Takes everything off the screen, a message included, and drops the suggestion.
    public func hideAll() {
        cancelHoverWork()
        playgroundPointer = nil
        let actions = board.everythingGoes()
        render()
        carryOut(actions)
    }

    /// Takes the signs off the screen and drops the suggestion; a message stays. For the check
    /// that follows a typing pause and finds nothing to correct.
    public func hideSuggestion() {
        cancelHoverWork()
        playgroundPointer = nil
        let actions = board.suggestionGoes()
        render()
        carryOut(actions)
    }

    /// Return was pressed (see `SignBoard.lineEnded`).
    public func lineEnded() {
        cancelHoverWork()
        playgroundPointer = nil
        let actions = board.lineEnded()
        render()
        carryOut(actions)
    }

    /// A key was pressed in the app in front (see `SignBoard.key`).
    ///
    /// This runs for every key that is typed, so it only takes things off the screen. It asks no
    /// other app anything.
    public func keyPressed(_ effect: TypedKey.Effect) {
        let actions = board.key(effect, at: Self.now)
        guard effect != .leavesText else { return }
        cancelHoverWork()
        render()
        carryOut(actions)
    }

    /// The text was scrolled with the wheel. Called for every turn, whether or not anything is
    /// on screen: the signs go at the first, and every one pushes the next look at the field
    /// back, so that they are placed again once the text rests and not in the middle of it.
    public func scrolled() {
        let actions = board.scrolled(at: Self.now)
        cancelHoverWork()
        render()
        carryOut(actions)
    }

    /// The window was moved or resized, another Space came to the front, or the displays
    /// changed. The signs and a message go at the first notice; every notice pushes the next
    /// look at the field back.
    private func surroundingsChanged() {
        let actions = board.surroundingsChanged(at: Self.now)
        cancelHoverWork()
        render()
        carryOut(actions)
    }

    /// The field moved, grew or got more text without a key press.
    private func fieldChanged(to now: FieldWatch) {
        fieldWhenItChanged = now
        let actions = board.fieldChanged(at: Self.now)
        cancelHoverWork()
        render()
        carryOut(actions)
    }

    private func mouseButtonReleased() {
        carryOut(board.buttonReleased())
    }

    private func hideToast() {
        board.messageGone()
        render()
    }

    private func cancelHoverWait() {
        hoverWaitWorkItem?.cancel()
        hoverWaitWorkItem = nil
        hoverWaitDue = nil
    }

    private func cancelHoverWork() {
        hoverHideWorkItem?.cancel()
        hoverHideWorkItem = nil
        cancelHoverWait()
    }

    // MARK: - Messages

    /// Shows a short message beside the field of `context`, never over it unless the field fills
    /// the display, and lets clicks through.
    /// - Parameter outlastsTyping: for a message that comes up while the person types: it keeps
    ///   further off the field, and the next key does not take it away.
    public func showToast(
        _ message: String,
        style: ToastStyle = .info,
        near context: FocusedContext,
        duration: TimeInterval = 1.8,
        outlastsTyping: Bool = false
    ) {
        toastHideWorkItem?.cancel()
        model.toastStyle = style
        model.statusToast = message

        // The field as it is now: after a correction it may be a line higher than it was.
        placeToast(
            with: OverlayPlacer(surroundings: FieldSurroundings(context: context).readAgain()),
            outlastsTyping: outlastsTyping
        )

        let item = DispatchWorkItem { [weak self] in
            self?.hideToast()
        }
        toastHideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: item)
    }

    /// - Parameter confirm: look at the place a second time, slowly, and move the message when
    ///   that look finds the place taken.
    private func placeToast(with placer: OverlayPlacer, outlastsTyping: Bool, confirm: Bool = true) {
        toastConfirmation?.cancel()
        toastConfirmation = nil
        toastHosting.layoutSubtreeIfNeeded()
        let fitting = toastHosting.fittingSize
        let padding = Self.toastPadding
        let body = CGSize(width: max(150, fitting.width) - 2 * padding, height: max(42, fitting.height) - 2 * padding)

        guard let place = placer.message(
            size: body,
            outlastsTyping: outlastsTyping,
            keepOff: board.others(than: .message),
            probe: placer.makeProbe()
        ) else {
            // It is left out (see `OverlayPlacement.message`).
            hideToast()
            return
        }
        toastPlacer = placer
        board.messageShown(
            at: place.frame,
            field: OverlayPlacement.textArea(of: placer.scene),
            outlastsTyping: outlastsTyping
        )
        render()
        // Signs of a suggestion have the field watched already, from when they were placed.
        if board.watchesField, !board.signsOnScreen {
            watchField(of: placer.surroundings)
        }
        if confirm {
            confirmToast(place, with: placer)
        }
    }

    /// The second, slow look for a message (see `confirmBadge`). A message has to be shown: it
    /// moves to the next place the rule gives, and goes for good only when it came by itself and
    /// the rule gives none.
    private func confirmToast(_ place: OverlayPlacement.Result, with placer: OverlayPlacer) {
        // A corner of the display and a spot inside the field were not taken on a quick look.
        guard place.place != .screenCorner, place.place != .leastText, let probe = placer.makeProbe(slow: true) else { return }
        let given = place.frame
        toastConfirmation = Task { @MainActor [weak self] in
            let found = await probe.lookAgainSlowly(given)
            guard let self, !Task.isCancelled, self.board.message == given else { return }
            var next = placer
            let verdict = next.trial.secondLook(at: given, calledFree: place.isClear, found: found, mustBeShown: true)
            guard verdict != .stays else { return }
            self.placeToast(
                with: next,
                outlastsTyping: self.board.messageOutlastsTyping,
                confirm: verdict == .movesOn
            )
        }
    }

    // MARK: - Pointer

    public func handleMouseMoved(_ mouse: NSPoint) {
        guard model.suggestion != nil else { return }

        let now = Self.now
        if now - lastHoverEvalTime < 0.016 { return }
        lastHoverEvalTime = now

        pointer(at: mouse, moved: true)
    }

    /// The flagged word or the badge under the pointer.
    private func hoverTarget(at mouse: CGPoint) -> CGRect? {
        if let playgroundPointer {
            return playgroundPointer.word.insetBy(dx: -7, dy: -7).contains(mouse) ? playgroundPointer.word : nil
        }
        if board.underlinesShown, let word = underlineOverlay.wordRect(at: mouse) {
            return word
        }
        if let badge = board.badge, badge.insetBy(dx: -Self.badgePadding, dy: -Self.badgePadding).contains(mouse) {
            return badge
        }
        return nil
    }

    /// - Parameter moved: false when this is the end of a wait and not a movement.
    private func pointer(at mouse: CGPoint, moved: Bool) {
        let target = hoverTarget(at: mouse)

        if board.card != nil {
            // 1. On a flagged word or the badge: the card stays open, and stays where it is.
            if let target {
                hoverHideWorkItem?.cancel()
                hoverHideWorkItem = nil
                activeTriggerRect = target
                return
            }
            // 2. On the card, or on the way between the word and the card.
            if HoverGeometry.contains(mouse: mouse, triggerRect: activeTriggerRect, cardFrame: cardPanel.frame) {
                hoverHideWorkItem?.cancel()
                hoverHideWorkItem = nil
                return
            }
            // 3. Elsewhere: close after a short grace, unless the pointer comes back.
            scheduleCardHide()
            return
        }

        let now = Self.now
        let buttonHeld = NSEvent.pressedMouseButtons != 0
        let decision = moved
            ? board.pointerMoved(to: mouse, over: target, buttonHeld: buttonHeld, at: now)
            : board.waitEnded(over: target, buttonHeld: buttonHeld, at: now)
        switch decision {
        case .idle:
            cancelHoverWait()
        case .wait(let until):
            scheduleHoverWait(until: until, now: now)
        case .open(let trigger):
            cancelHoverWait()
            popCard(trigger: trigger)
        }
    }

    private func scheduleHoverWait(until due: TimeInterval, now: TimeInterval) {
        if let hoverWaitDue, hoverWaitWorkItem != nil, abs(hoverWaitDue - due) < 0.001 { return }
        cancelHoverWait()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.hoverWaitWorkItem = nil
            self.hoverWaitDue = nil
            guard self.model.suggestion != nil else { return }
            self.pointer(at: NSEvent.mouseLocation, moved: false)
        }
        hoverWaitWorkItem = item
        hoverWaitDue = due
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.01, due - now + 0.005), execute: item)
    }

    private func scheduleCardHide() {
        guard hoverHideWorkItem == nil else { return }
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.hoverHideWorkItem = nil
            let mouse = NSEvent.mouseLocation
            if self.hoverTarget(at: mouse) != nil
                || HoverGeometry.contains(mouse: mouse, triggerRect: self.activeTriggerRect, cardFrame: self.cardPanel.frame)
            {
                return
            }
            // Coming back to the word counts as pointing at it anew.
            self.board.cardClosed(pointer: mouse)
            self.render()
        }
        hoverHideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32, execute: item)
    }

    /// Opens the card for a flagged word or the badge: outside the field, near the trigger, off
    /// the badge. Only a field too large to go around gets it inside, on the side of the flagged
    /// line where less lies under it.
    private func popCard(trigger: CGRect) {
        hoverHideWorkItem?.cancel()
        hoverHideWorkItem = nil

        cardHosting.layoutSubtreeIfNeeded()
        let fitting = cardHosting.fittingSize
        let placer = self.placer ?? OverlayPlacer(
            surroundings: FieldSurroundings(pid: nil, element: nil, field: nil, window: nil, caret: nil)
        )
        // The card limits its own height (a long sentence scrolls inside it), so the panel takes
        // the height the card asks for and cuts nothing off. Only the screen sets a limit.
        let display = AXGeometry.displayArea(holding: trigger)
        let room = display.height - 20
        let size = CGSize(
            width: max(280, min(420, fitting.width)),
            height: max(110, min(room, fitting.height))
        )
        let padding = Self.cardPadding
        let body = CGSize(width: size.width - 2 * padding, height: size.height - 2 * padding)

        let frame: CGRect
        if let place = placer.card(size: body, trigger: trigger, keepOff: board.others(than: .card), probe: placer.makeProbe()) {
            frame = place.frame
        } else {
            // The display is smaller than the card: below the trigger, pushed onto the display.
            var origin = CGPoint(x: trigger.minX - 6, y: trigger.minY - size.height - 6)
            origin.x = max(display.minX + 10, min(origin.x, display.maxX - size.width - 10))
            origin.y = max(display.minY + 10, min(origin.y, display.maxY - size.height - 10))
            frame = CGRect(origin: origin, size: size).insetBy(dx: padding, dy: padding)
        }
        board.cardOpened(at: frame)
        render()
        activeTriggerRect = trigger
    }
}

extension FieldSurroundings {
    /// The surroundings of the field a check or a shortcut was made in.
    init(context: FocusedContext) {
        var owner: pid_t?
        if let element = context.element {
            var pid: pid_t = 0
            if AXUIElementGetPid(element, &pid) == .success {
                owner = pid
            }
        }
        let front = NSWorkspace.shared.frontmostApplication
        let running = context.appBundleId.isEmpty
            ? []
            : NSRunningApplication.runningApplications(withBundleIdentifier: context.appBundleId).map(\.processIdentifier)
        self.init(
            pid: OverlayGround.processToAsk(
                frontmost: front.map { (bundleId: $0.bundleIdentifier, pid: $0.processIdentifier) },
                app: context.appBundleId,
                running: running,
                ownerOfElement: owner
            ),
            element: context.element,
            field: context.elementScreenFrame,
            window: context.windowFrame,
            caret: context.caretRect
        )
    }
}
