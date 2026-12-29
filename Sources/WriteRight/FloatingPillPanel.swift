import AppKit
import SwiftUI
import WriteRightCore

@MainActor
public final class FloatingPillModel: ObservableObject {
    @Published public var suggestion: GrammarSuggestion?
    @Published public var statusToast: String?
    @Published public var issueCount: Int = 1
    public var onApply: (() -> Void)?
    public var onDismiss: (() -> Void)?
    public var onBadgeClick: (() -> Void)?
}

private struct CompactBadgeView: View {
    @ObservedObject var model: FloatingPillModel

    var body: some View {
        Button(action: { model.onBadgeClick?() }) {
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
                            Text("\(max(1, model.issueCount))")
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
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.96), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.16), radius: 8, x: 0, y: 3)
        }
        .buttonStyle(.plain)
        .padding(6)
    }
}

private struct HoverSuggestionCardView: View {
    @ObservedObject var model: FloatingPillModel
    @State private var isHoveringApply = false
    @State private var isHoveringDismiss = false

    var body: some View {
        Group {
            if let suggestion = model.suggestion {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Correct the sentence")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.secondary)
                        Spacer()
                        Text("⌥Tab")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 5))
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 11)

                    // Clickable diff correction row: clicking the fix applies it
                    Button(action: { model.onApply?() }) {
                        diffText(suggestion.diffs)
                            .font(.system(size: 14.5))
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(
                                isHoveringApply
                                    ? Color(red: 0.16, green: 0.36, blue: 0.90).opacity(0.10)
                                    : Color.clear,
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                    .onHover { isHoveringApply = $0 }
                    .padding(.horizontal, 4)

                    // Dismiss row
                    Button(action: { model.onDismiss?() }) {
                        HStack(spacing: 8) {
                            Image(systemName: "trash")
                                .font(.system(size: 13))
                            Text("Dismiss")
                                .font(.system(size: 13))
                            Spacer()
                        }
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            isHoveringDismiss ? Color.primary.opacity(0.06) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)
                    .onHover { isHoveringDismiss = $0 }
                    .padding(.horizontal, 4)

                    Divider()
                        .padding(.horizontal, 12)

                    HStack(spacing: 7) {
                        ZStack {
                            Circle()
                                .fill(Color(red: 0.06, green: 0.65, blue: 0.44))
                                .frame(width: 17, height: 17)
                            Image(systemName: "checkmark")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundColor(.white)
                        }
                        Text("WriteRight Local AI · \(suggestion.latencyMs)ms")
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary)
                        Spacer()
                        Text("Click to apply")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(Color(red: 0.16, green: 0.36, blue: 0.90))
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
                    .padding(.top, 2)
                }
                .frame(width: 390, alignment: .leading)
                .background(Color(nsColor: .windowBackgroundColor).opacity(0.98), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.20), radius: 16, x: 0, y: 6)
                .padding(8)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func diffText(_ segments: [DiffSegment]) -> Text {
        segments.reduce(Text("")) { partial, seg in
            switch seg.kind {
            case .unchanged:
                return partial + Text(seg.text).foregroundColor(.primary)
            case .removed:
                return partial + Text(seg.text)
                    .fontWeight(.semibold)
                    .strikethrough(true, color: Color(red: 0.85, green: 0.14, blue: 0.22))
                    .foregroundColor(Color(red: 0.85, green: 0.14, blue: 0.22))
            case .added:
                return partial + Text(seg.text)
                    .fontWeight(.semibold)
                    .foregroundColor(Color(red: 0.16, green: 0.36, blue: 0.90))
            }
        }
    }
}

private struct StatusToastView: View {
    @ObservedObject var model: FloatingPillModel

    var body: some View {
        Group {
            if let toast = model.statusToast {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                    Text(toast)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(.primary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(Color.green.opacity(0.45), lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.18), radius: 10, x: 0, y: 4)
                .padding(8)
            }
        }
        .fixedSize()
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

    public func showToast(_ message: String, anchorRect: CGRect?, duration: TimeInterval = 1.8) {
        toastHideWorkItem?.cancel()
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
        let size = CGSize(
            width: max(280, min(420, fitting.width)),
            height: max(110, min(280, fitting.height))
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
