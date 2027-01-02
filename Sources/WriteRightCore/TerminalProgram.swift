import Foundation

/// How close the keys of a correction may follow each other, and how far Return keeps away from them.
///
/// Measured through pseudo-terminals, 150 to 300 corrections of a word for each program, distance and load of the Mac. With no distance at
/// all between the keys
///
/// - the line editors of zsh, bash and fish, vim, nvim and nano, and the three chats below in their newest version took every key for
///   itself: nothing was lost in 300 words each on a quiet Mac, in 150 on one with more work than processors, in 270 or more corrections
///   with 16 to 75 Backspaces, and with tmux in between (zsh and two of the chats);
/// - the text field of a common toolkit for terminal programs (five versions of it), and a program that takes what it reads at once for one
///   key, got every word wrong. They need 2 to 8 ms at their end of the line, more when they draw much, and a terminal hands a key on up to
///   about 13 ms late. So a program nobody has measured gets 20 ms, as every program did before.
public enum KeyPace: Equatable, Sendable {
    /// An app with a text field.
    case app
    /// The same in an app that was made for the iPad: it puts one key after the other into its text, and Return waits for the last of them
    /// (`LettersOnTheirWay`).
    case appForIPad
    /// A program in a terminal that was measured: the keys go together, and Return so long after the last of them.
    case together(beforeReturn: TimeInterval)
    /// Any other program in a terminal: one key after the other.
    /// - `inPieces`: the terminal hands on all of the text of a key press, so that one can type several letters.
    case oneByOne(inPieces: Bool)

    /// Between two key presses, WriteRight's own and those of the person that waited behind them.
    public var betweenKeys: TimeInterval {
        switch self {
        case .app, .appForIPad, .together: return 0
        case .oneByOne: return CorrectionKeys.terminalPace
        }
    }
}

/// The program that reads the keys typed in a terminal, and how fast it takes them.
///
/// Nobody says which tab of a terminal is in front. But macOS keeps for every terminal line (`/dev/ttys004`) when it was last read from, as
/// `w` shows it, and a program reads its line when a key arrives there. So the lines that were read since the last word are the one that is
/// typed in, and with tmux the one of the pane as well. Every one of them must belong to a program that was measured, or the keys go one by
/// one: a line that is remote, a program without a name here, and a line nobody reads from as long as it is not finished.
///
/// A name alone does not say how the keys are read: the chats were built with that toolkit once, and a shell also runs scripts that read keys
/// by themselves. So a chat counts from the first version that was measured, when the path of its file tells which one it is, and a shell
/// when it was started to be typed in.
///
/// It is asked for the time each line was read, and for the name, the path and the arguments of the program in front on it. Nothing that
/// stands in a terminal is read.
public struct TerminalProgram {
    /// What is in front on a line.
    struct Job: Equatable {
        /// Of the program that was started; for one that runs in Node, "node" and the name of its script.
        let name: String?
        /// Of a chat, from the path of its file. Nil when that does not tell.
        var version: [Int]?
        /// Nothing else runs with it. A shell that waits for a program of its own script does not read the line, that program does.
        let isAlone: Bool
        /// A shell without a script and without a command to run: what is typed is read by its own line editor.
        var isTypedIn = false
    }

    private enum Kind {
        /// - `from`: the first version that was measured. Nil when every version that has this name takes the keys.
        case chat(from: [Int]?, beforeReturn: TimeInterval)
        case editor, shell
        /// Hands the keys on to a program on another line.
        case handsOn
    }

    private static let measured: [String: Kind] = [
        "zsh": .shell, "bash": .shell, "fish": .shell,
        "vim": .editor, "nvim": .editor, "nano": .editor,
        "tmux": .handsOn,
        // 2.1.86 and four versions before it lost nearly every word, in Node and as one file; 2.1.101 and four after it none.
        "claude": .chat(from: [2, 1, 101], beforeReturn: CorrectionKeys.pauseBeforeReturn),
        // The same from npm. The file has this name from 2.1.119 on.
        "claude.exe": .chat(from: nil, beforeReturn: CorrectionKeys.pauseBeforeReturn),
        // (The first ones ran in Node and were built with that toolkit.)
        "codex": .chat(from: [0, 143, 0], beforeReturn: CorrectionKeys.pauseBehindTogether),
        // Always in Node. 0.1.6, 0.10.0, 0.24.0, 0.37.1 and 0.74.1 took every key, 230 words or more each. (On a busy Mac 3 of 641 messages
        // went wrong with Return 60 ms behind them, none of 623 after 240.)
        "node gemini": .chat(from: nil, beforeReturn: CorrectionKeys.pauseBehindTogether)
    ]

    /// The terminals that were seen to hand on a key press with several letters as it is. Another one may look at the key, and type an "a".
    private static let takePieces: Set<String> = ["com.apple.Terminal"]

    private let whenRead: () -> [dev_t: Int]
    private let job: (dev_t) -> Job?
    private var takesPieces = false
    private var before: [dev_t: Int]?
    private var readSince: [dev_t] = []
    private var found: KeyPace?

    public init() {
        self.init(whenRead: Self.whenRead, job: Self.job)
    }

    init(whenRead: @escaping () -> [dev_t: Int], job: @escaping (dev_t) -> Job?) {
        self.whenRead = whenRead
        self.job = job
    }

    /// To be called with every key in a terminal that may be followed by a correction, before it goes on.
    public mutating func look(in terminal: String) {
        takesPieces = Self.takePieces.contains(terminal)
        let now = whenRead()
        // The first time nobody knows what is new
        readSince = before.map { before in now.filter { before[$0.key] != $0.value }.map(\.key) } ?? []
        before = now
        found = nil
    }

    /// After a click, a switch to another app or a shortcut: another line may be in front now, and the last key was read on the one before.
    public mutating func forget() {
        before = nil
        readSince = []
        found = nil
    }

    /// For the program that has read the keys up to the last look.
    public mutating func pace() -> KeyPace {
        if let found { return found }
        let pause = Self.pauseBeforeReturn(for: readSince.compactMap(job))
        let pace = pause.map { KeyPace.together(beforeReturn: $0) } ?? .oneByOne(inPieces: takesPieces)
        found = pace
        return pace
    }

    /// Nil when one of the programs was not measured, or none is there.
    static func pauseBeforeReturn(for jobs: [Job]) -> TimeInterval? {
        var beforeReturn: TimeInterval = 0
        for job in jobs {
            switch job.name.flatMap({ measured[$0] }) {
            case .chat(let first, let pause):
                if let first {
                    guard let version = job.version, !version.lexicographicallyPrecedes(first) else { return nil }
                }
                beforeReturn = max(beforeReturn, pause)
            case .editor: beforeReturn = max(beforeReturn, CorrectionKeys.pauseBeforeReturn)
            case .shell where job.isAlone && job.isTypedIn: beforeReturn = max(beforeReturn, CorrectionKeys.pauseBeforeReturn)
            case .handsOn: break
            case .shell, nil: return nil
            }
        }
        return beforeReturn > 0 ? beforeReturn : nil
    }

    // MARK: What macOS says

    /// Every terminal line, with the nanosecond it was last read.
    static func whenRead() -> [dev_t: Int] {
        guard let folder = opendir("/dev") else { return [:] }
        defer { closedir(folder) }
        var times: [dev_t: Int] = [:]
        while let entry = readdir(folder) {
            let name = withUnsafePointer(to: &entry.pointee.d_name) { $0.withMemoryRebound(to: CChar.self, capacity: 1024) { String(cString: $0) } }
            var about = stat()
            // ("ttys0" to "ttysf" are lines of an older kind that nothing uses)
            guard name.hasPrefix("ttys"), name.utf8.count > 5, stat("/dev/" + name, &about) == 0 else { continue }
            times[about.st_rdev] = about.st_atimespec.tv_sec * 1_000_000_000 + about.st_atimespec.tv_nsec
        }
        return times
    }

    /// Nil for a line without any program: a tab that was closed.
    static func job(on line: dev_t) -> Job? {
        var request = [CTL_KERN, KERN_PROC, KERN_PROC_TTY, line], size = 0
        guard sysctl(&request, 4, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        // (one may have been started since)
        var table = [kinfo_proc](repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.stride + 8)
        size = table.count * MemoryLayout<kinfo_proc>.stride
        guard sysctl(&request, 4, &table, &size, nil, 0) == 0 else { return Job(name: nil, isAlone: false) }
        let programs = table.prefix(size / MemoryLayout<kinfo_proc>.stride)
        guard let inFront = programs.first?.kp_eproc.e_tpgid else { return nil }
        guard let first = programs.first(where: { $0.kp_proc.p_pid == inFront }) else { return Job(name: nil, isAlone: false) }
        let name = withUnsafeBytes(of: first.kp_proc.p_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        let isAlone = programs.filter { $0.kp_eproc.e_pgid == inFront }.count == 1
        if name == "node" {
            return Job(name: arguments(ofProcess: inFront).flatMap(script).map { "node " + $0 }, isAlone: isAlone)
        }
        if let chat = path(ofProcess: inFront).flatMap(chat(atPath:)) {
            return Job(name: chat.name, version: chat.version, isAlone: isAlone)
        }
        guard case .shell = measured[name] else { return Job(name: name, isAlone: isAlone) }
        return Job(name: name, isAlone: isAlone, isTypedIn: arguments(ofProcess: inFront).map { isTypedIn(name, startedWith: $0) } ?? false)
    }

    private static func path(ofProcess id: pid_t) -> String? {
        var bytes = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = Int(proc_pidpath(id, &bytes, UInt32(bytes.count)))
        return length > 0 ? String(decoding: bytes.prefix(length), as: UTF8.self) : nil
    }

    /// The ways a chat is installed that show its version in the path: by Homebrew, and by its own installer.
    static func chat(atPath path: String) -> (name: String, version: [Int])? {
        let parts = path.split(separator: "/").map(String.init)
        func isIn(_ folders: String..., then rest: Int) -> Bool {
            parts.count >= folders.count + rest && Array(parts.dropLast(rest).suffix(folders.count)) == folders
        }
        func claude(_ text: Substring) -> (String, [Int])? { version(text).map { ("claude", $0) } }
        func codex(_ text: Substring) -> (String, [Int])? { version(text).map { ("codex", $0) } }

        if isIn("Caskroom", "claude-code", then: 2) || isIn("Caskroom", "claude-code@latest", then: 2), parts.last == "claude" {
            return claude(parts[parts.count - 2][...])
        }
        if isIn("claude", "versions", then: 1) { return claude(parts[parts.count - 1][...]) }
        if isIn("claude", "versions", "bundles", then: 5), parts.suffix(4) == ["claude.app", "Contents", "MacOS", "claude"] {
            return claude(parts[parts.count - 5].prefix { $0 != "@" })
        }
        let systems = ["-aarch64-apple-darwin", "-x86_64-apple-darwin"]
        if isIn("Caskroom", "codex", then: 2), systems.contains(where: { parts.last == "codex" + $0 }) {
            return codex(parts[parts.count - 2][...])
        }
        if isIn("releases", then: 3), parts.suffix(2) == ["bin", "codex"], let system = systems.first(where: parts[parts.count - 3].hasSuffix) {
            return codex(parts[parts.count - 3].dropLast(system.count))
        }
        return nil
    }

    /// Three numbers. Nil for anything else: "2.1.101-beta" comes before 2.1.101.
    private static func version(_ text: Substring) -> [Int]? {
        let numbers = text.split(separator: ".", omittingEmptySubsequences: false).map { part in
            part.allSatisfy { $0.isASCII && $0.isNumber } ? Int(part) : nil
        }
        return numbers.count == 3 && !numbers.contains(nil) ? numbers.compactMap { $0 } : nil
    }

    /// Whether a shell was started with nothing but options that are known to leave it a shell somebody types in. Any other argument may be
    /// a script, a command, or a switch for the line editor.
    static func isTypedIn(_ shell: String, startedWith arguments: [String]) -> Bool {
        var rest = arguments.dropFirst()
        while let argument = rest.popFirst() {
            switch argument {
            case "--login", "--interactive", "--norc", "--noprofile", "--no-rcs", "--no-config", "--posix": continue
            // (the terminal inside an editor or a tool for developers puts its own set-up in this way)
            case "--rcfile" where shell == "bash", "--init-file" where shell == "bash",
                 "-C" where shell == "fish", "--init-command" where shell == "fish":
                guard rest.popFirst() != nil else { return false }
            default:
                guard argument.count > 1, argument.hasPrefix("-"), argument.dropFirst().allSatisfy("lif".contains) else { return false }
            }
        }
        return !arguments.isEmpty
    }

    /// The name of the script Node was started with. Nil when that is not sure: a program can give itself a title, which takes the place of
    /// the arguments.
    static func script(in arguments: [String]) -> String? {
        guard let program = arguments.first, (program as NSString).lastPathComponent == "node",
              let script = arguments.dropFirst().first(where: { !$0.hasPrefix("-") }), !script.contains("=")
        else { return nil }
        return (script as NSString).lastPathComponent
    }

    /// What a program was started with, its own name first. macOS hands over its surroundings (the environment) as well, in the same piece.
    /// Those are not looked at, and nothing of it is kept.
    static func arguments(ofProcess id: pid_t) -> [String]? {
        var request = [CTL_KERN, KERN_PROCARGS2, id], size = 0
        guard sysctl(&request, 3, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctl(&request, 3, &bytes, &size, nil, 0) == 0, size <= bytes.count else { return nil }
        return arguments(in: Array(bytes.prefix(size)))
    }

    /// - Parameter bytes: how many arguments there are, the path of the program, filled up with zeros to a multiple of 8, the arguments, each
    ///   with a zero behind it, and the surroundings.
    /// - Returns: nil when one of them is empty. A program that gives itself a title writes it over its arguments and leaves the rest empty,
    ///   and to skip what is empty would be to read on in the surroundings.
    static func arguments(in bytes: [UInt8]) -> [String]? {
        guard bytes.count > 4, let endOfPath = bytes[4...].firstIndex(of: 0) else { return nil }
        let count = Int(bytes.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) })
        var next = 4 + ((endOfPath - 4) / 8 + 1) * 8
        guard count > 0, next < bytes.count, bytes[endOfPath..<next].allSatisfy({ $0 == 0 }) else { return nil }
        var arguments: [String] = []
        while arguments.count < count {
            guard let end = bytes[next...].firstIndex(of: 0), end > next else { return nil }
            arguments.append(String(decoding: bytes[next..<end], as: UTF8.self))
            next = end + 1
        }
        return arguments
    }
}
