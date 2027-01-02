import Foundation

/// The check of a reply, with how sure the model was of each word it wrote (`ReplyConfidence`).
///
/// The model's own confidence decides, and
/// the rules only hold the shield in front of what no model may touch:
///
///   SHIELD       A code, a number, an address, a word of the personal dictionary (`isProtected`), a name, a
///                command and the unit of an amount stay as typed, however sure the model was, and no word
///                that was right becomes its opposite, another number or another day (`shield`, in
///                GrammarGuardShield.swift). No word comes in that is in no dictionary, no digit changes, and
///                no line break or control character comes or goes.
///   CONFIDENCE   Every other change belongs to one class (`ChangeClass`), and is kept when the model was
///                as sure of it as the class asks for (`Thresholds`): little for a word that is in no
///                dictionary and so is wrong for certain, much for a word that turns the sentence round.
///   NEARNESS     A word put for another one has a reach as well (`Reach`, in GrammarGuardReach.swift), and the
///                further it is from what was typed the more is asked. Where the model's word for one that is in
///                no dictionary is far off and the spell checker knows a near one, that one is offered.
///   TOGETHER     Changes that lean on each other are kept together or not at all, and each has to
///                reach its own limit: "fi xthe" -> "fix the", "thanks" -> "thank you". See `tieTogether`.
///                Only a misspelt word, and a repair beyond doubt, may stand without the rest: `standsByItself`.
///   STYLE        A capital at the start of a sentence and a mark at the very end
///                come along with a repair and are not offered by themselves. No other mark is touched.
///                A space that is missing behind one is put in (GrammarGuardMissingSpace.swift).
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
        /// "now" -> "not", "he" -> "she", "nto" -> "not": one of the two says who, how many, which way or no. (Not "yuo" ->
        /// "you": what was typed says nothing that could be turned round.)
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

    /// How sure the model has to be of a change, for each class, and for some of them by how far the new word is from
    /// the typed one. They belong to the model file (`MeasuredModel.thresholds`).
    public struct Thresholds: Equatable, Sendable {
        /// No model is ever as sure as this.
        public static let never = Double.infinity

        /// The limits of one class.
        public struct Limits: Equatable, Sendable {
            /// For every reach that has none of its own.
            public var usual: Double
            public var byReach: [Reach: Double]

            public init(_ usual: Double, _ byReach: [Reach: Double] = [:]) {
                self.usual = usual
                self.byReach = byReach
            }
        }

        public var table: [ChangeClass: Limits]
        /// For a text that is one word no dictionary has: the model has to be at least as sure as this (GrammarGuardShortText.swift).
        public var alone: Double
        /// For a line of up to four words: the limits that are other ones there. A reach that is not named here has the one of `table`.
        public var short: [ChangeClass: Limits]

        init(table: [ChangeClass: Limits], alone: Double = never, short: [ChangeClass: Limits] = [:]) {
            self.table = table
            self.alone = alone
            self.short = short
        }

        /// The usual limit of a class. Setting it sets it for every reach. A class that is not in the table is never let
        /// through.
        public subscript(_ changeClass: ChangeClass) -> Double {
            get { table[changeClass]?.usual ?? Self.never }
            set { table[changeClass] = Limits(newValue) }
        }

        /// `reach` nil: no word was put for another.
        public subscript(_ changeClass: ChangeClass, _ reach: Reach?) -> Double {
            reach.flatMap { table[changeClass]?.byReach[$0] } ?? self[changeClass]
        }

        /// For `MeasuredModel.compactReader`. Fitted to what the trained model (Qwen3 0.6B) made of 6,435 lines people typed, which it had never seen: so that at most 1.5 % of the
        /// right lines are changed, and then as many wrong lines as possible fully repaired. The lines were split in two halves eleven times,
        /// and each limit is the middle one of the eleven that one half gave. On the other halves, which the limits were not made from, 55 % of
        /// the wrong lines were fully repaired and 1.4 % of the right ones changed. With this table, and 1,811 lines that had no part in it, it
        /// was 589 of 981 and 4 of 830. About a quarter of such changes are mistakes the right text had missed. With one limit for a class, and
        /// lower ones, 59 % of the wrong lines among the 6,435 were repaired and 5.3 % of the right ones changed.
        ///
        /// `never`: no confidence the model had made such a change worth its risk. The file of version 1.3.8 keeps these limits: it is the
        /// same model in a smaller file, with fewer words in its table, and was not trained further.
        public static let compactReader = Thresholds(table: [
            // (two slips and more are set higher than the fit says, by hand: one medicine must not become another, "torsemide" "furosemide")
            // (the nearest spelling is the spell checker's word: how sure the model was of its own does not matter)
            .unknownToKnown: Limits(0.35, [.shortWord: 0.7, .edgeSlip: 0.95, .twoSlips: 0.98, .threeSlips: 0.98, .further: never, .listed: 0.75, .nearest: 0]),
            .otherWord: Limits(0.85, [.twoSlips: 0.99, .threeSlips: 0.99, .further: 0.99]),
            .meaningTurner: Limits(0.9, [.twoSlips: 0.99, .threeSlips: 0.99, .further: 0.99]),
            .wordForm: Limits(0.9),
            .wordAdded: Limits(0.95),
            .wordRemoved: Limits(0.95),
            .joined: Limits(0.8),
            .split: Limits(0.85),
            .apostrophe: Limits(0.5),
            .capital: Limits(0.95),
            .punctuation: Limits(never),
        ], alone: 0.45, short: [.meaningTurner: Limits(0.9, [.mixedUp: 0.6])])

        /// For `MeasuredModel.compactReader3`: the limits above with twice the doubt, 0.8 for 0.9 and 0.98 for 0.99. Those of a half and less are the same ones,
        /// and so is the one for a short word. With the limits above it put as many lines right as the model before it (179 of 438 and 177, which neither was
        /// trained on) and changed 5 of 2,470 right ones where that changed 19: it is surer of what is right, and may be believed sooner. One number turned the
        /// whole table, so there was little to fit to chance.
        ///
        /// `alone` and `short` were fitted by themselves, to single words and lines as in a chat.
        // WITH ANOTHER FILE: its limits, and the sentence in README.md about what they were fitted to.
        public static let compactReader3 = Thresholds(table: [
            .unknownToKnown: Limits(0.35, [.shortWord: 0.7, .edgeSlip: 0.9, .twoSlips: 0.96, .threeSlips: 0.96, .further: never, .listed: 0.5, .nearest: 0]),
            .otherWord: Limits(0.7, [.twoSlips: 0.98, .threeSlips: 0.98, .further: 0.98]),
            .meaningTurner: Limits(0.8, [.twoSlips: 0.98, .threeSlips: 0.98, .further: 0.98]),
            .wordForm: Limits(0.8),
            .wordAdded: Limits(0.9),
            .wordRemoved: Limits(0.9),
            .joined: Limits(0.6),
            .split: Limits(0.7),
            .apostrophe: Limits(0.5),
            .capital: Limits(0.9),
            .punctuation: Limits(never),
        ], alone: 0.75, short: [.meaningTurner: Limits(0.94, [.mixedUp: 0.6])])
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
        /// For a word put for another one.
        var reach: Reach?
        let confidence: Double
        /// The reason when it is kept.
        let reason: Reason
        /// The reason when the shield refuses it, whatever the confidence.
        var refused: Reason?
        /// Nothing leans on a mark or a hyphen that comes or goes, or on a contraction written out or drawn together:
        /// what stands beside it is right either way. And the spell checker's word is no part of what the model had in mind.
        var leans: Bool { changeClass != .punctuation && refused != .differentWord && reach != .nearest }
    }

    /// - Parameter withSpaces: whether a space that is missing behind a mark may be put in (GrammarGuardMissingSpace.swift).
    static func reviewWithinBudget(
        original typed: String, proposed: String, personalDictionary: Set<String>, confidence: ReplyConfidence?, thresholds: Thresholds, withSpaces: Bool = true
    ) -> Review {
        let nothing = Review(text: typed, changes: [])
        let b = tokenize(proposed), words = tokenize(typed)
        let spaces = withSpaces ? confidence.flatMap { withTheMissingSpaces(typed, words, b, personalDictionary: personalDictionary, $0) } : nil
        let original = spaces?.text ?? typed, a = spaces == nil ? words : tokenize(original)
        guard let confidence, confidence.text == proposed, !a.isEmpty, a.count <= mostWordsOfAText, b.count <= mostWordsOfAProposal
        else { return nothing }
        var context = Context(a: a, b: b, protectedWords: Set(personalDictionary.map { $0.lowercased() }))
        context.commands = commands(in: a)
        let hasAWordThatIsRight = a.contains { isAWordToProofread($0, protectedWords: context.protectedWords) }
        let isOneWord = isOneUnknownWord(a, protectedWords: context.protectedWords), thresholds = thresholds.forAText(ofWords: a.count)
        guard hasAWordThatIsRight || isOneWord || hasWordsToRead(a, protectedWords: context.protectedWords) else { return nothing }

        let steps = withBrokenWordsSeen(align(a, b), context)
        for step in steps {
            switch step {
            case .same(let i, let j), .change(let i, let j): context.partner[i] = j
            default: break
            }
        }
        context.suggestionListsLeft = suggestionListsForOneReview(words: a.count)
        measureReaches(steps, &context, confidence, thresholds)
        let moves = movedWords(steps, context)
        var items = whatIsWished(steps, moves, context, confidence)
        decide(&items, moves, context, thresholds, asAWhole: !hasAWordThatIsRight, isOneWord: isOneWord)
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

        var review = putTogether(items.map(\.piece), original: original, isRepaired: spaces != nil)
        if let spaces {
            guard let changes = spaces.changes(of: items.map(\.piece), typed: words) else {
                return reviewWithinBudget(
                    original: typed, proposed: proposed, personalDictionary: personalDictionary, confidence: confidence, thresholds: thresholds, withSpaces: false
                )
            }
            review = Review(text: review.text, changes: changes)
        }
        // The shield once more, on the whole: whatever happened above, these stay
        guard keepsDigitsAndLines(of: typed, in: review.text) else {
            return Review(text: typed, changes: review.changes.map { $0.dropped($0.kept ? .protected : $0.reason) })
        }
        return review
    }

    /// False when the text has nothing a proofreader could repair: it is nothing but codes, numbers and names, or it is longer than the
    /// check goes through. Such a text is not sent to the model at all. One without a single right word is.
    static func hasSomethingToRead(_ text: String, personalDictionary: Set<String>) -> Bool {
        let tokens = tokenize(text), protectedWords = Set(personalDictionary.map { $0.lowercased() })
        guard tokens.count <= mostWordsOfAText else { return false }
        return LookupBudget.$current.withValue(LookupBudget(questions: dictionaryQuestionsForOneReview(words: tokens.count))) {
            tokens.contains { isAWordToProofread($0, protectedWords: protectedWords) } || hasWordsToRead(tokens, protectedWords: protectedWords)
                || isOneUnknownWord(tokens, protectedWords: protectedWords)
        }
    }

    /// "tahnk yuo", "wehn wil lyou cmoe": not one word of it is right, and it may be repaired all the same. (One such word by
    /// itself is as likely a name, "buildbox": `isOneUnknownWord`.)
    static func hasWordsToRead(_ tokens: [Token], protectedWords: Set<String>) -> Bool {
        tokens.lazy.filter { $0.core.count >= 2 && !isProtected($0, protectedWords: protectedWords) }.prefix(2).count == 2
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
            // "i fI had" -> "if I had": the word I found its twin, and what is left of it seems to come and go. "Ib ooked" ->
            // "I booked": the two seem to become one, behind a word that comes in
            var two: (i: Int, j: Int, steps: Int)?
            switch (steps[k], k + 1 < steps.count ? steps[k + 1] : nil, k + 2 < steps.count ? steps[k + 2] : nil) {
            case (.add(let j, _), .join(let i, _), _), (.join(let i, let j), .add, _), (.split(let i, let j), .remove, _), (.remove(let i), .split(_, let j), _):
                two = (i, j, 2)
            case (.add(let j, _), .same(let i, _), .remove), (.add(let j, _), .change(let i, _), .remove), (.add(let j, _), .remove(let i), .change),
                 (.remove(let i), .same(_, let j), .add), (.remove(let i), .change(_, let j), .add):
                two = (i, j, 3)
            default: break
            }
            if let two, isTheSpaceMoved(behind: two.i, two.j, context) {
                seen += [.change(two.i, two.j), .change(two.i + 1, two.j + 1)]
                k += two.steps
                continue
            }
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
        // ("is there an updtae ?" -> "update?": a mark is no half of a word)
        guard !a[i].core.isEmpty, !a[i + 1].core.isEmpty else { return false }
        // ("all. ready" -> "already" as well: `joined` refuses it for the mark, and the two halves stay together)
        return isNearlyTheSame(a[i].lower + a[i + 1].lower, context.b[j].lower)
            || a[i].trail.isEmpty && a[i + 1].lead.isEmpty && isMadeAContraction(i, j, context)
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

    static func without(_ marks: String, in word: String) -> String { word.filter { !marks.contains($0) } }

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
                    wish: leftOut(i, first: firstLeftOut ?? i, next: next, movedTo: moves[i], context, confidence)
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
        let from = context.a[i], to = context.b[j], isAContraction = contractionMeant(by: from) == to.lower
        let changeClass = isAContraction ? .apostrophe : changeClass(i, j, context)
        // "bu tI" -> "but I": the writer's own letters with the space in its place. And in "d Iid" -> "I did" and "buI t" ->
        // "but I" the capital belongs to the word I
        let isOnlyMoved = isTheSpaceMoved(i, j, context), isOfTheWordI = hasTheCapitalOfTheWordI(i, j, context)
        // "gemrany" -> "germany": the dictionary knows it with a capital only. (The spell checker's own word comes with its capital.)
        let isANameWithItsCapital = !isAContraction && changeClass == .unknownToKnown && context.reaches[i] != .nearest
            && !isAWord(to.core, for: from.core, context) && GrammarGuardData.placesAndPeoples.contains(to.lower)
        let word = isOnlyMoved ? straightened(to.core) : isANameWithItsCapital ? capitalisingFirstLetter(to.lower) : written(to.core, for: isOfTheWordI ? "" : capitalsToKeep(at: i, for: to.core, context))
        let reasons: [ChangeClass: Reason] = [.unknownToKnown: .spelling, .wordForm: .wordForm, .apostrophe: .apostrophe]
        // (a sign that is no word at all, "&" or an emoji, is named as it stands)
        var wish = Wish(
            from: from.core.isEmpty ? from.text : from.core, to: to.core.isEmpty ? to.text : word, word: word, changeClass: changeClass,
            reach: context.reaches[i], confidence: confidence.ofWords(j...j), reason: reasons[changeClass] ?? .sure
        )
        if isAContraction {
            // It looks like a code, and is one only where a machine is spoken to
            wish.refused = context.commands.contains(i) ? .protected : nil
        } else if !isOnlyMoved, !isOfTheWordI, let reason = shield(i, becoming: [to.lower], context) {
            wish.refused = reason
        } else if changeClass == .punctuation {
            wish.refused = .punctuation
        } else if isAPieceOfAWord(i, of: to.lower, context) {
            wish.refused = .protected
        } else if isTheOtherWayOfWriting(from.lower, to.lower) {
            wish.refused = .differentWord
        } else if GrammarGuardData.writtenAsSpoken.contains(from.lower) || changeClass == .unknownToKnown && isDrawnOut(from.lower)
                    || [.twoSlips, .threeSlips, .further].contains(context.reaches[i]) && isANameTypedSmall(from)
        {
            // (the last: "send it to mehmet" -> "to me". One slip away it may be a slip: "my brian hurts")
            wish.refused = .protected
        } else if changeClass == .wordForm,
                  isWrongInFrontOfItsSubject(i, becoming: to.lower, context) || context.isSentenceStart(i) && Inflection.relations(from: from.lower, to: to.lower).contains(.toBase)
        {
            // (the second: "drove through the hills", "Checked the tyres" in a diary or a log. "Drive" would be right as well, and say something else)
            wish.refused = .formNotCalledFor
        } else if isANameWithItsCapital {
            // (not a person: "barbora" is no misspelt "Barbara".) It may be a name of its own, so the model has to be as sure as of a word that is
            // right, and it has to be near: "latvija" is not "Latvian"
            wish.changeClass = .otherWord
            wish.refused = [.oneSlip, .mixedUp, .listed].contains(context.reaches[i]) ? nil : .notClose
        } else if !isAWord(to.core, for: from.core, context) {
            wish.refused = .notAWord
        } else if [.otherWord, .meaningTurner].contains(changeClass), context.reaches[i] == .further, !isAWordOfItsOwn(from) {
            // "Tarnow is late" -> "Tomorrow is late", "send it to marnek" -> "to me": what may be a name is not given a far word however sure
            // the model was
            wish.refused = .notClose
        } else if !isOnlyMoved, losesAFirstLetterThatSaysSomething(from.lower, to.lower) {
            wish.refused = .notClose
        } else if from.lower == "lest", ["let", "let's", "lets"].contains(to.lower), GrammarGuardData.wordsBehindLest.contains(context.word(i + 1)) {
            // "Lest we forget", and not "lest go home"
            wish.refused = .differentWord
        }
        return wish
    }

    /// "dinner,qu estion" -> "question", "the probl em,and" -> "problem": the other piece of it hangs on a word with a mark in it, and stays there. Its
    /// letters would stand in the text twice: "dinner,qu question".
    private static func isAPieceOfAWord(_ i: Int, of whole: String, _ context: Context) -> Bool {
        let a = context.a
        func areInOneLine(_ k: Int) -> Bool { a.indices.contains(k) && a.indices.contains(k - 1) && !a[k].gap.contains(where: \.isNewline) }
        func isOfAWord(_ character: Character) -> Bool { character.isLetter || character == "'" }
        if areInOneLine(i), a[i - 1].trail.isEmpty, a[i].lead.isEmpty {
            let front = a[i - 1].lower, piece = String(front.reversed().prefix(while: isOfAWord).reversed())
            if !piece.isEmpty, piece != front, whole.hasPrefix(piece), isNearlyTheSame(piece + a[i].lower, whole) { return true }
        }
        if areInOneLine(i + 1), a[i].trail.isEmpty, a[i + 1].lead.isEmpty {
            let piece = a[i + 1].lower.prefix(while: isOfAWord)
            if !piece.isEmpty, piece != a[i + 1].lower, whole.hasSuffix(piece), isNearlyTheSame(a[i].lower + piece, whole) { return true }
        }
        return false
    }

    /// The dictionary has it with a capital only.
    private static func isANameTypedSmall(_ token: Token) -> Bool {
        token.core == token.lower && !Lexicon.shared.isKnown(token.lower) && Lexicon.shared.inDictionary(capitalisingFirstLetter(token.lower))
    }

    /// "efile", "epaper": things done or read on a computer. And "isaw" is "I saw", so without the i somebody is missing.
    private static func losesAFirstLetterThatSaysSomething(_ typed: String, _ proposed: String) -> Bool {
        typed == "i" + proposed && !proposed.hasPrefix("i") || typed == "e" + proposed && !proposed.hasPrefix("e") && proposed.count >= 4
    }

    /// "the lamp are you sure it works?": the model made "is" of it, for the lamp. Nobody writes "is you" or "are he".
    private static func isWrongInFrontOfItsSubject(_ i: Int, becoming proposed: String, _ context: Context) -> Bool {
        let next = context.a[i].trail.isEmpty && context.partner[i + 1].map({ context.b[$0].lower }) == context.word(i + 1) ? context.word(i + 1) : ""
        switch proposed {
        case "is", "was", "has", "does": return ["you", "we", "they"].contains(next)
        case "are", "have", "do": return ["he", "she", "it"].contains(next)
        default: return false
        }
    }

    /// "rumours" and "rumors", "legalising" and "legalizing": one word, and the writer's choice. Only where one of the two is the
    /// British or the American way: "advice" and "advise", "four" and "for" are in both dictionaries, and two words.
    static func isTheOtherWayOfWriting(_ typed: String, _ proposed: String) -> Bool {
        let lexicon = Lexicon.shared
        // "enrol" and "enroll", and not "bal" and "ball": a syllable stands in front of it
        let isABareL = typed + "l" == proposed && typed.hasSuffix("l") || proposed + "l" == typed && proposed.hasSuffix("l")
        if isABareL, typed.range(of: "[aeiouy][^aeiouy]+[aeiouy]ll?$", options: .regularExpression) == nil { return false }
        guard areTwoWaysOfWriting(typed, proposed), lexicon.inDictionary(typed), !GrammarGuardData.alikeAndTwoWords.contains([typed, proposed]) else { return false }
        // (both dictionaries take "travelled" and "traveled". "filled" and "filed" are two words: there the l closes the first syllable)
        let isADoubledL = typed.range(of: "[aeiou][^aeiou]+[aeiou]ll?(ed|ing|ers?)$", options: .regularExpression) != nil
            && typed.replacingOccurrences(of: "ll", with: "l") == proposed.replacingOccurrences(of: "ll", with: "l")
        return isADoubledL || GrammarGuardData.writtenBothWays.contains([typed, proposed]) || !lexicon.inBothDictionaries(typed) || !lexicon.inBothDictionaries(proposed)
    }

    static func isTheSpaceMoved(_ i: Int, _ j: Int, _ context: Context) -> Bool {
        isTheSpaceMoved(behind: i, j, context) || isTheSpaceMoved(behind: i - 1, j - 1, context)
    }

    /// "can;t", "it;s", "didn\u{B4}t": the key beside the apostrophe, or an accent in its place. The contraction that was meant.
    static func contractionMeant(by token: Token) -> String? {
        let data = GrammarGuardData.self, marks = token.lower.filter(data.typedForAnApostrophe.contains)
        guard marks.count == 1, let mark = marks.first else { return nil }
        let word = token.lower.replacingOccurrences(of: String(mark), with: "'")
        return data.writtenOut[word] != nil || data.contractionsWithoutApostrophe[without("'", in: word)] == word ? word : nil
    }

    /// "bu tI" and "but I", "o nMonday" and "on Monday": letter for letter the same, capitals included. The apostrophe may
    /// stand at the edge now: "don' tbuy" and "don't buy".
    private static func isTheSpaceMoved(behind i: Int, _ j: Int, _ context: Context) -> Bool {
        func bothInOne(_ tokens: [Token], _ k: Int) -> String? {
            guard k >= 0, k + 1 < tokens.count, isPlainWord(tokens[k].core), isPlainWord(tokens[k + 1].core) else { return nil }
            let between = straightened(tokens[k].trail + tokens[k + 1].lead)
            return between.isEmpty || between == "'" ? straightened(tokens[k].core) + between + straightened(tokens[k + 1].core) : nil
        }
        guard let typed = bothInOne(context.a, i) else { return false }
        return typed == bothInOne(context.b, j)
    }

    static func hasTheCapitalOfTheWordI(_ i: Int, _ j: Int, _ context: Context) -> Bool {
        let a = context.a, b = context.b
        guard isPlainWord(a[i].core), a[i].core.contains("I"), !b[j].lower.hasPrefix("i") else { return false }
        return [(i - 1, j - 1), (i + 1, j + 1)].contains { a.indices.contains($0) && b.indices.contains($1) && b[$1].lower == "i" && a[$0].lower != "i" }
    }

    /// "Where I can go" -> "where can I go": a helper verb may change its place, and is not put in or left out.
    private static func isASmallWord(_ word: String, isMoved: Bool) -> Bool {
        GrammarGuardData.smallGrammarWords.contains(word) || isMoved && GrammarGuardData.modals.contains(word)
    }

    /// "I can go now" -> "can I go now": a verb and its subject that change places make a question of a statement. They may
    /// where the writer asks: a question mark follows, or a question word stands just in front.
    private static func makesAQuestion(_ i: Int, _ j: Int, _ context: Context) -> Bool {
        let data = GrammarGuardData.self, a = context.a, b = context.b, word = a[i].lower
        guard data.modals.contains(word) || data.beForms.contains(word) || data.subjectPronouns.contains(word) || data.pointingWords.contains(word)
            || ["do", "does", "did", "have", "has", "had", "there"].contains(word), !a[context.sentenceEnd(of: i)].trail.contains("?")
        else { return false }
        let start = context.sentenceStart(of: i)
        return !((max(start, i - 3)..<i).contains { data.questionWords.contains(a[$0].lower) } || j > 0 && data.questionWords.contains(b[j - 1].lower))
    }

    /// "She asked to leave" -> "she was asked to leave": the one who did it becomes the one it is done to. "I am tired" says how
    /// somebody is.
    private static func turnsWhoDoesIt(_ word: String, before next: String) -> Bool {
        let data = GrammarGuardData.self
        return data.beForms.contains(word) && !data.howAPersonIs.contains(next)
            && Inflection.analyses(next).contains { $0.form == .pastOrParticiple }
    }

    /// In a command every word counts, and so it does next to a path or a flag: "mv a.txt b.txt", "kill -9 server".
    private static func standsInACommand(between one: Int, and other: Int, _ context: Context) -> Bool {
        let a = context.a
        if a.indices.contains(one), a.indices.contains(other), context.commands.contains(one), context.commands.contains(other) { return true }
        return [one, other].contains { a.indices.contains($0) && isACode(a[$0]) }
    }

    /// The same word, or a slip of it that was not wiped away: "teh the shop".
    private static func isTheSameWord(_ i: Int, as other: Int, _ context: Context) -> Bool {
        let word = context.a[i].lower, twin = context.a[other].lower
        return word == twin || word.count >= 2 && twin.count >= 2 && isPlainWord(word) && !Lexicon.shared.isKnown(word)
            && FastTypoCorrector.damerauLevenshteinDistance(word, twin) == 1
    }

    private static func leftOut(_ i: Int, first: Int, next: Int, movedTo: Int?, _ context: Context, _ confidence: ReplyConfidence) -> Wish {
        let a = context.a, b = context.b, token = a[i], isMoved = movedTo != nil
        let twiceInFront = i > 0 && isTheSameWord(i, as: i - 1, context) && a[i - 1].trail.isEmpty && context.partner[i - 1] != nil
        let twiceBehind = i + 1 < a.count && isTheSameWord(i, as: i + 1, context) && a[i + 1].lead.isEmpty && context.partner[i + 1] != nil
        // "more easy" -> "easier"
        let isInTheNextWord = ["more", "most"].contains(token.lower) && context.partner[i + 1].map {
            b[$0].lower != a[i + 1].lower && b[$0].lower.prefix(2) == a[i + 1].lower.prefix(2) && isComparative(b[$0].lower)
        } == true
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
        } else if context.isProtected(token) || context.commands.contains(i)
                    || !twiceInFront && !twiceBehind && standsInACommand(between: i - 1, and: i + 1, context)
        {
            wish.refused = .protected
        } else if twiceInFront || twiceBehind, GrammarGuardData.saidTwice.contains(token.lower) {
            // "so so good", "knock knock"
            wish.refused = .wordRemoved
        } else if !(twiceInFront || twiceBehind || isInTheNextWord || isASmallWord(token.lower, isMoved: isMoved) || removalIsCalledFor(i, context) != nil) {
            // (the last one: "more taller")
            wish.refused = isMoved ? .moved : .wordRemoved
        } else if let movedTo, makesAQuestion(i, movedTo, context) {
            // (and the same word at its new place with it)
            wish.refused = .moved
        } else if !token.lead.isEmpty || !token.trail.isEmpty {
            // The marks would go with it
            wish.refused = .punctuation
        } else if i == 0 || token.gap.contains(where: \.isNewline), i + 1 == a.count || a[i + 1].gap.contains(where: \.isNewline) {
            // It stands alone on its line. (A word at the start of a line leaves the line break to the next one.)
            wish.refused = .lineBreak
        }
        if !isMoved, i + 1 < a.count, turnsWhoDoesIt(token.lower, before: a[i + 1].lower) { wish.changeClass = .meaningTurner }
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
        } else if standsInACommand(between: before - 1, and: before, context) || splitsACompany(before: before, context) {
            wish.refused = .protected
        } else if !isASmallWord(token.lower, isMoved: isMoved) {
            wish.refused = isMoved ? .moved : .wordAdded
        } else if !token.lead.isEmpty || !token.trail.isEmpty && !closesTheText || !markStays {
            wish.refused = .punctuation
        } else if before > 0, before < a.count, a[before].gap.contains(where: \.isNewline), !hasALineBreak(around: j, context) {
            // The reply has lost the line break: on which line would the word stand?
            wish.refused = .lineBreak
        }
        // "will call him later" -> "you will call him later": who? ("am late" can only be I, and "thank" takes "you")
        let previous = j > 0 ? b[j - 1].lower : "", next = j + 1 < b.count ? b[j + 1].lower : ""
        if !isMoved, turnsWhoDoesIt(token.lower, before: next) || token.lower == "you" && previous != "thank" || token.lower == "i" && next != "am" {
            wish.changeClass = .meaningTurner
        }
        return wish
    }

    /// The reply has a line break in front of word `j`, behind it, or beside the other words it put in there.
    private static func hasALineBreak(around j: Int, _ context: Context) -> Bool {
        let b = context.b, kept = Set(context.partner.values)
        var first = j, last = j + 1
        while first > 0, !kept.contains(first - 1) { first -= 1 }
        while last < b.count, !kept.contains(last) { last += 1 }
        return b[first..<min(last + 1, b.count)].contains { $0.gap.contains(where: \.isNewline) }
    }

    private static func joined(_ i: Int, _ j: Int, _ context: Context, _ confidence: ReplyConfidence) -> Wish {
        let first = context.a[i], second = context.a[i + 1], to = context.b[j]
        let word = written(to.core, for: capitalsToKeep(at: i, for: to.core, context))
        var wish = Wish(
            from: first.text + second.gap + second.text, to: word, word: word, changeClass: .joined, confidence: confidence.ofWords(j...j), reason: .joined
        )
        if [i, i + 1].contains(where: { belongsToAName($0, becoming: [to.lower], asTyped: first.lower + second.lower, context) })
            || isACompanyInTwoWords(i, becoming: to.lower, context)
        {
            wish.refused = .protected
        } else if (!first.trail.isEmpty || !second.lead.isEmpty) && !isBrokenAtTheEndOfALine(first, second, becoming: to) {
            // "all. ready": the mark would go with it
            wish.refused = .punctuation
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

    /// "the haz- ards": a word that was broken at the end of a line where it was copied from. One of the halves at least is no word, or it may be
    /// "pre- and".
    private static func isBrokenAtTheEndOfALine(_ first: Token, _ second: Token, becoming whole: Token) -> Bool {
        first.trail == "-" && second.lead.isEmpty && first.lower + second.lower == whole.lower && !(isAWordOfItsOwn(first) && isAWordOfItsOwn(second))
    }

    private static func split(_ i: Int, _ j: Int, _ context: Context, _ confidence: ReplyConfidence) -> Wish {
        let from = context.a[i], first = context.b[j], second = context.b[j + 1]
        let contraction = writtenOut(i, j, context)
        let words = written(first.core, for: from.core) + " " + written(second.core, for: "")
        var wish = Wish(
            from: from.core, to: words, word: words, changeClass: contraction.map { changeClass(from: from, to: $0) } ?? .split,
            confidence: confidence.ofWords(j...(j + 1)), reason: contraction == nil ? .split : .writtenOut
        )
        if !isGluedToACapital(i, j, context), let reason = shield(i, becoming: [first.lower, second.lower], contraction: contraction, context) {
            wish.refused = reason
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

    /// "butI", "Ihad", "onMonday": the word I or a day that lost its space, and no identifier.
    private static func isGluedToACapital(_ i: Int, _ j: Int, _ context: Context) -> Bool {
        let data = GrammarGuardData.self, typed = straightened(context.a[i].core), first = context.b[j], second = context.b[j + 1]
        guard typed == straightened(first.core) + straightened(second.core) else { return false }
        // ("Iran" is no "I ran")
        if ["I", "I'm", "I've", "I'll", "I'd"].contains(straightened(first.core)), !Lexicon.shared.inDictionary(typed) { return true }
        return second.core == "I" || straightened(second.core).hasPrefix("I'") || data.weekdays.contains(second.lower) || data.months.contains(second.lower)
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

    // MARK: The word that comes in

    /// Plain letters, and in a dictionary: in small letters, or as a name where the model wrote it as one. A day and a
    /// month may come in small letters. One letter is a word only when it is "a" or "I".
    static func isAWord(_ core: String, for typed: String, _ context: Context) -> Bool {
        let word = straightened(core), lower = word.lowercased()
        guard isPlainWord(word) else { return false }
        if lower.count == 1 { return lower == "a" || lower == "i" }
        if context.protectedWords.contains(lower) { return true }
        // "iPhone", or a text in capitals
        if word.dropFirst().contains(where: \.isUppercase), !isInCapitals(typed) { return hasCapitalsOfItsOwn(word) }
        return Lexicon.shared.isKnown(lower) || Lexicon.shared.isKnown(word)
            || GrammarGuardData.weekdays.contains(lower) || GrammarGuardData.months.contains(lower)
    }

    /// "Saturday", "iPhone", "YouTube": the dictionary knows it only so. (It takes some of them in small letters as well, and "tHe"
    /// too.)
    private static func hasCapitalsOfItsOwn(_ word: String) -> Bool {
        let lower = word.lowercased()
        return Lexicon.shared.inDictionary(word) && (!Lexicon.shared.inDictionary(lower) || GrammarGuardData.namesWithCapitalsInside.contains(word))
    }

    static func isInCapitals(_ word: String) -> Bool {
        let letters = word.filter(\.isLetter)
        return letters.count >= 2 && letters.allSatisfy(\.isUppercase)
    }

    /// `core` with the capitals it needs whoever writes it ("Saturday", "iPhone", "I'm"), or else with those of what
    /// was typed. A capital the model gave it for its place in the sentence is another question (`dress`).
    private static func written(_ core: String, for typed: String) -> String {
        let word = straightened(core), lower = word.lowercased()
        guard word != lower else { return matchingCapitals(of: typed, in: lower) }
        if lower == "i" || lower.hasPrefix("i'") { return capitalisingFirstLetter(lower) }
        if !isInCapitals(typed), hasCapitalsOfItsOwn(word) { return word }
        return matchingCapitals(of: typed, in: lower)
    }

    // MARK: Which class

    /// By the place it stands in as well: what may be a name is no misspelt word. "Tarnow is late".
    static func changeClass(_ i: Int, _ j: Int, _ context: Context) -> ChangeClass {
        let found = changeClass(from: context.a[i], to: context.b[j].lower)
        guard found == .unknownToKnown else { return found }
        return mayBeANameAtTheStart(i, becoming: context.b[j].lower, context) ? .otherWord : found
    }

    static func changeClass(from token: Token, to proposed: String) -> ChangeClass {
        let data = GrammarGuardData.self, typed = token.lower
        if without("'", in: typed) == without("'", in: proposed) {
            // "well" and "we'll", "were" and "we're": two words, and not one without its apostrophe
            let bare = without("'", in: typed)
            return data.contractionsThatAreWords.contains(bare) && !data.apostropheLessContractions.contains(bare) ? .otherWord : .apostrophe
        }
        // "well known" and "well-known", "e-mail" and "email"
        if without("'-", in: typed) == without("'-", in: proposed) || proposed.contains("-") && !typed.contains("-") { return .punctuation }
        let isKnown = isAWordOfItsOwn(token)
        // (first, because "is" and "are", "do" and "does" say the same thing of one and of many)
        if isKnown, !Inflection.relations(from: typed, to: proposed).isEmpty { return .wordForm }
        // "yuo" is "you", and says nothing that could be turned round. A "no" and a number have to be certain all the same: "nto" may
        // be "to" as well. So has a word that may as well be another one of its kind. (The dictionary knows every letter of the
        // alphabet: the "n" of "salt n pepper" is a word of its own.)
        if !isKnown, !turnsTheMeaning(typed), !saysNo(proposed), data.valueOfANumber[proposed] == nil, !saysOneOfSeveralThings(typed, proposed) {
            return .unknownToKnown
        }
        if turnsTheMeaning(typed) || turnsTheMeaning(proposed) { return .meaningTurner }
        return isKnown ? .otherWord : .unknownToKnown
    }

    /// In a dictionary, also as a name typed small ("marta"), or a short form people type on purpose ("thx").
    static func isAWordOfItsOwn(_ token: Token) -> Bool {
        Lexicon.shared.isKnown(token.lower) || Lexicon.shared.isKnown(straightened(token.core))
            || GrammarGuardData.shortForms.contains(token.lower) || GrammarGuardData.technicalWords.contains(token.lower)
            || CompanyNames.isUnlikeAnyWord(token.lower) || Lexicon.shared.inDictionary(capitalisingFirstLetter(token.lower))
    }

    static func turnsTheMeaning(_ word: String) -> Bool {
        let data = GrammarGuardData.self
        // "she's" says who as well, and "couldnt" says no without its apostrophe
        let stem = String(word.prefix { $0 != "'" })
        return saysNo(word) || [word, stem].contains { data.meaningTurners.contains($0) || data.meaningTurnersToo.contains($0) }
    }

    /// "hse" is "he" and "she", "ofr" is "of" and "off", and "shhe" is "she" sooner than "he": a word for somebody else, or one that
    /// goes another way, is as near to what was typed as `proposed` or nearer. Both fit the same sentence, and the reader would not
    /// see that it was turned round. (Not "adn": nobody puts "add" in the place of "and". And nothing that is more than two slips away
    /// comes in for a misspelt word anyway.)
    private static func saysOneOfSeveralThings(_ typed: String, _ proposed: String) -> Bool {
        func stem(_ word: String) -> String { String(word.prefix { $0 != "'" }) }
        let data = GrammarGuardData.self, letters = stem(typed), meant = stem(proposed), ways = data.placeWords.union(["of", "to"])
        let others = data.whoItIs[meant].map { who in data.whoItIs.filter { $0.value != who }.map(\.key) } ?? (ways.contains(meant) ? ways.filter { $0 != meant } : [])
        guard !others.isEmpty else { return false }
        let far = slips(from: letters, to: meant)
        return far <= 2 && others.contains { slips(from: letters, to: $0) <= far }
    }

    // MARK: What is kept

    /// The changes that lean on each other, as numbers: the same number, the same group. Two changes lean on each
    /// other when they stand side by side with no mark and no line break between them, when a word is left out
    /// beside a changed one, whatever stands between ("some, thing" -> "something"), and when one word was taken from
    /// one place to another ("what it is" -> "what is it"). `asOne`: those that are one change in two places, a letter or a word
    /// that only moved. Of them none is right without the other, whatever `standsByItself` says. `pairs`: the first of each two words
    /// between which a letter moved.
    private static func tieTogether(_ items: [Item], _ moves: [Int: Int], _ context: Context) -> (groups: [Int], asOne: Set<Int>, pairs: [Int]) {
        var group = Array(items.indices), asOne: Set<Int> = [], pairs: [Int] = []
        func tie(_ x: Int, _ y: Int) {
            let old = group[y], new = group[x]
            for k in group.indices where group[k] == old { group[k] = new }
        }
        func leans(_ k: Int) -> Bool { items[k].wish?.leans == true }
        func isLeftOut(_ k: Int) -> Bool { items[k].words.isEmpty && items[k].wish?.reason != .doubledWord }
        for k in items.indices.dropLast() where leans(k) && leans(k + 1) {
            let isTheSpaceMoved = items[k].tokens.count == 1 && items[k].words.count == 1
                && isTheSpaceMoved(behind: items[k].tokens.lowerBound, items[k].words.lowerBound, context)
            if isTheSpaceMoved {
                asOne.formUnion([k, k + 1])
                pairs.append(k)
            }
            if isLeftOut(k) != isLeftOut(k + 1) || isTheSpaceMoved || !somethingStandsBetween(items[k], items[k + 1], context) { tie(k, k + 1) }
        }

        // "ih it time" -> "it is time": every word moved up by one
        for k in items.indices.dropLast(2) where items[k + 1].wish == nil && leans(k) && leans(k + 2) {
            let isAddedBehind = items[k].words.isEmpty && items[k + 2].tokens.isEmpty, isAddedInFront = items[k].tokens.isEmpty && items[k + 2].words.isEmpty
            if isAddedBehind || isAddedInFront, items[k + 1].tokens.allSatisfy({ context.a[$0].lead.isEmpty && context.a[$0].trail.isEmpty }) {
                tie(k, k + 2)
                asOne.formUnion([k, k + 2])
            }
        }
        for (i, j) in moves {
            guard let gone = items.firstIndex(where: { $0.tokens == i..<(i + 1) }), let come = items.firstIndex(where: { $0.words == j..<(j + 1) }) else { continue }
            tie(gone, come)
            asOne.formUnion([gone, come])
        }
        return (group, asOne, pairs)
    }

    /// The model had more in mind than is offered, and this much of it is right without the rest: "traning on" -> "training in",
    /// where nobody was sure of the "in". A word in no dictionary is wrong whatever stands beside it. One that is a word has to be
    /// beyond doubt, and nothing may come or go beside it: "thanks" -> "thank" is right only with its "you".
    ///
    /// In 7,371 lines people typed, 30 misspelt words were held back by an unsure neighbour and one that was no mistake ("lov", in
    /// Malay), and of the others 17 repairs and 3 mistakes.
    private static func standsByItself(_ wish: Wish, among wishes: [Wish], _ thresholds: Thresholds) -> Bool {
        guard wish.refused == nil, wish.confidence >= thresholds[wish.changeClass, wish.reach], wish.reach != .further, wish.reach != .nearest else { return false }
        let typed = wish.from.lowercased(), word = wish.word.lowercased()
        // "sisterbuy" -> "sister", "yall" -> "all": the letters that go were half of it
        if typed.count > word.count, typed.hasPrefix(word) || typed.hasSuffix(word) { return false }
        // "inthe" -> "in the", seen as an "in" that comes and a "the" in the place of "inthe"
        let isAPartOfIt = wishes.contains { other in
            let whole = other.from.isEmpty ? typed : word, part = (other.from.isEmpty ? other.to : other.to.isEmpty ? other.from : "").lowercased()
            return !part.isEmpty && (other.from.isEmpty || part.count > 1) && (whole.hasPrefix(part) || whole.hasSuffix(part))
        }
        if isAPartOfIt { return false }
        // Beside another word nobody knows it may be a phrase of another language: "frikandel speciaal"
        let isBesideAnUnknownWord = wishes.contains { $0.from != wish.from && !$0.from.isEmpty && $0.changeClass == .unknownToKnown && ($0.refused != nil || $0.confidence < thresholds[.unknownToKnown, $0.reach]) }
        switch wish.changeClass {
        case .unknownToKnown: return !isBesideAnUnknownWord || wish.confidence >= beyondDoubt
        case .wordForm, .otherWord, .apostrophe: return wish.confidence >= beyondDoubt && wishes.allSatisfy { $0.reach != nil }
        default: return false
        }
    }
    private static let beyondDoubt = 0.98

    private static func somethingStandsBetween(_ one: Item, _ other: Item, _ context: Context) -> Bool {
        let a = context.a, border = other.tokens.lowerBound
        if !one.tokens.isEmpty, !a[border - 1].trail.isEmpty { return true }
        if !other.tokens.isEmpty, !a[border].lead.isEmpty { return true }
        return !one.tokens.isEmpty && !other.tokens.isEmpty && a[border].gap.contains(where: \.isNewline)
    }

    /// `asAWhole`: no word of the text was right, and nothing tells which language it is. Then every change leans on every
    /// other, no word may be left that nobody can read, and the model has to be as sure as of a word that is right.
    /// `isOneWord`: it is a single one. Only another word may take its place, and how sure the model has to be is `Thresholds.alone`.
    private static func decide(_ items: inout [Item], _ moves: [Int: Int], _ context: Context, _ thresholds: Thresholds, asAWhole: Bool, isOneWord: Bool) {
        let (groups, asOne, pairs) = asAWhole ? (items.map { _ in 0 }, Set(items.indices), []) : tieTogether(items, moves, context)
        let isLeftUnread = asAWhole && items.contains { item in
            item.wish == nil && item.tokens.contains {
                // ("gg", "lol": everybody can read those)
                context.a[$0].core.count >= 2 && !context.isProtected(context.a[$0]) && !isAWordOfItsOwn(context.a[$0]) && !WordLists.shared.isInUse(context.a[$0].lower)
            }
        }
        func limit(_ wish: Wish) -> Double {
            if isOneWord { return limitForOneWord(wish.changeClass, wish.reach, thresholds) }
            return max(thresholds[wish.changeClass, wish.reach], asAWhole ? thresholds[.otherWord] : 0)
        }
        /// Whether these are kept: all of them, or none. Each needs the confidence its own kind asks for.
        func areKept(_ places: [Int]) -> Bool {
            !isLeftUnread && places.compactMap { items[$0].wish }.allSatisfy { $0.refused == nil && $0.confidence >= limit($0) }
        }
        for (number, places) in Dictionary(grouping: items.indices.filter { items[$0].wish != nil }, by: { groups[$0] }) {
            var parts: [[Int]] = []
            if !areKept(places) {
                let wishes = places.compactMap { items[$0].wish }
                parts = places.filter { !asOne.contains($0) && standsByItself(items[$0].wish!, among: wishes, thresholds) }.map { [$0] }
                // "no tfair": the letters are the writer's own, and need nobody beside them
                for k in pairs where places.contains(k) && !parts.contains(where: { $0.contains(k) }) && areKept([k, k + 1]) { parts.append([k, k + 1]) }
            }
            parts.append(places.filter { place in !parts.contains { $0.contains(place) } })
            for part in parts {
                let wishes = part.compactMap { items[$0].wish }, isKept = areKept(part)
                for (place, wish) in zip(part, wishes) {
                    let reason: Reason
                    if isKept {
                        reason = wish.reason
                    } else {
                        // (which one of them it was that the others go down with)
                        let isNever = limit(wish) == Thresholds.never
                        reason = wish.refused ?? (isNever ? .notClose : wish.confidence < limit(wish) ? .notSure : .partOfARefusedChange)
                    }
                    items[place].isKept = isKept
                    items[place].piece.changes = [Change(
                        from: wish.from, to: wish.to, kept: isKept, reason: reason, changeClass: wish.changeClass, reach: wish.reach, confidence: wish.confidence,
                        place: items[place].tokens.lowerBound, group: part.count > 1 ? number : nil
                    )]
                }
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

        // The marks: where a comma goes is the writer's choice. An apostrophe the new word brings along may stand at the edge
        // of the typed one: "today' sbuild" -> "today's build"
        let closesTheText = item.words.upperBound == context.b.count
        var lead = typed.lead, trail = context.a[last].trail
        if straightened(word).filter({ $0 == "'" }).count > item.tokens.reduce(0, { $0 + straightened(context.a[$1].core).filter { $0 == "'" }.count }) {
            if straightened(trail).hasPrefix("'"), !straightened(closing.trail).hasPrefix("'") {
                trail.removeFirst()
            } else if straightened(lead).hasSuffix("'"), !straightened(to.lead).hasSuffix("'") {
                lead.removeLast()
            }
        }
        if lead != to.lead || trail != closing.trail && !closesTheText {
            note(lead + first + trail, to.lead + first + closing.trail, .punctuation,
                 confidence.ofMarks(behind: item.words.upperBound - 1), context.isProtected(typed) ? .protected : .punctuation, kept: false)
        }

        // A typographic apostrophe the user typed stays one
        if item.tokens.contains(where: { context.a[$0].text.contains("\u{2019}") }) { word = word.replacingOccurrences(of: "'", with: "\u{2019}") }
        guard item.isKept || item.piece.isRepair || word != typed.core else { return }
        item.piece.repaired = lead + word + trail
    }

    /// `judgeCapitals`, for the place the word has in the text that is offered.
    private static func capital(
        from word: String, to wanted: String, at i: Int, addedInFrontOf added: Set<Int>, _ context: Context
    ) -> CapitalVerdict {
        let data = GrammarGuardData.self
        // "THe" -> "The" and "the"
        if isShiftHeldTooLong(context.a[i]), word == context.a[i].core {
            return [word.lowercased(), capitalisingFirstLetter(word.lowercased())].contains(wanted) ? .capital : .refused
        }
        guard !context.isProtected(context.a[i]) || isShiftHeldTooLong(context.a[i]) || contractionMeant(by: context.a[i]) != nil else { return .refused }
        let start = context.sentenceStart(of: i)
        let opens = (start..<i).allSatisfy(context.gone.contains) && !(start...i).contains(where: added.contains)
        // (a name keeps its own: "Mark is late" -> "So Mark is late")
        let isSomebody = data.givenNamesThatAreWords.contains(word.lowercased()) && standsLikeAName(i, context)
        if start == i, !opens, !isSomebody, wanted == wanted.lowercased(), word == capitalisingFirstLetter(wanted), Lexicon.shared.isKnown(wanted) {
            return .sentenceCapital
        }

        let verdict = judgeCapitals(from: word, to: wanted, atSentenceStart: opens)
        if verdict == .capital { return isAVariable(i, context) ? .refused : .capital }
        // A command is not written with a capital because it opens a line
        if verdict == .sentenceCapital, context.commands.contains(i) { return .refused }
        guard verdict == .refused, word == word.lowercased() else { return verdict }
        // "iphone" -> "iPhone": the dictionary knows it only so
        if hasCapitalsOfItsOwn(wanted) { return .capital }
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

    /// The mark behind the very last word (`addedEndMark`). It is read
    /// from the text as it is offered: "waht are you doing" is a question once "what" stands there.
    private static func closeTheText(_ items: inout [Item], of original: String, _ context: Context, _ confidence: ReplyConfidence) {
        guard let wanted = context.b.last?.trail, let k = items.lastIndex(where: { !$0.piece.repaired.isEmpty }),
              !items[k].isRefused, items[k].words.upperBound == context.b.count
        else { return }
        let offered = tokenize(putTogether(items.map(\.piece), original: original).text)
        guard let last = offered.last, last.trail != wanted else { return }
        let now = Context(a: offered, b: context.b, protectedWords: context.protectedWords)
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
