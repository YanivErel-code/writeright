import Foundation
import Combine

public enum GrammarEngineMode: String, CaseIterable, Identifiable, Sendable {
    case localGGUF = "localGGUF"
    case appleIntelligence = "appleIntelligence"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .localGGUF:
            return "WriteRight model"
        case .appleIntelligence:
            return "Apple Intelligence (built in, 0 MB)"
        }
    }
}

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

    /// What to tell someone who asks for a check while the engine cannot answer. "Still starting" is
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
        case .failed(let reason):
            return reason
        }
    }
}

/// Where the chosen model runs, for the row in Settings. A model that is not running runs nowhere,
/// and the row says so.
public enum ModelLocation {
    public static let appleIntelligence = "On this Mac, by Apple Intelligence"
    public static let notRunning = "Not running"

    public static func text(state: LlamaServerState, usesAppleIntelligence: Bool, port: Int) -> String {
        switch state {
        case .ready:
            return usesAppleIntelligence ? appleIntelligence : local(port: port)
        case .starting, .preparing:
            // The address it is being started on.
            return usesAppleIntelligence ? notRunning : local(port: port)
        case .stopped, .downloading, .failed:
            return notRunning
        }
    }

    private static func local(port: Int) -> String {
        "127.0.0.1:\(port) (this app only)"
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

    /// Looks for a bundled fine-tuned WriteRight GGUF inside `WriteRight.app/Contents/Resources/`.
    public static func bundledModelPath() -> String? { bundledModelPath(in: Bundle.main.resourceURL?.path) }

    static func bundledModelPath(in resources: String?) -> String? {
        guard let resources, let entries = try? FileManager.default.contentsOfDirectory(atPath: resources) else { return nil }
        let preferred = entries
            .filter { $0.hasSuffix(".gguf") && !($0.hasPrefix("mmproj-") || $0.hasPrefix("mtp-") || $0.contains("-lora")) }
            .sorted { lhs, rhs in
                let lPref = lhs.localizedCaseInsensitiveContains("writeright") ? 0 : 1
                let rPref = rhs.localizedCaseInsensitiveContains("writeright") ? 0 : 1
                return lPref < rPref
            }
        guard let first = preferred.first else { return nil }
        return (resources as NSString).appendingPathComponent(first)
    }

    /// The best model on this Mac: the one inside the app, else the first of the models folder in the
    /// order of `availableModels`. Without any, the place where a download would put one.
    public static var defaultModelPath: String {
        defaultModelPath(resources: Bundle.main.resourceURL?.path, models: appSupportModelsDirectory)
    }

    static func defaultModelPath(resources: String?, models: String) -> String {
        bundledModelPath(in: resources)
            ?? availableModels(inFolders: modelFolders(resources: resources, models: models)).first { FileManager.default.fileExists(atPath: $0) }
            ?? (models as NSString).appendingPathComponent(LargerModelPlan.current.liteModel.filename)
    }

    /// The model a start begins with: the one the settings name, as long as its file is in one of the
    /// two places a model is taken from, and else the best one there. The second is the way of a full copy
    /// that was updated to a version with another model inside: the old file went with the old app.
    ///
    /// `version`: how old these settings are (`modelPathVersion`). Once, with the first start of a newer version, a full copy goes
    /// on with the model inside the app although the settings name one in the models folder (`isReplaced(stored:version:inside:models:)`).
    static func modelPath(stored: String?, version: Int = modelPathVersion, resources: String?, models: String) -> String {
        if let stored, stored.hasPrefix(models), let inside = bundledModelPath(in: resources),
           isReplaced(stored: stored, version: version, inside: inside, models: models) {
            return inside
        }
        if let stored, stored.hasPrefix(models) || (resources.map { stored.hasPrefix($0) } ?? false),
           FileManager.default.fileExists(atPath: stored),
           availableModels(inFolders: modelFolders(resources: resources, models: models)).contains(stored)
        {
            return stored
        }
        return defaultModelPath(resources: resources, models: models)
    }

    /// 1 since 1.3.7, 2 since 1.3.8. Written beside the path, so that whoever takes one of these models again from the list keeps it.
    /// A copy without a model inside (Lite) writes the one before: it had nothing to replace, and the full copy that comes after it does.
    static let modelPathVersion = 2

    /// Whether the model inside the app has taken the place of `stored`, one in the models folder that older settings name:
    /// - the 270M. Up to 1.3.6 a copy of it in the folder was passed over in a full copy, which had the same file inside.
    /// - the 0.6B of 1.3.7. Whoever loaded it wanted the small model, and the one inside is the same one, made smaller.
    /// - the 1.7B, unless a 0.6B is there as well. It was what a Lite copy of 1.3.7 loaded, and the only model it was offered: nobody
    ///   chose its size. With both in the folder somebody has compared, and keeps it.
    private static func isReplaced(stored: String, version: Int, inside: String, models: String) -> Bool {
        if version < 1, MeasuredModel.small.isNamed(in: stored) { return true }
        guard version < 2, MeasuredModel.compactReader.isNamed(in: inside) else { return false }
        if MeasuredModel.reader.isNamed(in: stored) { return true }
        return MeasuredModel.largeReader.isNamed(in: stored) && !availableModels(inFolders: [models]).contains {
            MeasuredModel.reader.isNamed(in: $0) || MeasuredModel.compactReader.isNamed(in: $0)
        }
    }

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
        static let engineMode = "wr.engineMode"
        static let localServerPort = "wr.localServerPort"
        static let modelPath = "wr.modelPath"
        /// See `AppSettings.modelPathVersion`.
        static let modelPathVersion = "wr.modelPathVersion"
        static let ignoredApps = "wr.ignoredApps"
        static let ignoredAppsSeedVersion = "wr.ignoredAppsSeedVersion"
        static let autoCorrectInCodeEditors = "wr.autoCorrectInCodeEditors"
        static let personalDictionary = "wr.personalDictionary"
        static let learnedWords = "wr.learnedWords"
        static let pendingRejections = "wr.pendingRejections"
    }

    private let defaults: UserDefaults
    /// False for a Lite copy.
    private let hasAModelInside: Bool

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

    @Published public var engineMode: GrammarEngineMode {
        didSet { defaults.set(engineMode.rawValue, forKey: Keys.engineMode) }
    }

    @Published public var localServerPort: Int {
        didSet { defaults.set(localServerPort, forKey: Keys.localServerPort) }
    }

    @Published public var modelPath: String {
        didSet {
            defaults.set(modelPath, forKey: Keys.modelPath)
            let version = hasAModelInside ? Self.modelPathVersion : Self.modelPathVersion - 1
            defaults.set(max(version, defaults.integer(forKey: Keys.modelPathVersion)), forKey: Keys.modelPathVersion)
        }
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

    public convenience init(defaults: UserDefaults = .standard) {
        self.init(defaults: defaults, resources: Bundle.main.resourceURL?.path, models: Self.appSupportModelsDirectory)
    }

    /// `resources` and `models`: the two places a model is taken from.
    init(defaults: UserDefaults, resources: String?, models: String) {
        self.defaults = defaults
        hasAModelInside = Self.bundledModelPath(in: resources) != nil
        self.isEnabled = defaults.object(forKey: Keys.isEnabled) as? Bool ?? true
        self.liveTypoAutoCorrect = defaults.object(forKey: Keys.liveTypoAutoCorrect) as? Bool ?? true
        self.fixesGrammarAsYouType = defaults.object(forKey: Keys.fixesGrammarAsYouType) as? Bool ?? SentenceByItself.isOnAtFirst
        self.floatingGrammarPill = defaults.object(forKey: Keys.floatingGrammarPill) as? Bool ?? true
        self.smartTerminalCommandGuard = defaults.object(forKey: Keys.smartTerminalCommandGuard) as? Bool ?? true
        let rawMode = defaults.string(forKey: Keys.engineMode) ?? GrammarEngineMode.localGGUF.rawValue
        self.engineMode = GrammarEngineMode(rawValue: rawMode) ?? .localGGUF
        self.localServerPort = defaults.object(forKey: Keys.localServerPort) as? Int ?? Self.defaultServerPort

        self.modelPath = Self.modelPath(
            stored: defaults.string(forKey: Keys.modelPath), version: defaults.integer(forKey: Keys.modelPathVersion),
            resources: resources, models: models
        )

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

    public static func availableModels(in directory: String? = nil) -> [String] {
        availableModels(inFolders: directory.map { [$0] } ?? modelFolders(resources: Bundle.main.resourceURL?.path, models: appSupportModelsDirectory))
    }

    /// Where models are looked for. The app's own folder comes first: what is inside the app was checked with it.
    static func modelFolders(resources: String?, models: String) -> [String] { [resources, models].compactMap { $0 } }

    /// A file name that is in two folders counts for the first one.
    static func availableModels(inFolders dirs: [String], plan: LargerModelPlan = .current) -> [String] {
        let fm = FileManager.default
        var seenFilenames: Set<String> = []
        var found: [String] = []
        for dir in dirs {
            guard let entries = try? fm.contentsOfDirectory(atPath: dir) else { continue }
            for name in entries.sorted() {
                guard name.hasSuffix(".gguf"),
                      !name.hasPrefix("mmproj-"),
                      !name.hasPrefix("mtp-"),
                      !name.contains("-lora"),
                      !seenFilenames.contains(name)
                else { continue }
                seenFilenames.insert(name)
                found.append((dir as NSString).appendingPathComponent(name))
            }
        }

        // The models trained for WriteRight first, then Google's Gemma 3 1B (which Lite copies up to
        // 1.3.5 downloaded), then others
        let ours = plan.order
        found.sort { a, b in
            func rank(_ p: String) -> Int {
                let low = p.lowercased()
                if let place = ours.firstIndex(where: { $0.isNamed(in: p) }) { return place }
                if low.contains("gemma-3-1b") { return ours.count }
                if low.contains("gemma-4-e4b") { return ours.count + 1 }
                return ours.count + 2
            }
            let ra = rank(a), rb = rank(b)
            return ra != rb ? ra < rb : a < b
        }

        return found
    }

    public static func displayName(forModelPath path: String) -> String {
        let file = (path as NSString).lastPathComponent
        let low = file.lowercased()
        if let model = MeasuredModel.named(in: path), model.isReader {
            return ModelDownloader.readerNameInTheList(model)
        }
        if MeasuredModel.small.isNamed(in: path) {
            let quant = low.contains("q8_0") ? "278 MB" : "241 MB"
            return "WriteRight Gemma 3 270M GEC (\(quant))"
        }
        if MeasuredModel.larger.isNamed(in: path) {
            return ModelDownloader.largerModel.displayName
        }
        if low.contains("gemma-3-1b") {
            return "Gemma 3 1B (769 MB)"
        }
        if low.contains("gemma-4-e4b") {
            return "Gemma 4 E4B (4.6 GB)"
        }
        if low.contains("gemma-4-26b") {
            return "Gemma 4 26B (13 GB)"
        }
        return file.replacingOccurrences(of: ".gguf", with: "")
    }
}
