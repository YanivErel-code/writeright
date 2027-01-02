import Foundation
@testable import WriteRightCore

/// Stands in for a model that says how sure it was: sure of everything but `doubts`, which holds a word, a mark, "\n" (a line
/// break) or "" (the end of the text), and how likely it was.
enum SureModel {
    static func confidence(in reply: String, _ doubts: [String: Double] = [:], of everything: Double = 1) -> ReplyConfidence? {
        ReplyConfidence(pieces: pieces(of: reply, doubts, of: everything), text: reply)
    }

    static func pieces(of reply: String, _ doubts: [String: Double], of everything: Double = 1) -> [ReplyConfidence.Piece] {
        func piece(_ text: String, _ key: String) -> ReplyConfidence.Piece { .init(text: text, logprob: log(doubts[key] ?? everything)) }
        var pieces: [ReplyConfidence.Piece] = []
        for token in GrammarGuard.tokenize(reply) {
            // A line break or several spaces are a piece of their own. A single space belongs to the word behind it
            let isAlone = token.gap.count > 1 || token.gap.contains(where: \.isNewline)
            if isAlone { pieces.append(piece(token.gap, "\n")) }
            pieces.append(piece((isAlone ? "" : token.gap) + token.lead + token.core, token.core))
            if !token.trail.isEmpty { pieces.append(piece(token.trail, token.trail)) }
        }
        return pieces + [piece("", "")]
    }

    /// The limits a text is held to: a line of a few words has some of its own.
    static func limits(for text: String, of model: MeasuredModel = .newest) -> GrammarGuard.Thresholds {
        model.thresholds.forAText(ofWords: GrammarGuard.tokenize(text).count)
    }

    static func review(
        _ typed: String, _ reply: String, _ doubts: [String: Double] = [:], of everything: Double = 1, words: Set<String> = [],
        thresholds: GrammarGuard.Thresholds = MeasuredModel.newest.thresholds
    ) -> GrammarGuard.Review {
        GrammarGuard.review(
            original: typed, proposed: reply, personalDictionary: words, confidence: confidence(in: reply, doubts, of: everything), thresholds: thresholds
        )
    }
}
