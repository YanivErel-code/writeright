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
    /// The judge was asked and has no answer: it did not come in time, or the request failed. That says nothing
    /// about the word, so the fixer goes by its letters, where they leave no doubt. (Keys pressed in the meantime
    /// wait behind this one, see `KeyDelivery`: a correction made now still comes before them.)
    case gaveUp
    /// Nobody was asked and nobody waited: no model is running, or it is busy or pausing after a
    /// failure. The fixer decides as it does without a judge.
    case unavailable
}

/// Picks one of several real words from the sentence in front of them, and says whether what was typed
/// was a slip at all.
///
/// The instant typo fixer asks while a key press is being handled, so an implementation must answer
/// within a fixed, short time and must never throw: whatever goes wrong is `.gaveUp` (it was asked
/// and waited) or `.unavailable` (it was not asked).
public protocol WordChoiceJudge: AnyObject {
    /// - Parameters:
    ///   - candidates: two or more words, each one edit away from what was typed.
    ///   - textBefore: the current sentence up to, but not including, the typed word.
    ///   - typed: that word, which may have been meant as it stands. Nil where it is settled that it was a slip.
    func choose(among candidates: [String], after textBefore: String, insteadOf typed: String?) -> WordChoiceVerdict

    /// The same for a word with only one real word close to it, where there is nothing to choose: `.sure` when
    /// it may be changed, `.notSure` when it may have been meant as it was typed ("webhook").
    func confirm(_ word: String, after textBefore: String, insteadOf typed: String) -> WordChoiceVerdict
}

extension WordChoiceJudge {
    public func confirm(_ word: String, after textBefore: String, insteadOf typed: String) -> WordChoiceVerdict { .unavailable }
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

/// How a model is asked which word comes next, and how far ahead of the others a word has to be before
/// it is believed. Both were chosen by measuring (`TypoContextBenchmarkTests`), for each model by itself:
/// one that is asked in another's way is not wrong more often, but hardly ever sure.
public struct WordAsking: Hashable, Sendable {
    /// Stands in front of the sentence.
    public let opening: String
    /// Natural-log units: 7 is about 1,100 times as probable as every other word, 4 about 55 times.
    public let sureMargin: Double
    public let likelyMargin: Double
    /// From when on it is believed about a word it looks at a second time. Nil for a model that is not asked.
    public let secondLook: SecondLook.Limits?

    public init(opening: String, sureMargin: Double, likelyMargin: Double, secondLook: SecondLook.Limits? = nil) {
        self.secondLook = secondLook
        self.opening = opening
        self.sureMargin = sureMargin
        self.likelyMargin = likelyMargin
    }

    /// The small model: it goes on with the sentence as it stands, without any format around it.
    public static let plain = WordAsking(opening: "", sureMargin: 7, likelyMargin: 4)

    /// The reader (`MeasuredModel.reader`): the sentence is the beginning of its reply to an empty message,
    /// in the format of the chat template in its file. In a reply it writes right text, and so the word
    /// that is right here comes first. The bare sentence leaves it in doubt: of the 430 words of
    /// TypoContextBenchmarkTests it then settled 203, and 286 so, both with one wrong. Shown the typed word
    /// as well it goes by the letters and not by the sentence, and makes "flight" of "they got into a flght".
    /// The margins were set so that it makes no more wrong changes than the small model does.
    public static let inReply = WordAsking(opening: beginningOfAReply, sureMargin: 5, likelyMargin: 3)

    /// The larger reader (`MeasuredModel.largeReader`) is asked in the same way, and the margins above do for it: of the 430
    /// choices between close words it settles 331 right and none wrong.
    public static let inReplyOfTheLargeReader = WordAsking(
        opening: beginningOfAReply, sureMargin: 5, likelyMargin: 3, secondLook: SecondLook.Limits(none: 0.6, some: 0.6, much: 0.9, split: 0.95)
    )

    /// The same for the small reader since 1.3.8 (`MeasuredModel.compactReader`). The spell checker's own first guess needs a little less
    /// of a lead from it: of the 460 words of TypoContextBenchmarkTests with several close ones it then settles 317 right and not 300,
    /// with the same 5 wrong.
    // WITH ANOTHER FILE: its margins (WRITERIGHT_TYPO_BENCH_MARGINS tries others), and its answers recorded (testRecordJudgeAnswers).
    public static let inReplyOfTheCompactReader = WordAsking(
        opening: beginningOfAReply, sureMargin: 5, likelyMargin: 2.5, secondLook: SecondLook.Limits(none: 0.6, some: 0.8, much: 0.98, split: 0.7)
    )

    private static let beginningOfAReply = "<|im_start|>user\n<|im_end|>\n<|im_start|>assistant\n"
}

/// The questions `ModelWordJudge` asks a language model. They return nil when there is no
/// answer by `deadline`; none may block longer than that or throw.
public protocol NextWordScoring: AnyObject {
    /// False when there is no model to ask right now (not started, busy with something else).
    /// Then nothing is sent and nobody waits.
    var isReady: Bool { get }

    /// The way of the model that is asked now.
    var asking: WordAsking { get }

    /// Another one after every start of the server, which may have been with another model, and each time it has loaded its model
    /// again after a long rest.
    var serverStart: String { get }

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

    /// The natural logarithm of the probability of the whole word after `textBefore`, among everything
    /// that could stand there.
    func wordLogProbability(of word: String, after textBefore: String, deadline: DispatchTime) -> Double?
}

extension NextWordScoring {
    public var asking: WordAsking { .plain }
    public var serverStart: String { "" }
}

/// Decides between equally close words with a local language model used as a plain next-word
/// model: which candidate is most probable after the sentence so far, and by how much.
///
/// The rule was chosen from measurements on the models the app ships (see `Tests/.../Fixtures` and
/// the changelog of 1.3.1); a wrong silent change counts far more than a missed one:
/// - at least one word of the same sentence stands in front of the word;
/// - the most probable candidate is a word the model writes as a single token (a common word);
/// - it is at least the model's `WordAsking.sureMargin` more probable than every other candidate:
///   `.sure`. With a lead of at least its `likelyMargin` it is `.likely`, which the fixer accepts only together with the spell checker's own first
///   guess. A candidate of several tokens is first compared by its first token, which can only
///   overstate it; only when that is not enough is its real probability asked for, at most
///   `maximumFollowUps` extra requests, the most probable first. When rivals are left after
///   that, the answer is `.likely` at best;
/// - it is more probable than the word as it was typed, by as much as the letters ask for (`lead`). A model knows many a
///   name and many a word of a trade that the spell checker does not: "cola" fits better than any other word close to
///   "colab", and is not what was meant. (Not asked about a word that was a slip for certain: the model knows "teh" as well.)
/// Anything less is `.notSure`. No word in front or no model is `.unavailable`; an answer that does
/// not come within `timeLimit` is `.gaveUp`.
public final class ModelWordJudge: WordChoiceJudge {
    public static let maximumFollowUps = 3
    /// The longest a key press may wait for the model, for all requests of one decision together.
    public static let defaultTimeLimit: TimeInterval = 0.08
    /// After a request that failed or came too late, nothing is asked for this long: a slow or
    /// busy server is not asked again with every word, and requests never pile up behind it.
    public static let defaultPauseAfterFailure: TimeInterval = 10

    /// The pause after so many failures in a row: 10 seconds, one minute, and six minutes from the third on. On a Mac
    /// that is too slow for the model each failure costs a wait, and it would cost that every 10 seconds. An answer in time
    /// begins anew, and so does another start of the server. So does a server that was asleep: that it was late while it
    /// loaded its model says nothing about its next answer.
    static func pause(afterFailuresInARow failures: Int, first: TimeInterval) -> TimeInterval {
        first * pow(6, Double(min(failures, 3) - 1))
    }

    private let scorer: NextWordScoring
    private let timeLimit: TimeInterval
    private let pauseAfterFailure: TimeInterval
    private var pausedUntil: DispatchTime?
    /// Decisions without an answer since the last one that had one, and the start of the server they are about.
    private var failuresInARow = 0
    private var serverStart = ""

    public init(
        scorer: NextWordScoring,
        timeLimit: TimeInterval = ModelWordJudge.defaultTimeLimit,
        pauseAfterFailure: TimeInterval = ModelWordJudge.defaultPauseAfterFailure
    ) {
        self.scorer = scorer
        self.timeLimit = timeLimit
        self.pauseAfterFailure = pauseAfterFailure
    }

    public func choose(among candidates: [String], after textBefore: String, insteadOf typed: String?) -> WordChoiceVerdict {
        guard candidates.count >= 2, Set(candidates).count == candidates.count else { return .unavailable }
        return ask(after: textBefore) { deadline in
            guard let scores = scorer.firstTokenScores(of: candidates, after: textBefore, deadline: deadline),
                  scores.map(\.word) == candidates
            else { return nil }
            var answerMissing = false
            let verdict = Self.verdict(scores: scores, asking: scorer.asking) { word in
                let rest = scorer.restOfWordLogProbability(of: word, after: textBefore, deadline: deadline)
                if rest == nil { answerMissing = true }
                return rest
            }
            if answerMissing { return nil }
            guard let typed else { return verdict }
            switch verdict {
            case .sure(let word), .likely(let word):
                return mayReplace(typed, by: word, after: textBefore, deadline).map { $0 ? verdict : .notSure }
            case .notSure, .gaveUp, .unavailable: return verdict
            }
        }
    }

    public func confirm(_ word: String, after textBefore: String, insteadOf typed: String) -> WordChoiceVerdict {
        ask(after: textBefore) { deadline in
            mayReplace(typed, by: word, after: textBefore, deadline).map { $0 ? .sure(word) : .notSure }
        }
    }

    /// Whether the word is so much more probable than what was typed as the letters demand (`lead`). Nil without an answer.
    private func mayReplace(_ typed: String, by word: String, after textBefore: String, _ deadline: DispatchTime) -> Bool? {
        // The same letters with a capital: no other word
        guard word.lowercased() != typed.lowercased() else { return true }
        guard let new = scorer.wordLogProbability(of: word, after: textBefore, deadline: deadline),
              let old = scorer.wordLogProbability(of: typed, after: textBefore, deadline: deadline)
        else { return nil }
        return new - old >= Self.lead(of: Slip.doubt(that: word, wasMeantBy: typed.lowercased()))
    }

    /// How much more probable than the typed word another one has to be, in natural-log units: 2 is about 7 times, 5 about 150 times.
    /// Of 337 right repairs and 182 wrong ones of the spell checker in lines people typed, the large reader lets 310 and 28
    /// through, the reader 315 and 38, and the small model about as many. (The margins are the same for all three.)
    static func lead(of doubt: Slip.Doubt) -> Double {
        switch doubt {
        case .none: return 2
        case .some: return 5
        case .much: return 12
        }
    }

    /// One decision: everything it asks the model has to be answered within the limit. `question` returns nil
    /// when an answer is missing.
    private func ask(after textBefore: String, _ question: (_ deadline: DispatchTime) -> WordChoiceVerdict?) -> WordChoiceVerdict {
        guard Self.wordCount(textBefore) > 0 else { return .unavailable }
        guard scorer.isReady else { return .unavailable }
        if scorer.serverStart != serverStart {
            serverStart = scorer.serverStart
            pausedUntil = nil
            failuresInARow = 0
        }
        if let pausedUntil {
            if DispatchTime.now() < pausedUntil { return .unavailable }
            self.pausedUntil = nil
        }

        let deadline = DispatchTime.now() + timeLimit
        // An answer that arrives after the limit is not used either: the key has waited long enough.
        guard let verdict = question(deadline), DispatchTime.now() <= deadline + 0.005 else {
            failuresInARow += 1
            pausedUntil = DispatchTime.now() + Self.pause(afterFailuresInARow: failuresInARow, first: pauseAfterFailure)
            return .gaveUp
        }
        failuresInARow = 0
        return verdict
    }

    /// The confidence rule on its own, without a model.
    ///
    /// `restOfWord` is asked for a several-token candidate only when its first token alone leaves
    /// it too close to the leader. Returns `.unavailable` when such an answer is needed and missing.
    public static func verdict(
        scores: [NextWordScore],
        asking: WordAsking = .plain,
        restOfWord: (String) -> Double?
    ) -> WordChoiceVerdict {
        let sureMargin = asking.sureMargin, likelyMargin = asking.likelyMargin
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
            // change the answer any more, and neither can the ones after it: the wide margin for an
            // answer that is still "sure", the narrow one once it can be "likely" at best.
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
                    if !GrammarGuardData.endsWithAnAbbreviation(before[...markIndex]) {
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
