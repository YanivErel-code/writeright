import XCTest
@testable import WriteRightCore

final class UpdateModelTests: XCTestCase {
    func testTheButtonDoesOneThingPerPhase() {
        XCTAssertEqual(UpdatePhase.idle.action, .check)
        XCTAssertEqual(UpdatePhase.upToDate(checkedAt: Date()).action, .check)
        XCTAssertEqual(UpdatePhase.failed(message: "x").action, .check)
        XCTAssertEqual(UpdatePhase.available(version: "1.2.1").action, .install(version: "1.2.1"))
        XCTAssertEqual(UpdatePhase.readyToInstall(version: "1.2.1").action, .install(version: "1.2.1"))
        // Nothing to press while work is under way, or when this copy cannot update itself.
        for phase: UpdatePhase in [
            .checking,
            .downloading(version: "1.2.1", receivedBytes: 1, expectedBytes: 2),
            .preparing(version: "1.2.1", progress: 0.5),
            .installing(version: "1.2.1"),
            .unavailable(reason: "no feed")
        ] {
            XCTAssertNil(phase.action, "\(phase)")
        }
        XCTAssertEqual(UpdatePhase.idle.buttonTitle, "Check for Updates")
        XCTAssertEqual(UpdatePhase.available(version: "1.2.1").buttonTitle, "Update to 1.2.1")
    }

    func testBusyAndNewerVersion() {
        XCTAssertTrue(UpdatePhase.checking.isBusy)
        XCTAssertTrue(UpdatePhase.installing(version: "2").isBusy)
        XCTAssertFalse(UpdatePhase.available(version: "2").isBusy)
        XCTAssertFalse(UpdatePhase.readyToInstall(version: "2").isBusy)
        XCTAssertEqual(UpdatePhase.downloading(version: "2", receivedBytes: 0, expectedBytes: 0).newerVersion, "2")
        XCTAssertNil(UpdatePhase.upToDate(checkedAt: Date()).newerVersion)
        XCTAssertNil(UpdatePhase.failed(message: "x").newerVersion)
    }

    func testProgressIsKnownOnlyWhenTheSizeIs() {
        XCTAssertNil(UpdatePhase.downloading(version: "2", receivedBytes: 10, expectedBytes: 0).progress)
        XCTAssertEqual(UpdatePhase.downloading(version: "2", receivedBytes: 50, expectedBytes: 200).progress, 0.25)
        XCTAssertEqual(UpdatePhase.downloading(version: "2", receivedBytes: 300, expectedBytes: 200).progress, 1)
        XCTAssertEqual(UpdatePhase.preparing(version: "2", progress: 1.7).progress, 1)
        XCTAssertEqual(UpdatePhase.preparing(version: "2", progress: -1).progress, 0)
        XCTAssertNil(UpdatePhase.checking.progress)
    }

    func testStatusLines() {
        XCTAssertEqual(UpdatePhase.idle.statusLine(currentVersion: "1.2.0"), "Version 1.2.0")
        XCTAssertEqual(
            UpdatePhase.upToDate(checkedAt: Date()).statusLine(currentVersion: "1.2.0"),
            "Version 1.2.0 is the newest version."
        )
        XCTAssertEqual(
            UpdatePhase.downloading(version: "1.2.1", receivedBytes: 4_200_000, expectedBytes: 16_000_000)
                .statusLine(currentVersion: "1.2.0"),
            "Downloading version 1.2.1: 4.2 of 16 MB"
        )
        XCTAssertEqual(
            UpdatePhase.downloading(version: "1.2.1", receivedBytes: 0, expectedBytes: 0).statusLine(currentVersion: "1.2.0"),
            "Downloading version 1.2.1…"
        )
        XCTAssertTrue(UpdatePhase.failed(message: "No network.").statusLine(currentVersion: "1").contains("No network."))
        XCTAssertEqual(UpdatePhase.unavailable(reason: "Built without it.").statusLine(currentVersion: "1"), "Built without it.")
    }

    func testALogLineDoesNotChangeWithProgress() {
        XCTAssertEqual(
            UpdatePhase.downloading(version: "1.2.1", receivedBytes: 1, expectedBytes: 9).logLine,
            UpdatePhase.downloading(version: "1.2.1", receivedBytes: 8, expectedBytes: 9).logLine
        )
        XCTAssertEqual(
            UpdatePhase.preparing(version: "1.2.1", progress: 0.1).logLine,
            UpdatePhase.preparing(version: "1.2.1", progress: 0.9).logLine
        )
        XCTAssertEqual(UpdatePhase.available(version: "1.2.1").logLine, "available 1.2.1")
        XCTAssertEqual(UpdatePhase.upToDate(checkedAt: Date()).logLine, "up to date")
        XCTAssertEqual(UpdatePhase.failed(message: "No network.").logLine, "failed (No network.)")
    }

    // MARK: - When an update may install by itself

    func testAnAutomaticInstallWaitsForAQuietMoment() {
        func may(_ seconds: TimeInterval, window: Bool = false, suggestion: Bool = false, model: Bool = false, terminal: Bool = false) -> Bool {
            UpdateInstallPolicy.mayInstallNow(
                secondsSinceLastKeyPress: seconds,
                ownWindowOpen: window,
                suggestionShowing: suggestion,
                modelDownloading: model,
                terminalLineOpen: terminal
            )
        }
        XCTAssertTrue(may(UpdateInstallPolicy.quietSeconds))
        XCTAssertTrue(may(3600))
        XCTAssertFalse(may(UpdateInstallPolicy.quietSeconds - 0.1), "somebody is typing")
        XCTAssertFalse(may(0))
        for seconds in [UpdateInstallPolicy.quietSeconds, UpdateInstallPolicy.longPauseSeconds - 0.1] {
            XCTAssertFalse(may(seconds, window: true), "the WriteRight window is open")
            XCTAssertFalse(may(seconds, suggestion: true), "a suggestion is waiting for an answer")
            XCTAssertFalse(may(seconds, terminal: true), "a half-typed terminal line would lose its beginning")
        }
        // None of the three may hold an update back for good
        XCTAssertTrue(may(UpdateInstallPolicy.longPauseSeconds, window: true, suggestion: true, terminal: true))
        XCTAssertFalse(may(UpdateInstallPolicy.quietSeconds, model: true), "a model download would be cut off")
        XCTAssertFalse(may(86_400, model: true), "a model download would be cut off")
        XCTAssertFalse(may(.nan))
        XCTAssertFalse(may(.infinity))
    }

    func testPreferenceMapsToTheTwoSwitches() {
        XCTAssertEqual(UpdatePreference.from(checksByItself: true, installsByItself: true), .automatic)
        XCTAssertEqual(UpdatePreference.from(checksByItself: true, installsByItself: false), .notify)
        XCTAssertEqual(UpdatePreference.from(checksByItself: false, installsByItself: false), .manual)
        // "Install by itself" without checking makes no sense and means: do nothing by itself.
        XCTAssertEqual(UpdatePreference.from(checksByItself: false, installsByItself: true), .manual)
        for preference in UpdatePreference.allCases {
            XCTAssertEqual(
                UpdatePreference.from(
                    checksByItself: preference.checksByItself,
                    installsByItself: preference.installsByItself
                ),
                preference
            )
        }
        XCTAssertFalse(UpdatePreference.manual.checksByItself)
        XCTAssertFalse(UpdatePreference.notify.installsByItself)
    }

    // MARK: - Notes for the next start

    func testTheStartAfterAnAutomaticInstallIsQuietOnce() throws {
        let defaults = try TestDefaults.make(self)
        let now = Date(timeIntervalSince1970: 5_000_000)
        XCTAssertFalse(UpdateLaunchNotes.consumeQuietRelaunch(in: defaults, now: now), "no note, no quiet start")

        UpdateLaunchNotes.expectQuietRelaunch(in: defaults, now: now)
        XCTAssertTrue(UpdateLaunchNotes.consumeQuietRelaunch(in: defaults, now: now.addingTimeInterval(8)))
        XCTAssertFalse(UpdateLaunchNotes.consumeQuietRelaunch(in: defaults, now: now.addingTimeInterval(9)), "only once")
    }

    func testAnOldOrImpossibleNoteDoesNotSilenceAStart() throws {
        let defaults = try TestDefaults.make(self)
        let now = Date(timeIntervalSince1970: 5_000_000)

        // The install never happened and the app is opened by hand an hour later.
        UpdateLaunchNotes.expectQuietRelaunch(in: defaults, now: now)
        XCTAssertFalse(UpdateLaunchNotes.consumeQuietRelaunch(in: defaults, now: now.addingTimeInterval(3600)))
        XCTAssertFalse(UpdateLaunchNotes.consumeQuietRelaunch(in: defaults, now: now), "the note is used up either way")

        // The clock was set back: the note would be valid for days.
        UpdateLaunchNotes.expectQuietRelaunch(in: defaults, now: now)
        XCTAssertFalse(UpdateLaunchNotes.consumeQuietRelaunch(in: defaults, now: now.addingTimeInterval(-86_400)))
    }

    func testTheVersionBeforeAnUpdateIsReportedOnce() throws {
        let defaults = try TestDefaults.make(self)
        XCTAssertNil(UpdateLaunchNotes.recordLaunch(version: "1.2.0", in: defaults), "first start ever")
        XCTAssertNil(UpdateLaunchNotes.recordLaunch(version: "1.2.0", in: defaults), "same version again")
        XCTAssertEqual(UpdateLaunchNotes.recordLaunch(version: "1.2.1", in: defaults), "1.2.0")
        XCTAssertNil(UpdateLaunchNotes.recordLaunch(version: "1.2.1", in: defaults))
    }

    func testTheQuestionIsAskedUntilItIsAnswered() throws {
        let defaults = try TestDefaults.make(self)
        XCTAssertFalse(UpdateLaunchNotes.preferenceWasAsked(in: defaults))
        UpdateLaunchNotes.markPreferenceAsked(in: defaults)
        XCTAssertTrue(UpdateLaunchNotes.preferenceWasAsked(in: defaults))
    }

    // MARK: - What the packaging step wrote into the app

    private let goodKey = Data(repeating: 7, count: 32).base64EncodedString()

    func testACopyWithoutFeedAndKeyHasNoUpdater() {
        XCTAssertEqual(UpdateConfiguration.read(from: nil), .failure(.notPackaged))
        XCTAssertEqual(UpdateConfiguration.read(from: [:]), .failure(.notPackaged))
        XCTAssertEqual(UpdateConfiguration.read(from: ["SUFeedURL": "", "SUPublicEDKey": " "]), .failure(.notPackaged))
    }

    func testFeedAndKeyMustBothBeValid() throws {
        let good = UpdateConfiguration.read(from: [
            "SUFeedURL": "https://example.org/releases/latest/download/appcast.xml",
            "SUPublicEDKey": goodKey
        ])
        XCTAssertEqual(try good.get().feedURL.host, "example.org")
        XCTAssertEqual(try good.get().publicKey, goodKey)

        // A feed served by this Mac itself (the update test) is the only one allowed without https.
        for feed in ["http://127.0.0.1:18777/appcast.xml", "http://localhost:18777/appcast.xml"] {
            XCTAssertNoThrow(try UpdateConfiguration.read(from: ["SUFeedURL": feed, "SUPublicEDKey": goodKey]).get(), feed)
        }
        // Never over plain http, never from a file, never without a host.
        for feed in [
            "http://example.org/appcast.xml", "http://127.0.0.1.example.org/appcast.xml",
            "http://localhost.example.org/a.xml", "ftp://127.0.0.1/appcast.xml",
            "file:///tmp/appcast.xml", "https:///appcast.xml", "appcast.xml", ""
        ] {
            XCTAssertEqual(
                UpdateConfiguration.read(from: ["SUFeedURL": feed, "SUPublicEDKey": goodKey]),
                .failure(.badFeed),
                feed
            )
        }
        // A key must be 32 bytes of base64.
        for key in ["", "not base64 !!", Data(repeating: 7, count: 31).base64EncodedString(), Data(repeating: 7, count: 64).base64EncodedString()] {
            XCTAssertEqual(
                UpdateConfiguration.read(from: ["SUFeedURL": "https://example.org/appcast.xml", "SUPublicEDKey": key]),
                .failure(.badKey),
                key
            )
        }
        for error in [UpdateConfigurationError.notPackaged, .badFeed, .badKey] {
            XCTAssertTrue(error.message.contains(AppSettings.downloadPage))
        }
    }
}

final class MemoryDefaultsTests: XCTestCase {
    /// The store the other tests rely on must behave like the real one for what the app uses.
    func testItReadsBackWhatWasSetLikeARealStore() {
        let defaults: UserDefaults = MemoryDefaults()
        XCTAssertNil(defaults.object(forKey: "missing"))
        XCTAssertFalse(defaults.bool(forKey: "missing"))
        XCTAssertEqual(defaults.double(forKey: "missing"), 0)
        XCTAssertEqual(defaults.integer(forKey: "missing"), 0)
        XCTAssertNil(defaults.string(forKey: "missing"))
        XCTAssertNil(defaults.stringArray(forKey: "missing"))

        defaults.set(true, forKey: "flag")
        defaults.set(12.5, forKey: "number")
        defaults.set(7, forKey: "count")
        defaults.set("text", forKey: "word")
        defaults.set(["a", "b"], forKey: "list")
        XCTAssertTrue(defaults.bool(forKey: "flag"))
        XCTAssertEqual(defaults.object(forKey: "flag") as? Bool, true)
        XCTAssertEqual(defaults.double(forKey: "number"), 12.5)
        XCTAssertEqual(defaults.integer(forKey: "count"), 7)
        XCTAssertEqual(defaults.object(forKey: "count") as? Int, 7)
        XCTAssertEqual(defaults.string(forKey: "word"), "text")
        XCTAssertEqual(defaults.stringArray(forKey: "list") ?? [], ["a", "b"])

        defaults.removeObject(forKey: "flag")
        XCTAssertFalse(defaults.bool(forKey: "flag"))
        // Another store does not see any of it.
        XCTAssertNil(MemoryDefaults().string(forKey: "word"))
    }
}
