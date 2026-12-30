import Foundation

public struct KeystrokeBuffer: Equatable, Sendable {
    public static let terminalBundleIDs: Set<String> = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "com.mitchellh.ghostty",
        "dev.warp.Warp-Stable",
        "dev.warp.Warp-Preview",
        "net.kovidgoyal.kitty",
        "io.alacritty",
        "org.alacritty",
        "com.github.wez.wezterm",
        "co.zeit.hyper",
        "org.tabby",
        "com.raphaelamorim.rio"
    ]

    public static let shellCommandTokens: Set<String> = [
        "cd", "ls", "ll", "pwd", "git", "gh", "ssh", "scp", "rsync",
        "docker", "kubectl", "python", "python3", "python3.12", "pip",
        "pip3", "uv", "pytest", "swift", "xcodebuild", "xcrun", "brew",
        "npm", "npx", "pnpm", "yarn", "bun", "cargo", "go", "make",
        "cmake", "cat", "head", "tail", "less", "grep", "rg", "find",
        "awk", "sed", "jq", "curl", "wget", "chmod", "chown", "mkdir",
        "rm", "cp", "mv", "ln", "touch", "open", "sudo", "pkill",
        "kill", "killall", "lsof", "ps", "top", "htop", "launchctl",
        "defaults", "codesign", "export", "source", "echo", "printf",
        "agy", "codex", "claude",
        // Shell keywords and builtins that rarely start an English sentence
        "for", "while", "until", "elif", "fi", "done", "esac", "function", "alias", "unalias",
        "unset", "local", "declare", "typeset", "readonly", "eval", "exec", "trap", "pushd",
        "popd", "env", "xargs", "tee", "uniq", "wc", "tr", "du", "df", "tar", "unzip", "gzip",
        "dig", "nc", "nslookup",
        // Common developer tools
        "node", "deno", "ruby", "gem", "rake", "perl", "php", "java", "javac", "mvn", "gradle",
        "rustc", "rustup", "zig", "gcc", "clang", "ld", "lldb", "gdb", "tmux", "vim", "nvim",
        "vi", "nano", "emacs", "terraform", "ansible", "helm", "podman", "vault", "aws",
        "gcloud", "az", "heroku", "flyctl", "doctl", "mysql", "psql", "sqlite3", "redis-cli",
        "mongosh", "gpg", "openssl", "ssh-add", "ssh-keygen", "su", "passwd", "sftp", "mosh",
        "op", "diskutil", "hdiutil", "osascript", "pbcopy", "pbpaste", "sw_vers",
        "softwareupdate", "mas", "ollama", "llama-server", "llama-cli", "ffmpeg", "magick",
        "yt-dlp", "pipx", "conda", "poetry", "ruff", "mypy", "eslint", "tsc", "vite", "jest",
        "nvm", "pyenv", "rbenv"
    ]

    /// Commands that commonly stop to ask for a password, passphrase or token. Used only as a fallback
    /// for terminals that do not expose their text through Accessibility (see `mayPromptForSecret`).
    public static let credentialPromptingCommands: Set<String> = [
        "sudo", "su", "login", "passwd", "ssh", "scp", "sftp", "rsync", "mosh", "telnet", "ftp",
        "ssh-add", "ssh-keygen", "gpg", "gpg2", "openssl", "age", "pass", "op", "security",
        "kinit", "vault", "ansible-vault", "ansible-playbook", "htpasswd", "cryptsetup",
        "mysql", "mariadb", "psql", "mongosh", "redis-cli", "sqlcmd",
        "git", "gh", "docker", "podman", "kubectl", "helm", "npm", "pnpm", "yarn", "pip", "pip3",
        "twine", "cargo", "heroku", "aws", "gcloud", "az", "doctl", "fly", "flyctl",
        "curl", "wget", "brew", "diskutil", "hdiutil", "mount", "smbutil"
    ]

    public var text: String
    public var cursorMoved: Bool
    public var appBundleId: String
    /// The line last submitted with Return in this app (what a terminal is now running).
    public private(set) var lastSubmittedLine: String = ""
    /// True when the current terminal line was changed by something this buffer did not see in full:
    /// history recall, Tab completion, a paste, a readline shortcut. The first word in the buffer is
    /// then not the first word of the line, so until Return the line is treated as a command.
    public private(set) var lineTainted: Bool = false

    public init(text: String = "", cursorMoved: Bool = false, appBundleId: String = "") {
        self.text = text
        self.cursorMoved = cursorMoved
        self.appBundleId = appBundleId
    }

    public var isTerminalApp: Bool {
        Self.terminalBundleIDs.contains(appBundleId)
    }

    public var wordCount: Int {
        text.split(whereSeparator: { $0.isWhitespace }).count
    }

    public mutating func append(_ str: String) {
        text.append(str)
        // Bound buffer size so long pasting/typing never grows unbounded
        if text.count > 1200 {
            text = String(text.suffix(800))
        }
    }

    public mutating func handleBackspace() {
        guard !text.isEmpty else { return }
        text.removeLast()
    }

    public mutating func replaceTrailingWord(oldLength: Int, with replacement: String, delimiter: String) {
        let dropCount = min(oldLength, text.count)
        text.removeLast(dropCount)
        text.append(replacement)
        text.append(delimiter)
    }

    public mutating func reset(appBundleId: String? = nil) {
        text = ""
        cursorMoved = false
        if let appBundleId {
            if appBundleId != self.appBundleId {
                lastSubmittedLine = ""
                lineTainted = false
            }
            self.appBundleId = appBundleId
        }
    }

    /// The line on screen no longer matches what was typed here (see `lineTainted`).
    public mutating func invalidateLine() {
        text = ""
        cursorMoved = false
        lineTainted = true
    }

    /// The prompt is known to be empty again (Ctrl+C, Ctrl+U).
    public mutating func startFreshLine() {
        text = ""
        cursorMoved = false
        lineTainted = false
    }

    /// The run of non-whitespace characters at the end of the buffer: what was typed since the last space.
    public var trailingToken: String? {
        guard let last = text.last, !last.isWhitespace else { return nil }
        return text.split(whereSeparator: { $0.isWhitespace }).last.map(String.init)
    }

    /// Return was pressed: remember the submitted line and start a new one.
    public mutating func submitLine() {
        lastSubmittedLine = text
        text = ""
        cursorMoved = false
        lineTainted = false
    }

    /// Fallback for terminals whose text cannot be read through Accessibility: true when the line just
    /// submitted starts a command that commonly asks for a password next, so what is typed now may be
    /// a secret that the terminal is not echoing.
    public var mayPromptForSecret: Bool {
        let tokens = lastSubmittedLine
            .split(whereSeparator: { $0.isWhitespace })
            .prefix(4)
            .map { ($0.lowercased() as NSString).lastPathComponent }
        return tokens.contains(where: { Self.credentialPromptingCommands.contains($0) })
    }

    public mutating func markCursorMoved() {
        cursorMoved = true
    }

    /// Returns the trailing non-whitespace token right before a delimiter, stripping any leading opening quote/paren.
    public func trailingWordForCorrection() -> String? {
        guard !text.isEmpty else { return nil }
        guard let last = text.last, !last.isWhitespace else { return nil }

        let parts = text.split(whereSeparator: { $0.isWhitespace })
        guard let rawToken = parts.last else { return nil }

        // Strip leading opening brackets/quotes only; preserve /, -, @, . so CLI flags & paths stay intact
        let cleaned = rawToken.drop(while: { "([\"'".contains($0) })
        let token = String(cleaned)
        return token.isEmpty ? nil : token
    }

    /// Returns true when in a terminal and the current line looks like a shell command or slash command.
    public func isShellCommandLine(guardEnabled: Bool) -> Bool {
        guard isTerminalApp && guardEnabled else { return false }
        if lineTainted { return true }
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return false }

        if trimmed.hasPrefix("/")
            || trimmed.hasPrefix("./")
            || trimmed.hasPrefix("../")
            || trimmed.hasPrefix("~/")
            || trimmed.hasPrefix("$")
        {
            return true
        }

        let firstToken = trimmed
            .split(maxSplits: 1, whereSeparator: { $0.isWhitespace })
            .first
            .map { String($0).lowercased() } ?? ""

        return Self.shellCommandTokens.contains(firstToken) || Self.containsShellSyntax(trimmed)
    }

    /// True when a line carries syntax that prose does not: flags, paths, pipes, redirections,
    /// variables or assignments. Such a line is a command even if its first word is plain English.
    public static func containsShellSyntax(_ line: String) -> Bool {
        let tokens = line.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        for (index, token) in tokens.enumerated() {
            if index == 0, token.contains("=") { return true }                  // VAR=value cmd
            if token.hasPrefix("-"), token.count >= 2,
               let second = token.dropFirst().first, second.isLetter || second == "-" { return true }
            if token.hasPrefix("/") || token.hasPrefix("./") || token.hasPrefix("../")
                || token.hasPrefix("~/") || token.hasPrefix("$") { return true }
            if token == "|" || token == "||" || token == "&&" || token == "&" || token == ";"
                || token.hasPrefix(">") || token.hasPrefix("<") || token.hasPrefix("2>") { return true }
            if token.contains("`") || token.contains("$(") || token.contains("${") { return true }
        }
        return false
    }

    /// Computes minimal backspaces + replacement suffix from the longest common Character prefix.
    public static func minimalSuffixReplacement(
        from current: String,
        to target: String
    ) -> (backspaces: Int, suffixToInsert: String) {
        let currentChars = Array(current)
        let targetChars = Array(target)
        let maxPrefix = min(currentChars.count, targetChars.count)
        var lcp = 0
        while lcp < maxPrefix && currentChars[lcp] == targetChars[lcp] {
            lcp += 1
        }
        let backspaces = currentChars.count - lcp
        let suffix = String(targetChars[lcp...])
        return (backspaces, suffix)
    }

    /// A typed-buffer replacement of one suggestion: how many Backspaces to send, what to type after
    /// them, and what the buffer holds once that is done.
    public struct TailReplacementPlan: Equatable, Sendable {
        public let backspaces: Int
        public let suffixToInsert: String
        public let newBufferText: String
    }

    /// Plans replacing `original` with `corrected` at the END of the typed buffer.
    ///
    /// The buffer holds everything typed since the last reset, which is often more than the one
    /// sentence a suggestion was made for (earlier sentences of the same paragraph), and it may have
    /// grown since the suggestion was shown. Backspacing by comparing the whole buffer with the
    /// corrected sentence would then delete text the suggestion never covered. So the suggestion may
    /// only replace the buffer's tail, and when the buffer does not end with `original` (ignoring
    /// whitespace typed after it) this returns nil: nothing on screen is known to match, and no keys
    /// must be sent.
    public static func tailReplacementPlan(
        buffer: String,
        original: String,
        corrected: String
    ) -> TailReplacementPlan? {
        guard !original.isEmpty, !buffer.isEmpty else { return nil }
        let trailingWhitespace = String(buffer.reversed().prefix(while: { $0.isWhitespace }).reversed())
        let core = String(buffer.dropLast(trailingWhitespace.count))
        guard core.hasSuffix(original) else { return nil }
        let untouchedPrefix = String(core.dropLast(original.count))
        // The prefix must end at a word boundary, so a suggestion for "the" never rewrites "bathe".
        if let boundary = untouchedPrefix.last, !(boundary.isWhitespace || boundary.isPunctuation) {
            return nil
        }
        let target = untouchedPrefix + corrected + trailingWhitespace
        let (backspaces, suffix) = minimalSuffixReplacement(from: buffer, to: target)
        return TailReplacementPlan(backspaces: backspaces, suffixToInsert: suffix, newBufferText: target)
    }

    /// True when `typed` can be seen in `visibleTail`, the last stretch of text a terminal shows.
    ///
    /// Terminals do not echo secrets (sudo and ssh password prompts, `read -s`, getpass). Keystrokes
    /// typed there still reach the keystroke buffer, so before a terminal line is corrected or sent to
    /// the grammar model, the caller checks that the terminal actually displays what was typed. The
    /// check looks for each of the last few typed words rather than an exact suffix, because shells
    /// draw things after the cursor (autosuggestions, right prompts, TUI borders).
    public static func isTypedTextEchoed(_ typed: String, inVisibleTail visibleTail: String) -> Bool {
        // Every one of the last few words must be on screen, not just one of them: a word of a
        // passphrase can happen to be visible already (the prompt itself says "password").
        // Words are looked up one by one because a terminal wraps long lines between them.
        let probes = typed
            .split(whereSeparator: { $0.isWhitespace })
            .suffix(3)
            .map(String.init)
            .filter { $0.count >= 3 }
        guard !probes.isEmpty else { return false }
        return probes.allSatisfy { visibleTail.contains($0) }
    }
}
