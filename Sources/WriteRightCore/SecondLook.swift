import AppKit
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
        /// The capital of a first word, which macOS puts there (FirstWord.swift). What is meant gets it back.
        var hasACapital: Bool { typed.first?.isUppercase == true }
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
    /// From which probability on a first word with a capital is changed where the letters leave much open: it may be a name. The larger model
    /// was up to 0.93 sure of another word for one that was right ("Chag sameach" -> "Change"), and at least 0.97 of 14 of 15 right ones.
    static let sureOfAFirstWord = 0.98
    /// And from which on it is taken for two. The small model was up to 0.92 sure that a surname is two words ("Applewhite", "Younghusband"), and
    /// more than 0.95 in 41 of 45 lines that began with two words written as one ("Thankyou", "Everytime").
    static let sureThatAFirstWordIsTwo = 0.95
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
    public func meant(by word: Word, before deadline: DispatchTime, isKnown: (String) -> Bool, debug: DebugWord? = nil) -> String? {
        debug?.asksAgain()
        let answer = answer(about: word, before: deadline, isKnown: isKnown, debug: debug)
        debug?.answeredAgain(answer)
        guard let answer, answer.probability >= answer.limit else { return nil }
        return answer.word
    }

    func answer(about word: Word, before deadline: DispatchTime, isKnown: (String) -> Bool, debug: DebugWord? = nil) -> Answer? {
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
        debug?.wrote(reply)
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
        if word.hasACapital, FastTypoCorrector.hasOnlyAFirstCapital(meant) { meant = meant.lowercased() }
        // (two words first: behind "alot" stands "lot of", and "lot" may be taken for a slip of "of")
        if words.count > 2, isComplete(1), meant + plain(1) == typed, followsAsTyped(2) {
            guard isKnown(meant), isKnown(plain(1)) else { return nil }
            meant += " " + plain(1)
            last = 1
            limit = word.hasACapital ? max(limits.split, sureThatAFirstWordIsTwo) : limits.split
        } else if followsAsTyped(1) {
            guard meant.lowercased() != typed, FastTypoCorrector.isPlainLowercaseWord(meant), isKnown(meant), Slip.cost(typed: typed, meant: meant) <= mostSlips else { return nil }
            guard let comingIn = FastTypoCorrector.comingIn(meant, for: typed) else { return nil }
            meant = comingIn
            switch Slip.doubt(that: meant, wasMeantBy: typed) {
            case .none: limit = limits.none
            case .some: limit = limits.some
            case .much: limit = word.hasACapital ? max(limits.much, sureOfAFirstWord) : limits.much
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
        return Answer(word: word.hasACapital ? GrammarGuard.capitalisingFirstLetter(meant) : meant, probability: exp(sum), limit: limit)
    }

    private static let marks = CharacterSet(charactersIn: ".,!?;:\"")

    /// "foo_bar".
    static func isANameFromCode(_ text: some StringProtocol) -> Bool {
        let parts = text.split(separator: "_", omittingEmptySubsequences: false)
        return zip(parts, parts.dropFirst()).contains { [$0.last, $1.first].allSatisfy { $0.map { $0.isLetter || $0.isNumber } ?? false } }
    }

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

/// An instant fix: a word and what it becomes, and the text behind it that is typed anew with it (`SecondLook`, `WordBeforeAMark`), as a
/// rule none.
public struct LiveFix: Equatable, Sendable {
    public let word: String
    public let meant: String
    public let behind: String

    public init(word: String, meant: String, behind: String = "") {
        self.word = word
        self.meant = meant
        self.behind = behind
    }

    public init(_ span: (oldLength: Int, original: String, replacement: String), behind: String = "") {
        self.init(word: span.original, meant: span.replacement, behind: behind)
    }

    /// What stands in front of the caret, and what will.
    public var original: String { word + behind }
    public var replacement: String { meant + behind }

    /// How many characters are taken back: what both begin with stays.
    var back: Int { original.count - inCommon }
    /// How many keys that takes, with those that are typed.
    var keys: Int { back + replacement.count - inCommon }
    /// Whether they are out soon enough (`CorrectionKeys.longestTyping`), by how fast the program takes them.
    ///
    /// In Messages somebody is mentioned with "@" and their name. Taken back and typed again that would be letters and nothing more, so a
    /// fix in front of it does not go in by itself there. (A suggestion leaves the mention alone: `TextChange`.)
    func isTypedSoonEnough(at pace: KeyPace, beforeReturn: Bool = false) -> Bool {
        if pace == .appForIPad, original.contains("@") { return false }
        return CorrectionKeys.typingTime(back: back, letters: keys - back, at: pace, beforeReturn: beforeReturn) <= CorrectionKeys.longestTyping + 1e-9
    }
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
    ///   - marks: what closed the last word since, in a terminal (`WordBeforeAMark`). Neither `text` nor `buffer` has it; it is typed anew too.
    ///   - pace: how fast the program takes keys.
    ///   - onScreen: in a terminal, the last of what it shows. Without that nothing is looked at again there: see `standsInOnePiece`.
    ///   - beforeReturn: the line is about to be sent. Then only where the word in front of Return would be fixed as well.
    public func secondLook(
        in text: String, buffer: KeystrokeBuffer, marks: String = "", asking second: SecondLook, for corrector: FastTypoCorrector,
        personalDictionary: Set<String>, before deadline: DispatchTime, pace: KeyPace, onScreen: String? = nil, beforeReturn: Bool = false, now: Date = Date()
    ) -> LiveFix? {
        guard second.isReady, DispatchTime.now() + SecondLook.shortestQuestion < deadline, !beforeReturn || WordBeforeReturn.mayBeFixed(in: text) else { return nil }
        let inTerminal = buffer.isTerminalApp
        if inTerminal && onScreen == nil { return nil }
        for word in corrector.wordsLeft(in: text, personalDictionary: personalDictionary, inTerminal: inTerminal) where SecondLook.wasTyped(word, in: buffer) {
            corrector.debugWord?.looksAgain(at: word)
            if inTerminal, let onScreen {
                let withMarks = SecondLook.Word(typed: word.typed, front: word.front, behind: word.behind + marks)
                guard SecondLook.standsInOnePiece(withMarks, in: onScreen) else {
                    corrector.debugWord?.stays(.brokenOnScreen)
                    continue
                }
            }
            var untilWord = buffer
            for _ in word.behind { untilWord.handleBackspace() }
            var fix: LiveFix?
            let find = { () -> (oldLength: Int, original: String, replacement: String)? in
                guard let meant = second.meant(by: word, before: deadline, isKnown: corrector.isAWordPeopleUse, debug: corrector.debugWord) else { return nil }
                let found = LiveFix(word: word.typed, meant: meant, behind: word.behind + marks)
                guard found.back <= SecondLook.furthestBack, found.isTypedSoonEnough(at: pace, beforeReturn: beforeReturn) else { return corrector.debugWord?.left(.tooFarBack) }
                fix = found
                return (word.typed.count, word.typed, meant)
            }
            let textUntilWord = String(text.dropLast(word.behind.count))
            let allowed = beforeReturn
                ? decideBeforeReturn(on: textUntilWord, fixer: find)
                : decideEarlier(on: textUntilWord, buffer: untilWord, typedSince: word.behind.count, now: now, fixer: find)
            if let fix, allowed != nil {
                // (without the marks, as `text` and `buffer` are)
                if !beforeReturn { wordInFrontChanged(LiveFix(word: fix.word, meant: fix.meant, behind: word.behind), in: text, buffer: buffer) }
                return fix
            }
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

    /// Whether a terminal shows the word and what stands behind it in one piece, with one space each, and nowhere with anything else between
    /// them. An editor there may have begun a new line and indented it: then Backspace would take back other characters than were counted.
    static func standsInOnePiece(_ word: Word, in onScreen: String) -> Bool {
        func isOfAWord(_ character: Character?) -> Bool { character.map { $0.isLetter || $0.isNumber } ?? false }
        let wordsBehind = word.behind.split(whereSeparator: \.isWhitespace)
        var end = onScreen.endIndex, stands = false
        while let found = onScreen.range(of: word.typed, options: .backwards, range: onScreen.startIndex..<end) {
            if !isOfAWord(onScreen[..<found.lowerBound].last), !isOfAWord(onScreen[found.upperBound...].first) {
                let behind = onScreen[found.upperBound...]
                if behind.hasPrefix(word.behind) {
                    stands = stands || !isOfAWord(behind.dropFirst(word.behind.count).first)
                } else if behind.prefix(2_000).split(whereSeparator: \.isWhitespace).starts(with: wordsBehind) {
                    return false
                }
            }
            end = found.lowerBound
        }
        return stands
    }
}

extension FastTypoCorrector {
    /// Whether a second look may come of it that the last word of `typedText` is finished. Nobody is asked, and nothing is kept: it is not
    /// known yet where that was typed, and it may be a password.
    public func mayTakeASecondLook(
        in typedText: String, personalDictionary: Set<String> = AppSettings.defaultPersonalDictionary, inTerminal: Bool = false
    ) -> Bool {
        let known = unknownWords
        defer { unknownWords = known }
        return !wordsLeft(in: typedText, personalDictionary: personalDictionary, inTerminal: inTerminal).isEmpty
    }

    /// The second look by itself, for a text that no keys are sent to and where nothing is remembered of what was put back (the Playground).
    public func secondLook(
        in text: String, asking second: SecondLook, personalDictionary: Set<String>, before deadline: DispatchTime, beforeReturn: Bool = false
    ) -> LiveFix? {
        guard second.isReady, !beforeReturn || WordBeforeReturn.mayBeFixed(in: text) else { return nil }
        for word in wordsLeft(in: text, personalDictionary: personalDictionary) {
            guard let meant = second.meant(by: word, before: deadline, isKnown: isAWordPeopleUse) else { continue }
            let fix = LiveFix(word: word.typed, meant: meant, behind: word.behind)
            if fix.back <= SecondLook.furthestBack { return fix }
        }
        return nil
    }

    /// The words near the end of `text` that no dictionary knows and that may get a second look now that the last word is finished, the
    /// one further back first. Nobody is asked. What kind of word it is decides, and not why it was left: see `mayBeASlip`.
    /// - Parameters:
    ///   - text: what stands in front of the caret, up to the end of the last word.
    ///   - inTerminal: `text` is a line typed there. Its first word may be the name of a command ("whatis grep") and is left alone. With a
    ///     capital it is none.
    func wordsLeft(
        in text: String, personalDictionary: Set<String> = AppSettings.defaultPersonalDictionary, inTerminal: Bool = false
    ) -> [SecondLook.Word] {
        let line = text[(text.lastIndex(where: \.isNewline).map { text.index(after: $0) } ?? text.startIndex)...]
        let tokens = line.split(separator: " ", omittingEmptySubsequences: false)
        // "set foo_bar to nul": next to a name from code, a word nobody knows is as a rule one too
        guard !tokens.contains(where: SecondLook.isANameFromCode) else { return [] }
        return (1...SecondLook.wordsBehind).reversed().compactMap { count in
            guard tokens.count > count, tokens.suffix(count).allSatisfy(SecondLook.isAWord) else { return nil }
            let typed = String(tokens[tokens.count - 1 - count])
            if inTerminal, typed.first?.isUppercase != true, tokens.dropLast(count + 1).allSatisfy(\.isEmpty) { return nil }
            let behind = tokens.suffix(count).map { " " + $0 }.joined()
            guard behind.count < SecondLook.furthestBack else { return nil }
            let untilWord = String(text.dropLast(behind.count))
            guard mayBeASlip(typed, endOf: untilWord, behind: behind, personalDictionary: personalDictionary),
                  !SlippedSpace.lacksItsFirstLetter(in: Self.lastWord(of: untilWord.dropLast(typed.count)), typed),
                  !SlippedSpace.hasALetterOfTheNext(typed, behind: String(behind.dropFirst()))
            else { return nil }
            return SecondLook.Word(typed: typed, front: WordChoiceContext.sentenceInFront(ofTrailingWord: typed, in: untilWord) ?? "", behind: behind)
        }
    }

    /// A word in small letters that no dictionary and no list knows: not the personal one, not the names of companies and tools, not
    /// British spelling, not the words in use. And no name that is only missing its capital ("saskia"). Or the same as the first word of a
    /// sentence, with a capital (FirstWord.swift).
    /// - Parameter behind: what was typed behind it since. The spell checker tells the language by it as well.
    func mayBeASlip(_ word: String, endOf text: String, behind: String = "", personalDictionary: Set<String>) -> Bool {
        let small = word.lowercased()
        guard word.count >= 3, Self.isPlainLowercaseWord(word) || Self.hasOnlyAFirstCapital(word) && Self.opensASentence(word, endOf: text),
              !word.hasSuffix("'s"), !personalDictionary.contains(small), !sessionIgnoredWords.contains(small),
              !Self.developerLexicon.contains(small), !GrammarGuardData.technicalWords.contains(small),
              !CompanyNames.isUnlikeAnyWord(small), !CompanyNames.nearAWord.contains(small),
              !WordLists.shared.isInUse(small), !GrammarGuard.isDrawnOut(small)
        else { return false }
        // Every key asks about the last words, twice, and the spell checker is another process, which a busy Mac can keep waiting
        if let known = unknownWords[word + behind] { return known }
        let isUnknown = isMisspelt(word, endOf: text, behind: behind) && !isSpelledRight(small) && !isSpelledRight(small, language: "en_GB")
            && !isSpelledRight(small.prefix(1).uppercased() + small.dropFirst())
        if unknownWords.count >= 8 { unknownWords.removeAll() }
        unknownWords[word + behind] = isUnknown
        return isUnknown
    }

    /// A word that may come in: people use it, and the spell checker knows it too.
    func isAWordPeopleUse(_ word: String) -> Bool {
        (WordLists.shared.isInUse(word) || GrammarGuardData.contractionsWithoutApostrophe.values.contains(word)) && isSpelledRight(word)
    }

    /// What comes in for a word that was left when `meant` was read out of it, or nil to leave it. What keeps a word from being changed at its
    /// end (`correctWord`) keeps it from that when there are words behind it, however sure the model is.
    static func comingIn(_ meant: String, for typed: String) -> String? {
        let checker = NSSpellChecker.shared
        func cost(_ word: String) -> Double { Slip.cost(typed: typed, meant: word) }
        func isRight(_ word: String, in language: String) -> Bool {
            checker.checkSpelling(of: word, startingAt: 0, language: language, wrap: false, inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound
        }
        // "tyres" for "tires", which no rule makes of it
        let others = GrammarGuardData.writtenBothWays.filter { $0.contains(meant) }.flatMap { $0 }.filter { $0 != meant }.sorted()
        // "infact" is two words, and not "intact"
        guard GrammarGuardData.writtenAsOne[typed] == nil,
              let word = inTheEnglish(of: typed, meant, others: others, isBritish: {
                  // ("four" is no British "for", nor "filled" a "filed": of the short words, those in use that are right on both sides.
                  // And "lettres" is French)
                  isRight($0, in: "en_GB") && $0 != "lettres"
                      && !(meant.count < 8 && WordLists.shared.isInUse($0) && isRight($0, in: "en_US") && isRight(meant, in: "en_GB"))
              }),
              // "vnext" is a name and not "next". Here "eshop" is one too: where the finger clearly hit two keys, the word was put right at its end
              !Slip.isALetterInFront(of: word, typed: typed, twoKeysAtOnce: false),
              // "kyu" may be somebody, and not "you"
              !SureFixes.mayBeSomebody(typed, insteadOf: word),
              // Nobody is told a politer word for the one that is as near
              !UnofferedWords.oneEditFrom(typed).contains(where: { $0 != word && cost($0) <= cost(word) })
        else { return nil }
        // "airtag" is a name without its capitals, and not "airbag"
        let range = NSRange(location: 0, length: (typed as NSString).length)
        let guesses = checker.guesses(forWordRange: range, in: typed, language: "en_US", inSpellDocumentWithTag: 0) ?? []
        return guesses.contains { $0.lowercased() == typed } ? nil : word
    }
}
