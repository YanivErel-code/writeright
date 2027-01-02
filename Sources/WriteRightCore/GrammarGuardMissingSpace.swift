import Foundation

/// Two words with a mark between them and no space behind it: "apples,pears", "is it closed?I think so", "pick one:red or blue".
///
/// To the shield (`isProtected`) this is one thing with a mark inside, as an address, a file name or a piece of code is, and those stay as they
/// were typed however sure the model is. Here it is told from them by its looks, by the two words and by the line it stands in. And nothing is
/// done unless the model put the space there too. Then the text is read as if the space had been typed, and each of the two words is judged like
/// every other: "expresion,please" -> "expression, please".
///
/// What never gets a space:
///
///   - what has a digit, a sign of code, a bracket or a capital inside: "10:30", "v2.1", "a/b", "f(x,y)", "fooBar,baz"
///   - a single letter beside the mark, and two marks in a row: "e.g.", "x,y", ":D", "so..yes"
///   - a small letter behind a full stop ("example.com", "notes.txt"), and a capital where it may be a part of a program ("io.Copy")
///   - a small word with a capital that no sentence goes on behind, as a program has it: "use errors.Is to check"
///   - two words with a colon as settings, searches and ratios have them: "label:bug", "from:Alice", "Re:Lunch", "one:many"
///   - a mark that got into one word: "nam,ing", "can;t", "you,re", "wo,an"
///   - the parts of a substance: "alpha,beta-unsaturated", and everything in a row of a table: "Press,1984,sold"
///   - everything in a line that may be a command, code, a search or a mere list: words of a sentence have to stand around it
///
/// Tried with a model made up for it that puts a space behind every mark between two letters and is always certain. In 423,648 lines people typed,
/// which nobody had looked at when the rules were written, it put in 1,500 spaces, and all of them were read: 1 is wrong, 5 more may be. In 67,000
/// lines with such a mark out of manuals, code, logs, lists of files and the texts of programs in 17 languages it put in 4, and 2 of them are wrong.
extension GrammarGuard {
    /// A text with the spaces that were missing in it, and how it goes together with the text as it was typed.
    struct SpacesPutIn {
        let text: String
        /// For each word of the text as typed the ones that stand there now: one, or several for a word that got a space.
        fileprivate let parts: [Range<Int>]
        /// How sure the model was of the spaces, for each word that got one.
        fileprivate let sure: [Int: Double]
    }

    /// How sure the model has to be of the space. It is wrong for certain that there is none, as with a missing apostrophe, so this is little.
    static let sureOfASpace = 0.5

    /// In a list longer than this nothing is done. The dictionary is asked about every word of it, and a review that asks too much offers nothing at
    /// all, for the rest of the text neither.
    static let mostMarksOfAText = 40

    /// `original`, whose words are `a`, with the spaces the model put behind marks, where that may be done. Nil where there are none.
    static func withTheMissingSpaces(
        _ original: String, _ a: [Token], _ b: [Token], personalDictionary: Set<String>, _ confidence: ReplyConfidence
    ) -> SpacesPutIn? {
        var found: [Int: [String]] = [:]
        for i in a.indices { found[i] = wordsWithAMarkBetween(a[i]) }
        guard !found.isEmpty, a.count <= mostWordsOfAText, b.count <= mostWordsOfAProposal,
              found.values.reduce(0, { $0 + $1.count - 1 }) <= mostMarksOfAText
        else { return nil }
        let context = Context(a: a, b: b, protectedWords: Set(personalDictionary.map { $0.lowercased() })), commands = commands(in: a)
        found = found.filter { i, words in
            !commands.contains(i) && !standsForASecret(i, context) && PersonalWords.word(in: a[i].core, of: context.protectedWords) == nil
                && standsInASentence(i, a) && areWordsOfTheirOwn(words, at: i, a)
        }
        guard !found.isEmpty else { return nil }

        func put(_ words: [Int: [String]]) -> (text: String, parts: [Range<Int>]) {
            var text = "", parts: [Range<Int>] = [], count = 0
            for i in a.indices {
                let here = words[i] ?? [a[i].text]
                text += a[i].gap + here.joined(separator: " ")
                parts.append(count..<(count + here.count))
                count += here.count
            }
            return (text, parts)
        }
        // Where the model has them as well, with the same mark
        let (text, parts) = put(found), tokens = tokenize(text)
        var partner: [Int: Int] = [:], sure: [Int: Double] = [:]
        for step in align(tokens, b) {
            switch step {
            case .same(let i, let j), .change(let i, let j): partner[i] = j
            default: break
            }
        }
        for i in found.keys {
            let all = parts[i].dropLast().map { k -> Double in
                guard let j = partner[k], partner[k + 1] == j + 1, b[j].trail == tokens[k].trail, b[j + 1].lead.isEmpty else { return 0 }
                return confidence.ofMarks(behind: j) * confidence.ofWords((j + 1)...(j + 1))
            }
            if let least = all.min(), least >= sureOfASpace { sure[i] = least }
        }
        guard !sure.isEmpty else { return nil }
        let result = put(found.filter { sure[$0.key] != nil })
        return SpacesPutIn(text: result.text, parts: result.parts, sure: sure)
    }

    // MARK: The word with the mark in it

    private static let marksBetweenWords: Set<Character> = [",", ".", ";", ":", "?", "!"]

    /// "apples,pears,plums" as its words, each with the mark behind it. Nil where anything but letters stands around a mark.
    private static func wordsWithAMarkBetween(_ token: Token) -> [String]? {
        func isAQuote(_ character: Character) -> Bool { "\"'\u{201C}\u{201D}\u{2018}\u{2019}".contains(character) }
        guard token.core.contains(where: marksBetweenWords.contains), !token.text.contains(where: { codeCharacters.contains($0) || "()".contains($0) }),
              // ('a,b' as it stands in code)
              !(token.lead.contains(where: isAQuote) && token.trail.contains(where: isAQuote)),
              contractionMeant(by: token) == nil
        else { return nil }
        var words = [""]
        for character in token.core {
            words[words.count - 1].append(character)
            if marksBetweenWords.contains(character) { words.append("") }
        }
        guard words.dropLast().allSatisfy({ isAWordBesideAMark($0.dropLast()) }), isAWordBesideAMark(words[words.count - 1][...]) else { return nil }
        words[0] = token.lead + words[0]
        words[words.count - 1] += token.trail
        return words
    }

    /// Two letters or more, in small ones, with a capital in front, or all in capitals; or the word I.
    private static func isAWordBesideAMark(_ word: Substring) -> Bool {
        let word = String(word), letters = word.filter(\.isLetter)
        guard isPlainWord(word), letters.count > 1 else { return word.lowercased() == "i" }
        return !letters.dropFirst().contains(where: \.isUppercase) || isInCapitals(word)
    }

    /// Whether each mark of word `i`, which is made of `words`, stands between two words.
    private static func areWordsOfTheirOwn(_ words: [String], at i: Int, _ a: [Token]) -> Bool {
        func isBeforeALineBreak(_ k: Int) -> Bool { k + 1 == a.count || a[k + 1].gap.contains(where: \.isNewline) }
        func endsASentence(_ token: Token) -> Bool { token.trail.contains { ".?!".contains($0) } }
        let parts = words.flatMap(tokenize)
        // How many words the sentence has up to the mark
        var count = 0, k = i - 1
        while k >= 0, !isBeforeALineBreak(k), !endsASentence(a[k]) {
            count += a[k].core.isEmpty ? 0 : 1
            k -= 1
        }
        for (k, one) in parts.dropLast().enumerated() {
            count += 1
            let behind = k + 2 < parts.count ? parts[k + 2] : parts[k + 1].trail.isEmpty && !isBeforeALineBreak(i) ? a[i + 1] : nil
            guard mayBeTwoWords(one, parts[k + 1], wordsInFront: count, behind: behind) else { return false }
            if endsASentence(one) { count = 0 }
        }
        return true
    }

    /// - Parameters:
    ///   - one: what stands in front of the mark, with it. `other`: what stands behind it.
    ///   - wordsInFront: how many words of the sentence end with the mark, `one` among them.
    ///   - behind: the word behind `other`, where no mark and no line break stands between.
    private static func mayBeTwoWords(_ one: Token, _ other: Token, wordsInFront: Int, behind: Token?) -> Bool {
        // "nam,ing", and "wo,an": the key beside the letter that was meant
        let lost = [",": "m", ";": "l"][one.trail] ?? ""
        guard ![one.lower + other.lower, one.lower + lost + other.lower].contains(where: Lexicon.shared.isKnown) else { return false }
        // "you,re": an apostrophe was meant. And "i" by itself is the sign of something, "rt;i", where no word stands behind it
        guard !["re", "ve", "ll"].contains(other.lower), other.lower != "i" || behind != nil else { return false }
        let data = GrammarGuardData.self, stem = String(other.lower.prefix { $0 != "'" })
        let isASmallWord = [data.notANoun, data.wordsASentenceOpensWith, data.questionWords].contains { $0.contains(other.lower) || $0.contains(stem) }
        let hasACapital = other.core.first?.isUppercase == true && !other.core.dropFirst().contains(where: \.isUppercase)
        switch one.trail {
        case ",":
            // ("START,END", "alpha,beta-unsaturated")
            return !(isAPlaceInAFormula(one) && isAPlaceInAFormula(other)) && (isAWordOfItsOwn(one) || isAWordOfItsOwn(other)) && !(isInCapitals(one.core) && isInCapitals(other.core))
        case ";":
            // (a title is written "Night;Door")
            return isAWordOfItsOwn(one) && isAWordOfItsOwn(other) && (!hasACapital || stem == "i")
        case "?":
            return isAWordOfItsOwn(one) && isAWordOfItsOwn(other)
        case "!":
            // ("red!important")
            return isAWordOfItsOwn(one) && isAWordOfItsOwn(other) && (hasACapital || isASmallWord)
        case ".":
            // "here.If": a small word with a capital opens a sentence, and is no ending of a file, no part of a program and no name. But with two
            // letters it may be that of an address: "Example.In"
            guard hasACapital else { return false }
            if isASmallWord { return (other.core.count != 2 || one.core == one.lower) && opensASentence(other.lower, behind) }
            // Any other word may be a part of a program, as in "io.Copy". It is none where a whole sentence ends in front of it, and where it asks for
            // something: "Describe the flowers", "Give me one", "Thank you"
            return wordsInFront >= 4 && one.core == one.lower && isAWordOfItsOwn(one) && Lexicon.shared.isKnown(other.lower)
                && behind.map { data.determiners.contains($0.lower) || data.objectPronouns.contains($0.lower) || $0.lower == "you" } == true
        default:
            // ("one:many", "two:one")
            let isANumber = data.valueOfANumber[one.lower] != nil
            if isANumber, data.valueOfANumber[other.lower] != nil || ["many", "nil"].contains(other.lower) { return false }
            if isANumber || data.pointingWords.contains(one.lower) { return isAWordOfItsOwn(other) }
            // ("label:Work", "Re:Lunch": what stands behind it is its value, unless it goes on as a sentence does)
            if namesOfFields.contains(one.lower), !isASmallWord { return false }
            return hasACapital && other.core.count > 1 && behind != nil && isAWordOfItsOwn(one) && isAWordOfItsOwn(other) && !data.notANoun.contains(one.lower)
        }
    }

    /// Whether the word behind a full stop opens a sentence, by the word behind it: "closed.Is it", "here.In the end". What a program has under such a
    /// name is no beginning of one: "use errors.Is to check", "with items.Any and".
    private static func opensASentence(_ word: String, _ behind: Token?) -> Bool {
        guard wordsThatNeedAnotherBehind.contains(word) else { return true }
        // ("incurable.As can be seen")
        if word == "as" { return behind != nil }
        guard let next = behind?.lower, !["is", "are", "was", "were", "has", "have", "does", "can", "will", "and", "or", "because"].contains(next) else { return false }
        return !verbsAndPrepositions.contains(word) || !["to", "for", "in", "on", "at", "with", "of", "from", "by", "when", "if", "so", "but"].contains(next)
    }

    private static let verbsAndPrepositions: Set<String> = [
        "is", "are", "was", "were", "has", "have", "can", "do", "does", "did", "will", "would", "should", "on", "in", "at", "to", "for", "from", "with", "by",
    ]
    private static let wordsThatNeedAnotherBehind = verbsAndPrepositions.union(["as", "after", "before", "since", "while", "if", "any"])

    /// What a search, a list of settings or the subject of a letter has in front of a colon without a space.
    private static let namesOfFields: Set<String> = [
        "label", "tag", "type", "status", "state", "priority", "category", "author", "lang", "mode", "env", "name", "role", "group", "project", "module", "class", "re", "fw",
        "fwd",
    ]

    /// "alpha,beta-unsaturated", "cis,trans": where the parts of a substance stand. There is no space between them.
    private static func isAPlaceInAFormula(_ token: Token) -> Bool {
        let places: Set<Substring> = ["alpha", "beta", "gamma", "delta", "omega", "cis", "trans", "ortho", "meta", "para", "endo", "exo", "syn", "anti"]
        return places.contains(token.lower.prefix { $0 != "-" })
    }

    // MARK: The line it stands in

    /// Words that make a sentence stand around it, and nothing that a command, a program or a search is made of.
    private static func standsInASentence(_ i: Int, _ a: [Token]) -> Bool {
        var start = i, end = i
        while start > 0, !a[start].gap.contains(where: \.isNewline) { start -= 1 }
        while end + 1 < a.count, !a[end + 1].gap.contains(where: \.isNewline) { end += 1 }
        let line = a[start...end].map(\.text), others = (start...end).filter { $0 != i }.map { a[$0].text }, first = a[start].lower
        guard others.lazy.filter(WordBeforeReturn.isOrdinary).prefix(2).count == 2, KeystrokeBuffer.proseWordCount(in: others) > 0 else { return false }
        // A command. ("make" and "find" open sentences as well, and with them a sentence is told by its words. But "echo" takes any words there are)
        guard !KeystrokeBuffer.containsShellSyntax(line.joined(separator: " ")), !KeystrokeBuffer.containsControlOperator(line), a[start].core != "echo",
              KeystrokeBuffer.everydayCommandWords.contains(first) || !KeystrokeBuffer.shellCommandTokens.contains(first)
        else { return false }
        // A row of a table: "Press,1984,used for the cards,sold"
        guard !a[start...end].contains(where: { $0.core.filter { $0 == "," }.count > 1 && $0.core.contains(where: \.isNumber) && $0.core.contains(where: \.isLetter) }) else { return false }
        // "for key,value in the list", "import this,that", "from here import this,that", "select name,age from users"
        if i == start + 1, WordBeforeAMark.wordsInFrontOfAColon.contains(a[start].core) || first == "import" { return false }
        if first == "from", line.contains("import") { return false }
        return !(GrammarGuardData.opensAnOrderToADatabase.contains(first) && a[(start + 1)...end].contains { GrammarGuardData.ordersToADatabase.contains($0.lower) })
    }
}

extension GrammarGuard.SpacesPutIn {
    /// The changes that a review of `text` came to, as changes of the text that was typed, whose words are `a`. All that happened to a word that got a
    /// space is one change. Nil where that cannot be told, because a word beside it was drawn into it.
    func changes(of pieces: [GrammarGuard.Piece], typed a: [GrammarGuard.Token]) -> [GrammarGuard.Change]? {
        let owner = parts.enumerated().flatMap { i, range in range.map { _ in i } }
        func place(of piece: GrammarGuard.Piece) -> Int? {
            if let k = piece.index { return owner[k] }
            // (a word that was put in between its two words)
            guard let k = piece.addedBefore, k < owner.count, k > parts[owner[k]].lowerBound else { return nil }
            return owner[k]
        }
        var changes: [GrammarGuard.Change] = [], rest = pieces[...]
        while let first = rest.first {
            guard let i = place(of: first), let sure = sure[i] else {
                changes += first.changes.map { change in change.at(change.place.map { $0 < owner.count ? owner[$0] : a.count }) }
                rest.removeFirst()
                continue
            }
            let here = rest.prefix { place(of: $0) == i }
            guard let all = asOne(Array(here), a[i], at: i, sure) else { return nil }
            changes += all
            rest.removeFirst(here.count)
        }
        return changes
    }

    private func asOne(_ pieces: [GrammarGuard.Piece], _ token: GrammarGuard.Token, at i: Int, _ sure: Double) -> [GrammarGuard.Change]? {
        var pieces = pieces
        let changes = pieces.flatMap(\.changes)
        // The capital at the start of a sentence and the mark at its end are style, and are told by themselves
        let style = changes.filter { $0.kept && ($0.reason == .endMark || $0.reason == .sentenceCapital && $0.place == parts[i].lowerBound) }
        let repairs = changes.filter { $0.kept && $0.reason != .endMark && $0.reason != .sentenceCapital }, groups = Set(repairs.compactMap(\.group))
        guard groups.count <= 1, !pieces.contains(where: { $0.original.contains(where: \.isWhitespace) }) else { return nil }
        if style.contains(where: { $0.reason == .sentenceCapital }) { pieces[0].capitalise = false }
        func isOfAWord(_ character: Character) -> Bool { character.isLetter || character.isNumber }
        let text = GrammarGuard.text(of: pieces).drop { !isOfAWord($0) }
        guard let end = text.lastIndex(where: isOfAWord) else { return nil }
        // It is one word written as two, unless more than a slip was put right in it
        let slips: Set<GrammarGuard.ChangeClass> = [.unknownToKnown, .split, .joined, .apostrophe, .capital]
        let change = GrammarGuard.Change(
            from: token.core, to: String(text[...end]), kept: true, reason: .missingSpace,
            changeClass: repairs.compactMap(\.changeClass).first { !slips.contains($0) } ?? .split,
            confidence: repairs.compactMap(\.confidence).reduce(sure, min), place: i, group: groups.first
        )
        return [change] + (style + changes.filter { !$0.kept }).map { $0.at(i) }
    }
}
