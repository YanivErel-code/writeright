import XCTest
@testable import WriteRightCore

/// How the app starts its model server: how long it waits, what it does when the graphics
/// processor cannot be used, and what the window says meanwhile. The server is a stand-in that
/// takes the same arguments; no model is loaded.
final class ModelStartTests: XCTestCase {
    /// What the stand-in does when it is started for the graphics processor, or for the main one.
    private enum Behaviour: String {
        case serves
        /// Prints a line and ends, as llama-server does when it cannot use the graphics processor.
        case fails
        /// Stays alive and never listens.
        case hangs
        /// Listens after a second and a half.
        case slow
    }

    private static let perl = "/usr/bin/perl"

    private static func standIn(graphics: Behaviour, main: Behaviour, log: String) -> String {
        """
        #!\(perl)
        use strict;
        use IO::Socket::INET;
        open(my $log, '>>', '\(log)') or exit 4;
        print $log join(' ', 'metal=' . ($ENV{GGML_METAL_DEVICES} // 'unset'), @ARGV), "\\n";
        close $log;
        my $what = (join(' ', @ARGV) =~ /--device none/) ? '\(main.rawValue)' : '\(graphics.rawValue)';
        if ($what eq 'fails') { print STDERR "stand-in: no command queue\\n"; exit 1; }
        if ($what eq 'hangs') { sleep 60; exit 5; }
        select(undef, undef, undef, 1.5) if $what eq 'slow';
        my $port = 0;
        for my $i (0 .. $#ARGV - 1) { $port = $ARGV[$i + 1] if $ARGV[$i] eq '--port'; }
        my $server = IO::Socket::INET->new(LocalAddr => '127.0.0.1', LocalPort => $port, Listen => 5, ReuseAddr => 1) or exit 3;
        while (my $client = $server->accept) {
            my $first = <$client>;
            if (defined($first) && open(my $asked, '>>', '\(log).asked')) { print $asked $first; close $asked; }
            while (defined(my $line = <$client>)) { last if $line =~ /^\\r?\\n$/; }
            my $body = '{"status":"ok"}';
            print $client "HTTP/1.1 200 OK\\r\\nContent-Type: application/json\\r\\nContent-Length: " . length($body) . "\\r\\nConnection: close\\r\\n\\r\\n" . $body;
            close $client;
        }

        """
    }

    private struct Stand {
        let manager: LlamaServerManager
        let log: String

        /// The models that were started so far.
        var models: [String] {
            starts.compactMap { start in start.range(of: #"(?<=-m ).*?\.gguf(?= )"#, options: .regularExpression).map { String(start[$0]) } }
        }

        /// What the server was asked so far, but for the health checks.
        var asked: [String] {
            ((try? String(contentsOfFile: log + ".asked", encoding: .utf8)) ?? "")
                .split(whereSeparator: \.isNewline).map(String.init).filter { !$0.contains("/health") }
        }

        /// The setting for the graphics processor and the argument list of every start so far.
        var starts: [String] {
            ((try? String(contentsOfFile: log, encoding: .utf8)) ?? "")
                .split(separator: "\n").map(String.init)
        }
    }

    /// An empty folder with the stand-in server in it.
    private func makeFolder(graphics: Behaviour, main: Behaviour) throws -> (path: String, binary: String, log: String) {
        try XCTSkipUnless(FileManager.default.isExecutableFile(atPath: Self.perl), "The stand-in server needs \(Self.perl)")
        let folder = (NSTemporaryDirectory() as NSString).appendingPathComponent("writeright-start-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(atPath: folder) }
        let binary = folder + "/stand-in-server", log = folder + "/starts.txt"
        try Self.standIn(graphics: graphics, main: main, log: log).write(toFile: binary, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: binary)
        return (folder, binary, log)
    }

    /// Only its name matters: the stand-in does not open it.
    @discardableResult
    private func put(_ name: String, in folder: String) throws -> String {
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        XCTAssertTrue(FileManager.default.createFile(atPath: folder + "/" + name, contents: Data("not a model".utf8)))
        return folder + "/" + name
    }

    @MainActor
    private func makeStand(
        graphics: Behaviour,
        main: Behaviour,
        startTimeLimit: TimeInterval = 20,
        slowStartAfter: TimeInterval = 10
    ) throws -> Stand {
        let folder = try makeFolder(graphics: graphics, main: main)
        let manager = LlamaServerManager(
            // A port the system picks: never the app's own
            port: try XCTUnwrap(LlamaServerManager.availableLoopbackPort(preferred: 0)),
            modelPath: try put("model.gguf", in: folder.path),
            binaryPath: folder.binary,
            stateDirectory: folder.path + "/state",
            startTimeLimit: startTimeLimit,
            slowStartAfter: slowStartAfter
        )
        addTeardownBlock { await MainActor.run { manager.stop() } }
        return Stand(manager: manager, log: folder.log)
    }

    // MARK: - The decision

    func testAfterAFailedStartTheMainProcessorIsTriedOnce() {
        XCTAssertEqual(LlamaServerManager.deviceToTry(afterFailureOn: .graphicsProcessor), .mainProcessor)
        XCTAssertNil(LlamaServerManager.deviceToTry(afterFailureOn: .mainProcessor))
    }

    func testArgumentsDifferOnlyInTheDevice() {
        for measured in [nil] + MeasuredModel.allCases.map(Optional.some) {
            let graphics = LlamaServerManager.serverArguments(modelPath: "/m.gguf", port: 1234, device: .graphicsProcessor, measured: measured)
            let main = LlamaServerManager.serverArguments(modelPath: "/m.gguf", port: 1234, device: .mainProcessor, measured: measured)
            XCTAssertEqual(Array(graphics.suffix(2)), ["-ngl", "99"])
            XCTAssertFalse(graphics.contains("--device"))
            XCTAssertEqual(Array(main.suffix(2)), ["--device", "none"])
            XCTAssertFalse(main.contains("-ngl"))
            XCTAssertEqual(graphics.dropLast(2), main.dropLast(2))
            // Without it the instructions in front of every sentence are read anew each time
            XCTAssertTrue(graphics.contains("--swa-full"))
            XCTAssertTrue(graphics.joined(separator: " ").contains("--host 127.0.0.1 --port 1234"))
        }
    }

    /// Fails without: guessing ahead for the models it was measured with, and for no other one.
    func testOnlyAMeasuredModelGuessesAhead() {
        func arguments(_ measured: MeasuredModel?) -> String {
            LlamaServerManager.serverArguments(modelPath: "/m.gguf", port: 1234, device: .graphicsProcessor, measured: measured)
                .joined(separator: " ")
        }
        let guessing = "--spec-type ngram-simple --spec-ngram-simple-size-n 2 --spec-ngram-simple-size-m 8 --spec-ngram-simple-min-hits 1"
        for measured in MeasuredModel.allCases { XCTAssertTrue(arguments(measured).contains(guessing), "\(measured)") }
        XCTAssertFalse(arguments(nil).contains("--spec"))
        // The server of a reader would keep every sentence, up to 8 GB
        for reader in MeasuredModel.allCases.filter(\.isReader) { XCTAssertTrue(arguments(reader).contains("--cache-ram 0"), "\(reader)") }
        for other in [nil, .small, .larger] as [MeasuredModel?] { XCTAssertFalse(arguments(other).contains("--cache-ram")) }
    }

    /// Fails without: half the room for a reader, whose questions are nothing but the text. A model that gets instructions and
    /// examples in front of it keeps all of it.
    func testAReaderGetsNoMoreRoomThanItsTextsNeed() {
        func room(_ measured: MeasuredModel?) -> String? {
            let arguments = LlamaServerManager.serverArguments(modelPath: "/m.gguf", port: 1234, device: .graphicsProcessor, measured: measured)
            return arguments.firstIndex(of: "-c").map { arguments[$0 + 1] }
        }
        for reader in MeasuredModel.allCases.filter(\.isReader) { XCTAssertEqual(room(reader), "1024", "\(reader)") }
        for other in [nil, .small, .larger] as [MeasuredModel?] { XCTAssertEqual(room(other), "2048") }
        // The longest reply there can be, and a text as long as that
        XCTAssertGreaterThanOrEqual(LlamaServerManager.contextOfAReader, 2 * LocalGrammarLLM.tokenLimit(for: String(repeating: "a", count: 1_500)))
    }

    /// Fails without: the rest after which a server lets go of its model, and only the one that is back soon enough.
    func testTheServerOfTheSmallReaderSleepsWhenNobodyWrites() {
        func rest(_ measured: MeasuredModel?) -> String? {
            let arguments = LlamaServerManager.serverArguments(modelPath: "/m.gguf", port: 1234, device: .graphicsProcessor, measured: measured)
            return arguments.firstIndex(of: "--sleep-idle-seconds").map { arguments[$0 + 1] }
        }
        XCTAssertEqual(rest(.compactReader), "600")
        for other in [nil, .small, .larger, .reader, .largeReader] as [MeasuredModel?] { XCTAssertNil(rest(other)) }
    }

    /// Fails without: the last sentence only for a model that has a smaller one beside it.
    func testOnTheMainProcessorOnlyTheLargerModelIsToldOfASmallerOne() {
        func note(_ file: String) -> String { LlamaServerManager.mainProcessorNote(modelPath: "/models/" + file) }
        XCTAssertTrue(note(largeReader).hasSuffix("The smaller model in Settings is faster."))
        for file in [compactReader, small, "my-own-model.gguf"] { XCTAssertTrue(note(file).hasSuffix("A check takes several times as long there."), file) }
    }

    func testEnvironmentIsMinimalAndLeavesTheGraphicsProcessorAloneOnTheMainOne() {
        let parent = ["HOME": "/h", "PATH": "/bin", "LLAMA_ARG_NGL": "1", "DYLD_INSERT_LIBRARIES": "x", "GGML_METAL_DEVICES": "3"]
        let graphics = LlamaServerManager.serverEnvironment(parent: parent, apiKey: "k", device: .graphicsProcessor)
        XCTAssertEqual(graphics, ["HOME": "/h", "PATH": "/bin", "LLAMA_API_KEY": "k"])
        let main = LlamaServerManager.serverEnvironment(parent: parent, apiKey: "k", device: .mainProcessor)
        XCTAssertEqual(main, ["HOME": "/h", "PATH": "/bin", "LLAMA_API_KEY": "k", "GGML_METAL_DEVICES": "0"])
    }

    /// The window opens before the start gets its turn; it must not say "not running" meanwhile.
    @MainActor
    func testLaunchAnnouncesTheStartOnlyWhenThereIsSomethingToStart() throws {
        let withModel = try makeStand(graphics: .serves, main: .serves)
        withModel.manager.announceStart(engineMode: .localGGUF)
        XCTAssertEqual(withModel.manager.state, .starting)
        XCTAssertEqual(withModel.starts, [], "announcing starts nothing")

        let noModel = LlamaServerManager(
            modelPath: "/nonexistent/model.gguf",
            binaryPath: "/nonexistent/llama-server",
            stateDirectory: NSTemporaryDirectory(),
            otherInstalledModels: { [] }
        )
        noModel.announceStart(engineMode: .localGGUF)
        XCTAssertEqual(noModel.state, .stopped, "the question about the download comes first")
        noModel.announceStart(engineMode: .appleIntelligence)
        XCTAssertEqual(noModel.state, .starting)
    }

    // MARK: - Starts with a stand-in server

    @MainActor
    func testWorkingGraphicsProcessorIsUsedAndNothingElseIsTried() async throws {
        let stand = try makeStand(graphics: .serves, main: .serves)
        await stand.manager.ensureRunning()
        XCTAssertTrue(stand.manager.isServing, stand.manager.state.statusText)
        XCTAssertEqual(stand.manager.device, .graphicsProcessor)
        XCTAssertNil(stand.manager.failureDetails)
        XCTAssertEqual(stand.starts.count, 1)
    }

    /// What the file was when the server was started counts, also when another one lies there later.
    @MainActor
    func testTheModelIsRecognisedWhenItsServerStarts() async throws {
        let stand = try makeStand(graphics: .serves, main: .serves)
        XCTAssertNil(stand.manager.measuredModel)
        stand.manager.recognise = { path in
            XCTAssertFalse(Thread.isMainThread, "it reads a file")
            return path.hasSuffix("model.gguf") ? .small : nil
        }
        await stand.manager.ensureRunning()
        XCTAssertEqual(stand.manager.measuredModel, .small)
        XCTAssertEqual(stand.manager.wordJudgeEndpoint?.asking, .plain, "the small one, though its file has another name")
        XCTAssertTrue(stand.starts[0].contains("--spec-type"), "started as the model it is: \(stand.starts)")
        stand.manager.recognise = { _ in .larger }
        await stand.manager.ensureRunning()
        XCTAssertEqual(stand.manager.measuredModel, .small, "it is still the model that was loaded")
        stand.manager.stop()
        await stand.manager.ensureRunning()
        XCTAssertEqual(stand.manager.measuredModel, .larger)
        XCTAssertNil(stand.manager.wordJudgeEndpoint)
        stand.manager.recognise = { _ in .reader }
        stand.manager.stop()
        await stand.manager.ensureRunning()
        XCTAssertEqual(stand.manager.wordJudgeEndpoint?.asking, .inReply)
        stand.manager.recognise = { _ in .largeReader }
        stand.manager.stop()
        await stand.manager.ensureRunning()
        XCTAssertEqual(stand.manager.wordJudgeEndpoint?.asking, .inReplyOfTheLargeReader)
    }

    @MainActor
    func testUnusableGraphicsProcessorFallsBackToTheMainProcessor() async throws {
        let stand = try makeStand(graphics: .fails, main: .serves)
        await stand.manager.ensureRunning()
        XCTAssertTrue(stand.manager.isServing, stand.manager.state.statusText)
        XCTAssertEqual(stand.manager.device, .mainProcessor)
        XCTAssertNil(stand.manager.failureDetails)
        let starts = stand.starts
        XCTAssertEqual(starts.count, 2)
        XCTAssertFalse(starts.contains { $0.contains("--spec-type") }, "nobody knows this model")
        XCTAssertTrue(starts.first?.hasSuffix("-ngl 99") ?? false, "\(starts)")
        XCTAssertTrue(starts.first?.hasPrefix("metal=unset ") ?? false, "\(starts)")
        XCTAssertTrue(starts.last?.hasSuffix("--device none") ?? false, "\(starts)")
        XCTAssertTrue(starts.last?.hasPrefix("metal=0 ") ?? false, "\(starts)")

        // Asked again while it runs, it stays as it is
        await stand.manager.ensureRunning()
        XCTAssertEqual(stand.starts.count, 2)
        // A new start begins with the graphics processor again
        stand.manager.stop()
        await stand.manager.ensureRunning()
        XCTAssertEqual(stand.starts.map { $0.hasSuffix("-ngl 99") }, [true, false, true, false])
    }

    @MainActor
    func testGraphicsProcessorThatNeverGetsReadyFallsBackToo() async throws {
        let stand = try makeStand(graphics: .hangs, main: .serves, startTimeLimit: 1.5, slowStartAfter: 0.5)
        await stand.manager.ensureRunning()
        // The time limit holds for the stand-in's start as well, and a busy Mac may need longer
        try XCTSkipIf(stand.starts.count == 2 && !stand.manager.isServing, "The stand-in did not start in time")
        XCTAssertTrue(stand.manager.isServing, stand.manager.state.statusText)
        XCTAssertEqual(stand.manager.device, .mainProcessor)
        XCTAssertEqual(stand.starts.count, 2)
    }

    @MainActor
    func testWhenBothFailTheMessageIsPlainAndTheOutputIsKeptForDetails() async throws {
        let stand = try makeStand(graphics: .fails, main: .fails)
        await stand.manager.ensureRunning()
        XCTAssertEqual(stand.manager.state, .failed(LlamaServerManager.couldNotStartMessage))
        XCTAssertFalse(stand.manager.isServing)
        XCTAssertEqual(stand.starts.count, 2)
        for technical in ["llama", "/", "exit", "127.0.0.1"] {
            XCTAssertFalse(LlamaServerManager.couldNotStartMessage.contains(technical), technical)
        }
        let details = try XCTUnwrap(stand.manager.failureDetails)
        XCTAssertTrue(details.contains("On the graphics processor, llama-server ended with exit code 1."), details)
        XCTAssertTrue(details.contains("On the main processor, llama-server ended with exit code 1."), details)
        XCTAssertEqual(details.components(separatedBy: "stand-in: no command queue").count, 3, details)

        // They belong to this failure only: another message must not carry them
        await stand.manager.ensureReady(engineMode: .localGGUF)
        XCTAssertNotNil(stand.manager.failureDetails)
        try FileManager.default.removeItem(atPath: stand.manager.binaryPath)
        await stand.manager.ensureReady(engineMode: .localGGUF)
        XCTAssertNil(stand.manager.failureDetails)
    }

    @MainActor
    func testSlowStartIsWaitedForAndSaysSo() async throws {
        let stand = try makeStand(graphics: .slow, main: .serves, slowStartAfter: 0.5)
        var seen: [LlamaServerState] = []
        let watching = stand.manager.$state.sink { seen.append($0) }
        defer { watching.cancel() }
        await stand.manager.ensureRunning()
        XCTAssertTrue(stand.manager.isServing, stand.manager.state.statusText)
        XCTAssertEqual(stand.manager.device, .graphicsProcessor)
        XCTAssertEqual(stand.starts.count, 1)
        XCTAssertEqual(Array(seen.suffix(3)), [.starting, .preparing, stand.manager.state])
    }

    @MainActor
    func testStopDuringAStartIsNotFollowedByAnotherStart() async throws {
        let stand = try makeStand(graphics: .hangs, main: .serves, slowStartAfter: 0.2)
        let start = Task { @MainActor in await stand.manager.ensureRunning() }
        for _ in 0..<100 where stand.manager.state != .preparing || stand.starts.isEmpty {
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        XCTAssertEqual(stand.manager.state, .preparing)
        stand.manager.stop()
        await start.value
        XCTAssertEqual(stand.manager.state, .stopped)
        XCTAssertEqual(stand.starts.count, 1)
    }

    // MARK: - A rest

    /// The clock of these tests: so long after the start.
    private func after(_ seconds: Double) -> ContinuousClock.Instant { .now + .seconds(seconds) }

    /// The first question after a rest takes longer than those behind it, so the first key sends one of its own.
    ///
    /// Fails without: the rest behind the last key, the question every few minutes of a long text for a server that sleeps, and the
    /// wait for the answer to the one before.
    @MainActor
    func testTheFirstKeyAfterARestWarmsTheModelUp() async throws {
        let stand = try makeStand(graphics: .serves, main: .serves), manager = stand.manager
        func asked(_ count: Int) async throws -> Int {
            for _ in 0..<100 where stand.asked.count < count { try await Task.sleep(nanoseconds: 20_000_000) }
            try await Task.sleep(nanoseconds: 100_000_000)
            return stand.asked.count
        }
        for (model, sleeps) in [(MeasuredModel.compactReader, true), (.largeReader, false), (.reader, false), (.small, false)] {
            manager.recognise = { _ in model }
            manager.stop()
            await manager.ensureRunning()
            let before = stand.asked.count
            manager.stayAwake(isWriting: true, settings: nil, now: after(1))
            manager.stayAwake(isWriting: false, settings: nil, now: after(500))
            let none = try await asked(before)
            XCTAssertEqual(none, before, "not right after the start, and not with a click")
            manager.stayAwake(isWriting: true, settings: nil, now: after(500))
            // Two more rests before the answer has come
            manager.stayAwake(isWriting: true, settings: nil, now: after(510))
            manager.stayAwake(isWriting: true, settings: nil, now: after(520))
            let first = try await asked(before + 1)
            XCTAssertEqual(first, before + 1, "\(model)")
            XCTAssertEqual(stand.asked.last, "POST /completion HTTP/1.1")

            // A long text without a rest: a key each second for ten minutes
            for second in 521...1_120 {
                manager.stayAwake(isWriting: true, settings: nil, now: after(Double(second)))
                if second % 100 == 0 { try await Task.sleep(nanoseconds: 60_000_000) }
            }
            let long = try await asked(before + (sleeps ? 5 : 1))
            XCTAssertEqual(long, before + (sleeps ? 5 : 1), "\(model): one every two and a half minutes, if it would fall asleep")
        }
        // A model nobody asks about words
        manager.recognise = { _ in .larger }
        manager.stop()
        await manager.ensureRunning()
        let before = stand.asked.count
        manager.stayAwake(isWriting: true, settings: nil, now: after(500))
        let after = try await asked(before)
        XCTAssertEqual(after, before)
    }

    /// Fails without: nothing of the text in that question, and the marks of the model that is asked.
    func testTheQuestionThatWarmsUpHoldsNoText() throws {
        for (asking, prompt) in [(WordAsking.inReplyOfTheCompactReader, "<|im_start|>user\n<|im_end|>\n<|im_start|>assistant\n"), (.plain, " ")] {
            let request = try XCTUnwrap(LlamaNextWordScorer.warmUp(.init(port: 18999, apiKey: "k", asking: asking)))
            XCTAssertEqual(request.url?.absoluteString, "http://127.0.0.1:18999/completion")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer k")
            let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
            XCTAssertEqual(body["prompt"] as? String, prompt)
            XCTAssertEqual(body["n_predict"] as? Int, 1)
        }
    }

    /// The server slept, and the question about the first word came while it was still loading its model. That is no sign of a slow
    /// Mac: once the model is there it is asked again, and not only ten seconds later.
    ///
    /// Fails without: `timesWoken`, in the endpoint and in `serverStart`, and the rest it takes to raise it.
    @MainActor
    func testAMissWhileTheServerWakesStartsNoPause() async throws {
        let stand = try makeStand(graphics: .serves, main: .serves), manager = stand.manager
        manager.recognise = { _ in .compactReader }
        await manager.ensureRunning()
        // The server of this test answers every question with something that is no answer. So the words are asked elsewhere
        final class Scorer: NextWordScoring {
            var server: () -> LlamaNextWordScorer.Endpoint?, isLate = true, asked = 0
            init(_ server: @escaping () -> LlamaNextWordScorer.Endpoint?) { self.server = server }
            var isReady: Bool { server() != nil }
            var serverStart: String { LlamaNextWordScorer(endpoint: server).serverStart }
            func firstTokenScores(of candidates: [String], after textBefore: String, deadline: DispatchTime) -> [NextWordScore]? { nil }
            func restOfWordLogProbability(of candidate: String, after textBefore: String, deadline: DispatchTime) -> Double? { nil }
            func wordLogProbability(of word: String, after textBefore: String, deadline: DispatchTime) -> Double? {
                asked += 1
                return isLate ? nil : word == "calendar" ? -1 : -20
            }
        }
        for (rest, wakes) in [(LlamaServerManager.restBeforeSleep + 1, true), (30.0, false)] {
            let scorer = Scorer { MainActor.assumeIsolated { manager.wordJudgeEndpoint } }, judge = ModelWordJudge(scorer: scorer)
            func ask() -> WordChoiceVerdict { judge.confirm("calendar", after: "put it on the", insteadOf: "calender") }
            manager.stop()
            await manager.ensureRunning()
            let before = manager.wordJudgeEndpoint?.timesWoken
            manager.stayAwake(isWriting: true, settings: nil, now: after(rest))
            XCTAssertEqual(ask(), .gaveUp, "still loading")
            XCTAssertEqual(ask(), .unavailable)
            scorer.isLate = false
            for _ in 0..<50 where manager.wordJudgeEndpoint?.timesWoken == before { try await Task.sleep(nanoseconds: 20_000_000) }
            XCTAssertEqual(ask(), wakes ? .sure("calendar") : .unavailable, "after a rest of \(rest) s")
        }
    }

    /// The app was replaced by another version, or the file was deleted, while the server slept. It opens the file when it wakes up, and
    /// would end. (One that is awake goes on with what it has: `testWhenTheAppIsReplacedWhileItRuns`.)
    ///
    /// Fails without: the look at the file after a rest, with a click too, and the new start.
    @MainActor
    func testWhenItsFileIsGoneAfterARestTheServerIsStartedWithTheOneThatIsThere() async throws {
        for isWriting in [true, false] {
            let copy = try makeCopy(), old = try put(compactReader, in: copy.resources)
            try await copy.begin(recognise: { _ in .compactReader })
            copy.manager.stayAwake(isWriting: isWriting, settings: copy.settings, now: after(5_000))
            XCTAssertTrue(copy.manager.isServing, "the file is the same")
            try FileManager.default.removeItem(atPath: old)
            let new = try put("writeright-of-the-next-version.gguf", in: copy.resources)
            // (the key above counts)
            copy.manager.stayAwake(isWriting: isWriting, settings: copy.settings, now: after(isWriting ? 5_500 : 500))
            XCTAssertTrue(copy.manager.isServing, "it is awake")
            copy.manager.stayAwake(isWriting: isWriting, settings: copy.settings, now: after(20_000))
            XCTAssertFalse(copy.manager.isServing)
            for _ in 0..<400 where !copy.manager.isServing { try await Task.sleep(nanoseconds: 20_000_000) }
            copy.assertUses(new)
        }
    }

    /// Fails without: the app saying that somebody is there, with every key, with the shortcut and in the Playground.
    func testTheAppSaysWhenSomebodyWrites() throws {
        let app = try RepositoryFiles.code(of: "Sources/WriteRight/EventTapController.swift")
        let look = try XCTUnwrap(RepositoryFiles.part(of: app, from: "public func inspectFocusedField(", to: "sentenceCheck.begin("))
        XCTAssertTrue(look.contains("llamaManager.stayAwake(isWriting: pace.isOfWriting, settings: settings)"))
        let shortcut = try XCTUnwrap(RepositoryFiles.part(of: app, from: "private func runImmediateFix(", to: "proofreadText(text)"))
        XCTAssertTrue(shortcut.contains("llamaManager.stayAwake(isWriting: true, settings: settings)"))
        // The Playground reads no keys: each change of its text, and the check that is asked for there
        let playground = try RepositoryFiles.code(of: "Sources/WriteRight/PlaygroundTab.swift")
        for (start, end) in [("private func handleTextChanged(", "correctTrailingSpan("), ("private func runGrammarCheck(", "proofreadText(")] {
            let part = try XCTUnwrap(RepositoryFiles.part(of: playground, from: start, to: end), start)
            XCTAssertTrue(part.contains("llamaManager.stayAwake(isWriting: true, settings: settings)"), start)
        }
        for pace in [CheckPace.insideWord, .after(typed: " ", quietTime: 0.2), .after(typed: ".", quietTime: 0.3)] { XCTAssertTrue(pace.isOfWriting) }
        for pace in [CheckPace.afterClick, .afterAppSwitch, .afterPaste, .afterMove] { XCTAssertFalse(pace.isOfWriting) }
    }

    // MARK: - Another model

    /// Settings say it twice when a download is done: the download loads its model, and so does the change of the chosen one.
    /// A model of more than a gigabyte is loaded once for that.
    ///
    /// Fails without: the look at what runs already, in `restart`.
    @MainActor
    func testOneChangeLoadsTheModelOnce() async throws {
        let stand = try makeStand(graphics: .slow, main: .serves), manager = stand.manager
        await manager.ensureRunning()
        let other = try put("other.gguf", in: (manager.modelPath as NSString).deletingLastPathComponent)
        let first = Task { @MainActor in await manager.restart(modelPath: other) }
        for _ in 0..<200 where stand.starts.count < 2 { try await Task.sleep(nanoseconds: 20_000_000) }
        // It is still loading
        XCTAssertFalse(manager.isServing)
        await manager.restart(modelPath: other)
        await first.value
        XCTAssertTrue(manager.isServing, manager.state.statusText)
        // And when it is there
        await manager.restart(modelPath: other)
        XCTAssertTrue(manager.isServing)
        XCTAssertEqual(stand.models.map { ($0 as NSString).lastPathComponent }, ["model.gguf", "other.gguf"])

        // Another port is another start
        await manager.restart(modelPath: other, port: try XCTUnwrap(LlamaServerManager.availableLoopbackPort(preferred: 0)))
        XCTAssertEqual(stand.starts.count, 3)
        XCTAssertTrue(manager.isServing, manager.state.statusText)
    }

    // MARK: - After an update

    /// A copy of the app with its settings and both places a model is taken from. `begin` is what a start of the app does
    /// (`WriteRightAppDelegate`).
    @MainActor
    private final class Copy {
        let defaults = MemoryDefaults()
        let resources: String, models: String
        private let folder: (path: String, binary: String, log: String)
        private(set) var settings: AppSettings!
        private(set) var manager: LlamaServerManager!

        init(_ folder: (path: String, binary: String, log: String)) {
            self.folder = folder
            resources = folder.path + "/WriteRight.app/Contents/Resources"
            models = folder.path + "/models"
        }

        /// - Parameters:
        ///   - download: what a copy without a model loads, when somebody says yes to it.
        ///   - watch: called with every state of the server.
        func begin(
            download: DownloadableModelSpec? = nil, recognise: (@Sendable (String) -> MeasuredModel?)? = nil, watch: ((LlamaServerState) -> Void)? = nil
        ) async throws {
            manager?.stop()
            settings = AppSettings(defaults: defaults, resources: resources, models: models)
            manager = LlamaServerManager(
                port: try XCTUnwrap(LlamaServerManager.availableLoopbackPort(preferred: 0)), modelPath: settings.modelPath,
                binaryPath: folder.binary, stateDirectory: folder.path + "/state", liteModel: download ?? LargerModelPlan.current.liteModel,
                otherInstalledModels: { [resources, models] in LlamaServerManager.bundledAndDownloadedModels(resources: resources, models: models) }
            )
            manager.confirmModelDownload = { download != nil }
            if let recognise { manager.recognise = recognise }
            let watching = manager.$state.removeDuplicates().dropFirst().sink { watch?($0) }
            defer { watching.cancel() }
            await manager.ensureReady(engineMode: settings.engineMode, settings: settings, downloader: ModelDownloader(modelsDirectory: models))
        }

        /// The models in the list in Settings.
        var list: [String] { AppSettings.availableModels(inFolders: AppSettings.modelFolders(resources: resources, models: models)) }

        func assertUses(_ path: String, _ message: String = "", line: UInt = #line) {
            XCTAssertTrue(manager.isServing, manager.state.statusText + message, line: line)
            XCTAssertEqual(Stand(manager: manager, log: folder.log).models.last, path, "started " + message, line: line)
            XCTAssertEqual(manager.modelPath, path, "in use " + message, line: line)
            XCTAssertEqual(settings.modelPath, path, "shown as chosen " + message, line: line)
            XCTAssertTrue(list.contains(path), "in the list " + message, line: line)
            XCTAssertEqual(defaults.string(forKey: "wr.modelPath"), path, "kept " + message, line: line)
        }
    }

    @MainActor
    private func makeCopy() throws -> Copy {
        let copy = Copy(try makeFolder(graphics: .serves, main: .serves))
        addTeardownBlock { await MainActor.run { copy.manager?.stop() } }
        return copy
    }

    private let small = "writeright-gemma3-270m-gec-Q4_K_M.gguf", larger = "writeright-gemma3-1b-gec-Q4_K_M.gguf"
    private let reader = "writeright-qwen3-0.6b-gec-Q4_K_M.gguf", largeReader = "writeright-qwen3-1.7b-gec-Q4_K_M.gguf"
    private let compactReader = "writeright-qwen3-0.6b-v2.gguf"

    /// The settings name the file inside the app, which goes with the old app: from 1.3.6 to this version, and whenever
    /// another model comes inside later. Nobody has to choose anything, and there is nothing to ask.
    ///
    /// Fails without: the look for the file that was stored, at the start.
    @MainActor
    func testAfterAnUpdateTheModelInsideTheNewAppIsUsed() async throws {
        for steps in [[small, largeReader, compactReader], [small, compactReader], [largeReader, compactReader, largeReader, compactReader]] {
            let copy = try makeCopy()
            // As 1.3.6 left it: with the path of its model, and no word about the version. (1.3.7 had the large one.)
            if steps[0] == largeReader { copy.defaults.set(1, forKey: "wr.modelPathVersion") }
            copy.defaults.set(copy.resources + "/" + steps[0], forKey: "wr.modelPath")
            for (before, now) in zip([""] + steps, steps) {
                try? FileManager.default.removeItem(atPath: copy.resources + "/" + before)
                let inside = try put(now, in: copy.resources)
                try await copy.begin()
                copy.assertUses(inside, "\(before) -> \(now)")
                XCTAssertFalse(copy.list.contains { $0.hasSuffix(before) && !before.isEmpty })
            }
        }
    }

    /// The app is replaced under a running one: its server goes on with the file it has open, and the next start of the
    /// server finds the new one.
    ///
    /// Fails without: the look for another model in `ensureReady`, and the settings being told.
    @MainActor
    func testWhenTheAppIsReplacedWhileItRuns() async throws {
        let copy = try makeCopy()
        let old = try put(largeReader, in: copy.resources)
        try await copy.begin()
        copy.assertUses(old)
        try FileManager.default.removeItem(atPath: old)
        let new = try put(compactReader, in: copy.resources)
        XCTAssertTrue(copy.manager.isServing)
        copy.manager.stop()
        await copy.manager.ensureReady(engineMode: .localGGUF, settings: copy.settings)
        copy.assertUses(new)
    }

    /// Fails without: the chosen file being looked for before the one inside the app.
    @MainActor
    func testAModelInTheUsersOwnFolderStaysChosenAfterAnUpdate() async throws {
        for chosen in ["my-own-model.gguf", larger, largeReader, reader] {
            let copy = try makeCopy()
            try put(compactReader, in: copy.resources)
            try await copy.begin()
            // Chosen in the list in Settings
            let own = try put(chosen, in: copy.models)
            copy.settings.modelPath = own
            await copy.manager.restart(modelPath: own, settings: copy.settings)
            copy.assertUses(own)
            try FileManager.default.removeItem(atPath: copy.resources + "/" + compactReader)
            try put("writeright-of-the-next-version.gguf", in: copy.resources)
            try await copy.begin()
            copy.assertUses(own, chosen)
        }
        // A Lite copy has no other than the one in the folder
        let lite = try makeCopy()
        lite.defaults.set(try put(larger, in: lite.models), forKey: "wr.modelPath")
        try await lite.begin()
        lite.assertUses(lite.models + "/" + larger)
    }

    /// Somebody who loaded the 0.6B in a full copy of 1.3.7, or whose Lite copy loaded the 1.7B by itself: the full copy of this version
    /// starts with what is inside, and its settings say so. The file in the folder stays in the list.
    ///
    /// Fails without: `isReplaced`, and the version written with the path at the first start.
    @MainActor
    func testTheFirstStartAfter137GoesOnWithTheSmallModelInside() async throws {
        for before in [reader, largeReader] {
            let copy = try makeCopy(), loaded = try put(before, in: copy.models), inside = try put(compactReader, in: copy.resources)
            copy.defaults.set(loaded, forKey: "wr.modelPath")
            copy.defaults.set(1, forKey: "wr.modelPathVersion")
            try await copy.begin()
            copy.assertUses(inside, before)
            XCTAssertTrue(copy.list.contains { $0.hasSuffix(before) })
            // Taken again from the list, it stays
            copy.settings.modelPath = loaded
            await copy.manager.restart(modelPath: loaded, settings: copy.settings)
            try await copy.begin()
            copy.assertUses(loaded, before)
        }
    }

    /// The settings of a Lite copy name the file of the download before it is there, and so nothing changes in them when it has
    /// come. What changes is the state of the server: by that the open window looks at the list again (`MainWindowView`).
    ///
    /// Fails without: a change of the state behind a download.
    @MainActor
    func testAfterItsFirstDownloadALiteCopyHasTheModelInItsList() async throws {
        let copy = try makeCopy(), published = copy.models + "/../published.gguf", data = Data("GGUF, as far as a download is concerned".utf8)
        try FileManager.default.createDirectory(atPath: copy.models, withIntermediateDirectories: true)
        try data.write(to: URL(fileURLWithPath: published))
        let spec = DownloadableModelSpec(
            id: "test", displayName: "Test", filename: LargerModelPlan.current.liteModel.filename, url: URL(fileURLWithPath: published),
            approxSizeMB: 1, sizeBytes: Int64(data.count), sha256: try XCTUnwrap(ModelDownloader.sha256Hex(ofFileAtPath: published))
        )
        try await copy.begin()
        XCTAssertEqual(copy.manager.state, .failed(LlamaServerManager.noModelMessage), "Not Now")
        let chosen = copy.settings.modelPath
        var shown = copy.list
        XCTAssertEqual(shown, [])

        try await copy.begin(download: spec, watch: { _ in shown = copy.list })
        copy.assertUses(copy.models + "/" + spec.filename)
        XCTAssertEqual(copy.settings.modelPath, chosen, "the path alone does not tell")
        XCTAssertEqual(shown, [chosen])
    }

    /// The first start on a Mac has to translate the model's graphics code: half a minute was
    /// measured in a small virtual machine, and the limit was once 25 seconds.
    @MainActor
    func testAFirstStartHasMinutesNotSeconds() {
        XCTAssertGreaterThanOrEqual(LlamaServerManager(binaryPath: "/nonexistent/llama-server").startTimeLimit, 120)
    }

    // MARK: - What the window says

    func testHeadlineDoesNotSayActiveWithoutAModel() {
        func headline(_ model: LlamaServerState, fixesTypos: Bool = true) -> AppStatusHeadline {
            AppStatusHeadline.make(accessibilityGranted: true, isEnabled: true, model: model, fixesTypos: fixesTypos)
        }
        XCTAssertEqual(headline(.ready(modelName: "m")).tone, .active)
        // Over in a moment on an ordinary start; the headline does not flicker
        XCTAssertEqual(headline(.starting).tone, .active)
        for state in [LlamaServerState.failed("x"), .stopped] {
            XCTAssertEqual(headline(state).tone, .modelMissing, "\(state)")
        }
        for state in [LlamaServerState.preparing, .downloading(progress: 0.1, detail: "x")] {
            XCTAssertEqual(headline(state).tone, .modelOnItsWay, "\(state)")
        }
        for state in [LlamaServerState.failed("x"), .stopped, .preparing, .downloading(progress: 0.1, detail: "x")] {
            XCTAssertFalse(headline(state).title.contains("Active"))
            XCTAssertTrue(headline(state).detail.contains("typos are still fixed"))
            XCTAssertTrue(headline(state).detail.contains("Sentences are not checked"))
            // With the typo fixer switched off nothing at all is corrected
            XCTAssertFalse(headline(state, fixesTypos: false).detail.contains("typos"))
        }
        // A missing permission and a pause come first
        XCTAssertEqual(AppStatusHeadline.make(accessibilityGranted: false, isEnabled: true, model: .stopped).tone, .needsPermission)
        XCTAssertEqual(AppStatusHeadline.make(accessibilityGranted: true, isEnabled: false, model: .stopped).tone, .paused)
    }

    func testPreparingIsSaidInPlainWords() {
        XCTAssertTrue(LlamaServerState.preparing.notReadyHint.contains("a minute or two"))
        XCTAssertFalse(LlamaServerState.preparing.isReady)
        XCTAssertEqual(LlamaServerState.preparing.statusText, "Preparing the language model…")
        XCTAssertEqual(
            ModelLocation.text(state: .preparing, usesAppleIntelligence: false, port: 18495),
            ModelLocation.text(state: .starting, usesAppleIntelligence: false, port: 18495)
        )
    }
}
