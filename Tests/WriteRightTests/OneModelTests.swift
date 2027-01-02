import XCTest
@testable import WriteRightCore

/// There is one model, and nobody chooses. What that means for somebody who had chosen another one in an earlier version, for a copy
/// without a model (Lite), and for the files that were downloaded before. With a stand-in for the server and files of a few bytes.
@MainActor
final class OneModelTests: XCTestCase {
    private nonisolated static let gemma = "writeright-gemma3-1b-gec-Q4_K_M.gguf", first = "writeright-qwen3-0.6b-gec-Q4_K_M.gguf"
    private nonisolated static let large = "writeright-qwen3-1.7b-gec-Q4_K_M.gguf", now = MeasuredModel.newest.filename
    private nonisolated static let earlier = [gemma, first, large]

    /// Starts the app's server as the app does, and says which states it went through.
    private func start(_ stand: StandInServer, download: DownloadableModelSpec? = nil) async throws -> [LlamaServerState] {
        let manager = try stand.makeManager(download: download)
        var seen: [LlamaServerState] = []
        let watching = manager.$state.sink { seen.append($0) }
        defer { watching.cancel() }
        manager.tidyUpAtLaunch()
        manager.announceStart()
        await manager.ensureReady()
        await manager.clearingOut?.value
        return seen
    }

    // MARK: - Whoever had another one

    /// Fails without: every line that looks for the model by what is in the file (`ModelPlace.newest`), and the one that takes the one
    /// inside the app first.
    func testWhateverWasChosenBeforeTheFullAppStartsTheModelInside() async throws {
        for chosen in [Self.large, Self.gemma, Self.first, "my-own-model.gguf", "a-model-by-apple"] {
            let stand = try StandInServer(self), inside = try stand.put(Self.now, in: stand.resources)
            let defaults = MemoryDefaults()
            if chosen == "a-model-by-apple" {
                defaults.set("appleIntelligence", forKey: "wr.engineMode")
            } else {
                defaults.set(try stand.put(chosen, in: stand.models), forKey: "wr.modelPath")
                defaults.set("localGGUF", forKey: "wr.engineMode")
                defaults.set(2, forKey: "wr.modelPathVersion")
            }
            _ = AppSettings(defaults: defaults)
            let seen = try await start(stand, download: try stand.download())
            stand.assertUses(inside, chosen)
            XCTAssertEqual(stand.starts.count, 1, chosen)
            XCTAssertNil(stand.manager.newerModel, "there is nothing to ask")
            XCTAssertFalse(seen.contains { $0.button != nil && $0 != .stopped }, "\(seen)")
            XCTAssertFalse(stand.has(Self.now), "nothing was downloaded")
        }
    }

    /// Fails without: `AppSettings.Keys.noLongerChosen`.
    func testWhatWasChosenIsForgotten() {
        let defaults = MemoryDefaults()
        for key in ["wr.engineMode", "wr.modelPath", "wr.modelPathVersion"] { defaults.set("x", forKey: key) }
        defaults.set(false, forKey: "wr.isEnabled")
        let settings = AppSettings(defaults: defaults)
        for key in ["wr.engineMode", "wr.modelPath", "wr.modelPathVersion"] { XCTAssertNil(defaults.object(forKey: key), key) }
        XCTAssertFalse(settings.isEnabled, "and nothing else")
    }

    /// Fails without: the folder being looked at in a copy that has no model inside.
    func testALiteCopyKeepsTheModelItHas() async throws {
        let stand = try StandInServer(self), model = try stand.put(Self.now, in: stand.models)
        try stand.put(Self.large, in: stand.models)
        _ = try await start(stand, download: try stand.download())
        stand.assertUses(model)
        XCTAssertNil(stand.manager.newerModel)
        XCTAssertTrue(stand.has(Self.now))
        XCTAssertFalse(stand.has(Self.large))
    }

    /// Fails without: the state `noModel`, its texts and its button; `press`; and the file being recognised, for the one that only has the name.
    func testALiteCopyWithAnOlderModelSaysThatItNeedsTheNewOne() async throws {
        for (old, contents) in Self.earlier.map({ ($0, nil) }) + [("my-own-model.gguf", nil), (Self.now, Data("GGUF, but another one".utf8))] as [(String, Data?)] {
            let stand = try StandInServer(self), spec = try stand.download()
            try stand.put(old, in: stand.models, contents: contents)
            _ = try await start(stand, download: spec)
            let manager = stand.manager!
            XCTAssertEqual(manager.state, .noModel(problem: nil), old)
            XCTAssertFalse(manager.isServing)
            XCTAssertEqual(stand.starts, [], "no other model is started")
            XCTAssertTrue(stand.has(old), "nothing is deleted before the new one is there")
            XCTAssertEqual(try? FileManager.default.contentsOfDirectory(atPath: stand.models), [old], "nothing is downloaded by itself")

            // The window and the menu
            XCTAssertEqual(manager.state.inAWord, "Not on this Mac yet")
            XCTAssertEqual(manager.state.button, .download)
            XCTAssertEqual(manager.state.button?.menuTitle(download: manager.download), "Download the Language Model (265 MB)")
            XCTAssertTrue(manager.state.explanation(download: spec)?.hasPrefix("265 MB from ") ?? false)
            let headline = AppStatusHeadline.make(accessibilityGranted: true, isEnabled: true, model: manager.state)
            XCTAssertEqual(headline.tone, .modelMissing)
            XCTAssertTrue(headline.detail.contains("typos are still fixed"), headline.detail)

            // The click
            let downloader = ModelDownloader(modelsDirectory: stand.models)
            await manager.press(.download, downloader: downloader)
            await manager.clearingOut?.value
            stand.assertUses(stand.models + "/" + Self.now, old)
            XCTAssertEqual(stand.has(old), !Self.earlier.contains(old), old)
        }
    }

    // MARK: - The model before, and the next one

    /// The model of 1.3.8 and 1.3.9 in a Lite copy: it goes on, held to the limits that were fitted to it, and nobody can tell by its name. A
    /// click on Download brings the new one with its own.
    ///
    /// Fails without: its case in `MeasuredModel`, its place in front of the newest one, and the limits being asked of the one that runs.
    func testALiteCopyGoesOnWithTheModelBeforeAndItsOwnLimits() async throws {
        for model in MeasuredModel.allCases where model != .newest {
            let stand = try StandInServer(self), old = try stand.put(model.filename, in: stand.models), spec = try stand.download()
            _ = try await start(stand, download: spec)
            let manager = stand.manager!
            stand.assertUses(old)
            XCTAssertEqual(manager.measuredModel, model)
            XCTAssertEqual(manager.wordJudgeEndpoint?.asking, model.wordAsking)
            XCTAssertEqual(manager.newerModel, spec)
            XCTAssertFalse(stand.has(Self.now), "nothing is downloaded by itself")

            await manager.press(.download, downloader: ModelDownloader(modelsDirectory: stand.models))
            await manager.clearingOut?.value
            stand.assertUses(stand.models + "/" + Self.now)
            XCTAssertEqual(manager.measuredModel, .newest)
            XCTAssertEqual(manager.wordJudgeEndpoint?.asking, MeasuredModel.newest.wordAsking)
            XCTAssertNil(manager.newerModel)
            XCTAssertFalse(stand.has(model.filename), "no longer used")
        }
    }

    /// A full copy has the new one inside after the update, and the one a Lite copy had downloaded goes: under the same conditions as the earlier ones.
    ///
    /// Fails without: the files of every model in `ModelPlace.published`, and the samples being looked at.
    func testAFullCopyStartsTheNewOneAndDeletesTheModelBefore() async throws {
        for model in MeasuredModel.allCases where model != .newest {
            let stand = try StandInServer(self), inside = try stand.put(Self.now, in: stand.resources)
            try stand.put(model.filename, in: stand.models)
            _ = try await start(stand)
            stand.assertUses(inside)
            XCTAssertEqual(stand.manager.measuredModel, .newest)
            XCTAssertNil(stand.manager.newerModel)
            XCTAssertFalse(stand.has(model.filename))

            var other = StandInServer.contents(model.filename)
            other[other.count - 1] ^= 1
            try stand.put(model.filename, in: stand.models, contents: other)
            XCTAssertEqual(stand.place().clearOut(inUse: inside), 0)
            XCTAssertTrue(stand.has(model.filename), "the name and the size alone are not enough")
        }
    }

    /// With both there the new one counts, and the model before is deleted.
    func testOfBothTheNewOneIsTaken() async throws {
        let stand = try StandInServer(self), new = try stand.put(Self.now, in: stand.models)
        for model in MeasuredModel.allCases where model != .newest { try stand.put(model.filename, in: stand.models) }
        _ = try await start(stand, download: try stand.download())
        stand.assertUses(new)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: stand.models), [Self.now])
    }

    /// Fails without: `isNewest` and `newerModel`.
    func testALiteCopyGoesOnWithTheVersionBeforeUntilSomebodyClicks() async throws {
        let next = "writeright-qwen3-0.6b-v4.gguf"
        let stand = try StandInServer(self), before = try stand.put(Self.now, in: stand.models)
        try stand.publish(next)
        let spec = try stand.download()
        _ = try await start(stand, download: spec)
        let manager = stand.manager!
        stand.assertUses(before)
        XCTAssertEqual(manager.newerModel, spec)
        XCTAssertTrue(stand.has(Self.now), "in use")
        XCTAssertFalse(stand.has(next), "nothing is downloaded by itself")

        // Goes wrong: it goes on with the one it has
        let cut = ModelDownloader(modelsDirectory: stand.models)
        let wrong = DownloadableModelSpec(
            displayName: spec.displayName, filename: spec.filename, url: URL(fileURLWithPath: before), approxSizeMB: 1, sizeBytes: spec.sizeBytes, sha256: spec.sha256
        )
        let refused = await cut.download(wrong)
        XCTAssertNil(refused)
        XCTAssertNotNil(cut.errorMessage)
        stand.assertUses(before)

        await manager.downloadModel(with: ModelDownloader(modelsDirectory: stand.models))
        await manager.clearingOut?.value
        stand.assertUses(stand.models + "/" + next)
        XCTAssertNil(manager.newerModel)
        XCTAssertTrue(stand.has(next))
        XCTAssertFalse(stand.has(Self.now), "no longer used")

        // A full copy has it inside, and nobody has to click anything
        let full = try StandInServer(self)
        try full.put(Self.now, in: full.models)
        try full.publish(next)
        let inside = try full.put(next, in: full.resources)
        _ = try await start(full, download: try full.download())
        full.assertUses(inside)
        XCTAssertNil(full.manager.newerModel)
        XCTAssertFalse(full.has(Self.now))
    }

    /// The next one has a name of its own (`scripts/enter_model.sh` asks for one). If it ever had the name of the one before, it would lie in the
    /// same place, and the server would still have the old one open.
    ///
    /// Fails without: the look at the file in `run`.
    func testAVersionWithTheSameNameIsStarted() async throws {
        let stand = try StandInServer(self), path = try stand.put(Self.now, in: stand.models)
        try stand.publish(Self.now, contents: Data("GGUF, which stands for a later training".utf8))
        _ = try await start(stand, download: try stand.download())
        XCTAssertEqual(stand.started, [path])
        await stand.manager.downloadModel(with: ModelDownloader(modelsDirectory: stand.models))
        await stand.manager.clearingOut?.value
        stand.assertUses(path)
        XCTAssertEqual(stand.started, [path, path])
        XCTAssertNil(stand.manager.newerModel)
        XCTAssertTrue(stand.has(Self.now))
    }

    /// Of all the models there are, the newest counts, whatever they are called.
    ///
    /// Fails without: the age in `newest(in:)`.
    func testTheNewestOfTwoIsTaken() throws {
        let stand = try StandInServer(self)
        try stand.publish("a-later-one.gguf")
        try stand.put(Self.now, in: stand.models)
        let later = try stand.put("a-later-one.gguf", in: stand.models)
        XCTAssertEqual(stand.place().model(), ModelPlace.Model(path: later, version: .newest, isNewest: true))
        try FileManager.default.removeItem(atPath: later)
        XCTAssertEqual(stand.place().model()?.isNewest, false)
    }

    // MARK: - What is deleted

    /// Fails without: the wait for an answer with the status 200 in `clearOutWhenItAnswers`.
    func testTheOldOnesAreDeletedOnlyWhenTheModelHasAnswered() async throws {
        for behaviour in [StandInServer.Behaviour.answersNothing, .fails, .serves] {
            let stand = try StandInServer(self, graphics: behaviour, main: behaviour)
            try stand.put(Self.now, in: stand.resources)
            for name in Self.earlier { try stand.put(name, in: stand.models) }
            _ = try await start(stand)
            XCTAssertEqual(stand.manager.isServing, behaviour != .fails)
            for name in Self.earlier { XCTAssertEqual(stand.has(name), behaviour != .serves, "\(behaviour) \(name)") }
        }
    }

    /// Everything else in that folder belongs to somebody, or nobody knows whose it is.
    ///
    /// Fails without: each of the looks in `clearOut` and `Folder.delete`: the samples (the size is in them), the name, the file itself and no link, the
    /// folder itself and no link, the file in use, and the app being the packaged one.
    func testOnlyFilesThatAreCertainlyOursAreDeleted() throws {
        func stand() throws -> (StandInServer, inside: String) {
            let stand = try StandInServer(self)
            return (stand, try stand.put(Self.now, in: stand.resources))
        }
        let files = FileManager.default
        do {
            let (stand, inside) = try stand(), place = stand.place()
            // The same size to the byte, and other contents
            var other = StandInServer.contents(Self.large)
            other[other.count - 1] ^= 1
            try stand.put(Self.large, in: stand.models, contents: other)
            // The contents of one of ours and more behind it, and one of ours under a name somebody gave it
            try stand.put(Self.gemma, in: stand.models, contents: StandInServer.contents(Self.gemma) + Data([0]))
            try stand.put("my copy.gguf", in: stand.models, contents: StandInServer.contents(Self.first))
            try stand.put("my-own-model.gguf", in: stand.models)
            // A link with the name of one of ours, to one of ours somewhere else
            let elsewhere = try stand.put("elsewhere.gguf", in: stand.folder, contents: StandInServer.contents(Self.first))
            try files.createSymbolicLink(atPath: stand.models + "/" + Self.first, withDestinationPath: elsewhere)
            let before = try files.contentsOfDirectory(atPath: stand.models).sorted()
            XCTAssertEqual(place.clearOut(inUse: inside), 0)
            XCTAssertEqual(try files.contentsOfDirectory(atPath: stand.models).sorted(), before)
            XCTAssertTrue(files.fileExists(atPath: elsewhere))
        }
        // The folder is a link to another one, and so is WriteRight's folder around it
        for level in ["/WriteRight/models", "/WriteRight"] {
            let (stand, inside) = try stand(), real = stand.folder + "/on-another-disk"
            try stand.put(Self.large, in: stand.models)
            try files.moveItem(atPath: stand.folder + level, toPath: real)
            try files.createSymbolicLink(atPath: stand.folder + level, withDestinationPath: real)
            XCTAssertTrue(stand.has(Self.large))
            XCTAssertEqual(stand.place().clearOut(inUse: inside), 0, level)
            XCTAssertTrue(stand.has(Self.large), level)
        }
        do {
            // In use: also where it was started under another name
            let (stand, _) = try stand(), path = try stand.put(Self.now, in: stand.models), second = stand.folder + "/second-name.gguf"
            try files.linkItem(atPath: path, toPath: second)
            XCTAssertEqual(stand.place().clearOut(inUse: path), 0)
            XCTAssertEqual(stand.place().clearOut(inUse: second), 0)
            XCTAssertEqual(stand.place().clearOut(inUse: stand.folder + "/gone.gguf"), 0, "nobody can say which one is in use")
            XCTAssertTrue(stand.has(Self.now))
        }
        do {
            // A tool or a test
            let (stand, inside) = try stand()
            try stand.put(Self.large, in: stand.models)
            XCTAssertEqual(stand.place(tidiesUp: false).clearOut(inUse: inside), 0)
            XCTAssertFalse(stand.place(tidiesUp: false).mayHaveSomethingToClearOut(inUse: inside))
            XCTAssertTrue(stand.has(Self.large))
            XCTAssertFalse(ModelPlace.ofThisApp.tidiesUp, "these tests leave the folder of this Mac alone")
            // And the app itself: what is free now
            XCTAssertTrue(stand.place().mayHaveSomethingToClearOut(inUse: inside))
            XCTAssertEqual(stand.place().clearOut(inUse: inside), Int64(StandInServer.contents(Self.large).count))
            XCTAssertFalse(stand.has(Self.large))
            XCTAssertFalse(stand.place().mayHaveSomethingToClearOut(inUse: inside), "then no question is asked for it again")
            XCTAssertTrue(files.fileExists(atPath: inside))
        }
    }

    /// Fails without: `tidyUpAtLaunch`, and the look at what is downloaded now.
    func testWhatIsLeftOfAHalfDoneDownloadIsDeletedAtTheStart() async throws {
        let stand = try StandInServer(self), spec = try stand.download()
        let rests = [Self.large, Self.gemma].map { $0 + ".part" }, stay = [Self.now + ".part", "my-own-model.gguf.part", Self.large + ".part.txt"]
        for name in rests + stay { try stand.put(name, in: stand.models) }
        _ = try await start(stand, download: spec)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: stand.models).sorted(), stay.sorted())
        try stand.put(rests[0], in: stand.models)
        stand.place(tidiesUp: false).deleteRests()
        XCTAssertTrue(stand.has(rests[0]))
    }

    /// The published files are known by their names, sizes and samples.
    ///
    /// Fails without: one of them in `MeasuredModel.earlierFiles`.
    func testTheEarlierFilesAreTheOnesThatWerePublished() {
        XCTAssertEqual(MeasuredModel.earlierFiles.map(\.name), Self.earlier)
        XCTAssertEqual(MeasuredModel.earlierFiles.map { ($0.bytes + 524_288) / 1_048_576 }, [769, 378, 1_056])
        for file in MeasuredModel.earlierFiles {
            XCTAssertTrue(file.samples.count == 64 && file.samples.allSatisfy(\.isHexDigit), file.name)
            XCTAssertNotEqual(file.name, Self.now)
        }
    }

    // MARK: - What can go wrong

    /// The file inside the app is not the one it was made with. No other model is started instead, and nothing is downloaded: the app itself
    /// has to be installed again.
    ///
    /// Fails without: `isFullApp` in `model()` and in `ensureReady`.
    func testADamagedModelInsideTheAppIsSaid() async throws {
        let stand = try StandInServer(self)
        try stand.put(Self.now, in: stand.resources, contents: Data("GGUF, cut off".utf8))
        for name in [Self.now, Self.large] { try stand.put(name, in: stand.models) }
        _ = try await start(stand, download: try stand.download())
        XCTAssertEqual(stand.manager.state, .failed(LlamaServerManager.damagedMessage))
        XCTAssertEqual(stand.manager.state.button, .startAgain)
        XCTAssertEqual(stand.starts, [])
        XCTAssertTrue(stand.has(Self.large))
    }

    /// Fails without: the state after a download that did not finish, with the reason, and without one where somebody stopped it.
    func testADownloadThatFailsSaysWhyAndCanBeStartedAgain() async throws {
        let stand = try StandInServer(self), bad = try stand.download(contents: Data("GGUF, but another one".utf8))
        _ = try await start(stand, download: bad)
        let manager = stand.manager!, downloader = ModelDownloader(modelsDirectory: stand.models)
        await manager.press(.download, downloader: downloader)
        guard case .noModel(let problem?) = manager.state else { return XCTFail("\(manager.state)") }
        XCTAssertEqual(manager.state.button, .download)
        XCTAssertTrue(manager.state.explanation(download: bad)?.contains(problem) ?? false)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: stand.models), [], "what came is not kept")

        // A file of the same size that lies there already is not the model either
        let right = try stand.download(), manager2 = try stand.makeManager(download: right)
        var other = StandInServer.contents(Self.now)
        other[other.count - 1] ^= 1
        try stand.put(Self.now, in: stand.models, contents: other)
        await manager2.press(.download, downloader: downloader)
        stand.assertUses(stand.models + "/" + Self.now)
        XCTAssertNil(downloader.errorMessage)
    }

    /// Fails without: the server going on with the file it has open, and the next start looking for what is there then.
    func testWhenTheAppIsReplacedWhileItRuns() async throws {
        let stand = try StandInServer(self), old = try stand.put(Self.now, in: stand.resources), next = "writeright-qwen3-0.6b-v4.gguf"
        try stand.publish(next)
        _ = try await start(stand)
        stand.assertUses(old)
        try FileManager.default.removeItem(atPath: old)
        let new = try stand.put(next, in: stand.resources)
        XCTAssertTrue(stand.manager.isServing)
        stand.manager.stop()
        XCTAssertEqual(stand.manager.state.button, .start)
        await stand.manager.press(.start, downloader: ModelDownloader(modelsDirectory: stand.models))
        stand.assertUses(new)
    }

    /// Fails without: one of the calls in the app: tidying up before the start, the one button, and no question of its own.
    func testTheAppOffersOneButtonAndNoChoice() throws {
        let app = try RepositoryFiles.code(of: "Sources/WriteRight/WriteRightApp.swift")
        let launch = try XCTUnwrap(RepositoryFiles.part(of: app, from: "tidyUpAtLaunch()", to: "ensureReady()"))
        XCTAssertTrue(launch.contains("announceStart()"))
        let settings = try RepositoryFiles.code(of: "Sources/WriteRight/SettingsTab.swift")
        XCTAssertTrue(settings.contains("ModelButtonView("))
        for file in ["WriteRightApp", "SettingsTab", "StatusHeader", "MainWindowView", "PlaygroundTab", "DebugLogViews", "EventTapController"] {
            let code = try RepositoryFiles.code(of: "Sources/WriteRight/\(file).swift")
            for word in ["Use It", "larger model", "smaller model", "Apple Intelligence", "modelPath", "engineMode", "NSOpenPanel", "1.7B"] {
                XCTAssertFalse(code.contains(word), "\(file).swift: \(word)")
            }
        }
    }
}
