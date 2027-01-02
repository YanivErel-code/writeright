import Foundation

/// The check by confidence (GrammarGuardConfidence.swift) for a text of one word, and for a line of a few: what people write in a chat.
///
/// The limits of `Thresholds.table` were made from lines of ten words on average. A chat has one to four, and two things are different there:
///
///   ONE WORD     "tommorow". Nothing beside it says that it is no name, and it may stand in a field for names, for a search or for a login.
///                So only a word that no dictionary has is put right, by one other word that is a single slip away, and the model has to be as
///                sure as `Thresholds.alone` says. ("buildbox" is not made into "build box", nor "Solveig" into "Solving".) Nor is a login:
///                a word with an initial in front ("wsmith", "lcook") is not even asked about, and no word comes in that only lacks
///                the letter at the edge ("johnb"), nor one for so few letters ("timw").
///   A FEW WORDS  "see you than". Few words are less to go by, and the model is less sure of the same repair. Where its replies to short
///                lines carry a lower limit, it stands in `Thresholds.short`.
extension GrammarGuard {
    static let mostWordsOfAShortLine = 4

    /// The text is one word, in small letters or with a capital in front, no dictionary has it, and it is not built like a login.
    static func isOneUnknownWord(_ tokens: [Token], protectedWords: Set<String>) -> Bool {
        guard tokens.count == 1, let token = tokens.first, token.core.count >= lettersOfAShortWord, token.core.allSatisfy(\.isLetter), isPlainWord(token.core),
              // (a word with a capital inside is a code there)
              !isProtected(token, protectedWords: protectedWords)
        else { return false }
        return !isAWordOfItsOwn(token) && !isAnInitialAndAWord(token.lower)
    }

    /// "wsmith", "lcook", "whill": so the most usual logins are made, and the model takes the initial for a slip ("look", "will"). Not where the
    /// rest is nothing but a name: "agian" is no login of somebody called Gian.
    static func isAnInitialAndAWord(_ typed: String) -> Bool {
        typed.count > lettersOfAShortWord && Lexicon.shared.isKnown(String(typed.dropFirst()))
    }

    /// How sure the model has to be to put another word in the place of the only one there is.
    static func limitForOneWord(_ changeClass: ChangeClass, _ reach: Reach?, _ thresholds: Thresholds) -> Double {
        guard let reach, [.sameWord, .oneSlip, .nearest].contains(reach) else { return Thresholds.never }
        let usual = thresholds[changeClass, reach]
        // (the nearest spelling is the spell checker's word, whatever the model thought of)
        return reach == .nearest ? usual : max(usual, thresholds.alone)
    }

    /// How sure the model had to be of a change in this text (`DebugCheck`). Nil where that does not count.
    static func limit(for change: Change, in text: String, personalDictionary: Set<String>, _ thresholds: Thresholds) -> Double? {
        guard let changeClass = change.changeClass else { return nil }
        if change.reason == .missingSpace, changeClass == .split { return sureOfASpace }
        let tokens = tokenize(text), limits = thresholds.forAText(ofWords: tokens.count)
        return isOneUnknownWord(tokens, protectedWords: Set(personalDictionary.map { $0.lowercased() }))
            ? limitForOneWord(changeClass, change.reach, limits) : limits[changeClass, change.reach]
    }

    /// "yeahh", "heyyy", "soo": drawn out as it is said, on purpose. ("beautifull" is not: nobody says it longer for that.)
    static func isDrawnOut(_ typed: String) -> Bool {
        guard let last = typed.last else { return false }
        var word = typed[...]
        while word.count > 2, word.dropLast().last == last {
            word.removeLast()
            if GrammarGuardData.saidLonger.contains(String(word)) { return true }
        }
        return false
    }
}

extension GrammarGuard.Thresholds {
    /// The limits for a text of so many words.
    func forAText(ofWords count: Int) -> Self {
        guard count <= GrammarGuard.mostWordsOfAShortLine, !short.isEmpty else { return self }
        var limits = self
        for (changeClass, own) in short {
            limits.table[changeClass, default: own].usual = own.usual
            limits.table[changeClass]?.byReach.merge(own.byReach) { $1 }
        }
        return limits
    }
}
