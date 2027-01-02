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
/// How long the next word takes to follow differs from writer to writer, so after a word the signs wait
/// for this one's own quiet time (`WritingRhythm`). What that costs is counted in `CheckPaceTests`, with
/// a made-up writer who never stops to think, and with recordings of people who copied sentences:
///
///     words a minute           40        70       100
///     made-up: shown after    420 ms    329 ms    214 ms    signs in 100 words that go with the next key: 40, 7, 7
///     recorded: shown after   398 ms    376 ms    301 ms    the same: 46, 11, 7
///
/// Before, it was 380 ms for everybody, and whoever typed fast waited for nothing. Real people stop more
/// often than the made-up writer, so theirs is the longer time. In how many of these pauses a sign is
/// welcome and in how many it disturbs, the recordings do not say.
public struct CheckPace: Equatable, Sendable {
    /// When the field is read and its sentence is sent to the model, if that is not known already.
    public let ask: TimeInterval
    /// When the answer may be shown. The field is read again for it.
    public let show: TimeInterval
    /// The same where the field takes long to read, if that is later.
    private let showWhereReadingIsSlow: TimeInterval

    public init(ask: TimeInterval, show: TimeInterval) {
        self.init(ask: ask, show: show, showWhereReadingIsSlow: show)
    }

    private init(ask: TimeInterval, show: TimeInterval, showWhereReadingIsSlow: TimeInterval) {
        self.ask = min(ask, show)
        self.show = show
        self.showWhereReadingIsSlow = max(show, showWhereReadingIsSlow)
    }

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

    /// Whether a key that writes set this pace, and not a click or a move.
    public var isOfWriting: Bool { ![.afterClick, .afterAppSwitch, .afterPaste, .afterMove].contains(self) }

    /// The pace after a character was typed.
    /// - Parameter quietTime: how long nothing has to follow a word until it counts as a pause
    ///   (`WritingRhythm`).
    public static func after(typed: String, quietTime: TimeInterval) -> CheckPace {
        switch typed {
        // The sentence is finished, and somebody who goes on presses Space at once.
        case ".", "?", "!": return inAPause(after: max(WritingRhythm.shortest, 0.7 * quietTime), whereReadingIsSlow: 0.27)
        // Another word usually follows.
        case " ", ",", ";", ":": return inAPause(after: quietTime, whereReadingIsSlow: 0.38)
        default: return .insideWord
        }
    }

    /// The question goes out when a little more than half of the time has passed: 76 to 189 ms before the
    /// answer is needed. On an M4 Max the shortest of these is enough for about ten words, and from 300 ms
    /// on every sentence is answered in time (`CheckTimingLiveTests`). What takes longer is shown when it
    /// is there. Whoever types on has pressed the next key before most questions go out.
    private static func inAPause(after show: TimeInterval, whereReadingIsSlow slow: TimeInterval) -> CheckPace {
        CheckPace(ask: 0.55 * show, show: show, showWhereReadingIsSlow: slow)
    }

    /// The same for a field that takes long to read: that is put off until it is nearly time to show
    /// something. Few people who type on are still between two keys then. With 80 ms, keys wait less in
    /// all than with the one look after 350 ms there was before (`CheckPaceTests`), and signs come about
    /// as soon as they did, or sooner. With 100 ms the keys of quick writers would wait longer.
    ///
    /// And they would wait much longer if the signs came as soon as their rhythm allows: in 6 of 100 words
    /// the next key would come just when the field is being read. So the time here is never shorter than
    /// the one that was the same for everybody.
    var lookingLate: CheckPace {
        CheckPace(ask: max(ask, showWhereReadingIsSlow - 0.08), show: showWhereReadingIsSlow)
    }

    /// The same, for keys of WriteRight's own that are still being typed for this long.
    public func later(by seconds: TimeInterval) -> CheckPace {
        CheckPace(ask: ask + seconds, show: show + seconds, showWhereReadingIsSlow: showWhereReadingIsSlow + seconds)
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

    /// Notes what becomes of the next check, while the debug log is on.
    public var debug: DebugCheck?
    private let clock: Clock
    private var task: Task<Void, Never>?
    /// How long the last look ahead took, in whatever field. In another one the first look finds out.
    private var lookAheadTook: TimeInterval = 0
    /// The same for a look at the end of a word (`SentenceByItself`), since the last one of a check.
    private var lookAtAWordTook: TimeInterval = 0

    public init(clock: Clock = .system) {
        self.clock = clock
    }

    /// The app was slow to hand its text over the last time.
    public var readingIsSlow: Bool { max(lookAheadTook, lookAtAWordTook) > Self.longestLookAhead }

    /// Reads the field at the end of a word, and remembers how long that took. After a slow one the next look of a check finds out whether
    /// it still is.
    public func lookAtAWord<Found>(_ read: () -> Found) -> Found {
        let began = clock.now()
        defer { lookAtAWordTook = clock.now() - began }
        return read()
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
        let (debug, earlier) = (self.debug, task)
        self.debug = nil
        let (read, ask, show, showNothing) = DebugCheck.watching(debug, read, ask, show, showNothing)
        earlier?.cancel()
        let start = clock.now()
        let pace = readingIsSlow ? pace.lookingLate : pace
        let timedRead: @MainActor (Bool) -> Look<Reading> = { [weak self, clock] toShow in
            let began = clock.now()
            // To show something, more is read: that says nothing about a look ahead.
            defer {
                if !toShow {
                    self?.lookAheadTook = clock.now() - began
                    self?.lookAtAWordTook = 0
                }
            }
            return read(toShow)
        }
        task = Task { @MainActor [clock] in
            await DebugCheck.$current.withValue(debug) {
                await Self.run(pace, from: start, clock: clock, after: earlier, read: timedRead, ask: ask, show: show, showNothing: showNothing)
            }
            debug?.isOver(wasGivenUp: Task.isCancelled)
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
