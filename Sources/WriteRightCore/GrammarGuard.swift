import AppKit
import Foundation

/// The check that stands between the grammar model and the user.
///
/// The model proposes a corrected text. GrammarGuard lines that proposal up with what the user typed,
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
/// The rules, with the model's own confidence in the middle of them, are in GrammarGuardConfidence.swift. Every list of words they use is data
/// in GrammarGuardData. This file holds what they are made of: words, the line-up of two texts, the dictionary, the forms of words.
public enum GrammarGuard {
    // MARK: What a review returns

    /// Why a change was kept or dropped.
    public enum Reason: String, Sendable {
        // Kept
        case apostrophe = "an apostrophe"
        case writtenOut = "a contraction without its apostrophe, written out"
        case wordForm = "another form of the same word"
        case spelling = "a close spelling of a word the dictionary does not know"
        case capital = "a capital letter the word needs"
        case joined = "two words that are one"
        case split = "one word that is two"
        case missingSpace = "a space that was missing behind a mark"
        case doubledWord = "a word that stood twice"
        case smallWord = "a small grammar word the grammar calls for"
        case sentenceCapital = "a capital at the start of a sentence"
        case endMark = "a mark at the end of the text"
        case sure = "another word, and the model was sure of it"
        // Dropped
        case protected = "a code, number or name that must stay as typed"
        case notAWord = "not a dictionary word"
        case notClose = "too far from the word that was typed"
        case differentWord = "a correctly spelt word replaced by a different one"
        case formNotCalledFor = "nothing next to the word calls for this form"
        case wordAdded = "a word added"
        case wordRemoved = "a word removed"
        case punctuation = "punctuation changed"
        case capitals = "capitals changed"
        case styleOnly = "only capitals and marks, no repair"
        case moved = "a word moved to another place"
        case partOfARefusedChange = "only right together with a change that was refused"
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

        /// The same change, of another word of the text.
        func at(_ place: Int?) -> Change {
            Change(from: from, to: to, kept: kept, reason: reason, changeClass: changeClass, reach: reach, confidence: confidence, place: place, group: group)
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

    /// The spell checker's list for a misspelt word goes from the likely to the far-fetched. This many at the front of it are likely.
    static let firstSuggestionsAModelMayChooseFrom = 4

    // MARK: Entry points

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

    /// What may be offered for `proposed`, and what was decided about every change in it.
    /// - Parameters:
    ///   - dictionaryQuestions: another number of questions than usual: for testing the limit.
    ///   - confidence: how sure the model was. Nil, or that of another text: nothing is offered.
    static func review(
        original: String,
        proposed: String,
        personalDictionary: Set<String> = AppSettings.defaultPersonalDictionary,
        dictionaryQuestions: Int? = nil,
        confidence: ReplyConfidence?,
        thresholds: Thresholds = MeasuredModel.newest.thresholds
    ) -> Review {
        guard original != proposed else { return Review(text: original, changes: []) }
        let questions = dictionaryQuestions ?? dictionaryQuestionsForOneReview(words: original.split(whereSeparator: \.isWhitespace).count)
        let budget = LookupBudget(questions: questions)
        let review = LookupBudget.$current.withValue(budget) {
            reviewWithinBudget(original: original, proposed: proposed, personalDictionary: personalDictionary, confidence: confidence, thresholds: thresholds)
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

    /// The text the pieces make, and every change with what was decided about it.
    /// - Parameter isRepaired: something else was put right in it already (`SpacesPutIn`).
    static func putTogether(_ pieces: [Piece], original: String, isRepaired: Bool = false) -> Review {
        // Capitals at the start of a sentence and a mark at the end are style. They come along with
        // a repair, and are not offered by themselves.
        let hasRepair = isRepaired || pieces.contains { $0.isRepair }
        var changes: [Change] = []
        for piece in pieces {
            for change in piece.changes {
                if change.kept && !hasRepair && (change.reason == .sentenceCapital || change.reason == .endMark) {
                    changes.append(change.dropped(.styleOnly))
                } else {
                    changes.append(change)
                }
            }
        }
        return Review(text: hasRepair ? text(of: pieces) : original, changes: changes)
    }

    /// The pieces one behind the other, with their style.
    static func text(of pieces: some Sequence<Piece>) -> String {
        var text = ""
        for part in pieces.map({ $0.render(withStyle: true) }) where !part.isEmpty {
            if text.isEmpty {
                text = part.trimmingCharacters(in: .whitespacesAndNewlines)
            } else if part.first?.isWhitespace == true {
                text += part
            } else {
                text += " " + part
            }
        }
        return text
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

    static let codeCharacters = Set("@#/\\_=<>|`$%^*{}[]+~&")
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

    // MARK: - Judging one step

    struct Context {
        let a: [Token]
        /// (`measureReaches` changes it.)
        var b: [Token]
        let protectedWords: Set<String>
        var suggestionListsLeft = 12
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

        /// The tokens of the original that are meant for a machine (`commands(in:)`).
        var commands: Set<Int> = []

        /// How far the word is that comes in for a token of the original (`measureReaches`).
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

        func render(withStyle: Bool) -> String {
            var text = repaired
            if withStyle {
                if capitalise { text = GrammarGuard.capitalisingFirstLetter(text) }
                text += endMark
            }
            return text.isEmpty ? "" : gap + text
        }
    }

    // MARK: A word replaced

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

    // MARK: Contractions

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

    // MARK: Forms of a word

    /// "I am used to working", and not "the barn is used to store hay": only somebody gets used to a thing.
    /// "They" may be the keys.
    static func isSomebody(_ be: String, in front: String) -> Bool {
        let data = GrammarGuardData.self
        return ["i'm", "you're", "we're", "he's", "she's"].contains(be) || data.subjectPronouns.contains(front) && front != "they"
            || data.peopleOfAFamily.contains(front) || ["kids", "children", "people", "everyone", "everybody", "parents"].contains(front)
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

    // MARK: Words joined, split, removed, added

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
            if data.wordsDoubledByMistake.contains(word) { return .doubledWord }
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
