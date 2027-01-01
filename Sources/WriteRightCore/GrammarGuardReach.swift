import Foundation

/// How far a word that comes in is from the one that was typed, for the check by confidence
/// (GrammarGuardConfidence.swift).
///
/// A model that is sure of itself is nearly always right about a word one slip away, and as often wrong as right
/// about one that shares three letters with what was typed: there it has put a word it knows in the place of one it
/// does not. So a class of changes may have a limit for each reach (`Thresholds`).
extension GrammarGuard {
    /// Counted in slips of the finger: a letter too many, one left out, a wrong one, two that changed places.
    public enum Reach: String, CaseIterable, Sendable {
        /// Another form of the same word ("go" -> "went"), a contraction, the writer's own letters with the space in
        /// its place ("fi xit" -> "fix it"): the letters say nothing about how far it is.
        case sameWord
        /// Or two words everybody mixes up: "there" -> "their".
        case oneSlip
        case twoSlips
        /// In a long word (`lettersOfALongWord`). In a short one nothing would be left of it.
        case threeSlips
        /// Further than that.
        case further
    }

    /// Three slips leave enough of a word of so many letters.
    static let lettersOfALongWord = 8

    /// By the letters alone.
    static func reach(from typed: String, to proposed: String) -> Reach {
        let data = GrammarGuardData.self, x = without("'", in: typed), y = without("'", in: proposed)
        if x == y || !Inflection.relations(from: typed, to: proposed).isEmpty { return .sameWord }
        if data.confusablePartners[typed]?.contains(proposed) == true || data.soundAlike[typed]?.contains(proposed) == true { return .oneSlip }
        // (an apostrophe is no letter: "your" and "you're" are one slip apart)
        switch slips(from: x, to: y) {
        case ...1: return .oneSlip
        case 2: return .twoSlips
        case 3 where typed.count >= lettersOfALongWord: return .threeSlips
        default: return .further
        }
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

    /// Notes the reach of every word that another one comes in for (`Context.reaches`).
    static func measureReaches(_ steps: [Step], _ context: inout Context) {
        for step in steps {
            let i: Int, j: Int
            switch step {
            case .same(let x, let y), .change(let x, let y): (i, j) = (x, y)
            default: continue
            }
            let typed = context.a[i], proposed = context.b[j]
            guard typed.lower != proposed.lower else { continue }
            let isHisOwn = isTheSpaceMoved(i, j, context) || hasTheCapitalOfTheWordI(i, j, context)
            context.reaches[i] = isHisOwn ? .sameWord : reach(from: typed.lower, to: proposed.lower)
        }
    }
}
