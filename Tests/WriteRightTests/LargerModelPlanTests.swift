import XCTest
@testable import WriteRightCore

/// Which model a copy starts with, downloads and is offered: after an update that brought another model
/// inside the app, in a Lite copy, and with a model of the user's own. `LargerModelPlan.current` decides which of
/// the two models comes inside; both ways are held here, so that it can be changed without a new test.
final class LargerModelPlanTests: XCTestCase {
    private let readerName = "writeright-qwen3-0.6b-v2.gguf"
    /// The 0.6B of 1.3.7
    private let earlierReaderName = "writeright-qwen3-0.6b-gec-Q4_K_M.gguf"
    private let largeReaderName = "writeright-qwen3-1.7b-gec-Q4_K_M.gguf"
    private let smallName = "writeright-gemma3-270m-gec-Q4_K_M.gguf"
    private let largerName = "writeright-gemma3-1b-gec-Q4_K_M.gguf"
    /// The downloads of the two, with numbers of their own.
    private func spec(_ model: MeasuredModel) -> DownloadableModelSpec? {
        ModelDownloader.readerModel(
            model, entered: [.init(bytes: model == .largeReader ? 1_345_323_008 : 419_430_400, samples: "a")], sha256: String(repeating: "b", count: 64)
        )
    }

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

    /// 1.3.7 had the 1.7B inside, and the 0.6B and the 1.7B for download. In a full copy the small one inside takes the place of whatever
    /// nobody chose for its size: of the small one that was downloaded, and of the 1.7B that a Lite copy of 1.3.7 loaded without
    /// a choice. Once only: what is taken from the list after that stays.
    ///
    /// Fails without: each of the rules in `isReplaced`, the 2 written with a choice, and a 1 in a Lite copy.
    func testAFullCopyGoesOnWithTheSmallModelInside() throws {
        // A Lite copy has nothing inside: it keeps what works
        let earlier = put(earlierReaderName, in: models)
        XCTAssertEqual(try settings(stored: earlier, version: 1).0.modelPath, earlier)
        try FileManager.default.removeItem(atPath: earlier)
        let large = put(largeReaderName, in: models)
        XCTAssertEqual(try settings(stored: large, version: 1).0.modelPath, large)

        let inside = put(readerName, in: resources)
        XCTAssertEqual(try settings(stored: resources + "/" + largeReaderName, version: 1).0.modelPath, inside, "the 1.7B went with the old app")
        let (moved, defaults) = try settings(stored: large, version: 1)
        XCTAssertEqual(moved.modelPath, inside)
        moved.modelPath = large
        XCTAssertEqual(AppSettings(defaults: defaults, resources: resources, models: models).modelPath, large, "chosen from the list")

        put(earlierReaderName, in: models)
        XCTAssertEqual(try settings(stored: earlier, version: 1).0.modelPath, inside)
        XCTAssertEqual(try settings(stored: earlier, version: 2).0.modelPath, earlier)
        XCTAssertEqual(try settings(stored: large, version: 1).0.modelPath, large, "with both in the folder somebody has compared")
        let own = put("my-own-model.gguf", in: models)
        XCTAssertEqual(try settings(stored: own, version: 1).0.modelPath, own)
        try FileManager.default.removeItem(atPath: earlier)

        // A Lite copy updates itself first, and the full version is installed over it after that
        func afterALiteCopy(_ version: Int?) throws -> String {
            try FileManager.default.removeItem(atPath: inside)
            let (lite, defaults) = try settings(stored: large, version: version)
            XCTAssertEqual(lite.modelPath, large)
            lite.modelPath = large // as the start of its server does
            put(readerName, in: resources)
            return AppSettings(defaults: defaults, resources: resources, models: models).modelPath
        }
        XCTAssertEqual(try afterALiteCopy(1), inside)
        XCTAssertEqual(try afterALiteCopy(2), large, "chosen in a full copy before")
        put(readerName, in: models)
        XCTAssertEqual(try afterALiteCopy(1), large, "with the new 0.6B beside it somebody has compared as well")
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
        let readers = LargerModelPlan.current.order.filter(\.isReader).map(ModelDownloader.readerFilename)
        for name in ["zebra.gguf", "gemma-3-1b-it-Q4_K_M.gguf", largerName, smallName] + readers.reversed() {
            let path = put(name, in: models)
            XCTAssertEqual(start(stored: nil), path, "better than every one before it")
        }
        let earlier = [smallName, largerName, "gemma-3-1b-it-Q4_K_M.gguf", "zebra.gguf"]
        // The one that comes inside the app goes first, also where a Lite copy has both in its folder
        for (plan, readers) in [
            (LargerModelPlan.offered, [readerName, earlierReaderName, largeReaderName]), (.inside, [largeReaderName, readerName, earlierReaderName]),
        ] {
            XCTAssertEqual(
                AppSettings.availableModels(inFolders: [models], plan: plan).map { ($0 as NSString).lastPathComponent }, readers + earlier
            )
        }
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
        for (file, model, name) in [(readerName, MeasuredModel.compactReader, "WriteRight Qwen3 0.6B"), (largeReaderName, .largeReader, "WriteRight Qwen3 1.7B")] {
            XCTAssertEqual(AppSettings.displayName(forModelPath: "/m/" + file), ModelDownloader.readerModel(model)?.displayName ?? name)
        }
        XCTAssertEqual(AppSettings.displayName(forModelPath: "/m/" + smallName), "WriteRight Gemma 3 270M GEC (241 MB)")
        // Two with one name in the list: the older one says so
        XCTAssertEqual(AppSettings.displayName(forModelPath: "/m/" + earlierReaderName), "WriteRight Qwen3 0.6B, version 1.3.7 (378 MB)")
    }

    // MARK: What is offered

    private func row(_ plan: LargerModelPlan, chosen: String, _ others: String...) -> LargerModelPlan.Row? {
        plan.row(chosen: chosen, available: others + [chosen].filter { !$0.isEmpty }, spec: spec)
    }

    func testOneOfTheTwoComesInside() {
        XCTAssertEqual(LargerModelPlan.offered.modelInside, .compactReader)
        XCTAssertEqual(LargerModelPlan.inside.modelInside, .largeReader)
        for plan in LargerModelPlan.allCases {
            XCTAssertEqual(plan.liteModel(spec: spec), spec(plan.modelInside), "a Lite copy downloads the one the full app has inside")
            XCTAssertEqual(plan.order.first, plan.modelInside)
            XCTAssertEqual(Set(plan.order), Set(MeasuredModel.allCases))
        }
    }

    /// Fails without: the row about the other one of the two, and its end once that one is on the Mac.
    func testTheOtherOneIsOfferedUntilItIsOnTheMac() throws {
        let small = "/app/" + readerName, large = "/app/" + largeReaderName
        for plan in LargerModelPlan.allCases {
            let larger = try XCTUnwrap(row(plan, chosen: small))
            XCTAssertEqual(larger.title, "Larger model")
            XCTAssertEqual(larger.buttonTitle, "Download")
            XCTAssertEqual(larger.action, .download(try XCTUnwrap(spec(.largeReader))))
            XCTAssertTrue(larger.text.hasPrefix(
                "Finds more mistakes, uses about \(MeasuredModel.largeReader.memory) of memory instead of \(MeasuredModel.compactReader.memory), "
                    + "and takes longer for each check. 1283 MB from github.com"
            ), larger.text)

            let smaller = try XCTUnwrap(row(plan, chosen: large))
            XCTAssertEqual(smaller.title, "Smaller model")
            XCTAssertEqual(smaller.buttonTitle, "Download")
            XCTAssertEqual(smaller.action, .download(try XCTUnwrap(spec(.compactReader))))
            XCTAssertTrue(smaller.text.hasPrefix(
                "Uses about \(MeasuredModel.compactReader.memory) of memory instead of \(MeasuredModel.largeReader.memory), is faster, "
                    + "and finds fewer mistakes. 400 MB from github.com"
            ), smaller.text)

            for offer in [larger, smaller] { XCTAssertTrue(offer.text.contains("Qwen3") && !offer.text.contains("Gemma"), offer.text) }
            // Both are there: the list has them
            XCTAssertNil(row(plan, chosen: small, "/models/" + largeReaderName))
            XCTAssertNil(row(plan, chosen: large, "/models/" + readerName))
            // An earlier model that is left from before changes nothing
            XCTAssertEqual(row(plan, chosen: small, "/models/" + largerName), larger)
        }
    }

    /// The 0.6B of 1.3.7 was a download for whoever wanted less than the 1.7B. What is small now is another file.
    ///
    /// Fails without: the row for it. (It would be offered the 1.7B, or nothing.)
    func testTheSmallModelOf137IsToldOfTheOneThatTookItsPlace() throws {
        let old = "/models/" + earlierReaderName
        for plan in LargerModelPlan.allCases {
            let offer = try XCTUnwrap(row(plan, chosen: old))
            XCTAssertEqual(offer.title, "Newer model")
            XCTAssertEqual(offer.action, .download(try XCTUnwrap(spec(.compactReader))))
            XCTAssertTrue(offer.text.hasPrefix("The same model made smaller: it finds as much, and uses less memory. 400 MB from github.com"), offer.text)
            for other in ["/app/" + largeReaderName, "/models/" + largerName] { XCTAssertEqual(row(plan, chosen: old, other), offer) }

            let use = try XCTUnwrap(row(plan, chosen: old, "/app/" + readerName))
            XCTAssertEqual(use.action, .use(path: "/app/" + readerName))
            XCTAssertEqual(use.buttonTitle, "Use It")
            // Whoever has gone on with the newer one hears no more of the old one
            XCTAssertEqual(row(plan, chosen: "/app/" + readerName, old)?.title, "Larger model")
        }
    }

    func testSomebodyOnAnEarlierModelIsToldOfTheOneInside() throws {
        for plan in LargerModelPlan.allCases {
            let inside = "/app/" + (plan == .offered ? readerName : largeReaderName)
            for earlier in ["/models/" + largerName, "/models/" + smallName] {
                let told = try XCTUnwrap(row(plan, chosen: earlier, inside))
                XCTAssertEqual(told.title, "Newer model")
                XCTAssertEqual(told.action, .use(path: inside))
                XCTAssertEqual(told.buttonTitle, "Use It")
                XCTAssertEqual(
                    told.text, "The model that comes with WriteRight is now \(plan == .offered ? "better and faster" : "better") than this one."
                )
                // Also where the other one was downloaded
                XCTAssertEqual(row(plan, chosen: earlier, "/models/" + readerName, "/models/" + largeReaderName, inside)?.buttonTitle, "Use It")
            }
            // A model of the user's own is left alone
            XCTAssertNil(row(plan, chosen: "/models/my-own-model.gguf", inside))
            XCTAssertNil(row(plan, chosen: "/models/my-own-model.gguf", "/models/" + earlierReaderName))
        }
    }

    /// Fails without: what the button does in either case.
    func testTheButtonDoesWhatItSays() throws {
        let inside = put(readerName, in: resources), (settings, _) = try settings(stored: put(largerName, in: models))
        var loaded: [DownloadableModelSpec] = []
        try XCTUnwrap(row(.offered, chosen: settings.modelPath)).take(settings: settings) { loaded.append($0) }
        XCTAssertEqual(loaded, [try XCTUnwrap(spec(.compactReader))])
        XCTAssertEqual(settings.modelPath, models + "/" + largerName)
        let use = try XCTUnwrap(row(.offered, chosen: settings.modelPath, inside))
        use.take(settings: settings) { loaded.append($0) }
        XCTAssertEqual(settings.modelPath, inside)
        XCTAssertEqual(loaded.count, 1)
    }

    func testALiteCopyIsOfferedTheOneInsideTheFullApp() throws {
        for plan in LargerModelPlan.allCases {
            let newest = try XCTUnwrap(spec(plan.modelInside)), size = plan == .offered ? "400 MB" : "1283 MB"
            let told = try XCTUnwrap(row(plan, chosen: "/models/" + largerName))
            XCTAssertEqual(told.action, .download(newest))
            XCTAssertEqual(told.title, "Newer model")
            XCTAssertTrue(
                told.text.hasPrefix("WriteRight's new model is \(plan == .offered ? "better and faster" : "better") than this one. \(size) from github.com"),
                told.text
            )
            for other in ["", "/models/my-own-model.gguf"] {
                let offer = try XCTUnwrap(row(plan, chosen: other))
                XCTAssertEqual(offer.action, .download(newest))
                XCTAssertEqual(offer.title, "Model trained for WriteRight")
                XCTAssertTrue(offer.text.hasPrefix(size + " from"), offer.text)
            }
        }
    }

    /// The settings of a Lite copy name the file its download would create, before there is one. Whoever said "Not Now" to the
    /// question at the start is sent to this row, and it has to be about the same model.
    ///
    /// Fails without: the look whether the chosen file is there.
    func testBeforeItsFirstDownloadALiteCopyIsOfferedTheSameModel() throws {
        let chosen = try settings(stored: nil).0.modelPath
        XCTAssertEqual(chosen, models + "/" + LargerModelPlan.current.liteModel.filename)
        let available = AppSettings.availableModels(inFolders: AppSettings.modelFolders(resources: resources, models: models))
        XCTAssertEqual(available, [])
        for plan in LargerModelPlan.allCases {
            for missing in [chosen, models + "/" + readerName, models + "/" + largeReaderName] {
                let offer = try XCTUnwrap(plan.row(chosen: missing, available: available, spec: spec))
                XCTAssertEqual(offer.action, .download(plan.liteModel(spec: spec)), missing)
                XCTAssertEqual(offer.title, "Model trained for WriteRight")
            }
        }
    }

    /// As long as a model has no numbers nothing could check its download: it is not offered, and a Lite copy gets the
    /// larger one of the earlier models.
    func testAFileThatCannotBeCheckedIsNotDownloaded() {
        for plan in LargerModelPlan.allCases {
            XCTAssertEqual(plan.liteModel { _ in nil }, ModelDownloader.largerModel)
            for chosen in ["", "/models/" + largerName, "/app/" + readerName, "/app/" + largeReaderName] {
                XCTAssertNil(plan.row(chosen: chosen, available: [chosen]) { _ in nil }, chosen)
            }
        }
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
        let window = try RepositoryFiles.code(of: "Sources/WriteRight/MainWindowView.swift")
        XCTAssertTrue(
            window.contains(".onChange(of: settings.modelPath) { _, _ in availableModels = AppSettings.availableModels() }"),
            "a model a start found is not in the list"
        )
        // (`testAfterItsFirstDownloadALiteCopyHasTheModelInItsList` says why the state)
        XCTAssertTrue(window.contains("""
                .onChange(of: llamaManager.state) { _, _ in
                    availableModels = AppSettings.availableModels()
        """), "a model a start downloaded is not in the list")
        let app = try RepositoryFiles.code(of: "Sources/WriteRight/WriteRightApp.swift")
        XCTAssertTrue(app.contains("let spec = LargerModelPlan.current.liteModel"))
        XCTAssertTrue(app.contains("\\(spec.terms)"))
        // Settings offers a second one
        XCTAssertTrue(app.contains("nothing but its language models, and only when you say so"))
        XCTAssertFalse(app.contains("only thing"))
        let manager = try RepositoryFiles.code(of: "Sources/WriteRightCore/LlamaServerManager.swift")
        XCTAssertTrue(manager.contains("liteModel: DownloadableModelSpec = LargerModelPlan.current.liteModel,"))
        for code in [settings, app, manager] { XCTAssertFalse(code.contains("ModelDownloader.largerModel")) }
    }

    /// The papers say which of the two comes inside the app, what the other one is good for, how large they are and how long
    /// the one inside takes. When the switch is turned these sentences have to be turned with it.
    ///
    /// A size or a time may still be to fill in. Once it is there it has to be the one of that model.
    func testThePapersNameTheModelInside() throws {
        let inside = LargerModelPlan.current.modelInside, other: MeasuredModel = inside == .compactReader ? .largeReader : .compactReader
        let name = ModelDownloader.readerName, file = ModelDownloader.readerFilename, base = { name($0).replacingOccurrences(of: "WriteRight Qwen3 ", with: "Qwen3-") }
        func sizes(_ model: MeasuredModel) -> [String] {
            ["TO FILL IN"] + (ModelDownloader.readerModel(model).map { ["\($0.approxSizeMB)", $0.approxSizeMB.formatted(.number.locale(Locale(identifier: "en_US")))] } ?? [])
        }
        let finds = other == .largeReader
        for (paper, sentences) in [
            ("README.md", sizes(inside).map { "running our own model, **\(name(inside))** (\($0) MB)" }),
            ("README.md", sizes(inside).map { "asks before downloading the same model (\($0) MB," }),
            ("README.md", sizes(other).map {
                "offers a second one for download, **\(name(other))** (\($0) MB): "
                    + (finds ? "it finds more mistakes and takes longer for each check." : "it is faster on an older Mac and finds fewer mistakes.")
            }),
            ("README.md", ["bundles our own model, **\(name(inside))** (about \(try RepositoryFiles.timeForALine(inside)) ms for a line of text"]),
            ("README.md", ["a model made from **\(base(inside))**; the one for download is made from **\(base(other))** ("]),
            ("MODEL.md", sizes(inside).map { "comes with one language model, `\(file(inside))` (\($0) MB)" }),
            ("MODEL.md", sizes(other).map {
                "offers a second one for download, `\(file(other))` (\($0) MB), "
                    + (finds ? "which finds more mistakes and takes longer." : "which is faster on an older Mac and finds fewer mistakes.")
            }),
            ("NOTICE", ["WriteRight.dmg bundles `\(file(inside))`."]),
            ("NOTICE", ["and both apps download `\(file(other))`, from"]),
        ] {
            let text = try RepositoryFiles.text(of: paper)
            XCTAssertTrue(sentences.contains { text.contains($0) }, "\(paper) has to say: \(sentences.last ?? "")")
        }
    }
}
