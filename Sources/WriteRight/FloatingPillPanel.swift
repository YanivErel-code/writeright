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
        .padding(.leading, 9)
        .padding(.trailing, 5)
        .padding(.vertical, 5)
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
        .padding(6)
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

@MainActor
public final class FloatingPillPanelController {
    public let model = FloatingPillModel()
    public let underlineOverlay = UnderlineOverlayPanelController()

    private let badgePanel: NonActivatingPanel
    private let badgeHosting: NSHostingView<CompactBadgeView>

    private let cardPanel: NonActivatingPanel
    private let cardHosting: NSHostingView<HoverSuggestionCardView>

    private let toastPanel: NonActivatingPanel
    private let toastHosting: NSHostingView<StatusToastView>

    private var activeTriggerRect: CGRect?
    private var hoverHideWorkItem: DispatchWorkItem?
    private var toastHideWorkItem: DispatchWorkItem?
    private var lastHoverEvalTime: TimeInterval = 0
    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?

    /// True while a suggestion is shown via red underlines, badge, or popped hover card.
    public var isVisible: Bool {
        cardPanel.isVisible || badgePanel.isVisible || underlineOverlay.isVisible
    }

    public var isCardPopped: Bool {
        cardPanel.isVisible
    }

    public var hasActiveSuggestion: Bool {
        model.suggestion != nil && isVisible
    }

    public var currentSuggestion: GrammarSuggestion? {
        model.suggestion
    }

    public init() {
        self.badgeHosting = NSHostingView(rootView: CompactBadgeView(model: model))
        self.badgePanel = Self.makePanel(contentRect: CGRect(x: 0, y: 0, width: 78, height: 44), contentView: badgeHosting)

        self.cardHosting = NSHostingView(rootView: HoverSuggestionCardView(model: model))
        self.cardPanel = Self.makePanel(contentRect: CGRect(x: 0, y: 0, width: 410, height: 150), contentView: cardHosting)

        self.toastHosting = NSHostingView(rootView: StatusToastView(model: model))
        self.toastPanel = Self.makePanel(contentRect: CGRect(x: 0, y: 0, width: 220, height: 48), contentView: toastHosting)

        model.onBadgeClick = { [weak self] in
            guard let self, self.model.suggestion != nil else { return }
            self.popCard(near: self.badgePanel.frame, preferBelow: false)
        }

        installMouseHoverMonitors()
    }

    isolated deinit {
        if let globalMouseMonitor {
            NSEvent.removeMonitor(globalMouseMonitor)
        }
        if let localMouseMonitor {
            NSEvent.removeMonitor(localMouseMonitor)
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
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleMouseMoved(NSEvent.mouseLocation)
            }
        }
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handleMouseMoved(NSEvent.mouseLocation)
            }
            return event
        }
    }

    public func containsScreenPoint(_ point: NSPoint) -> Bool {
        if cardPanel.isVisible && cardPanel.frame.contains(point) {
            return true
        }
        if badgePanel.isVisible && badgePanel.frame.contains(point) {
            return true
        }
        return false
    }

    /// Shows the red underlines + bottom-right `[✦ 1]` badge, and immediately pops the card
    /// if the user's mouse cursor is already hovering an underlined span or the badge.
    public func presentSuggestion(
        _ suggestion: GrammarSuggestion,
        spanRects: [CGRect],
        sentenceHighlightRects: [CGRect] = [],
        badgeAnchorRect: CGRect
    ) {
        hoverHideWorkItem?.cancel()
        model.suggestion = suggestion
        model.issueCount = 1

        if !spanRects.isEmpty {
            underlineOverlay.show(spanRects: spanRects, sentenceHighlightRects: sentenceHighlightRects)
        } else {
            underlineOverlay.hide()
        }

        positionBadge(at: badgeAnchorRect)

        // Check immediately if mouse is already over a red underline or the badge
        let mouse = NSEvent.mouseLocation
        if let hitRect = underlineOverlay.triggerRectAt(screenPoint: mouse) {
            popCard(near: hitRect, preferBelow: true)
        } else if badgePanel.frame.insetBy(dx: -6, dy: -6).contains(mouse) {
            popCard(near: badgePanel.frame, preferBelow: false)
        } else {
            // Keep unobtrusive until user hovers an underline or the badge!
            cardPanel.orderOut(nil)
            activeTriggerRect = nil
        }
    }

    /// Used by the built-in Playground editor so hovering underlined words inside Playground
    /// pops the exact same hover card right below the word.
    public func popPlaygroundCard(
        suggestion: GrammarSuggestion,
        triggerScreenRect: CGRect,
        onApply: @escaping () -> Void,
        onDismiss: @escaping () -> Void
    ) {
        hoverHideWorkItem?.cancel()
        model.suggestion = suggestion
        model.issueCount = 1
        model.onApply = onApply
        model.onDismiss = onDismiss
        popCard(near: triggerScreenRect, preferBelow: true)
    }

    public func hideCardOnly() {
        hoverHideWorkItem?.cancel()
        activeTriggerRect = nil
        cardPanel.orderOut(nil)
    }

    public func hideOverlaysOnly() {
        underlineOverlay.hide()
        hideCardOnly()
    }

    public func hideAll() {
        hoverHideWorkItem?.cancel()
        activeTriggerRect = nil
        model.suggestion = nil
        underlineOverlay.hide()
        cardPanel.orderOut(nil)
        badgePanel.orderOut(nil)
    }

    public func showToast(
        _ message: String,
        style: ToastStyle = .info,
        anchorRect: CGRect?,
        duration: TimeInterval = 1.8
    ) {
        toastHideWorkItem?.cancel()
        model.toastStyle = style
        model.statusToast = message

        toastHosting.layoutSubtreeIfNeeded()
        let fitting = toastHosting.fittingSize
        let size = CGSize(width: max(150, fitting.width), height: max(42, fitting.height))
        let origin = clampedOrigin(for: size, near: anchorRect, preferBelow: false)
        toastPanel.setFrame(CGRect(origin: origin, size: size), display: true)
        toastPanel.orderFrontRegardless()

        let item = DispatchWorkItem { [weak self] in
            self?.model.statusToast = nil
            self?.toastPanel.orderOut(nil)
        }
        toastHideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: item)
    }

    public func handleMouseMoved(_ mouse: NSPoint) {
        guard model.suggestion != nil else { return }

        let now = ProcessInfo.processInfo.systemUptime
        if now - lastHoverEvalTime < 0.016 { return }
        lastHoverEvalTime = now

        // 1. Hovering directly over a red-underlined word or highlighted mistake sentence -> pop below!
        if let spanRect = underlineOverlay.triggerRectAt(screenPoint: mouse) {
            hoverHideWorkItem?.cancel()
            if !cardPanel.isVisible || activeTriggerRect != spanRect {
                popCard(near: spanRect, preferBelow: true)
            }
            return
        }

        // 2. Hovering over the bottom-right [✦ 1] badge -> pop above badge!
        if badgePanel.isVisible && badgePanel.frame.insetBy(dx: -6, dy: -6).contains(mouse) {
            hoverHideWorkItem?.cancel()
            if !cardPanel.isVisible {
                popCard(near: badgePanel.frame, preferBelow: false)
            }
            return
        }

        // 3. If card is open, keep it open while cursor is inside card, trigger, or connecting bridge
        if cardPanel.isVisible {
            if HoverGeometry.contains(mouse: mouse, triggerRect: activeTriggerRect, cardFrame: cardPanel.frame) {
                hoverHideWorkItem?.cancel()
                return
            }

            // Schedule smooth 320ms grace hide (keeps underlines + [✦ 1] badge visible for re-hover!)
            if hoverHideWorkItem == nil {
                let item = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    self.hoverHideWorkItem = nil
                    let currentMouse = NSEvent.mouseLocation
                    if self.underlineOverlay.triggerRectAt(screenPoint: currentMouse) != nil
                        || (self.badgePanel.isVisible && self.badgePanel.frame.insetBy(dx: -6, dy: -6).contains(currentMouse))
                        || HoverGeometry.contains(mouse: currentMouse, triggerRect: self.activeTriggerRect, cardFrame: self.cardPanel.frame)
                    {
                        return
                    }
                    self.cardPanel.orderOut(nil)
                    self.activeTriggerRect = nil
                }
                hoverHideWorkItem = item
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.32, execute: item)
            }
        }
    }

    private func positionBadge(at anchorRect: CGRect) {
        badgeHosting.layoutSubtreeIfNeeded()
        let fitting = badgeHosting.fittingSize
        let size = CGSize(width: max(72, fitting.width), height: max(40, fitting.height))

        let screen = screenContaining(anchorRect) ?? NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)

        let x = max(visible.minX + 10, min(anchorRect.minX, visible.maxX - size.width - 10))
        let y = max(visible.minY + 10, min(anchorRect.minY, visible.maxY - size.height - 10))

        badgePanel.setFrame(CGRect(origin: CGPoint(x: x, y: y), size: size), display: true)
        badgePanel.orderFrontRegardless()
    }

    private func popCard(near triggerRect: CGRect, preferBelow: Bool) {
        hoverHideWorkItem?.cancel()
        hoverHideWorkItem = nil
        activeTriggerRect = triggerRect

        cardHosting.layoutSubtreeIfNeeded()
        let fitting = cardHosting.fittingSize
        // The card limits its own height (a long sentence scrolls inside it), so the panel takes
        // the height the card asks for and cuts nothing off. Only the screen sets a limit.
        let screen = screenContaining(triggerRect) ?? NSScreen.main ?? NSScreen.screens.first
        let room = (screen?.visibleFrame.height ?? 900) - 20
        let size = CGSize(
            width: max(280, min(420, fitting.width)),
            height: max(110, min(room, fitting.height))
        )

        let origin = clampedOrigin(for: size, near: triggerRect, preferBelow: preferBelow)
        cardPanel.setFrame(CGRect(origin: origin, size: size), display: true)
        cardPanel.orderFrontRegardless()
    }

    private func clampedOrigin(for size: CGSize, near anchor: CGRect?, preferBelow: Bool) -> CGPoint {
        let screen = screenContaining(anchor) ?? NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)

        var origin: CGPoint
        if let anchor {
            let belowY = anchor.minY - size.height - 6
            let aboveY = anchor.maxY + 6
            if preferBelow {
                if belowY >= visible.minY + 8 {
                    origin = CGPoint(x: anchor.minX - 6, y: belowY)
                } else {
                    origin = CGPoint(x: anchor.minX - 6, y: aboveY)
                }
            } else {
                if aboveY + size.height <= visible.maxY - 8 {
                    origin = CGPoint(x: anchor.maxX - size.width, y: aboveY)
                } else {
                    origin = CGPoint(x: anchor.maxX - size.width, y: belowY)
                }
            }
        } else {
            origin = CGPoint(x: visible.maxX - size.width - 20, y: visible.minY + 54)
        }

        origin.x = max(visible.minX + 10, min(origin.x, visible.maxX - size.width - 10))
        origin.y = max(visible.minY + 10, min(origin.y, visible.maxY - size.height - 10))
        return origin
    }

    private func screenContaining(_ rect: CGRect?) -> NSScreen? {
        guard let rect else { return nil }
        let center = CGPoint(x: rect.midX, y: rect.midY)
        return NSScreen.screens.first { $0.frame.contains(center) }
    }
}
