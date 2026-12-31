import XCTest
@testable import WriteRightCore

/// Where the times of `CheckPace` come from: a made-up writer who types on at a steady speed, and what
/// each choice costs. The times between two keys are drawn from log-normal distributions. Their middle
/// and their spread follow published measurements of people copying sentences ("Observations on Typing
/// from 136 Million Keystrokes", 2018), taken from the quartiles so that pauses to think or to look
/// up do not count as typing.
///
/// So the numbers here are those of somebody who never pauses, and real people pass the time to show
/// more often: `CheckPace` says how often. Whether a sign in such a pause disturbs or is what it is
/// there for, no test can tell.
final class CheckPaceTests: XCTestCase {
    struct Writer {
        let wordsAMinute: Int
        /// Middle in milliseconds and spread (of the logarithm) of the time after a letter, after a
        /// space and after a closing mark.
        let letter: (Double, Double), space: (Double, Double), mark: (Double, Double)

        static let all = [
            Writer(wordsAMinute: 40, letter: (189, 0.42), space: (351, 0.61), mark: (200, 0.45)),
            Writer(wordsAMinute: 70, letter: (129, 0.42), space: (163, 0.43), mark: (136, 0.42)),
            Writer(wordsAMinute: 100, letter: (96, 0.43), space: (115, 0.38), mark: (97, 0.40)),
        ]
    }

    /// The same numbers at every run.
    struct Dice: RandomNumberGenerator {
        var state: UInt64 = 20_261_231
        mutating func next() -> UInt64 { // SplitMix64
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        mutating func seconds(_ time: (middle: Double, spread: Double)) -> TimeInterval {
            let u = Double.random(in: Double.ulpOfOne..<1, using: &self), v = Double.random(in: 0..<1, using: &self)
            return time.middle / 1000 * exp(time.spread * (-2 * log(u)).squareRoot() * cos(2 * .pi * v))
        }
    }

    struct Cost {
        var words = 0, seconds = 0.0
        /// Signs that come up between two words, and in the middle of one, and go with the next key.
        var flashesBetweenWords = 0, flashesInWords = 0
        var requests = 0
        var flashes: Double { 100 * Double(flashesBetweenWords) / Double(words) }
        var flashesInside: Double { 100 * Double(flashesInWords) / Double(words) }
        var requestsAMinute: Double { Double(requests) / (seconds / 60) }
    }

    /// Lets the writer write. Every sentence is taken to have a mistake, so that every time to show
    /// that is reached before the next key is a flash.
    /// - Parameter work: how long it takes from the question to the signs.
    static func cost(of writer: Writer, words: Int = 40_000, pace: (String) -> CheckPace, work: TimeInterval) -> Cost {
        var dice = Dice(), cost = Cost()
        func key(_ typed: String, _ time: (Double, Double)) {
            let gap = dice.seconds(time), pace = pace(typed)
            cost.seconds += gap
            if gap > pace.ask { cost.requests += 1 }
            if gap > max(pace.show, pace.ask + work) {
                if typed == "a" { cost.flashesInWords += 1 } else { cost.flashesBetweenWords += 1 }
            }
        }
        while cost.words < words {
            cost.words += 1
            for _ in 0..<Int.random(in: 1...7, using: &dice) { key("a", writer.letter) }
            let end = Int.random(in: 0..<100, using: &dice)
            if end < 8 { key(".", writer.mark) } else if end < 14 { key(",", writer.mark) }
            key(" ", writer.space)
        }
        return cost
    }

    /// What it was before: one wait of 350 ms after every key, and then the work.
    static let before: (String) -> CheckPace = { _ in CheckPace(ask: 0.35, show: 0.35) }

    /// The table the times were chosen from. The two bounds are the reason for `afterWord`.
    func testSignsHardlyEverComeUpBetweenTwoWords() {
        for writer in Writer.all {
            let then = Self.cost(of: writer, pace: Self.before, work: 0.06)
            let now = Self.cost(of: writer, pace: CheckPace.after(typed:), work: 0.06)
            for (name, cost) in [("350 ms, then the work", then), ("ask ahead", now)] {
                print("[pace] \(writer.wordsAMinute) words a minute, \(name.padding(toLength: 22, withPad: " ", startingAt: 0))"
                    + String(format: "flashes in 100 words: %4.1f between, %3.1f inside; requests a minute: %4.1f",
                             cost.flashes, cost.flashesInside, cost.requestsAMinute))
            }
            if writer.wordsAMinute == 70 {
                XCTAssertLessThan(now.flashes, 3)
                XCTAssertLessThan(now.requestsAMinute, 40)
            }
        }
        for show in stride(from: 0.25, through: 0.45, by: 0.05) {
            let costs = Writer.all.map { Self.cost(of: $0, pace: { _ in CheckPace(ask: 0.2, show: show) }, work: 0.06).flashes }
            print("[pace] shown after \(Int(show * 1000)) ms: flashes between words at 40, 70, 100 words a minute: "
                + costs.map { String(format: "%.1f", $0) }.joined(separator: ", "))
        }
        for ask in stride(from: 0.05, through: 0.35, by: 0.05) {
            let costs = Writer.all.map { Self.cost(of: $0, pace: { $0 == "a" ? .insideWord : CheckPace(ask: ask, show: 0.37) }, work: 0.06).requestsAMinute }
            print("[pace] asked after \(Int(ask * 1000)) ms: requests a minute at 40, 70, 100 words a minute: "
                + costs.map { String(format: "%.0f", $0) }.joined(separator: ", "))
        }
    }

    /// Fails without: a question that goes out ahead, with room for a Mac that takes three times as long.
    func testTheAnswerIsThereWhenItIsTime() {
        for pace in [CheckPace.afterWord, .afterClosingMark, .afterPaste, .afterAppSwitch] {
            XCTAssertGreaterThanOrEqual(pace.show - pace.ask, 0.159)
        }
        for pace in [CheckPace.afterWord, .afterClosingMark, .insideWord, .afterClick, .afterPaste, .afterAppSwitch, .afterMove] {
            // Never later than it was: 350 ms after a key, 240 after a click, 320 in another app, and the work.
            XCTAssertLessThanOrEqual(pace.show, 0.40)
            XCTAssertLessThanOrEqual(pace.ask, 0.35)
            XCTAssertLessThanOrEqual(pace.ask, pace.show)
            // And never at once: signs would come up between the two clicks that choose a word.
            XCTAssertGreaterThanOrEqual(pace.show, 0.2)
            // A field that is slow to read is read later, and what is there by then is shown as soon.
            XCTAssertEqual(pace.lookingLate.show, pace.show)
            XCTAssertGreaterThanOrEqual(pace.lookingLate.ask, pace.show - 0.0801)
            XCTAssertLessThanOrEqual(pace.lookingLate.ask, pace.show)
        }
        // Signs of a text that was scrolled are not placed before it rests.
        XCTAssertGreaterThan(CheckPace.afterMove.show, SignBoard.restAfterScroll)
    }

    /// How long keys wait in 100 words because the field is being read when they are pressed, in
    /// milliseconds. The text alone is asked for in about a third of the questions that it takes to
    /// know where everything is, too.
    /// - Parameter looks: when the field is read after a key, and for how long.
    static func keysWait(for writer: Writer, words: Int = 40_000, looks: (String) -> [(at: TimeInterval, takes: TimeInterval)]) -> Double {
        var dice = Dice(), waited = 0.0
        func key(_ typed: String, _ time: (Double, Double)) {
            let gap = dice.seconds(time)
            for look in looks(typed) where gap > look.at && gap < look.at + look.takes { waited += look.at + look.takes - gap }
        }
        for _ in 0..<words {
            for _ in 0..<Int.random(in: 1...7, using: &dice) { key("a", writer.letter) }
            if Int.random(in: 0..<100, using: &dice) < 14 { key(".", writer.mark) }
            key(" ", writer.space)
        }
        return waited * 1000 / Double(words) * 100
    }

    /// Keys are handled on the thread that reads the field. Looking ahead must not cost them more than
    /// the one look that was there before, 350 ms after every key.
    ///
    /// Fails without: `lookingLate`, and a bound for the time a look ahead may take.
    func testKeysDoNotWaitLongerThanWithoutLookingAhead() {
        for writer in Writer.all {
            for whole in [0.006, 0.03, 0.1, 0.25] {
                let ahead = 0.35 * whole
                func wait(_ pace: @escaping (String) -> CheckPace) -> Double {
                    Self.keysWait(for: writer) { typed in
                        let pace = pace(typed)
                        return [(pace.ask, ahead), (max(pace.show, pace.ask + ahead + 0.05), whole)]
                    }
                }
                let before = Self.keysWait(for: writer) { _ in [(0.35, whole)] }
                let early = wait(CheckPace.after(typed:)), late = wait { CheckPace.after(typed: $0).lookingLate }
                print("[pace] \(writer.wordsAMinute) words a minute, reading the field takes \(Int(whole * 1000)) ms: keys wait in 100 words, in ms: "
                    + String(format: "%.0f before, %.0f looking ahead, %.0f looking late", before, early, late))
                let now = ahead > SentenceCheck.longestLookAhead ? late : early
                // 25 ms in 100 words are a quarter of a millisecond in each.
                XCTAssertLessThan(now, max(before, 25))
            }
        }
    }

    func testWhichPaceAKeyHas() {
        XCTAssertEqual(CheckPace.after(typed: " "), .afterWord)
        XCTAssertEqual(CheckPace.after(typed: ","), .afterWord)
        XCTAssertEqual(CheckPace.after(typed: "."), .afterClosingMark)
        XCTAssertEqual(CheckPace.after(typed: "?"), .afterClosingMark)
        XCTAssertEqual(CheckPace.after(typed: "e"), .insideWord)
        let later = CheckPace.afterWord.later(by: 0.1)
        XCTAssertEqual(later.ask, CheckPace.afterWord.ask + 0.1, accuracy: 1e-9)
        XCTAssertEqual(later.show, CheckPace.afterWord.show + 0.1, accuracy: 1e-9)
        XCTAssertEqual(CheckPace(ask: 0.5, show: 0.3).ask, 0.3, "never asked after it is shown")
    }
}
