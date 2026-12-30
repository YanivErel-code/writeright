import AppKit
import Combine
import WriteRightCore

#if NO_UPDATER

/// A self-signed build has no updater (see Package.swift). This keeps the rest of the app the same:
/// Settings says where new versions come from, and there is nothing to press.
@MainActor
final class UpdateController: NSObject, ObservableObject {
    @Published private(set) var phase: UpdatePhase = .unavailable(reason: UpdateConfigurationError.notPackaged.message)
    @Published private(set) var preference: UpdatePreference = .manual
    @Published private(set) var preferenceAsked = true
    @Published private(set) var updatedFromVersion: String?

    let currentVersion = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "development build"
    var ownWindowIsOpen: () -> Bool = { false }
    var suggestionIsShowing: () -> Bool = { false }
    var modelIsDownloading: () -> Bool = { false }
    var terminalLineIsOpen: () -> Bool = { false }
    var isAvailable: Bool { false }

    func start() {}
    func setPreference(_ newValue: UpdatePreference) {}
    func performAction() {}
    func noteQuietStart() {}
}

#else

import os
import Sparkle

/// Keeps WriteRight up to date from inside the app.
///
/// Sparkle does the work that must not go wrong: it reads the feed, downloads the new version, checks
/// its signature against the key inside this app and against this app's Developer ID, swaps the app
/// and reopens it. This class is the face of it. There are no update windows: everything Sparkle
/// reports becomes one `UpdatePhase`, which Settings, the window header and the menu bar show, and
/// the only thing a person ever presses is the Update button.
///
/// With "install automatically" chosen, a new version is downloaded in the background and put in
/// place while nobody is typing (see `UpdateInstallPolicy`), or at the latest when WriteRight quits.
@MainActor
final class UpdateController: NSObject, ObservableObject {
    @Published private(set) var phase: UpdatePhase = .idle {
        didSet {
            guard phase.logLine != oldValue.logLine else { return }
            // Version numbers and Sparkle's own error texts only. Shown by Console and `log show`,
            // which is also how the update test follows a copy that has no screen to look at.
            Self.log.notice("update: \(self.phase.logLine, privacy: .public)")
        }
    }
    @Published private(set) var preference: UpdatePreference = .manual
    /// False until the person has said how they want updates handled. Until then nothing connects.
    @Published private(set) var preferenceAsked: Bool
    /// Set on the first start after an update: the version that ran before.
    @Published private(set) var updatedFromVersion: String?

    let currentVersion: String

    /// Asked before an automatic install. All four are set by the app delegate.
    var ownWindowIsOpen: () -> Bool = { false }
    var suggestionIsShowing: () -> Bool = { false }
    var modelIsDownloading: () -> Bool = { false }
    var terminalLineIsOpen: () -> Bool = { false }

    private static let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? AppSettings.productionBundleIdentifier,
        category: "updates"
    )

    private let defaults: UserDefaults
    private var updater: SPUUpdater?
    /// Where the list of versions is fetched from: the address in the app's own, signed Info.plist.
    private var feedAddress: String?
    /// The Update button was pressed: carry the running check through to the restart.
    private var installRequested = false
    /// Sparkle's "install now and reopen" for a version that is downloaded and unpacked.
    private var heldInstall: (() -> Void)?
    private var quietInstallTimer: Timer?
    /// Set when a list of versions was turned down because its signature did not verify, until the
    /// check that fetched it has ended.
    private var feedRejected = false
    private static let rejectedFeedMessage =
        "The list of versions is not signed by this project, so it was ignored. Nothing was downloaded."
    private var shownVersion = ""
    private var receivedBytes: Int64 = 0
    private var expectedBytes: Int64 = 0

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let info = Bundle.main.infoDictionary
        self.currentVersion = (info?["CFBundleShortVersionString"] as? String) ?? "development build"
        self.preferenceAsked = UpdateLaunchNotes.preferenceWasAsked(in: defaults)
        super.init()
        self.updatedFromVersion = UpdateLaunchNotes.recordLaunch(version: currentVersion, in: defaults)
    }

    /// True when this copy can update itself at all.
    var isAvailable: Bool { updater != nil }

    func start() {
        guard updater == nil else { return }
        switch UpdateConfiguration.read(from: Bundle.main.infoDictionary) {
        case .failure(let error):
            phase = .unavailable(reason: error.message)
            return
        case .success(let configuration):
            feedAddress = configuration.feedURL.absoluteString
        }
        if !preferenceAsked {
            // Nothing is fetched before the question has been answered.
            defaults.set(false, forKey: "SUEnableAutomaticChecks")
            defaults.set(false, forKey: "SUAutomaticallyUpdate")
        }
        let updater = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: self, delegate: self)
        // macOS adds the languages set on this Mac to every web request. A check needs none of
        // that: every copy sends the same value.
        updater.httpHeaders = ["Accept-Language": "en"]
        do {
            try updater.start()
        } catch {
            phase = .unavailable(reason: "The updater could not start: \(error.localizedDescription)")
            return
        }
        self.updater = updater
        preference = .from(
            checksByItself: updater.automaticallyChecksForUpdates,
            installsByItself: updater.automaticallyDownloadsUpdates
        )
        Self.log.notice("update: started, version \(self.currentVersion, privacy: .public), \(self.preference.rawValue, privacy: .public)")
        pressButtonForTheUpdateTest()
    }

    /// Lets scripts/test_update_flow.sh press the buttons of a copy it has started itself, on a Mac
    /// whose screen is locked or that nobody sits at. It calls what the buttons call and nothing
    /// else: "check" and "install" are the Update button, the other three are the choices of the
    /// "keep up to date?" question. Read once, at start, from the environment of this one launch.
    /// A released copy (the real bundle identifier) does not look at it at all.
    private func pressButtonForTheUpdateTest() {
        guard Bundle.main.bundleIdentifier != AppSettings.productionBundleIdentifier,
              let action = ProcessInfo.processInfo.environment["WRITERIGHT_UPDATE_TEST_ACTION"]
        else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self else { return }
            Self.log.notice("update: test presses \(action, privacy: .public)")
            switch action {
            case "check": self.checkNow()
            case "install": self.installNow()
            default:
                if let choice = UpdatePreference(rawValue: action) { self.setPreference(choice) }
            }
        }
    }

    /// Stores the answer to "how should WriteRight be kept up to date?".
    func setPreference(_ newValue: UpdatePreference) {
        UpdateLaunchNotes.markPreferenceAsked(in: defaults)
        preferenceAsked = true
        preference = newValue
        guard let updater else { return }
        updater.automaticallyChecksForUpdates = newValue.checksByItself
        updater.automaticallyDownloadsUpdates = newValue.installsByItself
        if newValue.installsByItself {
            startQuietInstallTimerIfNeeded()
        }
        // Look right away, so the choice shows a result instead of doing nothing for an hour.
        if newValue.checksByItself, heldInstall == nil, updater.canCheckForUpdates {
            installRequested = false
            updater.checkForUpdatesInBackground()
        }
    }

    /// The Update button, wherever it is shown.
    func performAction() {
        switch phase.action {
        case .check: checkNow()
        case .install: installNow()
        case nil: break
        }
    }

    func checkNow() {
        guard let updater else { return }
        guard updater.canCheckForUpdates else {
            // A check or a download is already running in the background, where it shows nothing.
            // Say so; the phase moves on when that work reports or ends.
            if updater.sessionInProgress { phase = .checking }
            return
        }
        // Who has chosen "install automatically" does not have to press a second button for the
        // version this check finds.
        installRequested = preference.installsByItself
        if heldInstall != nil, installRequested {
            runHeldInstall(quiet: false)
            return
        }
        updater.checkForUpdates()
    }

    func installNow() {
        guard let updater else { return }
        installRequested = true
        if heldInstall != nil {
            runHeldInstall(quiet: false)
            return
        }
        // While a background download is running there is nothing to start: it is installed as soon
        // as it is ready, because `installRequested` is set. Show that the press was taken.
        guard updater.canCheckForUpdates else {
            if updater.sessionInProgress {
                phase = shownVersion.isEmpty ? .checking : .preparing(version: shownVersion, progress: 0)
            }
            return
        }
        updater.checkForUpdates()
    }

    /// WriteRight reopened without a window after an automatic install.
    func noteQuietStart() {
        Self.log.notice("update: quiet start, version \(self.currentVersion, privacy: .public)")
    }

    // MARK: - Installing a downloaded version

    private func runHeldInstall(quiet: Bool) {
        guard let install = heldInstall else { return }
        heldInstall = nil
        quietInstallTimer?.invalidate()
        quietInstallTimer = nil
        if quiet {
            UpdateLaunchNotes.expectQuietRelaunch(in: defaults)
        }
        phase = .installing(version: shownVersion)
        install()
    }

    private func startQuietInstallTimerIfNeeded() {
        guard heldInstall != nil, quietInstallTimer == nil else { return }
        quietInstallTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.installQuietlyIfNobodyIsTyping()
            }
        }
    }

    private func installQuietlyIfNobodyIsTyping() {
        guard heldInstall != nil, preference.installsByItself else { return }
        // The update test cannot wait for whoever is working at the Mac to stop typing. A copy with
        // a test identifier (never the real app) can be told that nobody types. Every other
        // condition still applies.
        let nobodyTypesForTest = Bundle.main.bundleIdentifier != AppSettings.productionBundleIdentifier
            && defaults.bool(forKey: "wr.test.nobodyTypes")
        let sinceLastKey = nobodyTypesForTest
            ? UpdateInstallPolicy.quietSeconds
            : CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
        guard UpdateInstallPolicy.mayInstallNow(
            secondsSinceLastKeyPress: sinceLastKey,
            ownWindowOpen: ownWindowIsOpen(),
            suggestionShowing: suggestionIsShowing(),
            modelDownloading: modelIsDownloading(),
            terminalLineOpen: terminalLineIsOpen()
        ) else { return }
        runHeldInstall(quiet: true)
    }

    private func version(of item: SUAppcastItem) -> String {
        item.displayVersionString
    }
}

// MARK: - What Sparkle reports

extension UpdateController: SPUUserDriver {
    func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) {
        // Not reached: the app asks by itself (see `updaterShouldPromptForPermissionToCheck`). If it
        // ever is, the answer is what the person has chosen so far, and never a system profile.
        reply(SUUpdatePermissionResponse(automaticUpdateChecks: preference.checksByItself, sendSystemProfile: false))
    }

    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {
        phase = .checking
    }

    func showUpdateFound(
        with appcastItem: SUAppcastItem,
        state: SPUUserUpdateState,
        reply: @escaping (SPUUserUpdateChoice) -> Void
    ) {
        shownVersion = version(of: appcastItem)

        if appcastItem.isInformationOnlyUpdate {
            // A version that can only be fetched by hand. WriteRight does not publish such updates.
            // If one ever appears, name the project's own download page: a web address taken from
            // the feed is never opened.
            installRequested = false
            phase = .failed(message: "Version \(shownVersion) cannot be installed from inside the app. "
                + "Get it from \(AppSettings.downloadPage).")
            reply(.dismiss)
            return
        }

        guard installRequested else {
            // Found by a check, and the person wants to decide. Show it and wait for the Update
            // button; nothing is downloaded.
            phase = (state.stage == .notDownloaded)
                ? .available(version: shownVersion)
                : .readyToInstall(version: shownVersion)
            reply(.dismiss)
            return
        }

        switch state.stage {
        case .notDownloaded:
            receivedBytes = 0
            expectedBytes = 0
            phase = .downloading(version: shownVersion, receivedBytes: 0, expectedBytes: 0)
        case .downloaded:
            phase = .preparing(version: shownVersion, progress: 0)
        case .installing:
            phase = .installing(version: shownVersion)
        @unknown default:
            phase = .preparing(version: shownVersion, progress: 0)
        }
        reply(.install)
    }

    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {}

    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: Error) {}

    func showUpdateNotFoundWithError(_ error: Error, acknowledgement: @escaping () -> Void) {
        installRequested = false
        if feedRejected {
            feedRejected = false
            phase = .failed(message: Self.rejectedFeedMessage)
            acknowledgement()
            return
        }
        let nsError = error as NSError
        let reason = (nsError.userInfo[SPUNoUpdateFoundReasonKey] as? NSNumber)
            .flatMap { SPUNoUpdateFoundReason(rawValue: OSStatus($0.int32Value)) }
        switch reason {
        case .systemIsTooOld, .systemIsTooNew, .hardwareDoesNotSupportARM64:
            // There is a newer version, but not for this Mac. Sparkle's text says which and why.
            phase = .failed(message: nsError.localizedDescription)
        default:
            phase = .upToDate(checkedAt: Date())
        }
        acknowledgement()
    }

    func showUpdaterError(_ error: Error, acknowledgement: @escaping () -> Void) {
        installRequested = false
        phase = .failed(message: feedRejected ? Self.rejectedFeedMessage : Self.message(for: error))
        feedRejected = false
        acknowledgement()
    }

    func showDownloadInitiated(cancellation: @escaping () -> Void) {
        receivedBytes = 0
        expectedBytes = 0
        phase = .downloading(version: shownVersion, receivedBytes: 0, expectedBytes: 0)
    }

    func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {
        expectedBytes = Int64(clamping: expectedContentLength)
        phase = .downloading(version: shownVersion, receivedBytes: receivedBytes, expectedBytes: expectedBytes)
    }

    func showDownloadDidReceiveData(ofLength length: UInt64) {
        receivedBytes += Int64(clamping: length)
        // A server may send more than it announced; never show more than 100 %.
        if expectedBytes > 0, receivedBytes > expectedBytes { expectedBytes = receivedBytes }
        phase = .downloading(version: shownVersion, receivedBytes: receivedBytes, expectedBytes: expectedBytes)
    }

    func showDownloadDidStartExtractingUpdate() {
        phase = .preparing(version: shownVersion, progress: 0)
    }

    func showExtractionReceivedProgress(_ progress: Double) {
        phase = .preparing(version: shownVersion, progress: progress)
    }

    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        if installRequested {
            phase = .installing(version: shownVersion)
            reply(.install)
        } else {
            phase = .readyToInstall(version: shownVersion)
            reply(.dismiss)
        }
    }

    func showInstallingUpdate(
        withApplicationTerminated applicationTerminated: Bool,
        retryTerminatingApplication: @escaping () -> Void
    ) {
        phase = .installing(version: shownVersion)
    }

    func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) {
        acknowledgement()
    }

    func dismissUpdateInstallation() {
        // The end of whatever was going on. A result (newest version, new version found, error)
        // stays on screen; a check or download that ended without one goes back to rest.
        switch phase {
        case .checking, .downloading, .preparing:
            phase = .idle
        case .unavailable, .idle, .upToDate, .available, .readyToInstall, .installing, .failed:
            break
        }
    }

    private static func message(for error: Error) -> String {
        let nsError = error as NSError
        var text = nsError.localizedDescription
        if let suggestion = nsError.localizedRecoverySuggestion, !suggestion.isEmpty {
            text += " " + suggestion
        }
        return text
    }
}

extension UpdateController: SPUUpdaterDelegate {
    /// The app asks in its own window, once, and stores the answer (see `setPreference`).
    func updaterShouldPromptForPermissionToCheck(forUpdates updater: SPUUpdater) -> Bool {
        false
    }

    /// Without this, Sparkle would prefer an address stored in the app's settings (`SUFeedURL`),
    /// which any program running as the user can write. The address is the one the app was built
    /// and signed with, and nothing else.
    func feedURLString(for updater: SPUUpdater) -> String? {
        feedAddress
    }

    /// The list of versions must carry this project's signature. Sparkle checks that, but it does
    /// not drop a list that fails for good: after some weeks of failures it hands the items over in
    /// a reduced "fallback" form. WriteRight takes nothing from such a list, ever: the version is
    /// not shown, not downloaded and not installed.
    func updater(
        _ updater: SPUUpdater,
        shouldProceedWithUpdate updateItem: SUAppcastItem,
        updateCheck: SPUUpdateCheck
    ) throws {
        guard updateItem.signingValidationStatus != .succeeded else { return }
        feedRejected = true
        Self.log.notice("update: list of versions rejected, its signature did not verify")
        throw NSError(
            domain: "WriteRight.updates",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: Self.rejectedFeedMessage]
        )
    }

    /// Nothing about the Mac is ever sent with a check.
    func allowedSystemProfileKeys(for updater: SPUUpdater) -> [String]? {
        []
    }

    /// A version was downloaded and unpacked in the background. Sparkle installs it when WriteRight
    /// quits; taking the handler lets it be installed earlier, at a moment nobody is typing.
    func updater(
        _ updater: SPUUpdater,
        willInstallUpdateOnQuit item: SUAppcastItem,
        immediateInstallationBlock immediateInstallHandler: @escaping () -> Void
    ) -> Bool {
        shownVersion = version(of: item)
        heldInstall = immediateInstallHandler
        phase = .readyToInstall(version: shownVersion)
        if installRequested {
            runHeldInstall(quiet: false)
        } else {
            startQuietInstallTimerIfNeeded()
        }
        return true
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
        if heldInstall == nil {
            installRequested = false
        }
        let rejected = feedRejected
        feedRejected = false
        // A background check that failed (no network, say) is not worth a message; one the person
        // started has already been reported through `showUpdaterError`.
        switch phase {
        case .checking, .downloading, .preparing:
            // The exception: the person was waiting for this check, and the list was turned down.
            phase = rejected ? .failed(message: Self.rejectedFeedMessage) : .idle
        case .unavailable, .idle, .upToDate, .available, .readyToInstall, .installing, .failed:
            break
        }
    }
}

#endif
