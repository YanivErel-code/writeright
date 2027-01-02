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
    /// For two words everybody mixes up ("to" and "too", "hole" and "whole") and for "a" and "an". Where a model has none of its own, they are held to the
    /// limit of their kind.
    var mixedUp: Limits?

    func allow(_ piece: SentencePiece, at moment: SentenceByItself.Moment) -> Bool {
        guard !piece.changes.isEmpty, piece.changes.contains(where: { $0.changeClass != .capital }) else { return false }
        let isSlipped = piece.isASlippedSpace
        return piece.changes.allSatisfy { change in
            if change.changeClass == .capital { return true }
            guard let sure = change.confidence, let needed = needs(change, in: piece, at: moment) else { return false }
            // (last, because it asks the dictionary)
            return sure >= needed && (isSlipped || !Self.mayTakeAName(change))
        }
    }

    /// How sure the model has to be of `piece` for it to go in now. Nil where it never does, however sure the model is.
    func needs(_ piece: SentencePiece, at moment: SentenceByItself.Moment) -> Double? {
        let all = piece.changes.filter { $0.changeClass != .capital }.map { needs($0, in: piece, at: moment) }
        return all.contains(nil) ? nil : all.compactMap { $0 }.max()
    }

    private func needs(_ change: GrammarGuard.Change, in piece: SentencePiece, at moment: SentenceByItself.Moment) -> Double? {
        let isSlipped = piece.isASlippedSpace
        guard let kind = change.changeClass,
              let limits = isSlipped ? slippedSpace ?? limits[kind] : Self.areOftenMixedUp(change) ? mixedUp ?? limits[kind] : limits[kind],
              isSlipped || !Self.addsOrRemovesAWord(change), isSlipped && piece.hasTheSameLetters || !Self.turnsTheMeaning(change)
        else { return nil }
        let needed = switch moment {
        case .beforeReturn: limits.beforeReturn
        case .betweenWords: piece.wordsBehind == 0 ? limits.atOnce : piece.wordsBehind == 1 ? limits.oneBehind : limits.later
        }
        return needed > 1 ? nil : needed
    }

    private static func areOftenMixedUp(_ change: GrammarGuard.Change) -> Bool {
        guard change.changeClass == .meaningTurner || change.changeClass == .otherWord else { return false }
        return change.reach == .mixedUp || Set(words(change.from) + words(change.to)) == ["a", "an"]
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").split(separator: " ").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".,!?;:")) }
    }

    /// "can" -> "can I". Only a word written as two, two written as one, and an apostrophe leave the words what they are.
    static func addsOrRemovesAWord(_ change: GrammarGuard.Change) -> Bool {
        guard let kind = change.changeClass, ![.joined, .split, .apostrophe].contains(kind) else { return false }
        return words(change.from).count != words(change.to).count
    }

    /// "i told lou it is late" -> "I told you it is late", and the message speaks of somebody else. A name typed small is never taken for a word
    /// that says who, how many, which way or no, however sure the model is: the sentence reads as well with that as with the name. Names are
    /// what the dictionary has with a capital only, and what our lists know. No list has all of them, so a word that nobody knows has to be a
    /// clear slip of the new one as well ("yuo", "mw"), and so has a word that says nothing of the kind, for one that says who ("per" -> "her").
    static func mayTakeAName(_ change: GrammarGuard.Change) -> Bool {
        let data = GrammarGuardData.self, lexicon = Lexicon.shared
        let typed = words(change.from), meant = words(change.to)
        let comingIn = meant.filter { !typed.contains($0) && GrammarGuard.turnsTheMeaning($0) }
        guard !comingIn.isEmpty else { return false }
        return typed.contains { word in
            // (One letter is no name. And "ive" is "I've", whoever is called that)
            guard word.count > 1, !meant.contains(word), data.contractionsWithoutApostrophe[word] != meant.joined(separator: " ") else { return false }
            if isAName(word) { return true }
            // The same letters: "iwant" -> "I want"
            if typed.joined() == meant.joined() || comingIn.contains(where: { isAClearSlip(word, of: $0) }) { return false }
            return !lexicon.isKnown(word) || !GrammarGuard.turnsTheMeaning(word) && comingIn.contains { data.whoItIs[String($0.prefix { $0 != "'" })] != nil }
        }
    }

    /// The same for one word that no dictionary knows, when it was finished or a word or two later: "i told kyu" is not "I told you". Only for
    /// a word that says who, and a letter too many is a slip there as well ("youe"), and in a longer word
    /// the key next to its first letter ("rhey").
    static func mayBeSomebody(_ typed: String, insteadOf meant: String) -> Bool {
        let typed = typed.lowercased(), meant = meant.lowercased()
        guard GrammarGuardData.whoItIs[String(meant.prefix { $0 != "'" })] != nil, typed.filter({ $0 != "'" }) != meant.filter({ $0 != "'" }) else { return false }
        let isASlip = Slip.cost(typed: typed, meant: meant) <= (typed.count > 3 ? Slip.neighbourKey + Slip.firstLetter : Slip.tooMany)
        return isAName(typed) || !isASlip && !isAClearSlip(typed, of: meant)
    }

    private static func isAName(_ word: String) -> Bool {
        let owner = word.hasSuffix("'s") ? String(word.dropLast(2)) : word
        return GrammarGuardData.givenNamesThatAreWords.contains(owner) || GrammarGuardData.moreGivenNames.contains(owner) || CompanyNames.isUnlikeAnyWord(owner)
            || owner.count > 2 && !Lexicon.shared.isKnown(owner) && Lexicon.shared.inDictionary(GrammarGuard.capitalisingFirstLetter(owner))
    }

    /// Letters swapped, doubled or left out, and a key next to the right one. Not a letter too many, nor another one from elsewhere.
    private static func isAClearSlip(_ typed: String, of meant: String) -> Bool {
        Slip.cost(typed: typed, meant: meant) <= Slip.neighbourKey
            || typed.count == meant.count && typed.sorted() == meant.sorted() && FastTypoCorrector.damerauLevenshteinDistance(typed, meant) == 1
    }

    /// Yes for no, somebody else, another number, where what was typed is a word people use: then the person decides, however sure the model
    /// is. (The shield of the check, `GrammarGuard.shield`, lets through what is one slip away: "now" for "not". An offer may say so.) The
    /// dictionary alone does not make it one: it knows "sot" as well.
    static func turnsTheMeaning(_ change: GrammarGuard.Change) -> Bool {
        let data = GrammarGuardData.self
        let typed = words(change.from), meant = words(change.to)
        guard typed.isEmpty || typed.contains(where: { WordLists.shared.isInUse($0) || GrammarGuard.saysNo($0) }) else { return false }
        if typed.contains(where: GrammarGuard.saysNo) != meant.contains(where: GrammarGuard.saysNo) { return true }
        let number = { (words: [String]) in words.compactMap { data.valueOfANumber[$0] } }
        if number(typed) != number(meant) { return true }
        let who = { (words: [String]) in Set(words.compactMap { word in data.whoItIs[String(word.prefix { $0 != "'" })] }) }
        return !who(typed).isEmpty && !who(meant).isEmpty && who(typed) != who(meant)
    }

    private static let never = 2.0

    // The table belongs to the model file (`MeasuredModel`). For another file it is made again, with
    //
    //     scripts/fit_sure_fixes/fit.sh <model.gguf> <llama-server> <lines to fit on.jsonl> <other lines.jsonl>
    //
    // which types the lines, asks the model at every moment the app would ask it, and prints the table to put here. The bar: of what goes in
    // by itself at least 20 right for each wrong one, and at most 1 in 500 right lines changed, on lines the table was not fitted on.
    // A kind that is missing did not meet it. With the first of the models here: the forms of words ("question" > "questions"), words that are added or
    // removed, and another word with a meaning of its own ("levee" > "level"). Capitals and punctuation at the ends of
    // a sentence are not pieces at all (`SentencePiece`). Nothing goes in with no word behind it yet: then the sentence can still go on in
    // too many ways.
    //
    // Fitted on 5,645 lines people typed to chat assistants. On 2,097 others, 899 of them right as typed: 91 right and 2 wrong, no right line
    // changed. (Added and removed words met the bar where the table was fitted, and on the others, 24 to 3, they did not: they were taken out
    // only then, so these figures are a little kind.)
    //
    // Slipped spaces are rare there, so 720 lines got one put into them, 360 to fit on and 360 others: 59 right and 1 wrong,
    // and 63 and 0. Down to 0.85 only right ones come in and no right line of all is changed; the next wrong one is at 0.75.

    static let compactReader = SureFixes(limits: [
        .unknownToKnown: Limits(never, 0.9979, 0.997, beforeReturn: 0.9979),
        .apostrophe: Limits(never, 0.9979, 0.997, beforeReturn: 0.9979),
        .joined: Limits(never, 0.9979, 0.997, beforeReturn: 0.9979),
        .split: Limits(never, 0.9979, 0.997, beforeReturn: 0.9979),
        .meaningTurner: Limits(never, 0.9965, 0.995, beforeReturn: 0.9965),
    ], slippedSpace: Limits(never, 0.85, 0.85, beforeReturn: 0.8725))

    // For the model after it, fitted on 6,435 such lines. On 2,097 others, 908 of them right as typed: 117 right and 2 wrong, one right line changed
    // (the model before with its table: 96, 4 and none). Slipped spaces again in 720 lines, half to fit on and half others.
    //
    // Words that say who, how many, which way or no have half the doubt the fitting gave them: with 0.985 "is sho coming with us" became "is she
    // coming with us" by itself. Another word with a meaning of its own did not meet the bar with this model either (3 of 908 right lines changed).
    // The form of a word did, where the model is next to certain.
    //
    // Two words everybody mixes up, and "a" and "an", are another matter: nobody means the one that was typed, and the model is right about them long before
    // it is that sure. With the limit here 37 right ones and no wrong one went in on the lines the table was fitted on, and 41 and 1 on the others, one right
    // line in 908. Of 10,283 lines with names, logins and marks none was touched.
    static let compactReader3 = SureFixes(limits: [
        .unknownToKnown: Limits(never, 0.993, 0.99, beforeReturn: 0.993),
        .apostrophe: Limits(never, 0.993, 0.99, beforeReturn: 0.993),
        .joined: Limits(never, 0.993, 0.99, beforeReturn: 0.993),
        .split: Limits(never, 0.993, 0.99, beforeReturn: 0.993),
        .meaningTurner: Limits(never, 0.99475, 0.9925, beforeReturn: 0.99475),
        .wordForm: Limits(never, 0.99965, 0.9995, beforeReturn: 0.99965),
    ], slippedSpace: Limits(never, 0.96, 0.96, beforeReturn: 0.966), mixedUp: Limits(never, 0.9895, 0.985, beforeReturn: 0.9895))
}
