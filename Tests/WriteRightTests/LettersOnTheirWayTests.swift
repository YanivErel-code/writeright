import XCTest
@testable import WriteRightCore

/// How long Return waits in an app that was made for the iPad.
final class LettersOnTheirWayTests: XCTestCase {
    /// When Return may go on, for a text that is read at these times.
    private func arrival(_ letters: LettersOnTheirWay, _ readings: [(TimeInterval, String?)]) -> TimeInterval? {
        var letters = letters
        return readings.first { letters.haveArrived($0.1, at: $0.0) }?.0
    }

    /// Read in the test app: the box takes a Backspace or a letter about every ten milliseconds.
    private let fix: [(TimeInterval, String?)] = [
        (0, "On my way hoem"), (0.01, "On my way hoe"), (0.02, "On my way ho"), (0.03, "On my way hom"), (0.04, "On my way home"), (0.05, "On my way home"),
    ]

    private let typed = "On my way hoem"

    func testReturnWaitsForTheLastLetterOfTheFixAndNoLonger() {
        XCTAssertEqual(arrival(.init(from: typed, until: "On my way home", keys: 4, at: 0), fix), 0.04)
        XCTAssertEqual(arrival(.init(from: typed, untilAllOfItIs: "On my way home", keys: 4, at: 0), fix), 0.04)
        XCTAssertEqual(arrival(.init(untilItEndsWith: "on my way home", behind: nil, at: 0), fix), 0.04)
    }

    func testNothingWaitsWhenTheLettersAreThere() {
        XCTAssertEqual(arrival(.init(untilItEndsWith: "see you soon", behind: nil, at: 0), [(0, "See you soon")]), 0)
        XCTAssertEqual(arrival(.init(untilItEndsWith: "a long line that i do not know", behind: nil, at: 0), [(0, "Hi! A long line that I do not know")]), 0, "only its end is compared")
    }

    /// The system writes "don\u{2019}t" and "I" by itself. That is not a letter that is still missing.
    func testTheSystemsOwnCapitalsAndApostrophesCount() {
        XCTAssertEqual(arrival(.init(untilItEndsWith: "i don't", behind: nil, at: 0), [(0, "I don\u{2019}t")]), 0)
    }

    /// The same text again and again, or what `text` says, read every ten milliseconds.
    private func readings(until end: TimeInterval = 9, _ text: (Int) -> String?) -> [(TimeInterval, String?)] {
        (0...Int(end * 100)).map { (Double($0) * 0.01, text($0)) }
    }

    /// Where the system has put a word of its own in, the text never becomes what it was meant to be.
    func testATextThatStandsStillIsSentAsItIs() throws {
        let other = readings { $0 < 2 ? "the dog okya" : "the dog okay" }
        XCTAssertEqual(try XCTUnwrap(arrival(.init(untilItEndsWith: "the dog okya now", behind: nil, at: 0), other)), 0.08, accuracy: 0.011)
        XCTAssertEqual(try XCTUnwrap(arrival(.init(from: "the dog okya", until: "the dog okya now", keys: 4, at: 0), other)), 0.32, accuracy: 0.011, "keys that were sent a moment ago get more time")
    }

    /// Before the first letter has come in the app is busy, and not finished. Fails without: `hasMoved`.
    func testATextThatHasNotMovedYetDoesNotStandStill() throws {
        let sent = LettersOnTheirWay(from: typed, until: "On my way home", keys: 4, at: 0)
        XCTAssertEqual(arrival(sent, readings { $0 < 60 ? "On my way hoem" : "On my way home" }), 0.6)
        XCTAssertEqual(try XCTUnwrap(arrival(sent, readings { _ in "On my way hoem" })), LettersOnTheirWay.longestWait(keys: 4), accuracy: 0.011)
        // Keys at the last Space, a while ago: their end may have been there before this was asked
        let earlier = LettersOnTheirWay(untilItEndsWith: "on my way home", behind: (4, -0.1), at: 0)
        XCTAssertEqual(arrival(earlier, readings { $0 < 20 ? "On my way hoem" : "On my way home" }), 0.2)
        XCTAssertEqual(try XCTUnwrap(arrival(earlier, readings { _ in "On my way hone" })), 0.3, accuracy: 0.011)
        let longAgo = LettersOnTheirWay(untilItEndsWith: "on my way home", behind: (4, -2), at: 0)
        XCTAssertEqual(try XCTUnwrap(arrival(longAgo, readings { _ in "On my way hone" })), 0.06, accuracy: 0.011)
    }

    /// Nobody knows what is in the text while the app does not answer. Fails without: `longestStep`.
    func testTheTimeOfAQuestionWithoutAnAnswerDoesNotCount() {
        let frozen: [(TimeInterval, String?)] = [(0.01, "On my way hoe"), (0.36, nil), (0.5, "On my way hoe"), (0.51, "On my way ho"), (0.52, "On my way home")]
        XCTAssertEqual(arrival(.init(from: typed, until: "On my way home", keys: 4, at: 0), frozen), 0.52)
    }

    /// "wrok tomorrow" ends like "work tomorrow". Fails without: the number of keys in what is compared.
    func testTheEndOfTheOldTextIsNotTakenForTheNewOne() {
        let keys = 2 * "rok tomorrow".count
        let coming: [(TimeInterval, String?)] = [(0, "I have to wrok tomorrow"), (0.1, "I have to w"), (0.2, "I have to work tomor"), (0.25, "I have to work tomorrow")]
        XCTAssertEqual(arrival(.init(untilItEndsWith: "i have to work tomorrow", behind: (keys, 0), at: 0), coming), 0.25)
    }

    /// Of a long message only the end is read.
    func testALongTextIsComparedByItsEnd() {
        let long = String(repeating: "and so on ", count: 30)
        XCTAssertEqual(arrival(.init(from: long, until: long + "home", keys: 4, at: 0), [(0, String((long + "hom").suffix(240))), (0.01, String((long + "home").suffix(240)))]), 0.01)
        XCTAssertEqual(arrival(.init(from: "a", until: "ab", keys: 1, at: 0), [(0, "aab"), (0.01, "ab")]), 0.01, "a short one has to be the same from its start")
    }

    /// Fails without: the number of keys in `longestWait`, and the limit that moves on while letters come in.
    func testManyKeysGetTheTimeTheyTake() throws {
        for each in [0.04, 0.1] {
            let slow = (1...90).map { (Double($0) * each, Optional(String(repeating: "x", count: $0))) }
            XCTAssertEqual(try XCTUnwrap(arrival(.init(from: "", until: String(repeating: "x", count: 50), keys: 50, at: 0), slow)), 50 * each, accuracy: 1e-9)
        }
    }

    /// The last letters that were typed are not in the text yet, on a Mac that takes its time. Fails without: `lacksItsEnd`.
    func testLettersOfThePersonThatAreMissingAreWaitedFor() throws {
        for (typed, missing) in [("i am on my way hoem ", 4), ("no", 1), ("hoem", 3)] {
            let text = readings { $0 < 20 ? String(typed.dropLast(missing)) : String(typed.dropLast(max(0, missing - ($0 - 10) / 10))) }
            let end = 0.1 + Double(missing) * 0.1
            XCTAssertEqual(try XCTUnwrap(arrival(.init(untilItEndsWith: typed, behind: nil, at: 0), text)), end, accuracy: 0.011, typed)
        }
        // They never come: it goes all the same
        XCTAssertEqual(try XCTUnwrap(arrival(.init(untilItEndsWith: "on my way", behind: nil, at: 0), readings { _ in "On my w" })), 0.3, accuracy: 0.011)
    }

    func testReturnNeverWaitsLongerThanTheLimit() throws {
        let most = LettersOnTheirWay.mostKeysBeforeReturn
        XCTAssertLessThan(LettersOnTheirWay.longestWait(keys: most), 2.3)
        XCTAssertLessThan(LettersOnTheirWay.longestWaitWhileTheyComeIn(keys: most), 5.9)
        // An app that does not answer, and a text that never stands still
        for (text, sent, own, letters) in [({ _ in nil }, LettersOnTheirWay.longestWait(keys: most), 0.9, 1),
                                           ({ "text \($0)" }, LettersOnTheirWay.longestWaitWhileTheyComeIn(keys: most), 2.04, 2.44)] as [((Int) -> String?, Double, Double, Double)] {
            XCTAssertEqual(try XCTUnwrap(arrival(.init(from: "", until: "done", keys: most, at: 0), readings(text))), sent, accuracy: 0.011)
            // Counted from when the keys were sent
            XCTAssertEqual(try XCTUnwrap(arrival(.init(untilItEndsWith: "done", behind: (10, -0.4), at: 0), readings(text))), own, accuracy: 0.011)
            XCTAssertEqual(try XCTUnwrap(arrival(.init(untilItEndsWith: "done", behind: nil, at: 0), readings(text))), letters, accuracy: 0.011)
        }
    }
}
