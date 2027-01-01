import Foundation

/// How fast the person at the keyboard goes on after a word. Signs that come up between two words
/// disturb, so they wait until it is likely that the next word does not follow at once, and for
/// somebody who types fast that is sooner.
///
/// What is kept are the last sixty times from the space after a word to the next key: times, and nothing
/// about what was typed. They are in memory only and gone when WriteRight is quit.
public struct WritingRhythm: Equatable, Sendable {
    static let kept = 60
    /// With fewer times than this there is no rhythm yet, and `atFirst` is used.
    static let enough = 20
    static let atFirst: TimeInterval = 0.30
    /// Whatever the times say, the signs do not come sooner than this after a key, and not later.
    static let shortest: TimeInterval = 0.17
    static let longest: TimeInterval = 0.42
    /// Whoever takes longer has stopped to think, or left the desk.
    static let pause: TimeInterval = 2
    /// No hand is as fast as this: a program is typing, a text expander or a remote control. (Of 2.7 million times
    /// that people needed, 13 in 10,000 were shorter.)
    static let fastestHand: TimeInterval = 0.025
    /// The part of the times that lies below the quiet time. In the other 6 of 100 the signs come up and
    /// go again with the next key.
    static let share = 0.94

    /// The oldest first.
    private(set) var gaps: [TimeInterval] = []
    /// When the word was finished that nothing has followed yet.
    private var wordEnded: TimeInterval?
    private var lastWasSpace = false

    public init() {}

    /// A key that puts a character into the text or takes one out.
    public mutating func keyPressed(isSpace: Bool, at now: TimeInterval) {
        if let wordEnded, (Self.fastestHand...Self.pause).contains(now - wordEnded) {
            gaps.append(now - wordEnded)
            if gaps.count > Self.kept { gaps.removeFirst() }
        }
        // A second space finishes no word.
        wordEnded = isSpace && !lastWasSpace ? now : nil
        lastWasSpace = isSpace
    }

    /// Something else came after the word: a click, a shortcut, keys of WriteRight's own. The time to the
    /// next key says nothing then.
    public mutating func interrupted() {
        wordEnded = nil
    }

    /// When the key of an event was pressed: the event has it in nanoseconds since the Mac was started. An app that
    /// is busy, or waits for another one, is handed a key later than that, and a fast writer would look slow. An
    /// event without a time of its own, as a program may send it, counts from `now`.
    public static func time(ofEvent nanoseconds: UInt64, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> TimeInterval {
        let pressed = TimeInterval(nanoseconds) / 1_000_000_000
        return (now - 10...now).contains(pressed) ? pressed : now
    }

    /// How long nothing has to follow a word until it counts as a pause.
    public var quietTime: TimeInterval {
        guard gaps.count >= Self.enough else { return Self.atFirst }
        // Between the two times where the share is reached: of sixty times this is a little above the 57th.
        let sorted = gaps.sorted(), place = Self.share * Double(sorted.count + 1) - 1
        let below = Int(place), above = min(below + 1, sorted.count - 1)
        let time = sorted[below] + (sorted[above] - sorted[below]) * (place - Double(below))
        return min(max(time, Self.shortest), Self.longest)
    }
}
