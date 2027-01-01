import AppKit
import XCTest
@testable import WriteRightCore

/// The instant typo fixer on words whose right spelling depends on the sentence.
///
/// The fixer replaces a word the moment it is finished, without asking. When the mistyped word is
/// one edit away from several real words ("peece": piece or peace?), only the sentence in front
/// can say which one was meant. Each case gives the fixer exactly what the app gives it: the text
/// in front of the caret and the word just typed, never what comes after.
///
/// Four kinds of cases, in `Fixtures/typo_context_cases.json`:
/// - "ambiguous": the spell checker offers two or more common words one edit away, and the
///   sentence in front makes clear which one is meant. Every typo appears with at least two
///   sentences that ask for different words, so no fixed answer per typo can pass.
/// - "clear": ordinary typos with one sensible answer, in short phrases and in sentences long
///   enough for the model to be asked. Several of them have a rare word just as close
///   ("comming": coming, combing), so they too go through the choice between close words.
/// - "name": a name typed without its capital, after one, three and more words. `expected` is the
///   name with its capital. Left as typed is fine as well; any other word is wrong.
/// - "leave alone": correct words, names, technical, casual and rude words. `expected` is null.
///
/// "Wrong" is the dangerous outcome: the word was silently changed into a different word than the
/// one meant. "Unchanged" is the safe failure.
///
/// `testInstantFixerOnContextCases` runs without a server. The local model's answers were
/// recorded once (`Fixtures/typo_context_judge_recording.json` for the 270M, `..._compactReader.json` for the
/// model that comes with the app now; made by `testRecordJudgeAnswers`) and are replayed through the real
/// confidence rule, so the test covers everything but the network. For each model it asserts:
/// - no "clear" case becomes a wrong word and at most `maxClearLeftAsTyped` stay as typed, every "leave alone" case is
///   untouched and no "name" becomes another word, with the recorded model and without any model (cases marked
///   `"asserted": false` are counted only);
/// - of the "rare word" cases, words that the spell checker does not know and that were meant, at most
///   `maxRareChanged` become another word;
/// - of the ambiguous cases decided between close words, at most `maxWrongWithJudge` come out
///   wrong with the model and `maxWrongWithoutJudge` without it, and at least
///   `minRightWithJudge` and `minRightWithoutJudge` come out right;
/// - "peece" after a sentence about cake comes out as "piece" with the model and never as
///   "peace" without it.
/// The hand-made table of slips is checked before anything else, and without a model it ignores the sentence; its
/// ambiguous cases are counted in a row of their own, and have limits of their own, and so have its clear ones: at most
/// `maxTableSlipsLeftAsTyped` of them stay as typed.
///
/// `testLiveModelOnContextCases` (opt-in, `WRITERIGHT_LIVE_TESTS=1`) starts its own model server
/// and runs the same cases through it, checking the share of wrong silent changes and how long a
/// decision takes. Run it with nothing else loading the Mac, no other test, build or model at work:
/// under load answers come later than the app waits for them, words are then left as typed, and the
/// test fails without a fault in the app.
///
/// Environment:
/// - `WRITERIGHT_TYPO_BENCH_CASES`: another file of cases. The bounds on the ambiguous cases and
///   the check that the recording covers the questions then do not apply (the recording belongs
///   to the built-in file); "clear" and "leave alone" are still asserted.
/// - `WRITERIGHT_TYPO_BENCH_RECORDING`: another recording to replay or, for
///   `testRecordJudgeAnswers`, the file to write.
/// - `WRITERIGHT_TYPO_BENCH_MARGINS`: other margins than those of the model, "5,3" for sure and likely: how they
///   were chosen. The bounds then do not apply either.
/// - `WRITERIGHT_LIVE_AS`: which model `WRITERIGHT_TYPO_BENCH_RECORDING` is of (`small`, `reader`, `largeReader`, `compactReader`).
/// - `WRITERIGHT_TYPO_BENCH_REPORT`: where the report goes (default
///   `.build/typo-context-benchmark.txt`; the live test adds `-live` to the name).
/// - `WRITERIGHT_LIVE_MODEL`: the model file for the live tests (default: the installed model).
/// - `WRITERIGHT_LIVE_SERVER`: the llama-server for the live tests (default: the one a development
///   build uses).
///
/// The spell checker's answers come from the macOS this runs on. The cases and the recording were
/// made on macOS 27.3; on another version some questions differ and a few cases may too.
final class TypoContextBenchmarkTests: XCTestCase {
    // Measured on the 430 built-in cases that are decided between close words: with the 270M 332 right and none wrong,
    // with the reader's trial file 283 and 1, with that of the large reader 338 and none, with the compact reader 296 and 1, and without
    // a model 133 and 8 (before the fixer read the sentence: 166 right, 262 wrong). The bounds leave room for a spell checker that answers
    // a little differently, not for a rule that stopped working.
    static let maxWrongWithJudge = 3
    static let minRightWithJudge = 260
    static let maxWrongWithoutJudge = 12
    static let minRightWithoutJudge = 115
    /// So many of the 196 clear slips may be left as typed because the model is in doubt ("a small peice"
    /// could be a price) or the letters are; none may become a wrong word. The 270M leaves 3, the reader's trial file 4, that of
    /// the large reader 5, and without a model it is 1 ("tabl").
    static let maxClearLeftAsTyped = 6
    /// The 80 clear slips of the hand-made table ("teh", "nto"): that the model knows such a slip must not keep it. None is left as
    /// typed with any of the three.
    static let maxTableSlipsLeftAsTyped = 1
    /// Of the 30 words of the table that stand for another word as well ("the first agenda tiem") the 270M and the reader get 21 right
    /// and 4 wrong, the large reader 24 and 4. Without a model the table is right in 15 and wrong in 15.
    static let maxWrongOfTheTableWithJudge = 5
    static let minRightOfTheTableWithJudge = 19
    /// Of the 40 rare words none is changed, with any model or without. (It was 1 and 9.)
    static let maxRareChanged = 1

    // Live test: at most this share of the ambiguous cases may be changed into the wrong word, and
    // a decision may take this long at the 95th percentile and never longer than the hard limit
    // plus the time to give up.
    static let liveMaxWrongShare = 0.01
    static let liveMaxP95Milliseconds = 40.0
    static let liveMaxMilliseconds = ModelWordJudge.defaultTimeLimit * 1000 + 25

    struct BenchCase: Decodable {
        let id: String
        let category: String
        /// Words that are close to each other share a group. Sets of cases are split by group.
        let group: String
        /// The text in front of the word, as typed so far in this sentence.
        let before: String
        let typed: String
        /// The word that should replace `typed`; nil when it must not be changed.
        let expected: String?
        /// How `typed` differs from `expected`: swap, missing, doubled, neighbour, phonetic, other.
        let slip: String?
        /// True when `typed` is a key of the fixer's hand-made table of slips.
        let table: Bool?
        /// False for a case that is known to come out wrong: it is measured, not asserted.
        let asserted: Bool?
    }

    private struct CaseFile: Decodable {
        let cases: [BenchCase]
    }

    enum Outcome: String {
        case right, wrong, unchanged
    }

    struct Measured {
        let benchCase: BenchCase
        /// With the judge of this run.
        let outcome: Outcome
        let got: String
        /// With no judge at all. The same as above when the judge was not asked.
        let outcomeWithoutJudge: Outcome
        let gotWithoutJudge: String
        /// What the judge was asked and said; nil when it was not asked.
        let question: JudgeProbe.Asked?
        /// The same for a word with only one close to it.
        let confirmation: JudgeProbe.Asked?
    }

    private static let categories = ["ambiguous", "clear", "name", "leave alone", "rare word"]

    // MARK: - The code under test

    /// What the app does when a word is finished: `EventTapController.liveCorrection` passes the
    /// text in front of the caret, which ends with the word just typed, and then replaces the last
    /// `oldLength` characters with `replacement`. Returns the text as it stands afterwards.
    private static func textAfterInstantFix(before: String, typed: String, corrector: FastTypoCorrector) -> String {
        let text = before + typed
        corrector.resetCapsLockStreak()
        guard let span = corrector.correctTrailingSpan(
            in: text,
            allowFieldStartCapitalization: false,
            personalDictionary: AppSettings.defaultPersonalDictionary
        ) else { return text }
        return String(text.dropLast(span.oldLength)) + span.replacement
    }

    private static func outcome(of after: String, for item: BenchCase) -> (Outcome, String) {
        let original = item.before + item.typed
        let outcome: Outcome
        if let expected = item.expected {
            if after == item.before + expected {
                outcome = .right
            } else {
                outcome = (after == original) ? .unchanged : .wrong
            }
        } else if item.category == "rare word" {
            outcome = (after.lowercased() == original.lowercased()) ? .right : .wrong // "Ikea" is right too
        } else {
            outcome = (after == original) ? .right : .wrong
        }
        let got = after.hasPrefix(item.before) ? String(after.dropFirst(item.before.count)) : after
        return (outcome, got)
    }

    /// Every case once with `judge` and, where the judge was asked, once more without any.
    static func measure(_ cases: [BenchCase], judge: WordChoiceJudge) -> [Measured] {
        let probe = JudgeProbe(judge)
        let withJudge = FastTypoCorrector()
        withJudge.wordJudge = probe
        let withoutJudge = FastTypoCorrector()

        return cases.map { item in
            probe.forgetAll()
            let after = textAfterInstantFix(before: item.before, typed: item.typed, corrector: withJudge)
            let (outcome, got) = Self.outcome(of: after, for: item)
            let question = probe.last, confirmation = probe.confirmed.last
            var outcomeWithout = outcome
            var gotWithout = got
            if question != nil || confirmation != nil {
                let plain = textAfterInstantFix(before: item.before, typed: item.typed, corrector: withoutJudge)
                (outcomeWithout, gotWithout) = Self.outcome(of: plain, for: item)
            }
            return Measured(
                benchCase: item,
                outcome: outcome,
                got: got,
                outcomeWithoutJudge: outcomeWithout,
                gotWithoutJudge: gotWithout,
                question: question,
                confirmation: confirmation
            )
        }
    }

    // MARK: - With the recorded model (no server)

    func testInstantFixerOnContextCases() throws { try replay(.small) }

    func testInstantFixerOnContextCasesWithTheReader() throws { try replay(.reader) }

    func testInstantFixerOnContextCasesWithTheLargeReader() throws {
        try XCTSkipUnless(FileManager.default.fileExists(atPath: Self.recordingURL(.largeReader).path), "Its answers are not recorded yet")
        try replay(.largeReader)
    }

    func testInstantFixerOnContextCasesWithTheCompactReader() throws { try replay(.compactReader) }

    private func replay(_ model: MeasuredModel) throws {
        let environment = ProcessInfo.processInfo.environment
        if let only = environment["WRITERIGHT_LIVE_AS"], !only.isEmpty { try XCTSkipUnless(only == model.rawValue) }
        var asking = try XCTUnwrap(LlamaServerManager.wordAsking(path: "", measured: model))
        let margins = (environment["WRITERIGHT_TYPO_BENCH_MARGINS"] ?? "").split(separator: ",").compactMap { Double($0) }
        if margins.count >= 2 {
            asking = WordAsking(opening: asking.opening, sureMargin: margins[0], likelyMargin: margins[1])
        }
        let casesURL = Self.casesURL()
        let builtInCases = casesURL == Self.builtInCasesURL && margins.isEmpty
        let cases = try Self.loadCases(from: casesURL)
        try Self.checkCases(cases, fileName: casesURL.lastPathComponent)

        let recordingURL = Self.recordingURL(model)
        let recorded = RecordedScorer(
            (try? JudgeRecording.load(from: recordingURL)) ?? JudgeRecording(model: "", questions: []), asking: asking
        )
        // No pause after a question the recording does not hold: the next one is asked all the same
        let judge = ModelWordJudge(scorer: recorded, timeLimit: 30, pauseAfterFailure: 0)
        let measured = Self.measure(cases, judge: judge)

        let report = Self.report(
            measured,
            title: "Instant typo fixer on \(casesURL.lastPathComponent), model answers replayed from \(recordingURL.lastPathComponent)",
            extra: [
                "Questions for the model: \(recorded.asked), of which not in the recording: \(recorded.missing)",
                "Whole words asked about: \(recorded.wordsAsked), of which not in the recording: \(recorded.wordsMissing)"
            ]
        )
        print(report.summary)
        let reportURL = Self.reportURL(suffix: model == .small ? "" : "-\(model.rawValue)")
        try Self.write(report, to: reportURL)
        print("Written to \(reportURL.path)")

        Self.assertClearNamesAndLeaveAlone(measured)

        guard builtInCases else { return }
        for (with, got) in [("with", \Measured.got), ("without", \.gotWithoutJudge)] {
            let changed = measured.filter { $0.benchCase.category == "rare word" && $0[keyPath: got].lowercased() != $0.benchCase.typed.lowercased() }
            XCTAssertLessThanOrEqual(
                changed.count, Self.maxRareChanged, "\(with) the model: " + changed.map { "\($0.benchCase.typed) -> \($0[keyPath: got])" }.joined(separator: ", ")
            )
        }
        XCTAssertGreaterThan(recorded.wordsAsked, 300, "The model must be asked about the word that was typed")
        XCTAssertLessThanOrEqual(Double(recorded.wordsMissing), 0.05 * Double(recorded.wordsAsked), "Record it again")
        XCTAssertGreaterThan(recorded.asked, 300, "The model must be asked about the words with several close corrections")
        // The ordinary typos must reach the model too: in a short phrase it is never asked, and
        // a rule that leaves them as typed in longer sentences would go unnoticed.
        let clearAsked = measured.filter { item in
            guard item.benchCase.category == "clear", let verdict = item.question?.verdict else { return false }
            return verdict != .unavailable
        }
        XCTAssertGreaterThanOrEqual(clearAsked.count, 25, "Ordinary typos the model was asked about")
        XCTAssertLessThanOrEqual(
            Double(recorded.missing), 0.05 * Double(recorded.asked),
            "The recording no longer matches the questions (another spell checker?): record it again with testRecordJudgeAnswers"
        )

        let closeChoice = measured.filter { $0.benchCase.category == "ambiguous" && $0.benchCase.table != true }
        let wrongWith = closeChoice.filter { $0.outcome == .wrong }
        let rightWith = closeChoice.filter { $0.outcome == .right }
        let wrongWithout = closeChoice.filter { $0.outcomeWithoutJudge == .wrong }
        XCTAssertLessThanOrEqual(
            wrongWith.count, Self.maxWrongWithJudge,
            "Silently changed to the wrong word with the model: "
                + wrongWith.map { "\($0.benchCase.id) \"\($0.benchCase.typed)\" -> \"\($0.got)\"" }.joined(separator: ", ")
        )
        XCTAssertGreaterThanOrEqual(
            rightWith.count, Self.minRightWithJudge,
            "The model no longer settles the cases it used to settle"
        )
        XCTAssertLessThanOrEqual(
            wrongWithout.count, Self.maxWrongWithoutJudge,
            "Silently changed to the wrong word without a model: "
                + wrongWithout.map { "\($0.benchCase.id) \"\($0.benchCase.typed)\" -> \"\($0.gotWithoutJudge)\"" }.joined(separator: ", ")
        )
        XCTAssertGreaterThanOrEqual(
            closeChoice.filter { $0.outcomeWithoutJudge == .right }.count, Self.minRightWithoutJudge,
            "Without a model, hardly any of these words is corrected any more"
        )

        // The words of the table that stand for two
        let ofTheTable = measured.filter { $0.benchCase.category == "ambiguous" && $0.benchCase.table == true }
        let wrongOfTheTable = ofTheTable.filter { $0.outcome == .wrong }
        XCTAssertLessThanOrEqual(
            wrongOfTheTable.count, Self.maxWrongOfTheTableWithJudge,
            "The table against the sentence: " + wrongOfTheTable.map { "\"\($0.benchCase.before)\($0.benchCase.typed)\" -> \"\($0.got)\"" }.joined(separator: ", ")
        )
        XCTAssertGreaterThanOrEqual(ofTheTable.filter { $0.outcome == .right }.count, Self.minRightOfTheTableWithJudge, "Words of the table")

        // "piece" where the spell checker's first choice is "peace", in two spellings of the typo
        for id in ["amb-001", "amb-003"] {
            let item = try XCTUnwrap(measured.first { $0.benchCase.id == id }, id)
            XCTAssertEqual(item.got, "piece", "\(id): \"\(item.benchCase.before)\(item.benchCase.typed)\" with the model")
            XCTAssertNotEqual(item.gotWithoutJudge, "peace", "\(id): never \"peace\" without the model")
        }
    }

    // MARK: - With the real model (opt-in)

    func testLiveModelOnContextCases() async throws {
        let server = try await LiveModelServer.start(for: self)

        let casesURL = Self.casesURL()
        let cases = try Self.loadCases(from: casesURL)
        let endpoint = server.endpoint
        let judge = ModelWordJudge(scorer: LlamaNextWordScorer(endpoint: { endpoint }))

        // Twice: the first run also looks up the tokens of every word; the second is what typing
        // the same words again costs. Both must keep to the limits.
        let first = Self.measure(cases, judge: judge)
        let second = Self.measure(cases, judge: judge)
        await server.stop()

        var extra: [String] = []
        for (name, run) in [("first run", first), ("second run", second)] {
            let asked = run.compactMap { $0.question ?? $0.confirmation }.filter { $0.verdict != .unavailable }
            let answered = asked.filter { $0.verdict != .gaveUp }.map(\.milliseconds).sorted()
            let confirmed = run.compactMap(\.confirmation).filter { $0.verdict != .unavailable && $0.verdict != .gaveUp }.map(\.milliseconds).sorted()
            let noAnswer = asked.filter { $0.verdict == .gaveUp }
            extra.append(
                "\(name): model asked \(asked.count) times, answered \(answered.count); time for a decision in ms: "
                    + "median \(Self.format(Self.percentile(answered, 0.5))), 95th percentile \(Self.format(Self.percentile(answered, 0.95))), "
                    + "longest \(Self.format(answered.last ?? 0)); gave up (too slow or failed): \(noAnswer.count)"
            )
            extra.append(
                "\(name): of these, words with only one close to them \(confirmed.count): "
                    + "median \(Self.format(Self.percentile(confirmed, 0.5))), 95th percentile \(Self.format(Self.percentile(confirmed, 0.95)))"
            )

            XCTAssertGreaterThan(answered.count, 300 * cases.count / 766, "\(name): the model was hardly asked")
            XCTAssertLessThanOrEqual(
                Self.percentile(answered, 0.95), Self.liveMaxP95Milliseconds,
                "\(name): 95th percentile of the time for a decision"
            )
            XCTAssertLessThanOrEqual(
                asked.map(\.milliseconds).max() ?? 0, Self.liveMaxMilliseconds,
                "\(name): a key press waited longer than the hard limit"
            )
            XCTAssertLessThanOrEqual(noAnswer.count, 2, "\(name): the model did not answer in time")

            let closeChoice = run.filter { $0.benchCase.category == "ambiguous" && $0.benchCase.table != true }
            let wrong = closeChoice.filter { $0.outcome == .wrong }
            XCTAssertLessThanOrEqual(
                Double(wrong.count), Self.liveMaxWrongShare * Double(closeChoice.count),
                "\(name): silently changed to the wrong word: "
                    + wrong.map { "\($0.benchCase.id) \"\($0.benchCase.typed)\" -> \"\($0.got)\"" }.joined(separator: ", ")
            )
        }

        let report = Self.report(
            second,
            title: "Instant typo fixer on \(casesURL.lastPathComponent), live model \(server.modelName)",
            extra: extra
        )
        print(report.summary)
        let reportURL = Self.reportURL(suffix: "-live")
        try Self.write(report, to: reportURL)
        print("Written to \(reportURL.path)")

        // A question the model did not answer in time leaves the word as typed. How often that
        // happens is limited above; it is not a wrong answer of the rule.
        Self.assertClearNamesAndLeaveAlone(second.filter { ($0.question ?? $0.confirmation)?.verdict != .gaveUp })
    }

    /// Asks the real model every question the cases lead to and writes the answers down, so that
    /// `testInstantFixerOnContextCases` can replay them. Run it again when the cases, the model or
    /// the way candidates are chosen change:
    /// `WRITERIGHT_LIVE_TESTS=1 WRITERIGHT_LIVE_MODEL=model.gguf WRITERIGHT_TYPO_BENCH_RECORDING=Tests/WriteRightTests/Fixtures/typo_context_judge_recording_reader.json swift test --disable-keychain --filter testRecordJudgeAnswers`
    func testRecordJudgeAnswers() async throws {
        let target = ProcessInfo.processInfo.environment["WRITERIGHT_TYPO_BENCH_RECORDING"] ?? ""
        try XCTSkipUnless(!target.isEmpty, "Set WRITERIGHT_TYPO_BENCH_RECORDING to the file to write")
        let server = try await LiveModelServer.start(for: self)

        let cases = try Self.loadCases(from: Self.casesURL())
        let endpoint = server.endpoint
        let recorder = RecordingScorer(LlamaNextWordScorer(endpoint: { endpoint }))
        // Every answer is wanted here, however long it takes
        let judge = ModelWordJudge(scorer: recorder, timeLimit: 30, pauseAfterFailure: 0)
        let measured = Self.measure(cases, judge: judge)
        recorder.recordWords(of: measured.compactMap { $0.question ?? $0.confirmation }, deadline: .now() + 600)
        await server.stop()

        XCTAssertEqual(recorder.failures, 0, "The model did not answer every question")
        let recording = JudgeRecording(model: server.modelName, questions: recorder.questions, words: recorder.words)
        try recording.write(to: URL(fileURLWithPath: target))
        print("Recorded \(recording.questions.count) questions to \(target)")
    }

    // MARK: - Shared checks

    private static func checkCases(_ cases: [BenchCase], fileName: String) throws {
        XCTAssertFalse(cases.isEmpty, "No cases in \(fileName)")
        XCTAssertEqual(Set(cases.map(\.id)).count, cases.count, "Case ids must be unique")
        for item in cases {
            XCTAssertTrue(categories.contains(item.category), "\(item.id): unknown category \(item.category)")
            if item.category == "name" {
                XCTAssertEqual(
                    item.expected?.lowercased(), item.typed,
                    "\(item.id): a name case is the name typed without its capital"
                )
                XCTAssertNotEqual(item.expected, item.typed, "\(item.id): the expected name has a capital")
            }
            XCTAssertEqual(
                item.expected == nil, ["leave alone", "rare word"].contains(item.category),
                "\(item.id): only \"leave alone\" and \"rare word\" cases have no expected word"
            )
        }
        // No fixed answer per typo may pass: every ambiguous typo asks for two words or more
        let meanings = Dictionary(grouping: cases.filter { $0.category == "ambiguous" }, by: \.typed)
        for (typed, items) in meanings {
            XCTAssertGreaterThanOrEqual(
                Set(items.compactMap(\.expected)).count, 2,
                "\"\(typed)\" needs sentences for at least two different words"
            )
        }
    }

    /// What held before the fixer read the sentence has to keep holding, with and without a model.
    private static func assertClearNamesAndLeaveAlone(_ measured: [Measured]) {
        for (with, outcome) in [("with", \Measured.outcome), ("without", \.outcomeWithoutJudge)] {
            let left = measured.filter { $0.benchCase.asserted != false && $0.benchCase.category == "clear" && $0[keyPath: outcome] == .unchanged }
            XCTAssertLessThanOrEqual(
                left.count, maxClearLeftAsTyped, "left as typed \(with) the model: " + left.map { "\($0.benchCase.id) \($0.benchCase.typed)" }.joined(separator: ", ")
            )
            let ofTheTable = left.filter { $0.benchCase.table == true }
            XCTAssertLessThanOrEqual(
                ofTheTable.count, maxTableSlipsLeftAsTyped,
                "left as typed \(with) the model, though they stand in the table: " + ofTheTable.map(\.benchCase.typed).joined(separator: ", ")
            )
        }
        for item in measured where item.benchCase.asserted != false {
            let benchCase = item.benchCase
            let sentence = "\"\(benchCase.before)\(benchCase.typed)\""
            switch benchCase.category {
            case "clear":
                XCTAssertNotEqual(
                    item.outcome, .wrong,
                    "\(benchCase.id): \(sentence) should become \"\(benchCase.expected ?? "")\", got \"\(item.got)\""
                )
                XCTAssertNotEqual(
                    item.outcomeWithoutJudge, .wrong,
                    "\(benchCase.id): \(sentence) should become \"\(benchCase.expected ?? "")\" without a model, got \"\(item.gotWithoutJudge)\""
                )
            case "name":
                XCTAssertNotEqual(
                    item.outcome, .wrong,
                    "\(benchCase.id): the name in \(sentence) must not become another word, got \"\(item.got)\""
                )
                XCTAssertNotEqual(
                    item.outcomeWithoutJudge, .wrong,
                    "\(benchCase.id): the name in \(sentence) must not become another word without a model, got \"\(item.gotWithoutJudge)\""
                )
            case "rare word":
                break // counted
            case "leave alone":
                XCTAssertEqual(item.outcome, .right, "\(benchCase.id): \"\(benchCase.typed)\" in \(sentence) must not be changed, got \"\(item.got)\"")
                XCTAssertEqual(
                    item.outcomeWithoutJudge, .right,
                    "\(benchCase.id): \"\(benchCase.typed)\" in \(sentence) must not be changed without a model, got \"\(item.gotWithoutJudge)\""
                )
            default:
                break
            }
        }
    }

    // MARK: - Files

    private static let builtInCasesURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("Fixtures/typo_context_cases.json")

    private static func casesURL() -> URL {
        if let path = ProcessInfo.processInfo.environment["WRITERIGHT_TYPO_BENCH_CASES"], !path.isEmpty {
            return URL(fileURLWithPath: path)
        }
        return builtInCasesURL
    }

    static func recordingURL(_ model: MeasuredModel = .small) -> URL {
        if let path = ProcessInfo.processInfo.environment["WRITERIGHT_TYPO_BENCH_RECORDING"], !path.isEmpty {
            return URL(fileURLWithPath: path)
        }
        return URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/typo_context_judge_recording\(model == .small ? "" : "_\(model.rawValue)").json")
    }

    private static func reportURL(suffix: String) -> URL {
        if let path = ProcessInfo.processInfo.environment["WRITERIGHT_TYPO_BENCH_REPORT"], !path.isEmpty {
            let url = URL(fileURLWithPath: path)
            guard !suffix.isEmpty else { return url }
            let name = url.deletingPathExtension().lastPathComponent + suffix
            let renamed = url.deletingLastPathComponent().appendingPathComponent(name)
            return url.pathExtension.isEmpty ? renamed : renamed.appendingPathExtension(url.pathExtension)
        }
        return URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // WriteRightTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // package root
            .appendingPathComponent(".build/typo-context-benchmark\(suffix).txt")
    }

    static func loadCases(from url: URL) throws -> [BenchCase] {
        try JSONDecoder().decode(CaseFile.self, from: Data(contentsOf: url)).cases
    }

    private static func write(_ report: (summary: String, perCase: String), to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try (report.summary + "\n" + report.perCase).write(to: url, atomically: true, encoding: .utf8)
    }

    // MARK: - Report

    private static func percentile(_ sorted: [Double], _ share: Double) -> Double {
        guard !sorted.isEmpty else { return 0 }
        let index = Int((Double(sorted.count) * share).rounded(.up)) - 1
        return sorted[min(sorted.count - 1, max(0, index))]
    }

    private static func format(_ value: Double) -> String {
        String(format: "%.1f", value)
    }

    private static func report(
        _ measured: [Measured],
        title: String,
        extra: [String]
    ) -> (summary: String, perCase: String) {
        func pad(_ text: String, _ width: Int) -> String {
            text.count >= width ? text : String(repeating: " ", count: width - text.count) + text
        }
        func label(_ text: String, _ width: Int) -> String {
            text.count >= width ? text : text + String(repeating: " ", count: width - text.count)
        }
        func share(_ part: Int, _ whole: Int) -> String {
            whole == 0 ? "-" : String(format: "%.1f%%", 100.0 * Double(part) / Double(whole))
        }
        func row(_ name: String, _ outcomes: [Outcome], leaveAlone: Bool = false) -> String {
            let right = outcomes.filter { $0 == .right }.count
            let wrong = outcomes.filter { $0 == .wrong }.count
            let unchanged = outcomes.filter { $0 == .unchanged }.count
            return label(name, 30) + pad("\(outcomes.count)", 6) + pad("\(right)", 7) + pad("\(wrong)", 7)
                + pad(leaveAlone ? "-" : "\(unchanged)", 11)
                + pad(share(wrong, outcomes.count), 9)
        }
        func table(_ heading: String, _ pick: (Measured) -> Outcome) -> [String] {
            var lines = ["", heading]
            lines.append(label("category", 30) + pad("cases", 6) + pad("right", 7) + pad("wrong", 7)
                + pad("unchanged", 11) + pad("wrong %", 9))
            for category in categories {
                let items = measured.filter { $0.benchCase.category == category }
                lines.append(row(category, items.map(pick), leaveAlone: ["leave alone", "rare word"].contains(category)))
            }
            let ambiguous = measured.filter { $0.benchCase.category == "ambiguous" }
            if !ambiguous.isEmpty {
                lines.append("ambiguous, by who decides")
                lines.append(row("  hand-made table", ambiguous.filter { $0.benchCase.table == true }.map(pick)))
                lines.append(row("  choice between close words", ambiguous.filter { $0.benchCase.table != true }.map(pick)))
                lines.append("ambiguous, by how the typed word differs from the one meant")
                for slip in ["swap", "missing", "doubled", "neighbour", "phonetic", "other"] {
                    let items = ambiguous.filter { ($0.benchCase.slip ?? "other") == slip }
                    if !items.isEmpty { lines.append(row("  \(slip)", items.map(pick))) }
                }
            }
            return lines
        }

        var lines: [String] = []
        lines.append("\(title): \(measured.count) cases")
        lines.append("right = the word that was meant, wrong = silently changed to another word,")
        lines.append("unchanged = left as typed. For \"leave alone\", right means left as typed; for \"name\",")
        lines.append("right means the name got its capital, and unchanged is as good.")
        lines += table("With the model as judge", { $0.outcome })
        lines += table("Without a model", { $0.outcomeWithoutJudge })

        let asked = measured.compactMap(\.question)
        if !asked.isEmpty {
            let sure = asked.filter { if case .sure = $0.verdict { return true } else { return false } }.count
            let likely = asked.filter { if case .likely = $0.verdict { return true } else { return false } }
            let likelyTaken = measured.filter { item in
                guard case .likely(let word)? = item.question?.verdict else { return false }
                return item.got == word
            }.count
            let notSure = asked.filter { $0.verdict == .notSure }.count
            let gaveUp = asked.filter { $0.verdict == .gaveUp }.count
            lines.append("")
            lines.append("The judge was asked in \(asked.count) cases: sure \(sure), likely \(likely.count) "
                + "(taken in \(likelyTaken): the spell checker's first guess said the same), not sure \(notSure), "
                + "gave up \(gaveUp) (too slow, failed, or not in the recording), "
                + "not asked \(asked.count - sure - likely.count - notSure - gaveUp) (too few words in front)")
        }
        if !extra.isEmpty {
            lines.append("")
            lines += extra
        }

        let notAsserted = measured.filter { $0.benchCase.asserted == false }
        if !notAsserted.isEmpty {
            lines.append("")
            lines.append("Known not to come out right when the cases were written, counted above but not asserted: \(notAsserted.count)")
            for item in notAsserted {
                let sentence = "\(item.benchCase.id) \"\(item.benchCase.before)\(item.benchCase.typed)\""
                switch item.outcome {
                case .right: lines.append("  right now: \(sentence)")
                case .unchanged: lines.append("  left as typed: \(sentence)")
                case .wrong: lines.append("  still wrong: \(sentence) -> \"\(item.got)\"")
                }
            }
        }

        var detail: [String] = []
        detail.append("Per case (tab-separated): id, category, outcome with the model, outcome without, sentence as typed, "
            + "expected, got with the model, got without, the judge's answer, the words it was asked about")
        for item in measured {
            let benchCase = item.benchCase
            let verdict: String
            switch item.question?.verdict {
            case .sure(let word)?: verdict = "sure: \(word)"
            case .likely(let word)?: verdict = "likely: \(word)"
            case .notSure?: verdict = "not sure"
            case .gaveUp?: verdict = "gave up"
            case .unavailable?: verdict = "not asked"
            case nil: verdict = "-"
            }
            detail.append([
                benchCase.id,
                benchCase.category,
                item.outcome.rawValue,
                item.outcomeWithoutJudge.rawValue,
                benchCase.before + benchCase.typed,
                benchCase.expected ?? "(leave alone)",
                item.got,
                item.gotWithoutJudge,
                verdict,
                item.question?.candidates.joined(separator: " | ") ?? ""
            ].joined(separator: "\t"))
        }
        return (lines.joined(separator: "\n") + "\n", detail.joined(separator: "\n") + "\n")
    }
}
