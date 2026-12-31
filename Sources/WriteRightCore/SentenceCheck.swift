import Foundation

/// When a sentence goes to the model, and when its answer may be seen. Both are counted from the
/// last thing the person did, in seconds.
///
/// The two are apart because they have different reasons. What is asked can be asked early: nobody
/// sees it, and when the person pauses the answer is there already. What is shown has to wait: signs
/// that come up between two words of somebody who types on, and go with the next key, only disturb.
/// So a check no longer costs its waiting time and the time of the model one after the other, but
/// the longer of the two.
///
/// The times after a key come from a made-up writer who never stops to think, at 40, 70 and 100 words a
/// minute (`CheckPaceTests`, which prints what they cost). At 70, signs come up between two words in
/// 2.9 of 100 words of a text full of mistakes, and in the middle of a word in 1.5. That is what keeps
/// them from coming sooner after a space: the next word begins 163 ms after it as a rule, and now and
/// then more than twice as late.
///
/// Real people do stop. In recordings of 754 people who copied sentences at 63 to 77 words a minute, 7.9
/// of 100 words began more than 380 ms after the space before them, and there were 13.9 gaps of more than
/// 400 ms inside 100 words. With the 410 ms it took before, those were 6.5 and 13.2. In how many of these
/// pauses a sign is welcome and in how many it disturbs, the recordings do not say. So after a space
/// the signs come hardly sooner than they did (about 30 ms for a short sentence). They come clearly
/// sooner after a full stop, in long lines and on a slow Mac.
///
/// A question is sent 170 ms before its answer is needed. That leaves room for a Mac three times as slow
/// as an M4 Max, and somebody who types on has pressed the next key before two of three questions go out.
public struct CheckPace: Equatable, Sendable {
    /// When the field is read and its sentence is sent to the model, if that is not known already.
    public let ask: TimeInterval
    /// When the answer may be shown. The field is read again for it.
    public let show: TimeInterval

    public init(ask: TimeInterval, show: TimeInterval) {
        self.ask = min(ask, show)
        self.show = show
    }

    /// Space, or a comma: another word usually follows.
    public static let afterWord = CheckPace(ask: 0.21, show: 0.38)
    /// A full stop, a question mark, an exclamation mark. The sentence is finished, and somebody
    /// who goes on presses Space at once.
    public static let afterClosingMark = CheckPace(ask: 0.10, show: 0.27)
    /// A letter, or Backspace. The word is not finished as a rule, so the question waits longer: it
    /// would be asked in vain about every third word.
    public static let insideWord = CheckPace(ask: 0.30, show: 0.40)
    /// A click into a field.
    public static let afterClick = CheckPace(ask: 0.12, show: 0.24)
    /// Another app came to the front.
    public static let afterAppSwitch = CheckPace(ask: 0.16, show: 0.32)
    /// Text was put in or taken out at once: a paste, an undo.
    public static let afterPaste = CheckPace(ask: 0.18, show: 0.35)
    /// The cursor or the window moved and the sentence is most likely the one that was checked
    /// before: there is nothing to ask ahead.
    public static let afterMove = CheckPace(ask: 0.35, show: 0.35)

    /// The pace after a character was typed.
    public static func after(typed: String) -> CheckPace {
        switch typed {
        case ".", "?", "!": return .afterClosingMark
        case " ", ",", ";", ":": return .afterWord
        default: return .insideWord
        }
    }

    /// The same for a field that takes long to read: that is put off until it is nearly time to show
    /// something. Few people who type on are still between two keys then. With 80 ms, keys wait less in
    /// all than with the one look after 350 ms there was before (`CheckPaceTests`), and signs come about
    /// as soon as they did, or sooner. With 100 ms the keys of quick writers would wait longer.
    var lookingLate: CheckPace {
        CheckPace(ask: max(ask, show - 0.08), show: show)
    }

    /// The same, for keys of WriteRight's own that are still being typed for this long.
    public func later(by seconds: TimeInterval) -> CheckPace {
        CheckPace(ask: ask + seconds, show: show + seconds)
    }
}

/// Checks the sentence somebody is typing: asks ahead, shows when they pause.
///
/// There is at most one check, and it has at most one request running. Whatever the person does next
/// gives it up (`giveUp`, `begin`): nothing of it is shown any more, and its request is cancelled.
/// Before anything is shown the field is read again, and an answer counts only for the text that
/// stands there now.
///
/// What is read, asked and shown is handed in, and so is the clock: the order can be tested without
/// a model, another app or waiting.
@MainActor
public final class SentenceCheck {
    /// What a look at the field found.
    public enum Look<Reading> {
        case sentence(String, Reading)
        /// There is a field, and too little in it to check: signs of an earlier check go.
        case tooShort
        /// Not to be read, not to be checked, or not to be shown anything for.
        case leaveAlone
    }

    public struct Clock {
        public var now: @MainActor () -> TimeInterval
        /// Returns at this time, or as soon as the task is cancelled.
        public var sleep: @MainActor (_ until: TimeInterval) async -> Void

        public init(
            now: @escaping @MainActor () -> TimeInterval,
            sleep: @escaping @MainActor (_ until: TimeInterval) async -> Void
        ) {
            self.now = now
            self.sleep = sleep
        }

        /// Without a tolerance macOS takes a tenth of the time as one: 350 ms became 362 in the
        /// middle, and 373 now and then.
        public static let system = Clock(
            now: { ProcessInfo.processInfo.systemUptime },
            sleep: { until in
                let left = until - ProcessInfo.processInfo.systemUptime
                guard left > 0 else { return }
                try? await Task.sleep(for: .seconds(left), tolerance: .milliseconds(5))
            }
        )
    }

    /// How often a text is asked about that has changed by itself in the meantime (dictation, an app
    /// that is still putting a paste in). After that the next key or click starts a new check.
    static let mostRounds = 4

    /// The field is read on the thread that also handles the keys: a key that is pressed meanwhile waits.
    /// Looking ahead means to read it between two keys of somebody who types on, about four times as
    /// often as without. That is nothing as long as it takes no longer than this. In an app that is
    /// slower to hand its text over, the look comes later (`CheckPace.lookingLate`).
    nonisolated static let longestLookAhead: TimeInterval = 0.01

    private let clock: Clock
    private var task: Task<Void, Never>?
    /// How long the last look ahead took, in whatever field. In another one the first look finds out.
    private var lookAheadTook: TimeInterval = 0

    public init(clock: Clock = .system) {
        self.clock = clock
    }

    /// Nothing of the check that is under way is shown any more, and its request is cancelled.
    public func giveUp() {
        task?.cancel()
    }

    /// Starts a check in place of the one under way.
    /// - Parameters:
    ///   - read: looks at the field. Called once when it is time to ask, unless that is also the time
    ///     to show, and again, with `toShow`, right before anything is shown.
    ///   - ask: the suggestion for a sentence, or nil when there is none. When it throws ahead of time,
    ///     the sentence is asked about once more when it is time to show.
    ///   - show: shows the suggestion for what was read just now.
    ///   - showNothing: there is nothing to suggest.
    public func begin<Reading, Offer>(
        _ pace: CheckPace,
        read: @escaping @MainActor (_ toShow: Bool) -> Look<Reading>,
        ask: @escaping @MainActor (String) async throws -> Offer?,
        show: @escaping @MainActor (Offer, Reading) -> Void,
        showNothing: @escaping @MainActor () -> Void
    ) {
        let earlier = task
        earlier?.cancel()
        let start = clock.now()
        let pace = lookAheadTook > Self.longestLookAhead ? pace.lookingLate : pace
        let timedRead: @MainActor (Bool) -> Look<Reading> = { [weak self, clock] toShow in
            let began = clock.now()
            // To show something, more is read: that says nothing about a look ahead.
            defer { if !toShow { self?.lookAheadTook = clock.now() - began } }
            return read(toShow)
        }
        task = Task { @MainActor [clock] in
            await Self.run(pace, from: start, clock: clock, after: earlier, read: timedRead, ask: ask, show: show, showNothing: showNothing)
            // Also when this one was given up before it asked: the next one waits for this one only.
            await earlier?.value
        }
    }

    private static func run<Reading, Offer>(
        _ pace: CheckPace,
        from start: TimeInterval,
        clock: Clock,
        after earlier: Task<Void, Never>?,
        read: @MainActor (_ toShow: Bool) -> Look<Reading>,
        ask: @MainActor (String) async throws -> Offer?,
        show: @MainActor (Offer, Reading) -> Void,
        showNothing: @MainActor () -> Void
    ) async {
        var answer: (sentence: String, offer: Offer?)?

        if pace.ask < pace.show {
            await clock.sleep(start + pace.ask)
            guard !Task.isCancelled else { return }
            if case .sentence(let sentence, _) = read(false) {
                // Its request was cancelled and ends at once; two never run side by side.
                await earlier?.value
                guard !Task.isCancelled else { return }
                if case .success(let offer) = await Self.result(of: { try await ask(sentence) }) {
                    answer = (sentence, offer)
                }
            }
        }

        await clock.sleep(start + pace.show)
        for _ in 0..<Self.mostRounds {
            guard !Task.isCancelled else { return }
            switch read(true) {
            case .leaveAlone:
                return
            case .tooShort:
                showNothing()
                return
            case .sentence(let sentence, let reading):
                if let answer, answer.sentence == sentence {
                    if let offer = answer.offer {
                        show(offer, reading)
                    } else {
                        showNothing()
                    }
                    return
                }
                await earlier?.value
                guard !Task.isCancelled else { return }
                // Silent when it fails: nobody asked for this check.
                guard case .success(let offer) = await Self.result(of: { try await ask(sentence) }) else { return }
                answer = (sentence, offer)
            }
        }
    }

    private static func result<Offer>(of ask: @MainActor () async throws -> Offer?) async -> Result<Offer?, Error> {
        do {
            return .success(try await ask())
        } catch {
            return .failure(error)
        }
    }
}
