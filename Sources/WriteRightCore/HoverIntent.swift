import Foundation

/// Decides when the suggestion card opens.
///
/// It must not open because the pointer happens to lie where a suggestion appears, which is the
/// normal state of things after clicking into a text box and typing. It opens when the person
/// points at a flagged word or at the badge: the pointer has really moved since the suggestion
/// appeared, it has stayed on the word or the badge for a moment, and no key was pressed just now.
///
/// Time comes in from the caller, so the rule can be tested without waiting.
public struct HoverIntent: Equatable, Sendable {
    /// How long the pointer has to stay on the word or the badge.
    public var dwell: TimeInterval = 0.2
    /// For how long after a key press the card stays shut.
    public var quietAfterKey: TimeInterval = 0.6
    /// How far the pointer has to travel before it counts as moved. A hand resting on a mouse or
    /// trackpad shifts it by a point or two.
    public var travel: CGFloat = 4

    public enum Decision: Equatable, Sendable {
        /// Nothing to do.
        case idle
        /// The pointer is on a word or the badge. Ask again at this time, if it is still there.
        case wait(until: TimeInterval)
        /// Open the card for this word or badge.
        case open(CGRect)
    }

    private var restPoint: CGPoint?
    private var hasMoved = true
    private var target: CGRect?
    private var enteredAt: TimeInterval?
    private var lastKeyAt: TimeInterval?

    public init() {}

    /// A suggestion appeared, or its card was closed with a key. From where the pointer lies now
    /// it has to move before anything opens.
    public mutating func pointerRests(at point: CGPoint) {
        restPoint = point
        hasMoved = false
        target = nil
        enteredAt = nil
    }

    public mutating func keyPressed(at now: TimeInterval) {
        lastKeyAt = now
    }

    /// The pointer moved. `target` is the flagged word or the badge under it, nil when it is on
    /// neither.
    public mutating func pointerMoved(to point: CGPoint, over target: CGRect?, at now: TimeInterval) -> Decision {
        if !hasMoved {
            if let restPoint {
                let dx = point.x - restPoint.x
                let dy = point.y - restPoint.y
                guard (dx * dx + dy * dy).squareRoot() >= travel else { return .idle }
            }
            hasMoved = true
        }
        return decide(over: target, at: now)
    }

    /// The time given with `.wait` has come. `target` is what the pointer is on now.
    public mutating func waitEnded(over target: CGRect?, at now: TimeInterval) -> Decision {
        guard hasMoved else { return .idle }
        return decide(over: target, at: now)
    }

    private mutating func decide(over newTarget: CGRect?, at now: TimeInterval) -> Decision {
        guard let newTarget else {
            target = nil
            enteredAt = nil
            return .idle
        }
        if target != newTarget || enteredAt == nil {
            target = newTarget
            enteredAt = now
        }
        var due = (enteredAt ?? now) + dwell
        if let lastKeyAt {
            due = max(due, lastKeyAt + quietAfterKey)
        }
        return now >= due ? .open(newTarget) : .wait(until: due)
    }
}

/// While somebody types, the underlines and the badge step aside, so that nothing lies over the
/// text that is being written; they come back when the next check has answered. In between,
/// Option-Tab is still WriteRight's key: it is held, and the suggestion that the check brings
/// back is applied. This says for how long that answer is waited for.
///
/// The time is measured from the last key. In the first version it ran for 1.5 s from the first
/// key that hid the signs, and after that Option-Tab went to the app in front as an ordinary
/// key: typed on for two seconds, it put a tab into the text instead of applying anything.
public struct TypingGap: Equatable, Sendable {
    /// How long after the last key the answer of the next check is waited for. It is shown less than
    /// half a second after the last key as a rule (`CheckPace`), and well under a second later when
    /// the text is long.
    public var limit: TimeInterval = 4
    private var lastStepAt: TimeInterval?

    public init() {}

    /// The signs were taken off the screen, or a further key was typed while they were off.
    public mutating func signsSteppedAside(at now: TimeInterval) {
        lastStepAt = now
    }

    /// The signs are back, or the suggestion is gone.
    public mutating func close() {
        lastStepAt = nil
    }

    public func isOpen(at now: TimeInterval) -> Bool {
        guard let lastStepAt else { return false }
        return now >= lastStepAt && now - lastStepAt <= limit
    }
}

/// Tells what a key press does to the text.
public enum TypedKey {
    public enum Effect: Equatable, Sendable {
        /// Puts a character into the text or takes one out.
        case changesText
        /// Leaves the text as it is and moves it under whatever lies on it: Page Up, Page Down,
        /// Home, End.
        case scrollsText
        case leavesText
    }

    /// Home, Page Up, End, Page Down: they scroll the text without a turn of the wheel.
    static let scrolling: Set<Int64> = [115, 116, 119, 121]
    /// The four arrows.
    static let arrows: Set<Int64> = [123, 124, 125, 126]
    /// F1 to F20, Help and the Fn key.
    static let functionKeys: Set<Int64> = [
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90, 114, 63,
    ]

    /// `.changesText` for a key press that puts a character into the text or takes one out: a
    /// letter, a digit, a space, punctuation, Return, Delete, Forward Delete, a key of an input
    /// method.
    ///
    /// `.leavesText` for the keys that leave the text as it is, and for the ones WriteRight acts
    /// on itself: Escape, the arrows, function keys, Tab (Option-Tab applies the suggestion),
    /// Option-Shift-Space (the check on demand), and everything with Command or Control.
    public static func effect(keyCode: Int64, command: Bool, control: Bool, option: Bool, shift: Bool) -> Effect {
        if command || control { return .leavesText }
        if keyCode == 53 || keyCode == 48 { return .leavesText }
        if keyCode == 49, option, shift { return .leavesText }
        if scrolling.contains(keyCode) { return .scrollsText }
        if arrows.contains(keyCode) || functionKeys.contains(keyCode) { return .leavesText }
        return .changesText
    }

    public static func changesText(keyCode: Int64, command: Bool, control: Bool, option: Bool, shift: Bool) -> Bool {
        effect(keyCode: keyCode, command: command, control: control, option: option, shift: shift) == .changesText
    }
}
