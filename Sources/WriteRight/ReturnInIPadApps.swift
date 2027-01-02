import AppKit
import WriteRightCore

/// Return in an app that was made for the iPad (Mac Catalyst): it is a shortcut there, and overtakes the letters in front of it
/// (`LettersOnTheirWay`). The text before the caret is read until they are in it, every few milliseconds.
@MainActor
enum ReturnInIPadApps {
    static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    static func pause() async { try? await Task.sleep(for: .milliseconds(4)) }
    private static var textBeforeCaret: String? { AccessibilityContext.caretContext().textBeforeCaret }

    /// What is waited for before anything is decided about the last word. As a rule the letters have long arrived, and the text is read
    /// once. Not so right behind a correction at the last Space, or behind keys that waited for one.
    static func letters(typed: String, behind own: (count: Int, at: TimeInterval)?) -> LettersOnTheirWay? {
        guard !typed.isEmpty else { return nil }
        let asked = now
        // (no text field in front: Return is for a list or a button. An app that is busy takes longer to say nothing.)
        if textBeforeCaret == nil, now - asked < 0.2 { return nil }
        return LettersOnTheirWay(untilItEndsWith: typed, behind: own, at: now)
    }

    /// What has to stand before the caret when the keys of this correction have arrived.
    static func letters(after original: String, becomes replacement: String, keys: Int) -> LettersOnTheirWay? {
        guard let text = textBeforeCaret, text.hasSuffix(original) else { return nil }
        return LettersOnTheirWay(from: text, until: text.dropLast(original.count) + replacement, keys: keys, at: now)
    }

    /// - Parameter holdOn: lets Return, and the keys behind it, wait on.
    static func arrival(of letters: LettersOnTheirWay, holdOn: () -> Bool) async {
        var letters = letters
        while !letters.haveArrived(textBeforeCaret, at: now) {
            _ = holdOn()
            await pause()
        }
    }
}
