import Foundation

public struct KeystrokeBuffer: Equatable, Sendable {
    public static let terminalBundleIDs: Set<String> = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "com.mitchellh.ghostty",
        "dev.warp.Warp-Stable",
        "net.kovidgoyal.kitty",
        "io.alacritty"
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
        "agy", "codex", "claude"
    ]

    public var text: String
    public var cursorMoved: Bool
    public var appBundleId: String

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
            self.appBundleId = appBundleId
        }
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

        return Self.shellCommandTokens.contains(firstToken)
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
}
