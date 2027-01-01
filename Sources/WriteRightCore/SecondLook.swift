import Foundation

/// A second look at a word that was left as it was typed.
///
/// The instant fixer decides at the end of a word, by the words in front of it. Where it is not sure, or nobody could be asked, the word
/// stays. One or two words later there is more to go by. So a word that no dictionary knows is looked at once more when the word behind it
/// is finished, and a last time after the one behind that, and is then typed anew together with what stands behind it.
///
/// The model is not asked here which of some words comes next, but what the check of the sentence asks it: the text as it was typed is
/// the message, and the reply is that text put right. The reply is begun for it with the words in front, and it writes the word and the
/// one behind. That is what it was trained for. It sees the letters as well as the sentence, needs no list of words to choose from, and one
/// short question does. (Comparing how probable the line is with each word of the spell checker in the place, and as it was typed, found
/// at most 16 right changes in 2,400 lines where this finds 55 to 61: a name makes a line improbable too.)
public final class SecondLook {
    /// A word that was left. `behind` is what was typed since, from the space on.
    public struct Word: Equatable, Sendable {
        public let typed: String
        /// The words in front of it in its sentence, empty for the first one.
        public let front: String
        public let behind: String

        public init(typed: String, front: String, behind: String) {
            self.typed = typed
            self.front = front
            self.behind = behind
        }

        var sentence: String { front + (front.isEmpty ? "" : " ") + typed + behind }
    }

    /// From which probability on a change is made, by how far the letters leave it open (`Slip.Doubt`). Above 1: never.
    public struct Limits: Hashable, Sendable {
        let none: Double, some: Double, much: Double
        /// For one word that is two ("alot").
        let split: Double
    }

    /// What the model makes of a word, and how probable it held that.
    struct Answer: Equatable {
        let word: String
        let probability: Double
        let limit: Double
    }

    /// What a model wrote from behind the words in front on. `isWhole`: and there the reply was over.
    public struct Reply: Equatable, Sendable {
        let pieces: [ReplyConfidence.Piece]
        let isWhole: Bool
    }

    /// How many words may stand behind it.
    static let wordsBehind = 2
    /// At most this many characters are taken back.
    static let furthestBack = 25
    /// And in a terminal, where 20 ms lie between two keys, at most this many are pressed: what the person types next waits behind them.
    static let mostKeysInATerminal = 25
    /// A word with more slips than this in it is not recognised by its letters any more (`Slip.cost`).
    static let mostSlips = 3.0
    /// So long after the key was pressed an answer is waited for, the first look included. That leaves room below the 0.1 seconds from which
    /// on a wait is noticed: on a busy Mac the word that it is over comes up to 0.02 seconds late.
    public static let longestHold: TimeInterval = 0.075
    /// With less time than this left there is no answer to be had.
    static let shortestQuestion: TimeInterval = 0.02

    private let reader: ReplyReading
    private let pauseAfterFailure: TimeInterval
    private var failuresInARow = 0
    private var pausedUntil: DispatchTime?
    private var serverStart = ""

    public init(reader: ReplyReading, pauseAfterFailure: TimeInterval = ModelWordJudge.defaultPauseAfterFailure) {
        self.reader = reader
        self.pauseAfterFailure = pauseAfterFailure
    }

    /// Whether there is a model to ask, and one it was measured with.
    public var isReady: Bool { reader.isReady && reader.secondLook != nil }

    /// The word that is meant, or nil to leave it.
    public func meant(by word: Word, before deadline: DispatchTime, isKnown: (String) -> Bool) -> String? {
        guard let answer = answer(about: word, before: deadline, isKnown: isKnown), answer.probability >= answer.limit else { return nil }
        return answer.word
    }

    func answer(about word: Word, before deadline: DispatchTime, isKnown: (String) -> Bool) -> Answer? {
        guard reader.isReady, let limits = reader.secondLook, DispatchTime.now() + Self.shortestQuestion < deadline else { return nil }
        if reader.serverStart != serverStart {
            serverStart = reader.serverStart
            failuresInARow = 0
            pausedUntil = nil
        }
        if let pausedUntil, DispatchTime.now() < pausedUntil { return nil }
        guard let reply = reader.reply(to: word, deadline: deadline), DispatchTime.now() <= deadline + 0.005 else {
            failuresInARow += 1
            pausedUntil = DispatchTime.now() + ModelWordJudge.pause(afterFailuresInARow: failuresInARow, first: pauseAfterFailure)
            return nil
        }
        failuresInARow = 0
        pausedUntil = nil
        return Self.answer(in: reply, about: word, limits: limits, isKnown: isKnown)
    }

    /// What the reply has in the place of the word. Nil where it is the same word, where the words behind it do not follow, and where it
    /// is no word people use or too far from the letters.
    static func answer(in reply: Reply, about word: Word, limits: Limits, isKnown: (String) -> Bool) -> Answer? {
        let text = reply.pieces.map(\.text).joined()
        guard word.front.isEmpty || text.hasPrefix(" ") else { return nil }
        let words = text.split(whereSeparator: \.isWhitespace), typed = word.typed.lowercased()
        /// Nothing more of the word is to come.
        func isComplete(_ k: Int) -> Bool { words[k].endIndex < text.endIndex || reply.isWhole }
        func plain(_ k: Int) -> String {
            words[k].trimmingCharacters(in: marks).replacingOccurrences(of: "\u{2019}", with: "'")
        }
        let next = word.behind.split(separator: " ").first.map { $0.lowercased().replacingOccurrences(of: "\u{2019}", with: "'") }
        /// The word typed behind it stands there, or that word put right.
        func followsAsTyped(_ k: Int) -> Bool {
            guard let next, k < words.count else { return false }
            let written = plain(k).lowercased()
            return written == next || isComplete(k) && Slip.cost(typed: next, meant: written) <= Slip.limit(for: next)
        }

        guard !words.isEmpty, isComplete(0) else { return nil }
        var meant = plain(0), last = 0, limit: Double
        // (two words first: behind "alot" stands "lot of", and "lot" may be taken for a slip of "of")
        if words.count > 2, isComplete(1), meant + plain(1) == typed, followsAsTyped(2) {
            guard isKnown(meant), isKnown(plain(1)) else { return nil }
            meant += " " + plain(1)
            last = 1
            limit = limits.split
        } else if followsAsTyped(1) {
            guard meant.lowercased() != typed, FastTypoCorrector.isPlainLowercaseWord(meant), isKnown(meant), Slip.cost(typed: typed, meant: meant) <= mostSlips else { return nil }
            switch Slip.doubt(that: meant, wasMeantBy: typed) {
            case .none: limit = limits.none
            case .some: limit = limits.some
            case .much: limit = limits.much
            }
        } else {
            return nil
        }
        // As likely as all the pieces it is made of together
        let end = words[last].startIndex.utf16Offset(in: text) + (plain(last) as NSString).length
        var place = 0, sum = 0.0
        for piece in reply.pieces where place < end {
            sum += min(0, piece.logprob)
            place += piece.text.utf16.count
        }
        return Answer(word: meant, probability: exp(sum), limit: limit)
    }

    private static let marks = CharacterSet(charactersIn: ".,!?;:\"")

    /// Letters and apostrophes: nothing but a word.
    static func isAWord(_ text: some StringProtocol) -> Bool {
        text.contains(where: \.isLetter) && text.unicodeScalars.allSatisfy {
            (97...122).contains($0.value) || (65...90).contains($0.value) || $0 == "'" || $0 == "\u{2019}"
        }
    }
}

/// Asks a model for the beginning of its reply.
public protocol ReplyReading: AnyObject {
    /// False when there is no model to ask right now.
    var isReady: Bool { get }
    /// Another one after every start of the server.
    var serverStart: String { get }
    /// The limits of the model that is asked now; nil for one this was never measured with.
    var secondLook: SecondLook.Limits? { get }
    /// What the model writes behind the words in front, as far as the word behind the word. Nil without an answer by `deadline`.
    func reply(to word: SecondLook.Word, deadline: DispatchTime) -> SecondLook.Reply?
}

extension LlamaNextWordScorer: ReplyReading {
    public var secondLook: SecondLook.Limits? { asking.secondLook }

    public func reply(to word: SecondLook.Word, deadline: DispatchTime) -> SecondLook.Reply? {
        guard let server = endpoint(), !word.sentence.contains("<|"), let next = word.behind.split(separator: " ").first,
              let pieces = tokenIDs(of: word.typed, server: server, deadline: deadline)?.count,
              let piecesBehind = tokenIDs(of: String(next), server: server, deadline: deadline)?.count
        else { return nil }
        let body: [String: Any] = [
            "prompt": "<|im_start|>user\n\(word.sentence)<|im_end|>\n<|im_start|>assistant\n\(word.front)",
            // (and one more, to see that the last one is over)
            "n_predict": pieces + piecesBehind + 1,
            "cache_prompt": true,
            "temperature": 0.0,
            "n_probs": 1,
            "response_fields": ["completion_probabilities", "stop_type"]
        ]
        guard let answer = post("/completion", body: body, server: server, deadline: deadline),
              let steps = answer["completion_probabilities"] as? [[String: Any]]
        else { return nil }
        let tokens = steps.compactMap { step in
            (step["logprob"] as? NSNumber).map {
                ReplyConfidence.Token(token: step["token"] as? String, bytes: (step["bytes"] as? [NSNumber])?.map(\.uint8Value), logprob: $0.doubleValue)
            }
        }
        guard tokens.count == steps.count, let written = ReplyConfidence.pieces(of: tokens) else { return nil }
        return SecondLook.Reply(pieces: written, isWhole: answer["stop_type"] as? String == "eos")
    }
}

/// An instant fix: a word and what it becomes, and the text behind it that is typed anew with it (`SecondLook`), as a rule none.
public struct LiveFix: Equatable, Sendable {
    public let word: String
    public let meant: String
    public let behind: String

    public init(word: String, meant: String, behind: String = "") {
        self.word = word
        self.meant = meant
        self.behind = behind
    }

    public init(_ span: (oldLength: Int, original: String, replacement: String)) {
        self.init(word: span.original, meant: span.replacement)
    }

    /// What stands in front of the caret, and what will.
    public var original: String { word + behind }
    public var replacement: String { meant + behind }

    /// How many characters are taken back: what both begin with stays.
    var back: Int { original.count - inCommon }
    /// How many keys that takes, with those that are typed.
    var keys: Int { back + replacement.count - inCommon }
    private var inCommon: Int { zip(word, meant).prefix { $0 == $1 }.count }
}

extension WordLearner {
    /// The second look at the words in front of the one that was just finished, once it is known that `text` may be corrected and that
    /// this one stays as it is: one change for a key.
    ///
    /// As with every instant fix, a word the person put back is left alone before anybody is asked, and the learner sees the fix before
    /// it is typed. It is about the word alone, so both are told of the text and of the keys as they were when that one was finished.
    /// - Parameters:
    ///   - text: what stands in front of the caret.
    ///   - buffer: what was typed. A word that is not in it was not typed just now.
    ///   - beforeReturn: the line is about to be sent. Then only where the word in front of Return would be fixed as well.
    public func secondLook(
        in text: String, buffer: KeystrokeBuffer, asking second: SecondLook, for corrector: FastTypoCorrector,
        personalDictionary: Set<String>, before deadline: DispatchTime, beforeReturn: Bool = false, now: Date = Date()
    ) -> LiveFix? {
        guard second.isReady, DispatchTime.now() + SecondLook.shortestQuestion < deadline, !beforeReturn || WordBeforeReturn.mayBeFixed(in: text) else { return nil }
        for word in corrector.wordsLeft(in: text, personalDictionary: personalDictionary) where SecondLook.wasTyped(word, in: buffer) {
            var untilWord = buffer
            for _ in word.behind { untilWord.handleBackspace() }
            var fix: LiveFix?
            let find = { () -> (oldLength: Int, original: String, replacement: String)? in
                guard let meant = second.meant(by: word, before: deadline, isKnown: corrector.isAWordPeopleUse) else { return nil }
                let found = LiveFix(word: word.typed, meant: meant, behind: word.behind)
                guard found.back <= SecondLook.furthestBack, !buffer.isTerminalApp || found.keys <= SecondLook.mostKeysInATerminal else { return nil }
                fix = found
                return (word.typed.count, word.typed, meant)
            }
            let textUntilWord = String(text.dropLast(word.behind.count))
            let allowed = beforeReturn
                ? decideBeforeReturn(on: textUntilWord, fixer: find)
                : decideEarlier(on: textUntilWord, buffer: untilWord, typedSince: word.behind.count, now: now, fixer: find)
            if allowed != nil { return fix }
        }
        return nil
    }
}

extension SecondLook {
    /// The word and what stands behind it came from the keys, as a word of their own.
    static func wasTyped(_ word: Word, in buffer: KeystrokeBuffer) -> Bool {
        guard buffer.text.hasSuffix(word.typed + word.behind) else { return false }
        guard let inFront = buffer.text.dropLast(word.typed.count + word.behind.count).last else { return !buffer.mayContinueAWord }
        return inFront.isWhitespace
    }
}

extension FastTypoCorrector {
    /// Whether a second look may come of it that the last word of `typedText` is finished. Nobody is asked.
    public func mayTakeASecondLook(in typedText: String, personalDictionary: Set<String> = AppSettings.defaultPersonalDictionary) -> Bool {
        !wordsLeft(in: typedText, personalDictionary: personalDictionary).isEmpty
    }

    /// The words near the end of `text` that no dictionary knows and that may get a second look now that the last word is finished, the
    /// one further back first. Nobody is asked. What kind of word it is decides, and not why it was left: see `mayBeASlip`.
    /// - Parameter text: what stands in front of the caret, up to the end of the last word.
    func wordsLeft(in text: String, personalDictionary: Set<String> = AppSettings.defaultPersonalDictionary) -> [SecondLook.Word] {
        let line = text[(text.lastIndex(where: \.isNewline).map { text.index(after: $0) } ?? text.startIndex)...]
        let tokens = line.split(separator: " ", omittingEmptySubsequences: false)
        return (1...SecondLook.wordsBehind).reversed().compactMap { count in
            guard tokens.count > count, tokens.suffix(count).allSatisfy(SecondLook.isAWord) else { return nil }
            let typed = String(tokens[tokens.count - 1 - count]), behind = tokens.suffix(count).map { " " + $0 }.joined()
            guard behind.count < SecondLook.furthestBack else { return nil }
            let untilWord = String(text.dropLast(behind.count))
            guard mayBeASlip(typed, endOf: untilWord, personalDictionary: personalDictionary) else { return nil }
            return SecondLook.Word(typed: typed, front: WordChoiceContext.sentenceInFront(ofTrailingWord: typed, in: untilWord) ?? "", behind: behind)
        }
    }

    /// A word in small letters that no dictionary and no list knows: not the personal one, not the names of companies and tools, not
    /// British spelling, not the words in use. And no name that is only missing its capital ("saskia").
    private func mayBeASlip(_ word: String, endOf text: String, personalDictionary: Set<String>) -> Bool {
        guard word.count >= 3, Self.isPlainLowercaseWord(word), !word.hasSuffix("'s"),
              !personalDictionary.contains(word), !sessionIgnoredWords.contains(word),
              !Self.developerLexicon.contains(word), !GrammarGuardData.technicalWords.contains(word),
              !CompanyNames.isUnlikeAnyWord(word), !CompanyNames.nearAWord.contains(word),
              !WordLists.shared.isInUse(word)
        else { return false }
        // Every key asks about the last words, twice, and the spell checker is another process, which a busy Mac can keep waiting
        if let known = unknownWords[word] { return known }
        let isUnknown = isMisspelt(word, endOf: text) && !isSpelledRight(word) && !isSpelledRight(word, language: "en_GB")
            && !isSpelledRight(word.prefix(1).uppercased() + word.dropFirst())
        if unknownWords.count >= 8 { unknownWords.removeAll() }
        unknownWords[word] = isUnknown
        return isUnknown
    }

    /// A word that may come in: people use it, and the spell checker knows it too.
    func isAWordPeopleUse(_ word: String) -> Bool {
        (WordLists.shared.isInUse(word) || GrammarGuardData.contractionsWithoutApostrophe.values.contains(word)) && isSpelledRight(word)
    }
}
