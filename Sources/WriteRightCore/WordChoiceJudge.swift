import Foundation

/// What a judge says when the instant typo fixer asks which of several equally close words was meant.
public enum WordChoiceVerdict: Equatable, Sendable {
    /// The sentence clearly asks for this word (one of the candidates it was given).
    case sure(String)
    /// The sentence points to this word, but not by enough to change text on the judge's word
    /// alone. The fixer takes it only where a second reading of the sentence says the same: the
    /// spell checker's own list of guesses, which follows the sentence too, starts with this word.
    case likely(String)
    /// The judge read the sentence and it does not settle the matter: leave the word as typed.
    case notSure
    /// The judge was asked and has no answer: it did not come in time, or the request failed. The
    /// key press has waited for it, so the word is left as typed; a correction made now would
    /// arrive late, behind keys pressed in the meantime.
    case gaveUp
    /// Nobody was asked and nobody waited: no model is running, it is busy or pausing after a
    /// failure, or the sentence is too short to tell. The fixer decides as it does without a judge.
    case unavailable
}

/// Picks one of several real words from the sentence in front of them.
///
/// The instant typo fixer asks while a key press is being handled, so an implementation must answer
/// within a fixed, short time and must never throw: whatever goes wrong is `.gaveUp` (it was asked
/// and waited) or `.unavailable` (it was not asked).
public protocol WordChoiceJudge: AnyObject {
    /// - Parameters:
    ///   - candidates: two or more words, each one edit away from what was typed.
    ///   - textBefore: the current sentence up to, but not including, the typed word.
    func choose(among candidates: [String], after textBefore: String) -> WordChoiceVerdict
}

/// How probable a language model finds one candidate as the next word.
public struct NextWordScore: Equatable, Sendable {
    public let word: String
    /// The model's first token of the word. Two candidates can start with the same token.
    public let firstToken: Int
    /// How many tokens the model needs for the word. Common words are one token.
    public let tokenCount: Int
    /// Natural logarithm of the probability of the first token, relative to the first tokens of
    /// the other candidates of the same question. For a word of several tokens this overstates
    /// the word: it is the probability of everything that starts the same way.
    public let firstTokenLogProbability: Double

    public init(word: String, firstToken: Int, tokenCount: Int, firstTokenLogProbability: Double) {
        self.word = word
        self.firstToken = firstToken
        self.tokenCount = tokenCount
        self.firstTokenLogProbability = firstTokenLogProbability
    }
}

/// The two questions `ModelWordJudge` asks a language model. Both return nil when there is no
/// answer by `deadline`; neither may block longer than that or throw.
public protocol NextWordScoring: AnyObject {
    /// False when there is no model to ask right now (not started, busy with something else).
    /// Then nothing is sent and nobody waits.
    var isReady: Bool { get }

    /// One score for every candidate, in the order given, for the next word after `textBefore`.
    func firstTokenScores(
        of candidates: [String],
        after textBefore: String,
        deadline: DispatchTime
    ) -> [NextWordScore]?

    /// For a candidate of several tokens: the natural logarithm of the probability that the rest of
    /// the word follows once its first token stands after `textBefore` (zero or less).
    func restOfWordLogProbability(
        of candidate: String,
        after textBefore: String,
        deadline: DispatchTime
    ) -> Double?
}

/// Decides between equally close words with a local language model used as a plain next-word
/// model: which candidate is most probable after the sentence so far, and by how much.
///
/// The rule was chosen from measurements on the model the app ships (see `Tests/.../Fixtures` and
/// the changelog of 1.3.1); a wrong silent change counts far more than a missed one:
/// - at least `minimumWordsInFront` words of the same sentence stand in front of the word;
/// - the most probable candidate is a word the model writes as a single token (a common word);
/// - it is at least `sureMargin` (natural-log units; 7 is about 1,100 times) more probable than
///   every other candidate: `.sure`. With a lead of at least `likelyMargin` (4 is about 55 times)
///   it is `.likely`, which the fixer accepts only together with the spell checker's own first
///   guess. A candidate of several tokens is first compared by its first token, which can only
///   overstate it; only when that is not enough is its real probability asked for, at most
///   `maximumFollowUps` extra requests, the most probable first. When rivals are left after
///   that, the answer is `.likely` at best.
/// Anything less is `.notSure`. Too few words or no model is `.unavailable`; an answer that does
/// not come within `timeLimit` is `.gaveUp`.
public final class ModelWordJudge: WordChoiceJudge {
    public static let minimumWordsInFront = 3
    public static let sureMargin = 7.0
    public static let likelyMargin = 4.0
    public static let maximumFollowUps = 3
    /// The longest a key press may wait for the model, for all requests of one decision together.
    public static let defaultTimeLimit: TimeInterval = 0.08
    /// After a request that failed or came too late, nothing is asked for this long: a slow or
    /// busy server is not asked again with every word, and requests never pile up behind it.
    public static let defaultPauseAfterFailure: TimeInterval = 10

    private let scorer: NextWordScoring
    private let timeLimit: TimeInterval
    private let pauseAfterFailure: TimeInterval
    private var pausedUntil: DispatchTime?

    public init(
        scorer: NextWordScoring,
        timeLimit: TimeInterval = ModelWordJudge.defaultTimeLimit,
        pauseAfterFailure: TimeInterval = ModelWordJudge.defaultPauseAfterFailure
    ) {
        self.scorer = scorer
        self.timeLimit = timeLimit
        self.pauseAfterFailure = pauseAfterFailure
    }

    public func choose(among candidates: [String], after textBefore: String) -> WordChoiceVerdict {
        guard candidates.count >= 2, Set(candidates).count == candidates.count else { return .unavailable }
        guard Self.wordCount(textBefore) >= Self.minimumWordsInFront else { return .unavailable }
        guard scorer.isReady else { return .unavailable }
        if let pausedUntil {
            if DispatchTime.now() < pausedUntil { return .unavailable }
            self.pausedUntil = nil
        }

        let deadline = DispatchTime.now() + timeLimit
        guard let scores = scorer.firstTokenScores(of: candidates, after: textBefore, deadline: deadline),
              scores.map(\.word) == candidates
        else {
            return failed()
        }
        var answerMissing = false
        let verdict = Self.verdict(scores: scores) { word in
            let rest = scorer.restOfWordLogProbability(of: word, after: textBefore, deadline: deadline)
            if rest == nil { answerMissing = true }
            return rest
        }
        // An answer that arrives after the limit is not used either: the key has waited long enough.
        if answerMissing || DispatchTime.now() > deadline + 0.005 {
            return failed()
        }
        return verdict
    }

    private func failed() -> WordChoiceVerdict {
        pausedUntil = DispatchTime.now() + pauseAfterFailure
        return .gaveUp
    }

    /// The confidence rule on its own, without a model.
    ///
    /// `restOfWord` is asked for a several-token candidate only when its first token alone leaves
    /// it too close to the leader. Returns `.unavailable` when such an answer is needed and missing.
    public static func verdict(
        scores: [NextWordScore],
        restOfWord: (String) -> Double?
    ) -> WordChoiceVerdict {
        let usable = scores.filter { !$0.firstTokenLogProbability.isNaN }
        guard usable.count == scores.count, scores.count >= 2 else { return .notSure }

        let singles = scores.filter { $0.tokenCount == 1 }
            .sorted { $0.firstTokenLogProbability > $1.firstTokenLogProbability }
        guard let leader = singles.first, leader.firstTokenLogProbability > -.infinity else { return .notSure }
        // How far the leader is ahead of its closest rival, as far as is known
        var lead = Double.infinity
        if singles.count > 1 {
            lead = leader.firstTokenLogProbability - singles[1].firstTokenLogProbability
        }
        if lead < likelyMargin { return .notSure }

        let longer = scores.filter { $0.tokenCount != 1 }
            .sorted { $0.firstTokenLogProbability > $1.firstTokenLogProbability }
        var followUps = 0
        for rival in longer {
            // Its first token is an upper bound for the word. A rival this far behind cannot
            // change the answer any more, and neither can the ones after it: seven for an answer
            // that is still "sure", four once it can be "likely" at best.
            let decisive = lead >= sureMargin ? sureMargin : likelyMargin
            if leader.firstTokenLogProbability - rival.firstTokenLogProbability >= decisive { break }
            let needed = max(1, rival.tokenCount - 1)
            // No time to look up every rare neighbour ("midle" has nine the model spells in
            // pieces). The leader is clearly ahead of every common word and of the rare ones
            // that started out most probable, which were looked up first; the rest are only
            // known by an upper bound. That is no longer "sure", whatever the lead so far.
            guard followUps + needed <= maximumFollowUps else { return .likely(leader.word) }
            followUps += needed
            guard let rest = restOfWord(rival.word), !rest.isNaN else { return .unavailable }
            let wholeWord = rival.firstTokenLogProbability + min(0, rest)
            lead = min(lead, leader.firstTokenLogProbability - wholeWord)
            if lead < likelyMargin { return .notSure }
        }
        return lead >= sureMargin ? .sure(leader.word) : .likely(leader.word)
    }

    /// Words in a piece of text: runs of non-space characters that hold a letter or a digit.
    public static func wordCount(_ text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace })
            .filter { $0.contains(where: { $0.isLetter || $0.isNumber }) }
            .count
    }
}

public enum WordChoiceContext {
    /// No more of a long sentence than this is handed to the judge.
    public static let maximumWords = 24

    /// The part of `text` a judge is given to choose the word that ends it: the current sentence up
    /// to that word, without the word itself. Earlier sentences are left out (they changed nothing
    /// measurable, so they are not sent), and of a very long sentence only the last
    /// `maximumWords` words are kept.
    ///
    /// Nil when the word does not follow a space on the same line (first word of a line, or right
    /// after an opening quote or bracket): there is nothing to judge from.
    public static func sentenceInFront(ofTrailingWord word: String, in text: String) -> String? {
        guard !word.isEmpty, text.hasSuffix(word) else { return nil }
        let before = text.dropLast(word.count)
        guard let gap = before.last, gap == " " || gap == "\t" else { return nil }

        // Walk back to where the sentence starts: after a line break, or after ". ", "! ", "? "
        // (closing quotes and brackets may stand between the mark and the space).
        var start = before.startIndex
        var index = before.endIndex
        let closers: Set<Character> = ["\"", "'", ")", "]", "\u{201D}", "\u{2019}"]
        scan: while index > before.startIndex {
            let previous = before.index(before: index)
            let character = before[previous]
            if character.isNewline {
                start = index
                break scan
            }
            if character.isWhitespace, previous > before.startIndex {
                var markIndex = before.index(before: previous)
                while closers.contains(before[markIndex]), markIndex > before.startIndex {
                    markIndex = before.index(before: markIndex)
                }
                if ".!?".contains(before[markIndex]) {
                    let lowered = before[...markIndex].lowercased()
                    let abbreviations = ["e.g.", "i.e.", "etc.", "vs.", "mr.", "mrs.", "ms.", "dr."]
                    if !abbreviations.contains(where: { lowered.hasSuffix($0) }) {
                        start = index
                        break scan
                    }
                }
            }
            index = previous
        }

        var sentence = before[start...]
        while let first = sentence.first, first.isWhitespace { sentence = sentence.dropFirst() }
        while let last = sentence.last, last.isWhitespace { sentence = sentence.dropLast() }
        guard !sentence.isEmpty else { return nil }

        // Keep the last `maximumWords` words of a long sentence, cut at a word boundary.
        var words = 0
        var cut = sentence.endIndex
        var inWord = false
        var position = sentence.endIndex
        while position > sentence.startIndex {
            let previous = sentence.index(before: position)
            if sentence[previous].isWhitespace {
                if inWord {
                    words += 1
                    if words == maximumWords {
                        cut = position
                        break
                    }
                }
                inWord = false
            } else {
                inWord = true
            }
            position = previous
        }
        if words == maximumWords {
            sentence = sentence[cut...]
        }
        return String(sentence)
    }
}
