import XCTest
@testable import WriteRightCore

/// GrammarGuard over the whole development set, from the recorded replies of the shipped model:
/// what the app offers with the check, next to what the model answered and what the app offered
/// without the check (up to version 1.2.1). Runs without a model server.
final class GrammarGuardSetTests: XCTestCase {
    /// With the check, the number of cases the app fixes or partly fixes must be at least this
    /// share of the number the model's raw replies fixed or partly fixed. Measured when the check
    /// was written: 109% asked as the released app asks its own model, 112% asked with examples.
    /// It is above 100% because a reply that one bad change used to spoil now counts for its repairs.
    static let shareOfFixedOrPartlyToKeep = 1.0
    /// The same for the cases fixed completely. Measured: 99% and 95%. The check drops optional
    /// commas, capitals and full stops that come without a repair, and written-out contractions.
    static let shareOfFixedToKeep = 0.9

    private struct Row {
        let c: GrammarCase
        /// The model's reply as it came.
        let reply: GrammarJudgement
        /// What the app offered without the check.
        let before: GrammarJudgement
        /// What the app offers with it.
        let now: GrammarJudgement
        /// The text that goes into the check.
        let proposal: String
    }

    private func rows(_ cases: [GrammarCase], _ replies: RecordedReplies, way: GrammarBenchmark.Way) async -> [Row] {
        let byId = Dictionary(uniqueKeysWithValues: replies.replies.map { ($0.id, $0) })
        let promptAnswers = replies.asked.examples.compactMap(\.last)
        var rows: [Row] = []
        for c in cases {
            guard let entry = byId[c.id] else { continue }
            let answer = way == .shipped ? entry.shipped : entry.examples
            let proposal = await GrammarBenchmark.offered(input: c.input, answer: answer, way: way, guarded: false)
            let offered = await GrammarBenchmark.offered(input: c.input, answer: answer, way: way)
            rows.append(Row(
                c: c,
                reply: GrammarReport.judge(c, result: answer.reply, promptAnswers: promptAnswers),
                before: GrammarReport.judge(c, result: proposal, promptAnswers: promptAnswers),
                now: GrammarReport.judge(c, result: offered, promptAnswers: promptAnswers),
                proposal: proposal
            ))
        }
        return rows
    }

    private static func rank(_ outcome: GrammarOutcome) -> Int {
        switch outcome {
        case .fixed: return 3
        case .partly: return 2
        case .unchanged: return 1
        case .damaged: return 0
        }
    }

    private func describe(_ row: Row) -> String {
        var lines = ["[\(row.c.id)] \(row.before.outcome.rawValue) -> \(row.now.outcome.rawValue)"]
        lines.append("    in  : \(row.c.input)")
        lines.append("    was : \(row.before.result)")
        lines.append("    now : \(row.now.result)")
        lines.append("    want: \(row.c.expected)")
        for change in GrammarGuard.review(original: row.c.input, proposed: row.proposal).changes {
            lines.append("      \(change.kept ? "KEEP" : "drop") [\(change.from)] -> [\(change.to)]  (\(change.reason.rawValue))")
        }
        return lines.joined(separator: "\n")
    }

    private func count(_ rows: [Row], _ judgement: (Row) -> GrammarJudgement, _ outcomes: GrammarOutcome...) -> Int {
        rows.filter { outcomes.contains(judgement($0).outcome) }.count
    }

    private static let wayNames: [GrammarBenchmark.Way: String] = [
        .shipped: "A. the app's own model (typo fixer first, no examples)",
        .examples: "B. any other local model (with the three examples)",
    ]

    /// The result that is asserted. With WRITERIGHT_GUARD_REPORT=<file> the listings are written
    /// there as well: every case still damaged, every good fix lost, with the changes and the
    /// reason each one was kept or dropped. WRITERIGHT_GUARD_EVERYTHING=1 adds every case in
    /// which the proposal changed something.
    func testNoDamageIsOfferedAndTheRepairsAreKept() async throws {
        let environment = ProcessInfo.processInfo.environment
        let set = try GrammarBenchmark.loadCases(GrammarBenchmark.developmentCases)
        let replies = try GrammarBenchmark.loadReplies(GrammarBenchmark.developmentReplies)
        var report = "GrammarGuard over the development set: \(set.cases.count) cases, replies of \(replies.model)\n"
        var listings = ""

        for way in [GrammarBenchmark.Way.shipped, .examples] {
            let all = await rows(set.cases, replies, way: way)
            XCTAssertEqual(all.count, set.cases.count)
            let name = Self.wayNames[way] ?? way.rawValue

            report += "\n\(name)\n"
            report += "                              fixed partly unchanged damaged\n"
            let stages: [(String, (Row) -> GrammarJudgement)] = [
                ("the model's reply      ", { $0.reply }),
                ("offered without check  ", { $0.before }),
                ("offered with the check ", { $0.now }),
            ]
            for (stage, pick) in stages {
                for (kind, subset) in [("all   ", all), ("to fix", all.filter { !$0.c.isFine }), ("fine  ", all.filter { $0.c.isFine })] {
                    report += "  \(stage)\(kind)"
                        + GrammarReport.pad(String(count(subset, pick, .fixed)), 6, left: true)
                        + GrammarReport.pad(String(count(subset, pick, .partly)), 7, left: true)
                        + GrammarReport.pad(String(count(subset, pick, .unchanged)), 10, left: true)
                        + GrammarReport.pad(String(count(subset, pick, .damaged)), 8, left: true) + "\n"
                }
            }

            let damaged = all.filter { $0.now.outcome == .damaged }
            let lost = all.filter { Self.rank($0.before.outcome) >= 2 && Self.rank($0.now.outcome) < Self.rank($0.before.outcome) }
            let rescued = all.filter { $0.before.outcome == .damaged && Self.rank($0.now.outcome) >= 2 }
            let silenced = all.filter { $0.before.outcome == .damaged && $0.now.outcome == .unchanged }
            report += "  damaged before, now fixed or partly: \(rescued.count)   damaged before, now nothing offered: \(silenced.count)\n"
            report += "  fixed or partly before, less now: \(lost.count)   still damaged: \(damaged.count)\n"

            listings += "\n\nSTILL DAMAGED, \(name): \(damaged.count)\n" + damaged.map(describe).joined(separator: "\n")
            listings += "\n\nGOOD FIXES LOST (fixed or partly without the check, less with it), \(name): \(lost.count)\n"
                + lost.map(describe).joined(separator: "\n")
            listings += "\n\nRESCUED (damaged without the check, fixed or partly with it), \(name): \(rescued.count)\n"
                + rescued.map(describe).joined(separator: "\n")
            if environment["WRITERIGHT_GUARD_EVERYTHING"] == "1" {
                let changed = all.filter { GrammarBenchmark.squeeze($0.proposal) != GrammarBenchmark.squeeze($0.c.input) }
                listings += "\n\nEVERY CASE WITH A CHANGE, \(name): \(changed.count)\n" + changed.map(describe).joined(separator: "\n")
            }

            // 1. Nothing that harms the text is offered
            XCTAssertTrue(
                damaged.isEmpty,
                "\(name): damage is offered\n" + damaged.map(describe).joined(separator: "\n")
            )
            // 2. A text that was fine gets no suggestion at all
            for row in all where row.c.isFine {
                XCTAssertEqual(row.now.outcome, .unchanged, "\(row.c.id): a suggestion for a text that was fine")
            }
            // 3. A code that has to stay comes back whole, in every case
            for row in all {
                for code in row.c.keep {
                    XCTAssertGreaterThanOrEqual(
                        GrammarBenchmark.occurrences(of: code, in: row.now.result),
                        GrammarBenchmark.occurrences(of: code, in: GrammarBenchmark.squeeze(row.c.input)),
                        "\(row.c.id): \(code)"
                    )
                }
            }
            // 4. The repairs of the model are still offered
            let rawGood = count(all, { $0.reply }, .fixed, .partly)
            let nowGood = count(all, { $0.now }, .fixed, .partly)
            XCTAssertGreaterThanOrEqual(
                Double(nowGood), Self.shareOfFixedOrPartlyToKeep * Double(rawGood),
                "\(name): fixed or partly fell to \(nowGood), the raw replies had \(rawGood)"
            )
            let rawFixed = count(all, { $0.reply }, .fixed)
            let nowFixed = count(all, { $0.now }, .fixed)
            XCTAssertGreaterThanOrEqual(
                Double(nowFixed), Self.shareOfFixedToKeep * Double(rawFixed),
                "\(name): fixed fell to \(nowFixed), the raw replies had \(rawFixed)"
            )
            report += "  fixed or partly: \(nowGood) with the check, \(rawGood) in the raw replies"
                + " (\(Int((100 * Double(nowGood) / Double(max(rawGood, 1))).rounded()))%)"
                + "   fixed: \(nowFixed) against \(rawFixed)"
                + " (\(Int((100 * Double(nowFixed) / Double(max(rawFixed, 1))).rounded()))%)\n"
        }

        print(report)
        if let path = environment["WRITERIGHT_GUARD_REPORT"], !path.isEmpty {
            try (report + listings).write(toFile: path, atomically: true, encoding: .utf8)
        }
    }

    /// How long the check takes for one suggestion. The first time a word is seen the macOS spell
    /// checker is asked about it; after that the answer is remembered. Both are measured: every
    /// proposal of the development set once with nothing remembered, then once more.
    func testTheCheckTakesMilliseconds() async throws {
        let set = try GrammarBenchmark.loadCases(GrammarBenchmark.developmentCases)
        let replies = try GrammarBenchmark.loadReplies(GrammarBenchmark.developmentReplies)
        var pairs: [(original: String, proposed: String)] = []
        for way in GrammarBenchmark.Way.allCases {
            for row in await rows(set.cases, replies, way: way) where row.proposal != row.c.input {
                pairs.append((row.c.input, row.proposal))
            }
        }
        XCTAssertGreaterThan(pairs.count, 200)

        func measure() -> [Double] {
            pairs.map { pair in
                let start = DispatchTime.now().uptimeNanoseconds
                _ = GrammarGuard.review(original: pair.original, proposed: pair.proposed)
                return Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
            }.sorted()
        }
        func line(_ name: String, _ times: [Double]) -> String {
            func at(_ share: Double) -> String { String(format: "%.2f", times[min(times.count - 1, Int(Double(times.count) * share))]) }
            return "  \(name): median \(at(0.5)) ms, 9 in 10 under \(at(0.9)) ms, slowest \(at(1.0)) ms"
        }
        Lexicon.shared.forgetEverything()
        let first = measure()
        let lexicon = Lexicon.shared
        let (questions, lists, spent) = (lexicon.questions, lexicon.suggestionLists, Double(lexicon.nanoseconds) / 1_000_000)
        let again = measure()
        print("GrammarGuard, time for one suggestion (\(pairs.count) proposals that change something)")
        print(line("nothing remembered", first))
        print(line("words seen before ", again))
        print(String(
            format: "  the first pass asked the macOS spell checker %d times about a word and %d times for suggestions:"
                + " %.0f ms of its %.0f ms (%.1f questions and %.2f suggestion lists for one proposal)",
            questions, lists, spent, first.reduce(0, +),
            Double(questions) / Double(pairs.count), Double(lists) / Double(pairs.count)
        ))
        XCTAssertEqual(lexicon.questions, questions, "the second pass must not ask the spell checker again")
        XCTAssertEqual(lexicon.suggestionLists, lists, "the second pass must not ask the spell checker again")

        // The longest text the app proofreads in one go is a selection of 1,500 characters
        let sentence = "the parcel was handed to the courier on monday and their intenal schedule show it with a delay, "
        let long = String(String(repeating: sentence, count: 17).prefix(1500)).trimmingCharacters(in: .whitespaces)
        let proposed = long
            .replacingOccurrences(of: "intenal", with: "internal")
            .replacingOccurrences(of: "show it", with: "shows it")
            .replacingOccurrences(of: "monday", with: "Monday")
        let start = DispatchTime.now().uptimeNanoseconds
        let review = GrammarGuard.review(original: long, proposed: proposed)
        let longMs = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
        XCTAssertEqual(review.text, proposed)
        print(String(format: "  a selection of %d characters, %d words, %d repairs: %.1f ms",
                     long.count, GrammarGuard.tokenize(long).count, review.kept.count, longMs))
        XCTAssertLessThan(longMs, 1000, "the longest text")

        // Wide limits, and only for the middle of the field: the machine may be busy with other
        // work while this runs. The figures that were measured on a quiet machine are far below
        // (under one millisecond).
        XCTAssertLessThan(first[first.count / 2], 100, "median, nothing remembered")
        XCTAssertLessThan(again[again.count / 2], 25, "median, words seen before")
    }
}
