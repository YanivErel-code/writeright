import AppKit
import SwiftUI
import WriteRightCore

/// Where the Playground's editor is on screen. The suggestion card stays out of it, as it stays
/// out of the text field of any other app.
@MainActor
final class PlaygroundEditorPlace {
    weak var scrollView: NSScrollView?

    var screenFrame: CGRect? {
        guard let scrollView, let window = scrollView.window else { return nil }
        return window.convertToScreen(scrollView.convert(scrollView.bounds, to: nil))
    }
}

/// The Playground's text view. It draws the same red underlines and sentence tint that WriteRight
/// draws over other apps, and reports when the pointer is over an underlined word, so that the
/// suggestion card can open for it.
final class HoverablePlaygroundTextView: NSTextView {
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

        // An underlined word is a trigger. The tint behind the rest of the sentence is not: the
        // pointer is there whenever somebody edits the sentence.
        var matchedRange: NSRange?
        for span in issueSpans {
            if NSLocationInRange(charIdx, span.rangeInSentence) {
                matchedRange = span.rangeInSentence
                break
            }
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

struct PlaygroundEditorView: NSViewRepresentable {
    @Binding var text: String
    var issueSpans: [IssueSpan]
    var flaggedSentenceRange: NSRange?
    var place: PlaygroundEditorPlace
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
        tv.setAccessibilityLabel("Playground text")
        tv.string = text
        tv.onHoverIssueRect = onHoverIssueRect
        tv.onApplyShortcut = onApplyShortcut

        scroll.documentView = tv
        context.coordinator.textView = tv
        place.scrollView = scroll
        return scroll
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        place.scrollView = scrollView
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
