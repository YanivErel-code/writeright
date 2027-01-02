import Foundation

/// The shield of the check by confidence (GrammarGuardConfidence.swift): what no model may touch, however sure
/// it was. `isProtected` knows a code by its looks. Here are the things that look like any other word and are
/// known by their place: a name, a password, a word of a command, the unit of an amount, and the "not" of a
/// sentence.
///
/// Every rule asks what was typed, and what the model made of it. The lists are in GrammarGuardData.
extension GrammarGuard {
    /// The reason why token `i` stays as typed when the model wants `proposed` there (one word or two, in small
    /// letters; `contraction` when the two are one written out), or nil.
    static func shield(_ i: Int, becoming proposed: [String], contraction: String? = nil, _ context: Context) -> Reason? {
        let word = proposed.joined(separator: " ")
        if belongsToAName(i, becoming: contraction.map { [$0] } ?? proposed, context) || isTheUnitOfAnAmount(i, becoming: word, context) { return .protected }
        return saysSomethingElse(i, becoming: word, context) ? .turnedRound : nil
    }

    /// Token `i` is a code, a name, or a part of a command. (Asked by itself for each half of a word that was broken in
    /// two, `asTyped` being both: "can not" -> "cannot" says no as before.)
    static func belongsToAName(_ i: Int, becoming proposed: [String], asTyped: String? = nil, _ context: Context) -> Bool {
        let token = context.a[i]
        if context.isProtected(token) && !isShiftHeldTooLong(token) || isAName(i, becoming: proposed, context) { return true }
        if isATechnicalWord(token) || asTyped == nil && losesItsCompany(i, becoming: proposed, context) { return true }
        if isWhatAThingIsCalled(i, becoming: proposed, asTyped: asTyped ?? token.lower, context) { return true }
        // In a command only a misspelt word is repaired: "rm -rf bulid"
        return context.commands.contains(i) && (proposed.count > 1 || isAWordOfItsOwn(token))
    }

    // MARK: Names

    /// A name keeps its spelling. In the middle of a sentence every word with a capital is one, whether the
    /// dictionary knows it or not (it knows "hollis", "mark" and "tanaka" in small letters as well), except the
    /// small words sentences are made of: "and There car". At the start of a sentence every word has a capital,
    /// and there it depends on what stands around it.
    static func isAName(_ i: Int, becoming proposed: [String], _ context: Context) -> Bool {
        let data = GrammarGuardData.self, token = context.a[i], word = proposed.joined(separator: " ")
        guard token.core.first?.isUppercase == true else { return false }
        // "and Im late" is the word I without its apostrophe, "Peters house" is Peter's
        if data.contractionsWithoutApostrophe[token.lower] == word { return false }
        let isKnown = Lexicon.shared.isKnown(token.lower), isKnownAsAName = !isKnown && Lexicon.shared.inDictionary(straightened(token.core))
        let isOfADay = [data.weekdays, data.months].contains { $0.contains(String(token.lower.dropLast())) }
        if isKnown || isOfADay, proposed.count == 1, without("'", in: token.lower) == without("'", in: word) { return false }
        // "in Febuary", "see you Wendesday"
        if !isKnown, !isKnownAsAName, isADayMisspelt(token.lower, word) { return false }

        let owner = token.lower.hasSuffix("'s") ? String(token.lower.dropLast(2)) : token.lower
        let isAWordAsWell = data.givenNamesThatAreWords.contains(owner)
        // "Tehn we left": what sentences open with, and no more than two slips away ("Tarnow" is not "Tomorrow")
        let opens = opensASentence(proposed[0], typed: token.lower, isWhole: proposed.count == 1)
        if !context.isSentenceStart(i) { return isAWordAsWell || !data.notANoun.contains(token.lower) }
        // "St. Hollvik", "E. Tarnow": that full stop ends no sentence
        if i > 0, isAnAbbreviation(context.a[i - 1]), !token.gap.contains(where: \.isNewline) {
            return !(isKnown ? data.notANoun.contains(token.lower) && !isAWordAsWell : opens)
        }
        // "Dr Hollvik is late"
        if ["mr", "mrs", "ms", "dr"].contains(token.lower) || data.abbreviationsBeforeAName.contains(token.lower), i + 1 < context.a.count,
           context.a[i + 1].core.first?.isUppercase == true
        {
            return true
        }
        // The name below a letter: "Thanks,\nHollvik"
        if !opens, isBelowALetter(i, context) { return true }
        let standsAsAName = standsLikeAName(i, context)
        if isKnown { return standsAsAName && (isAWordAsWell || Lexicon.shared.suggestions(for: owner).contains(owner)) }
        // "Jon" is not "Join", unless it stands where no name would. "Th" is in the dictionary as well, and nobody's name
        if isKnownAsAName {
            // ("Thuy" -> "They": the only word of a text opens no sentence)
            if context.a.count == 1 { return true }
            let canBeSpoken = token.lower.contains { "aeiouy".contains($0) } || token.lower == "ng"
            return !opens || standsAsAName && canBeSpoken
        }
        if opens { return false }
        // "Tarnow, can you call me", "Tarnow Berg called"
        if token.trail.hasPrefix(",") || isTheFirstOfTwoNames(i, context) { return true }
        // Nobody is given another name: "Jonn is late" -> "John is late"
        return proposed.count == 1 && standsAsAName && !data.capitalisedWordsThatAreNotNames.contains(word)
            && (!Lexicon.shared.isKnown(word) || Lexicon.shared.suggestions(for: word).contains(word))
    }

    /// A first word nobody knows that stands where a name could: "Tarnow is late". It may be repaired ("Tommorow is
    /// fine"), and the model has to be as sure as of a word that is right.
    static func mayBeANameAtTheStart(_ i: Int, becoming proposed: String, _ context: Context) -> Bool {
        context.a[i].core.first?.isUppercase == true && context.isSentenceStart(i) && standsLikeAName(i, context)
            && !opensASentence(proposed, typed: context.a[i].lower)
    }

    private static func opensASentence(_ word: String, typed: String, isWhole: Bool = true) -> Bool {
        let data = GrammarGuardData.self
        guard !isWhole || FastTypoCorrector.damerauLevenshteinDistance(typed, word) <= 2 else { return false }
        return data.wordsASentenceOpensWith.contains(word) || data.questionWords.contains(word) || data.timeAdverbs.contains(word)
            || data.greetings.contains(word) || data.saidAside.contains(word) || data.wordsBeforeAComma.contains(word)
            || data.opensAMessage.contains(word) || word.hasSuffix("ly")
    }

    /// "St.", "Capt.", "E.", "J.R.": what stands in front of a name, with a full stop that ends no sentence. "I." ends one.
    private static func isAnAbbreviation(_ token: Token) -> Bool {
        guard token.trail == "." else { return false }
        if GrammarGuardData.abbreviationsBeforeAName.contains(token.lower) { return true }
        let initials = token.core.split(separator: ".", omittingEmptySubsequences: false)
        return token.core != "I" && initials.allSatisfy { $0.count == 1 && $0.first?.isUppercase == true }
    }

    private static func isTheFirstOfTwoNames(_ i: Int, _ context: Context) -> Bool {
        guard i + 1 < context.a.count, context.a[i].trail.isEmpty else { return false }
        let next = context.a[i + 1]
        return next.core.first?.isUppercase == true && next.core.dropFirst().contains(where: \.isLowercase) && !next.gap.contains(where: \.isNewline)
            && !GrammarGuardData.weekdays.contains(next.lower) && !GrammarGuardData.months.contains(next.lower)
    }

    /// The only word of the last line, with a mark at the end of the line above. (No mark stands between the lines of a
    /// list.)
    private static func isBelowALetter(_ i: Int, _ context: Context) -> Bool {
        i > 0 && i + 1 == context.a.count && context.a[i].gap.contains(where: \.isNewline) && !context.a[i - 1].trail.isEmpty
    }

    /// "THe", "WHere": the shift key was held a moment too long. Only for the small words: "PCs" and "VMware" are written so.
    static func isShiftHeldTooLong(_ token: Token) -> Bool {
        let letters = Array(token.core)
        return letters.count >= 3 && letters.allSatisfy(\.isLetter) && letters[..<2].allSatisfy(\.isUppercase) && letters[2...].allSatisfy(\.isLowercase)
            && (GrammarGuardData.notANoun.contains(token.lower) || GrammarGuardData.wordsASentenceOpensWith.contains(token.lower))
    }

    // MARK: Things with names

    /// The name of a tool or a word of the trade, of four letters and more: "sudo", "rsync", "repo". Shorter ones are as
    /// often a slip ("git" for "get"), and so is "lsat night"; those are shielded in a command only.
    private static func isATechnicalWord(_ token: Token) -> Bool {
        token.lower.count >= 4 && token.lower != "lsat"
            && (FastTypoCorrector.developerLexicon.contains(token.lower) || GrammarGuardData.technicalWords.contains(token.lower))
    }

    /// "The password is blukettle", "log in to buildbox", "ask dhollvik about the repo": in a sentence about
    /// machines and logins a word nobody knows is what one of them is called, unless one plain slip explains it
    /// ("the server is donw").
    private static func isWhatAThingIsCalled(_ i: Int, becoming proposed: [String], asTyped typed: String, _ context: Context) -> Bool {
        let data = GrammarGuardData.self, token = context.a[i]
        // Right behind "the password is" stands the password, whatever it looks like
        if standsForASecret(i, context) {
            return !proposed.allSatisfy { data.saysHowAThingIs.contains($0) || data.notANoun.contains($0) || data.saysHowASecretIs.contains($0) }
        }
        guard !isAWordOfItsOwn(token), !token.lower.contains("'"), token.lower.count >= 4 else { return false }
        let sentence = context.sentenceStart(of: i)...context.sentenceEnd(of: i)
        guard sentence.contains(where: { $0 != i && (data.nameNamesFollow.contains(context.a[$0].lower) || data.thingsWithANameToo.contains(context.a[$0].lower)) })
        else { return false }
        if proposed.count > 1 {
            // "inthe repo" are two small words, "buildbox" is one name
            return !proposed.contains { data.smallWordsRunTogether.contains($0) || data.smallWordsOfEverySentence.contains($0) }
        }
        let word = proposed[0]
        if Slip.isALetterInFront(of: word, typed: typed) { return true }
        return FastTypoCorrector.damerauLevenshteinDistance(typed, word) > 1
            && !Lexicon.shared.suggestions(for: typed).prefix(firstSuggestionsAModelMayChooseFrom).contains(word)
    }

    /// "The password is ...", "user name: ...", "my name is ...".
    private static func standsForASecret(_ i: Int, _ context: Context) -> Bool {
        let secrets = GrammarGuardData.secrets
        guard i > context.sentenceStart(of: i) else { return false }
        let previous = context.a[i - 1]
        if secrets.contains(previous.lower), previous.trail == ":" || previous.trail == "=" { return true }
        guard i > 1, previous.trail.isEmpty, ["is", "was", "="].contains(previous.lower.isEmpty ? previous.text : previous.lower) else { return false }
        return secrets.contains(context.a[i - 2].lower) && context.a[i - 2].trail.isEmpty
    }

    // MARK: Commands

    /// The tokens of a text that are meant for a machine: what stands between backticks, and what follows the name
    /// of a command, up to the first word of the sentence around it ("run git push origin main and tell me").
    static func commands(in a: [Token]) -> Set<Int> {
        let data = GrammarGuardData.self
        var found = Set<Int>()

        // Between backticks. A single one is no pair ("don`t")
        let ticks = a.map { ($0.lead + $0.trail).filter { $0 == "`" }.count }
        if ticks.reduce(0, +) % 2 == 0 {
            var isOpen = false
            for i in a.indices {
                if isOpen || ticks[i] > 0 { found.insert(i) }
                if ticks[i] % 2 == 1 { isOpen.toggle() }
            }
        }

        func isInTheSameLine(_ i: Int) -> Bool { i < a.count && !a[i].gap.contains(where: \.isNewline) }
        func endsHere(_ i: Int) -> Bool { a[i].trail.contains(where: { ".!?,;".contains($0) }) }
        for i in a.indices where !found.contains(i) && a[i].core == a[i].lower && isInTheSameLine(i + 1) && !endsHere(i) {
            let word = a[i].lower, next = a[i + 1]
            let nextIsCode = isACode(next)
            let codeFollows = nextIsCode || data.ordersToACommand.contains(next.lower) && isInTheSameLine(i + 2) && !endsHere(i + 1) && isACode(a[i + 2])
            let isOne = data.commandsOnly.contains(word) && (nextIsCode || !data.notANoun.contains(next.lower) && !next.lower.isEmpty)
                || data.commandsWithOrders.contains(word) && (nextIsCode || data.ordersToACommand.contains(next.lower))
                || (data.commandsAndWords.contains(word) || FastTypoCorrector.developerLexicon.contains(word)) && codeFollows
                || word == "sudo" && [data.commandsOnly, data.commandsWithOrders, data.commandsAndWords].contains { $0.contains(next.lower) }
            guard isOne else { continue }
            var k = i
            found.insert(k)
            while isInTheSameLine(k + 1), !endsHere(k), isACode(a[k + 1]) || !data.notANoun.contains(a[k + 1].lower) && !data.endsACommand.contains(a[k + 1].lower) {
                k += 1
                found.insert(k)
            }
        }

        // SELECT name FROM users WHERE id = 5
        var start = 0
        while start < a.count {
            var end = start
            while isInTheSameLine(end + 1) { end += 1 }
            let line = start...end
            let orders = line.filter { data.ordersToADatabase.contains(a[$0].lower) }
            if let first = orders.first(where: { data.opensAnOrderToADatabase.contains(a[$0].lower) }), orders.count > 1,
               orders.allSatisfy({ $0 < first || a[$0].core.allSatisfy(\.isUppercase) }) || (first...end).contains(where: { ["=", "*"].contains(a[$0].text) })
            {
                found.formUnion(first...end)
            }
            start = end + 1
        }
        return found
    }

    /// A path, a flag, an address, an identifier, or a sign between commands. A number, an amount, a time ("5pm"), "and/or"
    /// and "U.S." are none.
    static func isACode(_ token: Token) -> Bool {
        let text = token.text
        if token.core.isEmpty { return GrammarGuardData.operators.contains(text) }
        if text.hasPrefix("-"), text.dropFirst().first.map({ $0.isLetter || $0 == "-" || $0.isNumber && token.core.count == 1 }) == true { return true }
        let letters = token.core.filter(\.isLetter)
        if token.core.first?.isNumber == true, letters.count <= 3 { return text.contains { "@#\\_=<>|`".contains($0) } }
        if text.contains(where: \.isNumber) { return true }
        let halves = token.lower.split(separator: "/")
        if halves.count > 1, token.lead.isEmpty, halves.allSatisfy({ GrammarGuardData.notANoun.contains(String($0)) || $0 == "o" }) { return false }
        if text.contains(where: { "@#/\\_=<>|`~^{}[]&*".contains($0) }) { return true }
        if text.contains("$"), token.core.first?.isLetter == true { return true }
        let parts = token.core.split(separator: ".")
        return parts.count > 1 && parts.contains { $0.count > 1 } || token.core.contains(":")
    }

    // MARK: Amounts and days

    /// The unit of an amount: "3 pm", "20 kg", "five hours". Its number may be put right: "5 minute" -> "5 minutes".
    private static func isTheUnitOfAnAmount(_ i: Int, becoming proposed: String, _ context: Context) -> Bool {
        let data = GrammarGuardData.self, typed = context.a[i].lower
        guard i > 0, data.units.contains(typed), typed != without("'", in: proposed), Inflection.relations(from: typed, to: proposed).isEmpty else { return false }
        let number = context.a[i - 1]
        return number.trail.isEmpty && (number.core.first?.isNumber == true || data.valueOfANumber[number.lower] != nil)
    }

    // MARK: A sentence turned round

    /// The word was right, and the one in its place says something else: yes for no, another number, another day,
    /// somebody else. No slip and no grammar leads from one to the other.
    private static func saysSomethingElse(_ i: Int, becoming proposed: String, _ context: Context) -> Bool {
        let data = GrammarGuardData.self, typed = context.a[i].lower
        if losesItsNo(i, becoming: proposed, context) || bringsANo(i, becoming: proposed, context) { return true }
        if let one = data.valueOfANumber[typed], let other = data.valueOfANumber[proposed] { return one != other }
        let singular = { (word: String) in word.hasSuffix("s") ? String(word.dropLast()) : word }
        for group in data.oneOfAKind where group.contains(typed) || group.contains(singular(typed)) {
            if group.contains(proposed) || group.contains(singular(proposed)) { return singular(typed) != singular(proposed) }
        }
        // "his bike" -> "my bike". ("he" and "she" are one slip apart.)
        let who = { (word: String) in data.whoItIs[String(word.prefix { $0 != "'" })] }
        if let one = who(typed), let other = who(proposed) {
            return one != other && FastTypoCorrector.damerauLevenshteinDistance(typed, proposed) > 1
        }
        return false
    }

    /// "couldnt" -> "could", "not" -> "a", "impossible" -> "possible".
    private static func losesItsNo(_ i: Int, becoming proposed: String, _ context: Context) -> Bool {
        let data = GrammarGuardData.self, typed = context.a[i].lower
        guard !proposed.split(separator: " ").contains(where: { saysNo(String($0)) }) else { return false }
        if isTheOppositeOf(typed, proposed) { return true }
        guard saysNo(typed) else { return isASlipOfItsNo(typed, for: proposed) }
        // (the word behind it as the model reads it: "no teh table")
        let next = context.a[i].trail.isEmpty ? context.partner[i + 1].map { context.b[$0].lower } ?? context.word(i + 1) : ""
        let previous = context.wordBack(i)
        switch typed {
        // "I no him" is "know", and "put it no the table" is "on"
        case "no" where proposed == "know" || data.determiners.contains(next) || data.objectPronouns.contains(next) || data.subjectPronouns.contains(next):
            return false
        // "I wont to go", "I wont a cup"
        case "wont" where proposed == "want" && (["to", "some"].contains(next) || data.articles.contains(next)): return false
        // "make a not of it"
        case "not" where data.articles.contains(previous): return false
        // "I don't know nothing" -> "anything": the sentence still says no
        case "nothing", "nobody", "none", "never", "no", "nowhere", "neither", "nor":
            return !(context.sentenceStart(of: i)...context.sentenceEnd(of: i)).contains { k in
                k != i && saysNo(context.a[k].lower) && context.partner[k].map { saysNo(context.b[$0].lower) } == true
            }
        default: return true
        }
    }

    /// "can" -> "can't", "somebody" -> "nobody", "possible" -> "impossible". "now" -> "not" is one slip, and "note" as well.
    private static func bringsANo(_ i: Int, becoming proposed: String, _ context: Context) -> Bool {
        let typed = context.a[i].lower
        guard !saysNo(typed), isAWordOfItsOwn(context.a[i]) else { return false }
        if isTheOppositeOf(proposed, typed) { return true }
        guard proposed.split(separator: " ").contains(where: { saysNo(String($0)) }), typed != "know" else { return false }
        // ("dint" is in the dictionary, and nobody types it who did not mean "didn't")
        if typed == "dint", proposed == "didn't" { return false }
        return proposed == typed + "n't" || proposed == typed + "'t" || FastTypoCorrector.damerauLevenshteinDistance(typed, proposed) > 1
    }

    static func saysNo(_ word: String) -> Bool {
        word.hasSuffix("n't") || GrammarGuardData.wordsThatSayNo.contains(word) || GrammarGuardData.contractionsWithoutApostrophe[word]?.hasSuffix("n't") == true
    }

    /// "coudnt", "doesn", "didt" for "could", "does", "did": the typed word is as near to the one that says no.
    private static func isASlipOfItsNo(_ typed: String, for proposed: String) -> Bool {
        guard GrammarGuardData.helpersWithANo.contains(proposed), !Lexicon.shared.isKnown(typed) else { return false }
        let letters = without("'", in: typed), withNo = proposed == "will" ? "wont" : proposed == "can" ? "cant" : proposed + "nt"
        let toNo = FastTypoCorrector.damerauLevenshteinDistance(letters, withNo), toYes = FastTypoCorrector.damerauLevenshteinDistance(letters, proposed)
        return toNo < toYes || toNo == toYes && (letters.hasSuffix("t") || letters.contains("n") && !proposed.contains("n"))
    }

    /// `word` is `other` with a "no" in front of it or behind it: "unable" and "able", "useless" and "useful". Also a slip of
    /// it: "imposible" and "possible".
    private static func isTheOppositeOf(_ word: String, _ other: String) -> Bool {
        let data = GrammarGuardData.self
        if word.hasSuffix("less"), other.hasSuffix("ful") { return word.dropLast(4) == other.dropLast(3) }
        guard let (front, words) = data.opposites.first(where: { word.hasPrefix($0.front) && !other.hasPrefix($0.front) }) else { return false }
        // ("unless" is not the opposite of "less")
        guard words.isEmpty ? other.count >= 4 && other != "less" : words.contains(other) else { return false }
        let whole = front + other
        return word == whole || Lexicon.shared.inDictionary(whole)
            && FastTypoCorrector.damerauLevenshteinDistance(word, whole) < FastTypoCorrector.damerauLevenshteinDistance(word, other)
    }

    /// "colour" and "color", "travelled" and "traveled", "practise" and "practice": one word, written
    /// the British and the American way.
    static func areTwoWaysOfWriting(_ one: String, _ other: String) -> Bool {
        if GrammarGuardData.writtenBothWays.contains([one, other]) { return true }
        func plain(_ word: String) -> String {
            var word = word
            for (british, american) in GrammarGuardData.britishAndAmerican { word = word.replacingOccurrences(of: british, with: american, options: .regularExpression) }
            return word
        }
        return plain(one) == plain(other)
    }

    /// "wensday", "tommorow", "febuary": the day or the month with letters missing, doubled or in another
    /// order. "sundar" and "augusto" have a letter that Sunday and August have not: somebody's name.
    static func isADayMisspelt(_ typed: String, _ proposed: String) -> Bool {
        let data = GrammarGuardData.self
        guard typed.count >= 5, typed.first == proposed.first,
              data.weekdays.contains(proposed) || data.months.contains(proposed) || ["today", "tomorrow", "tonight", "yesterday"].contains(proposed)
        else { return false }
        return Set(typed).isSubset(of: proposed) || typed.last == proposed.last && Slip.cost(typed: typed, meant: proposed) <= Slip.oneSlip
    }

    static func standsLikeAName(_ i: Int, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        let token = context.a[i]
        if token.trail.hasPrefix(",") || token.lower.hasSuffix("'s") { return true }
        guard token.trail.isEmpty, i + 1 < context.a.count else { return false }
        let next = context.a[i + 1], word = context.word(i + 1)
        // "Tavel Berg"
        if next.core.first?.isUppercase == true, word != "i", !word.hasPrefix("i'"), next.core.dropFirst().contains(where: \.isLowercase) { return true }
        return data.beForms.contains(word) || data.modals.contains(word) || data.whatNamesDo.contains(word) || word.hasSuffix("ly")
            || isPastForm(word)
    }
}
