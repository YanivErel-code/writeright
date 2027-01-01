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
    @Published public private(set) var isUsingAppleIntelligence: Bool = false

    /// Port the app's own server listens on. This is the preferred port unless something else holds it.
    @Published public private(set) var port: Int
    public private(set) var modelPath: String
    public let binaryPath: String
    public let runtimeDirectoryPath: String?

    /// Secret for the current server process; empty while no server is running.
    public private(set) var apiKey: String = ""

    /// Asked every time a start finds no installed model and would have to download one: at launch,
    /// from Retry and Start, and when the engine is switched back to the local model. Returns true
    /// when the user agrees. The default refuses, so a caller that forgets to set it can never start
    /// a download nobody agreed to.
    public var confirmModelDownload: @MainActor () async -> Bool = { false }

    nonisolated public static let noModelMessage = "No language model installed. Download one in Settings, or switch to Apple Intelligence."

    /// Both starts failed, on the graphics processor and on the main processor. What the model's
    /// process printed is in `failureDetails`.
    nonisolated public static let couldNotStartMessage = "The language model could not be started. Try again in WriteRight's window, or restart this Mac."

    /// Shown with a ready model that had to be started without the graphics processor.
    public var mainProcessorNote: String { Self.mainProcessorNote(modelPath: modelPath) }

    nonisolated static func mainProcessorNote(modelPath: String) -> String {
        "It could not be started on the graphics processor, so it runs on the main processor. A check takes several times as long there."
            + (MeasuredModel.largeReader.isNamed(in: modelPath) ? " The smaller model in Settings is faster." : "")
    }

    /// What the server computes on. Every start tries the graphics processor first.
    @Published public private(set) var device: ComputeDevice = .graphicsProcessor

    /// What the model's process printed before it gave up, for someone who wants to look into it;
    /// nil when the present state has no such text.
    @Published public private(set) var failureDetails: String?

    /// The model's process ended by itself while it was in use.
    nonisolated public static func stoppedUnexpectedlyMessage(exitStatus: Int32) -> String {
        "The language model stopped unexpectedly (exit \(exitStatus))."
    }

    /// The model fetched when none is installed, and where installed models are looked for.
    private let liteModel: DownloadableModelSpec
    private let otherInstalledModels: @MainActor () -> [String]

    /// True while the app's own server process is alive and ready. Text is only sent when this holds.
    public var isServing: Bool {
        Self.isServing(
            ready: state.isReady,
            usingAppleIntelligence: isUsingAppleIntelligence,
            ownProcessRunning: process?.isRunning ?? false
        )
    }

    /// The rule behind `isServing`, on its own.
    nonisolated static func isServing(ready: Bool, usingAppleIntelligence: Bool, ownProcessRunning: Bool) -> Bool {
        ready && !usingAppleIntelligence && ownProcessRunning
    }

    /// Where the instant typo fixer may ask which of several equally close words a sentence calls
    /// for: this app's own server while it is running, and only with a model the confidence rule was
    /// measured on, in the way it was measured. Nil in every other case (starting, stopped, Apple
    /// Intelligence, another model), and the fixer then decides without the model.
    public var wordJudgeEndpoint: LlamaNextWordScorer.Endpoint? {
        Self.wordJudgeEndpoint(
            isServing: isServing, port: port, apiKey: apiKey, modelPath: modelPath, measured: measuredModel, timesWoken: timesWoken
        )
    }

    /// The rule behind `wordJudgeEndpoint`, on its own. `isServing` is false with Apple
    /// Intelligence as the engine, whatever else is running.
    nonisolated static func wordJudgeEndpoint(
        isServing: Bool,
        port: Int,
        apiKey: String,
        modelPath: String,
        measured: MeasuredModel? = nil,
        timesWoken: Int = 0
    ) -> LlamaNextWordScorer.Endpoint? {
        guard isServing, !apiKey.isEmpty, let asking = wordAsking(path: modelPath, measured: measured) else { return nil }
        return LlamaNextWordScorer.Endpoint(port: port, apiKey: apiKey, asking: asking, timesWoken: timesWoken)
    }

    /// How a model is asked about single words, or nil for one that is not. Those trained for WriteRight are
    /// (`MeasuredModel.wordAsking`), whatever their files are called; and a version of them that was not recognised,
    /// by its name.
    nonisolated static func wordAsking(path: String, measured: MeasuredModel?) -> WordAsking? {
        (measured ?? .named(in: path))?.wordAsking
    }

    nonisolated public static func isMeasuredJudgeModel(path: String, measured: MeasuredModel? = nil) -> Bool {
        wordAsking(path: path, measured: measured) != nil
    }

    /// Which measured model the server was started with. Asked once per start and not of the file at
    /// `modelPath`: that one may be replaced while the server goes on with what it has loaded.
    public private(set) var measuredModel: MeasuredModel?
    var recognise: @Sendable (_ path: String) -> MeasuredModel? = { MeasuredModel.recognise(atPath: $0) }

    private var preferredPort: Int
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
        modelPath: String = AppSettings.defaultModelPath,
        binaryPath: String? = nil,
        stateDirectory: String = AppSettings.appSupportRunDirectory,
        liteModel: DownloadableModelSpec = LargerModelPlan.current.liteModel,
        startTimeLimit: TimeInterval = 150,
        slowStartAfter: TimeInterval = 3,
        otherInstalledModels: @escaping @MainActor () -> [String] = LlamaServerManager.bundledAndDownloadedModels
    ) {
        self.port = port
        self.preferredPort = port
        self.stateDirectory = stateDirectory
        self.liteModel = liteModel
        self.startTimeLimit = startTimeLimit
        self.slowStartAfter = slowStartAfter
        self.otherInstalledModels = otherInstalledModels
        self.modelPath = modelPath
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
    /// say for a moment that the model is not running. Does nothing when there is no model to start.
    public func announceStart(engineMode: GrammarEngineMode) {
        guard state == .stopped else { return }
        if engineMode == .appleIntelligence || installedLocalModelPath() != nil {
            state = .starting
        }
    }

    /// Unified startup:
    /// - `localGGUF` (default): uses the bundled/installed local GGUF (Metal GPU, 100% offline);
    ///   when no local GGUF is installed yet (Lite DMG), downloads one (`LargerModelPlan`) via `ModelDownloader`.
    /// - `appleIntelligence` (optional): uses Apple's built-in 0 MB FoundationModels engine.
    public func ensureReady(
        engineMode: GrammarEngineMode,
        settings: AppSettings? = nil,
        downloader: ModelDownloader? = nil
    ) async {
        failureDetails = nil
        // 1. Explicit Apple Intelligence mode
        if engineMode == .appleIntelligence {
            let appleReady = await AppleFoundationGrammarEngine.probeAvailability(forceRefresh: true)
            if appleReady {
                stop()
                isUsingAppleIntelligence = true
                state = .ready(modelName: "Apple Intelligence (built into macOS)")
                return
            } else {
                stop()
                isUsingAppleIntelligence = false
                state = .failed(AppleFoundationGrammarEngine.availabilityDescription)
                return
            }
        }

        // 2. Check for an existing bundled or installed local GGUF model (the fastest)
        if let resolvedLocalModel = installedLocalModelPath() {
            isUsingAppleIntelligence = false
            modelPath = resolvedLocalModel
            settings?.modelPath = resolvedLocalModel
            await ensureRunning()
            return
        }

        isUsingAppleIntelligence = false

        // 3. No local GGUF is installed yet (Lite DMG). Every caller ends up here (launch, Retry,
        //    Start, the engine picker), so this is where the user is asked: an app that promises to
        //    work locally must not open a network connection on its own.
        guard let downloader, await confirmModelDownload() else {
            state = .failed(Self.noModelMessage)
            return
        }
        state = .downloading(progress: 0, detail: ModelDownloader.startingLine(modelName: liteModel.displayName))
        let downloadedPath = await downloader.download(liteModel)

        // The download takes minutes. If the user switched to Apple Intelligence meanwhile, that
        // engine is in charge now: keep the file for later, but leave its status alone and do not
        // start a server nobody is using.
        if let settings, settings.engineMode != .localGGUF {
            return
        }
        guard let downloadedPath else {
            state = .failed(downloader.errorMessage ?? "Model download canceled")
            return
        }
        modelPath = downloadedPath
        settings?.modelPath = downloadedPath

        await ensureRunning()
    }

    /// The local model that would be used right now, or nil when none is installed (Lite build before
    /// its first download).
    public func installedLocalModelPath() -> String? {
        let fm = FileManager.default
        if fm.fileExists(atPath: modelPath) {
            return modelPath
        }
        return otherInstalledModels().first(where: { fm.fileExists(atPath: $0) })
    }

    /// The model shipped inside the app (full build), then the ones in the models folder.
    public static func bundledAndDownloadedModels() -> [String] {
        bundledAndDownloadedModels(resources: Bundle.main.resourceURL?.path, models: AppSettings.appSupportModelsDirectory)
    }

    static func bundledAndDownloadedModels(resources: String?, models: String) -> [String] {
        [AppSettings.bundledModelPath(in: resources)].compactMap { $0 }
            + AppSettings.availableModels(inFolders: AppSettings.modelFolders(resources: resources, models: models))
    }

    public func ensureRunning() async {
        let modelName = AppSettings.displayName(forModelPath: modelPath)

        // Our own server is already up with this model
        if let running = process, running.isRunning, runningModelPath == modelPath, await isHealthy() {
            state = .ready(modelName: modelName)
            return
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
        guard fm.fileExists(atPath: modelPath) else {
            state = .failed("Model not found at \(modelPath)")
            return
        }

        // Reads 4 MB of the file, which takes some milliseconds: not on the main thread
        state = .starting
        let path = modelPath, recognise = recognise
        let recognised = await Task.detached(priority: .userInitiated) { recognise(path) }.value
        // A newer start, or somebody pressed Stop
        guard generation == startGeneration, state == .starting else { return }
        measuredModel = recognised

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

    /// `measured`: what the model was recognised as; it has no value of its own, so that no start forgets it.
    nonisolated static func serverArguments(modelPath: String, port: Int, device: ComputeDevice, measured: MeasuredModel?) -> [String] {
        var arguments = [
            "-m", modelPath,
            "--host", "127.0.0.1",
            "--port", String(port),
            "-c", String(measured?.isReader == true ? contextOfAReader : 2048),
            "-np", "1",
            "--no-webui",
            "--no-slots",
            "--reasoning-budget", "0",
            // Every question begins with the same 200 tokens of instructions. The Gemma models can only
            // pick up behind them when all of it is kept, and not only the last 512 tokens; without
            // this they were read anew each time. The answers are the same, and a check takes a fifth
            // to a third less (small model: 38 instead of 44 ms, larger one: 81 instead of 115).
            "--swa-full"
        ]
        if measured != nil { arguments += guessingAhead }
        if measured?.isReader == true { arguments += keepingNoEarlierText }
        if sleeps(measured) { arguments += ["--sleep-idle-seconds", String(Int(restBeforeSleep))] }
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
    /// Only for the models this was measured with (`GuessingAheadLiveTests`): a reply takes a third less
    /// time, and the suggestions are the same.
    nonisolated static let guessingAhead = [
        "--spec-type", "ngram-simple",
        "--spec-ngram-simple-size-n", "2",
        "--spec-ngram-simple-size-m", "8",
        "--spec-ngram-simple-min-hits", "1"
    ]

    /// The server puts what it has read aside, up to 8 GB of it, when the next question begins in another
    /// way. A reader's questions are nothing but the texts, and no two begin alike: 200 sentences took
    /// 950 MB, and never helped. (With the other models every question begins with the same
    /// instructions, and it helps when a question about a word came in between.)
    nonisolated static let keepingNoEarlierText = ["--cache-ram", "0"]

    /// How many tokens of text and reply together the server of a reader keeps room for. It takes all of the memory at the
    /// start, whether it is ever used or not: 112 KB a token with 28 layers, so 112 MB less than with 2048.
    ///
    /// Nothing is lost by it. A reply has at most 512 tokens (`LocalGrammarLLM.tokenLimit`), one that is cut off there is
    /// never offered, and the text in front of it is about as long. The longest text of the shortcut (1,500 characters)
    /// takes some 370 tokens in English and its reply as many: 70 such texts got the same answers to the last letter. A
    /// text in another script can have more than there is room for. It is not sent (`TextPart`), and where the server
    /// does refuse one, it stays as it was typed (`LocalGrammarLLM.isTooLong`). (Every other model gets instructions
    /// and examples in front of the text, and keeps 2048.)
    nonisolated static let contextOfAReader = 1024

    /// When nobody has asked anything for this long, the server of the small reader lets go of the model and of all it keeps for it: of
    /// 510 MB some 130 are left. The next question loads the model again. That took 0.1 to 0.2 s on an M4 Max, in each of more
    /// than 200 times: after two seconds and after minutes, with the graphics processor busy, on the main processor, and with
    /// a file that macOS had to read from the disk again. It begins with the first key (`stayAwake`), and no question about the first
    /// word behind it came later than its 80 ms, also where that word had only two or three letters. Where it does, on a slower Mac,
    /// that word goes by its letters, and the next one is asked about again (`timesWoken`).
    ///
    /// People read and think for minutes between two sentences. That is no rest: the model is there then.
    nonisolated static let restBeforeSleep: TimeInterval = 600

    /// Not the 1.7B: it takes 0.23 s to load on the same Mac, and when the first word was finished 150 ms after the first key, nine of
    /// ten questions about it came too late. Whoever chose that one chose it for what it finds.
    nonisolated static func sleeps(_ measured: MeasuredModel?) -> Bool { measured == .compactReader }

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
            modelPath: modelPath, port: chosenPort, device: device, measured: measuredModel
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

    /// Another model, or another port: ends the server and starts one with the new one. Nothing happens when the server that
    /// runs, or is on its way, was started with both already. One change in Settings can arrive here twice (a download
    /// that is done also changes the chosen model, and so does a start that found another file), and a model of more than
    /// a gigabyte is not loaded a second time for that. A server that does not answer is for `ensureReady`.
    public func restart(
        modelPath newModelPath: String,
        port newPort: Int? = nil,
        engineMode: GrammarEngineMode = .localGGUF,
        settings: AppSettings? = nil,
        downloader: ModelDownloader? = nil
    ) async {
        if engineMode == .localGGUF, process?.isRunning == true, runningModelPath == newModelPath, newPort ?? preferredPort == preferredPort { return }
        stop()
        self.modelPath = newModelPath
        if let newPort {
            self.preferredPort = newPort
        }
        await ensureReady(engineMode: engineMode, settings: settings, downloader: downloader)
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
    /// seconds had passed without a key (the small reader; 29 and not 45 with the large one), and after 27 and not 34 when it was two
    /// (32 and not 41). With less than that it made no difference, and little while other programs kept the graphics processor busy,
    /// which keeps it awake: 24 and not 26, and 36 and not 42 with the large one.
    /// It wakes the server as well, and while keys come without a rest there is one every few minutes, so that it knows that somebody
    /// is there. Somebody who only clicks is reading: a question about a text that stands there wakes it by itself.
    ///
    /// A server that is awake goes on with the file it has open, whatever happens to it. One that wakes up opens it again, and ends
    /// when it is gone: the app was replaced by another version in the meantime, or the file was deleted. Then it is started
    /// anew, with the model that is there now.
    /// - Parameter isWriting: false for a click, a paste, or another app that came to the front.
    public func stayAwake(isWriting: Bool, settings: AppSettings?, now: ContinuousClock.Instant = .now) {
        guard isServing else { return }
        let sleeps = Self.sleeps(measuredModel), rest = now - toldToStayAwakeAt
        let mayBeAsleep = sleeps && rest >= .seconds(Self.restBeforeSleep)
        if mayBeAsleep, LoadedFile(atPath: modelPath) != loadedFile {
            stop()
            announceStart(engineMode: .localGGUF)
            Task { await ensureReady(engineMode: .localGGUF, settings: settings) }
            return
        }
        guard isWriting else { return }
        let hasRested = now - lastKeyAt >= .seconds(Self.restBeforeWarmUp)
        lastKeyAt = now
        guard hasRested || sleeps && rest >= .seconds(Self.restBeforeSleep / 4), !isWarmingUp,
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
