import Foundation
import Combine

@MainActor
public final class LlamaServerManager: ObservableObject {
    @Published public private(set) var state: LlamaServerState = .stopped
    @Published public private(set) var isUsingAppleIntelligence: Bool = false

    public private(set) var port: Int
    public private(set) var modelPath: String
    public let binaryPath: String
    public let runtimeDirectoryPath: String?

    private var process: Process?
    private var startedByUs: Bool = false
    private var stderrBuffer: String = ""

    public static func resolveBundledRuntime() -> (binary: String, runtimeDir: String?) {
        let bundleURL = Bundle.main.bundleURL
        let runtimeDir = bundleURL.appendingPathComponent("Contents/Runtime")
        let bundledBin = runtimeDir.appendingPathComponent("llama-server").path
        if FileManager.default.isExecutableFile(atPath: bundledBin) {
            return (bundledBin, runtimeDir.path)
        }
        return ("/opt/homebrew/bin/llama-server", nil)
    }

    public init(
        port: Int = AppSettings.defaultServerPort,
        modelPath: String = AppSettings.defaultModelPath,
        binaryPath: String? = nil
    ) {
        self.port = port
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

    /// Unified startup:
    /// - `localGGUF` (default): uses the bundled/installed local GGUF (~44 ms Metal GPU, 100% offline);
    ///   when no local GGUF is installed yet (Lite DMG), downloads Gemma 3 1B via `ModelDownloader`.
    /// - `appleIntelligence` (optional): uses Apple's built-in 0 MB FoundationModels engine.
    public func ensureReady(
        engineMode: GrammarEngineMode,
        settings: AppSettings? = nil,
        downloader: ModelDownloader? = nil
    ) async {
        let fm = FileManager.default

        // 1. Explicit Apple Intelligence mode
        if engineMode == .appleIntelligence {
            let appleReady = await AppleFoundationGrammarEngine.probeAvailability(forceRefresh: true)
            if appleReady {
                stop()
                stopStaleServerOnWriteRightPortOnly()
                isUsingAppleIntelligence = true
                state = .ready(modelName: "Apple Intelligence · Built-in 0 MB")
                return
            } else {
                stop()
                isUsingAppleIntelligence = false
                state = .failed(AppleFoundationGrammarEngine.availabilityDescription)
                return
            }
        }

        // 2. Check for an existing bundled or installed local GGUF model (fastest: ~46 ms on Metal GPU)
        var resolvedLocalModel: String?
        if fm.fileExists(atPath: modelPath) {
            resolvedLocalModel = modelPath
        } else if let bundled = AppSettings.bundledModelPath(), fm.fileExists(atPath: bundled) {
            resolvedLocalModel = bundled
        } else if let existing = AppSettings.availableModels().first(where: { fm.fileExists(atPath: $0) }) {
            resolvedLocalModel = existing
        }

        if let resolvedLocalModel {
            isUsingAppleIntelligence = false
            modelPath = resolvedLocalModel
            settings?.modelPath = resolvedLocalModel
            await ensureRunning()
            return
        }

        isUsingAppleIntelligence = false

        // 3. Lite DMG fallback when no local GGUF is installed yet: download Gemma 3 1B
        if let downloader {
            state = .downloading(progress: 0, detail: "Downloading \(ModelDownloader.defaultLiteModel.displayName)...")
            if let downloadedPath = await downloader.download(ModelDownloader.defaultLiteModel) {
                modelPath = downloadedPath
                settings?.modelPath = downloadedPath
            } else {
                state = .failed(downloader.errorMessage ?? "Model download canceled")
                return
            }
        }

        await ensureRunning()
    }

    public func ensureRunning() async {
        let modelName = AppSettings.displayName(forModelPath: modelPath)

        // Reuse an already-healthy server on our dedicated port ONLY if it's serving the same model filename
        if await isHealthy(matchingModelPath: modelPath) {
            state = .ready(modelName: modelName)
            return
        }

        // If an older server on our dedicated WriteRight port (18495) is serving a different model, stop it cleanly
        if await isHealthy(matchingModelPath: nil) {
            if startedByUs {
                stop()
            } else {
                stopStaleServerOnWriteRightPortOnly()
            }
        }

        let fm = FileManager.default
        guard fm.isExecutableFile(atPath: binaryPath) else {
            state = .failed("llama-server not found at \(binaryPath)")
            return
        }
        guard fm.fileExists(atPath: modelPath) else {
            state = .failed("Model not found at \(modelPath)")
            return
        }

        state = .starting
        stderrBuffer = ""

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: binaryPath)
        proc.arguments = [
            "-m", modelPath,
            "--host", "127.0.0.1",
            "--port", String(port),
            "-c", "2048",
            "-np", "1",
            "--no-webui",
            "--reasoning-budget", "0",
            "-ngl", "99"
        ]
        if let runtimeDirectoryPath {
            proc.currentDirectoryURL = URL(fileURLWithPath: runtimeDirectoryPath, isDirectory: true)
        }
        var env = ProcessInfo.processInfo.environment
        env.removeValue(forKey: "GGML_BACKEND_PATH")
        env.removeValue(forKey: "DYLD_LIBRARY_PATH")
        proc.environment = env
        proc.standardOutput = FileHandle.nullDevice

        let errPipe = Pipe()
        proc.standardError = errPipe
        errPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let chunk = String(data: data, encoding: .utf8) else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.stderrBuffer += chunk
                if self.stderrBuffer.count > 2000 {
                    self.stderrBuffer = String(self.stderrBuffer.suffix(1200))
                }
            }
        }

        do {
            try proc.run()
            self.process = proc
            self.startedByUs = true
        } catch {
            state = .failed("Failed to launch llama-server: \(error.localizedDescription)")
            return
        }

        for _ in 0..<100 {
            if !proc.isRunning {
                let tail = stderrBuffer
                    .split(separator: "\n")
                    .suffix(3)
                    .joined(separator: " | ")
                state = .failed("llama-server exited (\(proc.terminationStatus)): \(tail)")
                self.process = nil
                self.startedByUs = false
                return
            }
            if await isHealthy(matchingModelPath: nil) {
                state = .ready(modelName: modelName)
                return
            }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }

        state = .failed("Timed out waiting for llama-server on 127.0.0.1:\(port)")
    }

    public func restart(
        modelPath newModelPath: String,
        port newPort: Int? = nil,
        engineMode: GrammarEngineMode = .localGGUF,
        settings: AppSettings? = nil,
        downloader: ModelDownloader? = nil
    ) async {
        stop()
        self.modelPath = newModelPath
        if let newPort {
            self.port = newPort
        }
        await ensureReady(engineMode: engineMode, settings: settings, downloader: downloader)
    }

    public func stop() {
        guard startedByUs, let proc = process else {
            if case .starting = state {
                state = .stopped
            }
            return
        }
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
        process = nil
        startedByUs = false
        state = .stopped
    }

    /// Stops only a leftover llama-server bound strictly to WriteRight's dedicated port (e.g., 18495).
    /// NEVER touches any other llama-server port on the system.
    private func stopStaleServerOnWriteRightPortOnly() {
        guard port == AppSettings.defaultServerPort else { return }
        let lsof = Process()
        lsof.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        lsof.arguments = ["-t", "-iTCP:\(port)", "-sTCP:LISTEN"]
        let pipe = Pipe()
        lsof.standardOutput = pipe
        lsof.standardError = FileHandle.nullDevice
        do {
            try lsof.run()
            lsof.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            if let text = String(data: data, encoding: .utf8) {
                for line in text.split(separator: "\n") {
                    if let pid = Int32(line.trimmingCharacters(in: .whitespaces)) {
                        kill(pid, SIGTERM)
                    }
                }
                Thread.sleep(forTimeInterval: 0.4)
            }
        } catch {
            // ignore
        }
    }

    public func isHealthy(matchingModelPath expectedPath: String? = nil) async -> Bool {
        guard let url = URL(string: "http://127.0.0.1:\(port)/health") else { return false }
        var req = URLRequest(url: url)
        req.timeoutInterval = 1.5
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                return false
            }
            guard let body = String(data: data, encoding: .utf8), body.contains("ok") else {
                return false
            }
            if let expectedPath, let propsURL = URL(string: "http://127.0.0.1:\(port)/props") {
                var pReq = URLRequest(url: propsURL)
                pReq.timeoutInterval = 1.5
                if let (pData, _) = try? await URLSession.shared.data(for: pReq),
                   let pStr = String(data: pData, encoding: .utf8)
                {
                    let expectedFile = (expectedPath as NSString).lastPathComponent
                    return pStr.contains(expectedFile)
                }
            }
            return true
        } catch {
            return false
        }
    }
}
