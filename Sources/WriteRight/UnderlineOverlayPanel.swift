import AppKit

private final class ClickThroughOverlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class UnderlineDrawingView: NSView {
    var spanRects: [CGRect] = []
    var sentenceHighlightRects: [CGRect] = []
    var panelOrigin: CGPoint = .zero

    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)

        // Subtle soft pink tint behind the flagged sentence line(s)
        let pinkFill = NSColor(calibratedRed: 0.94, green: 0.24, blue: 0.30, alpha: 0.12)
        pinkFill.setFill()
        for screenRect in sentenceHighlightRects {
            let local = CGRect(
                x: screenRect.origin.x - panelOrigin.x,
                y: screenRect.origin.y - panelOrigin.y,
                width: screenRect.width,
                height: screenRect.height
            )
            NSBezierPath(roundedRect: local, xRadius: 3, yRadius: 3).fill()
        }

        // Crisp 2.2pt red underline beneath each individual erroneous word span
        let redUnderline = NSColor(calibratedRed: 0.89, green: 0.14, blue: 0.20, alpha: 0.96)
        redUnderline.setFill()
        for screenRect in spanRects {
            let local = CGRect(
                x: screenRect.origin.x - panelOrigin.x,
                y: screenRect.origin.y - panelOrigin.y - 1.5,
                width: max(6, screenRect.width),
                height: 2.4
            )
            NSBezierPath(roundedRect: local, xRadius: 1.2, yRadius: 1.2).fill()
        }
    }
}

@MainActor
public final class UnderlineOverlayPanelController {
    private let panel: ClickThroughOverlayPanel
    private let drawingView: UnderlineDrawingView

    public private(set) var spanRects: [CGRect] = []
    public private(set) var sentenceHighlightRects: [CGRect] = []
    public var isVisible: Bool { panel.isVisible && !spanRects.isEmpty }

    public init() {
        self.drawingView = UnderlineDrawingView(frame: .zero)
        self.panel = ClickThroughOverlayPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        // Gone at once, not faded out over text that is being changed.
        panel.animationBehavior = .none
        panel.contentView = drawingView
    }

    /// - Parameter tinted: false for the underlines alone, with nothing behind the words.
    public func show(spanRects: [CGRect], sentenceHighlightRects: [CGRect] = [], tinted: Bool = true) {
        guard !spanRects.isEmpty else {
            hide()
            return
        }

        self.spanRects = spanRects
        if tinted {
            self.sentenceHighlightRects = sentenceHighlightRects.isEmpty ? Self.mergeLineRects(spanRects) : sentenceHighlightRects
        } else {
            self.sentenceHighlightRects = []
        }

        let allRects = self.spanRects + self.sentenceHighlightRects
        var unionRect = allRects[0]
        for r in allRects.dropFirst() {
            unionRect = unionRect.union(r)
        }
        let frame = unionRect.insetBy(dx: -8, dy: -8)

        drawingView.spanRects = self.spanRects
        drawingView.sentenceHighlightRects = self.sentenceHighlightRects
        drawingView.panelOrigin = frame.origin
        drawingView.frame = CGRect(origin: .zero, size: frame.size)

        panel.setFrame(frame, display: true)
        drawingView.needsDisplay = true
        panel.orderFrontRegardless()
    }

    public func hide() {
        spanRects = []
        sentenceHighlightRects = []
        drawingView.spanRects = []
        drawingView.sentenceHighlightRects = []
        panel.orderOut(nil)
    }

    /// The underlined word under `screenPoint`, with a little room around it. The tint behind the
    /// rest of the sentence is no trigger: the pointer is there whenever somebody edits the
    /// sentence, and the card is for pointing at a mistake.
    public func wordRect(at screenPoint: NSPoint) -> CGRect? {
        guard isVisible else { return nil }
        return spanRects.first { $0.insetBy(dx: -7, dy: -7).contains(screenPoint) }
    }

    /// Groups spans on the same horizontal text line into continuous highlight rects.
    private static func mergeLineRects(_ rects: [CGRect]) -> [CGRect] {
        var groups: [CGRect] = []
        for r in rects {
            if let idx = groups.firstIndex(where: { abs($0.midY - r.midY) < max(12, r.height * 0.8) }) {
                groups[idx] = groups[idx].union(r)
            } else {
                groups.append(r)
            }
        }
        return groups
    }
}
