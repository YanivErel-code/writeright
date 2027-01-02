import Foundation

/// One repair out of the suggestion for a sentence: the words as they were typed, and what they become.
///
/// A suggestion is for a whole sentence, and it is offered as a whole. What goes in by itself (`SentenceByItself`) is decided piece by piece:
/// the model can be certain of one word and only guess at another. Changes that are right only together (`GrammarGuard.Change.group`: "doe snot" ->
/// "does not") are one piece. Capitals at the start of a sentence and the mark at its end are style and belong to no piece.
public struct SentencePiece: Equatable, Sendable {
    /// Where it stands in the text that was checked, in characters.
    public let place: Range<Int>
    public let typed: String
    public let meant: String
    /// What it is made of.
    let changes: [GrammarGuard.Change]
    /// How many words stood behind it when the model read the text.
    let wordsBehind: Int
    /// The word in front of it, in small letters, empty at the start of the text.
    let wordInFront: String

    /// The space between two words was hit a letter too early or too late ("wa slate" -> "was late"), with at most one letter wrong besides
    /// ("wa sot" -> "was not"). Two words that are both off by this are no accident, so the model need not be as sure as elsewhere. Where a
    /// third word is in it, the letter may be one of that: "its fo rthe" is not "it for the".
    var isASlippedSpace: Bool {
        let typed = Self.words(typed), meant = Self.words(meant)
        guard typed.count > 1, typed.count == meant.count, typed.map(\.count) != meant.map(\.count), typed[0] != meant[0], typed.last != meant.last else { return false }
        return FastTypoCorrector.damerauLevenshteinDistance(typed.joined(), meant.joined()) <= (typed.count == 2 ? 1 : 0)
    }

    /// Only the spaces are others: then the letters say what was meant, also where that is a "not" ("doe snot").
    var hasTheSameLetters: Bool { Self.words(typed).joined() == Self.words(meant).joined() }

    private static func words(_ text: String) -> [String] { text.lowercased().split(separator: " ").map(String.init) }

    /// The pieces of a suggestion, in the order of the text. Empty where they do not add up to what is offered: then nobody knows which
    /// of them did what.
    static func pieces(of result: GrammarCheckResult) -> [SentencePiece] {
        let tokens = GrammarGuard.tokenize(result.original)
        let kept = result.changes.filter { $0.kept && $0.place != nil && $0.changeClass != .punctuation && $0.reason != .sentenceCapital }
        guard !kept.isEmpty, kept.allSatisfy({ (0...tokens.count).contains($0.place!) }) else { return [] }

        // A capital belongs to what else happens to its word
        let repairs = kept.filter { $0.changeClass != .capital }, capitals = kept.filter { $0.changeClass == .capital }
        var groups: [[GrammarGuard.Change]] = []
        var byNumber: [Int: Int] = [:]
        for change in repairs {
            if let number = change.group, let known = byNumber[number] {
                groups[known].append(change)
            } else {
                if let number = change.group { byNumber[number] = groups.count }
                groups.append([change])
            }
        }
        for capital in capitals {
            if let k = groups.firstIndex(where: { $0.contains { $0.place == capital.place && !$0.from.isEmpty } }) { groups[k].append(capital) } else { groups.append([capital]) }
        }

        // Two that reach into the same word are one
        var parts = groups.compactMap { Part($0, in: tokens) }.sorted { $0.words.lowerBound < $1.words.lowerBound }
        guard parts.count == groups.count else { return [] }
        for k in parts.indices.dropFirst().reversed() where parts[k].words.lowerBound < parts[k - 1].words.upperBound {
            parts[k - 1].take(parts.remove(at: k))
        }

        var starts: [Int] = [], length = 0
        for token in tokens {
            starts.append(length + token.gap.count)
            length += token.gap.count + token.text.count
        }
        let pieces = parts.map { part -> SentencePiece in
            let first = part.words.lowerBound, last = part.words.upperBound - 1, start = starts[first]
            let typed = tokens[part.words].enumerated().map { ($0.offset == 0 ? "" : $0.element.gap) + $0.element.text }.joined()
            return SentencePiece(
                place: start..<(starts[last] + tokens[last].text.count), typed: typed, meant: part.written(in: tokens), changes: part.changes,
                wordsBehind: tokens.count - part.changed.upperBound, wordInFront: first > 0 ? tokens[first - 1].lower : ""
            )
        }
        let together = text(result.original, with: pieces)
        func words(_ text: String) -> [String] { GrammarGuard.tokenize(text).map(\.lower) }
        return words(together) == words(result.corrected) ? pieces.filter { $0.typed != $0.meant } : []
    }

    /// `text` with these pieces in it. They are in its order and do not overlap.
    static func text(_ text: String, with pieces: [SentencePiece]) -> String {
        var characters = Array(text)
        for piece in pieces.reversed() { characters.replaceSubrange(piece.place, with: Array(piece.meant)) }
        return String(characters)
    }

    /// The words some changes are about.
    private struct Part {
        /// Those that are typed anew. Beside a word that comes or goes, the one in front of it is among them, so that there is something to show.
        private(set) var words: Range<Int>
        /// Those that change. Empty for a word that only comes in.
        private(set) var changed: Range<Int>
        private(set) var changes: [GrammarGuard.Change]

        init?(_ changes: [GrammarGuard.Change], in tokens: [GrammarGuard.Token]) {
            self.changes = changes
            let spans = changes.map { change -> Range<Int> in
                let place = change.place!
                return change.from.isEmpty ? place..<place : place..<(place + (change.changeClass == .joined || change.from.contains(where: \.isWhitespace) ? 2 : 1))
            }
            changed = spans.map(\.lowerBound).min()!..<spans.map(\.upperBound).max()!
            words = changed
            let comesOrGoesInFront = changes.contains { ($0.from.isEmpty || $0.to.isEmpty) && $0.place == changed.lowerBound }
            if comesOrGoesInFront, changed.lowerBound > 0 { words = (changed.lowerBound - 1)..<changed.upperBound }
            if words.isEmpty || words.allSatisfy({ k in changes.contains { $0.place == k && !$0.from.isEmpty && $0.to.isEmpty } }) { words = words.lowerBound..<(words.upperBound + 1) }
            guard words.upperBound <= tokens.count, changed.upperBound <= tokens.count else { return nil }
            // "Is raining" -> "It is raining": the capital would have to move as well
            if changed.lowerBound == 0, comesOrGoesInFront, tokens[0].core.first?.isUppercase == true { return nil }
        }

        mutating func take(_ other: Part) {
            words = words.lowerBound..<max(words.upperBound, other.words.upperBound)
            changed = min(changed.lowerBound, other.changed.lowerBound)..<max(changed.upperBound, other.changed.upperBound)
            changes += other.changes
        }

        func written(in tokens: [GrammarGuard.Token]) -> String {
            var text = ""
            func add(_ word: String, _ gap: String) { text += (text.isEmpty ? "" : gap) + word }
            var k = words.lowerBound
            while k <= words.upperBound {
                for change in changes where change.from.isEmpty && change.place == k { add(change.to, " ") }
                guard k < words.upperBound else { break }
                let token = tokens[k], gap = k == words.lowerBound ? " " : token.gap
                let here = changes.filter { $0.place == k && !$0.from.isEmpty }
                let word = here.first { $0.changeClass != .capital }, capital = here.first { $0.changeClass == .capital }
                if let word, word.to.isEmpty {
                    k += 1
                    continue
                }
                var core = word?.to ?? token.core
                if let capital, core.lowercased().hasPrefix(capital.to.lowercased()) { core = capital.to + core.dropFirst(capital.to.count) }
                let isOfTwo = word.map { $0.changeClass == .joined || $0.from.contains(where: \.isWhitespace) } ?? false
                let last = isOfTwo && k + 1 < tokens.count ? tokens[k + 1] : token
                add(word == nil && capital == nil ? token.text : token.lead + core + last.trail, gap)
                k += isOfTwo ? 2 : 1
            }
            return text
        }
    }
}
