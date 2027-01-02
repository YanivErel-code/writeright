import AppKit
import Foundation

/// The check that stands between a grammar model and the user.
///
/// A model proposes a corrected text. GrammarGuard lines that proposal up with what the user typed,
/// word by word, and judges every change. A change that is a repair is kept; a change that cannot
/// be shown to be one is dropped and the user's own word stays. The text that may be offered is
/// rebuilt from the kept changes, so one invented word no longer spoils a reply full of good
/// repairs, and no longer gets through together with them. When nothing is left, nothing is offered.
///
/// A change is judged by itself where it stands by itself, and together with its neighbours where
/// it does not: "your" -> "you are" is one change of two words, and a form of a word that only
/// fits next to a word the check refuses ("thanks" -> "thank" + "you") is refused with it. The
/// check never offers a text that neither the writer nor the model wrote in that place.
///
/// The rules. Every list of words they use is data in GrammarGuardData.
///
///   PROTECTED    A stretch that is a code and not a word is never changed, dropped, added or given
///                a punctuation mark: anything with a digit, a web or e-mail address, a path, a
///                command flag, an @name or #tag, an identifier (capitals inside, an underscore),
///                a word in capitals that is not a plain English word, letters that read as a
///                hexadecimal number ("deadbeef"), a word of the personal dictionary in any of
///                the shapes it is typed in (`PersonalWords`). See `isProtected`. A code made of small letters only ("buildbox", "webadmin") cannot
///                be told from a misspelt word by its looks: it is kept because no rule below
///                reaches it (it is not split, not put into capitals, and repaired only into a
///                word a slip away). A word typed with a capital in the middle of a sentence is a
///                name and stays as typed, and so does a word typed small that the dictionary
///                knows with a capital ("marta"). A text without a single dictionary word is not
///                sent to a model at all (`hasSomethingToProofread`) and gets nothing offered.
///   APOSTROPHE   "dont" -> "don't", "thats" -> "that's": only the listed contractions, never a
///                plural ("cats" is not "cat's"). A form that is a word of its own ("well", "its",
///                "shell", "id") becomes the contraction only where the sentence shows it is one.
///   CONFUSABLE   A swap inside a group of words that are mistaken for each other
///                (their/there/they're, then/than, piece/peace): `confusableGroups`. For the common
///                groups a small test of the words around decides which member the sentence calls
///                for (`groupWordFits`); for the others the check only knows the swap is a known
///                slip and not an invention.
///   FORM         Another form of the same word, where a word next to it calls for that form.
///                Number: "a", "every" before a noun, a number above one before a noun,
///                "he" or "the system" before a verb, "they" or "the reports" before a verb. The
///                base form after "did", "to" or "can"; the participle directly after "have"; the
///                -ing form after "be" or a preposition; the past only when the verb's own clause
///                names a past time (yesterday, last week, ago) or follows a clause in the past.
///   SPELLING     A word the dictionary does not know may become a dictionary word that is a likely
///                slip of the fingers away, when none of the macOS spell checker's own suggestions
///                is a likelier one: "intenal" becomes "internal" and never "intention", "traking"
///                becomes "tracking" and never "trading". See `Slip`. Not next to another word the
///                dictionary does not know and the model left alone: that is another language.
///   JOINED/SPLIT "air port" -> "airport"; "everytime" -> "every time" from a fixed list.
///   SMALL WORDS  A word is removed only when it is "the", "a", "and", "or", "of", "to" or "for"
///                standing twice, "the" in front of a word that takes none ("the there"), or
///                "more" in front of a comparative. A word is added only where a short list says
///                the grammar calls for it ("she going" -> "she is going", "want go" -> "want to go").
///
///   A correctly spelt word is never replaced by a different word outside these rules, no word
///   that carries meaning is ever added or removed, and a word that was only moved is put back.
///   `Latitude.wide`, for a model that has shown it reads the sentence, also lets a correctly spelt
///   word become a word one likely slip away ("dose" -> "does"), outside a list of words that turn
///   the meaning round.
///
///   CAPITALS AND MARKS  "i" -> "I" and "monday" -> "Monday" are repairs. A capital at the start of
///                a sentence and a full stop or question mark at the very end are style: they are
///                kept only together with a repair, never on a code, a full stop only on a
///                statement, a question mark only on a question, no mark where the check cannot
///                tell which it is, and an existing mark is never changed. A question mark alone is
///                a repair where the writer began the question with a capital. No other punctuation
///                is touched: where a comma goes is the writer's choice.
public enum GrammarGuard {
    // MARK: How far a model is trusted

    /// How much a model may change. The rules that stop damage are the same for both.
    public enum Latitude: String, Sendable {
        /// For a model that does not read the sentence: an earlier bundled model, and any model
        /// nothing is known about.
        case strict
        /// For a larger model: a correctly spelt word may also become a word one likely slip away,
        /// and a misspelt word may become any of the spell checker's suggestions for it.
        case wide
        /// For the larger model that was trained for WriteRight and measured (`MeasuredModel.larger`):
        /// every kind of change it was counted to be right in, see GrammarGuardMeasured.swift.
        case measuredLarger = "measured-larger"
        /// The same for the small one (`MeasuredModel.small`): fewer kinds.
        case measuredSmall = "measured-small"
        /// For a model that says how sure it was of each word (`MeasuredModel.isReader`): its own
        /// confidence decides, behind a shield, see GrammarGuardConfidence.swift. Without a confidence
        /// nothing is offered.
        case byConfidence = "by-confidence"

        /// A model file of this size or more is a model of some billion parameters.
        public static let bytesOfALargerModel: UInt64 = 1_000_000_000

        /// The latitude for a local model file: wide from one gigabyte up, strict below it and
        /// for the models that come or came with the app, whatever their size.
        public static func forModel(atPath path: String) -> Latitude {
            if let claimed = MeasuredModel.named(in: path), claimed == .small || claimed.isReader { return .strict }
            let attributes = try? FileManager.default.attributesOfItem(atPath: path)
            let size = (attributes?[.size] as? NSNumber)?.uint64Value ?? 0
            return size >= bytesOfALargerModel ? .wide : .strict
        }
    }

    // MARK: What a review returns

    /// Why a change was kept or dropped.
    public enum Reason: String, Sendable {
        // Kept
        case apostrophe = "an apostrophe"
        case writtenOut = "a contraction without its apostrophe, written out"
        case confusable = "a swap inside a group of confused words"
        case wordForm = "another form of the same word"
        case spelling = "a close spelling of a word the dictionary does not know"
        case nearWord = "a word one slip away, from a model that reads the sentence"
        case capital = "a capital letter the word needs"
        case joined = "two words that are one"
        case split = "one word that is two"
        case doubledWord = "a word that stood twice"
        case smallWord = "a small grammar word the grammar calls for"
        case sentenceCapital = "a capital at the start of a sentence"
        case endMark = "a mark at the end of the text"
        case sure = "another word, and the model was sure of it"
        // Dropped
        case protected = "a code, number or name that must stay as typed"
        case notAWord = "not a dictionary word"
        case notClose = "too far from the word that was typed"
        case closerWordExists = "the spell checker knows a likelier word"
        case differentWord = "a correctly spelt word replaced by a different one"
        case formNotCalledFor = "nothing next to the word calls for this form"
        case wrongWordOfTheGroup = "the words around it call for the other word of the group"
        case wordAdded = "a word added"
        case wordRemoved = "a word removed"
        case punctuation = "punctuation changed"
        case capitals = "capitals changed"
        case styleOnly = "only capitals and marks, no repair"
        case ambiguous = "could be either of two confused words"
        case moved = "a word moved to another place"
        case partOfARefusedChange = "only right together with a change that was refused"
        case halfOfAWord = "half of a word with a space in it"
        case foreignWords = "next to a word the dictionary does not know: another language"
        case tooManyLookups = "too many unknown words to check"
        case notSure = "the model was not sure enough"
        case lineBreak = "a line break would be lost"
        case turnedRound = "it would say something else: yes for no, another number, day or person"
    }

    /// One change the proposal makes to the text, and what was decided about it.
    public struct Change: Equatable, Sendable {
        /// The word or words as typed; empty when the proposal adds a word.
        public let from: String
        /// What the proposal puts there; empty when it removes the word.
        public let to: String
        public let kept: Bool
        public let reason: Reason

        // Only for `Latitude.byConfidence`; nil for every other model.

        /// What kind of change it is: each kind has a threshold of its own (`Thresholds`).
        public let changeClass: ChangeClass?
        /// For a word put for another one: how far it is from the typed one.
        public let reach: Reach?
        /// How sure the model was of it, from 0 to 1.
        public let confidence: Double?
        /// The word of the original it is about, counted from 0; for an added word the one it was put in
        /// front of.
        public let place: Int?
        /// Changes with the same number are kept or dropped together. Nil for one that stands by itself.
        public let group: Int?

        init(
            from: String, to: String, kept: Bool, reason: Reason,
            changeClass: ChangeClass? = nil, reach: Reach? = nil, confidence: Double? = nil, place: Int? = nil, group: Int? = nil
        ) {
            self.from = from
            self.to = to
            self.kept = kept
            self.reason = reason
            self.changeClass = changeClass
            self.reach = reach
            self.confidence = confidence
            self.place = place
            self.group = group
        }

        /// The same change, dropped for `reason`.
        func dropped(_ reason: Reason) -> Change {
            Change(from: from, to: to, kept: false, reason: reason, changeClass: changeClass, reach: reach, confidence: confidence, place: place, group: group)
        }
    }

    public struct Review: Sendable {
        /// The text that may be offered. Equal to the original when nothing is left to offer.
        public let text: String
        public let changes: [Change]
        public var kept: [Change] { changes.filter(\.kept) }
        public var dropped: [Change] { changes.filter { !$0.kept } }
    }

    // MARK: Limits

    /// Longer than anything the app sends: not worth lining up, and nothing is offered.
    static let mostWordsOfAText = 400
    static let mostWordsOfAProposal = 600
    /// How many words one review may ask the macOS spell checker about that it has not seen
    /// before (about a tenth of a millisecond each). The check asks about the words that change
    /// and the words next to them: for a text in which every word is misspelt that was
    /// measured at three and a half questions a word. A review that needs more than this is
    /// stopped, and nothing is offered for it.
    static func dictionaryQuestionsForOneReview(words: Int) -> Int { 150 + 4 * words }
    /// The spell checker's suggestions and corrections are the slow part (2 to 20 ms a word):
    /// each is asked for at most this often in one review, a little more often in a long
    /// text. A misspelt word beyond that stays as typed.
    static func suggestionListsForOneReview(words: Int) -> Int { min(40, 12 + words / 10) }
    /// The spell checker's list for a misspelt word goes from the likely to the far-fetched.
    /// `Latitude.wide` lets a model pick from the front of it.
    static let firstSuggestionsAModelMayChooseFrom = 4

    // MARK: Entry points

    /// The text that may be offered for `proposed`, or `original` itself when nothing may.
    public static func offer(
        original: String,
        proposed: String,
        personalDictionary: Set<String> = AppSettings.defaultPersonalDictionary,
        latitude: Latitude = .strict,
        typoFixes: [String: String] = [:]
    ) -> String {
        review(original: original, proposed: proposed, personalDictionary: personalDictionary, latitude: latitude,
               typoFixes: typoFixes).text
    }

    /// False when the text has nothing a proofreader could repair: it is nothing but codes,
    /// numbers and names, or there is not one word of the dictionary in it (a host name, a
    /// letters-only code, a name typed small, another language), or it is longer than the check
    /// goes through. Such a text is not sent to a model at all.
    public static func hasSomethingToProofread(
        _ text: String,
        personalDictionary: Set<String> = AppSettings.defaultPersonalDictionary
    ) -> Bool {
        let protectedWords = Set(personalDictionary.map { $0.lowercased() })
        let tokens = tokenize(text)
        // Longer than the check goes through: nothing would be offered for the reply
        guard tokens.count <= mostWordsOfAText else { return false }
        let budget = LookupBudget(questions: dictionaryQuestionsForOneReview(words: tokens.count))
        return LookupBudget.$current.withValue(budget) {
            tokens.contains { isAWordToProofread($0, protectedWords: protectedWords) }
        }
    }

    /// The words of `text` nobody could read: small letters, in no dictionary, and neither a code,
    /// a name typed small nor a technical word. When nothing is offered for a text that has one, it
    /// is not free of mistakes: the mistake was seen and it is not clear what was meant.
    public static func unknownWords(in text: String, personalDictionary: Set<String>) -> [String] {
        let protectedWords = Set(personalDictionary.map { $0.lowercased() })
        let tokens = tokenize(text)
        guard tokens.count <= mostWordsOfAText else { return [] }
        let budget = LookupBudget(questions: dictionaryQuestionsForOneReview(words: tokens.count))
        return LookupBudget.$current.withValue(budget) {
            var found: [String] = []
            for (place, token) in tokens.enumerated() {
                let word = token.lower
                guard word.filter(\.isLetter).count >= 3, !isProtected(token, protectedWords: protectedWords),
                      // a capital anywhere but at the start makes it a name
                      token.core == word || place == 0,
                      !found.contains(word),
                      !FastTypoCorrector.developerLexicon.contains(word), !GrammarGuardData.shortForms.contains(word), !CompanyNames.isUnlikeAnyWord(word),
                      !Lexicon.shared.isKnown(word), !Lexicon.shared.isKnown(straighten(token.core)),
                      !Lexicon.shared.inDictionary(capitalisingFirstLetter(word))
                else { continue }
                found.append(word)
            }
            return found
        }
    }

    /// True when `word` (one stretch without white space) is a code and not a word to proofread.
    public static func isProtected(_ word: String, personalDictionary: Set<String> = []) -> Bool {
        guard let token = tokenize(word).first else { return false }
        return isProtected(token, protectedWords: Set(personalDictionary.map { $0.lowercased() }))
    }

    public static func review(
        original: String,
        proposed: String,
        personalDictionary: Set<String> = AppSettings.defaultPersonalDictionary,
        latitude: Latitude = .strict,
        typoFixes: [String: String] = [:],
        confidence: ReplyConfidence? = nil
    ) -> Review {
        review(original: original, proposed: proposed, personalDictionary: personalDictionary, latitude: latitude,
               typoFixes: typoFixes, dictionaryQuestions: nil, confidence: confidence)
    }

    /// The same with the number of dictionary questions given: for testing the limit.
    static func review(
        original: String,
        proposed: String,
        personalDictionary: Set<String>,
        latitude: Latitude,
        typoFixes: [String: String] = [:],
        dictionaryQuestions: Int?,
        kinds: Set<Kind>? = nil,
        confidence: ReplyConfidence? = nil,
        thresholds: Thresholds = .standard
    ) -> Review {
        guard original != proposed else { return Review(text: original, changes: []) }
        let questions = dictionaryQuestions ?? dictionaryQuestionsForOneReview(words: original.split(whereSeparator: \.isWhitespace).count)
        let budget = LookupBudget(questions: questions)
        let review = LookupBudget.$current.withValue(budget) {
            latitude == .byConfidence
                ? reviewByConfidence(original: original, proposed: proposed, personalDictionary: personalDictionary, confidence: confidence, thresholds: thresholds)
                : reviewWithinBudget(original: original, proposed: proposed, personalDictionary: personalDictionary, latitude: latitude, typoFixes: typoFixes,
                                     kinds: kinds ?? latitude.kinds)
        }
        DebugCheck.current?.wants(review.changes, tooManyLookups: budget.ranOut) {
            limit(for: $0, in: original, personalDictionary: personalDictionary, thresholds)
        }
        guard budget.ranOut else { return review }
        // Words the spell checker was not asked about were taken for unknown: no decision made
        // after that point can be relied on, so nothing is offered.
        let changes = review.changes.map { $0.dropped($0.kept ? .tooManyLookups : $0.reason) }
        return Review(text: original, changes: changes)
    }

    private static func reviewWithinBudget(
        original: String, proposed: String, personalDictionary: Set<String>, latitude: Latitude, typoFixes: [String: String],
        kinds: Set<Kind>
    ) -> Review {
        let nothing = Review(text: original, changes: [])
        let a = tokenize(original)
        let b = tokenize(proposed)
        guard !a.isEmpty, a.count <= mostWordsOfAText, b.count <= mostWordsOfAProposal else { return nothing }

        var context = Context(a: a, b: b, protectedWords: Set(personalDictionary.map { $0.lowercased() }), latitude: latitude, typoFixes: typoFixes, kinds: kinds)
        guard a.contains(where: { isAWordToProofread($0, protectedWords: context.protectedWords) }) else { return nothing }
        context.suggestionListsLeft = suggestionListsForOneReview(words: a.count)

        let steps = align(a, b)
        for step in steps {
            switch step {
            case .remove(let i): context.removedWords.insert(a[i].lower)
            case .add(let j, _): context.addedWords.insert(b[j].lower)
            case .same(let i, let j), .change(let i, let j): context.partner[i] = j
            default: break
            }
        }

        // Every step in the order of the text, so that a step can read what was decided about
        // the word in front of it.
        var pieces: [Piece] = []
        var additions: [(piece: Int, step: Int)] = []
        var k = 0
        while k < steps.count {
            if k + 1 < steps.count,
               let piece = judgeWrittenOut(steps[k], steps[k + 1], &context) ?? judgeNeedlessHyphen(steps[k], steps[k + 1], context)
            {
                pieces.append(piece)
                k += 2
            } else if case .add = steps[k] {
                // An added word is judged last: it reads the words on both sides as repaired
                additions.append((pieces.count, k))
                pieces.append(Piece(gap: "", original: "", repaired: ""))
                k += 1
                continue
            } else {
                pieces.append(judge(steps[k], &context))
                k += 1
            }
            if let piece = pieces.last, let i = piece.index {
                if piece.wordChange != nil, let word = piece.repairedWord { context.repaired[i] = word }
                if piece.isRepair, piece.repaired.isEmpty { context.gone.insert(i) }
                if let second = piece.joinedWith, let word = piece.repairedWord {
                    context.gone.insert(i)
                    context.repaired[second] = word
                }
            }
        }
        for addition in additions {
            pieces[addition.piece] = judge(steps[addition.step], &context)
        }
        withdrawWhatLeansOnARefusedChange(&pieces)
        withdrawRepairsNextToAnotherLanguage(&pieces, steps: steps, context)
        withdrawRepairsAmongUnknownWords(&pieces, context)
        return putTogether(pieces, original: original)
    }

    /// The text the pieces make, and every change with what was decided about it.
    static func putTogether(_ pieces: [Piece], original: String) -> Review {
        // Capitals at the start of a sentence and a mark at the end are style. They come along with
        // a repair, and are not offered by themselves.
        let hasRepair = pieces.contains { $0.isRepair }
        var changes: [Change] = []
        var text = ""
        for piece in pieces {
            let part = piece.render(withStyle: hasRepair)
            if !part.isEmpty {
                if text.isEmpty {
                    text = part.trimmingCharacters(in: .whitespacesAndNewlines)
                } else if part.first?.isWhitespace == true {
                    text += part
                } else {
                    text += " " + part
                }
            }
            for change in piece.changes {
                if change.kept && !hasRepair && (change.reason == .sentenceCapital || change.reason == .endMark) {
                    changes.append(change.dropped(.styleOnly))
                } else {
                    changes.append(change)
                }
            }
        }
        guard hasRepair else { return Review(text: original, changes: changes) }
        return Review(text: text, changes: changes)
    }

    // MARK: - Tokens

    struct Token {
        /// The white space in front of the token.
        let gap: String
        /// The token as typed: everything up to the next white space.
        let text: String
        /// Marks in front of the word, the word, marks after it.
        let lead: String
        let core: String
        let trail: String
        /// The word in small letters, with a typewriter apostrophe.
        let lower: String
    }

    static func tokenize(_ text: String) -> [Token] {
        var tokens: [Token] = []
        var gap = ""
        var current = ""
        func flush() {
            guard !current.isEmpty else { return }
            tokens.append(makeToken(gap: gap, text: current))
            gap = ""
            current = ""
        }
        for character in text {
            if character.isWhitespace {
                flush()
                gap.append(character)
            } else {
                current.append(character)
            }
        }
        flush()
        return tokens
    }

    private static func makeToken(gap: String, text: String) -> Token {
        let characters = Array(text)
        var start = 0
        var end = characters.count
        while start < end, !(characters[start].isLetter || characters[start].isNumber) { start += 1 }
        while end > start, !(characters[end - 1].isLetter || characters[end - 1].isNumber) { end -= 1 }
        let core = String(characters[start..<end])
        return Token(
            gap: gap,
            text: text,
            lead: String(characters[0..<start]),
            core: core,
            trail: String(characters[end...]),
            lower: straighten(core).lowercased()
        )
    }

    static func straightened(_ word: String) -> String { straighten(word) }

    private static func straighten(_ word: String) -> String {
        word.replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "\u{2018}", with: "'")
    }

    /// Letters, with apostrophes and hyphens inside: a word a dictionary could know.
    static func isPlainWord(_ core: String) -> Bool {
        guard let first = core.unicodeScalars.first, let last = core.unicodeScalars.last else { return false }
        func isASCIILetter(_ scalar: Unicode.Scalar) -> Bool {
            (scalar.value >= 65 && scalar.value <= 90) || (scalar.value >= 97 && scalar.value <= 122)
        }
        guard isASCIILetter(first), isASCIILetter(last) else { return false }
        return straighten(core).unicodeScalars.allSatisfy { isASCIILetter($0) || $0 == "'" || $0 == "-" }
    }

    private static let codeCharacters = Set("@#/\\_=<>|`$%^*{}[]+~&")
    private static let hexLetters = Set("abcdef")

    static func isProtected(_ token: Token, protectedWords: Set<String>) -> Bool {
        let text = token.text
        // Nothing but marks ("€", "-", "&"): not a word
        if token.core.isEmpty { return true }
        if text.contains(where: { $0.isNumber }) { return true }
        if text.contains(where: { codeCharacters.contains($0) }) { return true }
        // A command flag: -v, --delete
        if text.hasPrefix("-"), text.dropFirst().first.map({ $0.isLetter || $0 == "-" }) == true { return true }
        // Anything but plain letters inside the word: a dot (example.com, file.txt), a colon (host:port)
        if !isPlainWord(token.core) { return true }
        // Capitals inside the word: an identifier or a trade name (camelCase, MagSafe)
        let letters = token.core.filter(\.isLetter)
        let capitals = letters.filter(\.isUppercase).count
        if capitals > 0, capitals < letters.count, letters.dropFirst().contains(where: \.isUppercase) { return true }
        // A word in capitals that is not a plain English word
        if letters.count >= 2, capitals == letters.count {
            let lower = token.lower
            if letters.count <= 3 || GrammarGuardData.alwaysProtectedCapitals.contains(lower) { return true }
            if FastTypoCorrector.preservedAcronyms.contains(token.core.uppercased()) { return true }
            if !Lexicon.shared.inDictionary(lower) { return true }
        }
        // A word of the personal dictionary, also in capitals or with "'s"
        if PersonalWords.word(in: token.core, of: protectedWords) != nil { return true }
        // Six or more letters, all of them hexadecimal digits, and not a word: "deadbeef", "cafebabe"
        if letters.count >= 6, token.lower.allSatisfy({ hexLetters.contains($0) }), !Lexicon.shared.inDictionary(token.lower) {
            return true
        }
        return false
    }

    /// A word of the dictionary that is not a code: something a proofreader could have an
    /// opinion about. A text without one is not proofread.
    static func isAWordToProofread(_ token: Token, protectedWords: Set<String>) -> Bool {
        guard token.core.filter(\.isLetter).count >= 2, !isProtected(token, protectedWords: protectedWords) else { return false }
        return Lexicon.shared.isKnown(token.lower) || Lexicon.shared.isKnown(straighten(token.core))
    }

    // MARK: - Lining up

    enum Step {
        case same(Int, Int)
        case change(Int, Int)
        case remove(Int)
        /// Token `Int` of the proposal, put in before token `before` of the original.
        case add(Int, before: Int)
        /// Tokens `Int` and the next one of the original became one token of the proposal.
        case join(Int, Int)
        /// One token of the original became token `Int` and the next one of the proposal.
        case split(Int, Int)
    }

    /// Lines the proposal up with the original. A token is paired with the token it most resembles,
    /// so a replaced word is one change, and two words that became one (or one that became two)
    /// are seen as that.
    static func align(_ a: [Token], _ b: [Token]) -> [Step] {
        // The same words at the start and at the end of both texts line up with themselves:
        // only the stretch between them has to be worked out.
        var head = 0
        while head < a.count, head < b.count, a[head].text == b[head].text { head += 1 }
        var tail = 0
        while tail < a.count - head, tail < b.count - head,
              a[a.count - 1 - tail].text == b[b.count - 1 - tail].text
        {
            tail += 1
        }
        // One word of the unchanged start and end stays in the middle part, so that two words
        // that became one across the border are still seen as that.
        head = max(0, head - 1)
        tail = max(0, tail - 1)
        var steps: [Step] = (0..<head).map { .same($0, $0) }
        steps += alignMiddle(a, b, from: head, aEnd: a.count - tail, bEnd: b.count - tail)
        steps += (0..<tail).map { .same(a.count - tail + $0, b.count - tail + $0) }
        return steps
    }

    private static func alignMiddle(_ a: [Token], _ b: [Token], from offset: Int, aEnd: Int, bEnd: Int) -> [Step] {
        let n = aEnd - offset, m = bEnd - offset
        if n == 0 { return (0..<m).map { .add(offset + $0, before: offset) } }
        if m == 0 { return (0..<n).map { .remove(offset + $0) } }
        // Every word of one text is compared with the words near its place in the other: on bytes,
        // which is many times faster than on characters and the same thing for English words.
        let aBytes = (0..<n).map { Array(a[offset + $0].lower.utf8) }
        let bBytes = (0..<m).map { Array(b[offset + $0].lower.utf8) }
        var distance = EditDistance()
        func changeCost(_ i: Int, _ j: Int) -> Double {
            let x = a[offset + i], y = b[offset + j]
            if x.text == y.text { return 0 }
            let xb = aBytes[i], yb = bBytes[j]
            if xb == yb { return 0.2 }
            // Two words the rules know as a pair belong together, however little they look alike
            // ("me" and "I", "is" and "are"). Only looked for near the same place in the text.
            if abs(i - j) <= 4, xb.count <= 12, yb.count <= 12 {
                if GrammarGuardData.confusablePartners[x.lower]?.contains(y.lower) == true { return 0.3 }
                if !Inflection.relations(from: x.lower, to: y.lower).isEmpty { return 0.3 }
            }
            return 0.4 + 1.5 * Double(distance.between(xb, yb)) / Double(max(xb.count, yb.count, 1))
        }
        // Two words became one only when the two, run together, are that word or one letter away
        // from it ("air port", "in eternal" -> "internal"). One of the two simply dropped is not that.
        func joinCost(_ i: Int, _ j: Int) -> Double {
            let first = a[offset + i], second = a[offset + i + 1], to = b[offset + j]
            guard first.trail.isEmpty, second.lead.isEmpty, first.lower != to.lower, second.lower != to.lower
            else { return .infinity }
            let together = aBytes[i].count + aBytes[i + 1].count
            guard abs(together - bBytes[j].count) <= 1 else { return .infinity }
            let d = distance.between(aBytes[i] + aBytes[i + 1], bBytes[j])
            guard d == 0 || (d == 1 && bBytes[j].count >= 6) else { return .infinity }
            return 0.5 + 0.2 * Double(d)
        }
        // One word became two only when the two, run together, are exactly that word ("everytime").
        func splitCost(_ i: Int, _ j: Int) -> Double {
            guard b[offset + j].trail.isEmpty, b[offset + j + 1].lead.isEmpty, !aBytes[i].isEmpty,
                  aBytes[i].count == bBytes[j].count + bBytes[j + 1].count,
                  aBytes[i] == bBytes[j] + bBytes[j + 1]
            else { return .infinity }
            return 0.5
        }

        // A word is only compared with the words near its own place in the other text: further
        // away than the two texts differ in length, plus a dozen words, nothing lines up that
        // would be a repair. This keeps a long selection (1,500 characters) as quick as a sentence.
        let reach = abs(n - m) + 12
        let width = m + 1
        var cost = [Double](repeating: .infinity, count: (n + 1) * width)
        cost[0] = 0
        for i in 0...n {
            let low = max(0, i - reach), high = min(m, i + reach)
            guard low <= high else { continue }
            for j in low...high {
                if i == 0 && j == 0 { continue }
                var best = Double.infinity
                if i > 0 { best = min(best, cost[(i - 1) * width + j] + 1) }
                if j > 0 { best = min(best, cost[i * width + j - 1] + 1) }
                if i > 0 && j > 0 { best = min(best, cost[(i - 1) * width + j - 1] + changeCost(i - 1, j - 1)) }
                if i > 1 && j > 0 { best = min(best, cost[(i - 2) * width + j - 1] + joinCost(i - 2, j - 1)) }
                if i > 0 && j > 1 { best = min(best, cost[(i - 1) * width + j - 2] + splitCost(i - 1, j - 2)) }
                cost[i * width + j] = best
            }
        }

        var steps: [Step] = []
        var i = n, j = m
        func near(_ x: Double, _ y: Double) -> Bool { abs(x - y) < 1e-9 }
        while i > 0 || j > 0 {
            let here = cost[i * width + j]
            if i > 0 && j > 0 && near(here, cost[(i - 1) * width + j - 1] + changeCost(i - 1, j - 1)) {
                let same = a[offset + i - 1].text == b[offset + j - 1].text
                steps.append(same ? .same(offset + i - 1, offset + j - 1) : .change(offset + i - 1, offset + j - 1))
                i -= 1
                j -= 1
            } else if i > 1 && j > 0 && near(here, cost[(i - 2) * width + j - 1] + joinCost(i - 2, j - 1)) {
                steps.append(.join(offset + i - 2, offset + j - 1))
                i -= 2
                j -= 1
            } else if i > 0 && j > 1 && near(here, cost[(i - 1) * width + j - 2] + splitCost(i - 1, j - 2)) {
                steps.append(.split(offset + i - 1, offset + j - 2))
                i -= 1
                j -= 2
            } else if i > 0 && near(here, cost[(i - 1) * width + j] + 1) {
                steps.append(.remove(offset + i - 1))
                i -= 1
            } else {
                steps.append(.add(offset + j - 1, before: offset + i))
                j -= 1
            }
        }
        return steps.reversed()
    }

    /// Single letters added, removed or replaced. The two rows it works in are kept between
    /// calls: lining up a long text asks for tens of thousands of distances.
    struct EditDistance {
        private var previous: [Int] = []
        private var current: [Int] = []

        mutating func between(_ x: [UInt8], _ y: [UInt8]) -> Int {
            // What both words start and end with costs nothing
            var start = 0
            var xEnd = x.count, yEnd = y.count
            while start < xEnd, start < yEnd, x[start] == y[start] { start += 1 }
            while xEnd > start, yEnd > start, x[xEnd - 1] == y[yEnd - 1] {
                xEnd -= 1
                yEnd -= 1
            }
            let n = xEnd - start, m = yEnd - start
            if n == 0 { return m }
            if m == 0 { return n }
            if previous.count < m + 1 {
                previous = [Int](repeating: 0, count: m + 1)
                current = [Int](repeating: 0, count: m + 1)
            }
            for j in 0...m { previous[j] = j }
            for i in 1...n {
                current[0] = i
                let xi = x[start + i - 1]
                for j in 1...m {
                    let replace = previous[j - 1] + (xi == y[start + j - 1] ? 0 : 1)
                    current[j] = min(replace, previous[j] + 1, current[j - 1] + 1)
                }
                swap(&previous, &current)
            }
            return previous[m]
        }
    }

    static func editDistance(_ x: [UInt8], _ y: [UInt8]) -> Int {
        var distance = EditDistance()
        return distance.between(x, y)
    }

    // MARK: - Judging one step

    struct Context {
        let a: [Token]
        /// (Only the check by confidence changes it: `measureReaches`.)
        var b: [Token]
        let protectedWords: Set<String>
        let latitude: Latitude
        /// What the instant typo fixer had made of a word before the model was asked.
        let typoFixes: [String: String]
        /// What a measured model may do beyond the common rules (`Latitude.kinds`).
        var kinds: Set<Kind> = []
        var suggestionListsLeft = 12
        /// The words the proposal takes out of the text somewhere, and the words it puts in.
        var removedWords: Set<String> = []
        var addedWords: Set<String> = []
        /// For a token of the original that the proposal keeps or replaces: the token it became.
        var partner: [Int: Int] = [:]
        /// For a token of the original whose word was repaired: the word it is now, in small letters.
        var repaired: [Int: String] = [:]

        func isProtected(_ token: Token) -> Bool { GrammarGuard.isProtected(token, protectedWords: protectedWords) }

        /// The word of the original at `index`, in small letters, a missing apostrophe put back
        /// into a negation. Empty outside the text.
        func word(_ index: Int) -> String {
            guard index >= 0, index < a.count else { return "" }
            return GrammarGuardData.negationsWithoutApostrophe[a[index].lower] ?? a[index].lower
        }

        /// The same, but the repaired word where the check has already kept a repair: what will
        /// stand there in the text that is offered.
        func wordNow(_ index: Int) -> String { repaired[index] ?? word(index) }

        /// The tokens of the original that are meant for a machine (`commands(in:)`). Only filled for `Latitude.byConfidence`.
        var commands: Set<Int> = []

        /// How far the word is that comes in for a token of the original (`measureReaches`). Only filled for `Latitude.byConfidence`.
        var reaches: [Int: Reach] = [:]

        /// Tokens of the original that will not stand in the offered text: a word removed, the
        /// first of two words that became one.
        var gone: Set<Int> = []

        /// The token that will stand `steps` words in front of token `index` in the offered text.
        func indexBack(_ index: Int, _ steps: Int) -> Int {
            var k = index
            for _ in 0..<steps {
                k -= 1
                while k >= 0, gone.contains(k) { k -= 1 }
            }
            return k
        }

        /// The word that will stand `steps` words in front of token `index`, empty when a mark
        /// stands between or the text starts there.
        func wordBack(_ index: Int, _ steps: Int = 1) -> String {
            var k = index
            for _ in 0..<steps {
                k = indexBack(k, 1)
                guard k >= 0, a[k].trail.isEmpty else { return "" }
            }
            return wordNow(k)
        }

        /// The first token of the sentence that token `index` of the original stands in.
        func sentenceStart(of index: Int) -> Int {
            var start = min(max(index, 0), a.count - 1)
            while start > 0, !endsSentence(start - 1),
                  !a[start].gap.contains(where: \.isNewline)
            {
                start -= 1
            }
            return start
        }

        func sentenceEnd(of index: Int) -> Int {
            var end = min(max(index, 0), a.count - 1)
            while end < a.count - 1, !endsSentence(end),
                  !a[end + 1].gap.contains(where: \.isNewline)
            {
                end += 1
            }
            return end
        }

        /// A full stop, question mark or exclamation mark stands after the token, and it is not the
        /// stop of "p.m." or "e.g." with the sentence going on.
        private func endsSentence(_ index: Int) -> Bool {
            a[index].trail.contains(where: { ".!?".contains($0) })
                && !GrammarGuardData.endsWithAnAbbreviation(a[index].text)
        }

        func isSentenceStart(_ index: Int) -> Bool { sentenceStart(of: index) == index }

        /// Token `index` is the last word of its clause: a mark follows it, or the text ends, or
        /// the next word opens a new clause ("its cold and wet").
        func endsAClause(_ index: Int) -> Bool {
            guard index >= 0, index < a.count else { return true }
            if index == a.count - 1 || !a[index].trail.isEmpty { return true }
            return GrammarGuardData.clauseOpeners.contains(word(index + 1))
        }

        /// Token `index` is the first word of a clause: of a sentence, after a mark, or after a
        /// word a clause starts with ("I think its fine", "ok lets go").
        func opensAClause(_ index: Int) -> Bool {
            guard index > 0, index < a.count else { return index == 0 }
            if isSentenceStart(index) || !a[index - 1].trail.isEmpty { return true }
            return GrammarGuardData.leadIns.contains(word(index - 1))
        }

        /// The stretch of the sentence around token `index` that is one clause: cut at a comma
        /// and in front of a word that opens a clause.
        func clause(around index: Int) -> ClosedRange<Int> {
            var start = index
            let first = sentenceStart(of: index), last = sentenceEnd(of: index)
            while start > first, a[start - 1].trail.isEmpty, !GrammarGuardData.clauseOpeners.contains(word(start)) {
                start -= 1
            }
            var end = index
            while end < last, a[end].trail.isEmpty, !GrammarGuardData.clauseOpeners.contains(word(end + 1)) {
                end += 1
            }
            return start...end
        }
    }

    /// What one step of the line-up puts into the rebuilt text.
    struct Piece {
        /// The white space and the text as typed.
        var gap: String
        var original: String
        /// The text with the kept repairs, without any style.
        var repaired: String
        /// A capital for the first letter of `repaired`, as style.
        var capitalise = false
        /// A mark to put after `repaired`, as style.
        var endMark = ""
        var isRepair = false
        var changes: [Change] = []

        /// The token of the original this piece stands for; nil for an added word.
        var index: Int? = nil
        /// For an added word: the token of the original it is put in front of.
        var addedBefore: Int? = nil
        /// A word was added or removed here and the check refused it. (A word that was only
        /// moved to another place does not count: nothing leans on where an adverb stands.)
        var refusedAddition = false
        var refusedRemoval = false
        /// The reason a replaced word was kept, and the word that stands there now (small letters).
        var wordChange: Reason? = nil
        var repairedWord: String? = nil
        /// The kept word is only right next to what the proposal put beside it.
        var leansOnItsNeighbours = false
        /// For two words that became one: the second token of the original.
        var joinedWith: Int? = nil
        /// The proposal changed the form of this word, or swapped it inside a grammar pair, and
        /// the check refused that.
        var refusedGrammarChange = false

        func render(withStyle: Bool) -> String {
            var text = repaired
            if withStyle {
                if capitalise { text = GrammarGuard.capitalisingFirstLetter(text) }
                text += endMark
            }
            return text.isEmpty ? "" : gap + text
        }

        /// Takes back everything this piece changed: the text stands as typed.
        mutating func withdraw(_ reason: Reason) {
            repaired = original
            capitalise = false
            endMark = ""
            isRepair = false
            wordChange = nil
            repairedWord = nil
            leansOnItsNeighbours = false
            joinedWith = nil
            changes = changes.map { $0.kept ? $0.dropped(reason) : $0 }
        }
    }

    private static func judge(_ step: Step, _ context: inout Context) -> Piece {
        let a = context.a, b = context.b
        switch step {
        case .same(let i, _):
            return Piece(gap: a[i].gap, original: a[i].text, repaired: a[i].text, index: i)

        case .change(let i, let j):
            return judgeChange(i, j, &context)

        case .remove(let i):
            var piece = Piece(gap: a[i].gap, original: a[i].text, repaired: a[i].text, index: i)
            if let reason = removalIsCalledFor(i, context) {
                piece.repaired = ""
                piece.isRepair = true
                piece.changes = [Change(from: a[i].text, to: "", kept: true, reason: reason)]
            } else {
                let reason: Reason = context.isProtected(a[i]) ? .protected : .wordRemoved
                piece.changes = [Change(from: a[i].text, to: "", kept: false, reason: reason)]
                piece.refusedRemoval = !context.addedWords.contains(a[i].lower)
            }
            return piece

        case .add(let j, let before):
            var piece = Piece(gap: " ", original: "", repaired: "", addedBefore: before)
            if additionIsCalledFor(j, before: before, context) {
                piece.repaired = b[j].core
                piece.isRepair = true
                piece.changes = [Change(from: "", to: b[j].text, kept: true, reason: .smallWord)]
            } else {
                piece.changes = [Change(from: "", to: b[j].text, kept: false, reason: .wordAdded)]
                piece.refusedAddition = !context.removedWords.contains(b[j].lower)
            }
            return piece

        case .join(let i, let j):
            let typed = a[i].text + a[i + 1].gap + a[i + 1].text
            var piece = Piece(gap: a[i].gap, original: typed, repaired: typed, index: i)
            let reason = joinIsARepair(i, j, context)
            piece.changes = [Change(from: typed, to: b[j].core, kept: reason == .joined, reason: reason)]
            if reason == .joined {
                let word = matchingCapitals(of: capitalsToKeep(at: i, for: b[j].core, context), in: b[j].lower)
                piece.repaired = a[i].lead + word + a[i + 1].trail
                piece.isRepair = true
                piece.joinedWith = i + 1
                piece.repairedWord = b[j].lower
                if let added = addedEndMark(after: i + 1, typed: a[i + 1], proposalLast: j, context) {
                    piece.endMark = added.mark
                    piece.changes.append(Change(from: a[i + 1].text, to: a[i + 1].text + added.mark, kept: true, reason: .endMark))
                }
            }
            return piece

        case .split(let i, let j):
            var piece = Piece(gap: a[i].gap, original: a[i].text, repaired: a[i].text, index: i)
            let reason = splitIsARepair(i, j, context)
            piece.changes = [Change(from: a[i].core, to: b[j].core + " " + b[j + 1].core, kept: reason == .split, reason: reason)]
            if reason == .split {
                let first = matchingCapitals(of: a[i].core, in: b[j].lower)
                piece.repaired = a[i].lead + first + " " + b[j + 1].lower + a[i].trail
                piece.isRepair = true
                if let added = addedEndMark(after: i, typed: a[i], proposalLast: j + 1, context) {
                    piece.endMark = added.mark
                    piece.changes.append(Change(from: a[i].text, to: a[i].text + added.mark, kept: true, reason: .endMark))
                }
            }
            return piece
        }
    }

    // MARK: Changes that stand or fall together

    /// "your" -> "you are", "whats" -> "what is", "its" -> "it is": the model repaired a
    /// contraction typed without its apostrophe and wrote it out. The line-up sees a word
    /// replaced and a word added; the two are one change and are judged as one. Nil when the two
    /// steps are not that.
    private static func judgeWrittenOut(_ first: Step, _ second: Step, _ context: inout Context) -> Piece? {
        let i: Int, j: Int
        switch (first, second) {
        case (.change(let x, let y), .add(let added, let before)) where added == y + 1 && before == x + 1:
            (i, j) = (x, y)
        case (.add(let added, let before), .change(let x, let y)) where before == x && y == added + 1:
            (i, j) = (x, added)
        default:
            return nil
        }
        let typed = context.a[i], one = context.b[j], two = context.b[j + 1]
        guard !context.isProtected(typed), isPlainWord(typed.core),
              one.lead == typed.lead, one.trail.isEmpty, two.lead.isEmpty,
              isPlainWord(one.core), isPlainWord(two.core)
        else { return nil }
        // A name stays a name
        let isName = typed.core.first?.isUppercase == true && !context.isSentenceStart(i)
        guard !isName else { return nil }

        // The contractions the typed word can stand for
        var contractions: [String] = []
        if let spelt = GrammarGuardData.contractionsWithoutApostrophe[typed.lower] { contractions.append(spelt) }
        contractions += (GrammarGuardData.confusablePartners[typed.lower] ?? []).filter { $0.contains("'") }.sorted()
        let written = [one.lower, two.lower]
        if typed.lower.contains("'") {
            // A contraction that is wrong as typed ("dosn't", "she don't") and came back repaired
            // and written out ("does not"). The repair is judged like any other; a contraction
            // that was right is not written out for the writer ("let's" stays "let's").
            guard let contraction = GrammarGuardData.writtenOut.first(where: { $0.value.contains(written) })?.key,
                  contraction != typed.lower, judgeWord(i, proposing: contraction, &context).kept
            else { return nil }
        } else {
            guard let contraction = contractions.first(where: { GrammarGuardData.writtenOut[$0]?.contains(written) == true }),
                  contractionIsCalledFor(contraction, at: i, context),
                  context.kinds.isEmpty || !isWhatIsTalkedAbout(i, one.lower, context)
            else { return nil }
        }

        var piece = Piece(gap: typed.gap, original: typed.text, repaired: typed.text, index: i)
        var firstWord = matchingCapitals(of: typed.core, in: one.lower)
        if one.lower == "i" { firstWord = "I" }
        piece.repaired = typed.lead + firstWord + " " + two.lower + typed.trail
        piece.isRepair = true
        piece.wordChange = .writtenOut
        piece.repairedWord = two.lower
        piece.changes = [Change(from: typed.core, to: one.core + " " + two.core, kept: true, reason: .writtenOut)]
        if one.core.first?.isUppercase == true, firstWord.first?.isLowercase == true, context.isSentenceStart(i) {
            piece.capitalise = true
            piece.changes.append(Change(from: firstWord, to: capitalisingFirstLetter(firstWord), kept: true, reason: .sentenceCapital))
        }
        if let added = addedEndMark(after: i, typed: typed, proposalLast: j + 1, context) {
            piece.endMark = added.mark
            piece.changes.append(Change(from: typed.text, to: typed.text + added.mark, kept: true, reason: .endMark))
        }
        return piece
    }

    /// A form of a word, or one of a grammar pair, is right because of the words next to it. When
    /// the proposal put a word beside it and the check refused that word, the kept half would be
    /// a text nobody wrote ("thanks" -> "thank you" must not become "thank"). It is taken back.
    private static func withdrawWhatLeansOnARefusedChange(_ pieces: inout [Piece]) {
        var refusedAdditions = Set<Int>()
        var refusedRemovals = Set<Int>()
        for piece in pieces {
            if piece.refusedAddition, let before = piece.addedBefore { refusedAdditions.insert(before) }
            if piece.refusedRemoval, let index = piece.index { refusedRemovals.insert(index) }
        }
        // "me is" -> "I am": the verb the model put behind "I" was refused, so "I is" would be
        // offered. The form of the word next door is the other half of such a change.
        var refusedForms = Set<Int>()
        for piece in pieces where piece.refusedGrammarChange {
            if let index = piece.index { refusedForms.insert(index) }
        }
        guard !refusedAdditions.isEmpty || !refusedRemovals.isEmpty || !refusedForms.isEmpty else { return }
        for k in pieces.indices where pieces[k].leansOnItsNeighbours {
            guard let i = pieces[k].index else { continue }
            if refusedAdditions.contains(i) || refusedAdditions.contains(i + 1)
                || refusedRemovals.contains(i - 1) || refusedRemovals.contains(i + 1)
                || refusedForms.contains(i - 1) || refusedForms.contains(i + 1)
            {
                pieces[k].withdraw(.partOfARefusedChange)
            }
        }
    }

    /// Words of another language, names and codes written in small letters look like misspelt
    /// English to a model ("boker tov", "toda raba", "bitte nicht vergessen", "abcd efgh").
    /// What tells them apart: a misspelt English word stands among English words, and the spell
    /// checker has a correction of its own for it.
    ///
    ///   - A spelling repair is taken back when the word next to it is one the dictionary does not
    ///     know and the spell checker has no correction for, or when the repaired word is such
    ///     a word itself and stands next to another unknown word.
    ///   - A correctly spelt word made another word (`Latitude.wide`) is taken back when its
    ///     sentence keeps a word the dictionary does not know: the check does not follow that
    ///     sentence, and does not take the model's word for it.
    private static func withdrawRepairsNextToAnotherLanguage(_ pieces: inout [Piece], steps: [Step], _ context: Context) {
        guard pieces.contains(where: { $0.wordChange == .spelling || $0.wordChange == .nearWord }) else { return }
        let a = context.a
        var unknown: [Int: Bool] = [:]
        func isUnknownWord(_ i: Int) -> Bool {
            guard i >= 0, i < a.count else { return false }
            if let cached = unknown[i] { return cached }
            let token = a[i]
            var result = false
            // (four letters or more: shorter ones are abbreviations as often as words; a word
            // with a capital inside a sentence is a name, and so is a word the dictionary knows
            // with a capital)
            if isPlainWord(token.core), !context.isProtected(token), token.core.filter(\.isLetter).count >= 4,
               !(token.core.first?.isUppercase == true && !context.isSentenceStart(i))
            {
                result = !CompanyNames.isUnlikeAnyWord(token.lower) && !Lexicon.shared.isKnown(token.lower) && !Lexicon.shared.isKnown(token.core)
                    && !Lexicon.shared.inDictionary(capitalisingFirstLetter(token.lower))
            }
            unknown[i] = result
            return result
        }
        // (asked a limited number of times; beyond that a word counts as having none, which
        // takes the repair next to it back)
        var correctionsLeft = suggestionListsForOneReview(words: a.count)
        var noCorrection: [Int: Bool] = [:]
        func hasNoCorrection(_ i: Int) -> Bool {
            guard isUnknownWord(i) else { return false }
            if let cached = noCorrection[i] { return cached }
            var result = true
            if correctionsLeft > 0 {
                correctionsLeft -= 1
                result = !Lexicon.shared.hasACorrection(for: a[i].lower)
            }
            noCorrection[i] = result
            return result
        }
        func endsASentence(_ i: Int) -> Bool { a[i].trail.contains(where: { ".!?".contains($0) }) }

        func makeOneWord(_ i: Int, _ j: Int) -> Bool {
            guard a[i].trail.isEmpty, a[j].lead.isEmpty, isPlainWord(a[i].core), isPlainWord(a[j].core) else { return false }
            return Lexicon.shared.inDictionary(a[i].lower + a[j].lower)
        }

        for k in pieces.indices where pieces[k].wordChange == .spelling {
            guard let i = pieces[k].index else { continue }
            var neighbours: [Int] = []
            if i > 0, !endsASentence(i - 1) { neighbours.append(i - 1) }
            if i + 1 < a.count, !endsASentence(i) { neighbours.append(i + 1) }
            // "stri ng", "confirma tion": one word with a space in it. A half is not repaired alone.
            if neighbours.contains(where: { makeOneWord(min(i, $0), max(i, $0)) }) {
                pieces[k].withdraw(.halfOfAWord)
                continue
            }
            if neighbours.contains(where: hasNoCorrection) || (hasNoCorrection(i) && neighbours.contains(where: isUnknownWord)) {
                pieces[k].withdraw(.foreignWords)
            }
        }

        guard pieces.contains(where: { $0.wordChange == .nearWord }) else { return }
        // The words that stand in the offer as they were typed
        var asTyped = Set<Int>()
        for step in steps {
            if case .same(let i, _) = step { asTyped.insert(i) }
        }
        for piece in pieces where piece.wordChange == nil && piece.joinedWith == nil && !piece.repaired.isEmpty {
            if let i = piece.index { asTyped.insert(i) }
        }
        for k in pieces.indices where pieces[k].wordChange == .nearWord {
            guard let i = pieces[k].index else { continue }
            let sentence = context.sentenceStart(of: i)...context.sentenceEnd(of: i)
            if sentence.contains(where: { $0 != i && asTyped.contains($0) && isUnknownWord($0) }) {
                pieces[k].withdraw(.foreignWords)
            }
        }
    }

    // MARK: A word replaced

    private static func judgeChange(_ i: Int, _ j: Int, _ context: inout Context) -> Piece {
        let from = context.a[i], to = context.b[j]
        var piece = Piece(gap: from.gap, original: from.text, repaired: from.text, index: i)

        if context.isProtected(from) {
            piece.changes = [Change(from: from.text, to: to.text, kept: false, reason: .protected)]
            return piece
        }

        // The word itself
        var word = from.core
        if from.lower != to.lower {
            let verdict = judgeWord(i, j, &context)
            if verdict.kept {
                word = matchingCapitals(of: capitalsToKeep(at: i, for: to.core, context), in: verdict.word)
                piece.isRepair = true
                piece.wordChange = verdict.reason
                piece.repairedWord = verdict.word
                let grammarPair = GrammarGuardData.grammarPairWords
                piece.leansOnItsNeighbours = verdict.reason == .wordForm || verdict.reason == .nearWord
                    || (verdict.reason == .confusable && grammarPair.contains(from.lower) && grammarPair.contains(verdict.word))
            }
            // (the check may know the word better than the proposal: "you're" for "you gonna")
            let word = verdict.kept && verdict.word != to.lower ? verdict.word : to.core
            piece.changes.append(Change(from: from.core, to: word, kept: verdict.kept, reason: verdict.reason))
            // A dropped word keeps everything about it as typed, its capitals and marks included
            guard verdict.kept else {
                piece.refusedGrammarChange = verdict.reason == .formNotCalledFor
                return piece
            }
        }

        // Its capitals
        let wanted = straighten(to.core)
        if straighten(word) != wanted, straighten(word).lowercased() == wanted.lowercased() {
            switch judgeCapitals(from: word, to: wanted, atSentenceStart: context.isSentenceStart(i)) {
            case .capital where isNoNameHere(i, context) || isAVariable(i, context):
                piece.changes.append(Change(from: word, to: wanted, kept: false, reason: .capitals))
            case .capital:
                piece.changes.append(Change(from: word, to: wanted, kept: true, reason: .capital))
                word = wanted
                piece.isRepair = true
            case .sentenceCapital:
                piece.changes.append(Change(from: word, to: wanted, kept: true, reason: .sentenceCapital))
                piece.capitalise = true
                if sentenceWantsItsCapital(i, context) { piece.isRepair = true }
            case .refused where wanted == capitalisingFirstLetter(word) && isAMonthHere(i, context):
                piece.changes.append(Change(from: word, to: wanted, kept: true, reason: .capital))
                word = wanted
                piece.isRepair = true
            default:
                piece.changes.append(Change(from: word, to: wanted, kept: false, reason: .capitals))
            }
        }

        // The marks around it. Only one thing may happen to them: a closing mark after the very
        // last word of a text that had none.
        if from.lead != to.lead || from.trail != to.trail {
            if from.lead == to.lead, let added = addedEndMark(after: i, typed: from, proposalLast: j, context) {
                piece.endMark = added.mark
                piece.changes.append(Change(from: from.text, to: from.text + added.mark, kept: true, reason: .endMark))
                // A question the writer began with a capital and did not close: the mark is a repair
                if added.isARepair { piece.isRepair = true }
            } else {
                piece.changes.append(Change(from: from.text, to: to.lead + from.core + to.trail, kept: false, reason: .punctuation))
            }
        }
        // A typographic apostrophe the user typed stays one
        if from.core.contains("\u{2019}"), !word.contains("\u{2019}") {
            word = word.replacingOccurrences(of: "'", with: "\u{2019}")
        }
        piece.repaired = from.lead + word + from.trail
        return piece
    }

    enum CapitalVerdict { case capital, sentenceCapital, refused }

    static func judgeCapitals(from: String, to: String, atSentenceStart: Bool) -> CapitalVerdict {
        let lower = from.lowercased()
        // The pronoun I, alone or in a contraction
        if lower == "i" || lower.hasPrefix("i'") {
            return to == capitalisingFirstLetter(lower) ? .capital : .refused
        }
        guard from == lower else { return .refused }
        if to == capitalisingFirstLetter(lower) {
            // A name the dictionary only knows with its capital: monday, london
            if !Lexicon.shared.inDictionary(lower), Lexicon.shared.inDictionary(to) { return .capital }
            return atSentenceStart ? .sentenceCapital : .refused
        }
        // An abbreviation that is written in capitals: vpn -> VPN. A command or a short name
        // typed small is not one ("npm", "tsc").
        if to == lower.uppercased(), GrammarGuardData.abbreviationsInCapitals.contains(lower) { return .capital }
        return .refused
    }

    // MARK: The closing mark

    /// The closing mark the proposal puts after the very last word of a text that had none, when
    /// that word is token `i` of the original and token `j` of the proposal. Nil for anything else.
    static func addedEndMark(
        after i: Int, typed: Token, proposalLast j: Int, _ context: Context
    ) -> (mark: String, isARepair: Bool)? {
        guard i == context.a.count - 1, j == context.b.count - 1 else { return nil }
        let wanted = context.b[j].trail
        guard wanted.hasPrefix(typed.trail) else { return nil }
        let added = String(wanted.dropFirst(typed.trail.count))
        guard !typed.trail.contains(where: { ".!?,;:".contains($0) }) else { return nil }
        let asking = whatTheSentenceIs(around: i, context)
        switch added {
        case ".":
            return asking == .statement ? (added, false) : nil
        case "?":
            guard asking == .question else { return nil }
            // Where the writer began the sentence with a capital, the missing mark is a mistake
            // and not a way of writing.
            let start = context.sentenceStart(of: i)
            let carefullyWritten = context.a[start].core.first?.isUppercase == true
                && whatOpens(context, at: firstWordAfterLeadIns(from: start, upTo: i, context)) == .question
            return (added, carefullyWritten)
        default:
            return nil
        }
    }

    enum SentenceKind { case question, statement, cannotTell }

    /// Whether the sentence around token `index` asks. A full stop does not close a question, a
    /// question mark closes nothing else, and where the check cannot tell ("any news on the
    /// order", "do it now") the sentence gets no mark at all. A sentence asks when it opens like
    /// a question, or when its last clause does ("that looks wrong, can you check it").
    static func whatTheSentenceIs(around index: Int, _ context: Context) -> SentenceKind {
        let start = context.sentenceStart(of: index)
        var kinds = [whatOpens(context, at: firstWordAfterLeadIns(from: start, upTo: index, context))]
        if start < index, let comma = (start..<index).last(where: { context.a[$0].trail.contains(",") }) {
            kinds.append(whatOpens(context, at: firstWordAfterLeadIns(from: comma + 1, upTo: index, context)))
        }
        if kinds.contains(.question) { return .question }
        return kinds.contains(.cannotTell) ? .cannotTell : .statement
    }

    /// "so", "hey", "ok but" in front of the sentence proper are skipped.
    private static func firstWordAfterLeadIns(from start: Int, upTo last: Int, _ context: Context) -> Int {
        var k = start
        while k < last, GrammarGuardData.wordsBeforeTheSentenceProper.contains(context.word(k)) { k += 1 }
        return k
    }

    private static func whatOpens(_ context: Context, at k: Int) -> SentenceKind {
        let data = GrammarGuardData.self
        let word = context.word(k), next = context.word(k + 1)
        let subjectFollows = data.questionSubjects.contains(next)
        let pointerFollows = data.pointingWords.contains(next)
        let nounFollows = data.determiners.contains(next) && !pointerFollows

        if data.questionWords.contains(word) {
            // "when I get home, I will call", "where there is smoke": the opening of a statement
            if ["when", "where"].contains(word), subjectFollows || pointerFollows || nounFollows { return .cannotTell }
            // "what a day", "what I mean is"
            if word == "what", ["a", "an"].contains(next) || (subjectFollows && next != "any") { return .cannotTell }
            // "how nice", "how to install it", "how I did it"
            if word == "how", !data.afterHowInAQuestion.contains(next) { return .cannotTell }
            return .question
        }
        if data.questionVerbs.contains(word) {
            // "is it", "could you", "was the door open"; "is fine" and "should work" are left open
            return subjectFollows || pointerFollows || nounFollows ? .question : .cannotTell
        }
        if data.questionOrOrderVerbs.contains(word) {
            if subjectFollows { return .question }
            // "do it now", "have the report ready" are orders; "can it wait", "will the bus come" ask
            if pointerFollows || nounFollows { return data.orderVerbs.contains(word) ? .cannotTell : .question }
            // "don't touch", "can do", "will do" say something; "do people", "have fun" are left open
            return couldBeABaseVerb(next) ? .statement : .cannotTell
        }
        if data.maybeQuestionOpeners.contains(word) { return .cannotTell }
        // "you coming", "you ok"
        if word == "you", isIngForm(next) || ["ok", "okay", "ready", "sure", "there", "free", "done", "up", "in",
                                              "around", "here", "alright", "good", "still"].contains(next) {
            return .cannotTell
        }
        return .statement
    }

    // MARK: The word itself

    /// Whether the word of token `i` may become the word of proposal token `j`, and as what.
    private static func judgeWord(_ i: Int, _ j: Int, _ context: inout Context) -> (kept: Bool, word: String, reason: Reason) {
        judgeWord(i, proposing: context.b[j].core, &context)
    }

    /// The same for a word given as it would be written: `core` is the proposal without the
    /// marks around it.
    private static func judgeWord(
        _ i: Int, proposing core: String, _ context: inout Context
    ) -> (kept: Bool, word: String, reason: Reason) {
        if losesItsCompany(i, becoming: [straighten(core).lowercased()], context) { return (false, "", .protected) }
        let verdict = judgeWordByTheCommonRules(i, proposing: core, &context)
        if context.kinds.isEmpty { return verdict }
        if verdict.kept { return isBetterLeft(i, verdict.word, verdict.reason, context) ? (false, "", .ambiguous) : verdict }
        guard let second = secondLook(i, proposing: core, refusedFor: verdict.reason, context),
              !isBetterLeft(i, second.word, second.reason, context)
        else { return verdict }
        return second
    }

    private static func judgeWordByTheCommonRules(
        _ i: Int, proposing core: String, _ context: inout Context
    ) -> (kept: Bool, word: String, reason: Reason) {
        let data = GrammarGuardData.self
        let from = context.a[i]
        let to = (core: core, lower: straighten(core).lowercased())
        let typed = context.word(i)
        let proposed = to.lower

        // The proposal has to be a word: plain letters, written small or with one capital in front
        // (or all in capitals where the typed word was), and known to the dictionary or to the user.
        guard isPlainWord(to.core) else { return (false, "", .notAWord) }
        let proposedLetters = to.core.filter(\.isLetter)
        let typedLetters = from.core.filter(\.isLetter)
        if proposedLetters.dropFirst().contains(where: \.isUppercase),
           !(typedLetters.count >= 2 && typedLetters.allSatisfy(\.isUppercase))
        {
            return (false, "", .notAWord)
        }
        // A hyphen the user did not type is not a repair ("everytime" -> "every-time")
        if proposed.contains("-"), !typed.contains("-") { return (false, "", .notAWord) }
        let proposedIsAnEverydayWord = Lexicon.shared.isKnown(proposed) || context.protectedWords.contains(proposed)
            || proposed == "i" || proposed.hasPrefix("i'")
        // ("satuday" -> "saturday": the capital of a day is another question)
        let isADayInSmallLetters = !context.kinds.isEmpty && (data.weekdays.contains(proposed) || data.months.contains(proposed))
        guard proposedIsAnEverydayWord || isADayInSmallLetters || Lexicon.shared.isKnown(straighten(to.core)) else {
            return (false, "", .notAWord)
        }
        // A word the dictionary knows only with a capital is a name, a place, a day, a language.
        // Nothing is turned into somebody's name ("marta" is not "Martha"); a day, a month or a
        // language may be what was meant ("febuary").
        let landsOnAName = !proposedIsAnEverydayWord && !data.capitalisedWordsThatAreNotNames.contains(proposed)
        if landsOnAName { return (false, "", .protected) }

        let typedIsInTheDictionary = Lexicon.shared.isKnown(from.core) || Lexicon.shared.isKnown(from.lower)
        // "Im", "Ive": the dictionary has some of them with a capital, and they are no names
        let isContraction = data.contractionsWithoutApostrophe[from.lower] == proposed
        let isPronounI = from.lower == "i" || from.lower.hasPrefix("i'") || (isContraction && proposed.hasPrefix("i'"))
        if from.core.first?.isUppercase == true, !isPronounI {
            if context.isSentenceStart(i) {
                // At the start of a sentence a given name cannot be told from the word: Angel, Will
                if data.givenNamesThatAreWords.contains(from.lower) { return (false, "", .protected) }
                // A word the dictionary knows only with its capital is a name: "Jon" is not "John"
                if !isContraction, Lexicon.shared.inDictionary(from.core), !Lexicon.shared.isKnown(from.lower) {
                    return (false, "", .protected)
                }
            } else {
                // A word typed with a capital in the middle of a sentence is a name: Will, Angel,
                // Rose. Only a misspelt day, month or language is repaired ("Febuary", "Engish").
                let misspeltProperWord = !typedIsInTheDictionary && data.capitalisedWordsThatAreNotNames.contains(proposed)
                    && to.core.first?.isUppercase == true
                if !misspeltProperWord { return (false, "", .protected) }
            }
        }
        // "youre" is "your" or "you're": only the sentence can tell, and this check cannot read it. A
        // measured model can, and what stands behind the word must not speak against its answer.
        if data.betweenTwoConfusedWords.contains(from.lower) {
            guard !context.kinds.isEmpty else { return (false, "", .ambiguous) }
            if mayBeMeant(proposed, by: from.lower, at: i, context) { return (true, proposed, proposed.contains("'") ? .apostrophe : .confusable) }
            // "who's phone is ringing": a noun and its verb behind it say that it is "whose"
            let other = proposed == "who's" ? "whose" : proposed == "you're" ? "your" : ""
            return itsNounDoesSomething(at: i, context) && mayBeMeant(other, by: from.lower, at: i, context)
                ? (true, other, .confusable) : (false, "", .ambiguous)
        }
        // A word the proposal took away somewhere else and put here was moved, not repaired
        if context.removedWords.contains(proposed) { return (false, "", .moved) }

        // The same letters, with or without the apostrophe
        if from.lower.replacingOccurrences(of: "'", with: "") == proposed.replacingOccurrences(of: "'", with: "") {
            if proposed.contains("'"), !from.lower.contains("'") {
                // Only a listed contraction gets an apostrophe; a plural never does
                guard data.contractionsWithoutApostrophe[from.lower] == proposed else { return (false, "", .differentWord) }
                return contractionIsCalledFor(proposed, at: i, context)
                    ? (true, proposed, .apostrophe) : (false, "", .wrongWordOfTheGroup)
            }
            // An apostrophe is taken out of one word only: "it's" where "its" is meant
            if from.lower == "it's", proposed == "its" {
                return itsReading(at: i, context) == .possessive
                    ? (true, proposed, .confusable) : (false, "", .wrongWordOfTheGroup)
            }
            return (false, "", .differentWord)
        }

        // "hers" is not "her" with a plural ending: it says whose, and stays
        if data.standalonePossessives.contains(from.lower) { return (false, "", .differentWord) }

        // A rare word that is nearly always a slip for a common one, and never the other way round
        if data.rareWordFor[proposed]?.contains(from.lower) == true || data.rareNeighbours[from.lower]?.contains(proposed) == true {
            return (false, "", .wrongWordOfTheGroup)
        }
        if data.rareWordFor[from.lower]?.contains(proposed) == true { return (true, proposed, .confusable) }

        // "your gonna be fine" -> "you gonna be fine": what is missing there is "you're". A measured model is
        // given that word; any other is only kept from taking the last letter away.
        if from.lower == "your", proposed == "you", youAreIsCalledFor(at: i, context) {
            return context.kinds.isEmpty ? (false, "", .wrongWordOfTheGroup) : (true, "you're", .confusable)
        }

        if data.areConfused(from.lower, proposed) {
            return groupWordFits(typed: from.lower, proposed: proposed, at: i, context)
                ? (true, proposed, .confusable) : (false, "", .wrongWordOfTheGroup)
        }

        // "jgio do I ...": the place can only hold a question word, and the hand lay beside its keys.
        // One dictionary is not enough to call the typed word a word here: macOS comes to accept
        // odd words by itself, on one Mac and not on the next ("jgio" was one of them).
        if data.questionWords.contains(proposed), !data.questionWords.contains(from.lower), opensAQuestion(at: i, context),
           Slip.handLayBeside(typed: from.lower, meant: proposed), !Lexicon.shared.inBothDictionaries(from.lower),
           context.suggestionListsLeft > 0
        {
            // Only a word that is a likely slip by itself speaks against it ("jig" does not)
            context.suggestionListsLeft -= 1
            let beaten = Lexicon.shared.suggestions(for: from.lower).contains {
                $0 != proposed && !data.questionWords.contains($0)
                    && Slip.cost(typed: from.lower, meant: $0) <= Slip.limit(for: from.lower) && Lexicon.shared.inBothDictionaries($0)
            }
            if !beaten { return (true, proposed, .spelling) }
        }

        // ("dont" is "don't": known, and so allowed to become "doesn't" and nothing else)
        let typedIsKnown = typedIsInTheDictionary || typed != from.lower

        if isHeldByTheWordItAsks(i, proposed, context) { return (false, "", .formNotCalledFor) }

        // Another form of the same word
        // (a word the dictionary does not know has no forms, except a past it was given by mistake)
        let relations = Inflection.relations(from: typed, to: proposed)
            .filter { typedIsKnown || $0 == .regularised }
        if !relations.isEmpty {
            if relations.contains(where: { formIsCalledFor($0, typed: typed, proposed: proposed, at: i, context) }) {
                return (true, proposed, .wordForm)
            }
            if typedIsKnown { return (false, "", .formNotCalledFor) }
        }

        if typedIsKnown {
            // A model that reads the sentence may put a word that is one likely slip away
            if context.latitude == .wide, typed.count >= 3, proposed.count >= 3,
               !typed.contains("'"), !proposed.contains("'"),
               !data.meaningTurners.contains(typed), !data.meaningTurners.contains(proposed), !takesNoS(i, proposed, context),
               // not a technical word ("wifi" is not "wife")
               !FastTypoCorrector.developerLexicon.contains(typed),
               Slip.cost(typed: typed, meant: proposed) <= Slip.likely,
               context.suggestionListsLeft > 0
            {
                // not a name typed small: the spell checker would give it its capital ("hollis")
                context.suggestionListsLeft -= 1
                if !Lexicon.shared.suggestions(for: typed).contains(typed) { return (true, proposed, .nearWord) }
            }
            return (false, "", .differentWord)
        }

        // Two or three letters are too few to measure how close two words are ("hte", "ofr",
        // "abd"). Here two who came to the same word by themselves decide: the instant typo fixer,
        // which has its own rules for names and short forms, and the model.
        if from.lower.count <= 3, context.typoFixes[from.lower] == proposed { return (true, proposed, .spelling) }

        // A word of the fixer's own list is a misspelling, also when the dictionary knows it with a capital: macOS
        // takes "Occassion"
        if FastTypoCorrector.isSettled(from.lower, as: proposed) { return (true, proposed, .spelling) }

        // A word typed small that the dictionary knows with a capital is a name typed small
        // ("marta", "kristin", "venmo"): it gets its capital or stays, and is not made another word.
        if from.core == from.lower, Lexicon.shared.inDictionary(capitalisingFirstLetter(from.lower)) {
            return (false, "", .protected)
        }

        // A misspelling with one meaning: "serius" is "serious", however close "series" looks
        if let meant = data.settledSpellings[from.lower] {
            return meant == proposed ? (true, proposed, .spelling) : (false, "", .closerWordExists)
        }
        if Slip.isALetterInFront(of: proposed, typed: from.lower) { return (false, "", .protected) }

        // A close spelling: within reach of the typed word, and no suggestion of the spell checker
        // is a likelier slip.
        let cost = Slip.cost(typed: from.lower, meant: proposed)
        // Three letters are an abbreviation more often than a slip, but "tme" is "time": a letter
        // left out counts when the word is one of the first the spell checker thinks of.
        let isShortWithALetterLeftOut = from.lower.count == 3 && proposed.count == 4 && cost <= Slip.leftOut
            && !FastTypoCorrector.developerLexicon.contains(from.lower) && !data.shortForms.contains(from.lower)
        // "jhow": two keys hit at once at the start of a short word. (A letter put in front on purpose
        // was sorted out above.) The price stays what it is: a lower one would also make "lamb" the
        // likelier word for "plamb", where "plumb" was meant.
        let isTwoKeysAtOnce = from.lower.count == 4 && from.lower.dropFirst() == proposed[...]
        if cost > Slip.limit(for: from.lower), !isShortWithALetterLeftOut, !isTwoKeysAtOnce {
            return (false, "", .notClose)
        }
        // "what a bicth of a day" -> "a batch": the spell checker keeps the word that was meant to itself. It has
        // to be clearly nearer: "stond" is "stand", though "stoned" is a shade nearer.
        if UnofferedWords.oneEditFrom(from.lower).contains(where: { Slip.cost(typed: from.lower, meant: $0) <= cost - Slip.doubled }) { return (false, "", .ambiguous) }
        guard context.suggestionListsLeft > 0 else { return (false, "", .tooManyLookups) }
        context.suggestionListsLeft -= 1
        let rivals = Lexicon.shared.suggestions(for: from.lower)
        if isShortWithALetterLeftOut, cost > Slip.limit(for: from.lower), !rivals.prefix(3).contains(proposed) { return (false, "", .notClose) }
        // A model that reads the sentence chooses among the spell checker's first suggestions itself
        if context.latitude == .wide, rivals.prefix(firstSuggestionsAModelMayChooseFrom).contains(proposed) {
            return (true, proposed, .spelling)
        }
        let place = rivals.firstIndex(of: proposed) ?? rivals.count
        let beaten = rivals.enumerated().contains { rank, rival in
            guard Slip.cost(typed: from.lower, meant: rival) < cost - 1e-9 else { return false }
            // Among the likeliest slips ("chek" is "check" or "cheek") the spell checker's own
            // order decides; a less likely slip gives way to any likelier word.
            if cost <= Slip.likely, rank > place { return false }
            // "crash's" for "crashs": a possessive is a word of the sentence, not a likelier word
            if rival.hasSuffix("'s"), !proposed.hasSuffix("'s") { return false }
            // The spell checker also offers what is no word at all ("dons't")
            return Lexicon.shared.inDictionary(rival)
        }
        return beaten ? (false, "", .closerWordExists) : (true, proposed, .spelling)
    }

    /// "The lamp are you sure it works?": the verb asks the word behind it and not the noun in front.
    /// "Is you", "are it" and "does I" are never right.
    private static func isHeldByTheWordItAsks(_ i: Int, _ proposed: String, _ context: Context) -> Bool {
        guard context.a[i].trail.isEmpty else { return false }
        let typed = context.a[i].lower
        switch context.word(i + 1) {
        case "you", "we", "they": return ["are", "were", "do"].contains(typed) && ["is", "was", "does", "am"].contains(proposed)
        case "he", "she", "it": return ["is", "was", "does"].contains(typed) && ["are", "were", "do", "am"].contains(proposed)
        case "i": return ["am", "was", "do"].contains(typed) && ["is", "are", "were", "does"].contains(proposed)
        default: return isAskedOfWhatStandsInFront(i, typed: typed, proposed: proposed, context)
        }
    }

    /// "The tickets is Sam bringing them?", "the plates is anybody using those", "your keys is there a spare set",
    /// "the reason for the delays is that nobody called": the plural in front is what the question is about,
    /// or stands beside the subject, and the verb goes with the word behind it.
    private static func isAskedOfWhatStandsInFront(_ i: Int, typed: String, proposed: String, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        let speaksOfOne = ["is", "was", "does", "has"].contains(typed) && ["are", "were", "do", "have"].contains(proposed)
        guard speaksOfOne || ["are", "were", "do", "have"].contains(typed) && ["is", "was", "does", "has"].contains(proposed),
              i > context.sentenceStart(of: i), i + 2 < context.a.count, context.a[i + 1].trail.isEmpty
        else { return false }
        let next = context.word(i + 1), second = context.word(i + 2)
        if speaksOfOne {
            if ["that", "this"].contains(next) { return typed == "is" || typed == "was" }
            // "they is somebody I know", "the kids has somebody to play with": a slip all the same
            guard !data.pluralSubjects.contains(context.wordBack(i)) else { return false }
            if ["anyone", "anybody", "someone", "somebody", "everyone", "everybody", "nobody"].contains(next) {
                return typed != "has" || isPastForm(second) || Inflection.isParticiple(second)
            }
            if next == "there" {
                // "was there a minute ago", "is there a lot"
                let isWhen = data.whenItIsDone.contains(context.word(i + 3)) || ["minute", "second", "moment", "while", "few", "lot", "bit"].contains(context.word(i + 3))
                if data.articles.contains(second) && !isWhen || ["any", "some", "enough", "another", "one", "more"].contains(second) { return true }
            }
        }
        // What is asked about is taken up again: "is Sam bringing THEM"
        let isTakenUpAgain = (i + 2...max(i + 2, context.sentenceEnd(of: i))).contains { ["them", "those", "these", "it"].contains(context.word($0)) }
        // "is there space for them"
        if next == "there" { return speaksOfOne && isTakenUpAgain && !data.notANoun.contains(second) && !data.placeWords.contains(second) && !isIngForm(second) }
        if data.determiners.contains(next) {
            return isTakenUpAgain && (isIngForm(context.word(i + 3)) && context.a[i + 2].trail.isEmpty) && isPluralLooking(second) != speaksOfOne
        }
        guard speaksOfOne, isIngForm(second), !next.hasSuffix("ly"), !data.notANoun.contains(next), !data.adverbsBetween.contains(next),
              !data.timeAdverbs.contains(next), !data.placeWords.contains(next), !data.saysHowAThingIs.contains(next)
        else { return false }
        // ("the kids is alwas playing": a word the proposal repairs is no name)
        let staysAsTyped = context.partner[i + 1].map { context.b[$0].lower == next } ?? false
        return mayBeAName(i + 1, context) && staysAsTyped || isTakenUpAgain && !["home", "happy", "tired", "upstairs", "downstairs"].contains(next)
    }

    /// Somebody's name, or what somebody is called by: "Sam", "mia", "mom".
    private static func mayBeAName(_ i: Int, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        let token = context.a[i]
        guard token.core.count >= 2, isPlainWord(token.core) else { return false }
        return token.core != token.lower && !context.isSentenceStart(i) || data.shortNames.contains(token.lower) || data.wordsSpokenTo.contains(token.lower)
            || data.peopleOfAFamily.contains(token.lower) && !data.timeAdverbs.contains(token.lower) || !Lexicon.shared.isKnown(token.lower)
    }

    /// Token `i` is the first word of its line, or only a greeting, a name or a word like "so" stands in front of it.
    private static func opensTheLine(_ i: Int, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        let start = context.sentenceStart(of: i)
        guard i > start, context.a[i - 1].trail.isEmpty else { return i >= start }
        return (start..<i).allSatisfy { data.wordsBeforeTheSentenceProper.contains(context.word($0)) || data.greetings.contains(context.word($0)) }
            || i == start + 1 && mayBeAName(start, context)
    }

    /// The word at token `i` stands where a question word belongs: "___ do I", "___ is the".
    private static func opensAQuestion(at i: Int, _ context: Context) -> Bool {
        guard i + 2 < context.a.count, context.a[i].trail.isEmpty, context.a[i + 1].trail.isEmpty,
              i == 0 || context.isSentenceStart(i) || !context.a[i - 1].trail.isEmpty
        else { return false }
        return GrammarGuardData.verbsAQuestionStartsWith.contains(context.word(i + 1))
            && GrammarGuardData.wordsASubjectStartsWith.contains(context.word(i + 2))
    }

    // MARK: Contractions

    /// Whether the word at token `i` may be read as `contraction` ("its" as "it's", "well" as
    /// "we'll"). A form that is no word without its apostrophe ("dont", "thats") always may.
    private static func contractionIsCalledFor(_ contraction: String, at i: Int, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        let token = context.a[i]
        let next = token.trail.isEmpty ? context.word(i + 1) : ""
        switch contraction {
        case "it's":
            return itsReading(at: i, context) == .contraction
        case "you're", "they're", "who's":
            return standsBeforeWhatFollowsAContraction(i, context)
        case "we're":
            return context.opensAClause(i) && standsBeforeWhatFollowsAContraction(i, context) && !supposesSomething(at: i, context)
        case "we'll", "he'll", "she'll", "i'll", "let's":
            return context.opensAClause(i) && couldBeABaseVerb(next)
        case "i'd", "we'd", "she'd":
            return context.opensAClause(i)
                && (couldBeABaseVerb(next) || ["like", "love", "rather", "better", "been", "never", "prefer"].contains(next))
        default:
            return !data.contractionsThatAreWords.contains(token.lower)
        }
    }

    /// "Were the tickets to sell out, we would drive instead": formal for "if they were to". Not "were the
    /// ones who would know", "were a bit late, sorry".
    private static func supposesSomething(at i: Int, _ context: Context) -> Bool {
        guard GrammarGuardData.articles.contains(context.word(i + 1)), context.a[i].trail.isEmpty else { return false }
        let end = context.sentenceEnd(of: i)
        guard i + 3 <= end else { return false }
        // Typed small it is more often "we're": only "would" speaks against that ("were a small shop, we could use some help")
        let isWritten = context.a[i].core.first?.isUppercase == true
        if ((i + 3)...end).contains(where: {
            (isWritten ? ["would", "could", "might", "should", "wouldn't", "couldn't"] : ["would", "wouldn't"]).contains(context.word($0))
                && !["", "who", "that", "which", "and", "but", "or"].contains(context.wordBack($0))
        }) { return true }
        // "Were the tenant to leave": one noun, and what it would do. "Were the first to leave" has none.
        return context.word(i + 3) == "to" && context.a[i + 1].trail.isEmpty && context.a[i + 2].trail.isEmpty && couldBeABaseVerb(context.word(i + 4))
            && !["first", "last", "next", "only", "best", "ones", "one", "same"].contains(context.word(i + 2))
    }

    /// "your", "their", "its" where "you're", "they're", "it's" is meant: in front of a word that
    /// cannot follow the possessive ("a", "not", "going"), or as the opening of a clause of two
    /// words ("your welcome", "when your free", "I think its fine"): a possessive would have a
    /// noun to follow and a verb after that.
    private static func standsBeforeWhatFollowsAContraction(_ i: Int, _ context: Context) -> Bool {
        guard context.a[i].trail.isEmpty, i + 1 < context.a.count else { return false }
        let next = context.word(i + 1)
        if GrammarGuardData.afterAContraction.contains(next) || isIngForm(next) { return true }
        return context.opensAClause(i) && context.endsAClause(i + 1)
    }

    /// "your gonna be fine", "i think your right": "your" with no noun behind it and no other verb than the one
    /// that is missing. Not "could your not do that", "are your going", which ask, nor "your never know" and
    /// "if your like it", which have their verb: "you" is right there.
    private static func youAreIsCalledFor(at i: Int, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        guard context.a[i].trail.isEmpty, i + 1 < context.a.count else { return false }
        let next = context.word(i + 1), previous = context.wordBack(i)
        if data.questionVerbs.contains(previous) || data.questionOrOrderVerbs.contains(previous) || data.modals.contains(previous) { return false }
        // Not "i need your going forward"
        if ["gonna", "going", "supposed"].contains(next) {
            return !data.placeWords.contains(previous) && !["need", "want", "get", "got", "keep", "see", "saw", "to", "of", "about"].contains(previous)
        }
        guard context.opensAClause(i) || data.opensAClauseWithoutAVerb.contains(previous) || data.beforeAClauseWithYou.contains(previous) else { return false }
        if next == "like" { return false }
        let saysHow = { (word: String) in data.afterAContraction.contains(word) && word != "like" || data.saysHowAThingIs.contains(word) || isIngForm(word) }
        if next == "about" { return context.word(i + 2) == "to" }
        // "your always late", and "your always say that"
        if data.beforeAVerb.contains(next) || ["all", "both", "probably", "definitely", "absolutely"].contains(next) {
            return next == "not" || context.a[i + 1].trail.isEmpty && saysHow(context.word(i + 2)) && !data.plainVerbs.contains(context.word(i + 2))
        }
        return isIngForm(next) || data.afterAContraction.contains(next) || context.endsAClause(i + 1) && saysHow(next)
    }

    /// "youre" as "you're" or "your", "whos" as "who's" or "whose". The two that say whose something is
    /// need a noun behind them ("i got youre message", "whos bag is this"), and the contractions have none:
    /// not "you're mom called", nor "who's phone is ringing".
    private static func mayBeMeant(_ proposed: String, by typed: String, at i: Int, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        let next = context.a[i].trail.isEmpty ? context.word(i + 1) : ""
        let saysHow = data.afterAContraction.contains(next) || data.saysHowAThingIs.contains(next) || saysHowSomebodyIs(next)
        let doesSomething = itsNounDoesSomething(at: i, context)
        switch (typed, proposed) {
        case ("youre", "you're"):
            // "if youre tired is it ok", "everything youre told is wrong"; and not "thanks for you're help", "it's not you're fault"
            let previous = context.wordBack(i)
            return saysHow || isIngForm(next) || isPastForm(next) || data.notANoun.contains(next)
                || !doesSomething && !data.beforeANoun.contains(previous) && !data.beForms.contains(previous) && previous != "not"
        case ("youre", "your"):
            return !context.endsAClause(i) && !next.isEmpty && !data.notANoun.contains(next) && !data.afterAContraction.contains(next) && !isIngForm(next)
                && !(saysHow && context.endsAClause(i + 1))
        case ("whos", "who's"):
            if next.isEmpty { return false }
            if isIngForm(next) || data.placeWords.contains(next) || data.possessives.contains(next) || data.wordsASubjectStartsWith.contains(next) { return true }
            return (saysHow || data.behindWhoIs.contains(next) || isComparative(next)) && !doesSomething
        case ("whos", "whose"):
            return !context.endsAClause(i) && !next.isEmpty && !data.notANoun.contains(next) && !data.afterThere.contains(next) && !data.placeWords.contains(next)
                && !isIngForm(next) && (!saysHow && !data.behindWhoIs.contains(next) || doesSomething)
        default:
            return false
        }
    }

    /// "youre car is ...", "youre mom called", "whos turn is it": the word behind token `i` has its verb.
    private static func itsNounDoesSomething(at i: Int, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        guard i + 2 < context.a.count, context.a[i].trail.isEmpty, context.a[i + 1].trail.isEmpty else { return false }
        let verb = context.word(i + 2)
        return data.beForms.contains(verb) || data.modals.contains(verb) || isPastForm(verb)
            || ["has", "does", "do", "did", "wants", "needs", "says"].contains(verb)
    }

    /// "hungry", "tired", "available": a word that says how somebody is has one in "ly" beside it. A few
    /// words for people have too ("friendly", "brotherly").
    private static func saysHowSomebodyIs(_ word: String) -> Bool {
        guard word.count >= 3, isPlainWord(word), !GrammarGuardData.withLyAnotherWord.contains(word), !GrammarGuardData.peopleOfAFamily.contains(word),
              !GrammarGuardData.notANoun.contains(word)
        else { return false }
        let adverb = word.hasSuffix("y") ? word.dropLast() + "ily" : word.hasSuffix("le") ? word.dropLast() + "y" : word + "ly"
        return Lexicon.shared.inBothDictionaries(String(adverb))
    }

    /// The text with "it's" where "its" stands in front of a word that says whose something is
    /// ("its his bike", "its ours"). Nothing belongs to "it" and to somebody else at once, so
    /// there is no second reading. The 270M model does not make this repair: it leaves the
    /// apostrophe out and exchanges "his" for "my" instead.
    public static func withCertainApostrophes(_ text: String) -> String {
        guard text.range(of: "its", options: .caseInsensitive) != nil else { return text }
        let owners = GrammarGuardData.possessives.sorted().joined(separator: "|")
        return text.replacingOccurrences(
            of: "(?<![\\w'’./@#-])([Ii])ts(?=[ \\t]+(?:\(owners))(?![\\w'’@/-]|\\.\\w))",
            with: "$1t's",
            options: .regularExpression
        )
    }

    /// The text with the question word where only one can stand and the hand lay beside its keys ("hi,
    /// jgio do I turn this off" -> "how"). Letter by letter such a word looks like nothing, and a model
    /// takes it for a name. Only in front of "do I", "can I" and the like: "gila do you want to come" and
    /// "gila is the one who called" speak to somebody or of somebody. It asks the spell checker, so not on
    /// the main thread. What it writes goes through the check like every other change.
    static func withTheQuestionWordThatWasMeant(in text: String, personalDictionary: Set<String>) -> String {
        // Written small: with a capital it is a name
        guard let place = text.range(
            of: "(?<=^|[.!?,:;][ \\t]|\\n)[a-z]{4,8}(?=[ \\t]+(?:do|did|can|could|should|would|will)[ \\t]+[Ii](?![\\w'’@/.-]))",
            options: .regularExpression
        ) else { return text }
        let typed = String(text[place])
        let words = ["who", "what", "when", "where", "why", "how", "which"]
        guard !words.contains(typed), !personalDictionary.contains(typed) else { return text }
        // "jgio" could be "who" without its w too, but the first letter is hardly ever the one left out
        let meant = words.filter {
            guard let first = typed.first, let its = $0.first else { return false }
            return (first == its || Slip.keysAreNeighbours(first, its)) && Slip.handLayBeside(typed: typed, meant: $0)
        }
        // (both dictionaries: one alone comes to accept odd words, see `judgeWordByTheCommonRules`)
        guard meant.count == 1, !Lexicon.shared.inBothDictionaries(typed),
              !Lexicon.shared.inBothDictionaries(capitalisingFirstLetter(typed))
        else { return text }
        return text.replacingCharacters(in: place, with: meant[0])
    }

    enum ItsReading { case contraction, possessive, cannotTell }

    /// "its" and "it's": "it's" in front of "been", "a", "not" or an -ing form, and where it opens
    /// a clause of two words ("its cold"); "its" in the middle of a clause ("wagged its tail").
    /// "Its colour faded" could be either as far as this check can see.
    static func itsReading(at i: Int, _ context: Context) -> ItsReading {
        guard context.a[i].trail.isEmpty, i + 1 < context.a.count else { return .cannotTell }
        let next = context.word(i + 1)
        if GrammarGuardData.afterAContraction.contains(next) || isIngForm(next) { return .contraction }
        // "its on the way", "its in the box": no noun for a possessive to belong to
        if GrammarGuardData.placeWords.contains(next) { return .contraction }
        // "its his bike", "its ours": nothing belongs to "it" and to somebody else at once
        if GrammarGuardData.possessives.contains(next) { return .contraction }
        // "its time to go", "its time we left", and not "its time has come"
        if next == "time", context.a[i + 1].trail.isEmpty, context.opensAClause(i),
           GrammarGuardData.afterItsTime.contains(context.word(i + 2))
        {
            return .contraction
        }
        if context.opensAClause(i) { return context.endsAClause(i + 1) ? .contraction : .cannotTell }
        return .possessive
    }

    // MARK: Which word of a group

    /// Whether the words around token `i` allow `proposed` in place of `typed`, both members of
    /// one group of confused words. For most groups there is no test and the answer is yes.
    private static func groupWordFits(typed: String, proposed: String, at i: Int, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        let token = context.a[i]
        let previous = context.wordBack(i)
        let next = token.trail.isEmpty ? context.word(i + 1) : ""
        let closesTheClause = context.endsAClause(i)
        let contractionFollower = ["a", "an", "the", "not", "going", "gonna"].contains(next) || isIngForm(next)

        switch proposed {
        case "a", "an":
            return !next.isEmpty && startsWithVowelSound(next) == (proposed == "an")
        case "they're", "you're", "who's":
            return standsBeforeWhatFollowsAContraction(i, context)
        case "we're":
            return context.opensAClause(i) && standsBeforeWhatFollowsAContraction(i, context)
        case "their", "whose":
            // A noun has to follow, and nothing that only follows "there" or "they're"
            return !closesTheClause && !next.isEmpty && !data.afterThere.contains(next) && !contractionFollower
        case "your":
            // A noun has to follow: "thanks for you help", and not "for you and me"
            if closesTheClause || next.isEmpty || contractionFollower { return false }
            if typed == "you" { return !data.notANoun.contains(next) }
            return !data.afterAContraction.contains(next)
        case "there":
            return closesTheClause || data.afterThere.contains(next)
        case "than":
            if comparesWithNothing(i, context) { return false }
            // After a word that compares: "better than", "more useful than"
            return (1...3).contains { k in
                let word = context.wordBack(i, k)
                return !word.isEmpty && (data.comparers.contains(word) || isComparative(word))
            }
        case "then":
            return !data.comparers.contains(previous) && !isComparative(previous)
        case "have":
            // "you should of called", "I know I should of", and not "I would of course pay"
            // (also when the model makes "might have chosen to change" of "might of course change")
            return typed != "of" || next != "course" && data.haveCallers.contains(previous) && (closesTheClause || isInFrontOfWhatWasDone(i, context))
        case "of":
            if typed == "have" { return false }
            // "turn it off before you leave": "of" has what it belongs to behind it
            return !(typed == "off" && (closesTheClause || next.isEmpty || data.clauseOpeners.contains(next)
                    || data.placeWords.contains(next) || ["before", "after", "now", "again", "today", "tonight"].contains(next)))
        case "and":
            // "an hour", "an apple" are right as they stand
            return !(typed == "an" && !next.isEmpty && startsWithVowelSound(next) && !data.notANoun.contains(next))
        case "these":
            if lacksOnlyItsApostrophe(i + 1, context) { return false }
            return isPluralLooking(next) || data.pluralQuantifiers.contains(next) || ["are", "were"].contains(next)
        case "those":
            if lacksOnlyItsApostrophe(i + 1, context) { return false }
        case "this":
            return !isPluralLooking(next) && !["are", "were"].contains(next)
        case "too":
            if closesTheClause || data.afterToo.contains(next) { return true }
            // Not in front of a verb, a noun phrase or a plural: "to go", "to the shop", "two tickets"
            return !data.notANoun.contains(next) && !data.plainVerbs.contains(next)
                && !Inflection.irregularBases.contains(next) && !isPluralLooking(next)
        case "to":
            if closesTheClause || ["much", "many"].contains(next) { return false }
            return !(typed == "two" && isPluralLooking(next))
        case "two":
            return isPluralLooking(next) || ["of", "more", "or"].contains(next)
        case "four":
            return false
        case "our" where typed == "hour":
            // "an hour ago", "half an hour", "the last hour"
            return previous.isEmpty || !(data.determiners.contains(previous) || ["last", "next", "half", "per", "every"].contains(previous))
        case "peace":
            // "a piece of cake" and "peace of mind"
            return next != "of" || context.word(i + 2) == "mind"
        case "piece":
            return next != "of" || context.word(i + 2) != "mind"
        case "i", "he", "she", "we", "they":
            // An object at the end of its clause stays one: "for you and me", "she told him"
            if data.objectPronouns.contains(typed), closesTheClause || next.isEmpty { return false }
        case "me", "him", "her", "us", "them":
            if data.subjectPronouns.contains(typed), hasItsVerbBehindIt(i, typed: typed, context) { return false }
        case "stationery":
            // Paper and pens, a noun: not in front of another noun ("the stationary bus"),
            // unless it is one that stationery comes with ("stationery shop")
            if data.beForms.contains(previous) || data.beforeStationary.contains(previous) { return false }
            return closesTheClause || next.isEmpty || data.notANoun.contains(next) || data.afterStationery.contains(next)
        case "stationary":
            // Standing still: said of something ("was stationary", "stood stationary"), or in
            // front of it
            if data.beForms.contains(previous) || data.beforeStationary.contains(previous) { return true }
            return !closesTheClause && !next.isEmpty && !data.notANoun.contains(next) && !data.afterStationery.contains(next)
        case "for":
            return !(typed == "four" && isPluralLooking(next))
        default:
            break
        }
        // One of the two is a verb and the other is not: a verb does not follow "the", and where
        // a verb stands ("I ... the answer", "please ... the terms") the other word is wrong.
        let proposedIsVerb = data.verbOfAGroup.contains(proposed), typedIsVerb = data.verbOfAGroup.contains(typed)
        if proposedIsVerb, !typedIsVerb {
            // No verb behind "the", "of" or "were" ("we were here")
            return !previous.isEmpty && !data.beforeANoun.contains(previous) && !data.beForms.contains(previous)
        }
        if typedIsVerb, !proposedIsVerb {
            // The verb stands where a verb stands: behind "to", a helper verb or its subject
            // ("the build passed last night", "all users lose their settings"). Behind "the"
            // and one more word it is the verb only when the sentence goes on with what a verb
            // takes: "the funny think is" has its verb after it.
            if data.beforeAVerb.contains(previous) || lacksItsEnding(i, proposed, context) { return false }
            guard subject(of: i, context) != nil else { return true }
            return closesTheClause || next.isEmpty || data.beForms.contains(next) || data.modals.contains(next)
                || ["and", "or", "but", "has", "have", "had", "does", "do", "did"].contains(next)
        }
        return true
    }

    /// "Is Thursday better then?", "it was cheaper then and we had more time", "if it gets worse then call me":
    /// behind "then" stands nothing to compare with, so it is no "than".
    private static func comparesWithNothing(_ i: Int, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        guard context.a[i].trail.isEmpty, i + 1 < context.a.count else { return true }
        let next = context.word(i + 1), second = context.a[i + 1].trail.isEmpty ? context.word(i + 2) : ""
        if ["and", "but", "so", "or", "because", "though", "although", "than", "too"].contains(next) || data.saidAside.contains(next) { return true }
        // "If ... then": what is to be done, or what somebody can or will do. "I would rather walk then drive" is "than".
        var k = i - 1
        while k >= 0, context.a[k].trail.isEmpty, !["if", "when", "once", "unless"].contains(context.word(k)), k > context.sentenceStart(of: i) { k -= 1 }
        guard k >= 0, context.a[k].trail.isEmpty, ["if", "when", "once", "unless"].contains(context.word(k)),
              !(1...3).contains(where: { context.wordBack(i, $0) == "rather" })
        else { return false }
        if ["let's", "lets", "please", "don't", "just"].contains(next) || isAVerbForSure(next) { return true }
        if data.wordsASubjectStartsWith.contains(next) {
            // "If you are older then you pay more", and not "if it costs more then you think"
            return data.modals.contains(second) || ["don't", "can't", "won't"].contains(second)
                || isAVerbForSure(second) && !data.verbsOfTheMind.contains(second) && second != "have" && !context.endsAClause(i + 2)
        }
        return next.hasSuffix("'ll") || couldBeABaseVerb(next) && (data.wordsASubjectStartsWith.contains(second) || data.objectPronouns.contains(second))
    }

    /// "Should of called", "might of already left", "could of at least said so": behind "have" stands what was
    /// done, directly or with a small word between. In "would of course", "of" belongs to the word behind it.
    private static func isInFrontOfWhatWasDone(_ i: Int, _ context: Context) -> Bool {
        var k = i + 1
        if context.word(k) == "at", context.word(k + 1) == "least" {
            k += 2
        } else if GrammarGuardData.adverbsBetween.contains(context.word(k)) || context.word(k).hasSuffix("ly") || ["all", "both"].contains(context.word(k)) {
            k += 1
        }
        // The word as typed, or what the proposal makes of it ("should of went" -> "should have gone")
        return [context.word(k), context.partner[k].map { context.b[$0].lower } ?? ""].contains {
            ["been", "agreed"].contains($0) || isPastForm($0) || Inflection.isParticiple($0) || Inflection.pastEqualsBase.contains($0)
        }
    }

    /// A word that is the base form of a verb wherever it stands without an article: "go", "want".
    private static func isAVerbForSure(_ word: String) -> Bool {
        GrammarGuardData.plainVerbs.contains(word) || Inflection.irregularBases.contains(word) || GrammarGuardData.verbsOfTheMind.contains(word)
    }

    /// "When I ask he says no", "until I pay they keep the car": the pronoun has its own verb behind it, so it
    /// is the one who does it, and nothing is done to it. Not "let they go", "give they the keys", "I saw she
    /// at the market".
    private static func hasItsVerbBehindIt(_ i: Int, typed: String, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        guard context.a[i].trail.isEmpty else { return false }
        // "he never answers"
        let k = data.adverbsBetween.contains(context.word(i + 1)) && context.a[i + 1].trail.isEmpty ? i + 2 : i + 1
        let verb = context.word(k), previous = context.wordBack(i)
        guard !verb.isEmpty else { return false }
        if ["is", "are", "am", "was", "were", "has", "had", "does", "did"].contains(verb) || data.modals.contains(verb) || verb.hasSuffix("n't") { return true }

        // "When I ask she changes the subject", and not "I met she parents": where the word may be a noun as
        // well, a clause has to stand in front
        let start = context.sentenceStart(of: i)
        let isTheSecondClause = i - start >= 2 && (start..<(i - 1)).contains { j in
            let word = context.word(j)
            return data.opensTheClauseInFront.contains(word)
                || ["time", "moment", "minute", "day"].contains(word) && data.subjectPronouns.contains(context.word(j + 1))
                || word == "the" && (data.comparers.contains(context.word(j + 1)) || isComparative(context.word(j + 1)))
        }
        if typed == "he" || typed == "she" {
            for form in Inflection.analyses(verb) where form.form == .s {
                if isAVerbForSure(form.lemma) || isTheSecondClause && couldBeABaseVerb(form.lemma) { return true }
            }
        } else if !data.verbsThatHaveItDone.contains(previous) {
            if isAVerbForSure(verb) { return true }
            if isTheSecondClause, couldBeABaseVerb(verb), !data.hardlyEverAVerb.contains(verb), !data.verbsThatGive.contains(previous) { return true }
        }
        // "once I paid they shipped it", and not "we found he locked out"
        return isPastForm(verb) && (isTheSecondClause || !data.verbsThatHaveItDone.contains(previous) && !data.verbsThatLeaveSomebodySo.contains(previous))
    }

    /// "I'm write to you" -> "right", "we're buy a house" -> "by", "it is write in Python" -> "right": directly
    /// behind a form of "be" the verb has lost its ending, and the other word is right only where the clause
    /// closes ("I think you are write"). "We are hear to help" and "the shop is buy the station" say where.
    static func lacksItsEnding(_ i: Int, _ proposed: String, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        let typed = context.a[i].lower, be = context.wordBack(i)
        guard ["accept", "hear", "write", "buy", "see", "meet", "wait", "wear", "lose", "affect", "advise", "steal", "breathe", "think"].contains(typed),
              data.beForms.contains(be), context.a[i].trail.isEmpty, !context.endsAClause(i)
        else { return false }
        let next = context.word(i + 1)
        let isSomebody = data.subjectPronouns.contains(context.wordBack(i, 2)) || ["i'm", "you're", "we're", "they're", "he's", "she's"].contains(be)
        switch proposed {
        case "here": return data.determiners.contains(next) || data.objectPronouns.contains(next) || ["you", "it", "about"].contains(next)
        case "by", "where": return isSomebody
        // "The screw is lose again"
        case "loose": return isSomebody || data.determiners.contains(next)
        // "You are write about the price", "the hotel is write next to it", and not "I'm write about my order", "it is write in Python"
        case "right":
            if ["next", "here", "there", "behind", "beside", "outside", "under", "above", "now", "after", "before", "across", "around", "near", "over"].contains(next) { return false }
            return !isSomebody || next != "about" || ["am", "i'm"].contains(be)
        default: return true
        }
    }

    // MARK: Forms of a word

    private static func formIsCalledFor(
        _ relation: Inflection.Relation, typed: String, proposed: String, at i: Int, _ context: Context
    ) -> Bool {
        let data = GrammarGuardData.self
        // Nothing reaches across a mark: "Yes, did" is not "did" in front of the next word
        let before = [context.wordBack(i, 1), context.wordBack(i, 2), context.wordBack(i, 3)]
        let gapless = !before[0].isEmpty
        // "Two days ago I have ordered a lamp": wrong as it is, and "had ordered" is as wrong
        if proposed == "had", hasDoneItAtATimeThatIsOver(i, context) { return false }
        switch relation {
        case .agreement(let addsS, let lemma):
            // "lets" is "let's" without its apostrophe far more often than a verb that needs changing
            if data.apostropheLessContractions.contains(typed) { return false }
            // cost -> costs would move the sentence from the past into the present
            if addsS, Inflection.pastEqualsBase.contains(lemma) { return false }
            return numberIsCalledFor(typed: typed, proposed: proposed, takesS: addsS, lemma: lemma, at: i, context)
        case .sameTime:
            // "has went" -> "gone" behind "have" or "be", "I seen it" -> "saw" without them
            let behindAHelper = (1...3).contains { k in
                let word = context.wordBack(i, k)
                return data.participleCallers.contains(word) || data.beForms.contains(word)
            }
            if !behindAHelper, leavesOutItsHelper(i, typed: typed, context) { return false }
            return Inflection.isParticiple(proposed) == behindAHelper
        case .regularised:
            return true
        case .toBase:
            guard gapless else { return false }
            if data.baseFormCallers.contains(before[0]) { return true }
            if isAskedByAHelper(i, proposed, context) { return true }
            return data.baseFormCallers.contains(before[1])
                && (data.adverbsBetween.contains(before[0]) || data.pluralSubjects.contains(before[0])
                    || data.singularSubjects.contains(before[0]))
        case .toPast:
            return pastIsCalledFor(typed: typed, at: i, context)
        case .toParticiple(let alsoPast):
            // Directly after "have", or with one small adverb between: "have already eaten"
            if gapless, data.participleCallers.contains(before[0]) { return true }
            if gapless, data.participleCallers.contains(before[1]), data.adverbsBetween.contains(before[0]) { return true }
            // "was suppose to" -> "was supposed to"
            if gapless, data.beForms.contains(before[0]), context.word(i + 1) == "to" { return true }
            if gapless, isWhatIsDoneToIt(i, typed: typed, context) { return true }
            return alsoPast && pastIsCalledFor(typed: typed, at: i, context)
        case .toIng:
            guard gapless else { return false }
            // "it's you're turn": the sentence has its verb, "you're" stands for "your"
            if before[0] == "you're" || before[0] == "they're", data.beForms.contains(before[1]) { return false }
            if data.beForms.contains(before[0]) || data.ingFormCallers.contains(before[0]) { return true }
            // After "to" only in a few fixed phrases: "look forward to hearing", "am used to working"
            guard before[0] == "to" else { return false }
            if data.ingAfterTo.contains(before[1]) { return true }
            return data.ingAfterBeTo.contains(before[1])
                && (data.beForms.contains(before[2]) && (before[1] != "used" || isSomebody(before[2], in: context.wordBack(i, 4)))
                    || ["get", "gets", "got", "getting"].contains(before[2])
                    // "I'm not used to drive here"
                    || !context.kinds.isEmpty && before[2] == "not" && isSomebody(context.wordBack(i, 4), in: context.wordBack(i, 5)))
        }
    }

    /// "I am used to working", and not "the barn is used to store hay": only somebody gets used to a thing.
    /// "They" may be the keys.
    static func isSomebody(_ be: String, in front: String) -> Bool {
        let data = GrammarGuardData.self
        return ["i'm", "you're", "we're", "he's", "she's"].contains(be) || data.subjectPronouns.contains(front) && front != "they"
            || data.peopleOfAFamily.contains(front) || ["kids", "children", "people", "everyone", "everybody", "parents"].contains(front)
    }

    /// "You done with the car", "anyone seen my keys", "we done here", "he gone yet": "have" or "are" was left out,
    /// as people do when they ask. "You did with the car" says something else. Not "I done my homework", "look
    /// what you done", "you done a great job", "you seen him yesterday".
    private static func leavesOutItsHelper(_ i: Int, typed: String, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        guard !clauseSpeaksOfThePast(around: i, context) else { return false }
        let next = context.a[i].trail.isEmpty ? context.word(i + 1) : ""
        var k = context.indexBack(i, 1)
        while k > 0, context.a[k - 1].trail.isEmpty, data.adverbsBetween.contains(context.word(k)) || ["guys", "all", "two", "both"].contains(context.word(k)) { k -= 1 }
        guard k >= 0, context.a[k].trail.isEmpty else { return false }
        let who = context.word(k), opens = opensTheLine(k, context)
        if ["you", "y'all", "anyone", "anybody"].contains(who), opens {
            return !(typed == "done" && ["a", "an", "good", "great", "well", "nothing"].contains(next))
        }
        if next == "yet" || (1...4).contains(where: { context.word(i + $0) == "yet" && context.endsAClause(i + $0) }) { return true }
        // "The work done here is good": which work is told first, and the verb comes later
        let last = context.clause(around: i).upperBound
        if !data.subjectPronouns.contains(who), i < last, ((i + 1)...last).contains(where: { data.beForms.contains(context.word($0)) || data.modals.contains(context.word($0)) }) { return true }
        guard typed == "done" || typed == "gone" else { return false }
        // "Look what he done with the car"
        let isAThing = (context.sentenceStart(of: i)..<i).contains { ["what", "whatever", "which", "how", "that"].contains(context.word($0)) }
        if typed == "done", !isAThing, next == "with" || isIngForm(next) { return true }
        return opens && data.beforeAVerb.contains(who) && (context.endsAClause(i) || ["here", "already", "now"].contains(next) && context.endsAClause(i + 1))
    }

    /// "Does the app saves its settings", "why did the price went up": the helper verb opened the question, its
    /// subject stands between, and the verb goes back to its base form. Only for a measured model, and only
    /// where no other verb follows: "did the boys lost at the fair turn up", "does the heart beats counter reset".
    static func isAskedByAHelper(_ i: Int, _ proposed: String, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        guard !context.kinds.isEmpty, couldBeABaseVerb(proposed) || isAVerbForSure(proposed), !context.a[i].lower.hasSuffix("ing") else { return false }
        let isANoun = { (word: String) in
            word.count >= 2 && !data.notANoun.contains(word) && !data.adverbsBetween.contains(word) && !word.hasSuffix("ly") && isPlainWord(word)
        }
        // "the app", "the new app", "Sarah", "people"
        let noun = context.wordBack(i)
        let words: Int
        if data.singularSubjects.contains(noun) || data.pluralSubjects.contains(noun) {
            words = 1
        } else if !isANoun(noun) {
            return false
        } else if data.determiners.contains(context.wordBack(i, 2)) {
            words = 2
        } else if data.determiners.contains(context.wordBack(i, 3)), isANoun(context.wordBack(i, 2)) {
            words = 3
        } else if mayBeAName(i - 1, context) || isPluralLooking(noun) {
            words = 1
        } else {
            return false
        }
        let helper = context.wordBack(i, words + 1), place = context.indexBack(i, words + 1)
        guard helper != "to", data.baseFormCallers.contains(helper) else { return false }
        // It opens the question itself, or a question word does ("what time did the bus left")
        let start = context.sentenceStart(of: i)
        var first = start
        while first < place, data.wordsBeforeTheSentenceProper.contains(context.word(first)) { first += 1 }
        let asks = data.questionWords.contains(context.word(first)) || place > 0 && data.questionWords.contains(context.word(place - 1))
        // "Do the dishes left in the sink" is an order
        let opens = first == place || !context.a[max(place - 1, 0)].trail.isEmpty
        guard asks || opens && (helper != "do" || context.a[context.sentenceEnd(of: i)].trail.contains("?")) else { return false }
        return !anotherVerbFollows(i, helper: helper, context)
    }

    /// Behind token `i` and in its clause stands a word that can only be the verb of the question.
    private static func anotherVerbFollows(_ i: Int, helper: String, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        let typed = context.a[i].lower, last = context.clause(around: i).upperBound
        guard i < last else { return false }
        let opensANounPhrase: Set<String> = ["in", "on", "at", "for", "from", "with", "by", "of", "under", "near", "between", "into", "as"]
        // "the parcel sent on Monday", "the kids lost at the fair": what was done to it may be told first
        let mayTellWhichOne = isPastForm(typed) && data.placeWords.contains(context.word(i + 1))
        return ((i + 1)...last).contains { k in
            let word = context.word(k), before = context.word(k - 1)
            guard couldBeABaseVerb(word) || word.hasSuffix("ss") && Lexicon.shared.inDictionary(word + "ing"), !data.hardlyEverAVerb.contains(word),
                  before != "to", !data.determiners.contains(before), !data.possessives.contains(before),
                  !data.pluralQuantifiers.contains(before), !opensANounPhrase.contains(before)
            else { return false }
            if k == i + 1 {
                // "did the team finished work early", and "will the test results change", "did the money raised help"
                return typed.hasSuffix("s") ? helper != "does" : isAVerbForSure(word) || k == last && isPastForm(typed)
            }
            if isAVerbForSure(word) || mayTellWhichOne { return true }
            // "the new house", "with fresh paint"
            let two = context.word(k - 2)
            return !data.notANoun.contains(before) && !(k - 2 > i && (data.determiners.contains(two) || opensANounPhrase.contains(two)))
        }
    }

    /// "The house was build in 1920", "your order will be send tomorrow": directly behind a form of "be", with
    /// the place, the time or the end of the clause behind it. Only for a measured model. Not "all he did was
    /// complain", "the plan is move in June", "the shop is open on Sunday", "there will be rain in the afternoon".
    private static func isWhatIsDoneToIt(_ i: Int, typed: String, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        let be = context.wordBack(i)
        guard !context.kinds.isEmpty, data.beForms.contains(be), !["there's", "what's", "who's"].contains(be), couldBeABaseVerb(typed),
              !data.verbsThatSayHowItIs.contains(typed), !data.verbsWithoutAnObject.contains(typed)
        else { return false }
        let next = context.a[i].trail.isEmpty ? context.word(i + 1) : ""
        if typed == "close", ["to", "by", "enough"].contains(next) { return false }
        // "The door was lock, so we left", and not "surround, coding, and styled"
        let goesOn = context.a[i].trail.contains(",") && !data.clauseOpeners.contains(context.word(i + 1)) && !data.wordsASubjectStartsWith.contains(context.word(i + 1))
        guard context.endsAClause(i) && !goesOn || data.placeWords.contains(next) || data.timeAdverbs.contains(next) || data.weekdays.contains(next) || next.hasSuffix("ly")
            || ["of", "to", "into", "as", "about", "during", "through", "without", "twice", "early", "late"].contains(next)
            || ["this", "last", "next", "every"].contains(next) && (data.whenItIsDone.contains(context.word(i + 2)) || data.months.contains(context.word(i + 2)))
        else { return false }
        let start = context.sentenceStart(of: i)
        return !(start..<i).contains { k in
            let word = context.word(k)
            return data.whatIsToBeDone.contains(word) || word == "there" || word == "all" && data.subjectPronouns.contains(context.word(k + 1))
        }
    }

    private static func pastIsCalledFor(typed: String, at i: Int, _ context: Context) -> Bool {
        if clauseSpeaksOfThePast(around: i, context) { return true }
        // "the driver say he left it": a base form behind "the driver" is wrong as typed,
        // whatever the time, and the clause goes on in the past. The model chose between
        // "says" and "said"; nothing is moved into the past that was right in the present.
        let previous = context.wordBack(i)
        guard !previous.isEmpty, previous != "i", previous != "you", couldBeABaseVerb(typed), !typed.hasSuffix("s"),
              subject(of: i, context) == .one
        else { return false }
        return context.clause(around: i).contains { k in
            guard k > i, k <= i + 4, isPastForm(context.word(k)), let j = context.partner[k] else { return false }
            return context.b[j].lower == context.word(k)
        }
    }

    /// "Last week I have been in Berlin": a participle behind "have", and a time that is over. Not "yesterday I have a
    /// meeting", and not "he has left when I got there".
    private static func hasDoneItAtATimeThatIsOver(_ i: Int, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        let k = data.adverbsBetween.contains(context.word(i + 1)) || context.word(i + 1) == "not" ? i + 2 : i + 1
        guard k < context.a.count, isPastForm(context.word(k)) || Inflection.isParticiple(context.word(k)) || context.word(k) == "been" else { return false }
        return context.clause(around: i).contains { n in
            let word = context.word(n)
            return word == "yesterday" || word == "ago" || word == "last" && data.timeNounsAfterLast.contains(context.word(n + 1))
        }
    }

    enum Number { case one, many }

    /// A change of number (show/shows, cat/cats, is/are) is kept only when a word next to it
    /// calls for it: its subject, or the word that counts it.
    private static func numberIsCalledFor(
        typed: String, proposed: String, takesS: Bool, lemma: String, at i: Int, _ context: Context
    ) -> Bool {
        let data = GrammarGuardData.self
        let previous = context.wordBack(i)
        // "the loop ends when i is zero", "i never reaches 10"
        let who = context.indexBack(i, data.adverbsBetween.contains(previous) ? 2 : 1)
        if who >= 0, isAVariable(who, context) { return false }

        // "be" goes with its subject, and with "I" in its own way
        if lemma == "be" {
            let subject = subject(of: i, context)
            switch proposed {
            // "my brother and I" are two
            case "am": return previous == "i" && context.wordBack(i, 2) != "and"
            case "is": return subject == .one && previous != "i" && previous != "you"
            case "was": return subject == .one || previous == "i"
            case "are", "were": return subject == .many && (previous != "i" || context.wordBack(i, 2) == "and") && !saysThatTheseAreOneThing(i, context)
            default: return false
            }
        }

        // The base form after "did" or "can", with the subject between in a question:
        // "does he likes" -> "like". After "to" only a word that is a verb and nothing else:
        // "to shows" is "to show", "listen to songs" stays.
        if !takesS {
            let helpers = data.baseFormCallers.subtracting(["to"])
            let second = context.wordBack(i, 2)
            if helpers.contains(previous) { return true }
            if helpers.contains(second), data.pluralSubjects.contains(previous) || data.singularSubjects.contains(previous) { return true }
            if previous == "to", data.plainVerbs.contains(proposed) || Inflection.irregularBases.contains(proposed) { return true }
            if isAskedByAHelper(i, proposed, context) { return true }
        } else if isAWishOrAQuestion(i, typed: typed, context) || takesNoS(i, proposed, context) || asksWithoutItsHelper(i, context) {
            return false
        }
        // "she has a good idea": the thing, and no verb of "a good" that would take an -s. A measured model may
        // also take one off that has a word between ("a new phones")
        if isTheOneThing(i, context) {
            if takesS { return false }
            if !context.kinds.isEmpty, endsItsPhrase(i, context) { return true }
        }
        // "these is my last bottle": one thing as well. Not "the trouble is my brother need help"
        if takesS, (1...2).contains(where: {
            data.determiners.contains(context.wordBack(i, $0)) && ["is", "was"].contains(context.wordBack(i, $0 + 1)) && ["these", "those", "this", "that", "it"].contains(context.wordBack(i, $0 + 2))
        }) { return false }
        // As a verb: what its subject is
        if let subject = subject(of: i, context) {
            return (subject == .one) == takesS
        }
        // "twenty percent", "two dozen", "five thousand" take no plural
        if takesS, data.countedWithoutPlural.contains(typed) { return false }
        // As a noun: the verb behind it ("the reports is" -> "report"), when the proposal leaves
        // that verb alone
        if context.a[i].trail.isEmpty, let j = context.partner[i + 1], context.b[j].lower == context.word(i + 1) {
            let verb = context.word(i + 1)
            if ["is", "was", "has", "does", "isn't", "wasn't", "doesn't", "hasn't"].contains(verb) { return !takesS }
            if ["are", "were", "have", "aren't", "weren't"].contains(verb) { return takesS }
        }
        // ...or the helper verb in front of its article ("does the shops close" -> "shop")
        if data.determiners.contains(previous), !data.singularDeterminers.contains(previous) {
            let helper = context.wordBack(i, 2)
            if ["does", "is", "was", "has", "doesn't"].contains(helper) { return !takesS }
        }
        // As a noun: what counts it, directly in front or with one word between ("two big dog")
        for k in 1...2 {
            let at = context.indexBack(i, k)
            let counter = context.wordBack(i, k)
            guard at >= 0, !counter.isEmpty else { break }
            let isNumberAboveOne = context.a[at].core.allSatisfy(\.isNumber) && (Int(context.a[at].core) ?? 0) > 1
            if data.pluralQuantifiers.contains(counter) || isNumberAboveOne { return takesS }
            // "Check this numbers", "I like that shoes": the plural is what was meant, and "this" is wrong
            if counter == "this" || counter == "that" { return false }
            if data.singularDeterminers.contains(counter) { return !takesS }
            // Only an adjective may stand between: not a verb, not a noun of its own ("every
            // children needs": what is wrong there is the noun)
            if k == 1, data.notANoun.contains(counter) || isPluralLooking(counter) { break }
        }
        return false
    }

    /// "Anyone want coffee", "hey anybody know a good dentist": a question with its "does" left out. "Everyone
    /// have a great day", "everybody have fun": a wish. "Everyone have their own key" is neither.
    private static func isAWishOrAQuestion(_ i: Int, typed: String, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        let k = context.indexBack(i, data.adverbsBetween.contains(context.wordBack(i)) || context.wordBack(i) == "please" ? 2 : 1)
        guard k >= 0, context.a[k].trail.isEmpty, !typed.hasSuffix("n't"), opensTheLine(k, context) else { return false }
        switch context.word(k) {
        case "anyone", "anybody": return true
        case "everyone", "everybody": return typed == "have" && context.a[i].trail.isEmpty && ["a", "an", "fun"].contains(context.word(i + 1))
        default: return false
        }
    }

    /// "These is a nice place", "these is the wrong branch": what stands behind the verb is one thing, so "these"
    /// is what is wrong. Not "these is my friends", "these is a few of the photos".
    private static func saysThatTheseAreOneThing(_ i: Int, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        guard ["these", "those"].contains(context.wordBack(i)), context.a[i].trail.isEmpty, data.determiners.contains(context.word(i + 1)) else { return false }
        for k in (i + 2)..<(i + 6) {
            let word = context.word(k)
            if ["few", "lot", "couple", "bunch", "and", "or"].contains(word) || isPluralLooking(word) { return false }
            // "my clothes", "the jeans"
            if word.hasSuffix("s"), !word.hasSuffix("ss"), word.count > 3 { return false }
            if word.isEmpty || !context.a[k].trail.isEmpty || data.notANoun.contains(word) || data.placeWords.contains(word) { break }
        }
        return true
    }

    /// "This weeks numbers look good", "that guys dog", "this guys an idiot": the plural behind "this" and "that" has
    /// its noun or its "is" behind it, so an apostrophe is missing and "this" is right.
    static func lacksOnlyItsApostrophe(_ i: Int, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        guard i + 1 < context.a.count, context.a[i].trail.isEmpty, context.word(i).hasSuffix("s"), isPluralLooking(context.word(i)) else { return false }
        let next = context.word(i + 1)
        if ["a", "an"].contains(next) || isIngForm(next) { return true }
        // "This months rent is due", "that guys dog bit me": both could be verbs, and the verb of the sentence stands behind
        // them. Not "this files need to be checked"
        let isATime = data.timeNounsAfterLast.contains(String(context.word(i).dropLast()))
        let behind = context.word(data.adverbsBetween.contains(context.word(i + 2)) ? i + 3 : i + 2)
        let itsVerbStandsBehind = data.beForms.contains(behind) || ["has", "does", "did"].contains(behind) || isPastForm(behind)
        if couldBeABaseVerb(next), !data.notANoun.contains(next), !data.adverbsBetween.contains(next), !data.modals.contains(next), !isAVerbForSure(next), isATime || itsVerbStandsBehind { return true }
        // "These shoes look nice", "these files need work", "these kids over there"
        return next.count >= 3 && isPlainWord(next) && !data.notANoun.contains(next) && !data.placeWords.contains(next) && !data.timeAdverbs.contains(next)
            && !data.clauseOpeners.contains(next) && !data.beForms.contains(next) && !data.modals.contains(next) && !data.adverbsBetween.contains(next)
            && !data.subjectPronouns.contains(next) && !data.objectPronouns.contains(next) && !next.hasSuffix("ly") && !next.contains("'")
            && !data.numberWords.contains(next) && !data.pluralQuantifiers.contains(next)
            && !isPastForm(next) && (!couldBeABaseVerb(next) || isPluralLooking(next))
    }

    /// "How does this function work" is not "works", also where a word is taken out that the check keeps; and
    /// "where she work?" lacks its "does".
    static func takesNoS(_ i: Int, _ proposed: String, _ context: Context) -> Bool {
        proposed == context.a[i].lower + "s" && (isAskedByAHelper(i, context.a[i].lower, context) || asksWithoutItsHelper(i, context))
    }

    /// "What he need to bring?": what is missing is "does", and "What he needs to bring?" is no better.
    private static func asksWithoutItsHelper(_ i: Int, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        guard context.a[context.sentenceEnd(of: i)].trail.contains("?") else { return false }
        var first = context.sentenceStart(of: i)
        while first < i, data.wordsBeforeTheSentenceProper.contains(context.word(first)) || data.greetings.contains(context.word(first)) { first += 1 }
        guard ["what", "where", "when", "why", "how"].contains(context.word(first)), context.a[first].trail.isEmpty else { return false }
        // "What he need", "what this function return", "where the bus stop"
        let subject = (first + 1)..<i
        if subject.count == 1 { return data.singularSubjects.contains(context.word(first + 1)) || mayBeAName(first + 1, context) }
        return (2...3).contains(subject.count) && data.determiners.contains(context.word(first + 1))
            && !subject.contains { data.beForms.contains(context.word($0)) || data.modals.contains(context.word($0)) || data.baseFormCallers.contains(context.word($0)) }
    }

    /// "This is a good idea", "I need to buy a new phone": with "a" in front of it, or in front of its adjective,
    /// and the verb in front of that, the word is a thing. In "a dog bark at night" and "I think a dog bark" it
    /// is the verb.
    private static func isTheOneThing(_ i: Int, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        guard let back = [1, 2].first(where: { ["a", "an"].contains(context.wordBack(i, $0)) }), back == 1 || !data.notANoun.contains(context.wordBack(i)) else { return false }
        let article = context.indexBack(i, back), clause = context.clause(around: article)
        guard article > clause.lowerBound,
              !Inflection.analyses(context.word(article - 1)).contains(where: { data.leadIns.contains($0.lemma) })
        else { return false }
        return (clause.lowerBound..<article).contains { k in
            let word = context.word(k), before = k > clause.lowerBound ? context.word(k - 1) : ""
            if data.beForms.contains(word) || data.modals.contains(word) || ["has", "have", "had", "do", "does", "did"].contains(word) || isPastForm(word) { return true }
            // "during the show", "at work"
            guard !data.determiners.contains(before), !data.placeWords.contains(before) else { return false }
            return isAVerbForSure(word) || data.beforeAVerb.contains(before) && couldBeABaseVerb(word)
                || Inflection.analyses(word).contains { $0.form == .s && (isAVerbForSure($0.lemma) || k == article - 1 && couldBeABaseVerb($0.lemma)) }
        }
    }

    /// Behind token `i` its phrase is over: "a new phones for my son", and not "a new sales office".
    private static func endsItsPhrase(_ i: Int, _ context: Context) -> Bool {
        let next = context.word(i + 1), data = GrammarGuardData.self
        return context.endsAClause(i) || data.notANoun.contains(next) || data.placeWords.contains(next) || data.timeAdverbs.contains(next)
    }

    /// The letter i of a program and not the word I: "the loop ends when i is zero", "for i in", "npm i". Written
    /// small, with a verb behind it that goes with a thing. "I is tired" and "i wants to go" are slips.
    static func isAVariable(_ i: Int, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        let token = context.a[i]
        guard token.core == "i", token.lead.isEmpty else { return false }
        let previous = context.wordBack(i), next = token.trail.isEmpty ? context.word(i + 1) : ""
        if data.programsWithTheCommandI.contains(previous), !data.determiners.contains(context.wordBack(i, 2)) {
            return !(data.modals.contains(next) || ["have", "had", "am", "was", "do", "did", "get", "got", "see"].contains(next) || next.hasSuffix("n't"))
        }
        if previous == "for", next == "in" { return true }
        let k = data.adverbsBetween.contains(next) ? i + 2 : i + 1
        let verb = context.word(k), second = context.a[min(k, context.a.count - 1)].trail.isEmpty ? context.word(k + 1) : ""
        if verb == "is" || verb == "isn't" {
            // "i is not zero", and "i is not coming"
            let what = data.adverbsBetween.contains(second) ? context.word(k + 2) : second
            return !what.isEmpty && !isIngForm(what) && !data.howAPersonIs.contains(what)
        }
        guard verb.hasSuffix("s"), !["has", "was", "does", "is", "as", "this", "always"].contains(verb),
              Inflection.analyses(verb).contains(where: { $0.form == .s && couldBeABaseVerb($0.lemma) && !data.verbsOfTheMind.contains($0.lemma) })
        else { return false }
        return (context.sentenceStart(of: i)...context.sentenceEnd(of: i)).contains { data.wordsAboutACounter.contains(context.a[$0].lower) }
    }

    /// The number of the subject of the verb at token `i`, read from the words next to it. Nil
    /// when nothing next to the verb says.
    private static func subject(of i: Int, _ context: Context) -> Number? {
        let data = GrammarGuardData.self
        let a = context.a
        let start = context.sentenceStart(of: i)

        // "there is two" -> "are", "there are a" -> "is": the subject comes after
        if i > start, context.word(i - 1) == "there" || context.word(i - 1) == "here", a[i].trail.isEmpty {
            let next = context.word(i + 1)
            if data.pluralQuantifiers.contains(next) { return .many }
            if ["a", "an", "one", "no", "another"].contains(next) { return .one }
            return nil
        }
        // A question: "is the reports ready", "where is my keys", "what time does the shops close".
        // The subject stands behind the helper verb.
        let helper = ["is", "are", "was", "were", "do", "does", "don't", "doesn't", "has", "have"].contains(context.word(i))
        let opensAQuestion = i == start || data.questionWords.contains(context.word(start))
        if helper, opensAQuestion, a[i].trail.isEmpty, !data.pluralSubjects.contains(context.wordBack(i)),
           !data.singularSubjects.contains(context.wordBack(i))
        {
            let next = context.word(i + 1)
            if data.singularSubjects.contains(next), next != "this", next != "that" { return .one }
            if data.pluralSubjects.contains(next) { return .many }
            // "the shops", "my new keys"
            if data.determiners.contains(next), i + 2 < a.count, a[i + 1].trail.isEmpty {
                let noun = isPluralLooking(context.word(i + 2)) || a[i + 2].trail.isEmpty && isPluralLooking(context.word(i + 3))
                if noun { return .many }
                if i == start { return nil }
            }
            if i == start { return nil }
        }

        var k = context.indexBack(i, 1)
        if k > start, a[k].trail.isEmpty, data.adverbsBetween.contains(context.wordNow(k)) { k = context.indexBack(k, 1) }
        guard k >= start, a[k].trail.isEmpty else { return nil }
        let word = context.wordNow(k)
        let oneBack = context.indexBack(k, 1), twoBack = context.indexBack(k, 2)
        // "my brother and I are"
        if oneBack >= start, context.word(oneBack) == "and" { return .many }
        // "one of them doesn't", "each of us has"
        if oneBack > start, context.word(oneBack) == "of", ["them", "us", "you", "these", "those"].contains(word),
           ["each", "one", "either", "neither"].contains(context.word(context.indexBack(oneBack, 1)))
        {
            return .one
        }
        if data.pluralSubjects.contains(word) { return .many }
        if data.singularSubjects.contains(word) {
            // "this" and "that" point at a noun as often as they are the subject
            return word == "this" || word == "that" ? nil : .one
        }
        if isPluralLooking(word) {
            // "how long it takes depends": a word in -s behind "it" is a verb, not what the
            // next verb is said of
            if oneBack >= start, ["it", "he", "she", "who", "which", "what", "that", "this", "one", "nobody",
                                  "everyone", "everybody", "someone", "somebody"].contains(context.wordNow(oneBack)) {
                return nil
            }
            // "each of the managers has", "one of the reports is"
            for back in stride(from: k - 1, through: max(start, k - 4), by: -1) where context.word(back) == "of" {
                if ["each", "one", "either", "neither"].contains(context.word(back - 1)) { return .one }
            }
            // "every children": the noun is what is wrong, not the verb
            if oneBack >= start, data.singularDeterminers.contains(context.wordNow(oneBack)) { return nil }
            return .many
        }
        // A name inside the sentence
        if a[k].core.first?.isUppercase == true, k > start, isPlainWord(a[k].core) { return .one }
        // A noun with its article: "the system shows", "their internal schedule shows"
        guard word.count >= 3, isPlainWord(a[k].core), !data.notANoun.contains(word), !word.hasSuffix("s") else { return nil }
        let isArticle: (String) -> Bool = { data.determiners.contains($0) && !["no", "some", "any", "quite", "awful", "whole", "these", "those"].contains($0) }
        if oneBack >= start, isArticle(context.wordNow(oneBack)) { return .one }
        if twoBack >= start, isArticle(context.wordNow(twoBack)), !data.notANoun.contains(context.wordNow(oneBack)) { return .one }
        return nil
    }

    /// A plural: ends in "s" and the dictionary knows the word without it, or one of the few
    /// plurals without "s".
    static func isPluralLooking(_ word: String) -> Bool {
        if GrammarGuardData.irregularPlurals[word] != nil { return true }
        guard word.count >= 4, word.hasSuffix("s"), !word.hasSuffix("ss"), !GrammarGuardData.notAnSForm.contains(word),
              isPlainWord(word)
        else { return false }
        var stems = [String(word.dropLast())]
        if word.hasSuffix("ies") { stems.append(String(word.dropLast(3)) + "y") }
        if word.hasSuffix("es") { stems.append(String(word.dropLast(2))) }
        return stems.contains { $0.count >= 3 && Lexicon.shared.inDictionary($0) } && Lexicon.shared.inDictionary(word)
    }

    /// The -ing form of a verb: "going", "raining". Not "thing", "bring" or "morning".
    static func isIngForm(_ word: String) -> Bool {
        guard word.count >= 5, word.hasSuffix("ing"), !GrammarGuardData.notAnIngForm.contains(word) else { return false }
        return Inflection.analyses(word).contains { analysis in
            analysis.form == .ing
                && (Inflection.irregularBases.contains(analysis.lemma)
                    || (analysis.lemma.count >= 3 && Lexicon.shared.inDictionary(analysis.lemma)))
        }
    }

    /// A word that can be the base form of a verb: the dictionary knows its -ing form.
    static func couldBeABaseVerb(_ word: String) -> Bool {
        let data = GrammarGuardData.self
        if data.plainVerbs.contains(word) || Inflection.irregularBases.contains(word) { return true }
        guard word.count >= 3, isPlainWord(word), !word.contains("'"), !data.notANoun.contains(word),
              !word.hasSuffix("ing"), !word.hasSuffix("ed") || word.hasSuffix("need"), !word.hasSuffix("s")
        else { return false }
        var forms = [word + "ing"]
        if word.hasSuffix("e") { forms.append(String(word.dropLast()) + "ing") }
        if let last = word.last, !"aeiouwy".contains(last) { forms.append(word + String(last) + "ing") }
        return forms.contains { Lexicon.shared.inDictionary($0) }
    }

    /// A verb in the past: "was", "went", "started".
    static func isPastForm(_ word: String) -> Bool {
        if GrammarGuardData.pastMarkers.contains(word), word != "yesterday", word != "ago" { return true }
        if GrammarGuardData.notAPastForm.contains(word) { return false }
        return Inflection.analyses(word).contains { analysis in
            switch analysis.form {
            case .past:
                return true
            case .pastOrParticiple:
                if Inflection.irregularBases.contains(analysis.lemma) { return analysis.lemma != word }
                return analysis.lemma.count >= 3 && word.hasSuffix("ed") && Lexicon.shared.inDictionary(analysis.lemma)
            default:
                return false
            }
        }
    }

    /// A verb is moved into the past only when its own clause names a past time (yesterday, an
    /// hour ago, last week), or when it follows a clause in the past: joined to it by "and" with
    /// the same subject ("went to the shop and buy"), or in a clause that opens with "when",
    /// "until", "after" ("was at the park when it start raining"). A "was" anywhere else in the
    /// sentence does not do: "I was told that you want the blue one" stays as it is.
    private static func clauseSpeaksOfThePast(around i: Int, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        let clause = context.clause(around: i)
        // The clause speaks of now
        for k in clause where k != i && data.presentWords.contains(context.word(k)) { return false }
        // A past time in the clause itself
        for k in clause where k != i {
            let word = context.word(k)
            if word == "yesterday" || word == "ago" { return true }
            if word == "last", data.timeNounsAfterLast.contains(context.word(k + 1)) { return true }
        }
        // A verb in the past in the clause in front, which the proposal leaves in the past
        func standsInThePast(_ range: ClosedRange<Int>) -> Bool {
            range.contains { k in
                guard isPastForm(context.word(k)) else { return false }
                guard let j = context.partner[k] else { return false }
                return isPastForm(context.b[j].lower)
            }
        }
        let opener = clause.lowerBound
        guard opener > context.sentenceStart(of: i) else { return false }
        let before = context.clause(around: opener - 1)
        let openingWord = context.word(opener)
        // "... and buy", "... and then buy": the verb right behind "and", so the subject is the same
        if openingWord == "and", i == opener + 1 || (i == opener + 2 && ["then", "also", "just"].contains(context.word(opener + 1))) {
            return standsInThePast(before)
        }
        // "... when it start raining"
        if data.pastCarriers.contains(openingWord), i <= opener + 3 { return standsInThePast(before) }
        return false
    }

    static func startsWithVowelSound(_ word: String) -> Bool {
        for silentH in ["hour", "honest", "honor", "honour", "heir"] where word.hasPrefix(silentH) { return true }
        for consonantSound in ["uni", "use", "usu", "util", "eu", "one", "once", "ubi"] where word.hasPrefix(consonantSound) {
            return false
        }
        return word.first.map { "aeiou".contains($0) } ?? false
    }

    // MARK: Words joined, split, removed, added

    private static func joinIsARepair(_ i: Int, _ j: Int, _ context: Context) -> Reason {
        let first = context.a[i], second = context.a[i + 1], to = context.b[j]
        if context.isProtected(first) || context.isProtected(second) || isACompanyInTwoWords(i, becoming: to.lower, context) { return .protected }
        guard isPlainWord(to.core), !to.lower.contains("-"), first.trail.isEmpty, second.lead.isEmpty,
              to.lead == first.lead, Lexicon.shared.isKnown(to.lower)
        else { return .notAWord }
        let joined = first.lower + second.lower
        let bothAreWords = Lexicon.shared.isKnown(first.lower) && Lexicon.shared.isKnown(second.lower)
        if joined == to.lower {
            // "a part", "a way", "a head" are good English as two words
            if bothAreWords, GrammarGuardData.articles.contains(first.lower) { return .differentWord }
            return .joined
        }
        // One slip more than the space: "tom orow" -> "tomorrow". Between two real words only
        // where one of them is confused with the longer word anyway: "in eternal" -> "internal".
        guard to.lower.count >= 6, !Lexicon.shared.isKnown(joined),
              Slip.cost(typed: joined, meant: to.lower) <= Slip.oneSlip
        else { return .differentWord }
        let partners = GrammarGuardData.confusablePartners[to.lower] ?? []
        if bothAreWords, !partners.contains(first.lower), !partners.contains(second.lower) { return .differentWord }
        return .joined
    }

    /// One word becomes two only from the list of words that are often typed as one
    /// ("everytime", "alot"). Any other word the dictionary does not know may be a host name, a
    /// user name or a code, however well it reads as two words ("buildbox", "webadmin").
    private static func splitIsARepair(_ i: Int, _ j: Int, _ context: Context) -> Reason {
        let from = context.a[i], first = context.b[j], second = context.b[j + 1]
        if context.isProtected(from) || losesItsCompany(i, becoming: [first.lower, second.lower], context) { return .protected }
        guard first.trail.isEmpty, second.lead.isEmpty,
              GrammarGuardData.writtenAsOne[from.lower] == [first.lower, second.lower],
              !Lexicon.shared.isKnown(from.lower)
        else {
            // "ofline" is "offline" and not "of line"
            if GrammarGuardData.settledSpellings[from.lower] != nil { return .closerWordExists }
            return spaceIsMissing(i, j, context) ? .split : .differentWord
        }
        return .split
    }

    /// The reason a word may be removed, or nil when it may not.
    static func removalIsCalledFor(_ i: Int, _ context: Context) -> Reason? {
        let data = GrammarGuardData.self
        let token = context.a[i]
        guard !context.isProtected(token), isPlainWord(token.core) else { return nil }
        let word = token.lower
        let previous = i > 0 ? context.a[i - 1] : nil
        let next = i + 1 < context.a.count ? context.a[i + 1] : nil

        // The same word twice in a row, with nothing between them. One of the two stays: a proposal
        // that drops both keeps both ("at at the harbor" is not "the harbor"). And no quotation mark
        // or bracket goes with the other one: he said "at at".
        let isTwiceWithTheOneInFront = previous.map { $0.lower == word && $0.trail.isEmpty && token.lead.isEmpty } ?? false
        let isTwiceWithTheOneBehind = next.map { $0.lower == word && token.trail.isEmpty && $0.lead.isEmpty } ?? false
        if token.lead.isEmpty && token.trail.isEmpty,
           isTwiceWithTheOneInFront && context.partner[i - 1] != nil || isTwiceWithTheOneBehind && context.partner[i + 1] != nil {
            if data.wordsDoubledByMistake.contains(word) || standsTwiceByMistake(from: isTwiceWithTheOneInFront ? i - 1 : i, context) { return .doubledWord }
        }
        guard let next, token.trail.isEmpty, next.lead.isEmpty else { return nil }
        // "the there", "a my"
        if word == "the", data.neverAfterThe.contains(next.lower) { return .smallWord }
        if word == "a" || word == "an", data.neverAfterA.contains(next.lower) { return .smallWord }
        // "more taller", "most best"
        if word == "more" || word == "most", isComparative(next.lower) { return .smallWord }
        // "can to go", and not "will to some extent agree"
        if word == "to", let previous, data.modals.contains(previous.lower), couldBeABaseVerb(next.lower) { return .smallWord }
        return nil
    }

    static func isComparative(_ word: String) -> Bool {
        if GrammarGuardData.irregularComparatives.contains(word) { return true }
        for ending in ["er", "est"] where word.hasSuffix(ending) && word.count >= ending.count + 3 {
            let stem = String(word.dropLast(ending.count))
            var candidates = [stem, stem + "e"]
            if stem.hasSuffix("i") { candidates.append(String(stem.dropLast()) + "y") }
            let letters = Array(stem)
            if letters.count >= 3, letters[letters.count - 1] == letters[letters.count - 2] {
                candidates.append(String(stem.dropLast()))
            }
            if candidates.contains(where: { $0.count >= 3 && Lexicon.shared.inDictionary($0) }) { return true }
        }
        return false
    }

    private static func isSuperlative(_ word: String) -> Bool {
        if ["best", "worst"].contains(word) { return true }
        return word.hasSuffix("est") && word.count >= 6 && isComparative(word)
    }

    private static func additionIsCalledFor(_ j: Int, before: Int, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        let token = context.b[j]
        guard token.lead.isEmpty, token.trail.isEmpty, isPlainWord(token.core) else { return false }
        let word = token.lower
        if context.removedWords.contains(word) { return false }
        // The word in front as it will stand in the offered text: a repair counts ("me going"
        // -> "I am going")
        let previous = context.wordNow(context.indexBack(before, 1))
        // ...and the word behind it as well ("she wokring" -> "she is working")
        let next = context.wordNow(before)
        guard !next.isEmpty else { return false }
        if before > 0, !context.a[before - 1].trail.isEmpty { return false }
        // Never a word next to a code
        if before < context.a.count, !context.a[before].lead.isEmpty || context.isProtected(context.a[before]) { return false }
        if before > 0, context.isProtected(context.a[before - 1]) { return false }

        if data.articles.contains(word) {
            if data.determiners.contains(previous) { return false }
            // An article in front of a word that is never written without one
            if data.articleCalledFor[next] == word { return true }
            // "she is best student" -> "the best student": "the" between "be" and a superlative
            // that a noun follows
            if word == "the", data.beForms.contains(previous), isSuperlative(next),
               before + 1 < context.a.count, context.a[before].trail.isEmpty
            {
                let after = context.wordNow(before + 1)
                return after.count >= 3 && !data.notANoun.contains(after) && Lexicon.shared.inDictionary(after)
            }
            return false
        }
        // "she going" -> "she is going": the pronoun opens the clause, and an -ing form follows
        if let forms = data.beAfterPronoun[previous], forms.contains(word) {
            return isIngForm(next) && context.opensAClause(before - 1)
        }
        // "want go" -> "want to go": only in front of a verb that is not a noun as well
        if word == "to", data.toInfinitiveCallers.contains(previous) {
            return data.plainVerbs.contains(next)
        }
        return false
    }

    // MARK: Capitals

    static func capitalisingFirstLetter(_ text: String) -> String {
        guard let index = text.firstIndex(where: { $0.isLetter }) else { return text }
        return text.replacingCharacters(in: index...index, with: String(text[index]).uppercased())
    }

    /// `word` (small letters) written the way `typed` was: with a capital first letter, or all in capitals.
    static func matchingCapitals(of typed: String, in word: String) -> String {
        let letters = typed.filter(\.isLetter)
        guard let first = letters.first, first.isUppercase else { return word }
        if letters.count >= 2, letters.allSatisfy(\.isUppercase) { return word.uppercased() }
        return capitalisingFirstLetter(word)
    }
}

// MARK: - How likely a misspelling is

/// The price of turning the typed word into the word that was meant, counted in the slips people
/// make at a keyboard. A cheap slip is a likely one.
enum Slip {
    /// A letter that should stand twice typed once, or the other way round: "arive", "untill".
    static let doubled = 0.4
    /// Two letters next to each other swapped: "thier".
    static let swapped = 0.5
    /// An apostrophe or hyphen left out.
    static let mark = 0.2
    /// A letter left out: "intenal".
    static let leftOut = 0.7
    /// A letter replaced by one that sounds the same: "twise".
    static let soundAlike = 0.75
    /// A vowel replaced by another vowel where the word is stressed: "bild" is not "bold".
    static let wrongVowel = 0.8
    /// A vowel replaced by another vowel further back in the word, where they sound alike:
    /// "suger", "patiance", "projecter".
    static let weakVowel = 0.5
    /// A letter too many: "lastest".
    static let tooMany = 0.9
    /// The key next to the right one: "yohr" -> "your", "yime" -> "time". It happens to the
    /// first letter as often as to any other.
    static let neighbourKey = 0.85
    /// Any other letter replaced: "traking" -> "trading".
    static let wrongLetter = 1.3
    /// A slip in the first letter is rarer than anywhere else.
    static let firstLetter = 0.4

    /// At or below this the slip is one of the likeliest kinds and is accepted as it is.
    static let likely = 0.7
    /// One slip of any kind but a wrong letter.
    static let oneSlip = 0.9

    /// Beyond this the proposal is not a spelling of the typed word any more.
    static func limit(for typed: String) -> Double {
        switch typed.count {
        // Two or three letters the dictionary does not know are an abbreviation more often than a
        // slip ("rn", "tbh"): only swapped or doubled letters count ("teh", "wil").
        case ...3: return swapped
        case 4: return 0.9
        case 5...7: return 1.6
        default: return 2.1
        }
    }

    /// How far the letters alone leave it open whether a word is the one that was meant.
    enum Doubt { case none, some, much }

    /// For a change nobody gets to see. Of 521 words the spell checker had another one for, in lines people typed, that one was right
    /// 191 times in 202 up to `likely`, 88 in 128 up to `oneSlip`, and 30 in 86 further away, 24 of them in words of eight letters and
    /// more. In words of four and less, where the initials are ("gpt"), it was 29 in 105. A word that loses its s is another one nine times
    /// of ten ("chatbots" is not "chatbot").
    static func doubt(that meant: String, wasMeantBy typed: String) -> Doubt {
        let cost = cost(typed: typed, meant: meant)
        if typed.count <= 4 || cost > (typed.count >= 8 ? wrongLetter : oneSlip) || typed.hasSuffix("s") && !meant.hasSuffix("s") { return .much }
        return cost > likely ? .some : .none
    }

    private static let keyRows: [[Character]] = [Array("qwertyuiop"), Array("asdfghjkl"), Array("zxcvbnm")]
    /// Where each key lies: its row, and its place in key widths (each row stands further right).
    private static let keyPlaces: [Character: (row: Int, x: Double)] = {
        var places: [Character: (row: Int, x: Double)] = [:]
        for (row, keys) in keyRows.enumerated() {
            for (k, key) in keys.enumerated() { places[key] = (row, Double(k) + [0, 0.25, 0.75][row]) }
        }
        return places
    }()

    static func keysAreNeighbours(_ one: Character, _ other: Character) -> Bool {
        guard one != other, let p = keyPlaces[one], let q = keyPlaces[other] else { return false }
        return abs(p.row - q.row) <= 1 && abs(p.x - q.x) <= 1
    }

    /// A letter in front of a word makes a name for something new ("vnext", "ebook"), and not a
    /// slip, unless the finger hit two keys at once ("rthe") or one key twice ("tthe").
    /// - Parameter twoKeysAtOnce: whether keys side by side are taken for such a slip. ("ewallet" and "eshop" are words as well.)
    static func isALetterInFront(of word: String, typed: String, twoKeysAtOnce: Bool = true) -> Bool {
        guard typed.count >= 4, typed.dropFirst() == word[...],
              let extra = typed.first, let second = word.first
        else { return false }
        return extra != second && !(twoKeysAtOnce && keysAreNeighbours(extra, second))
    }

    /// The hand lay beside the right keys: every key that was pressed is a key of `meant` or lies
    /// next to one, in the order of the word, and at most one letter is missing ("jgio" for "how":
    /// j and g lie beside h, i beside o). Letter by letter such a word looks like nothing at all.
    /// Not enough by itself: "saay" lies beside the keys of "stay" and was meant as "say".
    static func handLayBeside(typed: String, meant: String) -> Bool {
        let x = Array(typed), y = Array(meant)
        guard x.count >= 4, y.count >= 3, abs(x.count - y.count) <= 2, !Set(x).isDisjoint(with: y)
        else { return false }
        // missed[j]: the fewest letters left out so far when the last key was meant for y[j]
        var missed = [Int?](repeating: nil, count: y.count)
        for (i, key) in x.enumerated() {
            var next = [Int?](repeating: nil, count: y.count)
            for j in y.indices where key == y[j] || keysAreNeighbours(key, y[j]) {
                if i == 0 { next[j] = j; continue }
                next[j] = missed[...j].enumerated().compactMap { k, m in m.map { $0 + max(0, j - k - 1) } }.min()
            }
            missed = next
        }
        return missed.enumerated().contains { j, m in m.map { $0 + y.count - 1 - j <= 1 } ?? false }
    }

    private static let vowels = Set("aeiouy")
    private static let soundAlikePairs: Set<String> = ["sc", "cs", "ck", "kc", "sz", "zs", "gj", "jg", "kq", "qk"]

    static func cost(typed: String, meant: String) -> Double {
        let x = Array(typed), y = Array(meant)
        let n = x.count, m = y.count
        if n == 0 || m == 0 { return Double(max(n, m)) }

        func leaveOut(_ j: Int) -> Double {
            // y[j] is missing from what was typed
            let character = y[j]
            if character == "'" || character == "-" { return mark }
            var price = leftOut
            if (j > 0 && y[j - 1] == character) || (j + 1 < m && y[j + 1] == character) { price = doubled }
            return price + (j == 0 ? firstLetter : 0)
        }
        func tooManyAt(_ i: Int) -> Double {
            // x[i] was typed and does not belong
            let character = x[i]
            if character == "'" || character == "-" { return mark }
            var price = tooMany
            if (i > 0 && x[i - 1] == character) || (i + 1 < n && x[i + 1] == character) { price = doubled }
            return price + (i == 0 ? firstLetter : 0)
        }
        // Where the first run of vowels ends: that is where the word is stressed, as far as
        // spelling can tell.
        var firstVowelsEnd = 0
        while firstVowelsEnd < n, !vowels.contains(x[firstVowelsEnd]) { firstVowelsEnd += 1 }
        while firstVowelsEnd < n, vowels.contains(x[firstVowelsEnd]) { firstVowelsEnd += 1 }

        func replace(_ i: Int, _ j: Int) -> Double {
            if x[i] == y[j] { return 0 }
            var price = wrongLetter
            if vowels.contains(x[i]) && vowels.contains(y[j]) {
                price = i >= firstVowelsEnd ? weakVowel : wrongVowel
            } else if soundAlikePairs.contains(String([x[i], y[j]])) {
                price = soundAlike
            }
            price += i == 0 ? firstLetter : 0
            return keysAreNeighbours(x[i], y[j]) ? min(price, neighbourKey) : price
        }

        var d = Array(repeating: Array(repeating: 0.0, count: m + 1), count: n + 1)
        for i in 1...n { d[i][0] = d[i - 1][0] + tooManyAt(i - 1) }
        for j in 1...m { d[0][j] = d[0][j - 1] + leaveOut(j - 1) }
        for i in 1...n {
            for j in 1...m {
                var best = min(
                    d[i - 1][j - 1] + replace(i - 1, j - 1),
                    d[i - 1][j] + tooManyAt(i - 1),
                    d[i][j - 1] + leaveOut(j - 1)
                )
                if i > 1, j > 1, x[i - 1] == y[j - 2], x[i - 2] == y[j - 1], x[i - 1] != x[i - 2] {
                    best = min(best, d[i - 2][j - 2] + swapped + (i == 2 ? firstLetter : 0))
                }
                d[i][j] = best
            }
        }
        return d[n][m]
    }
}

// MARK: - Forms of one word

/// Tells whether two words are forms of the same word, and which change of form leads from one to
/// the other: from endings (-s, -ed, -ing) and from the table of irregular verbs.
enum Inflection {
    enum Form { case base, s, past, participle, pastOrParticiple, ing }

    enum Relation: Equatable {
        /// show/shows, is/are, has/have, was/were. `addsS` says the proposal has the -s form.
        case agreement(addsS: Bool, lemma: String)
        /// seen/saw, went/gone: both speak of the past.
        case sameTime
        /// "buyed" -> "bought": a past formed with -ed from a verb that has a past of its own.
        case regularised
        case toBase
        case toPast
        /// `alsoPast`: the proposed form is the simple past as well (started, lost).
        case toParticiple(alsoPast: Bool)
        case toIng
    }

    static let pastEqualsBase: Set<String> = Set(GrammarGuardData.irregularVerbs.filter { $0.base == $0.past }.map(\.base))

    private static let irregular: [String: [(lemma: String, form: Form)]] = {
        var table: [String: [(lemma: String, form: Form)]] = [:]
        for verb in GrammarGuardData.irregularVerbs {
            if verb.past == verb.participle {
                table[verb.past, default: []].append((verb.base, .pastOrParticiple))
            } else {
                table[verb.past, default: []].append((verb.base, .past))
                table[verb.participle, default: []].append((verb.base, .participle))
            }
        }
        table["has", default: []].append(("have", .s))
        table["does", default: []].append(("do", .s))
        table["goes", default: []].append(("go", .s))
        return table
    }()

    static let irregularBases: Set<String> = Set(GrammarGuardData.irregularVerbs.map(\.base))

    /// Every way `word` can be read as a form of some word.
    static func analyses(_ word: String) -> [(lemma: String, form: Form)] {
        var found: [(lemma: String, form: Form)] = [(word, .base)]
        found += irregular[word] ?? []
        let letters = Array(word)
        let count = letters.count
        func stem(dropping k: Int) -> String { String(letters[0..<(count - k)]) }
        func undoubled(_ stem: String) -> String? {
            let s = Array(stem)
            guard s.count >= 3, s[s.count - 1] == s[s.count - 2] else { return nil }
            return String(s.dropLast())
        }

        // "news" is not "new" with an ending, "glasses" are not "glass": such a word has no stem
        if !GrammarGuardData.notAnSForm.contains(word) {
            if word.hasSuffix("ies"), count > 4 { found.append((stem(dropping: 3) + "y", .s)) }
            if word.hasSuffix("es"), count > 3 { found.append((stem(dropping: 2), .s)) }
            if word.hasSuffix("s"), !word.hasSuffix("ss"), count > 2 { found.append((stem(dropping: 1), .s)) }
        }
        // "children" is to "child" what "cats" is to "cat"
        if let singular = GrammarGuardData.irregularPlurals[word] { found.append((singular, .s)) }

        if word.hasSuffix("ied"), count > 4 { found.append((stem(dropping: 3) + "y", .pastOrParticiple)) }
        if word.hasSuffix("ed"), count > 3 {
            let base = stem(dropping: 2)
            found.append((base, .pastOrParticiple))
            found.append((stem(dropping: 1), .pastOrParticiple))
            if let single = undoubled(base) { found.append((single, .pastOrParticiple)) }
        }
        if word.hasSuffix("ing"), count > 4 {
            let base = stem(dropping: 3)
            found.append((base, .ing))
            found.append((base + "e", .ing))
            if let single = undoubled(base) { found.append((single, .ing)) }
            if base.hasSuffix("y") { found.append((String(base.dropLast()) + "ie", .ing)) }
        }
        return found
    }

    /// The changes of form that lead from `typed` to `proposed`. Empty when they are not forms of
    /// one word. Negations keep their "n't": "don't" and "doesn't" are compared as "do" and "does".
    /// "gone", "seen", "come": a form that stands behind "have" and is not the simple past.
    static func isParticiple(_ word: String) -> Bool {
        analyses(word).contains { $0.form == .participle }
    }

    static func relations(from typed: String, to proposed: String) -> [Relation] {
        var typed = typed, proposed = proposed
        let negatedTyped = typed.hasSuffix("n't"), negatedProposed = proposed.hasSuffix("n't")
        if negatedTyped != negatedProposed { return [] }
        if negatedTyped {
            typed = String(typed.dropLast(3))
            proposed = String(proposed.dropLast(3))
            // "can't" and "won't" are not "ca" and "wo" plus an ending
            if typed.count < 2 || proposed.count < 2 { return [] }
        }
        if typed == proposed { return [] }

        // "be" has forms of its own
        let be = GrammarGuardData.self
        if be.bePresent.contains(typed), be.bePresent.contains(proposed) { return [.agreement(addsS: false, lemma: "be")] }
        if be.bePast.contains(typed), be.bePast.contains(proposed) { return [.agreement(addsS: false, lemma: "be")] }
        if be.bePresent.contains(typed), be.bePast.contains(proposed) { return [.toPast] }

        var found: [Relation] = []
        for x in analyses(typed) {
            for y in analyses(proposed) where x.lemma == y.lemma {
                // A short stem is an accident ("as" is not "a" with an ending), unless the table has it
                guard x.lemma.count >= 3 || irregularBases.contains(x.lemma) else { continue }
                let relation: Relation?
                switch (x.form, y.form) {
                case (.base, .s): relation = .agreement(addsS: true, lemma: x.lemma)
                case (.s, .base): relation = .agreement(addsS: false, lemma: x.lemma)
                case (.past, .participle), (.participle, .past): relation = .sameTime
                case (.pastOrParticiple, .past), (.pastOrParticiple, .participle), (.pastOrParticiple, .pastOrParticiple):
                    // "buyed" -> "bought", "payed" -> "paid": the regular ending on an irregular verb
                    relation = irregularBases.contains(x.lemma) && typed.hasSuffix("ed") ? .regularised : nil
                case (.base, .past), (.s, .past): relation = .toPast
                case (.base, .participle), (.s, .participle): relation = .toParticiple(alsoPast: false)
                case (.base, .pastOrParticiple), (.s, .pastOrParticiple): relation = .toParticiple(alsoPast: true)
                case (.past, .base), (.participle, .base), (.pastOrParticiple, .base), (.ing, .base): relation = .toBase
                case (.base, .ing), (.s, .ing), (.past, .ing), (.participle, .ing), (.pastOrParticiple, .ing): relation = .toIng
                default: relation = nil
                }
                if let relation, !found.contains(relation) { found.append(relation) }
            }
        }
        return found
    }
}

// MARK: - The dictionary

/// How many words one review may still ask the spell checker about. A text of many words the
/// dictionary does not know (a log, a list of names, another language) would otherwise keep the
/// spell checker busy for a time the user notices.
final class LookupBudget: @unchecked Sendable {
    @TaskLocal static var current: LookupBudget?

    private(set) var questionsLeft: Int
    /// A word was not looked up because nothing was left: the review cannot be relied on.
    private(set) var ranOut = false

    init(questions: Int) { questionsLeft = questions }

    /// True when a question may be asked; counts it.
    func take(_ count: Int) -> Bool {
        guard questionsLeft > 0 else {
            ranOut = true
            return false
        }
        questionsLeft -= count
        return true
    }
}

/// What the macOS spell checker knows, remembered: the same words are asked about again and again
/// while a sentence is being typed.
///
/// The check runs on several threads (the suggestion pipeline off the main actor, the pre-check
/// in front of a request). The spell checker is asked by one of them at a time: the lock is held
/// across the call, so two reviews never stand in the spell checker together and an answer is
/// remembered for the word it was given for.
final class Lexicon: @unchecked Sendable {
    static var shared: Lexicon { handedIn ?? ofThisMac }
    private static let ofThisMac = Lexicon()

    /// For testing. The lists of macOS are not the same from one hour to the next: "jgio" was a word at nine and none at ten past,
    /// and "how" stood in its list and then did not. A test of what is made of a list hands the list in.
    @TaskLocal static var handedIn: Lexicon?
    /// These words are in no dictionary and have this list, whatever macOS says. Every other word is asked about as always, and
    /// has an empty list.
    private let lists: [String: [String]]?
    /// These are taken for words, as macOS takes some strings for words that are none.
    private let accepted: Set<String>

    init(lists: [String: [String]]? = nil, accepting accepted: Set<String> = []) {
        self.lists = lists
        self.accepted = accepted
    }

    private let lock = NSLock()
    private var known: [String: Bool] = [:]
    private var suggested: [String: [String]] = [:]
    private var corrected: [String: Bool] = [:]
    private var inBoth: [String: Bool] = [:]
    private let documentTag = NSSpellChecker.uniqueSpellDocumentTag()
    /// How often the spell checker itself was asked, and how long it took: for measuring.
    private(set) var questions = 0
    private(set) var suggestionLists = 0
    private(set) var nanoseconds: UInt64 = 0

    /// How many threads were inside the spell checker at one moment, at most: for testing. Counted
    /// apart from the lock above, so that it shows what really happened.
    private let meterLock = NSLock()
    private var insideNow = 0
    private var mostInsideAtOnce = 0
    var mostThreadsInTheSpellCheckerAtOnce: Int {
        meterLock.lock()
        defer { meterLock.unlock() }
        return mostInsideAtOnce
    }

    private func enterSpellChecker() {
        meterLock.lock()
        insideNow += 1
        mostInsideAtOnce = max(mostInsideAtOnce, insideNow)
        meterLock.unlock()
    }

    private func leaveSpellChecker() {
        meterLock.lock()
        insideNow -= 1
        meterLock.unlock()
    }

    /// The spell checker knows the word, in American or in British spelling. (American is the
    /// dictionary the typo fixer asks as well, so it is loaded already.)
    func inDictionary(_ word: String) -> Bool {
        guard !word.isEmpty else { return false }
        lock.lock()
        defer { lock.unlock() }
        if let cached = known[word] { return cached }
        // Nothing left to ask with: the word counts as unknown, and the review says so
        if let budget = LookupBudget.current, !budget.take(1) { return false }
        let start = DispatchTime.now().uptimeNanoseconds
        enterSpellChecker()
        var asked = 1
        var result = check(word, language: "en_US")
        if !result {
            asked = 2
            result = check(word, language: "en_GB")
        }
        leaveSpellChecker()
        questions += asked
        nanoseconds += DispatchTime.now().uptimeNanoseconds - start
        if known.count > 4000 { known.removeAll() }
        known[word] = result
        return result
    }

    /// In the American and in the British dictionary: an everyday word is in both, whatever else
    /// one of them has picked up. (Not for "color" or "grey", which only one of them has.)
    func inBothDictionaries(_ word: String) -> Bool {
        guard inDictionary(word) else { return false }
        lock.lock()
        defer { lock.unlock() }
        if let cached = inBoth[word] { return cached }
        if let budget = LookupBudget.current, !budget.take(1) { return true }
        enterSpellChecker()
        let result = check(word, language: "en_US") && check(word, language: "en_GB")
        leaveSpellChecker()
        questions += 2
        if inBoth.count > 1000 { inBoth.removeAll() }
        inBoth[word] = result
        return result
    }

    /// A word that is right as it stands: in the dictionary, or one of the technical words the
    /// typo fixer leaves alone.
    func isKnown(_ word: String) -> Bool {
        FastTypoCorrector.developerLexicon.contains(word.lowercased()) || inDictionary(word)
    }

    /// The spell checker's own suggestions for a word it does not know: single plain words only.
    func suggestions(for word: String) -> [String] {
        lock.lock()
        defer { lock.unlock() }
        if let cached = suggested[word] { return cached }
        let start = DispatchTime.now().uptimeNanoseconds
        let range = NSRange(location: 0, length: (word as NSString).length)
        enterSpellChecker()
        let guesses = lists.map { $0[word] ?? [] } ?? NSSpellChecker.shared.guesses(
            forWordRange: range, in: word, language: "en_US", inSpellDocumentWithTag: documentTag
        ) ?? []
        leaveSpellChecker()
        let result = guesses
            .map { $0.lowercased() }
            .filter { guess in guess.allSatisfy { $0.isLetter || $0 == "'" } }
        suggestionLists += 1
        nanoseconds += DispatchTime.now().uptimeNanoseconds - start
        if suggested.count > 1000 { suggested.removeAll() }
        suggested[word] = result
        return result
    }

    /// True when the spell checker would correct the word by itself, as it does while one types:
    /// it takes the word for a slip, not for a word it merely does not know.
    func hasACorrection(for word: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if let cached = corrected[word] { return cached }
        let range = NSRange(location: 0, length: (word as NSString).length)
        enterSpellChecker()
        let correction = NSSpellChecker.shared.correction(
            forWordRange: range, in: word, language: "en_US", inSpellDocumentWithTag: documentTag
        )
        leaveSpellChecker()
        suggestionLists += 1
        if corrected.count > 1000 { corrected.removeAll() }
        corrected[word] = correction != nil
        return correction != nil
    }

    /// Forgets what was remembered, so that a measurement starts from nothing.
    func forgetEverything() {
        lock.lock()
        known.removeAll()
        suggested.removeAll()
        corrected.removeAll()
        questions = 0
        suggestionLists = 0
        nanoseconds = 0
        lock.unlock()
        meterLock.lock()
        mostInsideAtOnce = 0
        meterLock.unlock()
    }

    private func check(_ word: String, language: String) -> Bool {
        if accepted.contains(word) { return true }
        if lists?[word.lowercased()] != nil { return false }
        let range = NSSpellChecker.shared.checkSpelling(
            of: word, startingAt: 0, language: language, wrap: false,
            inSpellDocumentWithTag: documentTag, wordCount: nil
        )
        return range.location == NSNotFound
    }
}
