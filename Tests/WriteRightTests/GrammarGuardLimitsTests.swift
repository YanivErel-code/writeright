import XCTest
@testable import WriteRightCore

// GrammarGuard: the limits of one review (length, questions to the spell checker, time) and the
// spell checker shared by several threads. The texts are made up.

private func offer(_ original: String, _ proposed: String) -> String { SureModel.review(original, proposed).text }

/// `count` words the dictionary does not know, all different: "qzxvaa", "qzxvab", ...
private func madeUpWords(_ count: Int) -> [String] {
    let letters = Array("abcdefghijklmnopqrstuvwxyz")
    return (0..<count).map { "qzxv" + String(letters[$0 / 26 % 26]) + String(letters[$0 % 26]) }
}

// MARK: - Limits

final class GrammarGuardLimitsTests: XCTestCase {
    /// A text longer than the check goes through gets nothing offered, and is not sent.
    func testTheLongestTextAndTheLongestProposal() {
        func text(words: Int) -> String {
            (["teh"] + Array(repeating: "word", count: words - 1)).joined(separator: " ")
        }
        let longest = text(words: GrammarGuard.mostWordsOfAText)
        XCTAssertTrue(GrammarGuard.hasSomethingToRead(longest, personalDictionary: []))
        XCTAssertEqual(offer(longest, longest.replacingOccurrences(of: "teh", with: "the")).prefix(4), "the ")

        let tooLong = text(words: GrammarGuard.mostWordsOfAText + 1)
        XCTAssertFalse(GrammarGuard.hasSomethingToRead(tooLong, personalDictionary: []))
        XCTAssertEqual(offer(tooLong, tooLong.replacingOccurrences(of: "teh", with: "the")), tooLong)

        // A reply far longer than the text
        let short = "teh parcel is here"
        let padding = Array(repeating: "really", count: GrammarGuard.mostWordsOfAProposal).joined(separator: " ")
        XCTAssertEqual(offer(short, "the parcel is \(padding) here"), short)
    }

    /// One review asks the spell checker about a limited number of words. When that is not
    /// enough, nothing is offered: a word that was not looked up must not be taken for unknown.
    func testTheSpellCheckerIsAskedALimitedNumberOfTimes() {
        let words = madeUpWords(30)
        let original = "teh list is " + words.joined(separator: " ")
        let proposed = "the list is " + words.map { $0 + "s" }.joined(separator: " ")

        Lexicon.shared.forgetEverything()
        let limited = GrammarGuard.review(
            original: original, proposed: proposed, personalDictionary: [], dictionaryQuestions: 10, confidence: SureModel.confidence(in: proposed), thresholds: MeasuredModel.newest.thresholds
        )
        // Each of the ten words is asked about in American and in British English at most
        XCTAssertLessThanOrEqual(Lexicon.shared.questions, 20)
        XCTAssertEqual(limited.text, original, "something was offered although the check could not finish")
        XCTAssertTrue(limited.kept.isEmpty)
        XCTAssertTrue(limited.changes.contains { $0.from == "teh" && $0.reason == .tooManyLookups })

        // With the ordinary limit the same review finishes and keeps the one repair
        Lexicon.shared.forgetEverything()
        let ordinary = SureModel.review(original, proposed)
        XCTAssertEqual(ordinary.text, "the list is " + words.joined(separator: " "))
        XCTAssertLessThanOrEqual(
            Lexicon.shared.questions, 2 * GrammarGuard.dictionaryQuestionsForOneReview(words: 33),
            "more questions than the limit allows"
        )
    }

    /// No word is put next to a code, whatever the grammar seems to call for.
    func testNothingIsAddedNextToACode() {
        let withoutCode = offer("It took a while and couple of minutes to load", "It took a while and a couple of minutes to load")
        XCTAssertEqual(withoutCode, "It took a while and a couple of minutes to load")
        let behindACode = "It took v2.1 couple of minutes to load"
        XCTAssertEqual(offer(behindACode, "It took v2.1 a couple of minutes to load"), behindACode)
        let inFrontOfACode = "we want go_home.sh to run first"
        XCTAssertEqual(offer(inFrontOfACode, "we want to go_home.sh to run first"), inFrontOfACode)
    }

    /// Lining up a text with a reply of quite another length was the slow case: 3.8 seconds
    /// for 400 words against 600 in a debug build. Counted is the time this thread had the
    /// processor, for the machine may be busy; measured in a debug build: about 1.4 seconds, in a
    /// release build far below.
    func testAReplyOfAnotherLengthIsLinedUpInTime() {
        let words = ["parcel", "depot", "courier", "monday", "invoice", "station", "window", "garden", "letter", "ticket",
                     "kitchen", "holiday", "weather", "printer", "meeting", "morning", "evening", "summer", "winter", "market"]
        func text(_ count: Int, shift: Int) -> String {
            (0..<count).map { words[($0 * 7 + shift * 3 + $0 / 5) % words.count] }.joined(separator: " ")
        }
        let original = text(GrammarGuard.mostWordsOfAText, shift: 0)
        let cases: [(name: String, proposed: String)] = [
            ("half as long", text(GrammarGuard.mostWordsOfAText / 2, shift: 1)),
            ("one and a half times as long", text(GrammarGuard.mostWordsOfAProposal, shift: 2)),
            ("the middle third left out", original.split(separator: " ").enumerated()
                .filter { $0.offset < 133 || $0.offset >= 266 }.map { String($0.element) }.joined(separator: " ")),
        ]
        for (name, proposed) in cases {
            _ = SureModel.review(original, proposed, of: 0.01)
            let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            let review = SureModel.review(original, proposed, of: 0.01)
            let ms = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) / 1_000_000
            print(String(format: "  400 words, reply %@: %.0f ms", name, ms))
            XCTAssertEqual(review.text, original, name)
            XCTAssertLessThan(ms, 3000, name)
        }
    }
}

// MARK: - Several threads

final class GrammarGuardThreadTests: XCTestCase {
    /// The suggestion pipeline runs the check off the main actor, so two reviews can run at
    /// once. The spell checker is entered by one thread at a time, and every review comes to
    /// the result it comes to alone.
    func testOneThreadAtATimeInTheSpellChecker() {
        let typos = [("recieve", "receive"), ("seperate", "separate"), ("definately", "definitely"), ("tomorow", "tomorrow"),
                     ("adress", "address"), ("begining", "beginning"), ("calender", "calendar"), ("goverment", "government")]
        // Different words in every pair, so that the spell checker really is asked
        let made = madeUpWords(96)
        var pairs: [(String, String)] = []
        for index in 0..<48 {
            let (wrong, right) = typos[index % typos.count]
            let original = "please \(wrong) the \(made[index]) parcel from depot \(made[index + 48]) today"
            pairs.append((original, "Please \(right) the \(made[index]) parcel from depot \(made[index + 48]) today."))
        }

        Lexicon.shared.forgetEverything()
        let alone = pairs.map { SureModel.review($0.0, $0.1).text }
        XCTAssertTrue(alone.allSatisfy { $0.hasPrefix("Please ") }, "the repairs were not kept")

        for _ in 0..<3 {
            Lexicon.shared.forgetEverything()
            let results = Results(count: pairs.count)
            DispatchQueue.concurrentPerform(iterations: 8) { worker in
                for step in 0..<pairs.count {
                    let index = (step + worker * 6) % pairs.count
                    let text = SureModel.review(pairs[index].0, pairs[index].1).text
                    results.note(index, text)
                }
            }
            XCTAssertEqual(Lexicon.shared.mostThreadsInTheSpellCheckerAtOnce, 1, "two threads were in the spell checker together")
            for index in pairs.indices {
                XCTAssertEqual(results.texts(index), [alone[index]], "pair \(index)")
            }
        }
    }

    private final class Results: @unchecked Sendable {
        private let lock = NSLock()
        private var seen: [Set<String>]
        init(count: Int) { seen = Array(repeating: [], count: count) }
        func note(_ index: Int, _ text: String) {
            lock.lock()
            seen[index].insert(text)
            lock.unlock()
        }
        func texts(_ index: Int) -> Set<String> {
            lock.lock()
            defer { lock.unlock() }
            return seen[index]
        }
    }
}
