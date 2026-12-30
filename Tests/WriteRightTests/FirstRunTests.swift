import AppKit
import XCTest
@testable import WriteRightCore

/// What a new user meets in the first minutes: the model download of the Lite build, the status
/// texts, and the standard shortcuts in WriteRight's own window.
final class FirstRunTests: XCTestCase {
    /// The download line gives the size once, not twice.
    func testDownloadLineNamesTheModelWithoutItsSize() {
        XCTAssertEqual(
            ModelDownloader.statusLine(
                modelName: ModelDownloader.defaultLiteModel.displayName,
                downloadedMB: 323.4,
                totalMB: 769,
                isWaitingForNetwork: false
            ),
            "Downloading Gemma 3 1B: 323 of 769 MB"
        )
        XCTAssertEqual(
            ModelDownloader.statusLine(modelName: "Gemma 3 1B (769 MB)", downloadedMB: 0, totalMB: 769, isWaitingForNetwork: true),
            "Waiting for a network connection to download Gemma 3 1B…"
        )
    }

    private var tempDirectories: [String] = []
    private var openSockets: [Int32] = []

    override func tearDown() {
        for fd in openSockets { close(fd) }
        openSockets = []
        for dir in tempDirectories { try? FileManager.default.removeItem(atPath: dir) }
        tempDirectories = []
        super.tearDown()
    }

    private func tempDirectory() -> String {
        let dir = NSTemporaryDirectory() + "writeright-firstrun-\(UUID().uuidString)"
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        tempDirectories.append(dir)
        return dir
    }

    /// A local port that accepts connections and never answers: a download from it starts and then
    /// stays in progress for as long as the test needs, without touching the network.
    private func stalledServerPort() throws -> Int {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        XCTAssertGreaterThanOrEqual(fd, 0)
        openSockets.append(fd)
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0
        address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        XCTAssertEqual(bound, 0)
        XCTAssertEqual(listen(fd, 4), 0)
        var actual = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &actual) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &length) }
        }
        return Int(UInt16(bigEndian: actual.sin_port))
    }

    private func stalledModel(filename: String = "test-model.gguf") throws -> DownloadableModelSpec {
        DownloadableModelSpec(
            id: filename,
            displayName: "Test Model",
            filename: filename,
            url: URL(string: "http://127.0.0.1:\(try stalledServerPort())/\(filename)")!,
            approxSizeMB: 1,
            sizeBytes: 1_000_000,
            sha256: String(repeating: "0", count: 64)
        )
    }

    /// A manager on a machine with no model at all, whatever is installed on the Mac running the tests.
    @MainActor
    private func managerWithoutAnyModel(liteModel: DownloadableModelSpec) -> LlamaServerManager {
        LlamaServerManager(
            port: AppSettings.defaultServerPort + 3,
            modelPath: "/nonexistent/model.gguf",
            binaryPath: "/nonexistent/llama-server",
            stateDirectory: tempDirectory(),
            liteModel: liteModel,
            otherInstalledModels: { [] }
        )
    }

    @MainActor
    private func waitUntil(_ what: String, timeout: TimeInterval = 5, _ condition: () -> Bool) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline {
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertTrue(condition(), "Timed out waiting until \(what)")
    }

    // MARK: - The Lite build's model download

    @MainActor
    func testNoDownloadStartsUnlessTheUserAgreesEachTime() async throws {
        let manager = managerWithoutAnyModel(liteModel: try stalledModel())
        let downloader = ModelDownloader(modelsDirectory: tempDirectory())
        let noModel = LlamaServerState.failed(LlamaServerManager.noModelMessage)

        // Nobody wired up the question: refuse, never download silently
        await manager.ensureReady(engineMode: .localGGUF, downloader: downloader)
        XCTAssertEqual(manager.state, noModel)
        XCTAssertFalse(downloader.isDownloading)

        // "Not Now": no download, and the next attempt (Retry, Start, the engine picker) asks again
        var asked = 0
        manager.confirmModelDownload = { asked += 1; return false }
        await manager.ensureReady(engineMode: .localGGUF, downloader: downloader)
        XCTAssertEqual(asked, 1)
        XCTAssertEqual(manager.state, noModel)
        XCTAssertFalse(downloader.isDownloading)
        await manager.restart(modelPath: "/nonexistent/model.gguf", downloader: downloader)
        XCTAssertEqual(asked, 2, "A declined download must be asked about again, not started by Retry")
        XCTAssertFalse(downloader.isDownloading)

        // Without a downloader there is nothing to ask about
        await manager.ensureReady(engineMode: .localGGUF, downloader: nil)
        XCTAssertEqual(asked, 2)

        // "Download": now, and only now, it starts
        manager.confirmModelDownload = { asked += 1; return true }
        let start = Task { @MainActor in
            await manager.ensureReady(engineMode: .localGGUF, downloader: downloader)
        }
        await waitUntil("the download is running") { downloader.isDownloading }
        XCTAssertEqual(asked, 3)
        guard case .downloading = manager.state else {
            return XCTFail("Expected the downloading state, got \(manager.state)")
        }
        downloader.cancel()
        await start.value
        XCTAssertEqual(manager.state, .failed("Model download canceled"))
    }

    @MainActor
    func testADownloadThatOutlivesASwitchToAppleIntelligenceDoesNotTakeOver() async throws {
        let defaults = try TestDefaults.make(self)
        let settings = AppSettings(defaults: defaults)
        settings.engineMode = .localGGUF

        let manager = managerWithoutAnyModel(liteModel: try stalledModel())
        manager.confirmModelDownload = { true }
        let downloader = ModelDownloader(modelsDirectory: tempDirectory())

        let start = Task { @MainActor in
            await manager.ensureReady(engineMode: .localGGUF, settings: settings, downloader: downloader)
        }
        await waitUntil("the download is running") { downloader.isDownloading }
        let stateDuringDownload = manager.state

        // The user picks Apple Intelligence while it downloads, and the download then ends
        settings.engineMode = .appleIntelligence
        downloader.cancel()
        await start.value

        // The request that started the download must not report on, or start, the local engine now
        XCTAssertEqual(manager.state, stateDuringDownload)
        XCTAssertFalse(manager.isServing)
    }

    @MainActor
    func testASecondRequestJoinsTheRunningDownload() async throws {
        let spec = try stalledModel()
        let downloader = ModelDownloader(modelsDirectory: tempDirectory())

        var firstDone = false, secondDone = false
        var firstPath: String?, secondPath: String?
        let first = Task { @MainActor in
            firstPath = await downloader.download(spec)
            firstDone = true
        }
        await waitUntil("the download is running") { downloader.isDownloading }
        let runningTask = downloader.currentTask
        let second = Task { @MainActor in
            secondPath = await downloader.download(spec)
            secondDone = true
        }
        try? await Task.sleep(nanoseconds: 150_000_000)

        // The second request waits for the same download: no second one, and no early "failed"
        XCTAssertFalse(secondDone, "A request for the file being downloaded must wait for it")
        XCTAssertTrue(downloader.currentTask === runningTask)

        // A different file is not what is being downloaded
        let other = await downloader.download(try stalledModel(filename: "other-model.gguf"))
        XCTAssertNil(other)
        XCTAssertTrue(downloader.isDownloading)

        downloader.cancel()
        await first.value
        await second.value
        XCTAssertTrue(firstDone && secondDone)
        XCTAssertNil(firstPath)
        XCTAssertNil(secondPath)
        XCTAssertFalse(downloader.isDownloading)
    }

    @MainActor
    func testOfflineIsShownAndStaleReportsAreIgnored() async throws {
        let spec = try stalledModel()
        let downloader = ModelDownloader(modelsDirectory: tempDirectory())
        let run = Task { @MainActor in _ = await downloader.download(spec) }
        await waitUntil("the download is running") { downloader.isDownloading }
        let task = try XCTUnwrap(downloader.currentTask)
        XCTAssertFalse(downloader.isWaitingForNetwork)
        XCTAssertTrue(downloader.statusLine.hasPrefix("Downloading Test Model"))

        // A report about some other task is not about this download
        let unrelated = URLSession.shared.dataTask(with: URL(string: "http://127.0.0.1:1/")!)
        downloader.urlSession(URLSession.shared, taskIsWaitingForConnectivity: unrelated)
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertFalse(downloader.isWaitingForNetwork)

        // The system says this download is waiting for a connection
        downloader.urlSession(URLSession.shared, taskIsWaitingForConnectivity: task)
        await waitUntil("the offline state is shown") { downloader.isWaitingForNetwork }
        XCTAssertTrue(downloader.statusLine.hasPrefix("Waiting for a network connection"))

        // After Cancel, what the cancelled task still reports must not touch the next download
        downloader.cancel()
        await run.value
        XCTAssertFalse(downloader.isWaitingForNetwork)
        let next = Task { @MainActor in _ = await downloader.download(spec) }
        await waitUntil("the next download is running") { downloader.isDownloading }
        downloader.urlSession(URLSession.shared, task: task, didCompleteWithError: URLError(.cancelled))
        downloader.urlSession(URLSession.shared, taskIsWaitingForConnectivity: task)
        try? await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertTrue(downloader.isDownloading, "A cancelled download's last report must not end the new one")
        XCTAssertFalse(downloader.isWaitingForNetwork)
        XCTAssertNil(downloader.errorMessage)
        downloader.cancel()
        await next.value
    }

    // MARK: - Status texts

    func testNotReadyHintSaysWhatIsActuallyWrong() {
        XCTAssertEqual(LlamaServerState.starting.notReadyHint, "The language model is still starting…")
        XCTAssertEqual(LlamaServerState.ready(modelName: "m").notReadyHint, "")
        // With no model, "still starting" would be a promise that never comes true
        let noModel = LlamaServerState.failed(LlamaServerManager.noModelMessage)
        XCTAssertEqual(noModel.notReadyHint, LlamaServerManager.noModelMessage)
        for state in [noModel, .stopped, .downloading(progress: 0, detail: "x")] {
            XCTAssertFalse(state.notReadyHint.isEmpty)
            XCTAssertFalse(state.notReadyHint.localizedCaseInsensitiveContains("starting"), "\(state)")
        }
    }

    func testHeadlineNeverSaysActiveWhilePaused() {
        let active = AppStatusHeadline.make(accessibilityGranted: true, isEnabled: true)
        XCTAssertEqual(active.tone, .active)
        XCTAssertTrue(active.title.contains("Active"))

        let paused = AppStatusHeadline.make(accessibilityGranted: true, isEnabled: false)
        XCTAssertEqual(paused.tone, .paused)
        XCTAssertEqual(paused.title, "Paused")
        XCTAssertFalse((paused.title + paused.detail).contains("Active"))

        for enabled in [true, false] {
            let blocked = AppStatusHeadline.make(accessibilityGranted: false, isEnabled: enabled)
            XCTAssertEqual(blocked.tone, .needsPermission)
            XCTAssertFalse(blocked.title.contains("Active"))
        }
    }

    // MARK: - Shortcuts in WriteRight's own window

    @MainActor
    func testMainMenuCarriesTheStandardShortcuts() throws {
        final class AboutTarget: NSObject { @objc func about() {} }
        let target = AboutTarget()
        let menu = MainMenuBuilder.makeMainMenu(appName: "WriteRight", aboutTarget: target, aboutAction: #selector(AboutTarget.about))
        let items = menu.items.compactMap(\.submenu).flatMap(\.items)

        func action(_ key: String, _ modifiers: NSEvent.ModifierFlags = .command) -> String? {
            let matches = items.filter { $0.keyEquivalent == key && $0.keyEquivalentModifierMask == modifiers }
            XCTAssertLessThanOrEqual(matches.count, 1, "Shortcut \(key) is used twice")
            return matches.first?.action.map(NSStringFromSelector)
        }
        XCTAssertEqual(action("v"), "paste:")
        XCTAssertEqual(action("c"), "copy:")
        XCTAssertEqual(action("x"), "cut:")
        XCTAssertEqual(action("a"), "selectAll:")
        XCTAssertEqual(action("z"), "undo:")
        XCTAssertEqual(action("z", [.command, .shift]), "redo:")
        XCTAssertEqual(action("w"), "performClose:")
        XCTAssertEqual(action("m"), "performMiniaturize:")
        XCTAssertEqual(action("q"), "terminate:")
        XCTAssertEqual(action("h"), "hide:")
        XCTAssertNotNil(MainMenuBuilder.windowMenu(in: menu))

        // The editing commands are ones a text view really performs
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        textView.string = "hello world"
        for key in ["v", "c", "x", "a"] {
            let item = try XCTUnwrap(items.first { $0.keyEquivalent == key && $0.keyEquivalentModifierMask == .command })
            XCTAssertNil(item.target, "Editing commands go to whatever has the keyboard focus")
            XCTAssertTrue(textView.responds(to: try XCTUnwrap(item.action)), key)
        }
        let selectAll = try XCTUnwrap(items.first { $0.keyEquivalent == "a" })
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        _ = textView.perform(try XCTUnwrap(selectAll.action), with: selectAll)
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 0, length: 11))
    }

    func testOptionTabIsTheApplyShortcut() {
        XCTAssertTrue(OwnWindowShortcut.isApplySuggestion(keyCode: 48, modifierFlags: [.option]))
        // Caps Lock or the Fn flag being set does not change which shortcut it is
        XCTAssertTrue(OwnWindowShortcut.isApplySuggestion(keyCode: 48, modifierFlags: [.option, .capsLock, .function]))
        XCTAssertFalse(OwnWindowShortcut.isApplySuggestion(keyCode: 48, modifierFlags: []))
        XCTAssertFalse(OwnWindowShortcut.isApplySuggestion(keyCode: 48, modifierFlags: [.option, .shift]))
        XCTAssertFalse(OwnWindowShortcut.isApplySuggestion(keyCode: 48, modifierFlags: [.option, .command]))
        XCTAssertFalse(OwnWindowShortcut.isApplySuggestion(keyCode: 49, modifierFlags: [.option]))
    }
}
