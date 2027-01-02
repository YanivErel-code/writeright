import Foundation

/// Whether the letters that were typed are in the text yet, told from reading the text again and again.
///
/// An iPad app on the Mac (Messages is one) takes letters and Backspaces one after the other, each in some hundredths of a second, and
/// a shortcut at once. Return is a shortcut in the box of a message. Right behind the keys of a correction it sends the message
/// while they are still on their way: "on my way ho" went out, and the "me" of "home" stood in the empty box. So Return waits there until
/// the text is what it has to be.
///
/// Where it never comes to that (the system put its own word in meanwhile), the text that stands still is the text that is sent. But an
/// app that is busy with something else has not even begun: the text counts as standing still only once it has moved.
public struct LettersOnTheirWay {
    /// What is waited for at most: the app may be busy for a second, and then takes key after key, in 0.006 to 0.013 seconds each.
    public static func longestWait(keys: Int) -> TimeInterval { 1 + Double(keys) * 0.03 }
    /// The same while they do come in, one after the other. On a Mac that is very busy each has taken 0.1 seconds.
    public static func longestWaitWhileTheyComeIn(keys: Int) -> TimeInterval { 1 + Double(keys) * 0.12 }
    /// No fix in front of Return takes more keys than this where Return waits for them: about half a second.
    public static let mostKeysBeforeReturn = 40
    /// A text longer than this is compared by its end: only so much of it may have been read.
    private static let comparedAtMost = 60
    /// While an app stands still, the question for its text takes as long as that. So between two answers no more than this counts.
    private static let longestStep: TimeInterval = 0.02
    /// Behind WriteRight's own keys a text is taken for finished when nothing has come in for this long. They are 0.01 seconds apart as a
    /// rule. But a message that is cut is worse than one that waits, so a busy Mac gets many times that.
    private static let longestGap: TimeInterval = 0.3

    private let expected: String
    private let isWhole: Bool
    /// The text is taken for finished when nothing has come in for this long.
    private let standsStill: TimeInterval
    /// The same before the first letter has come in.
    private let standsStillAtFirst: TimeInterval
    private var latest: TimeInterval
    private let latestWhileTheyComeIn: TimeInterval

    private var last: String?
    private var lastAnswer: TimeInterval
    private var still: TimeInterval = 0
    private var hasMoved = false
    /// The text is the one that was typed but for its last letters: they are on their way, and the system has not put another word in.
    private var lacksItsEnd = false
    /// Set when the text is what it has to be.
    public private(set) var areIn = false

    /// For keys that were sent just now: they will come.
    /// - Parameters:
    ///   - text: in front of the caret, before they were sent.
    ///   - textBeforeCaret: as it has to be.
    ///   - keys: how many there are.
    public init(from text: String, until textBeforeCaret: String, keys: Int, at now: TimeInterval) {
        self.init(
            expected: String(textBeforeCaret.suffix(Self.comparedAtMost)), isWhole: textBeforeCaret.count <= Self.comparedAtMost,
            standsStill: Self.longestGap, atFirst: .infinity, keys: keys, sent: now, now: now
        )
        last = text
    }

    /// The same for a change somewhere in the text: all of it is compared.
    public init(from text: String, untilAllOfItIs whole: String, keys: Int, at now: TimeInterval) {
        self.init(expected: whole, isWhole: true, standsStill: Self.longestGap, atFirst: .infinity, keys: keys, sent: now, now: now)
        last = text
    }

    /// For a text that should have arrived. Where it has not, the system may have put another word in, and nothing more will come.
    /// - Parameters:
    ///   - typed: what was typed last. What stands in front of it in the field is not known.
    ///   - own: the last keys of WriteRight's own, and when they were sent. They may still be on their way, and then the text ends as it
    ///     has to before the first of them has come in: "wrok tomorrow" ends like "work tomorrow". So more of it is compared.
    public init(untilItEndsWith typed: String, behind own: (count: Int, at: TimeInterval)?, at now: TimeInterval) {
        let own = own.flatMap { now - $0.at < Self.longestWait(keys: $0.count) ? $0 : nil }
        self.init(
            expected: String(typed.suffix(max(12, 8 + (own?.count ?? 0)))), isWhole: false, standsStill: own == nil ? 0.06 : Self.longestGap,
            atFirst: own == nil ? 0.06 : Self.longestGap, keys: own?.count ?? 0, sent: own?.at ?? now, now: now
        )
    }

    private init(
        expected: String, isWhole: Bool, standsStill: TimeInterval, atFirst: TimeInterval, keys: Int, sent: TimeInterval, now: TimeInterval
    ) {
        self.expected = Self.plain(expected)
        self.isWhole = isWhole
        self.standsStill = standsStill
        standsStillAtFirst = atFirst
        latest = max(now + 0.5, sent + Self.longestWait(keys: keys))
        latestWhileTheyComeIn = sent + Self.longestWaitWhileTheyComeIn(keys: max(keys, 12))
        lastAnswer = now
    }

    /// - Parameter text: nil when the app does not say. It may be busy.
    /// - Returns: true when nothing has to be waited for any more.
    public mutating func haveArrived(_ text: String?, at now: TimeInterval) -> Bool {
        let passed = min(now - lastAnswer, Self.longestStep)
        lastAnswer = now
        if let text {
            let plain = Self.plain(text)
            areIn = isWhole ? plain == expected : plain.hasSuffix(expected)
            if areIn { return true }
            if last == nil || last == text {
                still += passed
            } else {
                hasMoved = true
                still = 0
                latest = min(max(latest, now + Self.longestGap), latestWhileTheyComeIn)
            }
            last = text
            lacksItsEnd = (1..<max(1, expected.count)).contains {
                let rest = expected.dropLast($0)
                return plain == rest || (rest.count >= 4 && plain.hasSuffix(rest))
            }
        }
        let enough = max(hasMoved ? standsStill : standsStillAtFirst, lacksItsEnd ? Self.longestGap : 0)
        return still >= enough || now >= latest
    }

    /// The system gives a word its capital and bends an apostrophe by itself.
    private static func plain(_ text: String) -> String {
        text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
    }
}
