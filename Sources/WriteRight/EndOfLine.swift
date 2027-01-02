import AppKit
import ApplicationServices
import WriteRightCore

extension AccessibilityContext {
    /// True when the text goes on behind the caret on the same line: a sentence that is being mended in the middle. What is missing
    /// there is no mistake. False also where the text field does not say, and for the grey words the system proposes there.
    static func lineGoesOnBehindTheCaret() -> Bool {
        guard let element = copyFocusedElement(for: NSWorkspace.shared.frontmostApplication) else { return false }
        var value: CFTypeRef?
        var caret = CFRange(location: 0, length: 0)
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &value) == .success,
              let range = axValue(value), AXValueGetValue(range, .cfRange, &caret), caret.location >= 0
        else { return false }
        let end = caret.location + caret.length
        var count: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXNumberOfCharactersAttribute as CFString, &count)
        let proposed = lettersProposed(behind: end, in: element, holding: (count as? NSNumber)?.intValue ?? end)
        var next = CFRange(location: end + proposed, length: 1), text: CFTypeRef?
        guard let wanted = AXValueCreate(.cfRange, &next),
              AXUIElementCopyParameterizedAttributeValue(element, kAXStringForRangeParameterizedAttribute as CFString, wanted, &text) == .success,
              let character = (text as? String)?.first
        else { return false }
        return !character.isNewline && character != "\u{FFFC}"
    }
}
