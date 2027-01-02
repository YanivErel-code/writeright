import Foundation
import Combine
import Darwin

/// Runs the local llama.cpp server that proofreads text.
///
/// Everything the user writes is sent to this server, so the app only ever talks to a server it
/// started itself:
/// - it never adopts a server that is already listening (another local process could sit on the port
///   and collect every sentence);
/// - it marks the server ready only once its own child process holds the listening socket;
/// - each start generates a random API key, so no other local program or web page can use the server
///   or read what it is processing;
/// - requests stop as soon as the child exits.
@MainActor
public final class LlamaServerManager: ObservableObject {
    @Published public private(set) var state: LlamaServerState = .stopped
    /// What a click loads although a model is running: the version after it. Only in a Lite copy, which goes on with the one it has until then.
    @Published public private(set) var newerModel: DownloadableModelSpec?

    /// Port the app's own server listens on. This is the preferred port unless something else holds it.
    @Published public private(set) var port: Int
    /// The file of the model that was started last. Empty before the first start.
    public private(set) var modelPath = ""
    public let binaryPath: String
    public let runtimeDirectoryPath: String?

    /// Secret for the current server process; empty while no server is running.
    public private(set) var apiKey: String = ""

    /// The file inside the full app is not the one it was made with.
    nonisolated public static let damagedMessage = "The language model inside WriteRight is damaged. Install WriteRight again from \(AppSettings.downloadPage)."

    /// Both starts failed, on the graphics processor and on the main processor. What the model's
    /// process printed is in `failureDetails`.
    nonisolated public static let couldNotStartMessage = "The language model could not be started. Try again in WriteRight's window, or restart this Mac."

    /// Shown with a ready model that had to be started without the graphics processor.
    nonisolated public static let mainProcessorNote =
        "It could not be started on the graphics processor, so it runs on the main processor. A check takes several times as long there."

    /// What the server computes on. Every start tries the graphics processor first.
    @Published public private(set) var device: ComputeDevice = .graphicsProcessor

    /// What the model's process printed before it gave up, for someone who wants to look into it;
    /// nil when the present state has no such text.
    @Published public private(set) var failureDetails: String?

    /// The model's process ended by itself while it was in use.
    nonisolated public static func stoppedUnexpectedlyMessage(exitStatus: Int32) -> String {
        "The language model stopped unexpectedly (exit \(exitStatus))."
    }

    /// Where the model is, and what is downloaded where it is not.
    private let place: ModelPlace
    public var download: DownloadableModelSpec? { place.download }

    /// True while the app's own server process is alive and ready. Text is only sent when this holds.
    public var isServing: Bool {
        Self.isServing(ready: state.isReady, ownProcessRunning: process?.isRunning ?? false)
    }

    /// The rule behind `isServing`, on its own.
    nonisolated static func isServing(ready: Bool, ownProcessRunning: Bool) -> Bool {
        ready && ownProcessRunning
    }

    /// Where the instant typo fixer may ask which of several equally close words a sentence calls
    /// for: this app's own server while it is running. Nil in every other case (starting, stopped), and the fixer then decides
    /// without the model.
    public var wordJudgeEndpoint: LlamaNextWordScorer.Endpoint? {
        Self.wordJudgeEndpoint(isServing: isServing, port: port, apiKey: apiKey, model: measuredModel, timesWoken: timesWoken)
    }

    /// The rule behind `wordJudgeEndpoint`, on its own.
    nonisolated static func wordJudgeEndpoint(
        isServing: Bool, port: Int, apiKey: String, model: MeasuredModel?, timesWoken: Int = 0
    ) -> LlamaNextWordScorer.Endpoint? {
        guard isServing, !apiKey.isEmpty, let model else { return nil }
        return LlamaNextWordScorer.Endpoint(port: port, apiKey: apiKey, asking: model.wordAsking, timesWoken: timesWoken)
    }

    /// Which version of the model the server was started with. Found out once per start and not asked of the file at
    /// `modelPath`: that one may be replaced while the server goes on with what it has loaded.
    public private(set) var measuredModel: MeasuredModel?

    private let preferredPort: Int
    private let stateDirectory: String
    private var process: Process?
    private var runningModelPath: String?
    private var startGeneration: Int = 0
    /// When the server was last told to stay awake (`stayAwake`), or started. On a clock that goes on while the Mac sleeps, as the
    /// server's does.
    private var toldToStayAwakeAt = ContinuousClock.now
    private var lastKeyAt = ContinuousClock.now
    private var isWarmingUp = false
    /// See `LlamaNextWordScorer.Endpoint.timesWoken`.
    private var timesWoken = 0
    /// The file the server was started with, to tell whether the same one is there when it wakes up.
    private var loadedFile: LoadedFile?
    private var stderrBuffer: String = ""

    /// How long one start may take while its process is alive (one that has ended is noticed at
    /// once). The runtime brings its graphics code as source, and macOS translates it at the first
    /// start and keeps the result: a start takes well under a second after that, but the first one
    /// was measured at 5 to 9 seconds on a fast Mac and at half a minute in a small virtual
    /// machine. Giving up early would leave exactly the slow Macs without a model.
    let startTimeLimit: TimeInterval
    /// After this long a start counts as slow, and the status says that it can take a minute.
    private let slowStartAfter: TimeInterval

    /// Loopback requests must never be handed to a proxy (a system proxy or PAC file could otherwise
    /// forward the user's text off the machine).
    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = [:]
        config.timeoutIntervalForRequest = 1.5
        return URLSession(configuration: config)
    }()

    public static func resolveBundledRuntime() -> (binary: String, runtimeDir: String?) {
        let bundleURL = Bundle.main.bundleURL
        let runtimeDir = bundleURL.appendingPathComponent("Contents/Runtime")
        let bundledBin = runtimeDir.appendingPathComponent("llama-server").path
        if FileManager.default.isExecutableFile(atPath: bundledBin) {
            return (bundledBin, runtimeDir.path)
        }
        #if DEBUG
        // Development builds run outside an app bundle and use the Homebrew llama.cpp.
        return ("/opt/homebrew/bin/llama-server", nil)
        #else
        // A released app only ever runs the runtime it was shipped and signed with. If that is
        // missing, say so instead of running whatever llama-server happens to be installed.
        return (bundledBin, nil)
        #endif
    }

    public init(
        port: Int = AppSettings.defaultServerPort,
        place: ModelPlace = .ofThisApp,
        binaryPath: String? = nil,
        stateDirectory: String = AppSettings.appSupportRunDirectory,
        startTimeLimit: TimeInterval = 150,
        slowStartAfter: TimeInterval = 3
    ) {
        self.port = port
        self.preferredPort = port
        self.stateDirectory = stateDirectory
        self.startTimeLimit = startTimeLimit
        self.slowStartAfter = slowStartAfter
        self.place = place
        if let binaryPath {
            self.binaryPath = binaryPath
            self.runtimeDirectoryPath = nil
        } else {
            let resolved = Self.resolveBundledRuntime()
            self.binaryPath = resolved.binary
            self.runtimeDirectoryPath = resolved.runtimeDir
        }
    }

    /// For the launch of the app: its window opens before `ensureReady` gets its turn, and would
    /// say for a moment that the model is not running.
    public func announceStart() {
        guard state == .stopped else { return }
        state = .starting
    }

    /// For the launch of the app, before anything can be downloaded: what a download of an earlier version left half done goes.
    public func tidyUpAtLaunch() { place.deleteRests() }

    /// Starts the model, unless it runs already or is on its way. A copy without one (Lite) says so, and waits for a click on
    /// Download (`downloadModel`): an app that promises to work locally opens no network connection on its own.
    public func ensureReady() async {
        failureDetails = nil
        let place = place
        guard let model = await Task.detached(priority: .userInitiated, operation: { place.model() }).value else {
            stop()
            newerModel = nil
            state = place.isFullApp ? .failed(Self.damagedMessage) : .noModel(problem: nil)
            return
        }
        newerModel = model.isNewest || place.isFullApp ? nil : place.download
        await run(model)
        if isServing { clearOutWhenItAnswers() }
    }

    /// The click on Download, and the only way a download begins. Where an earlier version is running it goes on until the new one is there.
    public func downloadModel(with downloader: ModelDownloader) async {
        guard !downloader.isDownloading, let spec = place.download else { return }
        if !isServing {
            stop()
            state = .downloading(progress: 0, detail: ModelDownloader.startingLine(modelName: spec.displayName))
        }
        guard await downloader.download(spec) != nil else {
            if case .downloading = state { state = .noModel(problem: downloader.errorMessage) }
            return
        }
        await ensureReady()
    }

    /// What the button beside the state does (`LlamaServerState.button`).
    public func press(_ button: ModelButton, downloader: ModelDownloader) async {
        switch button {
        case .start, .startAgain:
            announceStart()
            await ensureReady()
        case .download: await downloadModel(with: downloader)
        case .cancel: downloader.cancel()
        }
    }

    /// Models that were downloaded once and that nobody uses any more go (`ModelPlace.clearOut`), but only when this one has answered a
    /// question: one that holds no text.
    private func clearOutWhenItAnswers() {
        let place = place, path = modelPath
        guard place.mayHaveSomethingToClearOut(inUse: path), let server = wordJudgeEndpoint, var question = LlamaNextWordScorer.warmUp(server) else { return }
        question.timeoutInterval = 30
        clearingOut = Task { [session] in
            guard let (_, answer) = try? await session.data(for: question), (answer as? HTTPURLResponse)?.statusCode == 200,
                  isServing, apiKey == server.apiKey
            else { return }
            await Task.detached(priority: .utility) { _ = place.clearOut(inUse: path) }.value
        }
    }

    /// For the tests, which wait for it.
    private(set) var clearingOut: Task<Void, Never>?

    private func run(_ model: ModelPlace.Model) async {
        let modelName = model.version.name
        modelPath = model.path

        // Our own server is already up with this file, or on its way. (A newer version can have the same name)
        if let running = process, running.isRunning, runningModelPath == model.path, loadedFile == LoadedFile(atPath: model.path) {
            if state == .starting || state == .preparing { return }
            if await isHealthy() {
                state = .ready(modelName: modelName)
                return
            }
        }

        startGeneration &+= 1
        let generation = startGeneration
        stop()
        failureDetails = nil
        terminateLeftoverServer()

        let fm = FileManager.default
        guard fm.isExecutableFile(atPath: binaryPath) else {
            state = .failed("llama-server not found at \(binaryPath)")
            return
        }
        measuredModel = model.version

        var nextDevice: ComputeDevice? = .graphicsProcessor
        var problems: [String] = []
        while let device = nextDevice {
            switch await startServer(on: device, modelName: modelName, generation: generation) {
            case .settled:
                return
            case .failed(let problem):
                problems.append(problem)
                nextDevice = Self.deviceToTry(afterFailureOn: device)
            }
        }
        state = .failed(Self.couldNotStartMessage)
        failureDetails = problems.joined(separator: "\n\n")
    }

    /// What to start the server on after a start on `device` failed (its process ended, or was not
    /// ready in time): once more without the graphics processor, and after that nothing.
    nonisolated static func deviceToTry(afterFailureOn device: ComputeDevice) -> ComputeDevice? {
        switch device {
        case .graphicsProcessor: return .mainProcessor
        case .mainProcessor: return nil
        }
    }

    nonisolated static func serverArguments(modelPath: String, port: Int, device: ComputeDevice) -> [String] {
        var arguments = [
            "-m", modelPath,
            "--host", "127.0.0.1",
            "--port", String(port),
            "-c", String(contextSize),
            "-np", "1",
            "--no-webui",
            "--no-slots",
            "--reasoning-budget", "0",
            // (Makes no difference for this model. It was measured with it, and stays)
            "--swa-full"
        ]
        arguments += guessingAhead + keepingNoEarlierText + ["--sleep-idle-seconds", String(Int(restBeforeSleep))]
        switch device {
        case .graphicsProcessor: arguments += ["-ngl", "99"]
        // Not "-ngl 0", which leaves the graphics processor in use for parts of the work.
        case .mainProcessor: arguments += ["--device", "none"]
        }
        return arguments
    }

    /// A corrected text is mostly the text that was typed. So the server guesses how the reply goes on:
    /// where its last two pieces stood before, up to eight more follow as they did there. The model
    /// reads them in one go, and what it would have written differently is thrown away.
    ///
    /// A reply takes a third less time, and the suggestions are the same (`GuessingAheadLiveTests`).
    nonisolated static let guessingAhead = [
        "--spec-type", "ngram-simple",
        "--spec-ngram-simple-size-n", "2",
        "--spec-ngram-simple-size-m", "8",
        "--spec-ngram-simple-min-hits", "1"
    ]

    /// The server puts what it has read aside, up to 8 GB of it, when the next question begins in another
    /// way. The questions are nothing but the texts, and no two begin alike: 200 sentences took
    /// 950 MB, and never helped.
    nonisolated static let keepingNoEarlierText = ["--cache-ram", "0"]

    /// How many tokens of text and reply together the server keeps room for. It takes all of the memory at the
    /// start, whether it is ever used or not: 112 KB a token with 28 layers, so 112 MB less than with 2048.
    ///
    /// Nothing is lost by it. A reply has at most 512 tokens (`LocalGrammarLLM.tokenLimit`), one that is cut off there is
    /// never offered, and the text in front of it is about as long. The longest text of the shortcut (1,500 characters)
    /// takes some 370 tokens in English and its reply as many: 70 such texts got the same answers to the last letter. A
    /// text in another script can have more than there is room for. It is not sent (`TextPart`), and where the server
    /// does refuse one, it stays as it was typed (`LocalGrammarLLM.isTooLong`).
    nonisolated static let contextSize = 1024

    /// When nobody has asked anything for this long, the server lets go of the model and of all it keeps for it: of
    /// 510 MB some 130 are left. The next question loads the model again. That took 0.1 to 0.2 s on an M4 Max, in each of more
    /// than 200 times: after two seconds and after minutes, with the graphics processor busy, on the main processor, and with
    /// a file that macOS had to read from the disk again. It begins with the first key (`stayAwake`), and no question about the first
    /// word behind it came later than its 80 ms, also where that word had only two or three letters. Where it does, on a slower Mac,
    /// that word goes by its letters, and the next one is asked about again (`timesWoken`).
    ///
    /// People read and think for minutes between two sentences. That is no rest: the model is there then.
    nonisolated static let restBeforeSleep: TimeInterval = 600

    /// A minimal environment built from scratch: llama-server reads LLAMA_ARG_* and LLAMA_API_KEY
    /// from its environment, so values the user set for their own llama.cpp (or DYLD_* variables)
    /// must not reconfigure this server.
    nonisolated static func serverEnvironment(
        parent: [String: String],
        apiKey: String,
        device: ComputeDevice
    ) -> [String: String] {
        var env: [String: String] = [:]
        for name in ["PATH", "HOME", "TMPDIR", "USER", "LOGNAME", "LANG"] {
            if let value = parent[name] {
                env[name] = value
            }
        }
        // The key goes through the environment, not the argument list, which any process can read.
        env["LLAMA_API_KEY"] = apiKey
        if device == .mainProcessor {
            // "--device none" alone still has the graphics code translated at the start, and that
            // may be the very thing that does not come to an end.
            env["GGML_METAL_DEVICES"] = "0"
        }
        return env
    }

    private enum StartOutcome {
        /// Ready, replaced by a newer request, or failed for a reason that is the same on every
        /// device. `state` says which; there is nothing more to do.
        case settled
        /// The process ended or was not ready in time, with what it printed.
        case failed(String)
    }

    /// One start of the server, until it is ready, has ended or has taken too long.
    private func startServer(on device: ComputeDevice, modelName: String, generation: Int) async -> StartOutcome {
        guard let chosenPort = Self.availableLoopbackPort(preferred: preferredPort) else {
            state = .failed("No free local port for the grammar model")
            return .settled
        }

        state = .starting
        self.device = device
        stderrBuffer = ""
        port = chosenPort
        let key = Self.makeAPIKey()
        apiKey = key

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: binaryPath)
        proc.arguments = Self.serverArguments(
            modelPath: modelPath, port: chosenPort, device: device
        )
        if let runtimeDirectoryPath {
            proc.currentDirectoryURL = URL(fileURLWithPath: runtimeDirectoryPath, isDirectory: true)
        }
        proc.environment = Self.serverEnvironment(
            parent: ProcessInfo.processInfo.environment,
            apiKey: key,
            device: device
        )
        proc.standardOutput = FileHandle.nullDevice

        let errPipe = Pipe()
        proc.standardError = errPipe
        errPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                // End of file (the server exited). Without this the handler is called in a tight
                // loop forever and pins a CPU core.
                handle.readabilityHandler = nil
                return
            }
            guard let chunk = String(data: data, encoding: .utf8) else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.stderrBuffer += chunk
                if self.stderrBuffer.count > 2000 {
                    self.stderrBuffer = String(self.stderrBuffer.suffix(1200))
                }
            }
        }
        proc.terminationHandler = { [weak self] finished in
            Task { @MainActor [weak self] in
                self?.handleTermination(of: finished)
            }
        }

        do {
            try proc.run()
            self.process = proc
            self.runningModelPath = modelPath
            loadedFile = LoadedFile(atPath: modelPath)
            toldToStayAwakeAt = .now
            lastKeyAt = .now
            writePidFile(pid: proc.processIdentifier)
        } catch {
            apiKey = ""
            state = .failed("Failed to launch llama-server: \(error.localizedDescription)")
            return .settled
        }

        // Time the Mac spends asleep does not count.
        let startedAt = ProcessInfo.processInfo.systemUptime
        while true {
            // A newer start request replaced this one (and stopped this process)
            guard generation == startGeneration, self.process === proc else { return .settled }
            if !proc.isRunning {
                // Its last lines may still be on their way through the pipe.
                try? await Task.sleep(nanoseconds: 50_000_000)
                guard generation == startGeneration, self.process === proc else { return .settled }
                endProcess()
                return .failed(startProblem("ended with exit code \(proc.terminationStatus)", on: device))
            }
            // Ready only when OUR child holds the listening socket. A health answer alone could come
            // from any other process that grabbed the port first.
            if Self.processIsListening(pid: proc.processIdentifier, port: chosenPort), await isHealthy() {
                guard generation == startGeneration, self.process === proc else { return .settled }
                // Ended right after its answer: the next round reports it.
                guard proc.isRunning else { continue }
                state = .ready(modelName: modelName)
                return .settled
            }
            // The health check above may have taken a moment, and somebody may have pressed Stop.
            guard generation == startGeneration, self.process === proc else { return .settled }
            let waited = ProcessInfo.processInfo.systemUptime - startedAt
            if waited >= startTimeLimit {
                endProcess()
                return .failed(startProblem("was not ready after \(Int(waited)) seconds", on: device))
            }
            if waited >= slowStartAfter, state == .starting {
                state = .preparing
            }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
    }

    private func startProblem(_ whatHappened: String, on device: ComputeDevice) -> String {
        let place = device == .graphicsProcessor ? "graphics processor" : "main processor"
        let lastLines = stderrBuffer.split(separator: "\n").suffix(12).joined(separator: "\n")
        return "On the \(place), llama-server \(whatHappened).\n\(lastLines)"
    }

    public func stop() {
        guard process != nil else {
            if state == .starting || state == .preparing {
                state = .stopped
            }
            return
        }
        endProcess()
        state = .stopped
    }

    /// Ends the server process, if there is one, and forgets it. The state is the caller's to set.
    private func endProcess() {
        guard let proc = process else { return }
        // Clear first so the termination handler treats this exit as expected
        process = nil
        runningModelPath = nil
        apiKey = ""
        if proc.isRunning {
            proc.terminate()
            let deadline = Date().addingTimeInterval(2.0)
            while proc.isRunning && Date() < deadline {
                Thread.sleep(forTimeInterval: 0.05)
            }
            if proc.isRunning {
                kill(proc.processIdentifier, SIGKILL)
            }
        }
        removePidFile()
    }

    private struct LoadedFile: Equatable {
        let number: Int?, bytes: Int?, changed: Date?

        init(atPath path: String) {
            let attributes = try? FileManager.default.attributesOfItem(atPath: path)
            number = attributes?[.systemFileNumber] as? Int
            bytes = attributes?[.size] as? Int
            changed = attributes?[.modificationDate] as? Date
        }
    }

    /// After so long without a key the first one sends the model something small to do (`LlamaNextWordScorer.warmUp`).
    nonisolated static let restBeforeWarmUp: TimeInterval = 2

    /// Somebody writes or looks at a text. The first question after a rest takes the model longer than those behind it, and its
    /// server may even be asleep (`restBeforeSleep`).
    ///
    /// So the first key after a rest sends a question of its own: one that holds no text, whose answer nobody waits for, and never a
    /// second one before the first is answered. On a quiet M3 Ultra the answer about the first word then came after 27 ms and not 45 when ten
    /// seconds had passed without a key, and after 27 and not 34 when it was two. With less than that it made no difference, and little
    /// while other programs kept the graphics processor busy, which keeps it awake: 24 and not 26.
    /// It wakes the server as well, and while keys come without a rest there is one every few minutes, so that it knows that somebody
    /// is there. Somebody who only clicks is reading: a question about a text that stands there wakes it by itself.
    ///
    /// A server that is awake goes on with the file it has open, whatever happens to it. One that wakes up opens it again, and ends
    /// when it is gone: the app was replaced by another version in the meantime, or the file was deleted. Then it is started
    /// anew, with the model that is there now.
    /// - Parameter isWriting: false for a click, a paste, or another app that came to the front.
    public func stayAwake(isWriting: Bool, now: ContinuousClock.Instant = .now) {
        guard isServing else { return }
        let rest = now - toldToStayAwakeAt, mayBeAsleep = rest >= .seconds(Self.restBeforeSleep)
        if mayBeAsleep, LoadedFile(atPath: modelPath) != loadedFile {
            stop()
            announceStart()
            Task { await ensureReady() }
            return
        }
        guard isWriting else { return }
        let hasRested = now - lastKeyAt >= .seconds(Self.restBeforeWarmUp)
        lastKeyAt = now
        guard hasRested || rest >= .seconds(Self.restBeforeSleep / 4), !isWarmingUp,
              let server = wordJudgeEndpoint, let question = LlamaNextWordScorer.warmUp(server)
        else { return }
        toldToStayAwakeAt = now
        isWarmingUp = true
        Task { [session] in
            let answer = try? await session.data(for: question)
            isWarmingUp = false
            // Whatever was asked while it loaded its model came too late, and that is over (`ModelWordJudge.pause`)
            if answer != nil, mayBeAsleep, apiKey == server.apiKey { timesWoken += 1 }
        }
    }

    /// The server process ended on its own (crash, killed, out of memory).
    private func handleTermination(of finished: Process) {
        guard process === finished else { return }
        guard state.isReady else { return } // the start loop reports failures while starting
        process = nil
        runningModelPath = nil
        apiKey = ""
        removePidFile()
        state = .failed(Self.stoppedUnexpectedlyMessage(exitStatus: finished.terminationStatus))
    }

    public func isHealthy() async -> Bool {
        guard let url = URL(string: "http://127.0.0.1:\(port)/health") else { return false }
        var req = URLRequest(url: url)
        req.timeoutInterval = 1.5
        do {
            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                return false
            }
            guard let body = String(data: data, encoding: .utf8), body.contains("ok") else {
                return false
            }
            return true
        } catch {
            return false
        }
    }

    // MARK: - Leftover server from a previous run

    private var pidFilePath: String {
        (stateDirectory as NSString).appendingPathComponent("llama-server.pid")
    }

    private func writePidFile(pid: pid_t) {
        let fm = FileManager.default
        try? fm.createDirectory(
            atPath: stateDirectory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let resolved = URL(fileURLWithPath: binaryPath).resolvingSymlinksInPath().path
        try? "\(pid)\n\(resolved)\n".write(toFile: pidFilePath, atomically: true, encoding: .utf8)
    }

    private func removePidFile() {
        try? FileManager.default.removeItem(atPath: pidFilePath)
    }

    /// If the app crashed or was force-quit, its server keeps running with no owner. Stop exactly that
    /// process: the PID this app recorded, still running the same llama-server binary, and orphaned.
    /// Nothing else is ever signalled, whatever is listening on whichever port.
    private func terminateLeftoverServer() {
        defer { removePidFile() }
        guard let contents = try? String(contentsOfFile: pidFilePath, encoding: .utf8) else { return }
        let lines = contents.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        guard lines.count >= 2, let pid = pid_t(lines[0]), pid > 1 else { return }
        guard Self.executablePath(ofPid: pid) == lines[1],
              lines[1] == URL(fileURLWithPath: binaryPath).resolvingSymlinksInPath().path,
              Self.parentPid(ofPid: pid) == 1
        else { return }
        kill(pid, SIGTERM)
        let deadline = Date().addingTimeInterval(1.5)
        while Self.executablePath(ofPid: pid) == lines[1] && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
    }

    // MARK: - Process and socket checks

    nonisolated static func makeAPIKey() -> String {
        var generator = SystemRandomNumberGenerator()
        return (0..<32)
            .map { _ in String(format: "%02x", UInt8.random(in: .min ... .max, using: &generator)) }
            .joined()
    }

    /// The preferred port when it is free, otherwise a free port picked by the system.
    nonisolated static func availableLoopbackPort(preferred: Int) -> Int? {
        if (1...65535).contains(preferred), let port = bindLoopback(port: UInt16(preferred)) {
            return port
        }
        return bindLoopback(port: 0)
    }

    /// Binds 127.0.0.1:`port` (0 = any free port), reports the bound port and releases it.
    private nonisolated static func bindLoopback(port: UInt16) -> Int? {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0 else { return nil }

        var actual = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let named = withUnsafeMutablePointer(to: &actual) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getsockname(fd, $0, &length)
            }
        }
        guard named == 0 else { return nil }
        return Int(UInt16(bigEndian: actual.sin_port))
    }

    /// True when process `pid` itself holds a TCP socket listening on `port`.
    nonisolated static func processIsListening(pid: pid_t, port: Int) -> Bool {
        let needed = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard needed > 0 else { return false }
        let capacity = Int(needed) / MemoryLayout<proc_fdinfo>.stride + 16
        var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: capacity)
        let used = proc_pidinfo(
            pid, PROC_PIDLISTFDS, 0, &fds,
            Int32(capacity * MemoryLayout<proc_fdinfo>.stride)
        )
        guard used > 0 else { return false }
        let count = min(capacity, Int(used) / MemoryLayout<proc_fdinfo>.stride)

        for fd in fds.prefix(count) where fd.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
            var info = socket_fdinfo()
            let size = proc_pidfdinfo(
                pid, fd.proc_fd, PROC_PIDFDSOCKETINFO, &info,
                Int32(MemoryLayout<socket_fdinfo>.size)
            )
            guard size == Int32(MemoryLayout<socket_fdinfo>.size),
                  info.psi.soi_kind == Int32(SOCKINFO_TCP)
            else { continue }
            let tcp = info.psi.soi_proto.pri_tcp
            let localPort = Int(UInt16(bigEndian: UInt16(truncatingIfNeeded: tcp.tcpsi_ini.insi_lport)))
            if localPort == port && tcp.tcpsi_state == Int32(TSI_S_LISTEN) {
                return true
            }
        }
        return false
    }

    nonisolated static func executablePath(ofPid pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return URL(fileURLWithPath: String(cString: buffer)).resolvingSymlinksInPath().path
    }

    nonisolated static func parentPid(ofPid pid: pid_t) -> pid_t? {
        var info = proc_bsdinfo()
        let size = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdinfo>.size))
        guard size == Int32(MemoryLayout<proc_bsdinfo>.size) else { return nil }
        return pid_t(info.pbi_ppid)
    }
}
