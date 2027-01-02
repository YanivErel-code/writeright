import Foundation
import Combine

public struct DiffSegment: Equatable, Identifiable, Sendable {
    public enum Kind: Equatable, Sendable {
        case unchanged
        case removed
        case added
    }

    public let id: UUID
    public let kind: Kind
    public let text: String

    public init(id: UUID = UUID(), kind: Kind, text: String) {
        self.id = id
        self.kind = kind
        self.text = text
    }
}

public struct IssueSpan: Equatable, Sendable {
    public let rangeInSentence: NSRange
    public let originalText: String
    public let replacementText: String

    public init(rangeInSentence: NSRange, originalText: String, replacementText: String) {
        self.rangeInSentence = rangeInSentence
        self.originalText = originalText
        self.replacementText = replacementText
    }
}

public struct GrammarSuggestion: Equatable, Identifiable, Sendable {
    public let id: UUID
    public let original: String
    public let corrected: String
    public let diffs: [DiffSegment]
    public let issueSpans: [IssueSpan]
    public let sentenceRangeInField: NSRange?
    public let sourceAppBundleId: String?
    public let isTerminalBuffer: Bool
    public let latencyMs: Int
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        original: String,
        corrected: String,
        diffs: [DiffSegment],
        issueSpans: [IssueSpan] = [],
        sentenceRangeInField: NSRange? = nil,
        sourceAppBundleId: String?,
        isTerminalBuffer: Bool,
        latencyMs: Int,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.original = original
        self.corrected = corrected
        self.diffs = diffs
        self.issueSpans = issueSpans
        self.sentenceRangeInField = sentenceRangeInField
        self.sourceAppBundleId = sourceAppBundleId
        self.isTerminalBuffer = isTerminalBuffer
        self.latencyMs = latencyMs
        self.createdAt = createdAt
    }
}

public enum CorrectionKind: String, Equatable, Sendable {
    case liveTypo = "Typo"
    case grammarFix = "Grammar"

    /// What History calls a fix of this kind: the words the session count uses ("4 typos · 2 sentences").
    public var label: String {
        switch self {
        case .liveTypo: return "Typo"
        case .grammarFix: return "Sentence"
        }
    }
}

public struct CorrectionRecord: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let timestamp: Date
    public let original: String
    public let corrected: String
    public let kind: CorrectionKind
    public let appName: String

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        original: String,
        corrected: String,
        kind: CorrectionKind,
        appName: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.original = original
        self.corrected = corrected
        self.kind = kind
        self.appName = appName
    }
}

/// What the language model computes on.
public enum ComputeDevice: Equatable, Sendable {
    case graphicsProcessor
    case mainProcessor
}

public enum LlamaServerState: Equatable, Sendable {
    case stopped
    /// The model is not on this Mac (Lite). `problem`: why the last download did not finish, where there was one and nobody stopped it.
    case noModel(problem: String?)
    case downloading(progress: Double, detail: String)
    case starting
    /// Starting, and it takes longer than usual: normally the first start on a Mac, where macOS
    /// has to translate the model's graphics code.
    case preparing
    case ready(modelName: String)
    case failed(String)

    public var statusText: String {
        switch self {
        case .stopped:
            return "Language model stopped"
        case .noModel:
            return "The language model is not on this Mac yet"
        case .downloading(_, let detail):
            return detail
        case .starting:
            return "Starting the language model…"
        case .preparing:
            return "Preparing the language model…"
        case .ready(let modelName):
            return "Ready (\(modelName))"
        case .failed(let reason):
            return "Language model problem: \(reason)"
        }
    }

    /// For the places with room for a sentence.
    public static let preparingLine = "Preparing the language model for this Mac. This can take a minute or two, normally only the first time."

    public var isReady: Bool {
        if case .ready = self { return true }
        return false
    }

    /// What to tell someone who asks for a check while the model cannot answer. "Still starting" is
    /// only true while it is starting: with no model installed it would never finish.
    public var notReadyHint: String {
        switch self {
        case .ready:
            return ""
        case .starting:
            return "The language model is still starting…"
        case .preparing:
            return Self.preparingLine
        case .downloading:
            return "The language model is still downloading…"
        case .stopped:
            return "The language model is stopped. Start it in WriteRight's window."
        case .noModel:
            return "The language model is not on this Mac yet. Download it in WriteRight's window."
        case .failed(let reason):
            return reason
        }
    }
}

/// The one button that helps where the language model does not work.
public enum ModelButton: Equatable, Sendable {
    case start, startAgain, download, cancel

    public var title: String {
        switch self {
        case .start: return "Start"
        case .startAgain: return "Start Again"
        case .download: return "Download"
        case .cancel: return "Cancel"
        }
    }

    /// In the menu, where nothing beside it says what it is about. Nil: not there.
    public func menuTitle(download: DownloadableModelSpec?) -> String? {
        switch self {
        case .start, .startAgain: return "Start the Language Model"
        case .download: return download.map { "Download the Language Model (\($0.approxSizeMB) MB)" }
        case .cancel: return nil
        }
    }
}

extension LlamaServerState {
    public var button: ModelButton? {
        switch self {
        case .stopped: return .start
        case .failed: return .startAgain
        case .noModel: return .download
        case .downloading: return .cancel
        case .starting, .preparing, .ready: return nil
        }
    }

    /// Beside the name of the model in Settings: whether it is ready.
    public var inAWord: String {
        switch self {
        case .ready: return "Ready"
        case .starting, .preparing: return "Starting…"
        case .downloading: return "Downloading…"
        case .stopped, .failed: return "Not running"
        case .noModel: return "Not on this Mac yet"
        }
    }

    /// What is the matter, for the places with room for a sentence. Nil when nothing is.
    /// - Parameter download: what the button would load.
    public func explanation(download: DownloadableModelSpec?) -> String? {
        switch self {
        case .ready, .starting, .stopped, .downloading: return nil
        case .preparing: return Self.preparingLine
        case .failed(let reason): return reason
        case .noModel(let problem):
            let source = download?.source ?? "It cannot be downloaded at the moment."
            return problem.map { "The download did not finish. \($0) " + source } ?? source
        }
    }
}

/// How much was fixed since WriteRight was started, in the words the window, the menu and History
/// share: a fix is a "typo" or a "sentence".
public enum SessionTally {
    public static let none = "No fixes yet"

    private static func parts(typos: Int, sentences: Int) -> (typos: String, sentences: String) {
        (typos == 1 ? "1 typo" : "\(typos) typos", sentences == 1 ? "1 sentence" : "\(sentences) sentences")
    }

    /// "4 typos · 2 sentences"
    public static func text(typos: Int, sentences: Int) -> String {
        if typos == 0 && sentences == 0 { return none }
        let parts = parts(typos: typos, sentences: sentences)
        return "\(parts.typos) · \(parts.sentences)"
    }

    /// The same figure as a phrase for VoiceOver: "1 typo and 1 sentence fixed this session".
    public static func spokenText(typos: Int, sentences: Int) -> String {
        if typos == 0 && sentences == 0 { return "\(none) this session" }
        let parts = parts(typos: typos, sentences: sentences)
        return "\(parts.typos) and \(parts.sentences) fixed this session"
    }
}

/// The headline of the app's own window. It must never say "active" while WriteRight is switched off:
/// that is the moment a user checks whether paused really means off.
public struct AppStatusHeadline: Equatable, Sendable {
    public enum Tone: Equatable, Sendable {
        case active
        case paused
        case needsPermission
        /// Switched on and allowed, but macOS is hiding the typing (see `HiddenTypingNotice`).
        case typingHidden
        /// Switched on and allowed, but the language model is not running, and will not be until
        /// somebody does something about it.
        case modelMissing
        /// The same while the model is being downloaded or prepared.
        case modelOnItsWay
    }

    public let tone: Tone
    public let title: String
    public let detail: String

    public static func make(
        accessibilityGranted: Bool,
        isEnabled: Bool,
        hiddenTyping: HiddenTypingNotice? = nil,
        model: LlamaServerState = .ready(modelName: ""),
        fixesTypos: Bool = true
    ) -> AppStatusHeadline {
        if !accessibilityGranted {
            return AppStatusHeadline(
                tone: .needsPermission,
                title: "Needs Permission",
                detail: "WriteRight cannot read or correct what you type until you allow it in System Settings."
            )
        }
        if !isEnabled {
            return AppStatusHeadline(
                tone: .paused,
                title: "Paused",
                detail: "WriteRight is switched off: it reads nothing and changes nothing."
            )
        }
        // "Active" would be untrue while no key reaches WriteRight.
        if let hiddenTyping {
            return AppStatusHeadline(tone: .typingHidden, title: hiddenTyping.title, detail: hiddenTyping.detail)
        }
        // Without the model no sentence is checked, so "Active" would promise too much. The typo
        // fixer works without it. A start is over in a moment (one that is not turns into
        // `.preparing`), and does not change the headline.
        let withoutModel = fixesTypos
            ? "Obvious typos are still fixed. Sentences are not checked until it runs."
            : "Nothing is corrected until it runs."
        switch model {
        case .stopped, .failed:
            return AppStatusHeadline(tone: .modelMissing, title: "Language Model Not Running", detail: withoutModel)
        case .noModel:
            return AppStatusHeadline(
                tone: .modelMissing, title: "No Language Model Yet",
                detail: fixesTypos
                    ? "Obvious typos are still fixed. Sentences are not checked until it is downloaded."
                    : "Nothing is corrected until it is downloaded."
            )
        case .downloading, .preparing:
            return AppStatusHeadline(tone: .modelOnItsWay, title: "Language Model Not Ready Yet", detail: withoutModel)
        case .ready, .starting:
            break
        }
        return AppStatusHeadline(
            tone: .active,
            title: "Active",
            detail: "WriteRight is checking what you type. Everything stays on this Mac."
        )
    }
}

/// A word of the personal dictionary that WriteRight put there by itself, because a change it made
/// to that word was rejected. Stored next to the dictionary so that the Dictionary tab can tell
/// these words from the ones added by hand.
public struct LearnedWord: Equatable, Sendable {
    public enum Source: String, Sendable {
        /// The word was put back after an instant fix: with Delete, or by typing it again.
        case putBack
        /// Suggestions that changed nothing but this word were dismissed.
        case dismissed

        /// The line under the word in the Dictionary tab.
        public var explanation: String {
            switch self {
            case .putBack: return "Learned when you undid a correction"
            case .dismissed: return "Learned when you dismissed its suggestion"
            }
        }
    }

    public let learnedAt: Date
    public let source: Source

    public init(learnedAt: Date, source: Source) {
        self.learnedAt = learnedAt
        self.source = source
    }
}

/// The texts of the "Learned" list in the Dictionary tab.
public enum LearnedWordsList {
    public static let nothingYet = "Nothing learned yet."

    /// One line that says how to teach WriteRight a word. Shown under the list, also while it is empty.
    public static let howToTeach =
        "Press Delete right after WriteRight changes a word, then keep typing: it will not change that word "
        + "again. Repairing a word by hand is not noticed. Remove a word here to have it corrected again."

    /// The line under a learned word: how it was learned, and the day.
    public static func note(for word: LearnedWord, locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        var style = Date.FormatStyle(date: .abbreviated, time: .omitted)
        style.locale = locale
        style.timeZone = timeZone
        return "\(word.source.explanation) · \(word.learnedAt.formatted(style))"
    }
}

public final class AppSettings: ObservableObject {
    public static let appAttribution = "Designed and built by Yaniv Erel"

    public static let productionBundleIdentifier = "com.yaniverel.writeright"

    /// Where the source code is published.
    public static let sourcePage = "github.com/YanivErel-code/writeright"

    /// Where new versions are published, for a copy that cannot update itself.
    public static let downloadPage = sourcePage + "/releases"

    /// The folder in Application Support. A copy packaged under a sub-identifier of the real one
    /// (`com.yaniverel.writeright.<name>`, as the update test does) gets a folder of its own, so it
    /// can never touch the models or the server record of the installed app.
    public static func appSupportFolderName(bundleIdentifier: String?) -> String {
        let prefix = productionBundleIdentifier + "."
        guard let bundleIdentifier, bundleIdentifier.hasPrefix(prefix) else { return "WriteRight" }
        let suffix = bundleIdentifier.dropFirst(prefix.count)
            .filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "." }
        return suffix.isEmpty ? "WriteRight" : "WriteRight-\(suffix)"
    }

    private static var appSupportDirectory: String {
        let folder = appSupportFolderName(bundleIdentifier: Bundle.main.bundleIdentifier)
        return (NSHomeDirectory() as NSString).appendingPathComponent("Library/Application Support/\(folder)")
    }

    public static var appSupportModelsDirectory: String {
        (appSupportDirectory as NSString).appendingPathComponent("models")
    }

    /// Per-user runtime state (the PID of the app's own model server).
    public static var appSupportRunDirectory: String {
        (appSupportDirectory as NSString).appendingPathComponent("run")
    }

    public static let defaultServerPort = 18495

    public static let defaultPersonalDictionary: Set<String> = [
        "writeright", "antigravity", "agy", "codex", "claude",
        "ollama", "gemma", "qwen", "mlx", "gguf", "llamacpp", "magsafe"
    ]

    private enum Keys {
        static let isEnabled = "wr.isEnabled"
        static let liveTypoAutoCorrect = "wr.liveTypoAutoCorrect"
        static let fixesGrammarAsYouType = "wr.fixesGrammarAsYouType"
        static let floatingGrammarPill = "wr.floatingGrammarPill"
        static let smartTerminalCommandGuard = "wr.smartTerminalCommandGuard"
        static let localServerPort = "wr.localServerPort"
        static let ignoredApps = "wr.ignoredApps"
        static let ignoredAppsSeedVersion = "wr.ignoredAppsSeedVersion"
        static let autoCorrectInCodeEditors = "wr.autoCorrectInCodeEditors"
        static let personalDictionary = "wr.personalDictionary"
        static let learnedWords = "wr.learnedWords"
        static let pendingRejections = "wr.pendingRejections"
        /// Which model, and whose: up to 1.3.9 that could be chosen.
        static let noLongerChosen = ["wr.engineMode", "wr.modelPath", "wr.modelPathVersion"]
    }

    private let defaults: UserDefaults

    @Published public var isEnabled: Bool {
        didSet { defaults.set(isEnabled, forKey: Keys.isEnabled) }
    }

    @Published public var liveTypoAutoCorrect: Bool {
        didSet { defaults.set(liveTypoAutoCorrect, forKey: Keys.liveTypoAutoCorrect) }
    }

    /// What is sure of a suggestion goes in without being asked (`SentenceByItself`).
    @Published public var fixesGrammarAsYouType: Bool {
        didSet { defaults.set(fixesGrammarAsYouType, forKey: Keys.fixesGrammarAsYouType) }
    }

    @Published public var floatingGrammarPill: Bool {
        didSet { defaults.set(floatingGrammarPill, forKey: Keys.floatingGrammarPill) }
    }

    @Published public var smartTerminalCommandGuard: Bool {
        didSet { defaults.set(smartTerminalCommandGuard, forKey: Keys.smartTerminalCommandGuard) }
    }

    @Published public var localServerPort: Int {
        didSet { defaults.set(localServerPort, forKey: Keys.localServerPort) }
    }

    @Published public var ignoredApps: Set<String> {
        didSet { defaults.set(Array(ignoredApps).sorted(), forKey: Keys.ignoredApps) }
    }

    /// Off by default: in a code editor, "fixing" `let i = 0` or a keyword at the start of a line
    /// breaks the code. Grammar suggestions are still offered there and applied only on request.
    @Published public var autoCorrectInCodeEditors: Bool {
        didSet { defaults.set(autoCorrectInCodeEditors, forKey: Keys.autoCorrectInCodeEditors) }
    }

    /// Apps WriteRight starts out paused in: password managers, and remote-desktop and
    /// virtual-machine clients, where keys go to another computer and the text on screen (login
    /// prompts included) cannot be seen through Accessibility. Each can be switched back on from
    /// the menu while that app is in front.
    public static let defaultPausedApps: Set<String> = [
        // Password managers
        "com.1password.1password", "com.agilebits.onepassword7", "com.bitwarden.desktop",
        "com.lastpass.LastPass", "com.dashlane.dashlanephonefinal", "org.keepassxc.keepassxc",
        "com.apple.keychainaccess", "com.apple.Passwords", "in.sinew.Enpass-Desktop",
        "me.proton.pass.electron", "com.markmcguill.strongbox.mac", "com.nordpass.macos.NordPass",
        // Remote desktop
        "com.apple.ScreenSharing", "com.apple.RemoteDesktop", "com.microsoft.rdc.macos",
        "com.citrix.receiver.icaviewer.mac", "com.teamviewer.TeamViewer", "com.philandro.anydesk",
        "com.p5sys.jump.mac.viewer", "com.lemonmojo.RoyalTSX.App", "com.realvnc.vncviewer",
        "com.moonlight-stream.Moonlight", "tv.parsec.www", "com.nomachine.nxplayer",
        // Virtual machines
        "com.parallels.desktop.console", "com.parallels.vm", "com.vmware.fusion",
        "com.utmapp.UTM", "org.virtualbox.app.VirtualBoxVM",
        // Forwards key codes to a simulated device, like a virtual machine
        "com.apple.iphonesimulator"
    ]

    public static let codeEditorBundleIDs: Set<String> = [
        "com.microsoft.VSCode", "com.microsoft.VSCodeInsiders", "com.vscodium",
        "com.todesktop.230313mzl4w4u92", "com.exafunction.windsurf", "dev.zed.Zed", "dev.zed.Zed-Preview",
        "com.apple.dt.Xcode", "com.google.android.studio", "com.sublimetext.4", "com.sublimetext.3",
        "com.panic.Nova", "com.barebones.bbedit", "com.macromates.TextMate", "org.gnu.Emacs",
        "org.vim.MacVim", "com.neovide.neovide", "com.coteditor.CotEditor"
    ]

    public static func isCodeEditor(_ bundleId: String?) -> Bool {
        guard let bundleId, !bundleId.isEmpty else { return false }
        return codeEditorBundleIDs.contains(bundleId) || bundleId.hasPrefix("com.jetbrains.")
    }

    /// Every word in its `PersonalWords.dictionaryForm`.
    @Published public var personalDictionary: Set<String> {
        didSet {
            defaults.set(Array(personalDictionary).sorted(), forKey: Keys.personalDictionary)
            // A word that left the dictionary is no longer a learned one, whichever way it left.
            if learnedWords.keys.contains(where: { !personalDictionary.contains($0) }) {
                learnedWords = learnedWords.filter { personalDictionary.contains($0.key) }
            }
        }
    }

    /// The words of the personal dictionary that WriteRight learned by itself, with the moment and the
    /// way it learned each (see `learnWord`). Every one of them is in `personalDictionary` too:
    /// that is what keeps a learned word from being changed, on every path.
    @Published public private(set) var learnedWords: [String: LearnedWord] {
        didSet { defaults.set(Self.storedForm(of: learnedWords), forKey: Keys.learnedWords) }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.isEnabled = defaults.object(forKey: Keys.isEnabled) as? Bool ?? true
        self.liveTypoAutoCorrect = defaults.object(forKey: Keys.liveTypoAutoCorrect) as? Bool ?? true
        self.fixesGrammarAsYouType = defaults.object(forKey: Keys.fixesGrammarAsYouType) as? Bool ?? SentenceByItself.isOnAtFirst
        self.floatingGrammarPill = defaults.object(forKey: Keys.floatingGrammarPill) as? Bool ?? true
        self.smartTerminalCommandGuard = defaults.object(forKey: Keys.smartTerminalCommandGuard) as? Bool ?? true
        self.localServerPort = defaults.object(forKey: Keys.localServerPort) as? Int ?? Self.defaultServerPort

        // There is one model now, whatever was chosen before
        for key in Keys.noLongerChosen { defaults.removeObject(forKey: key) }

        var ignored = Set(defaults.stringArray(forKey: Keys.ignoredApps) ?? [])
        if defaults.integer(forKey: Keys.ignoredAppsSeedVersion) < 1 {
            // First run (or first run of a version that has the list): start paused in sensitive apps
            ignored.formUnion(Self.defaultPausedApps)
            defaults.set(Array(ignored).sorted(), forKey: Keys.ignoredApps)
            defaults.set(1, forKey: Keys.ignoredAppsSeedVersion)
        }
        self.ignoredApps = ignored
        self.autoCorrectInCodeEditors = defaults.object(forKey: Keys.autoCorrectInCodeEditors) as? Bool ?? false

        let dictionary: Set<String>
        if let storedDict = defaults.stringArray(forKey: Keys.personalDictionary) {
            dictionary = Set(storedDict.map(PersonalWords.dictionaryForm))
        } else {
            dictionary = Self.defaultPersonalDictionary
        }
        self.personalDictionary = dictionary
        // A marker without its word (the dictionary was edited by an older version) means nothing.
        self.learnedWords = Self.learnedWords(fromStored: defaults.object(forKey: Keys.learnedWords))
            .filter { dictionary.contains($0.key) }
    }

    public func isAppIgnored(_ bundleId: String?) -> Bool {
        guard let bundleId, !bundleId.isEmpty else { return false }
        return ignoredApps.contains(bundleId)
    }

    public func toggleIgnoredApp(_ bundleId: String) {
        if ignoredApps.contains(bundleId) {
            ignoredApps.remove(bundleId)
        } else {
            ignoredApps.insert(bundleId)
        }
    }

    public func addPersonalWord(_ word: String) {
        let cleaned = PersonalWords.dictionaryForm(of: word)
        guard !cleaned.isEmpty else { return }
        personalDictionary.insert(cleaned)
    }

    /// Removes a word from the dictionary. A learned word is un-learned by this: WriteRight
    /// corrects it again.
    public func removePersonalWord(_ word: String) {
        personalDictionary.remove(PersonalWords.dictionaryForm(of: word))
    }

    /// Adds a word WriteRight learned by itself and notes when and how.
    /// - Returns: false when there was nothing to learn: the word is empty or already in the dictionary.
    @discardableResult
    public func learnWord(_ word: String, source: LearnedWord.Source, at date: Date = Date()) -> Bool {
        let cleaned = PersonalWords.dictionaryForm(of: word)
        guard !cleaned.isEmpty, !personalDictionary.contains(cleaned) else { return false }
        personalDictionary.insert(cleaned)
        learnedWords[cleaned] = LearnedWord(learnedAt: date, source: source)
        return true
    }

    /// Takes back a word WriteRight learned by itself. A word that was added by hand stays.
    /// - Returns: true when the word was a learned one and is gone now.
    @discardableResult
    public func unlearnWord(_ word: String) -> Bool {
        let cleaned = PersonalWords.dictionaryForm(of: word)
        guard learnedWords[cleaned] != nil else { return false }
        personalDictionary.remove(cleaned)
        return true
    }

    /// The words whose correction was rejected, but not yet clearly or often enough to learn them
    /// (`RejectionMemory.pending`): the word, how much was counted and since when. They are kept
    /// here so that the next rejection still counts after WriteRight was quit. `WordLearner` reads
    /// them once at the start and writes them when they change; nothing shows them.
    public var pendingRejections: [String: RejectionMemory.Pending] {
        get {
            guard let stored = defaults.object(forKey: Keys.pendingRejections) as? [String: Any] else { return [:] }
            var pending: [String: RejectionMemory.Pending] = [:]
            for (word, value) in stored {
                guard let entry = value as? [String: Any],
                      let points = entry["points"] as? Int, points > 0,
                      let since = entry["since"] as? Date
                else { continue }
                pending[PersonalWords.dictionaryForm(of: word)] = RejectionMemory.Pending(
                    points: points, weakPoints: entry["weak"] as? Int ?? 0, since: since
                )
            }
            return pending
        }
        set {
            guard !newValue.isEmpty else {
                defaults.removeObject(forKey: Keys.pendingRejections)
                return
            }
            defaults.set(
                newValue.mapValues { ["points": $0.points, "weak": $0.weakPoints, "since": $0.since] as [String: Any] },
                forKey: Keys.pendingRejections
            )
        }
    }

    /// The learned words as they are kept in the settings: the word, then "at" and "how".
    private static func storedForm(of words: [String: LearnedWord]) -> [String: [String: Any]] {
        words.mapValues { ["at": $0.learnedAt, "how": $0.source.rawValue] }
    }

    private static func learnedWords(fromStored stored: Any?) -> [String: LearnedWord] {
        guard let stored = stored as? [String: Any] else { return [:] }
        var words: [String: LearnedWord] = [:]
        for (word, value) in stored {
            guard let entry = value as? [String: Any], let date = entry["at"] as? Date else { continue }
            let source = (entry["how"] as? String).flatMap(LearnedWord.Source.init(rawValue:)) ?? .putBack
            words[PersonalWords.dictionaryForm(of: word)] = LearnedWord(learnedAt: date, source: source)
        }
        return words
    }
}
