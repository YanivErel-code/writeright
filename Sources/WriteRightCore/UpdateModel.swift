import Foundation

/// What the in-app updater is doing, as the app shows it.
///
/// Plain state without any type of the update framework, so the wording, the button and the rules
/// below can be tested on their own.
public enum UpdatePhase: Equatable, Sendable {
    /// This copy cannot update itself (a build made without an update feed, for example).
    case unavailable(reason: String)
    case idle
    case checking
    case upToDate(checkedAt: Date)
    /// A newer version is published; nothing has been downloaded.
    case available(version: String)
    case downloading(version: String, receivedBytes: Int64, expectedBytes: Int64)
    /// Downloaded; being checked and unpacked.
    case preparing(version: String, progress: Double)
    /// Checked and unpacked. It is put in place when WriteRight quits, or on request.
    case readyToInstall(version: String)
    case installing(version: String)
    case failed(message: String)
}

/// The one thing the Update button does in a given phase.
public enum UpdateAction: Equatable, Sendable {
    case check
    case install(version: String)
}

extension UpdatePhase {
    /// The action of the Update button, or nil while there is nothing to press.
    public var action: UpdateAction? {
        switch self {
        case .idle, .upToDate, .failed:
            return .check
        case .available(let version), .readyToInstall(let version):
            return .install(version: version)
        case .unavailable, .checking, .downloading, .preparing, .installing:
            return nil
        }
    }

    public var buttonTitle: String {
        switch action {
        case .check: return "Check for Updates"
        case .install(let version): return "Update to \(version)"
        case nil: return "Updating…"
        }
    }

    /// True while work is going on that the user started or that will end in a restart.
    public var isBusy: Bool {
        switch self {
        case .checking, .downloading, .preparing, .installing: return true
        case .unavailable, .idle, .upToDate, .available, .readyToInstall, .failed: return false
        }
    }

    /// A newer version is known (found, downloaded or being installed).
    public var newerVersion: String? {
        switch self {
        case .available(let v), .readyToInstall(let v), .installing(let v): return v
        case .downloading(let v, _, _): return v
        case .preparing(let v, _): return v
        case .unavailable, .idle, .checking, .upToDate, .failed: return nil
        }
    }

    /// Progress from 0 to 1, or nil when it is not known.
    public var progress: Double? {
        switch self {
        case .downloading(_, let received, let expected):
            guard expected > 0 else { return nil }
            return min(1, max(0, Double(received) / Double(expected)))
        case .preparing(_, let progress):
            return min(1, max(0, progress))
        default:
            return nil
        }
    }

    public func statusLine(currentVersion: String) -> String {
        switch self {
        case .unavailable(let reason):
            return reason
        case .idle:
            return "Version \(currentVersion)"
        case .checking:
            return "Checking for a new version…"
        case .upToDate:
            return "Version \(currentVersion) is the newest version."
        case .available(let version):
            return "Version \(version) is available."
        case .downloading(let version, let received, let expected):
            if expected > 0 {
                return "Downloading version \(version): \(Self.megabytes(received)) of \(Self.megabytes(expected)) MB"
            }
            return "Downloading version \(version)…"
        case .preparing(let version, _):
            return "Checking and unpacking version \(version)…"
        case .readyToInstall(let version):
            // True whatever the person chose: once a version is downloaded, the updater installs
            // it when WriteRight quits at the latest.
            return "Version \(version) is downloaded. It is installed the next time WriteRight restarts, or now with Update."
        case .installing(let version):
            return "Installing version \(version). WriteRight will reopen by itself."
        case .failed(let message):
            return "The update did not work: \(message)"
        }
    }

    /// The phase as one word for the log, with the version or message it carries. Progress is left
    /// out, so a download is one line and not one per chunk.
    public var logLine: String {
        switch self {
        case .unavailable(let reason): return "unavailable (\(reason))"
        case .idle: return "idle"
        case .checking: return "checking"
        case .upToDate: return "up to date"
        case .available(let version): return "available \(version)"
        case .downloading(let version, _, _): return "downloading \(version)"
        case .preparing(let version, _): return "preparing \(version)"
        case .readyToInstall(let version): return "ready to install \(version)"
        case .installing(let version): return "installing \(version)"
        case .failed(let message): return "failed (\(message))"
        }
    }

    private static func megabytes(_ bytes: Int64) -> String {
        let value = Double(bytes) / 1_000_000
        return value >= 10 ? String(format: "%.0f", value) : String(format: "%.1f", value)
    }
}

/// When a downloaded update may be put in place by itself.
///
/// Installing means WriteRight quits and reopens, which takes a second or two in which nothing is
/// corrected. So it waits for a moment when nobody is typing, WriteRight's own window is closed, no
/// suggestion is waiting for an answer and no terminal line is half typed. Any of these can last
/// for days (a window left open, a line never finished), so after a long pause without a key press
/// they no longer count. A model download is never cut off.
public enum UpdateInstallPolicy {
    /// Seconds without a key press before an automatic install may start.
    public static let quietSeconds: TimeInterval = 30
    /// After this long without a key press nobody is in the middle of anything.
    public static let longPauseSeconds: TimeInterval = 600

    public static func mayInstallNow(
        secondsSinceLastKeyPress: TimeInterval,
        ownWindowOpen: Bool,
        suggestionShowing: Bool,
        modelDownloading: Bool,
        terminalLineOpen: Bool
    ) -> Bool {
        guard secondsSinceLastKeyPress.isFinite else { return false }
        guard !modelDownloading, secondsSinceLastKeyPress >= quietSeconds else { return false }
        if secondsSinceLastKeyPress >= longPauseSeconds { return true }
        return !ownWindowOpen
            && !suggestionShowing
            // A restart forgets how a half-typed terminal line began (a command? a password
            // prompt?), and what is typed next would be judged without it.
            && !terminalLineOpen
    }
}

/// What the user chose when asked how WriteRight should be kept up to date.
public enum UpdatePreference: String, CaseIterable, Sendable {
    /// Check once an hour and install by itself.
    case automatic
    /// Check once an hour and show an Update button.
    case notify
    /// Never connect; the user presses "Check for Updates".
    case manual

    public var checksByItself: Bool { self != .manual }
    public var installsByItself: Bool { self == .automatic }

    public var title: String {
        switch self {
        case .automatic: return "Install automatically"
        case .notify: return "Tell me"
        case .manual: return "Only when I ask"
        }
    }

    public static func from(checksByItself: Bool, installsByItself: Bool) -> UpdatePreference {
        if !checksByItself { return .manual }
        return installsByItself ? .automatic : .notify
    }
}

/// Small notes the app leaves for its own next start, in its preferences.
public enum UpdateLaunchNotes {
    static let quietUntilKey = "wr.update.quietRelaunchUntil"
    static let lastVersionKey = "wr.update.lastRunVersion"
    static let preferenceAskedKey = "wr.update.preferenceAsked"

    /// How long after an automatic install a start still counts as "the restart of that install".
    public static let quietWindow: TimeInterval = 180

    /// Called right before an automatic install: the restart that follows must not open a window or
    /// take the keyboard focus away from what the user is doing.
    public static func expectQuietRelaunch(in defaults: UserDefaults, now: Date = Date()) {
        defaults.set(now.addingTimeInterval(quietWindow).timeIntervalSince1970, forKey: quietUntilKey)
    }

    /// True once, on the start that follows `expectQuietRelaunch`.
    public static func consumeQuietRelaunch(in defaults: UserDefaults, now: Date = Date()) -> Bool {
        let until = defaults.double(forKey: quietUntilKey)
        defaults.removeObject(forKey: quietUntilKey)
        guard until > 0 else { return false }
        let remaining = until - now.timeIntervalSince1970
        // A note from the future beyond the window is a changed clock or a stale file, not a restart.
        return remaining >= 0 && remaining <= quietWindow
    }

    /// Records the version now running and returns the version that ran before, when it differs.
    public static func recordLaunch(version: String, in defaults: UserDefaults) -> String? {
        let previous = defaults.string(forKey: lastVersionKey)
        defaults.set(version, forKey: lastVersionKey)
        guard let previous, !previous.isEmpty, previous != version else { return nil }
        return previous
    }

    public static func preferenceWasAsked(in defaults: UserDefaults) -> Bool {
        defaults.bool(forKey: preferenceAskedKey)
    }

    public static func markPreferenceAsked(in defaults: UserDefaults) {
        defaults.set(true, forKey: preferenceAskedKey)
    }
}

/// Reads what the packaging step wrote into Info.plist for the updater.
public struct UpdateConfiguration: Equatable, Sendable {
    public let feedURL: URL
    public let publicKey: String

    /// The configuration, or the reason this copy cannot update itself.
    public static func read(from info: [String: Any]?) -> Result<UpdateConfiguration, UpdateConfigurationError> {
        guard let info else { return .failure(.notPackaged) }
        let feed = (info["SUFeedURL"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let key = (info["SUPublicEDKey"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !feed.isEmpty || !key.isEmpty else { return .failure(.notPackaged) }
        guard let url = URL(string: feed), let host = url.host?.lowercased(), !host.isEmpty else {
            return .failure(.badFeed)
        }
        // Always https. The one exception is a feed served by this Mac itself, which is how the
        // update test runs; such an address is useless to anybody else.
        let scheme = url.scheme?.lowercased()
        let isLoopback = host == "127.0.0.1" || host == "localhost"
        guard scheme == "https" || (scheme == "http" && isLoopback) else {
            return .failure(.badFeed)
        }
        // An Ed25519 public key is 32 bytes.
        guard let decoded = Data(base64Encoded: key), decoded.count == 32 else {
            return .failure(.badKey)
        }
        return .success(UpdateConfiguration(feedURL: url, publicKey: key))
    }
}

public enum UpdateConfigurationError: Error, Equatable, Sendable {
    /// Built from source or for testing: no feed, no key.
    case notPackaged
    case badFeed
    case badKey

    public var message: String {
        switch self {
        case .notPackaged:
            return "This copy was built without the updater. New versions: \(AppSettings.downloadPage)"
        case .badFeed:
            return "This copy has no valid update address. New versions: \(AppSettings.downloadPage)"
        case .badKey:
            return "This copy has no valid update key. New versions: \(AppSettings.downloadPage)"
        }
    }
}
