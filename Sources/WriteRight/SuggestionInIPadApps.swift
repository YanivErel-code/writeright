import AppKit
import WriteRightCore

/// The text box of an app that was made for the iPad (Mac Catalyst), for a suggestion: the message in Messages is written in one.
///
/// No other program can hand such a box a text for a part of its own: its selected text cannot be set, and to `AXReplaceRangeWithText`
/// it says yes and does nothing. Its whole value can be set, but then a mention, a link and a word in bold are plain letters, a
/// picture is gone, and the app is not told that its text has changed. So each place that differs is selected and typed over
/// (`TextChange.type`).
@MainActor
struct SuggestionInIPadApps: BoxToTypeIn {
    let element: AXUIElement
    /// Whose box it is.
    let app: pid_t
    /// Lets the keys of the person wait on. False when they do not wait any more.
    let holdOn: () -> Bool
    /// Sends the keys of a text, or a Backspace for none; false when that is not possible.
    let send: (String) -> Bool

    var now: TimeInterval { ReturnInIPadApps.now }
    var text: String? { AccessibilityContext.typedText(in: element) }
    var isInFront: Bool { NSWorkspace.shared.frontmostApplication?.processIdentifier == app }
    func select(_ part: NSRange) -> Bool { AccessibilityContext.select(part, in: element) }
    func type(_ text: String) -> Bool { holdOn() && send(text) }

    func pause() async {
        _ = holdOn()
        await ReturnInIPadApps.pause()
    }
}
