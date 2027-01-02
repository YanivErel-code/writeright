import Foundation

/// The word right in front of Return or Enter: when it is fixed like one in front of a space, and when it is left alone.
///
/// In a chat Return sends the message, and its last word has no space behind it. But Return also sends names, answers, choices and
/// commands, and what it has sent cannot be taken back with Delete. So the word is only looked at where a sentence stands in
/// front of it, and less is done to it than elsewhere.
public enum WordBeforeReturn {
    /// With fewer ordinary words than this in front of it on its line, the word is a search ("serch"), a name or an answer.
    static let ordinaryWordsInFront = 2

    /// Whether the word at the end of `text` may be fixed at all there. Asks nobody, and looks at the line only.
    public static func mayBeFixed(in text: String) -> Bool {
        guard endsWithAPlainWord(text) else { return false }
        let tokens = text[(text.lastIndex(where: \.isNewline).map { text.index(after: $0) } ?? text.startIndex)...]
            .split(whereSeparator: \.isWhitespace).map(String.init)
        let front = tokens.dropLast()
        // A line of Python, in a terminal: "from numpy import arange"
        if front.first == "from", front.contains("import") { return false }
        // "@dana lev", ":thumbs": a list of people or pictures is likely to be open
        if let last = front.last, last.count > 1, "@#:/".contains(last.prefix(1)) { return false }
        guard front.lazy.filter(isOrdinary).prefix(ordinaryWordsInFront).count == ordinaryWordsInFront else { return false }
        // Words alone are no sentence yet ("deploy staging prodction", "new york citty"). One that holds sentences together has to be
        // there too. In 3,310 lines people typed that end with a word, asking for it gave up 10 right changes and 5 wrong ones.
        return KeystrokeBuffer.proseWordCount(in: Array(front)) > 0
    }

    /// Letters and apostrophes, two or more, and nothing else since the last space.
    static func endsWithAPlainWord(_ text: String) -> Bool {
        guard let end = text.last, !end.isWhitespace, let token = text.split(whereSeparator: \.isWhitespace).last, token.count >= 2 else { return false }
        return token.unicodeScalars.allSatisfy { (65...90).contains($0.value) || (97...122).contains($0.value) || $0 == "'" }
    }

    /// A word people use, with or without a mark at its edge. No name, no number, no path.
    static func isOrdinary(_ token: String) -> Bool {
        let word = token.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").trimmingCharacters(in: marks)
        guard !word.isEmpty, word.unicodeScalars.allSatisfy({ (97...122).contains($0.value) || $0 == "'" }) else { return false }
        return KeystrokeBuffer.proseWords.contains(word) || WordLists.shared.isInUse(word)
            || GrammarGuardData.contractionsWithoutApostrophe[word.filter { $0 != "'" }] == word
    }

    private static let marks = CharacterSet(charactersIn: "\"'\u{201C}\u{201D}\u{2018}()[].,!?;:")

    typealias Span = (oldLength: Int, original: String, replacement: String)

    /// What is made of a fix there: one word for one word, and no capital that was not typed. (Somebody who sends "ok. thanks" or
    /// "see you in june" wrote it small.)
    static func withoutANewCapital(_ span: Span) -> Span? {
        func capitals(_ text: String) -> Int { text.filter(\.isUppercase).count }
        guard !span.original.contains(" "), !span.replacement.contains(" ") else { return nil }
        if capitals(span.replacement) <= capitals(span.original) { return span }
        // "teh" at the start of a sentence: the word, without the capital. ("im" would be "i'm")
        let small = span.replacement.prefix(1).lowercased() + span.replacement.dropFirst()
        guard small != span.original, capitals(small) <= capitals(span.original), !small.hasPrefix("i'") else { return nil }
        return (span.oldLength, span.original, small)
    }
}

extension FastTypoCorrector {
    /// A first look at the word in front of Return, before anything is known about where it was typed (as `mayCorrectTrailingSpan`):
    /// false when nothing would be changed. Nobody is asked.
    public func mayFixBeforeReturn(in typedText: String, personalDictionary: Set<String> = AppSettings.defaultPersonalDictionary) -> Bool {
        fixBeforeReturn(in: typedText, personalDictionary: personalDictionary, closeWords: .probe) != nil
    }

    /// The fix for the word at the end of `text`, if it may be made in front of Return.
    public func fixBeforeReturn(
        in text: String, personalDictionary: Set<String> = AppSettings.defaultPersonalDictionary
    ) -> (oldLength: Int, original: String, replacement: String)? {
        guard WordBeforeReturn.mayBeFixed(in: text) else { return debugWord?.left(.beforeReturn) }
        return fixBeforeReturn(in: text, personalDictionary: personalDictionary, closeWords: .decideForGood)
    }

    private func fixBeforeReturn(
        in text: String, personalDictionary: Set<String>, closeWords handling: CloseWordsHandling
    ) -> (oldLength: Int, original: String, replacement: String)? {
        guard WordBeforeReturn.endsWithAPlainWord(text) else { return nil }
        // Return ends what Caps Lock began
        var streak = capsLockStreakActive
        return correctTrailingSpanInternal(
            in: text, allowFieldStartCapitalization: false, personalDictionary: personalDictionary, closeWords: handling, streakState: &streak
        ).flatMap(WordBeforeReturn.withoutANewCapital)
    }
}
