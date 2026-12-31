import Foundation

/// The check for a model that says how sure it was of each word it wrote (`MeasuredModel.reader`,
/// `ReplyConfidence`).
///
/// The rules of GrammarGuard.swift refuse whatever they cannot prove, and lose many a right repair
/// that way: "byicle" is too far from "bicycle" for them. Here the model's own confidence decides, and
/// the rules only hold the shield in front of what no model may touch:
///
///   SHIELD       A code, a number, an address, a word of the personal dictionary (`isProtected`) and a
///                name stay as typed, however sure the model was. A name is a word typed with a capital
///                inside a sentence that is no word in small letters; it may be given a capital, and
///                nothing else. No word comes in that is in no dictionary, no digit changes, and no line
///                break or control character comes or goes.
///   CONFIDENCE   Every other change belongs to one class (`ChangeClass`), and is kept when the model was
///                as sure of it as the class asks for (`Thresholds`): little for a word that is in no
///                dictionary and so is wrong for certain, much for a word that turns the sentence round.
///   TOGETHER     Changes that lean on each other are kept together or not at all, by the lowest
///                confidence among them: "fi xthe" -> "fix the", "thanks" -> "thank you". See `tieTogether`.
///   STYLE        As for every other model, a capital at the start of a sentence and a mark at the very end
///                come along with a repair and are not offered by themselves. No other mark is touched.
///
/// What was typed is lined up with the reply by the same `align` as everywhere. The lists of words are
/// in GrammarGuardData.
extension GrammarGuard {
    // MARK: Classes and thresholds

    /// What kind of change it is. `changeClass(from:to:)` tells which, for a word put for another.
    public enum ChangeClass: String, CaseIterable, Sendable {
        /// "byicle" -> "bicycle": what was typed is in no dictionary.
        case unknownToKnown
        /// "she go" -> "she goes": another form of the same word (`Inflection.relations`).
        case wordForm
        /// "writ" -> "write": a word of its own becomes another one.
        case otherWord
        /// "now" -> "not", "he" -> "she", "nto" -> "not": one of the two says who, how many, which way or no.
        case meaningTurner
        /// "want go" -> "want to go".
        case wordAdded
        /// "at at" -> "at", "discuss about it" -> "discuss it".
        case wordRemoved
        /// "air port" -> "airport".
        case joined
        /// "inthe" -> "in the".
        case split
        /// "dont" -> "don't", "its" -> "it's", and written out: "dont" -> "do not".
        case apostrophe
        /// "i" -> "I", "monday" -> "Monday", "london" -> "London".
        case capital
        /// A comma, a hyphen: the writer's choice.
        case punctuation
    }

    /// How sure the model has to be of a change, for each class. The one table to turn.
    public struct Thresholds: Equatable, Sendable {
        /// No model is ever as sure as this.
        public static let never = Double.infinity

        public var table: [ChangeClass: Double]

        /// A class that is not in the table is never let through.
        public subscript(_ changeClass: ChangeClass) -> Double {
            get { table[changeClass] ?? Self.never }
            set { table[changeClass] = newValue }
        }

        /// First values, set by hand. They have not been measured yet.
        public static let standard = Thresholds(table: [
            .unknownToKnown: 0.35,
            .wordForm: 0.6,
            .otherWord: 0.6,
            .meaningTurner: 0.85,
            .wordAdded: 0.7,
            .wordRemoved: 0.7,
            .joined: 0.5,
            .split: 0.5,
            .apostrophe: 0.5,
            .capital: 0.5,
            .punctuation: never,
        ])
    }

    // MARK: The review

    /// One step of the line-up: the piece of the offered text it stands for, and what the model wants to
    /// change there.
    private struct Item {
        var piece: Piece
        /// The tokens of the original it is about. Empty for an added word, at the token it stands in front of.
        let tokens: Range<Int>
        /// The tokens of the proposal that stand there.
        let words: Range<Int>
        var wish: Wish?
        var isKept = false
        /// The word stands there as typed because the model's was refused: with its capitals and marks.
        var isRefused: Bool { wish != nil && !isKept }
    }

    /// A word the model wants to replace, add, leave out, join or split.
    private struct Wish {
        /// What was typed and what the model wrote, for the list of changes.
        let from: String
        let to: String
        /// What stands there when the change is kept, without the marks around it.
        var word: String
        var changeClass: ChangeClass
        let confidence: Double
        /// The reason when it is kept.
        let reason: Reason
        /// The reason when the shield refuses it, whatever the confidence.
        var refused: Reason?
        /// Nothing leans on a mark or a hyphen that comes or goes, or on a contraction written out or drawn together:
        /// what stands beside it is right either way.
        var leans: Bool { changeClass != .punctuation && refused != .differentWord }
    }

    /// `confidence` nil, or one of another text: nothing is offered.
    static func reviewByConfidence(
        original: String, proposed: String, personalDictionary: Set<String>, confidence: ReplyConfidence?, thresholds: Thresholds
    ) -> Review {
        let nothing = Review(text: original, changes: [])
        let a = tokenize(original), b = tokenize(proposed)
        guard let confidence, confidence.text == proposed, !a.isEmpty, a.count <= mostWordsOfAText, b.count <= mostWordsOfAProposal
        else { return nothing }
        var context = Context(
            a: a, b: b, protectedWords: Set(personalDictionary.map { $0.lowercased() }), latitude: .byConfidence, typoFixes: [:]
        )
        guard a.contains(where: { isAWordToProofread($0, protectedWords: context.protectedWords) }) else { return nothing }

        let steps = withBrokenWordsSeen(align(a, b), context)
        for step in steps {
            switch step {
            case .same(let i, let j), .change(let i, let j): context.partner[i] = j
            default: break
            }
        }
        let moves = movedWords(steps, context)
        var items = whatIsWished(steps, moves, context, confidence)
        decide(&items, moves, context, thresholds)
        for item in items where item.isKept {
            guard let wish = item.wish, let last = item.tokens.last else { continue }
            context.gone.formUnion(wish.word.isEmpty ? item.tokens : item.tokens.dropLast())
            if let word = wish.word.split(separator: " ").last { context.repaired[last] = straightened(String(word)).lowercased() }
        }
        let addedInFrontOf = Set(items.filter { $0.isKept && $0.tokens.isEmpty }.map(\.tokens.lowerBound))
        for k in items.indices {
            dress(&items[k], addedInFrontOf: addedInFrontOf, context, confidence, thresholds)
        }
        keepLineBreaks(&items, context)
        closeTheText(&items, of: original, context, confidence)

        let review = putTogether(items.map(\.piece), original: original)
        // The shield once more, on the whole: whatever happened above, these stay
        guard keepsDigitsAndLines(of: original, in: review.text) else {
            return Review(text: original, changes: review.changes.map { $0.dropped($0.kept ? .protected : $0.reason) })
        }
        return review
    }

    static func keepsDigitsAndLines(of original: String, in text: String) -> Bool {
        func kept(_ text: String) -> [Character] { text.filter { $0.isNumber || $0.isNewline } }
        return kept(original.trimmingCharacters(in: .whitespacesAndNewlines)) == kept(text.trimmingCharacters(in: .whitespacesAndNewlines))
            && !LocalGrammarLLM.introducesControlCharacters(text, comparedTo: original)
    }

    // MARK: What the model wants

    /// The line-up sees two words as one, or one as two, only when their letters are the same. "tog ehter" ->
    /// "together", "don t" -> "don't" and "whats" -> "what is" come as a word replaced and a word added or left
    /// out. They are one change.
    private static func withBrokenWordsSeen(_ steps: [Step], _ context: Context) -> [Step] {
        var seen: [Step] = [], k = 0
        while k < steps.count {
            var both: Step?
            if k + 1 < steps.count {
                switch (steps[k], steps[k + 1]) {
                case (.change(let i, let j), .remove(let next)) where next == i + 1 && isBrokenInTwo(i, j, context),
                     (.remove(let i), .change(let next, let j)) where next == i + 1 && isBrokenInTwo(i, j, context):
                    both = .join(i, j)
                case (.change(let i, let j), .add(let next, _)) where next == j + 1 && (isRunTogether(i, j, context) || writtenOut(i, j, context) != nil),
                     (.add(let j, _), .change(let i, let next)) where next == j + 1 && (isRunTogether(i, j, context) || writtenOut(i, j, context) != nil):
                    both = .split(i, j)
                default: break
                }
            }
            seen.append(both ?? steps[k])
            k += both == nil ? 1 : 2
        }
        return seen
    }

    private static func isBrokenInTwo(_ i: Int, _ j: Int, _ context: Context) -> Bool {
        let a = context.a
        return a[i].trail.isEmpty && a[i + 1].lead.isEmpty
            && (isNearlyTheSame(a[i].lower + a[i + 1].lower, context.b[j].lower) || isMadeAContraction(i, j, context))
    }

    /// "it is" -> "it's": both are right, and which of them stands there is for the writer to say.
    private static func isMadeAContraction(_ i: Int, _ j: Int, _ context: Context) -> Bool {
        GrammarGuardData.writtenOut[context.b[j].lower]?.contains([context.a[i].lower, context.a[i + 1].lower]) == true
    }

    private static func isRunTogether(_ i: Int, _ j: Int, _ context: Context) -> Bool {
        let b = context.b
        return b[j].trail.isEmpty && b[j + 1].lead.isEmpty && isNearlyTheSame(context.a[i].lower, b[j].lower + b[j + 1].lower)
    }

    /// The same letters, or one slip apart in a word long enough to tell.
    private static func isNearlyTheSame(_ one: String, _ other: String) -> Bool {
        let x = without("'", in: one), y = without("'", in: other)
        guard !x.isEmpty, !y.isEmpty else { return false }
        return x == y || min(x.count, y.count) >= 6 && FastTypoCorrector.damerauLevenshteinDistance(x, y) == 1
    }

    private static func without(_ marks: String, in word: String) -> String { word.filter { !marks.contains($0) } }

    /// The words that were only taken to another place in their sentence: for the token of the original the token of
    /// the proposal.
    private static func movedWords(_ steps: [Step], _ context: Context) -> [Int: Int] {
        var added: [(word: Int, before: Int)] = steps.compactMap { if case .add(let j, let before) = $0 { return (j, before) } else { return nil } }
        var moves: [Int: Int] = [:]
        for case .remove(let i) in steps where !context.a[i].core.isEmpty {
            let sentence = context.sentenceStart(of: i)...(context.sentenceEnd(of: i) + 1)
            guard let k = added.firstIndex(where: { context.b[$0.word].lower == context.a[i].lower && sentence.contains($0.before) }) else { continue }
            moves[i] = added.remove(at: k).word
        }
        return moves
    }

    private static func whatIsWished(_ steps: [Step], _ moves: [Int: Int], _ context: Context, _ confidence: ReplyConfidence) -> [Item] {
        let a = context.a, b = context.b
        var items: [Item] = []
        // The next token of the proposal, and the first of the words left out just now
        var next = 0, firstLeftOut: Int?
        for step in steps {
            if case .remove(let i) = step { firstLeftOut = firstLeftOut ?? i } else { firstLeftOut = nil }
            switch step {
            case .same(let i, let j), .change(let i, let j):
                next = j + 1
                items.append(Item(
                    piece: Piece(gap: a[i].gap, original: a[i].text, repaired: a[i].text, index: i), tokens: i..<(i + 1), words: j..<(j + 1),
                    wish: a[i].lower == b[j].lower ? nil : replaced(i, j, context, confidence)
                ))
            case .remove(let i):
                items.append(Item(
                    piece: Piece(gap: a[i].gap, original: a[i].text, repaired: a[i].text, index: i), tokens: i..<(i + 1), words: next..<next,
                    wish: leftOut(i, first: firstLeftOut ?? i, next: next, isMoved: moves[i] != nil, context, confidence)
                ))
            case .add(let j, let before):
                next = j + 1
                items.append(Item(
                    piece: Piece(gap: " ", original: "", repaired: "", addedBefore: before), tokens: before..<before, words: j..<(j + 1),
                    wish: added(j, before: before, isMoved: moves.values.contains(j), context, confidence)
                ))
            case .join(let i, let j):
                next = j + 1
                let typed = a[i].text + a[i + 1].gap + a[i + 1].text
                items.append(Item(
                    piece: Piece(gap: a[i].gap, original: typed, repaired: typed, index: i), tokens: i..<(i + 2), words: j..<(j + 1),
                    wish: joined(i, j, context, confidence)
                ))
            case .split(let i, let j):
                next = j + 2
                items.append(Item(
                    piece: Piece(gap: a[i].gap, original: a[i].text, repaired: a[i].text, index: i), tokens: i..<(i + 1), words: j..<(j + 2),
                    wish: split(i, j, context, confidence)
                ))
            }
        }
        return items
    }

    private static func replaced(_ i: Int, _ j: Int, _ context: Context, _ confidence: ReplyConfidence) -> Wish {
        let from = context.a[i], to = context.b[j]
        let changeClass = changeClass(from: from, to: to.lower)
        let word = written(to.core, for: from.core)
        let reasons: [ChangeClass: Reason] = [.unknownToKnown: .spelling, .wordForm: .wordForm, .apostrophe: .apostrophe]
        // (a sign that is no word at all, "&" or an emoji, is named as it stands)
        var wish = Wish(
            from: from.core.isEmpty ? from.text : from.core, to: to.core.isEmpty ? to.text : word, word: word, changeClass: changeClass,
            confidence: confidence.ofWords(j...j), reason: reasons[changeClass] ?? .sure
        )
        if isShielded(i, becoming: to.lower, context) {
            wish.refused = .protected
        } else if changeClass == .punctuation {
            wish.refused = .punctuation
        } else if !isAWord(to.core, for: from.core, context) {
            wish.refused = .notAWord
        }
        return wish
    }

    /// "Where I can go" -> "where can I go": a helper verb may change its place, and is not put in or left out.
    private static func isASmallWord(_ word: String, isMoved: Bool) -> Bool {
        GrammarGuardData.smallGrammarWords.contains(word) || isMoved && GrammarGuardData.modals.contains(word)
    }

    private static func leftOut(_ i: Int, first: Int, next: Int, isMoved: Bool, _ context: Context, _ confidence: ReplyConfidence) -> Wish {
        let a = context.a, b = context.b, token = a[i]
        let twiceInFront = i > 0 && a[i - 1].lower == token.lower && a[i - 1].trail.isEmpty && context.partner[i - 1] != nil
        let twiceBehind = i + 1 < a.count && a[i + 1].lower == token.lower && a[i + 1].lead.isEmpty && context.partner[i + 1] != nil
        // Where the reply shows that something was left out. "to the the shop" -> "to the shop": not at the "the" that
        // stands there either way, but at "shop", where a second "the" could have stood
        var shown = next
        while first + shown - next < a.count, shown < b.count, a[first + shown - next].lower == b[shown].lower { shown += 1 }
        let inFront = first + shown - next - 1
        var wish = Wish(
            from: token.text, to: "", word: "", changeClass: token.core.isEmpty ? .punctuation : .wordRemoved,
            confidence: confidence.ofWhatFollows(word: shown - 1, behindItsMarks: inFront >= 0 && !a[inFront].trail.isEmpty),
            reason: twiceInFront || twiceBehind ? .doubledWord : .smallWord
        )
        if token.core.isEmpty {
            wish.refused = .punctuation
        } else if context.isProtected(token) {
            wish.refused = .protected
        } else if !(twiceInFront || twiceBehind || isASmallWord(token.lower, isMoved: isMoved) || removalIsCalledFor(i, context) != nil) {
            // (the last one: "more taller")
            wish.refused = isMoved ? .moved : .wordRemoved
        } else if !token.lead.isEmpty || !token.trail.isEmpty {
            // The marks would go with it
            wish.refused = .punctuation
        } else if i == 0 || token.gap.contains(where: \.isNewline), i + 1 == a.count || a[i + 1].gap.contains(where: \.isNewline) {
            // It stands alone on its line. (A word at the start of a line leaves the line break to the next one.)
            wish.refused = .lineBreak
        }
        return wish
    }

    private static func added(_ j: Int, before: Int, isMoved: Bool, _ context: Context, _ confidence: ReplyConfidence) -> Wish {
        let a = context.a, b = context.b, token = b[j]
        // Its capital only where it opens a sentence, or where it always has one
        let opens = before < a.count && context.isSentenceStart(before) && token.core.first?.isUppercase == true
        let word = opens ? capitalisingFirstLetter(token.lower) : written(token.core, for: "")
        var wish = Wish(
            from: "", to: token.core.isEmpty ? token.text : word, word: word, changeClass: token.core.isEmpty ? .punctuation : .wordAdded,
            confidence: token.core.isEmpty ? confidence.ofMarks(behind: j) : confidence.ofWords(j...j), reason: .smallWord
        )
        // A mark behind the word in front stays where it is: "after lunch, went home" -> "after lunch, I went home", and
        // not "what are you looking?" -> "what are you looking at?", where the mark would have to move
        let markStays = before == 0 || a[before - 1].trail.isEmpty || context.partner[before - 1].map { b[$0].trail == a[before - 1].trail } ?? false
        let closesTheText = j == b.count - 1 && before == a.count
        if token.core.isEmpty {
            wish.refused = .punctuation
        } else if !isASmallWord(token.lower, isMoved: isMoved) {
            wish.refused = isMoved ? .moved : .wordAdded
        } else if !token.lead.isEmpty || !token.trail.isEmpty && !closesTheText || !markStays {
            wish.refused = .punctuation
        } else if before > 0, before < a.count, a[before].gap.contains(where: \.isNewline), !token.gap.contains(where: \.isNewline),
                  !(j + 1 < b.count && b[j + 1].gap.contains(where: \.isNewline))
        {
            // The reply has lost the line break: on which line would the word stand?
            wish.refused = .lineBreak
        }
        return wish
    }

    private static func joined(_ i: Int, _ j: Int, _ context: Context, _ confidence: ReplyConfidence) -> Wish {
        let first = context.a[i], second = context.a[i + 1], to = context.b[j]
        let word = written(to.core, for: first.core)
        var wish = Wish(
            from: first.text + second.gap + second.text, to: word, word: word, changeClass: .joined, confidence: confidence.ofWords(j...j), reason: .joined
        )
        if isShielded(i, becoming: to.lower, context) || isShielded(i + 1, becoming: to.lower, context) {
            wish.refused = .protected
        } else if isMadeAContraction(i, j, context) {
            wish.changeClass = .apostrophe
            wish.refused = .differentWord
        } else if to.lower.contains("-"), !(first.lower + second.lower).contains("-") {
            // "well known" -> "well-known"
            wish.changeClass = .punctuation
            wish.refused = .punctuation
        } else if !isAWord(to.core, for: first.core, context) {
            wish.refused = .notAWord
        } else if second.gap.contains(where: \.isNewline) {
            wish.refused = .lineBreak
        }
        return wish
    }

    private static func split(_ i: Int, _ j: Int, _ context: Context, _ confidence: ReplyConfidence) -> Wish {
        let from = context.a[i], first = context.b[j], second = context.b[j + 1]
        let contraction = writtenOut(i, j, context)
        let words = written(first.core, for: from.core) + " " + written(second.core, for: "")
        var wish = Wish(
            from: from.core, to: words, word: words, changeClass: contraction.map { changeClass(from: from, to: $0) } ?? .split,
            confidence: confidence.ofWords(j...(j + 1)), reason: contraction == nil ? .split : .writtenOut
        )
        if isShielded(i, becoming: contraction ?? first.lower + second.lower, context) {
            wish.refused = .protected
        } else if from.lower == contraction {
            // A contraction that was right is not written out for the writer
            wish.changeClass = .apostrophe
            wish.refused = .differentWord
        } else if contraction == nil, from.lower.contains("-") {
            wish.changeClass = .punctuation
            wish.refused = .punctuation
        } else if !isAWord(first.core, for: from.core, context) || !isAWord(second.core, for: "", context) {
            wish.refused = .notAWord
        }
        return wish
    }

    /// "dont" -> "do not", "your" -> "you are", "she don't" -> "she does not": the contraction that was meant,
    /// when words `j` and `j` + 1 of the proposal are one written out and token `i` is that one or a slip of it.
    /// "was" -> "is not" is none: there a "not" came in.
    private static func writtenOut(_ i: Int, _ j: Int, _ context: Context) -> String? {
        let data = GrammarGuardData.self
        let typed = context.a[i].lower, first = context.b[j], second = context.b[j + 1]
        guard first.trail.isEmpty, second.lead.isEmpty, !typed.isEmpty,
              let contraction = data.writtenOut.first(where: { $0.value.contains([first.lower, second.lower]) })?.key,
              without("'", in: typed) == without("'", in: contraction)
                || data.confusablePartners[typed]?.contains(contraction) == true
                || typed.contains("'") && !Inflection.relations(from: typed, to: contraction).isEmpty
                || !isAWordOfItsOwn(context.a[i]) && typed.count >= 5 && FastTypoCorrector.damerauLevenshteinDistance(without("'", in: typed), without("'", in: contraction)) == 1
        else { return nil }
        return contraction
    }

    // MARK: The shield

    /// What stands there stays: a code, a number, a word of the personal dictionary, or a name. ("and Im late" is
    /// the word I without its apostrophe, and nobody's name.)
    private static func isShielded(_ i: Int, becoming proposed: String, _ context: Context) -> Bool {
        let token = context.a[i]
        if context.isProtected(token) { return true }
        return token.core.first?.isUppercase == true && !context.isSentenceStart(i) && !Lexicon.shared.inDictionary(token.lower)
            && GrammarGuardData.contractionsWithoutApostrophe[token.lower] != proposed
    }

    /// Plain letters, and in a dictionary: in small letters, or as a name where the model wrote it as one. A day and a
    /// month may come in small letters. One letter is a word only when it is "a" or "I".
    private static func isAWord(_ core: String, for typed: String, _ context: Context) -> Bool {
        let word = straightened(core), lower = word.lowercased()
        guard isPlainWord(word) else { return false }
        if lower.count == 1 { return lower == "a" || lower == "i" }
        if context.protectedWords.contains(lower) { return true }
        // "iPhone", or a text in capitals
        if word.dropFirst().contains(where: \.isUppercase), !isInCapitals(typed) {
            return !Lexicon.shared.inDictionary(lower) && Lexicon.shared.inDictionary(word)
        }
        return Lexicon.shared.isKnown(lower) || Lexicon.shared.isKnown(word)
            || GrammarGuardData.weekdays.contains(lower) || GrammarGuardData.months.contains(lower)
    }

    private static func isInCapitals(_ word: String) -> Bool {
        let letters = word.filter(\.isLetter)
        return letters.count >= 2 && letters.allSatisfy(\.isUppercase)
    }

    /// `core` with the capitals it needs whoever writes it ("Saturday", "iPhone", "I'm"), or else with those of what
    /// was typed. A capital the model gave it for its place in the sentence is another question (`dress`).
    private static func written(_ core: String, for typed: String) -> String {
        let word = straightened(core), lower = word.lowercased()
        guard word != lower else { return matchingCapitals(of: typed, in: lower) }
        if lower == "i" || lower.hasPrefix("i'") { return capitalisingFirstLetter(lower) }
        if !isInCapitals(typed), !Lexicon.shared.inDictionary(lower), Lexicon.shared.inDictionary(word) { return word }
        return matchingCapitals(of: typed, in: lower)
    }

    // MARK: Which class

    static func changeClass(from token: Token, to proposed: String) -> ChangeClass {
        let typed = token.lower
        if without("'", in: typed) == without("'", in: proposed) { return .apostrophe }
        // "well known" and "well-known", "e-mail" and "email"
        if without("'-", in: typed) == without("'-", in: proposed) || proposed.contains("-") && !typed.contains("-") { return .punctuation }
        let isKnown = isAWordOfItsOwn(token)
        // (first, because "is" and "are", "do" and "does" say the same thing of one and of many)
        if isKnown, !Inflection.relations(from: typed, to: proposed).isEmpty { return .wordForm }
        if turnsTheMeaning(typed) || turnsTheMeaning(proposed) { return .meaningTurner }
        return isKnown ? .otherWord : .unknownToKnown
    }

    /// In a dictionary, also as a name typed small ("marta"), or a short form people type on purpose ("thx").
    private static func isAWordOfItsOwn(_ token: Token) -> Bool {
        Lexicon.shared.isKnown(token.lower) || Lexicon.shared.isKnown(straightened(token.core))
            || GrammarGuardData.shortForms.contains(token.lower) || GrammarGuardData.technicalWords.contains(token.lower)
            || Lexicon.shared.inDictionary(capitalisingFirstLetter(token.lower))
    }

    static func turnsTheMeaning(_ word: String) -> Bool {
        let data = GrammarGuardData.self
        // "she's" says who as well
        let stem = String(word.prefix { $0 != "'" })
        return word.hasSuffix("n't") || [word, stem].contains { data.meaningTurners.contains($0) || data.meaningTurnersToo.contains($0) }
    }

    // MARK: What is kept

    /// The changes that lean on each other, as numbers: the same number, the same group. Two changes lean on each
    /// other when they stand side by side with no mark and no line break between them, and when one word was
    /// taken from one place to another ("what it is" -> "what is it").
    private static func tieTogether(_ items: [Item], _ moves: [Int: Int], _ context: Context) -> [Int] {
        var group = Array(items.indices)
        func tie(_ x: Int, _ y: Int) {
            let old = group[y], new = group[x]
            for k in group.indices where group[k] == old { group[k] = new }
        }
        func leans(_ k: Int) -> Bool { items[k].wish?.leans == true }
        for k in items.indices.dropLast() where leans(k) && leans(k + 1) && !somethingStandsBetween(items[k], items[k + 1], context) { tie(k, k + 1) }

        for (i, j) in moves {
            guard let gone = items.firstIndex(where: { $0.tokens == i..<(i + 1) }), let come = items.firstIndex(where: { $0.words == j..<(j + 1) }) else { continue }
            tie(gone, come)
        }
        return group
    }

    private static func somethingStandsBetween(_ one: Item, _ other: Item, _ context: Context) -> Bool {
        let a = context.a, border = other.tokens.lowerBound
        if !one.tokens.isEmpty, !a[border - 1].trail.isEmpty { return true }
        if !other.tokens.isEmpty, !a[border].lead.isEmpty { return true }
        return !one.tokens.isEmpty && !other.tokens.isEmpty && a[border].gap.contains(where: \.isNewline)
    }

    private static func decide(_ items: inout [Item], _ moves: [Int: Int], _ context: Context, _ thresholds: Thresholds) {
        let groups = tieTogether(items, moves, context)
        for (number, places) in Dictionary(grouping: items.indices.filter { items[$0].wish != nil }, by: { groups[$0] }) {
            let wishes = places.compactMap { items[$0].wish }
            let lowest = wishes.map(\.confidence).min() ?? 0
            let asked = wishes.map { thresholds[$0.changeClass] }.max() ?? Thresholds.never
            let isKept = wishes.allSatisfy { $0.refused == nil } && lowest >= asked
            for (place, wish) in zip(places, wishes) {
                let reason: Reason
                if isKept {
                    reason = wish.reason
                } else {
                    // (which one of them it was that the others go down with)
                    let isAtFault = wishes.allSatisfy { $0.refused == nil } ? wish.confidence < asked : wish.confidence < thresholds[wish.changeClass]
                    reason = wish.refused ?? (isAtFault ? .notSure : .partOfARefusedChange)
                }
                items[place].isKept = isKept
                items[place].piece.changes = [Change(
                    from: wish.from, to: wish.to, kept: isKept, reason: reason, changeClass: wish.changeClass, confidence: wish.confidence,
                    place: items[place].tokens.lowerBound, group: places.count > 1 ? number : nil
                )]
            }
        }
    }

    // MARK: Capitals and marks

    /// Writes the kept word into the piece, with its capitals. The marks around it stay as typed, the closing mark of
    /// the whole text is `closeTheText`.
    private static func dress(
        _ item: inout Item, addedInFrontOf added: Set<Int>, _ context: Context, _ confidence: ReplyConfidence, _ thresholds: Thresholds
    ) {
        // A refused word keeps its capitals and marks as typed
        guard !item.isRefused, !item.words.isEmpty else {
            if item.isKept {
                item.piece.repaired = ""
                item.piece.isRepair = true
            }
            return
        }
        if item.isKept { item.piece.isRepair = true }
        guard let i = item.tokens.first, let last = item.tokens.last else {
            item.piece.repaired = item.wish?.word ?? ""
            return
        }
        let typed = context.a[i], to = context.b[item.words.lowerBound], closing = context.b[item.words.upperBound - 1]
        var word = item.wish?.word ?? typed.core
        func note(_ from: String, _ to: String, _ changeClass: ChangeClass, _ sure: Double, _ reason: Reason, kept: Bool) {
            item.piece.changes.append(Change(from: from, to: to, kept: kept, reason: reason, changeClass: changeClass, confidence: sure, place: i))
        }

        // The capitals of the first word
        let first = String(word.prefix { $0 != " " }), wanted = straightened(to.core)
        if straightened(first) != wanted, straightened(first).lowercased() == wanted.lowercased() {
            let sure = confidence.ofWords(item.words.lowerBound...item.words.lowerBound)
            switch capital(from: straightened(first), to: wanted, at: i, addedInFrontOf: added, context) {
            case .capital where sure >= thresholds[.capital]:
                note(first, wanted, .capital, sure, .capital, kept: true)
                word = wanted + word.dropFirst(first.count)
                item.piece.isRepair = true
            case .capital:
                note(first, wanted, .capital, sure, .notSure, kept: false)
            case .sentenceCapital where wanted == wanted.lowercased():
                // "Is raining" -> "It is raining": another word opens the sentence now
                note(first, wanted, .capital, sure, .sentenceCapital, kept: true)
                word = wanted + word.dropFirst(first.count)
            case .sentenceCapital:
                note(first, wanted, .capital, sure, .sentenceCapital, kept: true)
                item.piece.capitalise = true
            case .refused:
                note(first, wanted, .capital, sure, context.isProtected(typed) ? .protected : .capitals, kept: false)
            }
        }

        // The marks: where a comma goes is the writer's choice
        let closesTheText = item.words.upperBound == context.b.count
        if typed.lead != to.lead || context.a[last].trail != closing.trail && !closesTheText {
            note(typed.lead + first + context.a[last].trail, to.lead + first + closing.trail, .punctuation,
                 confidence.ofMarks(behind: item.words.upperBound - 1), context.isProtected(typed) ? .protected : .punctuation, kept: false)
        }

        // A typographic apostrophe the user typed stays one
        if item.tokens.contains(where: { context.a[$0].core.contains("\u{2019}") }) { word = word.replacingOccurrences(of: "'", with: "\u{2019}") }
        guard item.isKept || item.piece.isRepair || word != typed.core else { return }
        item.piece.repaired = typed.lead + word + context.a[last].trail
    }

    /// `judgeCapitals`, for the place the word has in the text that is offered.
    private static func capital(
        from word: String, to wanted: String, at i: Int, addedInFrontOf added: Set<Int>, _ context: Context
    ) -> CapitalVerdict {
        let data = GrammarGuardData.self
        guard !context.isProtected(context.a[i]) else { return .refused }
        let start = context.sentenceStart(of: i)
        let opens = (start..<i).allSatisfy(context.gone.contains) && !(start...i).contains(where: added.contains)
        if start == i, !opens, wanted == wanted.lowercased(), word == capitalisingFirstLetter(wanted), Lexicon.shared.isKnown(wanted) { return .sentenceCapital }

        let verdict = judgeCapitals(from: word, to: wanted, atSentenceStart: opens)
        if verdict == .capital { return isAVariable(i, context) ? .refused : .capital }
        guard verdict == .refused, word == word.lowercased() else { return verdict }
        // "iphone" -> "iPhone": the dictionary knows it only so
        if !Lexicon.shared.inDictionary(word), Lexicon.shared.inDictionary(wanted) { return .capital }
        // "i met mark in may": names, days, months and languages that are a word in small letters as well
        let isAName = data.givenNamesThatAreWords.contains(word) || data.months.contains(word) || data.capitalisedWordsThatAreNotNames.contains(word)
        return isAName && wanted == capitalisingFirstLetter(word) ? .capital : .refused
    }

    /// A word that was put in at the start of a line stands behind the line break, and not at the end of the
    /// line before. One that was taken out there leaves the line break to the word behind it.
    private static func keepLineBreaks(_ items: inout [Item], _ context: Context) {
        for k in items.indices where items[k].isKept {
            guard let next = items[(k + 1)...].firstIndex(where: { !$0.tokens.isEmpty }) else { continue }
            if items[k].tokens.isEmpty {
                guard context.b[items[k].words.lowerBound].gap.contains(where: \.isNewline), items[next].piece.gap.contains(where: \.isNewline) else { continue }
                items[k].piece.gap = items[next].piece.gap
                items[next].piece.gap = " "
            } else if items[k].words.isEmpty, items[k].piece.gap.contains(where: \.isNewline) {
                items[next].piece.gap = items[k].piece.gap
            }
        }
    }

    /// The mark behind the very last word, by the same rule as for every other model (`addedEndMark`). It is read
    /// from the text as it is offered: "waht are you doing" is a question once "what" stands there.
    private static func closeTheText(_ items: inout [Item], of original: String, _ context: Context, _ confidence: ReplyConfidence) {
        guard let wanted = context.b.last?.trail, let k = items.lastIndex(where: { !$0.piece.repaired.isEmpty }),
              !items[k].isRefused, items[k].words.upperBound == context.b.count
        else { return }
        let offered = tokenize(putTogether(items.map(\.piece), original: original).text)
        guard let last = offered.last, last.trail != wanted else { return }
        let now = Context(a: offered, b: context.b, protectedWords: context.protectedWords, latitude: .byConfidence, typoFixes: [:])
        let sure = confidence.ofMarks(behind: context.b.count - 1), place = items[k].tokens.lowerBound
        if !now.isProtected(last), let mark = addedEndMark(after: offered.count - 1, typed: last, proposalLast: context.b.count - 1, now)?.mark {
            items[k].piece.endMark = mark
            items[k].piece.changes.append(Change(
                from: last.text, to: last.text + mark, kept: true, reason: .endMark, changeClass: .punctuation, confidence: sure, place: place
            ))
        } else {
            items[k].piece.changes.append(Change(
                from: last.text, to: last.lead + last.core + wanted, kept: false,
                reason: now.isProtected(last) ? .protected : .punctuation, changeClass: .punctuation, confidence: sure, place: place
            ))
        }
    }
}
