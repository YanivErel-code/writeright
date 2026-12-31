import Foundation

/// The second look at a change the common rules of GrammarGuard refused, for a model that was
/// measured (`MeasuredModel`).
///
/// The common rules were made for a model nothing is known about, and refuse whatever they cannot
/// prove. For a model whose repairs were counted, kind by kind, against thousands of right answers,
/// a kind of change in which it was right nearly every time (the bar is 98 of 100) is let through.
/// A kind it often gets wrong stays refused, however good the model is otherwise: another form of a
/// word, a word that lies two slips away, a small word added. Three forms are let through all the same,
/// in GrammarGuard.swift beside the common rules for them, where the sentence leaves no other reading: the
/// verb of a question ("did the package arrived", `isAskedByAHelper`), what was done to a thing ("was
/// build in 1920", `isWhatIsDoneToIt`), and one thing with a plural ending ("a new phones", `isTheOneThing`).
///
/// Nothing here can bring back what `GrammarGuard` protects: a code, a number, an address, a word of
/// the personal dictionary, a name inside a sentence never get this far. A word that turns the
/// sentence round (`GrammarGuardData.meaningTurners`) is not exchanged as `otherWord`. Two kinds do
/// touch such words, and each asks the sentence for its reason first: `smallWord` ("in Tuesday") and
/// `doubledWord` ("is is").
///
/// The counting was done on texts with mistakes and on everyday right ones. Two readers then wrote
/// some thousand right sentences to provoke mistakes, and found what no count had shown: an uncommon
/// word, a name typed small, a word that stands twice by right. So a rule here does not ask "does
/// anything speak against it" but "what in the sentence speaks for it". The lists of words are in
/// GrammarGuardData and EverydayWords, as everywhere.
extension GrammarGuard {
    /// One kind of change that a measured model may make beyond the common rules.
    enum Kind: String, CaseIterable, Sendable {
        /// "wodk" -> "work", "ot" -> "to": a word nobody knows becomes one that is a single slip away,
        /// although the spell checker has a likelier one or the word is too short to be sure.
        case oneSlip
        /// "fee" -> "feel": a correctly spelt word becomes one that is a single slip away.
        case otherWord
        /// "stair" -> "stare", "dear" -> "deer": a word that sounds the same.
        case soundAlike
        /// "its" and "it's", "were" and "we're" where the common rules cannot tell which.
        case apostrophe
        /// "serious" and "series".
        case seriousOrSeries
        /// "in Tuesday" -> "on Tuesday", "the shop it open" -> "is": one small word of place or link for
        /// another, where a word beside it calls for the other.
        case smallWord
        /// "went smooth" -> "went smoothly", "a clearly sign" -> "a clear sign".
        case howItIsDone
        /// "my sisters wedding" -> "my sister's wedding".
        case whoseItIs
        /// "waitfor" -> "wait for".
        case missingSpace
        /// "at at" -> "at".
        case doubledWord
        /// "we agreed on Friday." -> "We agreed on Friday."
        case sentenceCapital
        /// "in august" -> "in August".
        case properCapital
    }

    /// What a second look comes to, in the terms of the first.
    typealias WordVerdict = (kept: Bool, word: String, reason: Reason)

    // MARK: A word replaced

    /// The word of token `i` as `core`, which the common rules refused for `reason`. Nil when it
    /// stays refused.
    static func secondLook(_ i: Int, proposing core: String, refusedFor reason: Reason, _ context: Context) -> WordVerdict? {
        // The lists and the dictionary would refuse anything but letters too
        guard !context.kinds.isEmpty, isPlainWord(core) else { return nil }
        let from = context.a[i]
        let typed = from.lower, proposed = straightened(core).lowercased()
        // A capital inside a sentence is a name, whoever wrote it
        let opens = context.isSentenceStart(i)
        guard from.core == typed || opens, !core.dropFirst(opens ? 1 : 0).contains(where: \.isUppercase) else { return nil }
        let known = Lexicon.shared.isKnown(typed) || Lexicon.shared.isKnown(from.core)

        switch reason {
        case .closerWordExists, .notClose, .protected:
            guard context.kinds.contains(.oneSlip), !known, isOneSlipFromAKnownWord(i, proposed, refusedFor: reason, context) else { return nil }
            return (true, proposed, .spelling)

        case .wrongWordOfTheGroup:
            guard !GrammarGuardData.onlyWhereTheSentenceShowsIt.contains(proposed),
                  !GrammarGuardData.grammarPairWords.contains(proposed)
            else { return nil }
            // "its is too late" -> "it's is": one of the two is too many
            if typed == "its", proposed == "it's", context.a[i].trail.isEmpty,
               ["is", "was", "has", "does", "did"].contains(context.word(i + 1)) || GrammarGuardData.modals.contains(context.word(i + 1)) { return (true, "it", .confusable) }
            if typed.replacingOccurrences(of: "'", with: "") == proposed.replacingOccurrences(of: "'", with: "") {
                guard context.kinds.contains(.apostrophe), contractionMayStand(typed: typed, proposed: proposed, at: i, context) else { return nil }
                return (true, proposed, proposed.contains("'") ? .apostrophe : .confusable)
            }
            // "I'm write to you" is not "right"
            return context.kinds.contains(.soundAlike) && !lacksItsEnding(i, proposed, context) ? (true, proposed, .confusable) : nil

        case .formNotCalledFor:
            // "One of my friend"
            if typed + "s" == proposed || typed.hasSuffix("y") && typed.dropLast() + "ies" == proposed, context.wordBack(i, 3) == "one", context.wordBack(i, 2) == "of",
               GrammarGuardData.possessives.contains(context.wordBack(i)) || ["the", "these", "those"].contains(context.wordBack(i)),
               !GrammarGuardData.manyInOneWord.contains(typed), context.word(i + 1) != "of" || proposed != "kinds" { return (true, proposed, .wordForm) }
            // "I use to live there": what somebody did. Not "the script I use to deploy"
            if typed == "use", proposed == "used", isWhatSomebodyDid(i, context) { return (true, proposed, .wordForm) }
            return nil

        case .differentWord:
            // "This weeks numbers": see `lacksOnlyItsApostrophe`
            if isOfThisOrThat(i, proposed, context) { return (true, proposed, .apostrophe) }
            guard known || context.kinds.contains(.whoseItIs) else { return nil }
            if context.kinds.contains(.whoseItIs), saysWhoseItIs(i, proposed, context) { return (true, proposed, .apostrophe) }
            guard known, !takesNoS(i, proposed, context) else { return nil }
            if GrammarGuardData.slipsForAnotherWord[typed] == proposed { return (true, proposed, .confusable) }
            // "So exited about the trip"
            if typed == "exited", proposed == "excited", isHowSomebodyFeels(i, context) { return (true, proposed, .confusable) }
            // "Does the app works": a word of its own ("the works") and no form of "work" to the common rules
            if ["works", "means", "looks"].contains(typed), typed == proposed + "s", isAskedByAHelper(i, proposed, context) { return (true, proposed, .wordForm) }
            if context.kinds.contains(.seriousOrSeries), seriousOrSeriesFits(typed: typed, proposed: proposed, at: i, context) {
                return (true, proposed, .confusable)
            }
            if context.kinds.contains(.soundAlike), GrammarGuardData.soundAlike[typed]?.contains(proposed) == true,
               // Neither away from an uncommon word nor to one: "whet" and "wet", "style" and "stile".
               // "Free rain" and "the left rain" are the exception: nobody means those.
               !GrammarGuardData.rareTwins.contains(typed), !GrammarGuardData.rareTwins.contains(proposed) || proposed == "rein"
            {
                return (true, proposed, .confusable)
            }
            if context.kinds.contains(.howItIsDone), sayHowAndWhat(typed, proposed), howFits(typed: typed, proposed: proposed, at: i, context) {
                return (true, proposed, .nearWord)
            }
            if context.kinds.contains(.smallWord), smallWordFits(typed: typed, proposed: proposed, at: i, context) { return (true, proposed, .nearWord) }
            if context.kinds.contains(.otherWord), isOneSlipFromAnotherWord(typed, proposed), !lacksWhatTheVerbTakes(i, proposed, context) {
                return (true, proposed, .nearWord)
            }
            return nil

        default:
            return nil
        }
    }

    /// A word that is right for nobody: not in the dictionary, and one slip from the proposal.
    private static func isOneSlipFromAKnownWord(_ i: Int, _ proposed: String, refusedFor reason: Reason, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        let from = context.a[i], typed = from.lower
        // A word with a hyphen or an apostrophe is left to the common rules
        guard !typed.contains("-"), !typed.contains("'"), !proposed.contains("'"), !proposed.contains("-"),
              // "serius" is "serious", whatever a model reads
              data.settledSpellings[typed] == nil,
              // The same letters twice in one text are no slip: that is what the thing is called
              !context.standsMoreThanOnce(typed),
              // The dictionaries of two Macs differ a little: what only one of them has does not count
              Lexicon.shared.inBothDictionaries(proposed)
        else { return false }
        // The first word of a sentence may be a name nobody has heard of. Only a word that
        // sentences open with is worth the risk ("Hte", "Acn"); "Dov" is not "Dove".
        if from.core != typed, !data.wordsASentenceOpensWith.contains(proposed) { return false }
        if typed.count <= 3 {
            // Too short to measure: only two letters that changed places, and what comes out is one of
            // the small words every sentence is made of. "bao" is not "boa", and nobody has all names.
            return isSwap(typed, proposed) && data.smallWordsOfEverySentence.contains(proposed) && !data.shortNames.contains(typed)
        }
        // Four letters and more: within reach already, only not the likeliest word
        return reason == .closerWordExists && FastTypoCorrector.damerauLevenshteinDistance(typed, proposed) == 1
    }

    /// "the ehr" -> "the her": behind an article stands no word that itself needs one or takes its place.
    private static func leavesTheArticleAlone(_ i: Int, _ proposed: String, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        return (data.articles.contains(context.wordBack(i)) || data.possessives.contains(context.wordBack(i)))
            && (data.notANoun.contains(proposed) || data.possessives.contains(proposed)) && !data.standsBehindAnArticle.contains(proposed)
    }

    /// Two letters next to each other changed places, and nothing else.
    static func isSwap(_ typed: String, _ proposed: String) -> Bool {
        let x = Array(typed), y = Array(proposed)
        guard x.count == y.count, let k = x.indices.first(where: { x[$0] != y[$0] }), k + 1 < x.count else { return false }
        return x[k] == y[k + 1] && x[k + 1] == y[k] && x[(k + 2)...] == y[(k + 2)...]
    }

    /// Two everyday words one slip apart, neither of which says who, when, how many or not. Whoever
    /// types an uncommon word means it: "stye" is not "style", "planing" is not "planning".
    private static func isOneSlipFromAnotherWord(_ typed: String, _ proposed: String) -> Bool {
        let data = GrammarGuardData.self
        if data.slipsTheDictionaryKnows[typed] == proposed { return true }
        guard EverydayWords.contain(typed), EverydayWords.contain(proposed),
              // A word that has a twin was typed for the twin: "male" is "mail" and not "make"
              data.confusablePartners[typed] == nil, data.soundAlike[typed] == nil,
              FastTypoCorrector.damerauLevenshteinDistance(typed, proposed) == 1,
              // Another first letter makes a word that rhymes, not one that was meant ("wither", "either")
              typed.count != proposed.count || typed.first == proposed.first || isSwap(typed, proposed),
              !areTwoWaysOfWriting(typed, proposed)
        else { return false }
        // "womans" is the plural of nothing
        return Lexicon.shared.inBothDictionaries(proposed)
    }

    /// "she mad at you" -> "she made at you", "he sad now" -> "he said now": the "is" was left out, and the word
    /// says how somebody is. The verb would have what is made or said behind it: "he mad a mistake", "he sad it was late".
    private static func lacksWhatTheVerbTakes(_ i: Int, _ proposed: String, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        let typed = context.a[i].lower, previous = context.wordBack(i)
        guard isPastForm(proposed), !isPastForm(typed), Lexicon.shared.inBothDictionaries(typed + "ly") else { return false }
        let next = context.a[i].trail.isEmpty ? context.word(i + 1) : ""
        if ["at", "about"].contains(next) { return true }
        // "it was mad in Italy", "the cake i mad was good": what is made stands in front
        if data.beForms.contains(previous) || data.participleCallers.contains(previous) || data.determiners.contains(context.wordBack(i, 3)) { return false }
        if proposed == "said" {
            return !data.wordsASubjectStartsWith.contains(next) && !["there", "yes", "no", "hi", "hello", "sorry", "thanks", "something", "nothing", "anything"].contains(next)
        }
        if data.determiners.contains(next) && next != "that" || data.objectPronouns.contains(next) || data.possessives.contains(next) || data.numberWords.contains(next)
            || ["it", "sure", "up", "many", "everyone", "everybody"].contains(next) || next.hasSuffix("thing")
            || next == "so" && ["many", "much"].contains(context.word(i + 2)) { return false }
        // "she mad dinner", and not "she mad now", "he mad bro", "he mad cause i forgot"
        return next.isEmpty || ["cause", "cos", "coz", "bc"].contains(next) || data.notANoun.contains(next) || data.clauseOpeners.contains(next) || data.whenItIsDone.contains(next)
            || data.placeWords.contains(next) || data.wordsForPeople.contains(next) || data.shortForms.contains(next) || data.afterAContraction.contains(next)
            || next.hasSuffix("ly") || !Lexicon.shared.inBothDictionaries(next)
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

    /// "its" and "it's", "were" and "we're" where the common rules could not tell. The other
    /// reading must not be plain to see.
    private static func contractionMayStand(typed: String, proposed: String, at i: Int, _ context: Context) -> Bool {
        let next = context.a[i].trail.isEmpty ? context.word(i + 1) : ""
        guard !next.isEmpty else { return false }
        switch proposed {
        case "it's": return itsReading(at: i, context) == .cannotTell
        case "its":
            // "It's one of ours"
            return itsReading(at: i, context) == .cannotTell && !GrammarGuardData.notANoun.contains(next) && !GrammarGuardData.numberWords.contains(next)
        case "we're":
            // "Were unable to come", and not "were you there", "were it not for the rain"
            return context.opensAClause(i) && GrammarGuardData.afterWeAre.contains(next)
        case "let's":
            // "Lets just go", and not "lets in a lot of light", "lets himself in"
            return context.opensAClause(i) && GrammarGuardData.afterLetUs.contains(next)
        case "i'd":
            // "id card"
            return context.opensAClause(i) && !GrammarGuardData.wordsASubjectStartsWith.contains(next)
        default: return false
        }
    }

    /// Both are everyday words, and either may stand nearly anywhere: "I prefer series to films", "he
    /// plays serious roles". So the sentence has to show that the other one was meant.
    private static func seriousOrSeriesFits(typed: String, proposed: String, at i: Int, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        let next = context.a[i].trail.isEmpty ? context.word(i + 1) : ""
        let previous = context.wordBack(i), before = context.wordBack(i, 2)
        switch (typed, proposed) {
        case ("series", "serious"):
            // "a series of", "episode one of series two"
            guard next != "of", !(i + 1 < context.a.count && context.a[i + 1].core.contains(where: \.isNumber)), !data.numberWords.contains(next) else { return false }
            // "a series mistake", "a series billing error": what follows is a thing that is serious
            if !data.beforeSeriesOnly.contains(previous), data.thingsThatAreSerious.contains(next)
                || ["a", "this"].contains(previous) && data.thingsThatAreSerious.contains(context.word(i + 2)) && context.a[i + 1].trail.isEmpty { return true }
            if ["something", "anything", "nothing"].contains(previous) { return true }
            // Behind a word that says how somebody or something is: "very series", "it got series
            // quickly", "are you series?". Not "are series still a thing?" and "is this series good?"
            let isSaid = { (word: String) in data.beForms.contains(word) || data.saysHowItIs.contains(word) || word == "not" }
            let endsThere = next.isEmpty || data.notANoun.contains(next) || ["enough", "again", "fast"].contains(next) || next.hasSuffix("ly")
            if ["very", "quite", "extremely"].contains(previous) { return true }
            if ["so", "too", "really", "pretty", "dead", "deadly", "equally"].contains(previous) { return endsThere }
            if ["more", "less", "most"].contains(previous) { return isSaid(before) }
            if ["you", "they", "we", "he", "she"].contains(previous) { return data.beForms.contains(before) && next.isEmpty }
            guard isSaid(previous), !(data.beForms.contains(previous) && context.isSentenceStart(i - 1)), !["these", "those"].contains(before) else { return false }
            return endsThere
        case ("serious", "series"):
            let isAThing = data.beforeSeries.contains(previous)
            // "a serious of", "the second serious of"; not "the most serious of them", "he is serious of mind"
            if next == "of" { return isAThing || data.determiners.contains(previous) }
            // "the new serious starts on Friday", "her favorite serious." and not "the whole serious business"
            let goesOn = next.isEmpty || data.beForms.contains(next) || data.modals.contains(next) || data.whatASeriesDoes.contains(next) || isPastForm(next)
                || data.placeWords.contains(next) || ["about", "that", "which", "to"].contains(next)
            if isAThing { return goesOn }
            // "is it this serious?", "in a serious" (still being typed), "a serious with", "this serious in a week"
            return ["a", "this", "that", "my", "her", "his", "our", "their", "your", "which"].contains(previous) && !next.isEmpty && goesOn
                && !["with", "in", "for", "to"].contains(next)
        default:
            return false
        }
    }

    /// The other small word is called for by a word beside it. Without that every exchange reads well
    /// and says something else: "read by my son" and "read to my son", "in time" and "on time".
    private static func smallWordFits(typed: String, proposed: String, at i: Int, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        guard context.a[i].trail.isEmpty, i + 1 < context.a.count, context.a[i + 1].lead.isEmpty else { return false }
        let next = context.word(i + 1), previous = context.wordBack(i), before = context.wordBack(i, 2)
        let behind = context.a[i + 1].core

        // "arrived to" -> "arrived at": the verb or adjective in front takes one word and no other
        if let its = data.placeWordCalledForBy[previous], its.typed.contains(typed) { return proposed == its.right }

        switch (typed, proposed) {
        // Before a day, a month, a year, a time of the clock
        case ("in", "on"), ("at", "on"):
            return data.weekdays.contains(next)
        case ("on", "in"), ("at", "in"):
            if data.months.contains(next) { return !(i + 2 < context.a.count && context.a[i + 1].trail.isEmpty && context.a[i + 2].core.contains(where: \.isNumber)) }
            // "in 2019", and "on 1200 watts"
            return behind.count == 4 && behind.allSatisfy(\.isNumber) && ["18", "19", "20"].contains(behind.prefix(2))
        case ("on", "at"), ("in", "at"):
            return behind.first?.isNumber == true && behind.contains(":") || next == "midnight" || next == "noon"

        // Beside one another on the keyboard, or one letter off
        case ("it", "is"), ("if", "is"), ("in", "is"):
            // "The shop it open", "My branch if ready": a subject in front, and no verb in the clause yet
            let isItself = data.singularSubjects.contains(previous)
            guard isItself || !data.notANoun.contains(previous) && (data.determiners.contains(before) || data.determiners.contains(context.wordBack(i, 3))),
                  typed == "it" || !data.wordsASubjectStartsWith.contains(next),
                  // "the shop in town", and "the shop in open"
                  typed != "in" || data.saysHowAThingIs.contains(next)
            else { return false }
            return !hasAVerbOfItsOwn(context.sentenceStart(of: i)...context.sentenceEnd(of: i), butNot: i, context)
        case ("it", "if"):
            // "Call me it the bus is late"
            return data.wordsASubjectStartsWith.contains(next) && !couldBeABaseVerb(previous) && !isPastForm(previous) && !data.beForms.contains(previous)
                && !data.modals.contains(previous) && !previous.isEmpty && context.sentenceEnd(of: i) - i >= 3
        case ("it", "in"):
            // "The keys are it the drawer"
            return data.beForms.contains(previous) && data.determiners.contains(next) && !context.isSentenceStart(i - 1)
        case ("or", "of"), ("if", "of"):
            // "a member or the club", "take care or the bill"
            return data.beforeOf.contains(previous) && data.determiners.contains(next)
        case ("of", "or"):
            // "call me of send a text"
            return data.plainVerbs.contains(next)
        default:
            return false
        }
    }

    private static func hasAVerbOfItsOwn(_ stretch: ClosedRange<Int>, butNot i: Int, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        return stretch.contains { k in
            guard k != i else { return false }
            let word = context.word(k)
            return data.beForms.contains(word) || data.modals.contains(word) || ["has", "have", "had", "does", "do", "did"].contains(word)
                || isPastForm(word) || data.plainVerbs.contains(word)
        }
    }

    /// "smooth" and "smoothly", "happy" and "happily": one says what something is, the other how it
    /// is done. Not "hard" and "hardly", which are two words.
    static func sayHowAndWhat(_ one: String, _ other: String) -> Bool {
        let (short, long) = other.hasSuffix("ly") ? (one, other) : (other, one)
        guard short.count >= 4, long.hasSuffix("ly"), !GrammarGuardData.withLyAnotherWord.contains(short) else { return false }
        var forms = [short + "ly"]
        if short.hasSuffix("y") { forms.append(String(short.dropLast()) + "ily") }
        if short.hasSuffix("le") { forms.append(String(short.dropLast()) + "y") }
        if short.hasSuffix("ic") { forms.append(short + "ally") }
        return forms.contains(long) && Lexicon.shared.inBothDictionaries(short) && Lexicon.shared.inBothDictionaries(long)
    }

    /// "went smooth" -> "went smoothly": how something is done, behind the verb that says what is done.
    /// "He died happy", "he plays serious roles" and "it looks clear" say what somebody or something is.
    /// The other way round: "a clearly sign", "it was not very clearly".
    private static func howFits(typed: String, proposed: String, at i: Int, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        let next = context.a[i].trail.isEmpty ? context.word(i + 1) : ""
        var k = i
        while ["very", "so", "too", "more", "most", "really", "quite", "less", "not"].contains(context.wordBack(k)) { k = context.indexBack(k, 1) }
        let verb = context.wordBack(k)
        if proposed.hasSuffix("ly") {
            guard next.isEmpty || data.notANoun.contains(next) || data.placeWords.contains(next) || data.clauseOpeners.contains(next)
                || data.whenItIsDone.contains(next)
            else { return false }
            if ["go", "goes", "went", "going", "gone"].contains(verb) { return typed == "smooth" || typed == "quick" }
            // "kept the room quiet": the word in front is a thing, and the thing is quiet
            return !data.determiners.contains(context.wordBack(k, 2)) && !["home", "back"].contains(verb) && !data.beForms.contains(verb) && !data.saysHowItIs.contains(verb) && !data.leavesSomebodySomehow.contains(verb)
                && (isPastForm(verb) || couldBeABaseVerb(verb) || verb.hasSuffix("s") && couldBeABaseVerb(String(verb.dropLast())))
        }
        if k == i { return data.determiners.contains(verb) && !next.isEmpty && !data.notANoun.contains(next) && !isPastForm(next) && !isIngForm(next) }
        return (data.beForms.contains(verb) || data.saysHowItIs.contains(verb)) && (next.isEmpty || data.notANoun.contains(next))
    }

    /// "my sisters wedding" -> "my sister's wedding": a noun stands behind it, and where that
    /// noun could be a verb ("the dogs bowl over everyone") the clause has a verb of its own.
    private static func saysWhoseItIs(_ i: Int, _ proposed: String, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        let token = context.a[i], typed = token.lower
        guard typed.count >= 4, typed.hasSuffix("s"), !typed.hasSuffix("ss"), proposed == typed.dropLast() + "'s",
              token.trail.isEmpty, i + 1 < context.a.count, context.a[i + 1].lead.isEmpty
        else { return false }
        // "My savings account", "the farmers market"
        guard !data.standsWithAnSBeforeANoun.contains(typed) else { return false }
        // "Woods house", "the williams house": a family
        if token.core != typed, Lexicon.shared.isKnown(typed), !data.peopleOfAFamily.contains(String(typed.dropLast())) { return false }
        if Lexicon.shared.inDictionary(capitalisingFirstLetter(typed)), !Lexicon.shared.inDictionary(typed) { return false }
        let next = context.word(i + 1)
        guard next.count >= 3, !data.notANoun.contains(next), !data.beForms.contains(next),
              !data.clauseOpeners.contains(next), !data.adverbsBetween.contains(next), !data.placeWords.contains(next),
              !next.hasSuffix("ly"), !isPastForm(next), Lexicon.shared.isKnown(next)
        else { return false }
        // "three teachers", "both teams", "all drivers"
        for k in 1...2 {
            let counter = context.wordBack(i, k)
            if data.pluralQuantifiers.contains(counter) || ["all", "most", "some", "these", "those"].contains(counter) { return false }
            let at = context.indexBack(i, k)
            if at >= 0, context.a[at].core.contains(where: \.isNumber) { return false }
        }
        guard couldBeABaseVerb(next) else { return true }
        let clause = context.clause(around: i)
        guard i + 2 <= clause.upperBound else { return true }
        return ((i + 2)...clause.upperBound).contains { k in
            let word = context.word(k)
            return data.beForms.contains(word) || data.modals.contains(word) || ["has", "had", "does", "did", "says"].contains(word)
                || isPastForm(word)
        }
    }

    /// "This weeks numbers", "that guys dog": the check above knows no word for a time or a person it is not sure of,
    /// but behind "this" and "that" stands no plural.
    private static func isOfThisOrThat(_ i: Int, _ proposed: String, _ context: Context) -> Bool {
        let typed = context.a[i].lower
        return ["this", "that"].contains(context.wordBack(i)) && typed.hasSuffix("s") && proposed == typed.dropLast() + "'s" && lacksOnlyItsApostrophe(i, context)
    }

    /// "I use to live there", "and we use to go every year": the clause starts with who it was, and "to" has its verb.
    private static func isWhatSomebodyDid(_ i: Int, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        guard context.a[i].trail.isEmpty, context.word(i + 1) == "to", couldBeABaseVerb(context.word(i + 2)), data.subjectPronouns.contains(context.wordBack(i)) || context.wordBack(i) == "you" else { return false }
        let who = i - 1
        return who == context.sentenceStart(of: i) || context.a[who - 1].trail.contains(",")
            || ["and", "but", "because", "cause", "cuz", "since"].contains(context.word(who - 1))
    }

    /// "I'm so exited", "we are exited about the trip". Not "I exited the app", "the process was exited".
    private static func isHowSomebodyFeels(_ i: Int, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        let previous = context.wordBack(i), next = context.a[i].trail.isEmpty ? context.word(i + 1) : ""
        if data.howMuchItIsFelt.contains(previous) { return next.isEmpty || ["about", "for", "to", "that", "and", "when", "because", "with"].contains(next) }
        return (["i'm", "im", "we're", "they're", "she's", "he's", "you're"].contains(previous) || data.beForms.contains(previous) && isSomebody(context.wordBack(i, 2), in: context.wordBack(i, 3)))
            && ["about", "for", "to"].contains(next)
    }

    // MARK: An apostrophe the model left out

    /// The words of `text` that are written with an apostrophe and stand there without, each once.
    static func wordsWithoutTheirApostrophe(in text: String) -> Set<String> {
        let data = GrammarGuardData.self
        return Set(tokenize(text).prefix(mostWordsOfAText).filter {
            data.contractionsWithoutApostrophe[$0.lower] != nil && ($0.lower == "lets" || !data.contractionsThatAreWords.contains($0.lower))
        }.map(\.core))
    }

    /// `reply` with the apostrophes that were left out in the text and are missing still: those the typo fixer is
    /// sure of (`fixes`, what it makes of the words of the text: "cant", "im", "wheres"), and "lets" where a
    /// sentence opens with it and a verb follows. The check has the last word on each of them.
    static func withApostrophesLeftOut(of reply: String, fixes: [String: String]) -> String {
        guard !fixes.isEmpty else { return reply }
        let data = GrammarGuardData.self
        let tokens = tokenize(reply)
        var text = "", changed = false
        for (k, token) in tokens.enumerated() {
            var core = token.core
            let next = token.trail.isEmpty && k + 1 < tokens.count ? tokens[k + 1].lower : ""
            let after = !next.isEmpty && tokens[k + 1].trail.isEmpty && k + 2 < tokens.count ? tokens[k + 2].lower : ""
            if let meant = data.contractionsWithoutApostrophe[token.lower], let fixed = fixes[token.core], straightened(fixed).lowercased() == meant,
               // "youre" is "your" as well: only where no noun follows
               token.lower != "youre" || data.afterAContraction.contains(next) || data.saysHowAThingIs.contains(next) || isIngForm(next)
            {
                // The typo fixer saw the word alone and took it for the start of a sentence
                core = meant.hasPrefix("i'") ? capitalisingFirstLetter(meant) : matchingCapitals(of: token.core, in: meant)
            } else if token.lower == "lets", fixes[token.core] != nil,
                      // "lets grab a coffee", and not "lets staff swap shifts"
                      data.plainVerbs.contains(next) || data.afterLetUs.contains(next)
                        || couldBeABaseVerb(next) && (after.isEmpty || data.determiners.contains(after) || data.timeAdverbs.contains(after) || ["it", "out", "up", "off"].contains(after)),
                      k == 0 || tokens[k - 1].trail.contains(where: { ".!?,:;".contains($0) }) || token.gap.contains(where: \.isNewline)
                        || data.beforeLetUs.contains(tokens[k - 1].lower)
            {
                // "ok lets go", and not "he grabs it and lets go"
                core = matchingCapitals(of: token.core, in: "let's")
            }
            changed = changed || core != token.core
            text += token.gap + token.lead + core + token.trail
        }
        return changed ? text : reply
    }

    // MARK: A space that is missing

    /// "waitfor" -> "wait for". One of the two is a small word that names of machines, firms and
    /// projects are not made of: "buildbox" and "newbranch" stay, whatever a model makes of them.
    static func spaceIsMissing(_ i: Int, _ j: Int, _ context: Context) -> Bool {
        guard context.kinds.contains(.missingSpace) else { return false }
        let data = GrammarGuardData.self
        let from = context.a[i], first = context.b[j], second = context.b[j + 1]
        guard first.trail.isEmpty, second.lead.isEmpty, from.lower == first.lower + second.lower,
              from.core == from.lower || context.isSentenceStart(i),
              data.smallWordsRunTogether.contains(first.lower) || data.smallWordsRunTogether.contains(second.lower),
              first.lower.count >= 2 || first.lower == "a" || first.lower == "i",
              second.lower.count >= 2 || second.lower == "a",
              // "Iindoor" is "Indoor"
              first.lower.count >= 2 || second.lower.first != from.lower.first,
              !context.standsMoreThanOnce(from.lower),
              !hasTheLookOfAName(from.lower, first.lower, second.lower, isBeforeANumber: context.a[min(i + 1, context.a.count - 1)].core.first?.isNumber == true),
              // "theforge" is a name, "linesof" and "withthe" are not
              data.neverTheEndOfAName.contains(second.lower) || !context.speaksOfNamedThings(around: i),
              !Lexicon.shared.isKnown(from.lower), !Lexicon.shared.inDictionary(capitalisingFirstLetter(from.lower)),
              // "allready" is "already" and "cutof" is "cutoff": a doubled letter, not two words
              !(first.lower == "all" && Lexicon.shared.isKnown("al" + second.lower)),
              !Lexicon.shared.isKnown(from.lower + String(from.lower.suffix(1)))
        else { return false }
        return [first.lower, second.lower].allSatisfy { $0 == "a" || $0 == "i" || Lexicon.shared.inBothDictionaries($0) }
    }

    /// "mychart", "iphone", "itai", "catsat": what is written as one word because it is one, or was
    /// two others.
    private static func hasTheLookOfAName(_ word: String, _ first: String, _ second: String, isBeforeANumber: Bool) -> Bool {
        let data = GrammarGuardData.self
        if data.namesThatRunTogether.contains(word) { return true }
        // "ithink" is "I think", "ipad" is not "I pad"
        if first == "i", !data.smallWordsRunTogether.contains(second), !data.plainVerbs.contains(second), !data.behindTheWordI.contains(second) { return true }
        // Two letters are a word of their own only when it is a small one everybody uses: "is itai in"
        for half in [first, second] where half.count == 2 && !data.smallWordsRunTogether.contains(half) && !data.wordsOfTwoLetters.contains(half) { return true }
        // "catsat" is "cat sat" as well as "cats at"
        guard min(first.count, second.count) == 2, !(data.smallWordsRunTogether.contains(first) && data.smallWordsRunTogether.contains(second)),
              !(second == "at" && isBeforeANumber)
        else { return false }
        return word.indices.dropFirst(3).dropLast(2).contains { cut in
            let one = String(word[..<cut]), two = String(word[cut...])
            return EverydayWords.contain(one) && EverydayWords.contain(two)
        }
    }

    /// "did-we" -> "did we": two words with a hyphen that joins nothing. The line-up sees one half
    /// replaced and the other added; the two steps are one change. A hyphen is also how things are
    /// named, and "my-app", "the-lab" and "our-docs" say so: only behind or in front of a word no
    /// name ends or begins with.
    static func judgeNeedlessHyphen(_ first: Step, _ second: Step, _ context: Context) -> Piece? {
        guard context.kinds.contains(.missingSpace) else { return nil }
        let i: Int, j: Int
        switch (first, second) {
        case (.change(let x, let y), .add(let added, let before)) where added == y + 1 && before == x + 1: (i, j) = (x, y)
        case (.add(let added, let before), .change(let x, let y)) where before == x && y == added + 1: (i, j) = (x, added)
        default: return nil
        }
        let typed = context.a[i], one = context.b[j], two = context.b[j + 1]
        guard typed.lower == one.lower + "-" + two.lower, one.trail.isEmpty, two.lead.isEmpty, !context.isProtected(typed),
              isPlainWord(one.core), isPlainWord(two.core), typed.core == typed.lower || context.isSentenceStart(i),
              GrammarGuardData.noNameEndsWith.contains(two.lower) || GrammarGuardData.noNameBeginsWith.contains(one.lower)
                || two.lower == "you" && GrammarGuardData.smallWordsRunTogether.contains(one.lower),
              // "a has-been", "the did-we list"
              !GrammarGuardData.determiners.contains(context.wordBack(i)),
              Lexicon.shared.isKnown(one.lower), Lexicon.shared.isKnown(two.lower)
        else { return nil }
        var piece = Piece(gap: typed.gap, original: typed.text, repaired: typed.text, index: i)
        piece.repaired = typed.lead + matchingCapitals(of: typed.core, in: one.lower) + " " + two.lower + typed.trail
        piece.isRepair = true
        piece.changes = [Change(from: typed.core, to: one.core + " " + two.core, kept: true, reason: .split)]
        return piece
    }

    /// `fixed` (what the typo fixer made of `original`) with those words as they were typed that
    /// may be two words without their space: "oftea", which the fixer took for "often". And a misspelt day
    /// it put a hyphen into: "wens-day".
    static func leavingRunTogetherWords(of original: String, in fixed: String) -> String {
        guard original != fixed else { return fixed }
        let typed = original.split(whereSeparator: \.isWhitespace)
        let now = fixed.split(whereSeparator: \.isWhitespace)
        guard typed.count == now.count else { return fixed }
        var result = "", place = fixed.startIndex
        for (was, isNow) in zip(typed, now) {
            result += fixed[place..<isNow.startIndex]
            result += was.lowercased() != isNow.lowercased() && !FastTypoCorrector.isSettled(core(of: was), as: core(of: isNow)) && (mayBeTwoWords(core(of: was)) || isNow.contains("-") && isAMisspeltDay(core(of: was))) ? was : isNow
            place = isNow.endIndex
        }
        return result + fixed[place...]
    }

    /// The model's `reply` to `original` with the misspellings that have one meaning in every sentence put right the
    /// one way they can be: "ofline" is "offline", and neither "online" nor "of line".
    static func withSettledWords(in reply: String, for original: String) -> String {
        let typed = original.split(whereSeparator: \.isWhitespace), now = reply.split(whereSeparator: \.isWhitespace)
        guard typed.count == now.count else { return reply }
        var result = "", place = reply.startIndex
        for (was, isNow) in zip(typed, now) {
            result += reply[place..<isNow.startIndex]
            place = isNow.endIndex
            let word = core(of: was)
            guard let meant = FastTypoCorrector.settledMeaning(of: word), core(of: isNow) != meant,
                  let first = isNow.firstIndex(where: \.isLetter), let last = isNow.lastIndex(where: \.isLetter)
            else {
                result += isNow
                continue
            }
            result += isNow[..<first] + matchingCapitals(of: String(isNow[first...last]), in: meant) + isNow[isNow.index(after: last)...]
        }
        return result + reply[place...]
    }

    private static func core(of word: Substring) -> String {
        String(word.lowercased().drop { !$0.isLetter }.reversed().drop { !$0.isLetter }.reversed())
    }

    /// Two words the dictionary knows, one of them a small one, and nothing between them.
    static func mayBeTwoWords(_ word: String) -> Bool {
        if word == "noone" { return true }
        guard isPlainWord(word), !word.contains("'"), !word.contains("-"), !Lexicon.shared.isKnown(word) else { return false }
        // Two letters and more on both sides
        return word.indices.dropFirst(2).dropLast().contains { cut in
            let first = String(word[..<cut]), second = String(word[cut...])
            guard GrammarGuardData.smallWordsRunTogether.contains(first) || GrammarGuardData.smallWordsRunTogether.contains(second)
            else { return false }
            return Lexicon.shared.inBothDictionaries(first) && Lexicon.shared.inBothDictionaries(second)
        }
    }

    // MARK: A word that stands twice

    /// "at at the end": a small word typed twice. Nearly every small word can stand twice by right, where
    /// one phrase closes with it and the next one opens: "the show is on on Friday", "the money he
    /// has has to last", "I saw this this morning". Taking one out leaves a sentence that says
    /// something else. So one is taken out only where the words in front leave no room for two.
    /// `first` is the first of the two; nothing stands between them.
    static func standsTwiceByMistake(from first: Int, _ context: Context) -> Bool {
        guard context.kinds.contains(.doubledWord) else { return false }
        let data = GrammarGuardData.self
        let a = context.a, word = a[first].lower
        guard data.wordsDoubledByMistakeToo.contains(word) else { return false }
        // Three times is no slip
        if first > 0 && a[first - 1].lower == word || first + 2 < a.count && a[first + 2].lower == word { return false }
        // "Will Will be there?", "Will will come": somebody's name
        if word != "i", a[first + 1].core != word || a[first].core != word && (!context.isSentenceStart(first) || word == "will") { return false }

        let start = context.sentenceStart(of: first)
        let opens = first == start || !a[first - 1].trail.isEmpty
        let next = a[first + 1].trail.isEmpty ? context.word(first + 2) : ""
        let previous = opens ? "" : context.word(first - 1)

        switch word {
        case "it":
            // "Once you know it it is easy" and "the way I see it it will do": only where the first
            // opens the clause ("and it it rained"), or a word of place takes the second ("pick it it up")
            if opens || data.opensAClauseWithoutAVerb.contains(previous) { return !next.isEmpty }
            return data.placeWords.contains(next) || ["until", "to", "again", "before", "after"].contains(next)
        case "this":
            return first == start && !next.isEmpty && !data.whenItIsDone.contains(next)
        case "can":
            // "can can the tomatoes": the second one is what is done
            return data.questionSubjects.contains(next)
        case "when":
            return opens || data.leadIns.contains(previous)
        case "is", "are", "was", "were", "has", "have", "will", "would", "should", "could":
            // "The soup is is ready", and not "what it is is", "the best there was was", "those who could could",
            // "I could could I not?"
            return (opens || !data.questionSubjects.contains(next)) && !aClauseHangsOnANoun(between: start, and: first, context)
                && !(start..<first).contains { data.opensAClauseThatIsASubject.contains(context.word($0)) }
        case "in", "on", "at", "by", "with", "from", "about":
            return opens || !closesAPhrase(first, next: next, context)
        default:
            return true
        }
    }

    /// "the money he has", "everyone I have", "the best there was", "the shop Mira works at": behind a
    /// noun a clause of its own begins with no word to show it, and closes in the middle of the sentence.
    private static func aClauseHangsOnANoun(between start: Int, and end: Int, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        guard start + 1 < end else { return false }
        func isANoun(_ k: Int) -> Bool {
            let word = context.word(k)
            if k == start || ["everything", "everyone", "anything", "something", "nothing", "all", "one", "ones"].contains(word) { return true }
            if data.notANoun.contains(word) { return false }
            return data.determiners.contains(context.word(k - 1))
                || k - 2 >= start && data.determiners.contains(context.word(k - 2)) && !isPastForm(word) && !data.plainVerbs.contains(word)
        }
        return ((start + 1)..<end).contains { k in
            guard context.a[k - 1].trail.isEmpty, context.a[k].lead.isEmpty else { return false }
            let word = context.word(k), before = context.word(k - 1)
            if data.leadIns.contains(before) || data.clauseOpeners.contains(before) || data.timeAdverbs.contains(before) { return false }
            // "do you have", "is it", "can she"
            if data.verbsAQuestionStartsWith.contains(before) || data.beForms.contains(before) || data.modals.contains(before) { return false }
            if ["i", "he", "she", "we", "they", "there"].contains(word) { return true }
            // "tell you", "pay it", "for it": what something is done to; "the way it was", "as good as it is"
            if ["it", "you"].contains(word) { return k - 1 == start ? !couldBeABaseVerb(before) : isANoun(k - 1) || ["as", "than"].contains(before) }
            // "the desk Mira sits at", "the car my brother has"
            let isAName = context.a[k].core.first?.isUppercase == true && !word.hasPrefix("i'")
            return (isAName || data.determiners.contains(word)) && isANoun(k - 1)
        }
    }

    /// Token `first`, a word of place that stands twice, may close what stands in front of it:
    /// "the heating is on", "log in", "somewhere to sit in", "the school he teaches at".
    private static func closesAPhrase(_ first: Int, next: String, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        let word = context.a[first].lower, start = context.sentenceStart(of: first)
        let previous = context.word(first - 1), before = first - 2 >= start ? context.word(first - 2) : ""
        if data.determiners.contains(previous) || aClauseHangsOnANoun(between: start, and: first, context)
            || (start..<first).contains(where: { data.asksOrRelates.contains(context.word($0)) })
            // "something to look at at night"
            || before == "to" && (data.plainVerbs.contains(previous) || couldBeABaseVerb(previous))
        {
            return true
        }
        if ["at", "with", "from"].contains(word) || word == "about" && data.takesAbout.contains(previous) { return false }
        // "grew up in"
        if ["up", "out", "down", "over", "back"].contains(previous) { return true }
        // In, on, by and about also belong to verbs ("switched the lamp on"), and to "be" ("is he in?")
        if data.beForms.contains(previous) || previous.hasSuffix("'s") || data.beForms.contains(context.word(start))
            || (max(start, first - 5)..<first).contains(where: { data.verbsWithAPlaceWord.contains(context.word($0)) })
        {
            return true
        }
        if next == "case" { return false }
        if word == "by" { return !(data.weekdays.contains(next) || first + 2 < context.a.count && context.a[first + 2].core.contains(where: \.isNumber)) }
        if data.takesAPlaceBehindIt.contains(previous) || !isPlainWord(context.a[first - 1].core) { return false }
        // "see you on on Monday", "a hole in in the wall", "two shops in in town"
        if data.objectPronouns.contains(previous) || ["it", "you"].contains(previous) { return !data.takesAnObjectAndNoPlaceWord.contains(before) }
        return !(data.articles.contains(before) || data.possessives.contains(before) || data.pluralQuantifiers.contains(before))
    }

    // MARK: Capitals

    /// A small letter at the start of a sentence that the writer closed with a mark: whoever sets
    /// the full stop meant the capital too. A line without one is a way of writing. Token `i` opens a sentence.
    static func sentenceWantsItsCapital(_ i: Int, _ context: Context) -> Bool {
        guard context.kinds.contains(.sentenceCapital) else { return false }
        let end = context.sentenceEnd(of: i)
        guard end - i >= 3, context.a[end].trail.contains(where: { ".!?".contains($0) }), context.a[i].lead.isEmpty,
              // "cat --help is broken."
              !context.isProtected(context.a[i + 1])
        else { return false }
        return Lexicon.shared.inDictionary(context.a[i].lower)
    }

    /// "in august", "since march": a month that is a word in small letters as well. The band marches
    /// too: "every march needs a drum", "in march formation", "after the last march".
    static func isAMonthHere(_ i: Int, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        guard context.kinds.contains(.properCapital), ["august", "march"].contains(context.a[i].lower) else { return false }
        let isANumber = { (k: Int) in k >= 0 && k < context.a.count && context.a[k].core.first?.isNumber == true }
        let next = context.a[i].trail.isEmpty ? context.word(i + 1) : ""
        if context.a[i].trail.isEmpty, isANumber(i + 1) { return true }
        guard next.isEmpty || data.notANoun.contains(next) || data.clauseOpeners.contains(next) || data.whenItIsDone.contains(next) else { return false }
        return isANumber(i - 1) && context.a[i - 1].trail.isEmpty
            || (context.a[i].lower == "march" ? data.beforeTheMonthOfMarch : data.beforeAMonth).contains(context.wordBack(i))
    }

    // MARK: What the common rules let through and a measured model gets wrong

    /// A change that is refused although the common rules would let it through: the mistakes the
    /// measured models were seen to make. Only asked for a measured model.
    static func isBetterLeft(_ i: Int, _ proposed: String, _ reason: Reason, _ context: Context) -> Bool {
        // "a realy good dentist", "is the shop onlien": nobody is called that, and there is nothing to weigh
        if FastTypoCorrector.isSettled(context.a[i].lower, as: proposed) { return false }
        return swapsTheWordBeingTyped(i, proposed, reason, context) || isTakenForAnother(i, context) || mayBeANameNobodyKnows(i, proposed, reason, context)
            || isAPieceOfABrokenWord(i, context) || isHalfOfWhatWasTyped(i, proposed, context) || turnsAVerbIntoAnother(i, proposed, context) || lacksItsNoun(i, proposed, reason, context)
            || isSomebodyNamed(i, proposed, reason, context) || isHeldByItsHyphen(i, proposed, reason, context)
            || reason == .spelling && leavesTheArticleAlone(i, proposed, context) || isWhatIsTalkedAbout(i, proposed, context)
            || isAShortNameTypedSmall(i, proposed, context) || isACompoundOfItsOwn(i, proposed, context) || isAnotherVerbThan(i, proposed, context) || isTheWrongArticle(proposed, context)
    }

    /// "wir gehen heute in die stadt" -> "wir gehen haute in die stadt": where the words that stay
    /// as they were typed are strange to the dictionary, two and more of them and no fewer than
    /// were repaired, the sentence is in another language, and what looks like a repair is none.
    static func withdrawRepairsAmongUnknownWords(_ pieces: inout [Piece], _ context: Context) {
        guard !context.kinds.isEmpty else { return }
        func isStrange(_ piece: Piece) -> Bool {
            guard !piece.isRepair, let i = piece.index else { return false }
            let token = context.a[i]
            return token.core.count >= 2 && isPlainWord(token.core) && !context.isProtected(token)
                && (token.core == token.lower || context.isSentenceStart(i))
                && !Lexicon.shared.isKnown(token.lower) && !Lexicon.shared.inDictionary(capitalisingFirstLetter(token.lower))
                && !GrammarGuardData.shortForms.contains(token.lower)
        }
        let sentences = Dictionary(grouping: pieces.indices.filter { pieces[$0].index != nil }) { context.sentenceStart(of: pieces[$0].index!) }
        for places in sentences.values {
            let repairs = places.filter { pieces[$0].isRepair }
            guard !repairs.isEmpty else { continue }
            let strange = places.filter { isStrange(pieces[$0]) }.count
            // "ni idea de eso, luego te digo": five words and more, and not one small English one
            let isEnglish = places.count < 5 || places.contains {
                !pieces[$0].isRepair && GrammarGuardData.smallWordsRunTogether.contains(context.a[pieces[$0].index!].lower)
            }
            if strange >= (isEnglish ? max(2, repairs.count) : 1) {
                for place in repairs { pieces[place].withdraw(.foreignWords) }
            }
        }
    }

    /// The very last word of a text without a closing mark may still be being typed, and what decides
    /// about it is still to come: a model likes to finish it ("the comp" -> "the computer"), and
    /// makes "weather" of "I wonder whether". One missing letter, or an ending the words before
    /// it call for ("twenty dollar"), is a repair as it is for every model.
    private static func swapsTheWordBeingTyped(_ i: Int, _ proposed: String, _ reason: Reason, _ context: Context) -> Bool {
        let token = context.a[i]
        guard i == context.a.count - 1, token.trail.isEmpty, token.lower != proposed else { return false }
        // "a piece of advise", "take a deep breathe": a verb has no business there, finished or not
        if token.lower == "exited" && isHowSomebodyFeels(i, context) || GrammarGuardData.slipsForAnotherWord[token.lower] == proposed { return false }
        if GrammarGuardData.nounOfTheVerb[token.lower] == proposed, GrammarGuardData.standsBeforeANoun.contains(context.wordBack(i)) { return false }
        return reason != .wordForm && Lexicon.shared.isKnown(token.lower)
            || proposed.hasPrefix(token.lower) && proposed.count > token.lower.count + 1
    }

    /// "numpy", "arg", "kpi": the spell checker knows none of them, and has a likelier word for each,
    /// and the typo fixer may agree with the model about it. And "tha", which is "the" as often as "that".
    private static func isTakenForAnother(_ i: Int, _ context: Context) -> Bool {
        GrammarGuardData.technicalWords.contains(context.a[i].lower) || GrammarGuardData.shortForms.contains(context.a[i].lower)
            || GrammarGuardData.halfOfTwoWords.contains(context.a[i].lower)
    }

    /// "ask kat": the dictionary knows it with a capital, so it is somebody's name, and stays one also
    /// when the typo fixer made "at" of it before the model saw it. Letters that changed places are a slip.
    private static func isAShortNameTypedSmall(_ i: Int, _ proposed: String, _ context: Context) -> Bool {
        let token = context.a[i]
        return token.core == token.lower && token.lower != proposed && !proposed.contains("'") && !isSwap(token.lower, proposed)
            && !Lexicon.shared.isKnown(token.lower) && Lexicon.shared.inDictionary(capitalisingFirstLetter(token.lower))
    }

    /// "Its being late annoyed me", "its not knowing is the hard part", "its like has never been seen":
    /// what belongs to it is what the sentence is about, and its verb follows.
    static func isWhatIsTalkedAbout(_ i: Int, _ proposed: String, _ context: Context) -> Bool {
        guard context.a[i].lower == "its", proposed == "it's" || proposed == "it", context.opensAClause(i), context.a[i].trail.isEmpty else { return false }
        let place: Int
        switch context.word(i + 1) {
        case "being", "not": place = i + 3
        case "like": place = i + 2
        default: return false
        }
        // The sentence is not finished yet
        guard place < context.a.count, context.a[place - 1].trail.isEmpty else { return place >= context.a.count && context.a[context.a.count - 1].trail.isEmpty }
        let word = context.word(place)
        return GrammarGuardData.beForms.contains(word) || GrammarGuardData.modals.contains(word) || ["has", "had", "does", "did"].contains(word)
            || isPastForm(word)
    }

    /// "testrig", "familynas": two words of three letters and more written as one are what a thing is
    /// called. The model may take them apart, but a word two slips away is another word.
    private static func isACompoundOfItsOwn(_ i: Int, _ proposed: String, _ context: Context) -> Bool {
        let typed = context.a[i].lower
        guard isPlainWord(typed), !typed.contains("'"), !typed.contains("-"), !Lexicon.shared.isKnown(typed),
              FastTypoCorrector.damerauLevenshteinDistance(typed, proposed) > 1,
              // "wensday" is not made of "wens" and "day", nor "dosent" of "dose"
              !isADayMisspelt(typed, proposed),
              !(proposed.contains("'") && FastTypoCorrector.damerauLevenshteinDistance(typed, proposed.replacingOccurrences(of: "'", with: "")) == 1)
        else { return false }
        return typed.indices.dropFirst(3).dropLast(2).contains {
            Lexicon.shared.inBothDictionaries(String(typed[..<$0])) && Lexicon.shared.inBothDictionaries(String(typed[$0...]))
        }
    }

    /// "onur has the car" -> "our has the car", "we met onur at noon": a word that says whose or which
    /// needs its noun behind it. Whatever was meant, it was not that word.
    private static func lacksItsNoun(_ i: Int, _ proposed: String, _ reason: Reason, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        guard reason == .spelling, ["my", "your", "our", "their", "the", "a", "an", "every"].contains(proposed) || proposed == "her" && context.opensAClause(i) else { return false }
        let next = context.a[i].trail.isEmpty ? context.word(i + 1) : ""
        if next.isEmpty { return i + 1 < context.a.count || !context.a[i].trail.isEmpty }
        return data.beForms.contains(next) || data.modals.contains(next) || data.placeWords.contains(next) || ["has", "had", "does", "did", "says", "said"].contains(next)
            || ["yesterday", "today", "tomorrow", "tonight", "and", "or", "but", "because"].contains(next)
    }

    /// "ask daan or sanne", "thanks bence, that helps", "teun has the car", "we met joost at noon", "aitor and
    /// i": a word nobody knows where somebody is named is the name, small letter or not. A small word
    /// that every text is made of is meant all the same ("we met yoru cousin"), and so is a word that
    /// is plain to see through its slip ("tommorow works", `isAWordMisspelt`).
    private static func isSomebodyNamed(_ i: Int, _ proposed: String, _ reason: Reason, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        let token = context.a[i]
        guard reason == .spelling, token.core == token.lower, token.core.count >= 3, !isASmallWordForSure(proposed) else { return false }
        let next = token.trail.isEmpty ? context.word(i + 1) : "", previous = context.wordBack(i)
        if isAWordMisspelt(token.lower, proposed, before: next) { return false }
        if data.verbsWithAPerson.contains(previous) { return true }
        // "lunch with teun at noon": alone behind "with"
        if previous == "with", token.core.count <= 4, next.isEmpty || data.placeWords.contains(next) || ["and", "or"].contains(next) { return true }
        // "is it teun or his brother", "joost and her cousin"
        if ["and", "or"].contains(next), !data.determiners.contains(previous), data.possessives.contains(context.word(i + 2)),
           data.peopleOfAFamily.contains(context.word(i + 3)) || data.wordsForPeople.contains(context.word(i + 3)) { return true }
        // "aitor and i are late", "can aitor and i come", "it's for aitor and me"; and not "my borther and i",
        // "the soup was tasteles and i left", "it was so noisey and i left"
        let saysHowMuch = previous == "so" && (data.beForms.contains(context.wordBack(i, 2)) || data.saysHowItIs.contains(context.wordBack(i, 2)))
        if next == "and", ["i", "me"].contains(context.word(i + 2)), !saysHowMuch,
           context.opensAClause(i) || data.beforeANameAndI.contains(previous) || data.timeAdverbs.contains(previous)
            || data.verbsAQuestionStartsWith.contains(previous) && context.isSentenceStart(i - 1) { return true }
        // "did nadav call", "is teun your cousin"
        if data.verbsAQuestionStartsWith.contains(previous), context.isSentenceStart(i - 1), !next.isEmpty { return true }
        // "joost wants the window seat", and not "that tabel is wobbly"
        guard context.opensAClause(i), !saysHowMuch, !(previous == "that" && context.isSentenceStart(i - 1)) else { return false }
        return data.beForms.contains(next) || data.modals.contains(next) || data.whatNamesDo.contains(next) || isPastForm(next)
    }

    /// "tommorow works for me", "is dinenr ready", "ask custmers to wait": a misspelt word where a name could
    /// stand as well. Names come first, so what was typed has to be the word with one slip in it, from its
    /// first letter to its last ("fabrice" is not "fabric", nor "modesto" "modest"), and either too long
    /// for a chance likeness or a word that can stand there without an article: "bastion is late" is no sentence.
    private static func isAWordMisspelt(_ typed: String, _ proposed: String, before next: String) -> Bool {
        if isADayMisspelt(typed, proposed) { return true }
        // "Joost's bike" belongs to somebody, and so does whatever has an "'s"; "Tommorow's meeting" belongs to a day
        if typed.hasSuffix("'s"), proposed.hasSuffix("'s") { return isADayMisspelt(String(typed.dropLast(2)), String(proposed.dropLast(2))) }
        guard typed.count >= 5, !typed.contains("-"), !typed.contains("'"), !proposed.contains("'"), FastTypoCorrector.damerauLevenshteinDistance(typed, proposed) == 1,
              typed.first == proposed.first, typed.last == proposed.last || isSwap(typed, proposed)
        else { return false }
        // Two letters that changed places in a word of six and more make no name ("weekned")
        if typed.count >= 8 || typed.count >= 6 && isSwap(typed, proposed) { return true }
        if GrammarGuardData.standsWithoutAnArticle.contains(proposed) || isIngForm(proposed) { return true }
        // "studants are", and "petros is"
        return typed.count >= 6 && isPluralLooking(proposed) && !["is", "was", "has", "does", "and"].contains(next) && !next.hasSuffix("s")
    }

    /// "wensday", "tommorow", "febuary": the day or the month with letters missing, doubled or in another
    /// order. "sundar" and "augusto" have a letter that Sunday and August have not: somebody's name.
    private static func isADayMisspelt(_ typed: String, _ proposed: String) -> Bool {
        let data = GrammarGuardData.self
        guard typed.count >= 5, typed.first == proposed.first,
              data.weekdays.contains(proposed) || data.months.contains(proposed) || ["today", "tomorrow", "tonight", "yesterday"].contains(proposed)
        else { return false }
        return Set(typed).isSubset(of: proposed) || typed.last == proposed.last && Slip.cost(typed: typed, meant: proposed) <= Slip.oneSlip
    }

    private static func isAMisspeltDay(_ typed: String) -> Bool {
        !GrammarGuardData.weekdays.contains(typed) && GrammarGuardData.weekdays.contains { isADayMisspelt(typed, $0) }
    }

    private static func isASmallWordForSure(_ word: String) -> Bool {
        let data = GrammarGuardData.self
        return data.notANoun.contains(word) || data.possessives.contains(word) || data.wordsASentenceOpensWith.contains(word) || data.wordsForPeople.contains(word)
    }

    /// "erofs-utils": what is joined to a word no dictionary has, or to one of the trade, is part of a
    /// name, and so is a word two slips away from the one that was made of it.
    private static func isHeldByItsHyphen(_ i: Int, _ proposed: String, _ reason: Reason, _ context: Context) -> Bool {
        guard reason == .spelling else { return false }
        let typed = context.a[i].lower.split(separator: "-"), now = proposed.split(separator: "-")
        return typed.count > 1 && typed.count == now.count
            && zip(typed, now).contains {
                $0 == $1 ? !Lexicon.shared.inBothDictionaries(String($0)) || FastTypoCorrector.developerLexicon.contains(String($0))
                    : FastTypoCorrector.damerauLevenshteinDistance(String($0), String($1)) > 1
            }
    }

    /// "teached" is a form of "teach", if a wrong one: it becomes "taught" and never "reached".
    private static func isAnotherVerbThan(_ i: Int, _ proposed: String, _ context: Context) -> Bool {
        let typed = context.a[i].lower
        guard typed.hasSuffix("ed"), !Lexicon.shared.isKnown(typed) else { return false }
        let verb = String(typed.dropLast(2))
        // "tryed" is "tried"
        return couldBeABaseVerb(verb) && Lexicon.shared.inBothDictionaries(verb) && !proposed.hasPrefix(verb.prefix(min(3, verb.count - 1)))
            && Inflection.relations(from: typed, to: proposed).isEmpty
    }

    /// "Solveig is bringing the salad": the first word of a sentence always has its capital, and
    /// one the dictionary does not know may be somebody's name. It is repaired when one single
    /// slip explains it, and where it stands like a name ("... is", "..., can you", "...'s bike")
    /// only when it becomes a word that sentences open with.
    private static func mayBeANameNobodyKnows(_ i: Int, _ proposed: String, _ reason: Reason, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        let token = context.a[i]
        guard token.core.first?.isUppercase == true, token.lower != proposed, context.word(i) == token.lower,
              data.contractionsWithoutApostrophe[token.lower] == nil, !data.wordsASentenceOpensWith.contains(proposed)
        else { return false }
        if Lexicon.shared.isKnown(token.lower) {
            // "Elif" is a word to some dictionaries: one that becomes a different word counts too
            return reason == .nearWord && standsLikeAName(i, context)
        }
        // "Tommorow works for me."
        if isAWordMisspelt(token.lower, proposed, before: token.trail.isEmpty ? context.word(i + 1) : "") { return false }
        if FastTypoCorrector.damerauLevenshteinDistance(token.lower, proposed) > 1 { return true }
        if proposed.hasSuffix("ly") || token.trail.hasPrefix(",") && data.wordsBeforeAComma.contains(proposed) { return false }
        return standsLikeAName(i, context)
    }

    private static func standsLikeAName(_ i: Int, _ context: Context) -> Bool {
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

    /// "hasan", "toni ght": a capital would make a name of what is "has an" and "tonight".
    static func isNoNameHere(_ i: Int, _ context: Context) -> Bool {
        !context.kinds.isEmpty && (isAPieceOfABrokenWord(i, context) || isTwoSmallWords(context.a[i].lower))
    }

    private static func isTwoSmallWords(_ word: String) -> Bool {
        word.indices.dropFirst(2).contains {
            GrammarGuardData.smallWordsRunTogether.contains(String(word[..<$0])) && GrammarGuardData.smallWordsRunTogether.contains(String(word[$0...]))
        }
    }

    /// "ava ilable", "toni ght": one word with a space in it. Its pieces are not words to repair.
    private static func isAPieceOfABrokenWord(_ i: Int, _ context: Context) -> Bool {
        func together(_ x: Int, _ y: Int) -> Bool {
            guard x >= 0, y < context.a.count, context.a[x].trail.isEmpty, context.a[y].lead.isEmpty else { return false }
            let one = context.a[x].lower, two = context.a[y].lower
            guard two.count >= 2, isPlainWord(one), isPlainWord(two) else { return false }
            guard !Lexicon.shared.isKnown(one) || !Lexicon.shared.isKnown(two) else { return false }
            return Lexicon.shared.inBothDictionaries(one + two)
        }
        return together(i, i + 1) || together(i - 1, i)
    }

    /// "nextto" -> "next": two words without their space, and only one of them would be left.
    private static func isHalfOfWhatWasTyped(_ i: Int, _ proposed: String, _ context: Context) -> Bool {
        let typed = context.a[i].lower
        guard typed.count >= proposed.count + 2, !Lexicon.shared.isKnown(typed) else { return false }
        let rest = typed.hasPrefix(proposed) ? typed.dropFirst(proposed.count) : typed.hasSuffix(proposed) ? typed.dropLast(proposed.count) : ""
        return GrammarGuardData.smallWordsRunTogether.contains(String(rest))
    }

    /// "a alive broadcast" -> "an live broadcast": the article has to fit what follows it in the proposal.
    private static func isTheWrongArticle(_ proposed: String, _ context: Context) -> Bool {
        guard proposed == "a" || proposed == "an" else { return false }
        return zip(context.b, context.b.dropFirst()).contains {
            $0.lower == proposed && $0.trail.isEmpty && !$1.lower.isEmpty && startsWithVowelSound($1.lower) != (proposed == "an")
        }
    }

    /// "Advise me on it", "lay the blame on him": what stands behind the word shows that it is right.
    private static func turnsAVerbIntoAnother(_ i: Int, _ proposed: String, _ context: Context) -> Bool {
        let next = context.a[i].trail.isEmpty ? context.word(i + 1) : ""
        switch (context.a[i].lower, proposed) {
        case ("advise", "advice"): return GrammarGuardData.objectPronouns.contains(next)
        // "a piece of", and "peace and quiet"
        case ("peace", "piece"): return next != "of"
        case ("lay", "lie"): return GrammarGuardData.wordsASubjectStartsWith.contains(next)
        // "chose" is as likely
        case ("choose", "chooses"): return true
        // "Were ready meals cheaper then?"
        case ("were", "we're"): return context.a[context.sentenceEnd(of: i)].trail.contains("?")
        // "Moral support"
        case ("moral", "morale"): return !next.isEmpty && !GrammarGuardData.notANoun.contains(next)
        // "a led strip" is LED
        case ("led", "lead"): return ["strip", "strips", "light", "lights", "bulb", "bulbs", "lamp", "lamps", "screen", "display", "tv", "panel", "sign"].contains(next)
        // "a silver broach", and "to broach the subject"
        case ("broach", "brooch"): return !(1...2).contains { GrammarGuardData.determiners.contains(context.wordBack(i, $0)) }
        // "free rain" is "free rein"
        case ("rain", "reign"): return context.wordBack(i) == "free"
        default: return false
        }
    }
}

extension GrammarGuard.Context {
    func standsMoreThanOnce(_ word: String) -> Bool { a.lazy.filter { $0.lower == word }.prefix(2).count > 1 }

    /// The sentence speaks of a machine, a project, a login: a word nobody knows is its name.
    func speaksOfNamedThings(around index: Int) -> Bool {
        (sentenceStart(of: index)...sentenceEnd(of: index)).contains { GrammarGuardData.nameNamesFollow.contains(a[$0].lower) }
    }
}

extension GrammarGuard.Latitude {
    /// What a measured model may do beyond the common rules. Empty for every other model.
    ///
    /// Counted on 4,778 texts for development and 305 made-up sentences: texts in which a kind
    /// changes the offer, and in how many of them it brought the text nearer to a right one.
    ///   larger: oneSlip 141 of 141, missingSpace 122 of 122, doubledWord 70 of 70, sentenceCapital 52 of 52,
    ///           seriousOrSeries 51 of 51, soundAlike 50 of 50, smallWord 44 of 44, otherWord 19 of 19, whoseItIs 18 of 18,
    ///           howItIsDone 17 of 17, apostrophe 14 of 14, properCapital 3 of 3
    ///   small:  missingSpace 110 of 110, doubledWord 69 of 69, seriousOrSeries 52 of 52, soundAlike 39 of 39,
    ///           howItIsDone 20 of 20, whoseItIs 16 of 16, properCapital 3 of 3. Not oneSlip (144 of 156), otherWord (25 of 32),
    ///           smallWord (52 of 55), apostrophe (14 of 17), sentenceCapital (59 of 63), counted when the rules asked for less.
    /// The rules were written with these texts at hand, so the counts say that a kind helps, and not
    /// how often it will be wrong on a text nobody has seen.
    var kinds: Set<GrammarGuard.Kind> {
        switch self {
        case .strict, .wide, .byConfidence: return []
        case .measuredLarger: return Set(GrammarGuard.Kind.allCases)
        case .measuredSmall: return [.missingSpace, .doubledWord, .seriousOrSeries, .whoseItIs, .soundAlike, .howItIsDone, .properCapital]
        }
    }
}
