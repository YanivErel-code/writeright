import Foundation

/// macOS hides all typing from other apps while one app holds "secure keyboard entry": for a moment
/// around every password field, and for as long as Terminal's or iTerm's **Secure Keyboard Entry**
/// is switched on. No key reaches WriteRight then, so nothing is corrected and nothing is recorded
/// as held back either. This is what WriteRight says about it instead of staying silent.
public struct HiddenTypingNotice: Equatable, Sendable {
    /// The app that keeps secure keyboard entry on; empty when macOS does not name it.
    public let appName: String
    /// True when that app is a terminal, where it is a setting and not a passing password field.
    public let isTerminal: Bool

    public init(appName: String, isTerminal: Bool) {
        self.appName = appName
        self.isTerminal = isTerminal
    }

    /// A password field keeps secure keyboard entry on for as long as it has the cursor. Only one
    /// that lasts longer than this is worth a word outside a terminal.
    public static let patienceSeconds: TimeInterval = 20

    /// - Parameters:
    ///   - secureInputOn: what macOS reports right now.
    ///   - holderBundleId / holderName: the app that switched it on, when macOS names it.
    ///   - secondsOn: for how long it has been on without a break.
    public static func make(
        secureInputOn: Bool,
        holderBundleId: String?,
        holderName: String?,
        secondsOn: TimeInterval
    ) -> HiddenTypingNotice? {
        guard secureInputOn else { return nil }
        let name = (holderName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if let holderBundleId, KeystrokeBuffer.terminalBundleIDs.contains(holderBundleId) {
            return HiddenTypingNotice(appName: name.isEmpty ? "The terminal" : name, isTerminal: true)
        }
        guard secondsOn >= patienceSeconds else { return nil }
        return HiddenTypingNotice(appName: name, isTerminal: false)
    }

    /// The headline of WriteRight's window.
    public var title: String {
        if isTerminal { return "\(appName) Is Hiding What You Type" }
        return "Typing Is Hidden by macOS"
    }

    public var detail: String {
        if isTerminal {
            return "Secure Keyboard Entry is switched on in \(appName) (menu \(appName) → Secure Keyboard Entry). "
                + "While it is on, macOS shows your typing there to no other app, so WriteRight cannot check it."
        }
        let who = appName.isEmpty ? "An app" : appName
        return "\(who) is keeping secure keyboard entry on, as a password field does. Until it lets go, macOS "
            + "shows your typing to no other app, and WriteRight cannot check it anywhere."
    }

    /// One line for the menu-bar menu.
    public var menuLine: String {
        if isTerminal { return "\(appName) hides typing: Secure Keyboard Entry is on" }
        return appName.isEmpty ? "macOS is hiding all typing (secure keyboard entry)" : "\(appName) is hiding all typing (secure keyboard entry)"
    }
}

/// Follows secure keyboard entry from one look to the next: since when it is on, and what there is
/// to say about it.
public struct HiddenTypingWatch: Sendable {
    private var since: Date?
    public private(set) var notice: HiddenTypingNotice?

    public init() {}

    /// - Parameter holderIsPaused: WriteRight is paused in the app that holds it. What such an app
    ///   does with its keys is none of WriteRight's business.
    /// - Returns: true when a notice has just begun, which is worth one row in "Not Corrected".
    public mutating func update(
        secureInputOn: Bool,
        holderBundleId: String?,
        holderName: String?,
        holderIsPaused: Bool,
        now: Date = Date()
    ) -> Bool {
        guard secureInputOn else {
            since = nil
            notice = nil
            return false
        }
        let start = since ?? now
        since = start
        let next = holderIsPaused ? nil : HiddenTypingNotice.make(
            secureInputOn: true,
            holderBundleId: holderBundleId,
            holderName: holderName,
            secondsOn: now.timeIntervalSince(start)
        )
        let began = next != nil && notice == nil
        notice = next
        return began
    }
}
