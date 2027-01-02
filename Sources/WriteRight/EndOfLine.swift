import AppKit
import ApplicationServices
import WriteRightCore

extension AccessibilityContext {
    /// True when the text goes on behind the caret on the same line: a sentence that is being mended in the middle. What is missing
    /// there is no mistake. False also where the text field does not say.
    static func lineGoesOnBehindTheCaret() -> Bool {
        guard let element = copyFocusedElement(for: NSWorkspace.shared.frontmostApplication) else { return false }
        var value: CFTypeRef?
        var caret = CFRange(location: 0, length: 0)
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &value) == .success,
              let range = axValue(value), AXValueGetValue(range, .cfRange, &caret), caret.location >= 0
        else { return false }
        var next = CFRange(location: caret.location + caret.length, length: 1), text: CFTypeRef?
        guard let wanted = AXValueCreate(.cfRange, &next),
              AXUIElementCopyParameterizedAttributeValue(element, kAXStringForRangeParameterizedAttribute as CFString, wanted, &text) == .success,
              let character = (text as? String)?.first
        else { return false }
        return !character.isNewline && character != "\u{FFFC}"
    }
}
