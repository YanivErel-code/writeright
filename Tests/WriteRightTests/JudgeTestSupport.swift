import Foundation
import XCTest
@testable import WriteRightCore

/// Stands between the typo fixer and a judge and notes what was asked, what was answered and how
/// long it took.
final class JudgeProbe: WordChoiceJudge {
    struct Asked {
        let candidates: [String]
        let textBefore: String
        /// Nil when it was settled that it was a slip.
        let typed: String?
        let verdict: WordChoiceVerdict
        let milliseconds: Double
    }

    private let judge: WordChoiceJudge
    private(set) var all: [Asked] = []
    /// What was asked about words with only one close to them.
    private(set) var confirmed: [Asked] = []
    /// The latest question; set it to nil before a call to see whether that call asked.
    var last: Asked?

    init(_ judge: WordChoiceJudge) {
        self.judge = judge
    }

    func forgetAll() {
        all = []
        confirmed = []
        last = nil
    }

    func choose(among candidates: [String], after textBefore: String, insteadOf typed: String?) -> WordChoiceVerdict {
        let asked = time(candidates, textBefore, typed) { judge.choose(among: candidates, after: textBefore, insteadOf: typed) }
        all.append(asked)
        last = asked
        return asked.verdict
    }

    func confirm(_ word: String, after textBefore: String, insteadOf typed: String) -> WordChoiceVerdict {
        let asked = time([word], textBefore, typed) { judge.confirm(word, after: textBefore, insteadOf: typed) }
        confirmed.append(asked)
        return asked.verdict
    }

    private func time(_ candidates: [String], _ textBefore: String, _ typed: String?, _ ask: () -> WordChoiceVerdict) -> Asked {
        let start = DispatchTime.now().uptimeNanoseconds
        let verdict = ask()
        let milliseconds = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
        return Asked(candidates: candidates, textBefore: textBefore, typed: typed, verdict: verdict, milliseconds: milliseconds)
    }
}

/// A judge that gives the answers a test wrote down for it.
final class ScriptedJudge: WordChoiceJudge {
    var answer: (_ candidates: [String], _ textBefore: String) -> WordChoiceVerdict
    /// For a word with only one close to it. Nobody is asked about those unless a test says so.
    var confirmation: (_ word: String, _ textBefore: String, _ typed: String) -> WordChoiceVerdict

    init(
        confirm: @escaping (_ word: String, _ textBefore: String, _ typed: String) -> WordChoiceVerdict = { _, _, _ in .unavailable },
        _ answer: @escaping (_ candidates: [String], _ textBefore: String) -> WordChoiceVerdict
    ) {
        self.answer = answer
        confirmation = confirm
    }

    func choose(among candidates: [String], after textBefore: String, insteadOf typed: String?) -> WordChoiceVerdict {
        answer(candidates, textBefore)
    }

    func confirm(_ word: String, after textBefore: String, insteadOf typed: String) -> WordChoiceVerdict {
        confirmation(word, textBefore, typed)
    }
}

/// The local model's answers to a set of questions, written down once so that tests can replay
/// them without a server. What is kept is what the model said (how probable each candidate is),
/// not what was concluded from it: the conclusion is drawn again by the code under test.
struct JudgeRecording {
    struct Question {
        let text: String
        let scores: [NextWordScore]
        /// For every candidate of several tokens: see `NextWordScoring.restOfWordLogProbability`.
        let restOfWord: [String: Double]
    }

    var model: String
    var questions: [Question]
    /// How probable a whole word is after a text (`NextWordScoring.wordLogProbability`), by `key`. Empty for a
    /// model that is not asked about that.
    var words: [String: Double] = [:]

    static func key(text: String, candidates: [String]) -> String {
        text + "\u{1}" + candidates.joined(separator: "\u{1}")
    }

    static func load(from url: URL) throws -> JudgeRecording {
        let root = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any] ?? [:]
        let questions = (root["questions"] as? [[String: Any]] ?? []).compactMap { entry -> Question? in
            guard let text = entry["text"] as? String,
                  let candidates = entry["candidates"] as? [[String: Any]]
            else { return nil }
            let scores = candidates.compactMap { candidate -> NextWordScore? in
                guard let word = candidate["word"] as? String,
                      let token = (candidate["token"] as? NSNumber)?.intValue,
                      let tokens = (candidate["tokens"] as? NSNumber)?.intValue
                else { return nil }
                // null stands for "no measurable probability at all"
                let logp = (candidate["logp"] as? NSNumber)?.doubleValue ?? -.infinity
                return NextWordScore(word: word, firstToken: token, tokenCount: tokens, firstTokenLogProbability: logp)
            }
            guard scores.count == candidates.count else { return nil }
            let rest = (entry["rest"] as? [String: NSNumber] ?? [:]).mapValues(\.doubleValue)
            return Question(text: text, scores: scores, restOfWord: rest)
        }
        var words: [String: Double] = [:]
        for entry in root["words"] as? [[String: Any]] ?? [] {
            guard let text = entry["text"] as? String, let values = entry["logp"] as? [String: NSNumber] else { continue }
            for (word, value) in values { words[key(text: text, candidates: [word])] = value.doubleValue }
        }
        return JudgeRecording(model: root["model"] as? String ?? "", questions: questions, words: words)
    }

    /// One question per line, so that a change to the recording reads as a change to those lines.
    func write(to url: URL) throws {
        // Four decimals are far more than the rule needs. NSDecimalNumber keeps them as written
        // ("-9.7372", where a Double would be printed as "-9.7371999999999996").
        func rounded(_ value: Double) -> NSDecimalNumber {
            NSDecimalNumber(string: String(format: "%.4f", locale: Locale(identifier: "en_US_POSIX"), value))
        }
        func line(_ object: Any) throws -> String {
            String(decoding: try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]), as: UTF8.self)
        }
        var lines: [String] = []
        for question in questions {
            let candidates: [[String: Any]] = question.scores.map { score in
                [
                    "word": score.word,
                    "token": score.firstToken,
                    "tokens": score.tokenCount,
                    "logp": score.firstTokenLogProbability.isFinite ? rounded(score.firstTokenLogProbability) : NSNull()
                ]
            }
            lines.append("  " + (try line([
                "text": question.text,
                "candidates": candidates,
                "rest": question.restOfWord.mapValues(rounded)
            ])))
        }
        // By text, so that a text stands there once
        var byText: [String: [String: NSDecimalNumber]] = [:]
        for (key, value) in words {
            let parts = key.components(separatedBy: "\u{1}")
            byText[parts[0], default: [:]][parts[1]] = rounded(value)
        }
        let wordLines = try byText.sorted { $0.key < $1.key }.map { "  " + (try line(["text": $0.key, "logp": $0.value] as [String: Any])) }
        let about = "Answers of the local model to the questions the instant typo fixer asks on the cases in "
            + "typo_context_cases.json, replayed by TypoContextBenchmarkTests. text: the sentence in front of the "
            + "word; candidates: the words asked about, each with its first token, its number of tokens and the "
            + "natural logarithm of that token's probability relative to the others (null: none measurable); "
            + "rest: for a candidate of several tokens, the logarithm of the probability of the rest of the word. "
            + (words.isEmpty ? "" : "words: the logarithm of the probability of a whole word behind a text, among everything that "
                + "could stand there. ")
            + "Written by testRecordJudgeAnswers."
        let text = "{\n \"about\": \(try line([about]).dropFirst().dropLast()),\n"
            + " \"model\": \(try line([model]).dropFirst().dropLast()),\n"
            + " \"questions\": [\n" + lines.joined(separator: ",\n") + "\n ]"
            + (words.isEmpty ? "" : ",\n \"words\": [\n" + wordLines.joined(separator: ",\n") + "\n ]") + "\n}\n"
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }
}

/// Replays a recording. A question it does not hold gets no answer, as from a server that is down.
final class RecordedScorer: NextWordScoring {
    private var byKey: [String: JudgeRecording.Question] = [:]
    private(set) var asked = 0
    private(set) var missing = 0
    private let words: [String: Double]
    private(set) var wordsAsked = 0
    private(set) var wordsMissing = 0
    let asking: WordAsking

    var isReady: Bool { true }

    init(_ recording: JudgeRecording, asking: WordAsking = .plain) {
        self.asking = asking
        words = recording.words
        for question in recording.questions {
            byKey[JudgeRecording.key(text: question.text, candidates: question.scores.map(\.word))] = question
        }
    }

    func firstTokenScores(of candidates: [String], after textBefore: String, deadline: DispatchTime) -> [NextWordScore]? {
        asked += 1
        guard let question = byKey[JudgeRecording.key(text: textBefore, candidates: candidates)] else {
            missing += 1
            return nil
        }
        return question.scores
    }

    func restOfWordLogProbability(of candidate: String, after textBefore: String, deadline: DispatchTime) -> Double? {
        byKey.values.first { $0.text == textBefore && $0.restOfWord[candidate] != nil }?.restOfWord[candidate]
    }

    func wordLogProbability(of word: String, after textBefore: String, deadline: DispatchTime) -> Double? {
        wordsAsked += 1
        let value = words[JudgeRecording.key(text: textBefore, candidates: [word])]
        if value == nil { wordsMissing += 1 }
        return value
    }
}

/// Passes every question on to a real scorer and keeps the answers, including the rest-of-word
/// probability of every candidate of several tokens, whether the rule would ask for it or not.
final class RecordingScorer: NextWordScoring {
    private let scorer: NextWordScoring
    private(set) var questions: [JudgeRecording.Question] = []
    /// See `JudgeRecording.words`.
    private(set) var words: [String: Double] = [:]
    private(set) var failures = 0
    private var seen: Set<String> = []

    var isReady: Bool { scorer.isReady }
    var asking: WordAsking { scorer.asking }

    init(_ scorer: NextWordScoring) {
        self.scorer = scorer
    }

    func firstTokenScores(of candidates: [String], after textBefore: String, deadline: DispatchTime) -> [NextWordScore]? {
        guard let scores = scorer.firstTokenScores(of: candidates, after: textBefore, deadline: deadline) else {
            failures += 1
            return nil
        }
        var rest: [String: Double] = [:]
        for score in scores where score.tokenCount > 1 {
            guard let value = scorer.restOfWordLogProbability(of: score.word, after: textBefore, deadline: deadline) else {
                failures += 1
                return nil
            }
            rest[score.word] = value
        }
        if seen.insert(JudgeRecording.key(text: textBefore, candidates: candidates)).inserted {
            questions.append(JudgeRecording.Question(text: textBefore, scores: scores, restOfWord: rest))
        }
        return scores
    }

    func restOfWordLogProbability(of candidate: String, after textBefore: String, deadline: DispatchTime) -> Double? {
        scorer.restOfWordLogProbability(of: candidate, after: textBefore, deadline: deadline)
    }

    func wordLogProbability(of word: String, after textBefore: String, deadline: DispatchTime) -> Double? {
        let value = scorer.wordLogProbability(of: word, after: textBefore, deadline: deadline)
        if let value { words[JudgeRecording.key(text: textBefore, candidates: [word])] = value } else { failures += 1 }
        return value
    }

    /// Everything that could be asked about these words, also what the rule of today does not ask, so that
    /// the recording can be replayed with another one.
    func recordWords(of asked: [JudgeProbe.Asked], deadline: DispatchTime) {
        for question in asked where question.verdict != .unavailable {
            for word in question.candidates + [question.typed].compactMap({ $0 })
            where words[JudgeRecording.key(text: question.textBefore, candidates: [word])] == nil {
                _ = wordLogProbability(of: word, after: question.textBefore, deadline: deadline)
            }
        }
    }
}

/// The folder in which a test's own server manager keeps its state (the file with the server's
/// process number). Never the app's folder, and never left behind.
///
/// `WRITERIGHT_TEST_STATE_DIR` names the folder to make it in; without it, the system's folder
/// for temporary files.
final class TestStateFolder {
    static let environmentKey = "WRITERIGHT_TEST_STATE_DIR"

    let path: String

    init(named name: String, environment: [String: String] = ProcessInfo.processInfo.environment) {
        let chosen = environment[Self.environmentKey].flatMap { $0.isEmpty ? nil : $0 }
        let parent = chosen ?? NSTemporaryDirectory()
        path = (parent as NSString).appendingPathComponent("\(name)-\(ProcessInfo.processInfo.processIdentifier)")
    }

    func remove() {
        try? FileManager.default.removeItem(atPath: path)
    }
}

/// Which llama-server a live test starts. `WRITERIGHT_LIVE_SERVER` names one, for instance
/// `Contents/Runtime/llama-server` inside a packaged app, to test the runtime that is shipped.
/// Without it the server manager chooses as it does in a development build.
enum LiveTestRuntime {
    static let environmentKey = "WRITERIGHT_LIVE_SERVER"

    static func binaryPath(environment: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        environment[environmentKey].flatMap { $0.isEmpty ? nil : $0 }
    }
}

/// A model server of its own for a live test: the app's server manager, started with the app's own
/// arguments on a port next to the app's, so a running WriteRight is never touched. Stopped when
/// the test ends, however it ends, and its state folder is removed.
final class LiveModelServer {
    let endpoint: LlamaNextWordScorer.Endpoint
    let modelName: String
    private let manager: LlamaServerManager

    /// `WRITERIGHT_LIVE_PORT` names another one, for a Mac on which that port is in use.
    static let port = ProcessInfo.processInfo.environment["WRITERIGHT_LIVE_PORT"].flatMap(Int.init)
        ?? AppSettings.defaultServerPort + 1

    /// Which model of WriteRight the file is. `WRITERIGHT_LIVE_AS` (`larger`, `small`, `reader`, `largeReader`, `compactReader`) says so for
    /// one that was not measured yet, and without it the file does.
    static func measuredModel(environment: [String: String] = ProcessInfo.processInfo.environment) -> MeasuredModel? {
        environment["WRITERIGHT_LIVE_AS"].flatMap(MeasuredModel.init(rawValue:)) ?? MeasuredModel.recognise(atPath: modelPath(environment))
    }

    /// The address for questions about single words, asked as this model is asked; nil for one that is not.
    static func wordJudge(at server: LlamaNextWordScorer.Endpoint) -> LlamaNextWordScorer.Endpoint? {
        LlamaServerManager.wordAsking(path: modelPath(ProcessInfo.processInfo.environment), measured: measuredModel())
            .map { LlamaNextWordScorer.Endpoint(port: server.port, apiKey: server.apiKey, asking: $0) }
    }

    static func modelPath(_ environment: [String: String] = ProcessInfo.processInfo.environment) -> String {
        environment["WRITERIGHT_LIVE_MODEL"].flatMap { $0.isEmpty ? nil : $0 } ?? AppSettings.defaultModelPath
    }

    /// What the server computes on.
    @MainActor var device: ComputeDevice { manager.device }

    private init(manager: LlamaServerManager, endpoint: LlamaNextWordScorer.Endpoint, modelName: String) {
        self.manager = manager
        self.endpoint = endpoint
        self.modelName = modelName
    }

    /// - Parameters:
    ///   - asksAboutWords: the test asks the way the typo fixer does, which not every model was measured for.
    ///   - isKnown: false starts the server as if nobody knew the model, so without guessing ahead.
    ///   - binaryPath: another program in the place of llama-server.
    static func start(
        for testCase: XCTestCase, port: Int = port, asksAboutWords: Bool = true, isKnown: Bool = true, binaryPath: String? = nil
    ) async throws -> LiveModelServer {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(
            environment["WRITERIGHT_LIVE_TESTS"] == "1",
            "Live model tests are opt-in: run WRITERIGHT_LIVE_TESTS=1 swift test"
        )
        let modelPath = modelPath(environment), measured = measuredModel(environment: environment)
        try XCTSkipUnless(FileManager.default.fileExists(atPath: modelPath), "No GGUF model found at \(modelPath)")
        try XCTSkipUnless(
            !asksAboutWords || LlamaServerManager.isMeasuredJudgeModel(path: modelPath, measured: measured),
            "The confidence rule was not measured on \(modelPath)"
        )
        // Only ever this port: if it is taken, do not let the manager pick another one. A server
        // that was stopped a moment ago (the live test before this one) keeps its port busy for
        // up to half a minute, so give it that long before giving up.
        var portIsFree = false
        for attempt in 0..<40 {
            if LlamaServerManager.availableLoopbackPort(preferred: port) == port {
                portIsFree = true
                break
            }
            if attempt < 39 { try await Task.sleep(nanoseconds: 1_000_000_000) }
        }
        try XCTSkipUnless(portIsFree, "Port \(port) is in use")
        let stateFolder = TestStateFolder(named: "writeright-live-test-\(port)")
        let manager = await MainActor.run {
            let manager = LlamaServerManager(
                port: port,
                modelPath: modelPath,
                binaryPath: binaryPath ?? LiveTestRuntime.binaryPath(environment: environment),
                stateDirectory: stateFolder.path
            )
            manager.recognise = { _ in isKnown ? measured : nil }
            return manager
        }
        let binaryPath = await MainActor.run { manager.binaryPath }
        try XCTSkipUnless(FileManager.default.isExecutableFile(atPath: binaryPath), "llama-server not found at \(binaryPath)")

        // Stopping removes the file in the folder, and then the folder goes too
        testCase.addTeardownBlock {
            await MainActor.run { manager.stop() }
            stateFolder.remove()
        }
        await manager.ensureRunning()
        // The address the app itself would use for these questions
        let (status, runningPort, address) = await MainActor.run {
            let own = manager.isServing ? LlamaNextWordScorer.Endpoint(port: manager.port, apiKey: manager.apiKey) : nil
            return (manager.state.statusText, manager.port, asksAboutWords ? manager.wordJudgeEndpoint : own)
        }
        guard let address, runningPort == port, address.port == port else {
            await MainActor.run { manager.stop() }
            throw XCTSkip("The model server did not start on 127.0.0.1:\(port): \(status)")
        }
        return LiveModelServer(
            manager: manager,
            endpoint: address,
            modelName: (modelPath as NSString).lastPathComponent
        )
    }

    func stop() async {
        await MainActor.run { manager.stop() }
    }
}
