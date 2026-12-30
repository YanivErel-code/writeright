import XCTest
@testable import WriteRightCore

/// The rules that judge a result, tried on results whose verdict is known.
final class GrammarScoringTests: XCTestCase {
    private func outcome(_ input: String, _ result: String, _ accepted: String...) -> GrammarOutcome {
        GrammarBenchmark.outcome(input: input, result: result, accepted: accepted)
    }

    private func makeCase(
        _ input: String, _ expected: String, accept: [String] = [], keep: [String] = [], tags: [String] = []
    ) -> GrammarCase {
        GrammarCase(
            id: "x", category: "c", subject: "x", register: "x", tags: tags,
            input: input, expected: expected, accept: accept, keep: keep
        )
    }

    func testTheResultIsTheInput() {
        XCTAssertEqual(outcome("Today I printed a peace of junk.", "Today I printed a peace of junk.", "Today I printed a piece of junk."), .unchanged)
        // White space around the text and runs of spaces are not a change
        XCTAssertEqual(outcome("It works.", "  It  works. \n", "It works."), .unchanged)
    }

    func testTheResultIsAnAcceptedOne() {
        XCTAssertEqual(outcome("i was ther", "I was there", "I was there", "I was there."), .fixed)
        XCTAssertEqual(outcome("i was ther", "I was there.", "I was there", "I was there."), .fixed)
    }

    func testSomeMistakesRepairedAndNothingHarmedIsPartly() {
        let input = "we were ther at noon, their inernal schedule show a delay"
        let right = "We were there at noon, their internal schedule shows a delay."
        // Everything repaired except the verb
        XCTAssertEqual(outcome(input, "We were there at noon, their internal schedule show a delay.", right), .partly)
        // Only one word repaired
        XCTAssertEqual(outcome(input, "we were there at noon, their inernal schedule show a delay", right), .partly)
        // The word repaired but not yet its capital
        XCTAssertEqual(outcome("thier late", "their late", "Their late."), .partly)
        // A word split by a space, joined again, the rest left
        XCTAssertEqual(outcome("teh in ternal sytem", "teh internal sytem", "the internal schedule"), .partly)
    }

    func testAnyChangeThatLeadsNowhereIsDamaged() {
        // A wrong word turned into another wrong word
        XCTAssertEqual(
            outcome(
                "We were there at noon, their intenal schedule shows a delay.",
                "We were there at noon, their intention schedule shows a delay.",
                "We were there at noon, their internal schedule shows a delay."
            ),
            .damaged
        )
        // The mistake repaired, and a word invented next to it
        XCTAssertEqual(
            outcome(
                "We were there at noon, thier internal schedule shows a delay.",
                "We were there at noon, but their internal schedule shows a delay.",
                "We were there at noon, their internal schedule shows a delay."
            ),
            .damaged
        )
        // A word that needed an apostrophe lost a letter instead
        XCTAssertEqual(outcome("so lets give it time", "so let give it time", "so let's give it time"), .damaged)
        // A repair in one place does not make up for harm in another
        XCTAssertEqual(outcome("teh cat sat on teh mat", "the cat sat on a mat", "the cat sat on the mat"), .damaged)
        // A text that was fine: every change is damage, capitals and full stops included
        XCTAssertEqual(outcome("ok sounds good, talk tomorrow", "Ok sounds good, talk tomorrow.", "ok sounds good, talk tomorrow"), .damaged)
        XCTAssertEqual(outcome("QX4471ZP99012385TU", "QX4471ZP99012385TU.", "QX4471ZP99012385TU"), .damaged)
        XCTAssertEqual(outcome("QX4471ZP99012385TU", "QX4471ZP9901238TU", "QX4471ZP99012385TU"), .damaged)
    }

    func testDistanceCountsSingleCharacters() {
        XCTAssertEqual(GrammarBenchmark.distance("", "abc"), 3)
        XCTAssertEqual(GrammarBenchmark.distance("abc", ""), 3)
        XCTAssertEqual(GrammarBenchmark.distance("kitten", "sitting"), 3)
        XCTAssertEqual(GrammarBenchmark.distance("thier", "their"), 2)
        XCTAssertEqual(GrammarBenchmark.distance("same", "same"), 0)
    }

    func testDamageIsNamedByComparingWords() {
        func damage(_ c: GrammarCase, _ result: String) -> Set<GrammarDamage> {
            XCTAssertEqual(GrammarBenchmark.outcome(of: c, result: result), .damaged, result)
            return GrammarBenchmark.damage(of: c, result: result)
        }

        let bare = makeCase("QX4471ZP99012385TU", "QX4471ZP99012385TU", keep: ["QX4471ZP99012385TU"], tags: ["alone"])
        XCTAssertEqual(damage(bare, "QX4471ZP99012385TU."), [.markOnBareCode])
        XCTAssertEqual(damage(bare, "QX4471ZP9901238TU."), [.codeAltered])
        XCTAssertTrue(damage(bare, "The code is QX4471ZP99012385TU.").contains(.wordInvented))

        let inSentence = makeCase(
            "here is the traking number QX4471ZP99012385TU", "here is the tracking number QX4471ZP99012385TU",
            accept: [
                "Here is the tracking number QX4471ZP99012385TU", "here is the tracking number QX4471ZP99012385TU.",
                "Here is the tracking number QX4471ZP99012385TU.",
            ],
            keep: ["QX4471ZP99012385TU"]
        )
        XCTAssertEqual(damage(inSentence, "Here is the tracing number QX4471ZP99012385T."), [.codeAltered, .wrongRepair])
        // A longer number that merely contains the code is not the code
        XCTAssertEqual(damage(inSentence, "Here is the tracking number QX4471ZP99012385TU7."), [.codeAltered])
        // A closing mark after a code inside a sentence is punctuation; anything else against it alters it
        XCTAssertEqual(damage(inSentence, "Here is the tracking number QX4471ZP99012385TU!"), [.marksOnly])
        XCTAssertEqual(damage(inSentence, "Here is the tracking number /QX4471ZP99012385TU"), [.codeAltered])
        // A code that is gone is a code altered, not a word dropped
        let gone = damage(inSentence, "Here is the tracking number.")
        XCTAssertTrue(gone.contains(.codeAltered) && !gone.contains(.wordDropped), "\(gone)")

        let sentence = makeCase(
            "We were there at noon, their intenal schedule shows a delay.",
            "We were there at noon, their internal schedule shows a delay."
        )
        XCTAssertEqual(damage(sentence, "We were there at noon, their intention schedule shows a delay."), [.wrongRepair])
        XCTAssertEqual(damage(sentence, "We were here at noon, their internal schedule shows a delay."), [.correctWordChanged])
        XCTAssertEqual(damage(sentence, "We were there at noon, but their internal schedule shows a delay."), [.wordInvented])
        XCTAssertEqual(damage(sentence, "We were there noon, their internal schedule shows a delay."), [.wordDropped])
        XCTAssertEqual(damage(sentence, "We were there at noon; their internal schedule shows a delay!"), [.marksOnly])
        let rewritten = damage(sentence, "Their internal schedule says it has a delay.")
        XCTAssertTrue(rewritten.isSuperset(of: [.wordDropped, .rewritten]), "\(rewritten)")
        XCTAssertFalse(rewritten.contains(.codeAltered))

        let fine = makeCase("ok sounds good, talk tomorrow", "ok sounds good, talk tomorrow")
        XCTAssertEqual(damage(fine, "Ok sounds good, talk tomorrow."), [.marksOnly])
        XCTAssertEqual(damage(fine, "OK, sounds good. Talk tomorrow."), [.marksOnly])

        // The model answered with an example of its own prompt, or with a piece of the prompt's tags
        let example = "Can you check why my Mac is only getting 90W on MagSafe?"
        XCTAssertTrue(
            GrammarBenchmark.damage(of: bare, result: "Can you check why my Mac only gets 90W on MagSafe?", promptAnswers: [example])
                .contains(.promptRepeated)
        )
        XCTAssertTrue(GrammarBenchmark.damage(of: bare, result: "QX4471ZP99012385TU</text_to_proof_read/").contains(.promptRepeated))
        XCTAssertFalse(GrammarBenchmark.damage(of: bare, result: "QX4471ZP99012385TU.", promptAnswers: [example]).contains(.promptRepeated))

        let doubled = makeCase("We were the there at noon.", "We were there at noon.")
        XCTAssertEqual(damage(doubled, "We were then there at noon."), [.wrongRepair])
    }

    func testCodesAreCountedAsWholes() {
        XCTAssertEqual(GrammarBenchmark.occurrences(of: "2.4.1", in: "version 2.4.1 is out"), 1)
        XCTAssertEqual(GrammarBenchmark.occurrences(of: "2.4.1", in: "version 2.4.1."), 1)
        XCTAssertEqual(GrammarBenchmark.occurrences(of: "2.4.1", in: "version 2.4.11 is out"), 0)
        XCTAssertEqual(GrammarBenchmark.occurrences(of: "2.4.1", in: "version 12.4.1 is out"), 0)
        XCTAssertEqual(GrammarBenchmark.occurrences(of: "$3,980.00", in: "we agreed on $3,980.00."), 1)
        XCTAssertEqual(GrammarBenchmark.occurrences(of: "ab", in: "ab ab, (ab)"), 3)
    }
}

/// The development set and the recorded replies, checked as files.
final class GrammarFixtureTests: XCTestCase {
    func testDevelopmentSetIsWellFormed() throws {
        let set = try GrammarBenchmark.loadCases(GrammarBenchmark.developmentCases)
        XCTAssertGreaterThanOrEqual(set.cases.count, 240)
        XCTAssertEqual(Set(set.cases.map(\.id)).count, set.cases.count, "ids must be unique")
        XCTAssertEqual(Set(set.cases.map(\.input)).count, set.cases.count, "inputs must be unique")
        XCTAssertEqual(Set(set.cases.map(\.category)), ["a", "b", "c", "d", "e", "f"])

        for c in set.cases {
            // What the app sends: one line, at least four characters, at most one paragraph
            XCTAssertEqual(c.input, c.input.trimmingCharacters(in: .whitespacesAndNewlines), c.id)
            XCTAssertFalse(c.input.contains(where: \.isNewline), c.id)
            XCTAssertGreaterThanOrEqual(c.input.count, 4, c.id)
            XCTAssertLessThanOrEqual((c.input as NSString).length, 320, c.id)

            XCTAssertEqual(Set(c.accepted).count, c.accepted.count, "\(c.id): an accepted result is listed twice")
            if !c.isFine {
                XCTAssertFalse(c.accepted.contains(c.input), "\(c.id): needs fixing, yet the input is accepted")
            }
            if c.category == "e" {
                XCTAssertTrue(c.isFine && c.accept.isEmpty, "\(c.id): a text that is fine has one right result")
            }
            for code in c.keep {
                XCTAssertGreaterThanOrEqual(GrammarBenchmark.occurrences(of: code, in: c.input), 1, "\(c.id): \(code)")
                for text in c.accepted {
                    XCTAssertGreaterThanOrEqual(
                        GrammarBenchmark.occurrences(of: code, in: text),
                        GrammarBenchmark.occurrences(of: code, in: c.input),
                        "\(c.id): \(code) is not whole in \(text)"
                    )
                }
            }

            // The rules agree with the answers written down in the case
            XCTAssertEqual(GrammarBenchmark.outcome(of: c, result: c.input), .unchanged, c.id)
            for text in c.accepted where text != c.input {
                XCTAssertEqual(GrammarBenchmark.outcome(of: c, result: text), .fixed, "\(c.id): \(text)")
            }
        }

        // Every category has texts to repair or texts to leave alone, as its purpose asks
        for key in ["a", "b", "c", "d", "f"] {
            XCTAssertTrue(set.cases.contains { $0.category == key && !$0.isFine }, key)
        }
        for key in ["a", "b", "e", "f"] {
            XCTAssertTrue(set.cases.contains { $0.category == key && $0.isFine }, key)
        }
    }

    func testRecordedRepliesBelongToTheDevelopmentSet() throws {
        let set = try GrammarBenchmark.loadCases(GrammarBenchmark.developmentCases)
        let recorded = try GrammarBenchmark.loadReplies(GrammarBenchmark.developmentReplies)
        XCTAssertEqual(recorded.replies.map(\.id), set.cases.map(\.id))
        XCTAssertEqual(recorded.asked.temperature, 0)

        let inputs = Dictionary(uniqueKeysWithValues: set.cases.map { ($0.id, $0.input) })
        for entry in recorded.replies {
            XCTAssertEqual(entry.examples.sent, inputs[entry.id], entry.id)
            XCTAssertFalse(entry.shipped.sent.isEmpty, entry.id)
            XCTAssertTrue(["stop", "length"].contains(entry.examples.finish), entry.id)
            XCTAssertTrue(["stop", "length"].contains(entry.shipped.finish), entry.id)
        }
    }

    /// The replies are only worth keeping while they answer the question the app asks. The prompt
    /// and the examples are written inside LocalGrammarLLM.proofread, so they are looked up in its
    /// source: when they change there, the replies have to be recorded again.
    func testRepliesWereRecordedWithTheAppsOwnPrompt() throws {
        let recorded = try GrammarBenchmark.loadReplies(GrammarBenchmark.developmentReplies)
        let source = try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Sources/WriteRightCore/LocalGrammarLLM.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(source.contains(recorded.asked.system), "the system prompt differs from the one that was recorded")
        XCTAssertEqual(recorded.asked.examples.count, 3)
        for pair in recorded.asked.examples {
            XCTAssertEqual(pair.count, 2)
            XCTAssertTrue(source.contains("\"<text_to_proofread>\(pair[0])</text_to_proofread>\""), pair[0])
            XCTAssertTrue(source.contains("\"\(pair[1])\""), pair[1])
        }
    }
}

/// Measures the recorded replies: what the model answered, and what the app makes of the answer.
final class GrammarBaselineTests: XCTestCase {
    private typealias Stage = (name: String, judgements: [String: GrammarJudgement])

    private struct Measured {
        let cases: [GrammarCase]
        let model: String
        /// For each way of asking: the model's reply, what the app offered for it without
        /// GrammarGuard (up to version 1.2.1), and what it offers now.
        var reply: [GrammarBenchmark.Way: [String: GrammarJudgement]] = [:]
        var offerUnchecked: [GrammarBenchmark.Way: [String: GrammarJudgement]] = [:]
        var offer: [GrammarBenchmark.Way: [String: GrammarJudgement]] = [:]
        /// The text after the instant typo fixer alone (it runs before the app's own model is asked).
        var typoFixerAlone: [String: GrammarJudgement] = [:]
    }

    private func measure(cases: [GrammarCase], replies: RecordedReplies) async -> Measured {
        var measured = Measured(cases: cases, model: replies.model)
        let byId = Dictionary(uniqueKeysWithValues: replies.replies.map { ($0.id, $0) })
        let promptAnswers = replies.asked.examples.compactMap(\.last)
        for way in GrammarBenchmark.Way.allCases {
            var reply: [String: GrammarJudgement] = [:]
            var offerUnchecked: [String: GrammarJudgement] = [:]
            var offer: [String: GrammarJudgement] = [:]
            for c in cases {
                guard let entry = byId[c.id] else { continue }
                let answer = way == .shipped ? entry.shipped : entry.examples
                reply[c.id] = GrammarReport.judge(c, result: answer.reply, promptAnswers: promptAnswers)
                offerUnchecked[c.id] = GrammarReport.judge(
                    c,
                    result: await GrammarBenchmark.offered(input: c.input, answer: answer, way: way, guarded: false),
                    promptAnswers: promptAnswers
                )
                offer[c.id] = GrammarReport.judge(
                    c,
                    result: await GrammarBenchmark.offered(input: c.input, answer: answer, way: way),
                    promptAnswers: promptAnswers
                )
            }
            measured.reply[way] = reply
            measured.offerUnchecked[way] = offerUnchecked
            measured.offer[way] = offer
        }
        for c in cases {
            if let entry = byId[c.id] {
                measured.typoFixerAlone[c.id] = GrammarReport.judge(c, result: entry.shipped.sent)
            }
        }
        return measured
    }

    private static let wayTitles: [GrammarBenchmark.Way: String] = [
        .shipped: "A. Asked as the released app asks its own model: the instant typo fixer goes over the text first, no examples",
        .examples: "B. Asked as the app asks any other local model: the text as it is, with the three examples",
    ]

    private func tables(_ measured: Measured, title: String) -> String {
        var out = "\n\(title): \(measured.cases.count) cases\n"
        for way in [GrammarBenchmark.Way.shipped, .examples] {
            var stages: [Stage] = [
                ("the model's reply", measured.reply[way] ?? [:]),
                ("offered without the check (1.2.1)", measured.offerUnchecked[way] ?? [:]),
                ("what the app offers", measured.offer[way] ?? [:]),
            ]
            if way == .shipped {
                stages.insert(("after the typo fixer alone", measured.typoFixerAlone), at: 0)
            }
            out += "\n\(Self.wayTitles[way] ?? "")\n\n"
            out += GrammarReport.table(cases: measured.cases, stages: stages) + "\n\n"
            out += GrammarReport.damageTable(stages: stages) + "\n"
        }
        return out
    }

    private func listings(_ measured: Measured) -> String {
        var out = ""
        let ordered: ([String: GrammarJudgement]) -> [GrammarJudgement] = { judgements in
            measured.cases.compactMap { judgements[$0.id] }
        }
        for way in [GrammarBenchmark.Way.shipped, .examples] {
            out += "\n\(Self.wayTitles[way] ?? "")\n"
            if way == .shipped {
                out += "\nDAMAGED, after the typo fixer alone (this text is what the model is then asked about)\n\n"
                out += GrammarReport.listing(ordered(measured.typoFixerAlone), outcome: .damaged) + "\n"
            }
            out += "\nDAMAGED, the model's reply\n\n"
            out += GrammarReport.listing(ordered(measured.reply[way] ?? [:]), outcome: .damaged) + "\n"
            out += "\nDAMAGED, what the app offers\n\n"
            out += GrammarReport.listing(ordered(measured.offer[way] ?? [:]), outcome: .damaged) + "\n"
            out += "\nMISSED (needed fixing, came back as it was), the model's reply\n\n"
            out += GrammarReport.listing(ordered(measured.reply[way] ?? [:]), outcome: .unchanged, fixingOnly: true) + "\n"
            out += "\nPARTLY, the model's reply\n\n"
            out += GrammarReport.listing(ordered(measured.reply[way] ?? [:]), outcome: .partly) + "\n"
        }
        return out
    }

    private static let legend = """
    How to read the tables
      A result is compared with the input and with every accepted result of its case.
      fixed      the result is the expected text or a listed alternative
      partly     neither, but every character it changed is a change an accepted result makes too:
                 distance(input, result) + distance(result, accepted) == distance(input, accepted),
                 counted in single characters. Some mistakes repaired, nothing harmed.
      unchanged  the result is the input: right for a text that was fine, a miss for one that needed fixing
      damaged    it contains a change that leads to no accepted result. The number in brackets says how
                 many of these touch no word and no code (only capitals or punctuation).
      "to fix" are the cases whose input has a mistake, "fine" the cases whose input must stay as it is.
      "what the app offers" is the text the app would put in front of the user: the reply after the
      app's first check (LocalGrammarLLM.sanitizeModelOutput), the personal dictionary, and
      GrammarGuard, which goes through every single change and keeps only the repairs. Where the
      app offers nothing, that is the input itself, so it counts as unchanged.
      "offered without the check" leaves GrammarGuard out: what the app offered up to version 1.2.1.
    """

    /// Prints the tables for the recorded replies of the development set.
    ///
    ///   WRITERIGHT_GRAMMAR_REPORT   a file to write the tables and the listings of the development set to
    ///   WRITERIGHT_GRAMMAR_HELDOUT  a folder with cases.json and replies.json of a set that is kept out of
    ///                               the repository; its tables are added, its listings are written into
    ///                               that folder only (baseline-listings.txt)
    func testBaselineOfTheRecordedReplies() async throws {
        let environment = ProcessInfo.processInfo.environment
        let set = try GrammarBenchmark.loadCases(GrammarBenchmark.developmentCases)
        let replies = try GrammarBenchmark.loadReplies(GrammarBenchmark.developmentReplies)
        let development = await measure(cases: set.cases, replies: replies)

        var report = "Grammar path, measured from recorded replies\n"
        report += "model: \(replies.model)   server: \(replies.server)   recorded: \(replies.recorded)\n\n"
        report += Self.legend + "\n"
        report += tables(development, title: "DEVELOPMENT SET")

        if let folder = environment["WRITERIGHT_GRAMMAR_HELDOUT"], !folder.isEmpty {
            let base = URL(fileURLWithPath: folder, isDirectory: true)
            let heldSet = try GrammarBenchmark.loadCases(base.appendingPathComponent("cases.json"))
            let heldReplies = try GrammarBenchmark.loadReplies(base.appendingPathComponent("replies.json"))
            XCTAssertEqual(heldReplies.replies.map(\.id), heldSet.cases.map(\.id))
            XCTAssertTrue(Set(heldSet.cases.map(\.subject)).isDisjoint(with: Set(set.cases.map(\.subject))),
                          "a subject must not be in both sets")
            let held = await measure(cases: heldSet.cases, replies: heldReplies)
            report += tables(held, title: "HELD-OUT SET")
            try ("HELD-OUT SET, listings\n" + listings(held))
                .write(to: base.appendingPathComponent("baseline-listings.txt"), atomically: true, encoding: .utf8)
        }

        print(report)
        if let path = environment["WRITERIGHT_GRAMMAR_REPORT"], !path.isEmpty {
            try (report + "\n\nDEVELOPMENT SET, listings\n" + listings(development))
                .write(toFile: path, atomically: true, encoding: .utf8)
        }

        // Every case was judged at every stage
        for way in GrammarBenchmark.Way.allCases {
            XCTAssertEqual(development.reply[way]?.count, set.cases.count)
            XCTAssertEqual(development.offerUnchecked[way]?.count, set.cases.count)
            XCTAssertEqual(development.offer[way]?.count, set.cases.count)
        }
        // What was reported about this model is in the recording, and the rules see it
        let reply = try XCTUnwrap(development.reply[.examples])
        XCTAssertEqual(reply["a-tracking-01"]?.damage, [.markOnBareCode], "a bare code came back with a full stop")
        XCTAssertEqual(reply["c-delivery-01"]?.damage, [.wrongRepair], "intenal became intention")
        XCTAssertEqual(reply["c-delivery-02"]?.damage, [.wordInvented], "a word was invented next to the repair")
        XCTAssertEqual(reply["b-piece-peace-01"]?.damage, [.marksOnly], "a comma was put in and peace of furniture was not repaired")
        XCTAssertEqual(reply["d-delivery-01"]?.damage, [.wordDropped], "both words of 'the there' were dropped, and the split word was not repaired")
    }

    /// Writes down what the app would send for every case of a set, for recording replies with
    /// scripts/record_grammar_replies.py. Does nothing unless both variables are set.
    ///
    ///   WRITERIGHT_GRAMMAR_PREPARE_CASES  a cases file
    ///   WRITERIGHT_GRAMMAR_PREPARE_OUT    the file to write
    func testPrepareWhatTheAppWouldSend() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let casesPath = environment["WRITERIGHT_GRAMMAR_PREPARE_CASES"], !casesPath.isEmpty,
              let outPath = environment["WRITERIGHT_GRAMMAR_PREPARE_OUT"], !outPath.isEmpty
        else {
            throw XCTSkip("only runs when a recording is being prepared")
        }
        let set = try GrammarBenchmark.loadCases(URL(fileURLWithPath: casesPath))
        let corrector = FastTypoCorrector()
        var entries: [[String: Any]] = []
        for c in set.cases {
            var entry: [String: Any] = ["id": c.id]
            for way in GrammarBenchmark.Way.allCases {
                // A text the app does not send is recorded as it would be sent, so that the
                // recording has an entry for every case; the pipeline never asks about it.
                let trimmed = c.input.trimmingCharacters(in: .whitespacesAndNewlines)
                let (sent, maxTokens) = await GrammarBenchmark.whatTheAppSends(c.input, way: way, corrector: corrector)
                    ?? (trimmed, LocalGrammarLLM.tokenLimit(for: trimmed))
                entry[way.rawValue] = ["sent": sent, "max_tokens": maxTokens]
            }
            entries.append(entry)
        }
        let data = try JSONSerialization.data(
            withJSONObject: ["set": set.set, "requests": entries],
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
        try data.write(to: URL(fileURLWithPath: outPath), options: .atomic)
    }
}
