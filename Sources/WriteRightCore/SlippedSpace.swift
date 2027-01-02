import Foundation

/// The space between two words was hit a letter too early or too late: "fo rthe" is "for the", and "ont he" is "on the".
///
/// Each half looks like a slip of its own, and putting right one of them ("fo the", "on of those") or taking it for another word ("not he")
/// loses what was meant. So the instant fixer and the second look leave both, and the fix of the sentence, which sees them together, gets
/// its turn (`SentencePiece.isASlippedSpace`).
enum SlippedSpace {
    /// The words that stand next to such a space most often. A rarer one is as likely chance: "i tink" is not "it ink".
    private static let smallWords: Set<String> = [
        "a", "about", "all", "an", "and", "are", "as", "at", "be", "but", "by", "can", "did", "do", "for", "from", "get", "go", "had", "has",
        "have", "he", "her", "him", "his", "how", "i", "if", "in", "is", "it", "its", "me", "my", "no", "not", "of", "on", "one", "or", "our",
        "out", "she", "so", "some", "that", "the", "their", "them", "then", "there", "these", "they", "this", "those", "to", "too", "up", "us",
        "was", "we", "were", "what", "when", "who", "will", "with", "would", "you", "your",
    ]

    /// Whether the first letter of `word`, which no dictionary knows, belongs to the word in front of it: "fo rthe", "on eof".
    ///
    /// A letter that was hit twice is none of it ("to othe", "i tthe"), and where the word in front is right as it stands, neither are
    /// swapped letters ("do nto") or one that is missing ("hi ther").
    static func lacksItsFirstLetter(in front: String, _ word: String) -> Bool {
        let front = front.lowercased(), word = word.lowercased()
        guard let first = word.first, let last = front.last, front.allSatisfy(\.isLetter), word.count > 2, first != last else { return false }
        let rest = String(word.dropFirst()), whole = front + String(first)
        guard rest.first != first, WordLists.shared.isInUse(whole) || smallWords.contains(whole) else { return false }
        guard isAWord(front) else { return WordLists.shared.isInUse(rest) }
        // ("a nwe phone" is a new one. But "the nwe" may be "then we")
        if front != "the", hasSwappedLetters(word, of: "new") { return false }
        return smallWords.contains(rest) && !smallWords.contains { lacksALetter(word, of: $0) || hasSwappedLetters(word, of: $0) }
    }

    /// Whether `word` is the second half of one that was broken at the end of a line where it was copied from, hyphen and all: "im- portant". By itself it
    /// looks like a slip of the whole word, and "im- important" would come of it. The check of the sentence puts the two together.
    static func isTheSecondHalf(_ word: String, behind front: String) -> Bool {
        guard front.hasSuffix("-") else { return false }
        let half = front.dropLast().reversed().prefix(while: \.isLetter).reversed()
        return !half.isEmpty && Lexicon.shared.isKnown(String(half).lowercased() + word.lowercased())
    }

    /// Whether the last letter of `word`, which no dictionary knows, belongs to the word behind it: "ont he", "ist he". (Where that is no
    /// word either, each of them is put right by itself: "allt hese".)
    static func hasALetterOfTheNext(_ word: String, behind: String) -> Bool {
        let word = word.lowercased(), next = behind.lowercased().prefix { $0.isLetter }
        guard let last = word.last, next.first != last, isAWord(String(next)) else { return false }
        return smallWords.contains(String(word.dropLast())) && smallWords.contains(String(last) + next)
    }

    /// The same where nothing stands behind it yet: a small word and a "t". The next one may be "he", "his" or "hat".
    static func mayHaveALetterOfTheNext(_ word: String) -> Bool {
        let word = word.lowercased()
        return word.count > 2 && word.last == "t" && word.dropLast().last != "t" && smallWords.contains(String(word.dropLast()))
    }

    private static func lacksALetter(_ word: String, of whole: String) -> Bool {
        whole.count == word.count + 1 && whole.indices.contains { whole[..<$0] + whole[whole.index(after: $0)...] == word }
    }

    private static func hasSwappedLetters(_ word: String, of whole: String) -> Bool {
        let differ = zip(word, whole).enumerated().filter { $0.element.0 != $0.element.1 }
        return word.count == whole.count && differ.count == 2 && differ[1].offset == differ[0].offset + 1
            && differ[0].element.0 == differ[1].element.1 && differ[0].element.1 == differ[1].element.0
    }

    private static func isAWord(_ word: String) -> Bool { smallWords.contains(word) || Lexicon.shared.isKnown(word) }
}
