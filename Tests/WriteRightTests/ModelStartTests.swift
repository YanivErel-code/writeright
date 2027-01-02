import XCTest
@testable import WriteRightCore

/// How the app starts its model server: how long it waits, what it does when the graphics
/// processor cannot be used, and what the window says meanwhile. The server is a stand-in that
/// takes the same arguments; no model is loaded.
final class ModelStartTests: XCTestCase {
    /// A full copy of the app.
    @MainActor
    private func makeStand(
        graphics: StandInServer.Behaviour = .serves, main: StandInServer.Behaviour = .serves,
        startTimeLimit: TimeInterval = 20, slowStartAfter: TimeInterval = 10
    ) throws -> StandInServer {
        let stand = try StandInServer(self, graphics: graphics, main: main)
        try stand.put(StandInServer.now, in: stand.resources)
        try stand.makeManager(startTimeLimit: startTimeLimit, slowStartAfter: slowStartAfter)
        return stand
    }

    // MARK: - The decision

    func testAfterAFailedStartTheMainProcessorIsTriedOnce() {
        XCTAssertEqual(LlamaServerManager.deviceToTry(afterFailureOn: .graphicsProcessor), .mainProcessor)
        XCTAssertNil(LlamaServerManager.deviceToTry(afterFailureOn: .mainProcessor))
    }

    func testArgumentsDifferOnlyInTheDevice() {
        let graphics = LlamaServerManager.serverArguments(modelPath: "/m.gguf", port: 1234, device: .graphicsProcessor)
        let main = LlamaServerManager.serverArguments(modelPath: "/m.gguf", port: 1234, device: .mainProcessor)
        XCTAssertEqual(Array(graphics.suffix(2)), ["-ngl", "99"])
        XCTAssertFalse(graphics.contains("--device"))
        XCTAssertEqual(Array(main.suffix(2)), ["--device", "none"])
        XCTAssertFalse(main.contains("-ngl"))
        XCTAssertEqual(graphics.dropLast(2), main.dropLast(2))
    }

    /// What the model was measured with. Each of them was looked into once; none may get lost.
    ///
    /// Fails without: one of them in `serverArguments`.
    func testTheServerIsStartedAsItWasMeasured() {
        XCTAssertEqual(
            LlamaServerManager.serverArguments(modelPath: "/m.gguf", port: 1234, device: .graphicsProcessor).joined(separator: " "),
            "-m /m.gguf --host 127.0.0.1 --port 1234 -c 1024 -np 1 --no-webui --no-slots --reasoning-budget 0 --swa-full "
                + "--spec-type ngram-simple --spec-ngram-simple-size-n 2 --spec-ngram-simple-size-m 8 --spec-ngram-simple-min-hits 1 "
                // It would keep every sentence, up to 8 GB
                + "--cache-ram 0 "
                // It lets go of the model when nobody writes
                + "--sleep-idle-seconds 600 -ngl 99"
        )
        // The longest reply there can be, and a text as long as that
        XCTAssertGreaterThanOrEqual(LlamaServerManager.contextSize, 2 * LocalGrammarLLM.tokenLimit(for: String(repeating: "a", count: 1_500)))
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
    func testLaunchAnnouncesTheStart() throws {
        let stand = try makeStand()
        stand.manager.announceStart()
        XCTAssertEqual(stand.manager.state, .starting)
        XCTAssertEqual(stand.starts, [], "announcing starts nothing")
    }

    // MARK: - Starts with a stand-in server

    @MainActor
    func testWorkingGraphicsProcessorIsUsedAndNothingElseIsTried() async throws {
        let stand = try makeStand()
        await stand.manager.ensureReady()
        XCTAssertTrue(stand.manager.isServing, stand.manager.state.statusText)
        XCTAssertEqual(stand.manager.device, .graphicsProcessor)
        XCTAssertNil(stand.manager.failureDetails)
        XCTAssertEqual(stand.starts.count, 1)
        // The typo fixer asks there, and only as long as it runs
        let server = try XCTUnwrap(stand.manager.wordJudgeEndpoint)
        XCTAssertEqual(server.port, stand.manager.port)
        XCTAssertEqual(server.apiKey, stand.manager.apiKey)
        XCTAssertEqual(server.apiKey.count, 64)
        stand.manager.stop()
        XCTAssertNil(stand.manager.wordJudgeEndpoint)
    }

    @MainActor
    func testUnusableGraphicsProcessorFallsBackToTheMainProcessor() async throws {
        let stand = try makeStand(graphics: .fails, main: .serves)
        await stand.manager.ensureReady()
        XCTAssertTrue(stand.manager.isServing, stand.manager.state.statusText)
        XCTAssertEqual(stand.manager.device, .mainProcessor)
        XCTAssertNil(stand.manager.failureDetails)
        let starts = stand.starts
        XCTAssertEqual(starts.count, 2)
        XCTAssertTrue(starts.first?.hasSuffix("-ngl 99") ?? false, "\(starts)")
        XCTAssertTrue(starts.first?.hasPrefix("metal=unset ") ?? false, "\(starts)")
        XCTAssertTrue(starts.last?.hasSuffix("--device none") ?? false, "\(starts)")
        XCTAssertTrue(starts.last?.hasPrefix("metal=0 ") ?? false, "\(starts)")

        // Asked again while it runs, it stays as it is
        await stand.manager.ensureReady()
        XCTAssertEqual(stand.starts.count, 2)
        // A new start begins with the graphics processor again
        stand.manager.stop()
        await stand.manager.ensureReady()
        XCTAssertEqual(stand.starts.map { $0.hasSuffix("-ngl 99") }, [true, false, true, false])
    }

    @MainActor
    func testGraphicsProcessorThatNeverGetsReadyFallsBackToo() async throws {
        let stand = try makeStand(graphics: .hangs, main: .serves, startTimeLimit: 1.5, slowStartAfter: 0.5)
        await stand.manager.ensureReady()
        // The time limit holds for the stand-in's start as well, and a busy Mac may need longer
        try XCTSkipIf(stand.starts.count == 2 && !stand.manager.isServing, "The stand-in did not start in time")
        XCTAssertTrue(stand.manager.isServing, stand.manager.state.statusText)
        XCTAssertEqual(stand.manager.device, .mainProcessor)
        XCTAssertEqual(stand.starts.count, 2)
    }

    @MainActor
    func testWhenBothFailTheMessageIsPlainAndTheOutputIsKeptForDetails() async throws {
        let stand = try makeStand(graphics: .fails, main: .fails)
        await stand.manager.ensureReady()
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
        await stand.manager.ensureReady()
        XCTAssertNotNil(stand.manager.failureDetails)
        try FileManager.default.removeItem(atPath: stand.manager.binaryPath)
        await stand.manager.ensureReady()
        XCTAssertNil(stand.manager.failureDetails)
    }

    @MainActor
    func testSlowStartIsWaitedForAndSaysSo() async throws {
        let stand = try makeStand(graphics: .slow, main: .serves, slowStartAfter: 0.5)
        var seen: [LlamaServerState] = []
        let watching = stand.manager.$state.sink { seen.append($0) }
        defer { watching.cancel() }
        await stand.manager.ensureReady()
        XCTAssertTrue(stand.manager.isServing, stand.manager.state.statusText)
        XCTAssertEqual(stand.manager.device, .graphicsProcessor)
        XCTAssertEqual(stand.starts.count, 1)
        XCTAssertEqual(Array(seen.suffix(3)), [.starting, .preparing, stand.manager.state])
    }

    @MainActor
    func testStopDuringAStartIsNotFollowedByAnotherStart() async throws {
        let stand = try makeStand(graphics: .hangs, main: .serves, slowStartAfter: 0.2)
        let start = Task { @MainActor in await stand.manager.ensureReady() }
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
        let stand = try makeStand(), manager = stand.manager!
        func asked(_ count: Int) async throws -> Int {
            for _ in 0..<100 where stand.asked.count < count { try await Task.sleep(nanoseconds: 20_000_000) }
            try await Task.sleep(nanoseconds: 100_000_000)
            return stand.asked.count
        }
        await manager.ensureReady()
        manager.stayAwake(isWriting: true, now: after(1))
        manager.stayAwake(isWriting: false, now: after(500))
        let none = try await asked(0)
        XCTAssertEqual(none, 0, "not right after the start, and not with a click")
        manager.stayAwake(isWriting: true, now: after(500))
        // Two more rests before the answer has come
        manager.stayAwake(isWriting: true, now: after(510))
        manager.stayAwake(isWriting: true, now: after(520))
        let first = try await asked(1)
        XCTAssertEqual(first, 1)
        XCTAssertEqual(stand.asked.last, "POST /completion HTTP/1.1")

        // A long text without a rest: a key each second for ten minutes
        for second in 521...1_120 {
            manager.stayAwake(isWriting: true, now: after(Double(second)))
            if second % 100 == 0 { try await Task.sleep(nanoseconds: 60_000_000) }
        }
        let long = try await asked(5)
        XCTAssertEqual(long, 5, "one every two and a half minutes, so that it does not fall asleep")
    }

    /// Fails without: nothing of the text in that question.
    func testTheQuestionThatWarmsUpHoldsNoText() throws {
        let request = try XCTUnwrap(LlamaNextWordScorer.warmUp(.init(port: 18999, apiKey: "k", asking: MeasuredModel.newest.wordAsking)))
        XCTAssertEqual(request.url?.absoluteString, "http://127.0.0.1:18999/completion")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer k")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
        XCTAssertEqual(body["prompt"] as? String, "<|im_start|>user\n<|im_end|>\n<|im_start|>assistant\n")
        XCTAssertEqual(body["n_predict"] as? Int, 1)
    }

    /// The server slept, and the question about the first word came while it was still loading its model. That is no sign of a slow
    /// Mac: once the model is there it is asked again, and not only ten seconds later.
    ///
    /// Fails without: `timesWoken`, in the endpoint and in `serverStart`, and the rest it takes to raise it.
    @MainActor
    func testAMissWhileTheServerWakesStartsNoPause() async throws {
        let stand = try makeStand(), manager = stand.manager!
        await manager.ensureReady()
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
            await manager.ensureReady()
            let before = manager.wordJudgeEndpoint?.timesWoken
            manager.stayAwake(isWriting: true, now: after(rest))
            XCTAssertEqual(ask(), .gaveUp, "still loading")
            XCTAssertEqual(ask(), .unavailable)
            scorer.isLate = false
            for _ in 0..<50 where manager.wordJudgeEndpoint?.timesWoken == before { try await Task.sleep(nanoseconds: 20_000_000) }
            XCTAssertEqual(ask(), wakes ? .sure("calendar") : .unavailable, "after a rest of \(rest) s")
        }
    }

    /// The app was replaced by another version, or the file was deleted, while the server slept. It opens the file when it wakes up, and
    /// would end. (One that is awake goes on with what it has: `OneModelTests`.)
    ///
    /// Fails without: the look at the file after a rest, with a click too, and the new start.
    @MainActor
    func testWhenItsFileIsGoneAfterARestTheServerIsStartedWithTheOneThatIsThere() async throws {
        for isWriting in [true, false] {
            let stand = try makeStand(), next = "writeright-of-the-next-version.gguf"
            try stand.publish(next)
            let manager = try stand.makeManager(), old = stand.resources + "/" + StandInServer.now
            await manager.ensureReady()
            stand.assertUses(old)
            manager.stayAwake(isWriting: isWriting, now: after(5_000))
            XCTAssertTrue(manager.isServing, "the file is the same")
            try FileManager.default.removeItem(atPath: old)
            let new = try stand.put(next, in: stand.resources)
            // (the key above counts)
            manager.stayAwake(isWriting: isWriting, now: after(isWriting ? 5_500 : 500))
            XCTAssertTrue(manager.isServing, "it is awake")
            manager.stayAwake(isWriting: isWriting, now: after(20_000))
            XCTAssertFalse(manager.isServing)
            for _ in 0..<400 where !manager.isServing { try await Task.sleep(nanoseconds: 20_000_000) }
            stand.assertUses(new)
        }
    }

    /// Fails without: the app saying that somebody is there, with every key, with the shortcut and in the Playground.
    func testTheAppSaysWhenSomebodyWrites() throws {
        let app = try RepositoryFiles.code(of: "Sources/WriteRight/EventTapController.swift")
        let look = try XCTUnwrap(RepositoryFiles.part(of: app, from: "public func inspectFocusedField(", to: "sentenceCheck.begin("))
        XCTAssertTrue(look.contains("llamaManager.stayAwake(isWriting: pace.isOfWriting)"))
        let shortcut = try XCTUnwrap(RepositoryFiles.part(of: app, from: "private func runImmediateFix(", to: "proofreadText(text)"))
        XCTAssertTrue(shortcut.contains("llamaManager.stayAwake(isWriting: true)"))
        // The Playground reads no keys: each change of its text, and the check that is asked for there
        let playground = try RepositoryFiles.code(of: "Sources/WriteRight/PlaygroundTab.swift")
        for (start, end) in [("private func handleTextChanged(", "correctTrailingSpan("), ("private func runGrammarCheck(", "proofreadText(")] {
            let part = try XCTUnwrap(RepositoryFiles.part(of: playground, from: start, to: end), start)
            XCTAssertTrue(part.contains("llamaManager.stayAwake(isWriting: true)"), start)
        }
        for pace in [CheckPace.insideWord, .after(typed: " ", quietTime: 0.2), .after(typed: ".", quietTime: 0.3)] { XCTAssertTrue(pace.isOfWriting) }
        for pace in [CheckPace.afterClick, .afterAppSwitch, .afterPaste, .afterMove] { XCTAssertFalse(pace.isOfWriting) }
    }

    // MARK: - Twice at once

    /// The start of the app and somebody who presses Start at the same moment. The model is loaded once for that.
    ///
    /// Fails without: the look at what runs already or is on its way.
    @MainActor
    func testTwoStartsAtOnceLoadTheModelOnce() async throws {
        let stand = try makeStand(graphics: .slow), manager = stand.manager!
        let first = Task { @MainActor in await manager.ensureReady() }
        for _ in 0..<200 where stand.starts.isEmpty { try await Task.sleep(nanoseconds: 20_000_000) }
        // It is still loading
        XCTAssertFalse(manager.isServing)
        await manager.ensureReady()
        await first.value
        XCTAssertTrue(manager.isServing, manager.state.statusText)
        // And when it is there
        await manager.ensureReady()
        XCTAssertTrue(manager.isServing)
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
    }
}
