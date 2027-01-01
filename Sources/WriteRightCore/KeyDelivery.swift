import Foundation

/// Keeps every key in the order it was pressed while a correction is typed into another app.
///
/// A correction is a row of keys of WriteRight's own: Backspaces, then the new letters. The person
/// goes on typing meanwhile, and one of their keys between two of WriteRight's is enough to spoil the
/// text: a Backspace then deletes the new letter instead of an old one ("tme making" became
/// "ttime aking"). So all keys, the person's and WriteRight's own, stand in this one queue, and only
/// its first one ever goes out:
///
/// - A key press that may end a word, take a correction back or accept a suggestion is a question.
///   It waits, and everything behind it waits, until it is answered. An answer can put keys in front
///   of it. It arrives after them, itself, not a copy typed in its place.
/// - Every other key goes on at once when nothing is in front of it.
/// - Nothing waits for long. A question that is not answered within `patience` is given up: the key
///   goes on as it was typed, and until the late answer has arrived no further question is asked.
/// - Where a program cannot take keys as fast as they can be sent, `pace` puts a pause between them.
/// - A key held down repeats by itself. A repeat that cannot go on at once is left out: the repeats
///   can come faster than the pauses let them go, and what piles up would go on arriving after the
///   key was let go (Backspace would delete on).
///
/// The type holds no clock, no thread and no system event, so that the order can be tested with a
/// script. `KeyTap` in the app gives it the real ones.
public struct KeyDelivery<Event, Key> {
    /// What an event is to the queue.
    public enum Kind: Equatable, Sendable {
        /// A key press that goes on whatever anybody thinks of it. It is only reported.
        case press
        /// A key press somebody has to decide about first.
        case question
        /// Return: a question as well, and no key follows it at once (`restBehindReturn`).
        case returnKey
        /// A key let go, or a modifier key. It keeps its place in the row.
        case other
    }

    /// One key of WriteRight's own.
    public struct Own {
        public let key: Key
        /// Nothing follows this key sooner than this many seconds after it.
        public let pauseAfter: TimeInterval

        public init(_ key: Key, pauseAfter: TimeInterval = 0) {
            self.key = key
            self.pauseAfter = pauseAfter
        }
    }

    /// What becomes of a key press that was a question.
    public enum Answer {
        case pass
        case swallow
        /// Swallow it, and let every key behind it wait until `release()`, for this many seconds at most.
        case swallowAndHold(TimeInterval)
        /// Send these keys, then the key press itself if `thenEvent`.
        /// - Parameter pace: the pause between two key presses, also of the person, until the queue
        ///   has been empty for that long.
        case replace([Own], pace: TimeInterval, thenEvent: Bool)
    }

    /// Something to do now, in this order.
    public enum Step {
        /// Send a key of WriteRight's own.
        case send(Key)
        /// Let the event go on.
        case pass(Event)
        /// Report a key press that goes on.
        case report(Event)
        /// Have somebody decide, and call `answer(_:with:at:)` with this number.
        case ask(Event, Int)
    }

    private enum Item {
        case own(Own)
        case event(Event, Kind)
        case asked(Event, number: Int, giveUpAt: TimeInterval, rest: TimeInterval)
        /// Decided: goes on as it is. Nothing follows it sooner than `rest`.
        case settled(Event, rest: TimeInterval)
    }

    public let patience: TimeInterval

    /// What is pressed while Return waits would go out in the same moment as Return. A program in a terminal reads the two as one
    /// piece then, takes them for a pasted text and sends nothing.
    private var restBehindReturn: TimeInterval { CorrectionKeys.terminalPace }

    private var items: [Item] = []
    private var notBefore: TimeInterval = 0
    private var pace: TimeInterval = 0
    private var lastPressAt: TimeInterval = -1000
    private var holdUntil: TimeInterval?
    private var lastNumber = 0
    /// The question that was given up. Whoever should answer is busy: ask nothing more until then.
    private var givenUp: Int?

    public init(patience: TimeInterval) {
        self.patience = patience
    }

    /// True when an event that comes now goes straight on.
    public func isIdle(at now: TimeInterval) -> Bool {
        items.isEmpty && now >= notBefore && !isHolding(at: now)
    }

    private func isHolding(at now: TimeInterval) -> Bool {
        holdUntil.map { now < $0 } ?? false
    }

    // MARK: What happens

    /// An event has arrived.
    /// - Parameter isRepeat: it comes from a key held down, not from a press.
    public mutating func arrive(_ event: Event, _ kind: Kind, isRepeat: Bool = false, at now: TimeInterval) -> [Step] {
        if isIdle(at: now) {
            pace = 0
        } else if isRepeat {
            return []
        }
        items.append(.event(event, kind))
        return steps(at: now)
    }

    /// The answer to a question. False when it is not wanted any more: the key has gone on as typed.
    public mutating func answer(_ number: Int, with answer: Answer, at now: TimeInterval) -> Bool {
        if givenUp == number { givenUp = nil }
        guard let place = items.firstIndex(where: {
            if case .asked(_, number, _, _) = $0 { return true } else { return false }
        }), case .asked(let event, _, _, let rest) = items[place] else { return false }

        switch answer {
        case .pass:
            items[place] = .settled(event, rest: rest)
        case .swallow:
            items.remove(at: place)
        case .swallowAndHold(let limit):
            items.remove(at: place)
            holdUntil = now + limit
        case .replace(let keys, let pace, let thenEvent):
            items.replaceSubrange(place...place, with: keys.map { .own($0) } + (thenEvent ? [.settled(event, rest: rest)] : []))
            keepPace(pace, at: now)
        }
        return true
    }

    /// Lets every key nobody has been told of yet wait from now on, until `release()`, for `limit`
    /// seconds at most.
    public mutating func hold(for limit: TimeInterval, at now: TimeInterval) {
        holdUntil = now + limit
    }

    /// Puts keys in front of everything that is held. Only while keys are held; false when they are
    /// not (any more): something may have gone on that these keys do not reckon with.
    public mutating func insert(_ keys: [Own], pace: TimeInterval, at now: TimeInterval) -> Bool {
        guard isHolding(at: now) else { return false }
        // Behind what is settled already: whoever made up these keys knows of that.
        let place = items.firstIndex { if case .event = $0 { return true } else { return false } }
        items.insert(contentsOf: keys.map { .own($0) }, at: place ?? items.count)
        keepPace(pace, at: now)
        return true
    }

    public mutating func release() {
        holdUntil = nil
    }

    /// Forgets the keys of WriteRight's own that are still to be sent, never one of the person's.
    /// - Returns: the forgotten ones.
    public mutating func dropOwnKeys() -> [Key] {
        var dropped: [Key] = []
        items.removeAll {
            guard case .own(let own) = $0 else { return false }
            dropped.append(own.key)
            return true
        }
        return dropped
    }

    // MARK: What to do

    /// What is to be done now.
    public mutating func steps(at now: TimeInterval) -> [Step] {
        let holding = isHolding(at: now)
        if !holding { holdUntil = nil }
        var steps: [Step] = []
        while let first = items.first, now >= notBefore {
            switch first {
            case .event where holding:
                return steps
            case .own(let own):
                items.removeFirst()
                steps.append(.send(own.key))
                pressed(at: now, pause: own.pauseAfter)
            case .settled(let event, let rest):
                items.removeFirst()
                steps.append(.pass(event))
                pressed(at: now, pause: max(pace, rest))
            case .event(let event, .other):
                items.removeFirst()
                steps.append(.pass(event))
            case .event(let event, .press):
                items.removeFirst()
                steps += [.report(event), .pass(event)]
                pressed(at: now, pause: pace)
            case .event(let event, let kind): // a question
                if givenUp != nil {
                    items[0] = .event(event, .press)
                    continue
                }
                lastNumber += 1
                items[0] = .asked(event, number: lastNumber, giveUpAt: now + patience, rest: kind == .returnKey ? restBehindReturn : 0)
                steps.append(.ask(event, lastNumber))
                return steps
            case .asked(let event, let number, let giveUpAt, let rest):
                guard now >= giveUpAt else { return steps }
                givenUp = number
                items[0] = .settled(event, rest: rest)
            }
        }
        return steps
    }

    /// In how many seconds `steps(at:)` has something to do again if nothing happens before then;
    /// nil when nothing waits.
    public func secondsToNextStep(at now: TimeInterval) -> TimeInterval? {
        guard let first = items.first else { return nil }
        var next = max(now, notBefore)
        switch first {
        case .event: next = max(next, holdUntil ?? next)
        case .asked(_, _, let giveUpAt, _): next = max(next, giveUpAt)
        case .own, .settled: break
        }
        return next - now
    }

    /// Everything that waits, now and without pauses, in order; what is not answered yet goes on as
    /// typed. For the moments when waiting would do harm: a mouse click that is about to move the
    /// cursor, or the end of WriteRight.
    public mutating func flush(at now: TimeInterval) -> [Step] {
        holdUntil = nil
        notBefore = now
        pace = 0
        let waiting = items
        items = []
        return waiting.flatMap { item -> [Step] in
            switch item {
            case .own(let own): return [.send(own.key)]
            case .settled(let event, _), .asked(let event, _, _, _), .event(let event, .other): return [.pass(event)]
            case .event(let event, _): return [.report(event), .pass(event)]
            }
        }
    }

    private mutating func pressed(at now: TimeInterval, pause: TimeInterval) {
        lastPressAt = now
        notBefore = now + pause
    }

    private mutating func keepPace(_ pace: TimeInterval, at now: TimeInterval) {
        self.pace = pace
        // The first key keeps its distance from the last one that went out before it as well.
        notBefore = max(notBefore, lastPressAt + pace)
    }
}

// MARK: - The keys of a correction

/// One key press of a correction, in terms of a keyboard.
public struct CorrectionKey: Equatable, Sendable {
    public let keyCode: UInt16
    public let shift: Bool
    /// What the key types; nil for Backspace.
    public let text: String?

    public init(keyCode: UInt16, shift: Bool = false, text: String?) {
        self.keyCode = keyCode
        self.shift = shift
        self.text = text
    }

    public static let backspace = CorrectionKey(keyCode: 51, text: nil)
    public var isBackspace: Bool { self == .backspace }
}

public enum CorrectionKeys {
    /// The pause between two keys in a terminal. Programs in a terminal read bytes, and the text
    /// field of a common toolkit for such programs works each key out from the text it last drew: of
    /// two Backspaces that arrive between two drawings it counts one. Measured with that field, how
    /// many of 1,238 keys were read together with the one before: 118 with 15 ms between them (and
    /// 2 of 40 lines wrong), 19 with 18 ms, 5 with 20 ms, 2 with 25 ms.
    public static let terminalPace: TimeInterval = 0.020

    /// The pause between the last letter of a correction and the Return behind it, in a terminal. Programs there take a Return that
    /// comes right behind a letter for part of a pasted text and make a new line of it: some when both arrive in one piece, which
    /// happens while they draw, some when less than 30 ms lie between the two.
    public static let pauseBeforeReturn: TimeInterval = 0.060

    /// How long nothing follows each of `count` keys of a correction.
    public static func pauses(behind count: Int, inTerminal: Bool, beforeReturn: Bool) -> [TimeInterval] {
        guard inTerminal else { return Array(repeating: 0, count: count) }
        return (1...max(count, 1)).prefix(count).map { beforeReturn && $0 == count ? pauseBeforeReturn : terminalPace }
    }

    /// Keys somebody would press to turn `old`, right before the cursor, into `new`. What both begin
    /// with is left alone.
    public static func replacing(_ old: String, with new: String, layout: [Character: LayoutKey]) -> [CorrectionKey] {
        let (backspaces, suffix) = KeystrokeBuffer.minimalSuffixReplacement(from: old, to: new)
        return Array(repeating: .backspace, count: backspaces) + typing(suffix, layout: layout)
    }

    /// One key for every character, the one that types it in the person's layout, so that a program
    /// that looks at the key and not at its text gets the same letters. A character no single key
    /// types (an emoji, a letter made with a dead key) is sent as text alone, with key code 0.
    public static func typing(_ text: String, layout: [Character: LayoutKey]) -> [CorrectionKey] {
        text.map { character in
            let key = layout[character]
            return CorrectionKey(keyCode: key?.keyCode ?? 0, shift: key?.shift ?? false, text: String(character))
        }
    }
}
