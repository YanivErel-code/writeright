import Foundation

/// How sure a model has to be of a piece of its suggestion before that goes in without being asked (`SentenceByItself`).
///
/// An offer may be wrong now and then: the person looks at it. What goes in by itself is seen by nobody who types fast. So there is a limit
/// for each kind of change, higher than the one for an offer, and it depends on how much stood behind the word when the model read
/// it: "the key it" can go on in many ways, "the key it not in" in one.
public struct SureFixes: Equatable, Sendable {
    /// For one kind of change. Above 1 is never.
    struct Limits: Equatable, Sendable {
        /// With nothing behind it yet, with one word, and with more.
        let atOnce: Double, oneBehind: Double, later: Double
        /// For a line that is about to be sent.
        let beforeReturn: Double

        init(_ atOnce: Double, _ oneBehind: Double, _ later: Double, beforeReturn: Double) {
            self.atOnce = atOnce
            self.oneBehind = oneBehind
            self.later = later
            self.beforeReturn = beforeReturn
        }
    }

    /// A kind that is not here is never put in.
    let limits: [GrammarGuard.ChangeClass: Limits]
    /// For two words with the space between them in the wrong place, whatever kinds of change the check makes of it.
    var slippedSpace: Limits?

    func allow(_ piece: SentencePiece, at moment: SentenceByItself.Moment) -> Bool {
        guard !piece.changes.isEmpty, piece.changes.contains(where: { $0.changeClass != .capital }) else { return false }
        let isSlipped = piece.isASlippedSpace, lettersSayIt = isSlipped && piece.hasTheSameLetters
        return piece.changes.allSatisfy { change in
            if change.changeClass == .capital { return true }
            guard let kind = change.changeClass, let limits = isSlipped ? slippedSpace ?? limits[kind] : limits[kind], let sure = change.confidence,
                  lettersSayIt || !Self.turnsTheMeaning(change)
            else { return false }
            switch moment {
            case .beforeReturn: return sure >= limits.beforeReturn
            case .betweenWords: return sure >= (piece.wordsBehind == 0 ? limits.atOnce : piece.wordsBehind == 1 ? limits.oneBehind : limits.later)
            }
        }
    }

    /// Yes for no, somebody else, another number, where what was typed is a word people use: then the person decides, however sure the model
    /// is. (The shield of the check, `GrammarGuard.shield`, lets through what is one slip away: "now" for "not". An offer may say so.) The
    /// dictionary alone does not make it one: it knows "sot" as well.
    static func turnsTheMeaning(_ change: GrammarGuard.Change) -> Bool {
        let data = GrammarGuardData.self
        func words(_ text: String) -> [String] { text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").split(separator: " ").map(String.init) }
        let typed = words(change.from), meant = words(change.to)
        guard typed.isEmpty || typed.contains(where: { WordLists.shared.isInUse($0) || GrammarGuard.saysNo($0) }) else { return false }
        if typed.contains(where: GrammarGuard.saysNo) != meant.contains(where: GrammarGuard.saysNo) { return true }
        let number = { (words: [String]) in words.compactMap { data.valueOfANumber[$0] } }
        if number(typed) != number(meant) { return true }
        let who = { (words: [String]) in Set(words.compactMap { word in data.whoItIs[String(word.prefix { $0 != "'" })] }) }
        return !who(typed).isEmpty && !who(meant).isEmpty && who(typed) != who(meant)
    }

    private static let never = 2.0

    // The two tables belong to the two model files (`MeasuredModel`). For another file they are made again, with
    //
    //     scripts/fit_sure_fixes/fit.sh <model.gguf> <compact|large> <llama-server> <lines to fit on.jsonl> <other lines.jsonl>
    //
    // which types the lines, asks the model at every moment the app would ask it, and prints the table to put here. The bar: of what goes in
    // by itself at least 20 right for each wrong one, and at most 1 in 500 right lines changed, on lines the table was not fitted on.
    // A kind that is missing did not meet it: with both models the forms of words ("question" > "questions") and words that are added or
    // removed, with the smaller one another word with a meaning of its own as well ("levee" > "level"). Capitals and punctuation at the ends of
    // a sentence are not pieces at all (`SentencePiece`). Nothing goes in with no word behind it yet: then the sentence can still go on in
    // too many ways.
    //
    // Fitted on 5,645 lines (the larger model: 4,280) people typed to chat assistants. On 2,097 others, 899 and 914 of them right as typed:
    // the smaller one 96 right and 4 wrong, no right line changed; the larger one 166 and 3, and 1. (Added and removed words met the bar where
    // the smaller one was fitted, and on the others, 24 to 3, they did not: they were taken out only then, so the 96 and 4 are a little kind.)

    static let compactReader = SureFixes(limits: [
        .unknownToKnown: Limits(never, 0.9979, 0.997, beforeReturn: 0.9979),
        .apostrophe: Limits(never, 0.9979, 0.997, beforeReturn: 0.9979),
        .joined: Limits(never, 0.9979, 0.997, beforeReturn: 0.9979),
        .split: Limits(never, 0.9979, 0.997, beforeReturn: 0.9979),
        .meaningTurner: Limits(never, 0.9965, 0.995, beforeReturn: 0.9965),
    ], slippedSpace: Limits(never, 0.9, 0.9, beforeReturn: 0.93))

    static let largeReader = SureFixes(limits: [
        .unknownToKnown: Limits(never, 0.993, 0.99, beforeReturn: 0.993),
        .apostrophe: Limits(never, 0.993, 0.99, beforeReturn: 0.993),
        .joined: Limits(never, 0.993, 0.99, beforeReturn: 0.993),
        .split: Limits(never, 0.993, 0.99, beforeReturn: 0.993),
        .meaningTurner: Limits(never, 0.9993, 0.999, beforeReturn: 0.9993),
        .otherWord: Limits(never, 0.99965, 0.9995, beforeReturn: 0.99965),
    ], slippedSpace: Limits(never, 0.925, 0.925, beforeReturn: 0.9475))
}
