import Foundation
@testable import WriteRightCore

/// Stands in for a model that says how sure it was: sure of everything but `doubts`, which holds a word, a mark, "\n" (a line
/// break) or "" (the end of the text), and how likely it was.
enum SureModel {
    static func confidence(in reply: String, _ doubts: [String: Double] = [:], of everything: Double = 1) -> ReplyConfidence? {
        func piece(_ text: String, _ key: String) -> ReplyConfidence.Piece { .init(text: text, logprob: log(doubts[key] ?? everything)) }
        var pieces: [ReplyConfidence.Piece] = []
        for token in GrammarGuard.tokenize(reply) {
            // A line break or several spaces are a piece of their own. A single space belongs to the word behind it
            let isAlone = token.gap.count > 1 || token.gap.contains(where: \.isNewline)
            if isAlone { pieces.append(piece(token.gap, "\n")) }
            pieces.append(piece((isAlone ? "" : token.gap) + token.lead + token.core, token.core))
            if !token.trail.isEmpty { pieces.append(piece(token.trail, token.trail)) }
        }
        return ReplyConfidence(pieces: pieces + [piece("", "")], text: reply)
    }

    static func review(
        _ typed: String, _ reply: String, _ doubts: [String: Double] = [:], of everything: Double = 1, words: Set<String> = [],
        thresholds: GrammarGuard.Thresholds = .standard
    ) -> GrammarGuard.Review {
        GrammarGuard.review(
            original: typed, proposed: reply, personalDictionary: words, latitude: .byConfidence, dictionaryQuestions: nil,
            confidence: confidence(in: reply, doubts, of: everything), thresholds: thresholds
        )
    }
}
