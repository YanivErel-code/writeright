import XCTest
@testable import WriteRightCore

/// Which model a copy starts with, downloads and is offered: after an update that brought another model
/// inside the app, in a Lite copy, and with a model of the user's own. `LargerModelPlan.current` decides
/// about the larger model; both ways are held here, so that it can be changed without a new test.
final class LargerModelPlanTests: XCTestCase {
    private let readerName = "writeright-qwen3-0.6b-gec-Q4_K_M.gguf"
    private let smallName = "writeright-gemma3-270m-gec-Q4_K_M.gguf"
    private let largerName = "writeright-gemma3-1b-gec-Q4_K_M.gguf"
    private let newest = ModelDownloader.readerModel(
        mark: .init(bytes: 419_430_400, samples: "a"), sha256: String(repeating: "b", count: 64)
    )!

    private var resources = "", models = ""

    override func setUpWithError() throws {
        let folder = NSTemporaryDirectory() + "writeright-plan-\(UUID().uuidString)"
        resources = folder + "/WriteRight.app/Contents/Resources"
        models = folder + "/models"
        for path in [resources, models] { try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true) }
        addTeardownBlock { try? FileManager.default.removeItem(atPath: folder) }
    }

    @discardableResult
    private func put(_ name: String, in folder: String) -> String {
        let path = folder + "/" + name
        XCTAssertTrue(FileManager.default.createFile(atPath: path, contents: Data("GGUF".utf8)))
        return path
    }

    private func start(stored: String?) -> String { AppSettings.modelPath(stored: stored, resources: resources, models: models) }

    // MARK: The model a start begins with

    /// The settings of a full copy name the file inside the app, which went with the old app.
    func testAnUpdatedFullCopyUsesTheNewModelInside() {
        let new = put(readerName, in: resources), old = resources + "/" + smallName
        XCTAssertEqual(start(stored: old), new)
        // Also where earlier ones lie in the models folder
        put(smallName, in: models)
        put(largerName, in: models)
        XCTAssertEqual(start(stored: old), new)
        XCTAssertEqual(start(stored: nil), new, "a new copy")
    }

    /// Fails without: the app's own folder being looked at first.
    func testTheModelInsideTheAppGoesBeforeTheSameOneInTheFolder() {
        let inside = put(readerName, in: resources)
        put(readerName, in: models)
        XCTAssertEqual(start(stored: nil), inside)
        XCTAssertEqual(start(stored: models + "/gone.gguf"), inside)
        // Also before a better one: it is the one this version was tested with
        try? FileManager.default.removeItem(atPath: inside)
        let small = put(smallName, in: resources)
        XCTAssertEqual(start(stored: nil), small)
    }

    /// Settings with a domain of their own, as 1.3.6 or this version left them.
    private func settings(stored: String?, version: Int? = nil) throws -> (AppSettings, UserDefaults) {
        let name = "writeright-plan-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        defaults.set(stored, forKey: "wr.modelPath")
        defaults.set(version, forKey: "wr.modelPathVersion")
        return (AppSettings(defaults: defaults, resources: resources, models: models), defaults)
    }

    /// Fails without: the settings reading the path that was stored, and storing the one that is chosen.
    func testTheSettingsKeepTheChosenModel() throws {
        let inside = put(readerName, in: resources), chosen = put("my-own-model.gguf", in: models)
        XCTAssertEqual(try settings(stored: nil).0.modelPath, inside)
        let (first, defaults) = try settings(stored: chosen)
        XCTAssertEqual(first.modelPath, chosen)
        first.modelPath = put(smallName, in: models)
        XCTAssertEqual(AppSettings(defaults: defaults, resources: resources, models: models).modelPath, models + "/" + smallName)
    }

    /// A copy of the 270M in the models folder that 1.3.6 passed over, because it had the same file inside. (The
    /// settings of somebody who used Apple Intelligence all the time may still name it.)
    ///
    /// Fails without: the look at which version the settings are from.
    func testAnEarlierCopyOfTheSmallModelDoesNotComeBack() throws {
        let old = put(smallName, in: models)
        XCTAssertEqual(try settings(stored: old).0.modelPath, old, "a Lite copy has no other")
        let inside = put(readerName, in: resources)
        XCTAssertEqual(try settings(stored: old).0.modelPath, inside)
        XCTAssertEqual(try settings(stored: old, version: 1).0.modelPath, old, "chosen from the list of this version")
        XCTAssertEqual(try settings(stored: put(largerName, in: models)).0.modelPath, models + "/" + largerName)
    }

    /// What it means for the server: a file that is there is started, and nobody is asked about a download.
    @MainActor
    func testAnUpdatedFullCopyAsksNothing() {
        put(readerName, in: resources)
        let manager = LlamaServerManager(
            modelPath: start(stored: resources + "/" + smallName), binaryPath: "/nonexistent/llama-server",
            stateDirectory: models, otherInstalledModels: { [] }
        )
        XCTAssertEqual(manager.installedLocalModelPath(), resources + "/" + readerName)
    }

    func testAModelSomebodyChoseStaysInUse() {
        put(readerName, in: resources)
        for name in ["my-own-model.gguf", largerName, smallName] {
            let chosen = put(name, in: models)
            XCTAssertEqual(start(stored: chosen), chosen)
        }
        // Not one from somewhere else, and not one that is gone
        XCTAssertEqual(start(stored: put("other.gguf", in: NSTemporaryDirectory())), resources + "/" + readerName)
        XCTAssertEqual(start(stored: models + "/gone.gguf"), resources + "/" + readerName)
        try? FileManager.default.removeItem(atPath: NSTemporaryDirectory() + "/other.gguf")
    }

    func testALiteCopyKeepsWhatItHas() {
        let larger = put(largerName, in: models)
        XCTAssertEqual(start(stored: larger), larger)
        XCTAssertEqual(start(stored: nil), larger)
    }

    func testTheOrderOfTheModels() {
        for name in ["zebra.gguf", "gemma-3-1b-it-Q4_K_M.gguf", largerName, smallName, readerName] {
            let path = put(name, in: models)
            XCTAssertEqual(start(stored: nil), path, "better than every one before it")
        }
        XCTAssertEqual(
            AppSettings.availableModels(in: models).map { ($0 as NSString).lastPathComponent },
            [readerName, smallName, largerName, "gemma-3-1b-it-Q4_K_M.gguf", "zebra.gguf"]
        )
        // One with the same name inside the app counts for the one in the folder
        put(readerName, in: resources)
        let folders = AppSettings.modelFolders(resources: resources, models: models)
        XCTAssertEqual(AppSettings.availableModels(inFolders: folders).filter { $0.hasSuffix(readerName) }, [resources + "/" + readerName])
        XCTAssertEqual(AppSettings.modelFolders(resources: nil, models: models), [models])
    }

    func testWithoutAnyModelThePlaceOfTheDownload() {
        XCTAssertEqual(start(stored: nil), models + "/" + LargerModelPlan.current.liteModel.filename)
    }

    func testTheNamesInTheList() {
        XCTAssertEqual(
            AppSettings.displayName(forModelPath: "/m/" + readerName), ModelDownloader.readerModel?.displayName ?? "WriteRight Qwen3 0.6B"
        )
        XCTAssertEqual(AppSettings.displayName(forModelPath: "/m/" + smallName), "WriteRight Gemma 3 270M GEC (241 MB)")
    }

    // MARK: What is offered

    private func row(_ plan: LargerModelPlan, chosen: String, _ others: String..., newest: DownloadableModelSpec?) -> LargerModelPlan.Row? {
        plan.row(chosen: chosen, available: others + [chosen].filter { !$0.isEmpty }, newest: newest)
    }

    func testWithTheLargerOneOfferedAsBefore() throws {
        let larger = ModelDownloader.largerModel
        XCTAssertEqual(LargerModelPlan.offered.liteModel(newest: newest), larger)
        for inside in ["/app/" + readerName, "/app/" + smallName] {
            let offer = try XCTUnwrap(row(.offered, chosen: inside, newest: newest))
            XCTAssertEqual(offer.action, .download(larger))
            XCTAssertEqual(offer.title, "Larger model")
            XCTAssertEqual(offer.buttonTitle, "Download")
            XCTAssertTrue(offer.text.hasPrefix("Finds more mistakes"), offer.text)
            XCTAssertTrue(offer.text.contains("769 MB from github.com") && offer.text.contains("Gemma Terms of Use"), offer.text)
            // Nothing is said about the better one
            XCTAssertNil(row(.offered, chosen: "/models/" + largerName, inside, newest: newest))
        }
        let lite = try XCTUnwrap(row(.offered, chosen: "/models/gemma-3-1b-it-Q4_K_M.gguf", newest: newest))
        XCTAssertEqual(lite.title, "Model trained for WriteRight")
        XCTAssertEqual(lite.action, .download(larger))
        XCTAssertTrue(lite.text.hasPrefix("769 MB from"), lite.text)
    }

    func testWithTheNewOneInItsPlace() throws {
        let inside = "/app/" + readerName
        XCTAssertEqual(LargerModelPlan.replaced.liteModel(newest: newest), newest)
        // The full app, with its own model or one of the user's: no larger one, and no word about it
        XCTAssertNil(row(.replaced, chosen: inside, newest: newest))
        XCTAssertNil(row(.replaced, chosen: inside, "/models/" + largerName, newest: newest))
        XCTAssertNil(row(.replaced, chosen: "/models/my-own-model.gguf", inside, newest: newest))
        // Somebody who uses an earlier one is told, and changes with one click
        for earlier in ["/models/" + largerName, "/models/" + smallName] {
            let told = try XCTUnwrap(row(.replaced, chosen: earlier, inside, newest: newest))
            XCTAssertEqual(told.action, .use(path: inside))
            XCTAssertEqual(told.buttonTitle, "Use It")
            XCTAssertEqual(told.text, "The model that comes with WriteRight is now better and faster than this one.")
        }
    }

    /// Fails without: what the button does in either case.
    func testTheButtonDoesWhatItSays() throws {
        let inside = put(readerName, in: resources), (settings, _) = try settings(stored: put(largerName, in: models))
        var loaded: [DownloadableModelSpec] = []
        try XCTUnwrap(row(.replaced, chosen: settings.modelPath, newest: newest)).take(settings: settings) { loaded.append($0) }
        XCTAssertEqual(loaded, [newest])
        XCTAssertEqual(settings.modelPath, models + "/" + largerName)
        let use = try XCTUnwrap(row(.replaced, chosen: settings.modelPath, inside, newest: newest))
        use.take(settings: settings) { loaded.append($0) }
        XCTAssertEqual(settings.modelPath, inside)
        XCTAssertEqual(loaded.count, 1)
    }

    func testALiteCopyIsOfferedTheNewOne() throws {
        let told = try XCTUnwrap(row(.replaced, chosen: "/models/" + largerName, newest: newest))
        XCTAssertEqual(told.action, .download(newest))
        XCTAssertEqual(told.title, "Newer model")
        XCTAssertTrue(told.text.hasPrefix("WriteRight's new model is better and faster than this one. 400 MB from github.com"), told.text)
        XCTAssertTrue(told.text.contains("Qwen3") && !told.text.contains("Gemma"), told.text)
        for other in ["", "/models/my-own-model.gguf"] {
            let offer = try XCTUnwrap(row(.replaced, chosen: other, newest: newest))
            XCTAssertEqual(offer.action, .download(newest))
            XCTAssertEqual(offer.title, "Model trained for WriteRight")
            XCTAssertTrue(offer.text.hasPrefix("400 MB from"), offer.text)
        }
    }

    /// As long as the new one has no numbers nothing could check its download: a Lite copy gets the larger one.
    func testAFileThatCannotBeCheckedIsNotDownloaded() {
        XCTAssertEqual(LargerModelPlan.replaced.liteModel(newest: nil), ModelDownloader.largerModel)
        XCTAssertNil(row(.replaced, chosen: "/models/" + largerName, newest: nil))
        XCTAssertNil(row(.replaced, chosen: "", newest: nil))
    }

    /// Fails without: the app asking the plan, in Settings and before the download of a Lite copy.
    func testTheAppFollowsThePlan() throws {
        let settings = try RepositoryFiles.code(of: "Sources/WriteRight/SettingsTab.swift")
        XCTAssertTrue(settings.contains("LargerModelPlan.current.row(chosen: settings.modelPath, available: availableModels)"))
        XCTAssertTrue(settings.contains("Button(row.buttonTitle) { row.take(settings: settings, download: download) }"))
        XCTAssertTrue(settings.contains("""
                            .onChange(of: settings.modelPath) { _, newPath in
                                Task {
                                    await llamaManager.restart(
                                        modelPath: newPath,
        """), "another model in the settings is not loaded")
        let app = try RepositoryFiles.code(of: "Sources/WriteRight/WriteRightApp.swift")
        XCTAssertTrue(app.contains("let spec = LargerModelPlan.current.liteModel"))
        XCTAssertTrue(app.contains("\\(spec.terms)"))
        let manager = try RepositoryFiles.code(of: "Sources/WriteRightCore/LlamaServerManager.swift")
        XCTAssertTrue(manager.contains("liteModel: DownloadableModelSpec = LargerModelPlan.current.liteModel,"))
        for code in [settings, app, manager] { XCTAssertFalse(code.contains("ModelDownloader.largerModel")) }
    }

    // MARK: Entering the model

    /// `scripts/enter_model.sh` on a copy of the source, with a made-up file: it counts as the app does, and
    /// what it writes is what packaging asks it for.
    func testTheScriptEntersWhatTheAppCounts() throws {
        let python = "/usr/bin/python3"
        try XCTSkipUnless(FileManager.default.isExecutableFile(atPath: python), "The script needs \(python)")
        let source = models + "/MeasuredModel.swift"
        try RepositoryFiles.text(of: "Sources/WriteRightCore/MeasuredModel.swift")
            .replacingOccurrences(of: #"(?m)^            Mark\(bytes: .*\n"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?m)^        \.reader: "[0-9a-f]{64}",\n"#, with: "", options: .regularExpression)
            .write(toFile: source, atomically: true, encoding: .utf8)
        func file(_ name: String, architecture: String, bytes: Int) throws -> String {
            var data = Data("GGUF".utf8) + Data(count: 20) + Data("general.architecture".utf8) + Data([8, 0, 0, 0])
            data += withUnsafeBytes(of: UInt64(architecture.utf8.count).littleEndian) { Data($0) } + Data(architecture.utf8) + Data(count: 4)
            data += Data((0..<bytes).map { UInt8(truncatingIfNeeded: $0 &* 31 ^ $0 >> 9) })
            try data.write(to: URL(fileURLWithPath: models + "/" + name))
            return models + "/" + name
        }
        func run(_ arguments: String...) throws -> (status: Int32, output: String) {
            let script = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().appendingPathComponent("scripts/enter_model.sh").path
            let process = Process(), pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/bin/bash")
            process.arguments = [script] + arguments
            process.environment = ["PATH": "/usr/bin:/bin", "WRITERIGHT_MARKS_FILE": source]
            process.standardOutput = pipe
            process.standardError = pipe
            try process.run()
            let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            process.waitUntilExit()
            return (process.terminationStatus, output.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        func lines(_ path: String) throws -> [String] {
            let bytes = try XCTUnwrap(ModelDownloader.fileSize(atPath: path))
            let samples = try XCTUnwrap(MeasuredModel.sampleChecksum(ofFileAtPath: path, bytes: bytes))
            return ["samples: \"\(samples)\")", ".reader: \"\(try XCTUnwrap(ModelDownloader.sha256Hex(ofFileAtPath: path)))\","]
        }
        let first = try file("a.gguf", architecture: "qwen3", bytes: 5_000_011), second = try file("b.gguf", architecture: "qwen3", bytes: 70_001)

        XCTAssertNotEqual(try run("--checksum").status, 0, "packaging stops here")
        XCTAssertNotEqual(try run(try file("c.gguf", architecture: "gemma3", bytes: 9_000)).status, 0)
        XCTAssertNotEqual(try run("--checksum").status, 0, "nothing was entered")

        XCTAssertEqual(try run(first).status, 0)
        var written = try String(contentsOfFile: source, encoding: .utf8)
        for line in try lines(first) { XCTAssertTrue(written.contains(line), line) }
        XCTAssertEqual(try run("--checksum").output, ModelDownloader.sha256Hex(ofFileAtPath: first))

        // A second one never takes its place by accident
        XCTAssertNotEqual(try run(second).status, 0)
        XCTAssertEqual(try String(contentsOfFile: source, encoding: .utf8), written)
        XCTAssertEqual(try run("--add", second).status, 0)
        written = try String(contentsOfFile: source, encoding: .utf8)
        XCTAssertTrue(written.contains(try lines(first)[0]))
        XCTAssertTrue(written.contains(try lines(second)[0]))
        XCTAssertEqual(try run("--checksum").output, ModelDownloader.sha256Hex(ofFileAtPath: second))
        XCTAssertEqual(try run("--replace", second).status, 0)
        written = try String(contentsOfFile: source, encoding: .utf8)
        XCTAssertFalse(written.contains(try lines(first)[0]))
        XCTAssertTrue(written.contains(try lines(second)[0]))
    }
}
