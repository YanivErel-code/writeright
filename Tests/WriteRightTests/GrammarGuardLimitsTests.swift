import XCTest
@testable import WriteRightCore

// GrammarGuard: how far a model is trusted (`Latitude`), the limits of one review (length,
// questions to the spell checker, time) and the spell checker shared by several threads.
// The texts are made up.

private func offer(_ original: String, _ proposed: String, _ latitude: GrammarGuard.Latitude) -> String {
    GrammarGuard.offer(original: original, proposed: proposed, personalDictionary: AppSettings.defaultPersonalDictionary, latitude: latitude)
}

/// `count` words the dictionary does not know, all different: "qzxvaa", "qzxvab", ...
private func madeUpWords(_ count: Int) -> [String] {
    let letters = Array("abcdefghijklmnopqrstuvwxyz")
    return (0..<count).map { "qzxv" + String(letters[$0 / 26 % 26]) + String(letters[$0 % 26]) }
}

// MARK: - Latitude

final class GrammarGuardLatitudeTests: XCTestCase {
    /// A correctly spelt word may become a word one likely slip away only from a model that is
    /// trusted to read the sentence. The bundled model is not: it gets the strict check.
    func testAWordOneSlipAwayIsKeptOnlyFromATrustedModel() {
        let pairs = [
            ("What dose the ticket cost?", "What does the ticket cost?"),
            ("I red the book last week", "I read the book last week."),
            ("can you sing the form", "Can you sign the form?"),
        ]
        for (typed, reply) in pairs {
            XCTAssertEqual(offer(typed, reply, .wide), reply)
            XCTAssertEqual(offer(typed, reply, .strict), typed, "the strict check let a different word through")
        }
    }

    /// Among the spell checker's first suggestions a trusted model chooses itself; the strict
    /// check keeps to the likeliest slip.
    func testATrustedModelChoosesAmongTheFirstSuggestions() {
        for (typed, reply) in [("The play startes at eight.", "The play starts at eight."), ("My throte hurts.", "My throat hurts.")] {
            XCTAssertEqual(offer(typed, reply, .wide), reply)
            XCTAssertEqual(offer(typed, reply, .strict), typed)
        }
    }

    /// What the wide check still refuses: words that turn the meaning round, technical words,
    /// names, a sentence it does not follow, and everything the strict check refuses for damage.
    func testWhatATrustedModelMayStillNotDo() {
        for latitude in [GrammarGuard.Latitude.strict, .wide] {
            XCTAssertEqual(offer("I can meet you now", "I can meet you not.", latitude), "I can meet you now", "\(latitude)")
            XCTAssertEqual(offer("the wifi is down agian", "The wife is down again.", latitude), "The wifi is down again.", "\(latitude)")
            XCTAssertEqual(offer("send the invoice to hollis", "Send the invoice to hollies.", latitude), "send the invoice to hollis", "\(latitude)")
            XCTAssertEqual(offer("Jon is on leave untill friday", "John is on leave until Friday.", latitude), "Jon is on leave until Friday.", "\(latitude)")
            XCTAssertEqual(
                offer("hola como estas, nos vemos manana", "Hole come east, nose venous banana.", latitude),
                "hola como estas, nos vemos manana", "\(latitude)"
            )
            XCTAssertEqual(offer("toda raba, see you soon", "Today rabbi, see you soon.", latitude), "toda raba, see you soon", "\(latitude)")
            XCTAssertEqual(offer("We accept cash", "We except cash.", latitude), "We accept cash", "\(latitude)")
            XCTAssertEqual(
                offer("The parcel KX4471ZP99012385TU is here", "The parcel KX4471ZP9901238TU is hear.", latitude),
                "The parcel KX4471ZP99012385TU is here", "\(latitude)"
            )
        }
    }

    /// Repairs the first version refused and both latitudes keep: a misspelt month, day or
    /// language, a rare word that is nearly always a slip, a form of a confused word, "the" in
    /// front of a superlative.
    func testRepairsThatNeedNoTrust() {
        let pairs = [
            ("We are moving out at the end of Febuary.", "We are moving out at the end of February."),
            ("See you on Wendesday then.", "See you on Wednesday then."),
            ("I think Engish is harder than Frech.", "I think English is harder than French."),
            ("See you tonite.", "See you tonight."),
            ("Pleas send it today.", "Please send it today."),
            ("There is a leek in the roof.", "There is a leak in the roof."),
            ("The wine compliments the cheese.", "The wine complements the cheese."),
            ("She is best student in the class.", "She is the best student in the class."),
        ]
        for (typed, reply) in pairs {
            XCTAssertEqual(offer(typed, reply, .strict), reply)
            XCTAssertEqual(offer(typed, reply, .wide), reply)
        }
    }
}

// MARK: - Limits

final class GrammarGuardLimitsTests: XCTestCase {
    /// A text longer than the check goes through gets nothing offered, and is not sent.
    func testTheLongestTextAndTheLongestProposal() {
        func text(words: Int) -> String {
            (["teh"] + Array(repeating: "word", count: words - 1)).joined(separator: " ")
        }
        let longest = text(words: GrammarGuard.mostWordsOfAText)
        XCTAssertTrue(GrammarGuard.hasSomethingToProofread(longest, personalDictionary: []))
        XCTAssertEqual(offer(longest, longest.replacingOccurrences(of: "teh", with: "the"), .strict).prefix(4), "the ")

        let tooLong = text(words: GrammarGuard.mostWordsOfAText + 1)
        XCTAssertFalse(GrammarGuard.hasSomethingToProofread(tooLong, personalDictionary: []))
        XCTAssertEqual(offer(tooLong, tooLong.replacingOccurrences(of: "teh", with: "the"), .strict), tooLong)

        // A reply far longer than the text
        let short = "teh parcel is here"
        let padding = Array(repeating: "really", count: GrammarGuard.mostWordsOfAProposal).joined(separator: " ")
        XCTAssertEqual(offer(short, "the parcel is \(padding) here", .strict), short)
    }

    /// One review asks the spell checker about a limited number of words. When that is not
    /// enough, nothing is offered: a word that was not looked up must not be taken for unknown.
    func testTheSpellCheckerIsAskedALimitedNumberOfTimes() {
        let words = madeUpWords(30)
        let original = "teh list is " + words.joined(separator: " ")
        let proposed = "the list is " + words.map { $0 + "s" }.joined(separator: " ")

        Lexicon.shared.forgetEverything()
        let limited = GrammarGuard.review(
            original: original, proposed: proposed, personalDictionary: [], latitude: .strict, dictionaryQuestions: 10
        )
        // Each of the ten words is asked about in American and in British English at most
        XCTAssertLessThanOrEqual(Lexicon.shared.questions, 20)
        XCTAssertEqual(limited.text, original, "something was offered although the check could not finish")
        XCTAssertTrue(limited.kept.isEmpty)
        XCTAssertTrue(limited.changes.contains { $0.from == "teh" && $0.reason == .tooManyLookups })

        // With the ordinary limit the same review finishes and keeps the one repair
        Lexicon.shared.forgetEverything()
        let ordinary = GrammarGuard.review(original: original, proposed: proposed, personalDictionary: [])
        XCTAssertEqual(ordinary.text, "the list is " + words.joined(separator: " "))
        XCTAssertLessThanOrEqual(
            Lexicon.shared.questions, 2 * GrammarGuard.dictionaryQuestionsForOneReview(words: 33),
            "more questions than the limit allows"
        )
    }

    /// The spell checker's suggestions are the slow part. They are asked for a limited number
    /// of misspelt words; the ones beyond stay as typed, the ones before are still repaired.
    func testSuggestionsAreAskedForALimitedNumberOfWords() {
        let sentence = "we recieved teh parcel"
        let count = 30
        let original = Array(repeating: sentence, count: count).enumerated()
            .map { "\($0.element) from depot \(madeUpWords(count)[$0.offset]) today." }.joined(separator: " ")
        let proposed = original.replacingOccurrences(of: "recieved", with: "received").replacingOccurrences(of: "teh", with: "the")
        let words = GrammarGuard.tokenize(original).count
        let limit = GrammarGuard.suggestionListsForOneReview(words: words)
        XCTAssertLessThan(limit, 2 * count)

        Lexicon.shared.forgetEverything()
        let review = GrammarGuard.review(original: original, proposed: proposed, personalDictionary: [])
        let repaired = review.kept.filter { $0.reason == .spelling }.count
        let leftAlone = review.dropped.filter { $0.reason == .tooManyLookups }.count
        XCTAssertEqual(repaired, limit)
        XCTAssertEqual(leftAlone, 2 * count - limit)
        // Two different misspellings: their suggestions are asked for once each, and the
        // corrections of the made-up words next to them a limited number of times
        XCTAssertLessThanOrEqual(Lexicon.shared.suggestionLists, 2 + limit)
        XCTAssertTrue(review.text.hasPrefix("we received the parcel"))
    }

    /// No word is put next to a code, whatever the grammar seems to call for.
    func testNothingIsAddedNextToACode() {
        let withoutCode = offer("It took a while and couple of minutes to load", "It took a while and a couple of minutes to load", .strict)
        XCTAssertEqual(withoutCode, "It took a while and a couple of minutes to load")
        let behindACode = "It took v2.1 couple of minutes to load"
        XCTAssertEqual(offer(behindACode, "It took v2.1 a couple of minutes to load", .strict), behindACode)
        let inFrontOfACode = "we want go_home.sh to run first"
        XCTAssertEqual(offer(inFrontOfACode, "we want to go_home.sh to run first", .strict), inFrontOfACode)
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
            _ = GrammarGuard.review(original: original, proposed: proposed)
            let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            let review = GrammarGuard.review(original: original, proposed: proposed)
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
        let alone = pairs.map { GrammarGuard.review(original: $0.0, proposed: $0.1).text }
        XCTAssertTrue(alone.allSatisfy { $0.hasPrefix("Please ") }, "the repairs were not kept")

        for _ in 0..<3 {
            Lexicon.shared.forgetEverything()
            let results = Results(count: pairs.count)
            DispatchQueue.concurrentPerform(iterations: 8) { worker in
                for step in 0..<pairs.count {
                    let index = (step + worker * 6) % pairs.count
                    let text = GrammarGuard.review(original: pairs[index].0, proposed: pairs[index].1).text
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
