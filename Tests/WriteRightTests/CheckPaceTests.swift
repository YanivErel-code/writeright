import XCTest
@testable import WriteRightCore

/// What the times of `CheckPace` cost: a made-up writer types on at a steady speed, and the times follow
/// his rhythm. The times between two keys are drawn from log-normal distributions. Their middle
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

    /// The keys of a text, one after the other: what was typed, and the time to the next key.
    typealias Keys = (_ key: (_ typed: String, _ gap: TimeInterval) -> Void) -> Void

    static func keys(of writer: Writer, words: Int = 12_000) -> Keys {
        { key in
            var dice = Dice()
            for _ in 0..<words {
                for _ in 0..<Int.random(in: 1...7, using: &dice) { key("a", dice.seconds(writer.letter)) }
                let end = Int.random(in: 0..<100, using: &dice)
                if end < 8 { key(".", dice.seconds(writer.mark)) } else if end < 14 { key(",", dice.seconds(writer.mark)) }
                key(" ", dice.seconds(writer.space))
            }
        }
    }

    struct Cost {
        var words = 0, seconds = 0.0
        /// The times after which signs come up behind a word, added up.
        var shown = 0.0
        /// Signs that come up between two words, and in the middle of one, and go with the next key.
        var flashesBetweenWords = 0, flashesInWords = 0
        var requests = 0
        var show: Double { 1000 * shown / Double(words) }
        var flashes: Double { 100 * Double(flashesBetweenWords) / Double(words) }
        var flashesInside: Double { 100 * Double(flashesInWords) / Double(words) }
        var requestsAMinute: Double { Double(requests) / (seconds / 60) }
        var line: String {
            String(format: "shown after %3.0f ms; flashes in 100 words: %4.1f between, %3.1f inside; requests a minute: %2.0f",
                   show, flashes, flashesInside, requestsAMinute)
        }
    }

    /// Lets somebody write. Every sentence is taken to have a mistake, so that every time to show that is
    /// reached before the next key is a flash. A pause is none: there the signs are welcome.
    /// - Parameters:
    ///   - pace: from the character and the writer's quiet time.
    ///   - work: how long it takes from the question to the signs.
    static func cost(of writers: [Keys], pace: (String, TimeInterval) -> CheckPace = CheckPace.after, work: TimeInterval = 0.06) -> Cost {
        var cost = Cost()
        for keys in writers {
            var rhythm = WritingRhythm(), quietTime = rhythm.quietTime, now = 0.0
            keys { typed, gap in
                rhythm.keyPressed(isSpace: typed == " ", at: now)
                if typed != "a" { quietTime = rhythm.quietTime } // after a letter it makes no difference
                now += gap
                cost.seconds += min(gap, WritingRhythm.pause)
                let pace = pace(typed, quietTime)
                if typed == " " {
                    cost.words += 1
                    cost.shown += max(pace.show, pace.ask + work)
                }
                if gap > pace.ask { cost.requests += 1 }
                if gap > max(pace.show, pace.ask + work), gap <= WritingRhythm.pause {
                    if typed == "a" { cost.flashesInWords += 1 } else { cost.flashesBetweenWords += 1 }
                }
            }
        }
        return cost
    }

    /// What it was in 1.3.6: one wait of 350 ms after every key, and then the work.
    static let before: (String, TimeInterval) -> CheckPace = { _, _ in CheckPace(ask: 0.35, show: 0.35) }
    /// The same time for everybody.
    static let fixed: (String, TimeInterval) -> CheckPace = { typed, _ in .after(typed: typed, quietTime: 0.38) }

    /// The signs come as soon as this writer's own rhythm allows, and flash up about as often for everybody.
    ///
    /// Fails without: a quiet time that follows the writer.
    func testTheSignsFollowTheWriter() {
        var shows: [Double] = []
        for writer in Writer.all {
            let keys = [Self.keys(of: writer)]
            let now = Self.cost(of: keys)
            for (name, cost) in [("350 ms, then the work", Self.cost(of: keys, pace: Self.before)), ("380 ms for everybody", Self.cost(of: keys, pace: Self.fixed)), ("the writer's own", now)] {
                print("[pace] \(writer.wordsAMinute) words a minute, \(name.padding(toLength: 22, withPad: " ", startingAt: 0))\(cost.line)")
            }
            shows.append(now.show)
            if writer.wordsAMinute >= 70 { XCTAssertEqual(now.flashes, 6, accuracy: 2) }
            XCTAssertLessThan(now.requestsAMinute, 75)
        }
        XCTAssertEqual(shows[0], 1000 * WritingRhythm.longest, accuracy: 2, "somebody who takes his time")
        XCTAssertLessThan(shows[1], 340)
        XCTAssertLessThan(shows[2], 230)
    }

    /// The same with recorded typing: `WRITERIGHT_TYPING_TIMES` names a file with a line for each person. It
    /// begins with the words a minute; then come the keys, each as a letter for what was typed (s a space, m a
    /// closing mark, c a comma, b Backspace, l anything else) and the milliseconds to the next key, and / between two sentences.
    func testRecordedTyping() throws {
        guard let path = ProcessInfo.processInfo.environment["WRITERIGHT_TYPING_TIMES"] else { throw XCTSkip("no recordings") }
        let typed: [Character: String] = ["s": " ", "m": ".", "c": ",", "b": "a", "l": "a"]
        let people = try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n").map { line -> (Double, Keys) in
            let fields = line.split(separator: " ")
            let keys = fields.dropFirst().map { ($0.first.flatMap { typed[$0] }, (Double($0.dropFirst()) ?? 0) / 1000) }
            return (Double(fields[0]) ?? 0, { key in for case (let typed?, let gap) in keys { key(typed, gap) } })
        }
        for speed in [35.0...45, 63...77, 90...115] {
            let keys = people.filter { speed.contains($0.0) }.map(\.1)
            for (name, cost) in [("350 ms, then the work", Self.cost(of: keys, pace: Self.before)), ("380 ms for everybody", Self.cost(of: keys, pace: Self.fixed)), ("the writer's own", Self.cost(of: keys))] {
                print("[pace] \(keys.count) people, \(speed) words a minute, \(name.padding(toLength: 22, withPad: " ", startingAt: 0))\(cost.line)")
            }
        }
    }

    /// Fails without: a question that goes out ahead, with time for the answer.
    func testTheAnswerIsThereWhenItIsTime() {
        for quietTime in [WritingRhythm.shortest, 0.23, WritingRhythm.atFirst, WritingRhythm.longest] {
            for pace in [CheckPace.after(typed: " ", quietTime: quietTime), .after(typed: ".", quietTime: quietTime)] {
                XCTAssertGreaterThan(pace.show - pace.ask, 0.075)
                XCTAssertGreaterThanOrEqual(pace.show, WritingRhythm.shortest)
                XCTAssertLessThanOrEqual(pace.show, quietTime)
            }
        }
        for pace in [CheckPace.afterPaste, .afterAppSwitch] { XCTAssertGreaterThanOrEqual(pace.show - pace.ask, 0.159) }
        for pace in [CheckPace.insideWord, .afterClick, .afterPaste, .afterAppSwitch, .afterMove] {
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
    static func keysWait(for writer: Writer, words: Int = 4_000, looks: (String, TimeInterval) -> [(at: TimeInterval, takes: TimeInterval)]) -> Double {
        var rhythm = WritingRhythm(), quietTime = rhythm.quietTime, now = 0.0, waited = 0.0
        keys(of: writer, words: words)({ typed, gap in
            rhythm.keyPressed(isSpace: typed == " ", at: now)
            if typed != "a" { quietTime = rhythm.quietTime }
            now += gap
            for look in looks(typed, quietTime) where gap > look.at && gap < look.at + look.takes { waited += look.at + look.takes - gap }
        })
        return waited * 1000 / Double(words) * 100
    }

    /// Keys are handled on the thread that reads the field. Where that takes long, it must not cost them
    /// more than the one look that was there before, 350 ms after every key. Where it is quick, no key
    /// waits longer than 30 ms, and all together less than a millisecond more for each word.
    ///
    /// Fails without: `lookingLate` with its later time to show, and a bound for the time a look ahead may take.
    func testKeysDoNotWaitLongerThanWithoutLookingAhead() {
        for writer in Writer.all {
            for whole in [0.006, 0.02, 0.03, 0.1, 0.25] {
                let ahead = 0.35 * whole
                func wait(_ pace: @escaping (String, TimeInterval) -> CheckPace) -> Double {
                    Self.keysWait(for: writer) { typed, quietTime in
                        let pace = pace(typed, quietTime)
                        return [(pace.ask, ahead), (max(pace.show, pace.ask + ahead + 0.05), whole)]
                    }
                }
                let before = Self.keysWait(for: writer) { _, _ in [(0.35, whole)] }
                let early = wait(CheckPace.after), late = wait { CheckPace.after(typed: $0, quietTime: $1).lookingLate }
                print("[pace] \(writer.wordsAMinute) words a minute, reading the field takes \(Int(whole * 1000)) ms: keys wait in 100 words, in ms: "
                    + String(format: "%.0f before, %.0f looking ahead, %.0f looking late", before, early, late))
                if ahead > SentenceCheck.longestLookAhead {
                    XCTAssertLessThan(late, max(before, 25))
                } else {
                    XCTAssertLessThan(early, before + 100)
                }
            }
        }
    }

    func testWhichPaceAKeyHas() {
        for key in [" ", ",", ";", ":"] { XCTAssertEqual(CheckPace.after(typed: key, quietTime: 0.3).show, 0.3) }
        for key in [".", "?", "!"] {
            XCTAssertEqual(CheckPace.after(typed: key, quietTime: 0.4).show, 0.28, accuracy: 1e-9)
            XCTAssertEqual(CheckPace.after(typed: key, quietTime: WritingRhythm.shortest).show, WritingRhythm.shortest)
        }
        XCTAssertEqual(CheckPace.after(typed: "e", quietTime: 0.2), .insideWord)
        let later = CheckPace.insideWord.later(by: 0.1)
        XCTAssertEqual(later.ask, CheckPace.insideWord.ask + 0.1, accuracy: 1e-9)
        XCTAssertEqual(later.show, CheckPace.insideWord.show + 0.1, accuracy: 1e-9)
        XCTAssertEqual(CheckPace(ask: 0.5, show: 0.3).ask, 0.3, "never asked after it is shown")
        // Where the field is slow to read, nobody's signs come sooner than they did for everybody.
        XCTAssertEqual(CheckPace.after(typed: " ", quietTime: 0.2).lookingLate, CheckPace.after(typed: " ", quietTime: 0.38).lookingLate)
        XCTAssertEqual(CheckPace.after(typed: " ", quietTime: 0.42).lookingLate.show, 0.42)
        XCTAssertEqual(CheckPace.after(typed: ".", quietTime: 0.2).lookingLate.show, 0.27)
        // Nor before WriteRight has typed its own keys.
        let slowAndLater = CheckPace.after(typed: " ", quietTime: 0.2).later(by: 0.1).lookingLate
        XCTAssertEqual(slowAndLater.show, 0.48, accuracy: 1e-9)
        XCTAssertEqual(slowAndLater.ask, 0.4, accuracy: 1e-9)
    }
}
