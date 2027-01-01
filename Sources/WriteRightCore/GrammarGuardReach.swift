import Foundation

/// How far a word that comes in is from the one that was typed, for the check by confidence
/// (GrammarGuardConfidence.swift).
///
/// A model that is sure of itself is nearly always right about a word one slip away, and as often wrong as right
/// about one that shares three letters with what was typed: there it has put a word it knows in the place of one it
/// does not. So a class of changes may have a limit for each reach (`Thresholds`).
///
/// The spell checker is the second opinion. It does not read the sentence, but its list for a misspelt word goes by the
/// letters alone: a word of the model that stands in the front of it is a repair ("rinosseros" -> "rhinoceros"), and one
/// that does not may be an invention ("cucumbre" -> "cabbage", where the list has "cucumber"). Alone it is not to be
/// believed: some strings in it are no words, and not the same ones every day (`WordLists`). The list takes about 10 ms.
/// It is asked for only when a word nobody knows becomes one that is not near, and as often as one review may
/// (`suggestionListsForOneReview`).
extension GrammarGuard {
    /// Counted in slips of the finger: a letter too many, one left out, a wrong one, two that changed places.
    public enum Reach: String, CaseIterable, Sendable {
        /// Another form of the same word ("go" -> "went", "smooth" -> "smoothly"), of a number too ("five" -> "fifth"), a contraction, the writer's own letters with the space in
        /// its place ("fi xit" -> "fix it"): the letters say nothing about how far it is.
        case sameWord
        /// Or two words everybody mixes up: "there" -> "their".
        case oneSlip
        /// One slip, and the new word stands whole in the typed one: only the letter at its edge goes, "xlamp" -> "lamp". A word in no
        /// dictionary that looks so is as often the name of a thing, a word of another language or one the dictionary lacks, and the
        /// model takes it for the word it knows. Where it was 0.35 to 0.9 sure, in some 8,200 lines people typed, it was right 3 times and
        /// wrong 16 times about these, and nine times of ten about all other words one slip away. Only such a word has a limit of its own for it.
        case edgeSlip
        /// One slip, in a word of up to four letters that is in no dictionary: "blx", "kep", and not "tehm", which has every letter of "them". With so few letters another word is always
        /// near, and as often it is an abbreviation or a name. Less than 0.7 sure, in 7,371 lines people typed, the models were right 6
        /// times and wrong 16 times about these. Only such a word has a limit of its own for it.
        case shortWord
        case twoSlips
        /// In a long word (`lettersOfALongWord`). In a short one nothing would be left of it.
        case threeSlips
        /// Further than that.
        case further
        /// More than one slip, and the spell checker thinks of the same word.
        case listed
        /// The spell checker's word, in the place of the model's (`theNearest`).
        case nearest
    }

    /// Three slips leave enough of a word of so many letters, and one slip leaves no doubt which word it was.
    static let lettersOfALongWord = 8
    /// `Reach.shortWord`.
    static let lettersOfAShortWord = 4
    /// How much dearer (`Slip.cost`) every other word of the list has to be than the nearest one.
    static let clearlyDearer = 0.5

    /// By the letters alone.
    static func reach(from typed: String, to proposed: String) -> Reach {
        let data = GrammarGuardData.self, x = without("'", in: typed), y = without("'", in: proposed)
        if x == y || !Inflection.relations(from: typed, to: proposed).isEmpty { return .sameWord }
        if isTheSameWithLy(typed, proposed) || isTheSameWithLy(proposed, typed) { return .sameWord }
        if let value = data.valueOfANumber[typed], value == data.valueOfANumber[proposed] { return .sameWord }
        if data.confusablePartners[typed]?.contains(proposed) == true || data.soundAlike[typed]?.contains(proposed) == true { return .oneSlip }
        // (an apostrophe is no letter: "your" and "you're" are one slip apart)
        switch slips(from: x, to: y) {
        case ...1: return losesTheLetterAtItsEdge(x, as: y) ? .edgeSlip : .oneSlip
        case 2: return .twoSlips
        // "jgio" -> "how": hardly a letter of it is right, and every key lies beside the right one. Such words are rare. Two slips away
        // and further, a model that was 0.8 sure of one was right 19 times and never wrong in some 8,200 lines people typed
        case _ where Slip.handLayBeside(typed: x, meant: y): return .twoSlips
        case 3 where typed.count >= lettersOfALongWord: return .threeSlips
        default: return .further
        }
    }

    /// "smooth" and "smoothly", "happy" and "happily", "simple" and "simply", "magic" and "magically".
    private static func isTheSameWithLy(_ word: String, _ adverb: String) -> Bool {
        guard adverb.hasSuffix("y"), word.count >= 3 else { return false }
        return adverb == word + "ly" || word.hasSuffix("y") && adverb == word.dropLast() + "ily" || word.hasSuffix("le") && adverb == word.dropLast() + "y"
            || word.hasSuffix("ic") && adverb == word + "ally"
    }

    /// "xlamp" -> "lamp", "standups" -> "standup": the new word stands whole in the typed one.
    private static func losesTheLetterAtItsEdge(_ typed: String, as proposed: String) -> Bool {
        typed.count == proposed.count + 1 && (typed.hasPrefix(proposed) || typed.hasSuffix(proposed))
    }

    /// The fewest slips that make `typed` of `meant`. `FastTypoCorrector.damerauLevenshteinDistance` lets nothing come between two
    /// letters that changed places, and counts three for "byicle" and "bicycle": y and i the wrong way round, and a c left out.
    static func slips(from typed: String, to meant: String) -> Int {
        let x = Array(typed), y = Array(meant), most = x.count + y.count
        // d[i + 1][j + 1]: for the first i letters of the one and the first j of the other. The row and the column in front of
        // them are never the best
        var d = Array(repeating: Array(repeating: most, count: y.count + 2), count: x.count + 2)
        for i in 0...x.count { d[i + 1][1] = i }
        for j in 0...y.count { d[1][j + 1] = j }
        // Where each letter was typed last
        var lastTyped: [Character: Int] = [:]
        for i in x.indices {
            var lastSame = 0
            for j in y.indices {
                let k = lastTyped[y[j]] ?? 0, l = lastSame
                if x[i] == y[j] { lastSame = j + 1 }
                d[i + 2][j + 2] = min(
                    d[i + 1][j + 1] + (x[i] == y[j] ? 0 : 1), d[i + 2][j + 1] + 1, d[i + 1][j + 2] + 1,
                    // x[k - 1] and x[i] are y[j] and y[l - 1]
                    d[k][l] + (i - k) + 1 + (j - l)
                )
            }
            lastTyped[x[i]] = i + 1
        }
        return d[x.count + 1][y.count + 1]
    }

    /// Notes the reach of every word that another one comes in for (`Context.reaches`), and asks the spell checker about
    /// those that are not near. Where its word is the better one it takes the place of the model's in the proposal: from
    /// there on it is treated like any other word that comes in, and named in the list of changes.
    static func measureReaches(_ steps: [Step], _ context: inout Context, _ confidence: ReplyConfidence, _ thresholds: Thresholds) {
        for (k, step) in steps.enumerated() {
            let i: Int, j: Int
            switch step {
            case .same(let x, let y), .change(let x, let y): (i, j) = (x, y)
            default: continue
            }
            let typed = context.a[i], proposed = context.b[j]
            guard typed.lower != proposed.lower else { continue }
            let isHisOwn = isTheSpaceMoved(i, j, context) || hasTheCapitalOfTheWordI(i, j, context) || contractionMeant(by: typed) == proposed.lower
            let reach = isHisOwn ? .sameWord : reach(from: typed.lower, to: proposed.lower)
            context.reaches[i] = reach
            // (not "omn", a slip of the hand-made table, and not "tehm", where all letters of "them" are there)
            if reach == .oneSlip, typed.lower.count <= lettersOfAShortWord, FastTypoCorrector.curatedSlips[typed.lower] != proposed.lower,
               typed.lower.sorted() != proposed.lower.sorted(), changeClass(i, j, context) == .unknownToKnown { context.reaches[i] = .shortWord }
            guard ![.sameWord, .oneSlip, .edgeSlip].contains(reach), isMisspelt(i, j, context), context.suggestionListsLeft > 0 else { continue }

            context.suggestionListsLeft -= 1
            let list = Lexicon.shared.suggestions(for: typed.lower), nearest = theNearest(in: list, to: typed.lower)
            // "arhcitect" -> "architecture", where the list has "architect": the same word with an ending
            if list.prefix(firstSuggestionsAModelMayChooseFrom).contains(proposed.lower) || nearest.map(proposed.lower.hasPrefix) == true {
                context.reaches[i] = .listed
                continue
            }
            let isSure = confidence.ofWords(j...j) >= thresholds[.unknownToKnown, reach] 
                && (isAWord(proposed.core, for: typed.core, context) || isPlainWord(proposed.core) && isKnownAsANameOnly(proposed.lower))
            if let nearest, !isSure, !isOneOfSeveralWords(k, steps), !mayBeAnotherLanguage(around: i, context) {
                context.reaches[i] = .nearest
                let hasACapital = isKnownAsANameOnly(nearest) || context.isSentenceStart(i) && proposed.core.first?.isUppercase == true
                context.b[j] = proposed.with(core: hasACapital ? capitalisingFirstLetter(nearest) : nearest)
            }
        }
    }

    /// Token `i` is a word in no dictionary, and neither a name nor a code nor anything else the shield keeps. (In a command it
    /// is as likely the name of a file.)
    private static func isMisspelt(_ i: Int, _ j: Int, _ context: Context) -> Bool {
        !isAWordOfItsOwn(context.a[i]) && !context.commands.contains(i) && changeClass(i, j, context) == .unknownToKnown
            && shield(i, becoming: [context.b[j].lower], context) == nil
    }

    /// The one word of the spell checker's list that is a single likely slip away from a long word, when no other one comes
    /// near it: "cucumbre" and "cucumber". Not for "mandoline", from which "mandolin" and "mandolins" are as near.
    ///
    /// Nobody is asked how sure he is of it, so three things have to be beyond doubt:
    /// - The typed word is none. It is not in the old dictionary either, which has "acidemia" and many another rare word the spell
    ///   checker lacks.
    /// - The word that is offered is one, and in use. The list has strings that are no words (`WordLists`), and words hardly anybody
    ///   has read. Neither comes in, and neither casts a doubt on another one.
    /// - It is the word that was meant, and not the typed one without the letter at its edge: "standups" is no misspelt "standup"
    ///   (`Reach.edgeSlip`).
    ///
    /// Of 1,653 long words in no dictionary that people typed, this puts 511 right, and changes 16 that were right as they stood.
    /// By the spell checker alone it was 519 and 45.
    static func theNearest(in list: [String], to typed: String) -> String? {
        guard typed.count >= lettersOfALongWord else { return nil }
        let near = list.map { (word: $0, cost: Slip.cost(typed: typed, meant: $0)) }
            .filter { $0.cost < Slip.oneSlip + clearlyDearer && !isAPossessive($0.word) && (WordLists.shared.isInUse($0.word) || isKnownAsANameOnly($0.word)) }
            .sorted { $0.cost < $1.cost }
        guard let best = near.first, best.cost <= Slip.oneSlip, near.dropFirst().allSatisfy({ $0.cost >= best.cost + clearlyDearer }),
              !losesTheLetterAtItsEdge(typed, as: best.word), !WordLists.shared.isInWebster(typed)
        else { return nil }
        return best.word
    }

    /// "lantern's" stands beside "lanterns" in every list, and makes no doubt.
    private static func isAPossessive(_ word: String) -> Bool { word.hasSuffix("'s") || word.hasSuffix("s'") }

    /// The list comes in small letters, countries and towns too.
    static func isKnownAsANameOnly(_ word: String) -> Bool {
        !Lexicon.shared.isKnown(word) && Lexicon.shared.inDictionary(capitalisingFirstLetter(word))
    }

    /// Another word nobody knows stands beside it, or further off in the sentence and the model left it as it was. What the
    /// dictionary of this language finds near says nothing then. (Shorter words are abbreviations as often, and a capital
    /// inside a sentence makes a name.)
    private static func mayBeAnotherLanguage(around i: Int, _ context: Context) -> Bool {
        (context.sentenceStart(of: i)...context.sentenceEnd(of: i)).contains { k in
            let token = context.a[k]
            guard k != i, token.core.count >= 4, isPlainWord(token.core), !context.isProtected(token), context.isSentenceStart(k) || token.core.first?.isUppercase != true,
                  abs(k - i) == 1 || context.partner[k].map({ context.b[$0].lower }) == token.lower
            else { return false }
            return !isAWordOfItsOwn(token)
        }
    }

    /// The model wrote another word beside it, or left one out there: "redsunflowwer" -> "red sunflower" and "sunflow wwer" ->
    /// "sunflower" are not one word misspelt.
    private static func isOneOfSeveralWords(_ k: Int, _ steps: [Step]) -> Bool {
        [k - 1, k + 1].contains { next in
            guard steps.indices.contains(next) else { return false }
            switch steps[next] {
            case .add, .remove: return true
            default: return false
            }
        }
    }
}

extension GrammarGuard.Token {
    /// The same marks around another word.
    func with(core word: String) -> Self {
        Self(gap: gap, text: lead + word + trail, lead: lead, core: word, trail: trail, lower: GrammarGuard.straightened(word).lowercased())
    }
}
