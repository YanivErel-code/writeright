import Foundation

/// The words of the personal dictionary, in the shapes they are typed in.
///
/// The dictionary holds "bnext". In a text the same word also stands as "Bnext", "BNEXT",
/// "bnext," and "bnext's". Whoever has to leave the words of the dictionary alone asks here: the
/// instant fixer about each of its fixes, and the check of what the model answered
/// (`GrammarGuard.isProtected`) about each word of the text.
///
/// `dictionary` is always the personal dictionary as `AppSettings` keeps it: every word in its
/// `dictionaryForm`.
public enum PersonalWords {
    /// `word` the way the dictionary keeps it: in small letters, without white space around it, and
    /// with a typewriter apostrophe. Many text fields put a curly one in where the key types a
    /// straight one; it is the same word in both.
    public static func dictionaryForm(of word: String) -> String {
        word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .replacingOccurrences(of: "\u{2019}", with: "'")
    }

    /// The word of `dictionary` that `token` is, or nil: in any capitals, with marks around it,
    /// with or without a possessive ending, with a typewriter apostrophe or a curly one.
    public static func word(in token: some StringProtocol, of dictionary: Set<String>) -> String? {
        let core = token.trimmingCharacters(in: .punctuationCharacters).lowercased()
        guard !core.isEmpty else { return nil }
        if dictionary.contains(core) { return core }
        guard core.contains(where: { $0 == "'" || $0 == "\u{2019}" }) else { return nil }
        let straight = dictionaryForm(of: core)
        if dictionary.contains(straight) { return straight }
        guard straight.hasSuffix("'s") else { return nil }
        let owner = String(straight.dropLast(2))
        return dictionary.contains(owner) ? owner : nil
    }

    /// The words of `dictionary` that stand in `text`, each with the number of times it stands there.
    public static func found(in text: String, of dictionary: Set<String>) -> [String: Int] {
        var found: [String: Int] = [:]
        for token in text.split(whereSeparator: { $0.isWhitespace }) {
            if let word = word(in: token, of: dictionary) {
                found[word, default: 0] += 1
            }
        }
        return found
    }

    /// True when every word of `dictionary` that stands in `original` still stands in `rewritten`,
    /// as often as before. A change of capital letters, of the marks around a word or of its
    /// possessive ending leaves the word standing.
    public static func areKept(from original: String, in rewritten: String, of dictionary: Set<String>) -> Bool {
        let before = found(in: original, of: dictionary)
        guard !before.isEmpty else { return true }
        let after = found(in: rewritten, of: dictionary)
        return before.allSatisfy { after[$0.key, default: 0] >= $0.value }
    }
}
