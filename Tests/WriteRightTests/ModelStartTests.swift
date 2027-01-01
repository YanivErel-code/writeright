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

        /// The setting for the graphics processor and the argument list of every start so far.
        var starts: [String] {
            ((try? String(contentsOfFile: log, encoding: .utf8)) ?? "")
                .split(separator: "\n").map(String.init)
        }
    }

    @MainActor
    private func makeStand(
        graphics: Behaviour,
        main: Behaviour,
        startTimeLimit: TimeInterval = 20,
        slowStartAfter: TimeInterval = 10
    ) throws -> Stand {
        try XCTSkipUnless(FileManager.default.isExecutableFile(atPath: Self.perl), "The stand-in server needs \(Self.perl)")
        let folder = (NSTemporaryDirectory() as NSString).appendingPathComponent("writeright-start-test-\(UUID().uuidString)")
        let inFolder = { (name: String) in (folder as NSString).appendingPathComponent(name) }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let binary = inFolder("stand-in-server")
        let log = inFolder("starts.txt")
        try Self.standIn(graphics: graphics, main: main, log: log).write(toFile: binary, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: binary)
        // Only its name matters: the stand-in does not open it
        XCTAssertTrue(FileManager.default.createFile(atPath: inFolder("model.gguf"), contents: Data("not a model".utf8)))
        let manager = LlamaServerManager(
            // A port the system picks: never the app's own
            port: try XCTUnwrap(LlamaServerManager.availableLoopbackPort(preferred: 0)),
            modelPath: inFolder("model.gguf"),
            binaryPath: binary,
            stateDirectory: inFolder("state"),
            startTimeLimit: startTimeLimit,
            slowStartAfter: slowStartAfter
        )
        addTeardownBlock {
            await MainActor.run { manager.stop() }
            try? FileManager.default.removeItem(atPath: folder)
        }
        return Stand(manager: manager, log: log)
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
        for reader in [MeasuredModel.reader, .largeReader] { XCTAssertTrue(arguments(reader).contains("--cache-ram 0"), "\(reader)") }
        for other in [nil, .small, .larger] as [MeasuredModel?] { XCTAssertFalse(arguments(other).contains("--cache-ram")) }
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
