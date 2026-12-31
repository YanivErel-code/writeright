import Foundation

/// Why an instant fix was held back although there was something to fix.
public enum SkipReason: String, CaseIterable, Sendable {
    /// A terminal line that reads as a command.
    case commandLine
    /// A terminal line changed with arrow keys, a shortcut, a paste or Tab completion.
    case editedLine
    /// The terminal was not showing the words just typed.
    case notOnScreen
    /// A code editor, with fixes in code editors switched off.
    case codeEditor
    /// The text before the cursor could not be read back from the app.
    case fieldNotReadable
    /// Secure keyboard entry was on (a password field, or an app that keeps it on).
    case secureInput
    /// An input method was composing text (Japanese, Chinese, Korean and others).
    case inputMethod
    /// macOS had switched the key listener off; it was switched back on.
    case listenerRestarted
    /// The decision about a word took so long that the key that ended it had to go on.
    case tookTooLong

    public var title: String {
        switch self {
        case .commandLine: return "Looked like a command"
        case .editedLine: return "Line was edited or pasted into"
        case .notOnScreen: return "Typed words were not on screen"
        case .codeEditor: return "Code editor"
        case .fieldNotReadable: return "Text could not be read back"
        case .secureInput: return "Secure keyboard entry was on"
        case .inputMethod: return "Input method was active"
        case .listenerRestarted: return "Key listener was restarted"
        case .tookTooLong: return "The check took too long"
        }
    }

    public var explanation: String {
        switch self {
        case .commandLine:
            return "In a terminal, a line that starts with a command name or holds flags or paths is left alone until "
                + "it has a few ordinary words in it. A line with a pipe, &&, a semicolon or a redirection always is."
        case .editedLine:
            return "After an arrow key, a shortcut, a paste or Tab in a terminal, WriteRight no longer knows the whole "
                + "line. It waits for a few ordinary words, or for the next line."
        case .notOnScreen:
            return "A terminal hides what is typed at a password prompt, so nothing is changed unless the words typed "
                + "can be seen in the window."
        case .codeEditor:
            return "Instant fixes are off in code editors. Settings has a switch for it."
        case .fieldNotReadable:
            return "The app did not give back the text before the cursor, so WriteRight could not be sure what a fix "
                + "would replace."
        case .secureInput:
            return "While a password field is active, or an app keeps secure keyboard entry on, macOS hides all typing "
                + "from WriteRight. In Terminal and iTerm this is a setting: Secure Keyboard Entry, in the app's own menu."
        case .inputMethod:
            return "With an input method the keys pressed are not the text that is written, so nothing is corrected."
        case .listenerRestarted:
            return "macOS stopped sending key presses to WriteRight for a moment. Words typed in that time were not checked."
        case .tookTooLong:
            return "Your Mac was busy, and the check of a word was not ready after half a second. Typing does not wait "
                + "longer than that, so the word stays as you typed it."
        }
    }
}

/// One row of the "not corrected" list. It never holds anything that was typed.
public struct SkipRecord: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let reason: SkipReason
    public let appName: String
    public let firstSeen: Date
    public var lastSeen: Date
    public var count: Int
}

/// The most recent skips of this session, newest first. Kept in memory only.
public struct SkipLog: Equatable, Sendable {
    public static let capacity = 40
    /// A repeat of the newest row within this time is counted on that row instead of adding one.
    public static let mergeWindow: TimeInterval = 300

    public private(set) var records: [SkipRecord] = []

    public init() {}

    public mutating func note(_ reason: SkipReason, appName: String, at date: Date = Date()) {
        if var newest = records.first,
           newest.reason == reason,
           newest.appName == appName,
           date.timeIntervalSince(newest.lastSeen) <= Self.mergeWindow
        {
            newest.lastSeen = date
            newest.count += 1
            records[0] = newest
            return
        }
        records.insert(
            SkipRecord(id: UUID(), reason: reason, appName: appName, firstSeen: date, lastSeen: date, count: 1),
            at: 0
        )
        if records.count > Self.capacity {
            records.removeLast(records.count - Self.capacity)
        }
    }

    public mutating func clear() {
        records.removeAll()
    }
}
