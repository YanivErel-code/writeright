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

    /// Command names that are also everyday English words. "go publish when ready", "make it shorter"
    /// and "open the settings" are sentences, typed all day into chat tools that run in a terminal.
    public static let everydayCommandWords: Set<String> = [
        "go", "make", "open", "find", "kill", "top", "less", "head", "tail", "touch", "source",
        "echo", "export", "for", "while", "until", "done", "local", "function", "cat", "swift",
        "node", "ruby", "java", "python", "vault", "gem", "rake", "cargo", "brew", "trap", "alias",
        "declare", "claude", "yarn", "helm", "poetry", "defaults", "dig", "tee", "tar"
    ]

    /// Words that hold an English sentence together and that are not arguments of commands.
    /// Left out on purpose: shell keywords ("in", "do", "if", "then", "else"), single letters
    /// (`for i in a b c`) and words commands do take ("up", "now", "all", "on", "off", "yes", "no",
    /// "at", "as", "by", "just").
    public static let proseWords: Set<String> = [
        "the", "this", "that", "these", "those", "it", "its", "is", "are", "was", "were", "be",
        "been", "am", "and", "but", "or", "not", "of", "to", "with", "from", "when", "why", "what",
        "how", "where", "who", "my", "your", "our", "their", "me", "you", "we", "they", "he", "she",
        "him", "her", "us", "them", "can", "could", "should", "would", "will", "please", "have",
        "has", "had", "does", "did", "about", "into", "also", "because", "than",
        "it's", "i'm", "i've", "i'll", "don't", "doesn't", "didn't", "can't", "won't", "isn't",
        "aren't", "wasn't", "that's", "what's", "let's", "we're", "you're"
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
    /// True when the part of the line that was typed before it was edited (see `lineTainted`) had
    /// already settled the question: it started with a path, a slash or a variable, or held a pipe,
    /// `&&`, `;` or a redirection. No number of ordinary words typed afterwards makes such a line a
    /// sentence. Lasts until Return.
    public private(set) var lineIsCommandForGood: Bool = false
    /// True from the start of WriteRight, with a terminal in front, until the first Return there:
    /// nothing is known about the line or the prompt the person is at (see `startUnknownLine`).
    public private(set) var promptIsUnknown: Bool = false
    /// Goes up every time this buffer loses track of the text in front of the caret: a reset, a
    /// submitted or invalidated line, the cut that keeps the buffer short, a text put in from
    /// outside (`replaceText`). While the number stays the same, the buffer was only typed into
    /// and deleted from at its end, so a position in it still means the same place in the text.
    /// Nothing but `replaceText` may write `text` from outside for that to hold.
    public private(set) var typingRun: Int = 0
    /// True after a mouse click or a switch of apps, with a terminal in front: what is typed first
    /// may be the rest of a word that was begun before (see `startSomewhere`).
    public private(set) var mayContinueAWord: Bool = false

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
            typingRun &+= 1
        }
    }

    public mutating func handleBackspace() {
        guard !text.isEmpty else { return }
        text.removeLast()
    }

    /// Puts another text in the place of what was typed: an accepted suggestion rewrote the
    /// sentence. Positions in the old text mean nothing in the new one.
    public mutating func replaceText(with newText: String) {
        text = newText
        typingRun &+= 1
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
        typingRun &+= 1
        mayContinueAWord = false
        if let appBundleId {
            if appBundleId != self.appBundleId {
                lastSubmittedLine = ""
                lineTainted = false
                lineIsCommandForGood = false
                promptIsUnknown = false
            }
            self.appBundleId = appBundleId
        }
    }

    /// Starts again after a mouse click or a switch of apps, at a place on the line nobody knows.
    /// Outside terminals the text before the cursor is read back before a word is corrected.
    public mutating func startSomewhere(appBundleId: String) {
        reset(appBundleId: appBundleId)
        mayContinueAWord = isTerminalApp
    }

    /// True when the word before the cursor may be only the end of one ("nce" of "once").
    public var trailingWordMayBeCut: Bool {
        mayContinueAWord && !text.contains(where: \.isWhitespace)
    }

    /// True when the terminal shows the word before the cursor as a word of its own.
    public func trailingWordStandsAlone(inVisibleTail visibleTail: String?) -> Bool {
        guard let word = trailingToken, let visibleTail else { return false }
        return Self.containsWholeWords(word, in: visibleTail)
    }

    /// The line on screen no longer matches what was typed here (see `lineTainted`).
    public mutating func invalidateLine() {
        // What was typed so far is about to be forgotten. If it already made the line a command
        // beyond doubt, keep that.
        let typed = text.trimmingCharacters(in: .whitespaces)
        if Self.startsLikeACommandForGood(typed)
            || Self.containsControlOperator(typed.split(whereSeparator: { $0.isWhitespace }).map(String.init))
        {
            lineIsCommandForGood = true
        }
        text = ""
        cursorMoved = false
        lineTainted = true
        typingRun &+= 1
    }

    /// The prompt is known to be empty again (Ctrl+C, Ctrl+U).
    public mutating func startFreshLine() {
        text = ""
        cursorMoved = false
        typingRun &+= 1
        lineTainted = false
        lineIsCommandForGood = false
        promptIsUnknown = false
        mayContinueAWord = false
    }

    /// WriteRight has just started (after an update, say) and a terminal is in front. It has not
    /// seen what is on the line, nor which command was run last, so the line counts as edited and
    /// the prompt as one that may be asking for a password, until the first Return, Ctrl+C or Ctrl+U.
    public mutating func startUnknownLine() {
        guard isTerminalApp else { return }
        invalidateLine()
        promptIsUnknown = true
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
        typingRun &+= 1
        lineTainted = false
        lineIsCommandForGood = false
        promptIsUnknown = false
        mayContinueAWord = false
    }

    /// Fallback for terminals whose text cannot be read through Accessibility: true when the line just
    /// submitted starts a command that commonly asks for a password next, so what is typed now may be
    /// a secret that the terminal is not echoing.
    public var mayPromptForSecret: Bool {
        if promptIsUnknown { return true }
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

    /// Why the current terminal line is left alone, or nil when it reads as a sentence.
    public enum CommandGuardReason: Equatable, Sendable {
        /// The line was changed by something this buffer did not see in full (see `lineTainted`).
        case editedLine
        /// The line starts with a command name.
        case commandWord
        /// The line starts with a path, a variable or a slash command, or holds flags, pipes or paths.
        case commandSyntax
    }

    /// Returns true when in a terminal and the current line looks like a shell command or slash command.
    public func isShellCommandLine(guardEnabled: Bool) -> Bool {
        commandGuardReason(guardEnabled: guardEnabled) != nil
    }

    /// Decides between a command and a sentence.
    ///
    /// A terminal is as often a chat with a coding assistant as it is a shell, and there people
    /// write "go publish when ready" or "git push fails with this error". So a sign of a command
    /// (its first word, its syntax, or a line this buffer has not seen in full) does not settle it:
    /// it sets how many ordinary sentence words the line must hold to count as a sentence.
    public func commandGuardReason(guardEnabled: Bool) -> CommandGuardReason? {
        guard isTerminalApp && guardEnabled else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        let tokens = trimmed.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        if lineIsCommandForGood { return .commandSyntax }
        if tokens.isEmpty { return lineTainted ? .editedLine : nil }

        // A slash command, a path to run or a variable at the very start is never a sentence.
        if Self.startsLikeACommandForGood(trimmed) {
            return .commandSyntax
        }
        // Neither is a line that chains, pipes or redirects. Sentence words before `&&`, `;` or `|`
        // say nothing about the command that comes after it ("... && npm i").
        if Self.containsControlOperator(tokens) {
            return .commandSyntax
        }

        var reason: CommandGuardReason?
        var wordsNeeded = 0
        if lineTainted {
            // The words typed since may sit in the middle of a recalled command, and the first of
            // them may be the tail of a word that was already there.
            guard tokens.count >= 4 else { return .editedLine }
            reason = .editedLine
            wordsNeeded = 2
        } else if let first = tokens.first?.lowercased() {
            if Self.everydayCommandWords.contains(first) {
                reason = .commandWord
                wordsNeeded = 1
            } else if Self.shellCommandTokens.contains(first) {
                reason = .commandWord
                wordsNeeded = 2
            }
        }
        if Self.containsShellSyntax(trimmed) {
            reason = reason ?? .commandSyntax
            wordsNeeded = max(wordsNeeded, 3)
        }
        guard let reason else { return nil }
        // Words inside a quoted argument are data for the command (a commit message, an SQL query,
        // a script), not proof of a sentence.
        return Self.proseWordCount(in: Self.tokensOutsideQuotes(tokens)) >= wordsNeeded ? nil : reason
    }

    /// True for a line that begins with a slash command, a path to run or a variable.
    static func startsLikeACommandForGood(_ trimmedLine: String) -> Bool {
        trimmedLine.hasPrefix("/")
            || trimmedLine.hasPrefix("./")
            || trimmedLine.hasPrefix("../")
            || trimmedLine.hasPrefix("~/")
            || trimmedLine.hasPrefix("$")
    }

    /// True when the tokens chain, pipe or redirect commands: `&&`, `||`, `|`, `;`, `&`, `>`, `<`.
    public static func containsControlOperator(_ tokens: [String]) -> Bool {
        for token in tokens {
            if token == "|" || token == "&" || token == ";" { return true }
            if token.contains("&&") || token.contains("||") { return true }
            if token.count > 1, token.hasSuffix(";") { return true }
            if token.hasPrefix(">") || token.hasPrefix("<") || token.hasPrefix("2>") || token.hasPrefix("&>") { return true }
            if token.count > 1, token.hasSuffix("|") || token.hasPrefix("|") { return true }
        }
        return false
    }

    /// The tokens that are not part of a quoted argument ("..." or '...'). A quote that is opened
    /// and never closed hides everything after it, which errs on the side of "command".
    /// An apostrophe inside a word (don't) is not a quote.
    public static func tokensOutsideQuotes(_ tokens: [String]) -> [String] {
        var outside: [String] = []
        var inDouble = false
        var inSingle = false
        for token in tokens {
            let startedInside = inDouble || inSingle
            var touchesQuote = false
            if inSingle {
                if endsWithQuote(token, "'") { inSingle = false }
            } else {
                let doubles = token.filter { $0 == "\"" }.count
                if doubles > 0 {
                    touchesQuote = true
                    if doubles % 2 == 1 { inDouble.toggle() }
                }
                if token.contains("\u{201C}") { touchesQuote = true; inDouble = true }
                if token.contains("\u{201D}") { touchesQuote = true; inDouble = false }
                if !startedInside, doubles == 0, token.count > 1, token.first == "'" {
                    touchesQuote = true
                    if !endsWithQuote(String(token.dropFirst()), "'") { inSingle = true }
                }
            }
            if !startedInside && !touchesQuote { outside.append(token) }
        }
        return outside
    }

    private static func endsWithQuote(_ token: String, _ quote: Character) -> Bool {
        token.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?)]}")).last == quote
    }

    /// How many different sentence words (see `proseWords`) the tokens hold.
    public static func proseWordCount(in tokens: [String]) -> Int {
        var found: Set<String> = []
        for token in tokens {
            let word = token
                .lowercased()
                .replacingOccurrences(of: "\u{2019}", with: "'")
                .trimmingCharacters(in: Self.proseTrimCharacters)
            if proseWords.contains(word) { found.insert(word) }
        }
        return found.count
    }

    private static let proseTrimCharacters = CharacterSet(charactersIn: "\"'\u{201C}\u{201D}\u{2018}()[]{}.,!?;:")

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
        let lastWords = typed
            .split(whereSeparator: { $0.isWhitespace })
            .suffix(3)
            .map(String.init)
        let probes = lastWords.filter { $0.count >= 3 }
        if !probes.isEmpty {
            return probes.allSatisfy { visibleTail.contains($0) }
        }
        // Only very short words ("ok i", "so do i"). Each of them is on any screen somewhere, so
        // they count only when they stand together, in order, as whole words. One short word alone
        // proves nothing.
        guard lastWords.count >= 2 else { return false }
        // Short tokens are also what code is made of ("x = i", "if (( i", "j in i"). Only plain
        // words count, and none of the short keywords and command names that stand before a
        // variable.
        let plainWords = lastWords.allSatisfy { word in
            let lowered = word.lowercased()
            return word.allSatisfy { $0.isLetter || $0 == "'" || $0 == "\u{2019}" }
                && (lowered == "i" || lowered == "a" || word.count >= 2)
                && !shortCodeWords.contains(lowered)
                && !shellCommandTokens.contains(lowered)
                && !everydayCommandWords.contains(lowered)
        }
        guard plainWords else { return false }
        return containsWholeWords(lastWords.joined(separator: " "), in: visibleTail)
    }

    /// Two-letter words that are keywords in shells and programming languages.
    private static let shortCodeWords: Set<String> = ["if", "in", "or", "as", "is", "fi"]

    /// True when `phrase` occurs in `text` with no letter or digit right before or after it.
    static func containsWholeWords(_ phrase: String, in text: String) -> Bool {
        guard !phrase.isEmpty else { return false }
        var searchRange = text.startIndex..<text.endIndex
        while let found = text.range(of: phrase, range: searchRange) {
            let before = found.lowerBound > text.startIndex ? text[text.index(before: found.lowerBound)] : nil
            let after = found.upperBound < text.endIndex ? text[found.upperBound] : nil
            let boundedBefore = before.map { !($0.isLetter || $0.isNumber) } ?? true
            let boundedAfter = after.map { !($0.isLetter || $0.isNumber) } ?? true
            if boundedBefore && boundedAfter { return true }
            searchRange = text.index(after: found.lowerBound)..<text.endIndex
        }
        return false
    }
}
