import CoreGraphics

/// Whether something that calls itself a text field is one line ("To:", a search, an address, a user name) or holds a message.
///
/// In a line no first word gets a capital of its own, and the whole of it may be replaced at once. In a message it is the other way
/// round. Most apps call the box for a message a text area. Messages calls its box a text field.
public enum TextFieldShape {
    /// What its developers call such a box. As long as it holds one line or none, this is all that tells it from the "To:" above it:
    /// the two answer every question alike, and differ by five points in height.
    private static let messageBoxes: Set<String> = ["messageBodyField"]

    public static func isMessageBox(identifier: String?) -> Bool {
        identifier.map(messageBoxes.contains) ?? false
    }

    /// With a line break in it, or with a text that goes on in the next line, a text field is not one line, whatever it is called.
    /// - Parameters:
    ///   - first: where its first letter is on the screen, and `last` where its last one is. Nil when the app does not say.
    public static func standsOnSeveralLines(_ text: String, first: CGRect?, last: CGRect?) -> Bool {
        if text.contains(where: \.isNewline) { return true }
        guard let first, let last else { return false }
        return abs(first.midY - last.midY) > first.height * 0.7
    }
}
