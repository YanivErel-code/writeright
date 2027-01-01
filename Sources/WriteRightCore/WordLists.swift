import Foundation
import NaturalLanguage

/// Two lists of English words that come with macOS and have nothing to do with its spell checker.
///
/// The spell checker takes some strings for words that are none: of 1,500 made of four consonants each it accepted 25, and of
/// longer ones about one in a thousand. Its list for a misspelt word is made by trying out spellings, so such strings get into it
/// ("overexubernt" for "overexuberant"), and into the same list on one day and not on the next. Whoever offers a word of that list
/// needs somebody else who knows it.
final class WordLists: @unchecked Sendable {
    static let shared = WordLists()

    private let lock = NSLock()
    /// The words macOS has a meaning for: 57,000 that are in use today, forms included ("website", "headcount", "lanterns"), and no
    /// names. It is loaded in about 12 ms, when it is first asked, and a question takes some 0.04 ms.
    private lazy var meanings = NLEmbedding.wordEmbedding(for: .english)
    /// Webster's dictionary of 1934, which every Mac has: 236,000 words, most of them rare, each in one form only. (Not read
    /// into memory: a question looks at some twenty places of the file.)
    private lazy var webster = try? Data(contentsOf: URL(fileURLWithPath: "/usr/share/dict/words"), options: .alwaysMapped)

    /// A word people use. False for every word when macOS has no such list.
    func isInUse(_ word: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return meanings?.contains(word) == true
    }

    /// A word of the old dictionary, or several of the thing it names: "acidemia", "mandolins".
    func isInWebster(_ word: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return find(word) || word.hasSuffix("s") && find(String(word.dropLast()))
    }

    /// The file has one word a line, in the order of the alphabet with capitals and small letters mixed. ("Pliers" stands in
    /// the wrong place, and is not found.)
    private func find(_ word: String) -> Bool {
        guard let webster, !word.isEmpty, word.utf8.allSatisfy({ (97...122).contains($0) }) else { return false }
        let wanted = Array(word.utf8), newline = UInt8(ascii: "\n")
        // The word is in a line that starts in low..<high
        var low = webster.startIndex, high = webster.endIndex
        while low < high {
            var start = low + (high - low) / 2
            while start > low, webster[start - 1] != newline { start -= 1 }
            let end = webster[start...].firstIndex(of: newline) ?? webster.endIndex
            // (a capital and its small letter are 32 apart)
            let found = webster[start..<end].map { (65...90).contains($0) ? $0 + 32 : $0 }
            if found == wanted { return true }
            if found.lexicographicallyPrecedes(wanted) { low = min(end + 1, high) } else { high = start }
        }
        return false
    }
}
