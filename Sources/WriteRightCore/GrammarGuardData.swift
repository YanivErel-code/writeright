import Foundation

/// The word lists GrammarGuard works from, kept in one place as data.
///
/// Nothing here decides anything by itself: GrammarGuard.swift holds the rules, this file holds the
/// words the rules are about. Everything is lower case.
enum GrammarGuardData {
    // MARK: Words that are mistaken for each other

    /// Correctly spelt words that are written in place of one another. A swap inside one group is the
    /// only way a correctly spelt word may become a different word (besides a grammatical form of
    /// itself). The check cannot tell which member the sentence needs: it only knows that the swap is
    /// a known slip and not an invention.
    static let confusableGroups: [[String]] = [
        // Sound alike or look alike
        ["their", "there", "they're"], ["your", "you're"], ["its", "it's"], ["whose", "who's"],
        ["to", "too"], ["too", "two"], ["then", "than"], ["piece", "peace"], ["affect", "effect"],
        ["accept", "except"], ["advice", "advise"], ["brake", "break"], ["hear", "here"],
        ["know", "no"], ["knew", "new"], ["passed", "past"], ["weak", "week"],
        ["right", "write"], ["bare", "bear"], ["plain", "plane"], ["are", "our"], ["hour", "our"],
        ["desert", "dessert"], ["lose", "loose"], ["weather", "whether"], ["were", "where"],
        ["were", "we're"], ["wear", "where"], ["which", "witch"], ["principal", "principle"],
        ["stationary", "stationery"], ["complement", "compliment"], ["allowed", "aloud"],
        ["board", "bored"], ["buy", "by", "bye"], ["site", "sight", "cite"], ["coarse", "course"],
        ["fair", "fare"], ["for", "four"], ["hole", "whole"], ["meat", "meet"], ["one", "won"],
        ["pair", "pear"], ["peak", "peek"], ["poor", "pour"], ["role", "roll"], ["sale", "sail"],
        ["scene", "seen"], ["sea", "see"], ["some", "sum"], ["son", "sun"], ["steal", "steel"],
        ["tail", "tale"], ["wait", "weight"], ["waist", "waste"], ["way", "weigh"],
        ["wood", "would"], ["lead", "led"], ["heard", "herd"], ["threw", "through"],
        ["breath", "breathe"], ["ensure", "insure"], ["choose", "chose"], ["cloths", "clothes"],
        ["mail", "male"], ["night", "knight"], ["great", "grate"], ["leak", "leek"],
        ["flour", "flower"], ["dear", "deer"], ["die", "dye"], ["idle", "idol"],
        ["patience", "patients"], ["presence", "presents"], ["sole", "soul"], ["vain", "vein"],
        ["wander", "wonder"], ["aisle", "isle"], ["altar", "alter"], ["capital", "capitol"],
        ["council", "counsel"], ["discreet", "discrete"], ["elicit", "illicit"], ["lightning", "lightening"],
        ["precede", "proceed"], ["personal", "personnel"], ["lay", "lie"],
        ["farther", "further"], ["later", "latter"], ["moral", "morale"], ["access", "excess"],
        ["adapt", "adopt"], ["addition", "edition"], ["allusion", "illusion"], ["ascent", "assent"],
        ["bazaar", "bizarre"], ["berth", "birth"], ["born", "borne"], ["cereal", "serial"],
        ["chord", "cord"], ["currant", "current"], ["decent", "descent"], ["device", "devise"],
        ["dual", "duel"], ["emigrate", "immigrate"], ["eminent", "imminent"], ["envelop", "envelope"],
        ["formally", "formerly"], ["forth", "fourth"], ["hoard", "horde"], ["loath", "loathe"],
        ["miner", "minor"], ["pedal", "peddle"], ["pole", "poll"], ["pray", "prey"],
        ["shear", "sheer"], ["suit", "suite"], ["taught", "taut"], ["waive", "wave"],
        ["yoke", "yolk"], ["sense", "since"], ["seam", "seem"], ["bean", "been"],
        ["quiet", "quit"], ["collage", "college"], ["corps", "corpse"],
        ["conscience", "conscious"], ["lessen", "lesson"], ["cue", "queue"], ["flair", "flare"],
        ["heal", "heel"], ["made", "maid"], ["pain", "pane"], ["rap", "wrap"],
        ["ring", "wring"], ["road", "rode"], ["sore", "soar"], ["stake", "steak"],
        // One slip of the fingers apart
        ["form", "from"], ["of", "off"], ["an", "and"], ["thing", "think"], ["quite", "quiet"],
        ["quit", "quite"], ["trail", "trial"], ["angel", "angle"], ["dairy", "diary"],
        ["casual", "causal"], ["expect", "except"], ["united", "untied"], ["though", "through"],
        ["though", "thought"], ["thorough", "through"], ["bought", "brought"],
        ["internal", "eternal"], ["tracking", "tracing"],
        // (and the grammar pairs below)
        // A contraction and the word it turns into without its apostrophe
        ["lets", "let's"], ["cant", "can't"], ["wont", "won't"], ["ill", "i'll"], ["well", "we'll"],
        ["hell", "he'll"], ["shell", "she'll"], ["id", "i'd"], ["wed", "we'd"], ["shed", "she'd"],
        ["were", "we're"], ["thats", "that's"], ["whats", "what's"],
    ] + grammarPairs

    /// Forms of one word, or as good as that. Nobody mixes them up by their sound: "me neither" is no "I neither".
    static let grammarPairs: [[String]] = [
        ["a", "an"], ["this", "these"], ["that", "those"], ["i", "me"], ["he", "him"],
        ["she", "her"], ["we", "us"], ["they", "them"], ["who", "whom"], ["of", "have"],
        ["you", "your"],
    ]

    /// A rare word that is nearly always a slip for a common one. It may become the common word;
    /// the common word never becomes the rare one.
    static let rareWordFor: [String: Set<String>] = [
        "wether": ["weather", "whether"], "pas": ["pass"], "tonite": ["tonight"], "nite": ["night"],
        "pleas": ["please"], "thru": ["through"],
    ]

    /// Everyday words and the rarer word that sounds or looks like them. The everyday word is what
    /// was meant when it was typed: "minor" does not become "miner". The other way round is a repair.
    static let rareNeighbours: [String: Set<String>] = [
        "proceed": ["precede"], "minor": ["miner"], "access": ["excess"], "later": ["latter"],
        "college": ["collage"], "current": ["currant"], "course": ["coarse"], "born": ["borne"],
        "which": ["witch"], "night": ["knight"], "great": ["grate"], "made": ["maid"],
        "dear": ["deer"], "been": ["bean"], "seem": ["seam"], "taught": ["taut"], "personal": ["personnel"],
        "lesson": ["lessen"], "birth": ["berth"], "envelope": ["envelop"], "capital": ["capitol"],
        // Which of the two is a matter of fact, not of spelling
        "emigrate": ["immigrate"], "immigrate": ["emigrate"],
    ]

    /// Misspellings that can mean one word only, although another one looks as close.
    static let settledSpellings: [String: String] = ["serius": "serious", "seriuos": "serious", "serios": "serious", "ofline": "offline"]

    /// What stands between a question word and the subject: "how do I", "where is the".
    static let verbsAQuestionStartsWith: Set<String> = [
        "do", "does", "did", "is", "are", "am", "was", "were", "can", "could", "should", "would", "will", "have", "has", "had",
    ]
    static let wordsASubjectStartsWith: Set<String> = [
        "i", "you", "he", "she", "it", "we", "they", "the", "this", "that", "these", "those",
        "my", "your", "his", "her", "its", "our", "their",
    ]

    /// Verbs that are written for their noun, and words behind which only the noun can stand.
    static let nounOfTheVerb: [String: String] = ["advise": "advice", "breathe": "breath", "devise": "device", "believe": "belief"]
    static let standsBeforeANoun: Set<String> = [
        "a", "an", "the", "my", "your", "his", "our", "their", "this", "of", "good", "bad", "better", "great", "deep", "last", "legal", "medical", "free",
    ]

    /// Three letters people type on purpose, each one letter away from a word.
    static let shortForms: Set<String> = [
        "pls", "plz", "thx", "tbh", "idk", "ppl", "abt", "rly", "srs", "nvm", "omw", "irl", "smh", "tho", "cuz",
        "brb", "imo", "msg", "tmp", "usr", "src", "img", "env", "cfg", "ctx", "btn", "pkg", "req", "res", "ref",
        "str", "int", "len", "num", "idx", "ptr", "lib", "bin", "dev", "svc", "mgr", "mgmt", "qty", "amt", "avg",
        "min", "max", "col", "tbl", "val", "var", "arg", "cmd", "dir", "doc", "ext", "gen", "hrs", "mos", "wks",
    ]
    /// Written as they are spoken, on purpose. No other word comes in for them, however sure the model is: "thank yall" -> "thank all".
    static let writtenAsSpoken: Set<String> = [
        "yall", "dyou", "dya", "twas", "tis", "coupla", "rando", "coulda", "woulda", "shoulda", "mighta", "oughta", "hafta", "gonna", "wanna", "gotta", "kinda", "sorta", "lemme",
        "gimme", "dunno", "innit", "cos", "dnd",
    ]

    /// Said longer for the sound of it, and written so: "yeahh", "heyyy", "soo" (`GrammarGuard.isDrawnOut`). Only words that end in a sound that
    /// can be held: "goodd" is a slip.
    static let saidLonger: Set<String> = [
        "yeah", "yes", "yay", "no", "nah", "hey", "hi", "hello", "bye", "okay", "please", "sorry", "so", "ah", "oh", "aw", "wow", "ugh", "hm", "ha", "haha", "lol", "omg",
        "really", "very", "bro", "man", "boo", "woo", "why", "ya", "yo",
    ]

    /// Short forms written with a full stop that does not end the sentence.
    static let abbreviationsWithAStop: Set<String> = [
        "a.m.", "p.m.", "e.g.", "i.e.", "vs.", "mr.", "mrs.", "ms.", "dr.", "prof.", "approx.", "dept.",
        "inc.", "ltd.", "corp.", "st.", "ave.", "jan.", "feb.", "aug.", "sept.", "oct.", "nov.", "dec.",
    ]
    /// Whether the stop at the end of the text is that of its last word, and the sentence goes on: one of those above, or letters with a
    /// stop between them ("p.m.", "the U.S.", "a Ph.D.").
    static func endsWithAnAbbreviation(_ text: some StringProtocol) -> Bool {
        let word = text.split(whereSeparator: { $0.isWhitespace || "([{\"'\u{201C}\u{2018}".contains($0) }).last.map { $0.lowercased() } ?? ""
        return abbreviationsWithAStop.contains(word) || word == "etc." || word.range(of: "^([a-z]{1,2}\\.){2,}$", options: .regularExpression) != nil
    }

    /// Words that say whose something is and stand alone. None of them is a plural.
    static let standalonePossessives: Set<String> = ["hers", "ours", "yours", "theirs", "mine"]

    /// Words that say whose something is. "its" in front of one is "it's".
    static let possessives: Set<String> = [
        "my", "your", "his", "her", "our", "their", "mine", "yours", "hers", "ours", "theirs",
    ]

    /// What follows "it's time": "to go", "we left", "for lunch".
    static let afterItsTime: Set<String> = [
        "to", "for", "i", "you", "he", "she", "we", "they", "the", "that", "someone", "somebody", "everyone",
    ]

    static let objectPronouns: Set<String> = ["me", "him", "her", "us", "them"]

    /// The pairs of the groups above that are grammar and not sound: which one is right depends
    /// on the words next to it, so such a swap does not stand without the rest of the change.
    static let grammarPairWords: Set<String> = [
        "a", "an", "this", "these", "that", "those", "i", "me", "he", "him", "she", "her", "we",
        "us", "they", "them", "who", "whom", "of", "have", "you", "your",
    ]

    /// True when the two words are members of one group, or the same form of two members
    /// ("compliments" and "complements", "losing" and "loosing").
    static func areConfused(_ typed: String, _ proposed: String) -> Bool {
        if confusablePartners[typed]?.contains(proposed) == true { return true }
        for ending in ["s", "es", "ed", "d", "ing"] where typed.hasSuffix(ending) && proposed.hasSuffix(ending) {
            let x = String(typed.dropLast(ending.count)), y = String(proposed.dropLast(ending.count))
            guard x.count >= 3, y.count >= 3, x != y else { continue }
            for (first, second) in [(x, y), (x + "e", y + "e")] where confusablePartners[first]?.contains(second) == true {
                return true
            }
        }
        return false
    }

    /// Words that may stand in front of the sentence proper: "so what do you think", "hey are
    /// you coming", "ok but why". What a sentence is (a question, a statement) is read behind them.
    static let wordsBeforeTheSentenceProper: Set<String> = [
        "so", "and", "but", "or", "hey", "ok", "okay", "well", "also", "hi", "hello", "sorry",
        "please", "oh", "yes", "yeah", "anyway", "actually", "btw", "um", "now", "then", "plus",
    ]

    /// For every word, the words it may be swapped with.
    static let confusablePartners: [String: Set<String>] = {
        var partners: [String: Set<String>] = [:]
        for group in confusableGroups {
            for word in group {
                partners[word, default: []].formUnion(group.filter { $0 != word })
            }
        }
        return partners
    }()

    /// Words that are most often a contraction typed without its apostrophe. Such a word is turned
    /// into its contraction or left alone: "lets" must not become "let".
    static let apostropheLessContractions: Set<String> = ["lets", "its"]

    /// Misspellings that stand between two confused words: "youre" is "your" with a letter too
    /// many or "you're" without its apostrophe. Only the sentence can tell which, so the check
    /// leaves the word to the user, unless a measured model read it (`mayBeMeant`).
    static let betweenTwoConfusedWords: Set<String> = ["youre", "whos"]

    /// A negated helper verb typed without its apostrophe, and how it is spelt.
    static let negationsWithoutApostrophe: [String: String] = [
        "dont": "don't", "doesnt": "doesn't", "didnt": "didn't", "isnt": "isn't", "arent": "aren't",
        "wasnt": "wasn't", "werent": "weren't", "hasnt": "hasn't", "havent": "haven't",
        "hadnt": "hadn't", "couldnt": "couldn't", "wouldnt": "wouldn't", "shouldnt": "shouldn't",
        "cant": "can't", "wont": "won't",
    ]

    // MARK: Forms of one word

    /// Verbs whose forms cannot be worked out from their endings: base, past, past participle.
    static let irregularVerbs: [(base: String, past: String, participle: String)] = [
        ("arise", "arose", "arisen"), ("awake", "awoke", "awoken"), ("bear", "bore", "borne"),
        ("beat", "beat", "beaten"), ("become", "became", "become"), ("begin", "began", "begun"),
        ("bend", "bent", "bent"), ("bet", "bet", "bet"), ("bind", "bound", "bound"),
        ("bite", "bit", "bitten"), ("bleed", "bled", "bled"), ("blow", "blew", "blown"),
        ("break", "broke", "broken"), ("bring", "brought", "brought"), ("build", "built", "built"),
        ("burst", "burst", "burst"), ("buy", "bought", "bought"), ("cast", "cast", "cast"),
        ("catch", "caught", "caught"), ("choose", "chose", "chosen"), ("come", "came", "come"),
        ("cost", "cost", "cost"), ("cut", "cut", "cut"), ("deal", "dealt", "dealt"),
        ("dig", "dug", "dug"), ("do", "did", "done"), ("draw", "drew", "drawn"),
        ("drink", "drank", "drunk"), ("drive", "drove", "driven"), ("eat", "ate", "eaten"),
        ("fall", "fell", "fallen"), ("feed", "fed", "fed"), ("feel", "felt", "felt"),
        ("fight", "fought", "fought"), ("find", "found", "found"), ("fly", "flew", "flown"),
        ("forget", "forgot", "forgotten"), ("forgive", "forgave", "forgiven"),
        ("freeze", "froze", "frozen"), ("get", "got", "gotten"), ("give", "gave", "given"),
        ("go", "went", "gone"), ("grow", "grew", "grown"), ("hang", "hung", "hung"),
        ("have", "had", "had"), ("hear", "heard", "heard"), ("hide", "hid", "hidden"),
        ("hit", "hit", "hit"), ("hold", "held", "held"), ("hurt", "hurt", "hurt"),
        ("keep", "kept", "kept"), ("know", "knew", "known"), ("lay", "laid", "laid"),
        ("lead", "led", "led"), ("leave", "left", "left"), ("lend", "lent", "lent"),
        ("let", "let", "let"), ("lie", "lay", "lain"), ("lose", "lost", "lost"),
        ("make", "made", "made"), ("mean", "meant", "meant"), ("meet", "met", "met"),
        ("pay", "paid", "paid"), ("put", "put", "put"), ("quit", "quit", "quit"),
        ("read", "read", "read"), ("ride", "rode", "ridden"), ("ring", "rang", "rung"),
        ("rise", "rose", "risen"), ("run", "ran", "run"), ("say", "said", "said"),
        ("see", "saw", "seen"), ("seek", "sought", "sought"), ("sell", "sold", "sold"),
        ("send", "sent", "sent"), ("set", "set", "set"), ("shake", "shook", "shaken"),
        ("shine", "shone", "shone"), ("shoot", "shot", "shot"), ("show", "showed", "shown"),
        ("shut", "shut", "shut"), ("sing", "sang", "sung"), ("sink", "sank", "sunk"),
        ("sit", "sat", "sat"), ("sleep", "slept", "slept"), ("slide", "slid", "slid"),
        ("speak", "spoke", "spoken"), ("spend", "spent", "spent"), ("split", "split", "split"),
        ("spread", "spread", "spread"), ("stand", "stood", "stood"), ("steal", "stole", "stolen"),
        ("stick", "stuck", "stuck"), ("strike", "struck", "struck"), ("swear", "swore", "sworn"),
        ("sweep", "swept", "swept"), ("swim", "swam", "swum"), ("swing", "swung", "swung"),
        ("take", "took", "taken"), ("teach", "taught", "taught"), ("tear", "tore", "torn"),
        ("tell", "told", "told"), ("think", "thought", "thought"), ("throw", "threw", "thrown"),
        ("understand", "understood", "understood"), ("wake", "woke", "woken"),
        ("wear", "wore", "worn"), ("win", "won", "won"), ("write", "wrote", "written"),
    ]

    /// The present forms of "be" and its past forms. A swap inside one set is agreement.
    static let bePresent: Set<String> = ["am", "is", "are"]
    static let bePast: Set<String> = ["was", "were"]

    // MARK: What stands before or after a word

    /// After one of these a verb stands in its base form ("didn't know", "to see").
    static let baseFormCallers: Set<String> = [
        "do", "does", "did", "don't", "doesn't", "didn't", "can", "can't", "cannot", "could",
        "couldn't", "will", "won't", "would", "wouldn't", "should", "shouldn't", "must", "may",
        "might", "shall", "to", "let's",
    ]

    /// After one of these a verb stands in its past participle ("has gone").
    static let participleCallers: Set<String> = [
        "have", "has", "had", "having", "haven't", "hasn't", "hadn't", "i've", "you've", "we've",
        "they've", "should've", "could've", "would've",
    ]

    /// Forms of "be", with the contractions that end in one.
    static let beForms: Set<String> = [
        "am", "is", "are", "was", "were", "be", "been", "being", "isn't", "aren't", "wasn't",
        "weren't", "i'm", "you're", "we're", "they're", "he's", "she's", "it's", "that's",
        "there's", "who's", "what's",
    ]

    /// After one of these a verb may stand in its -ing form ("forward to hearing", "after leaving").
    static let ingFormCallers: Set<String> = [
        "for", "of", "by", "about", "without", "after", "before", "from", "in", "on", "at",
    ]

    /// Words that say the sentence is about the past. Only then may a verb be moved into the past.
    static let pastMarkers: Set<String> = [
        "yesterday", "ago", "was", "were", "did", "had", "wasn't", "weren't", "didn't", "hadn't",
    ]
    /// "last" counts as such a word when one of these follows it.
    static let timeNounsAfterLast: Set<String> = [
        "night", "week", "month", "year", "time", "weekend", "evening", "summer", "winter",
        "spring", "autumn", "fall", "monday", "tuesday", "wednesday", "thursday", "friday",
        "saturday", "sunday",
    ]

    // MARK: Small grammar words that may be added or removed

    static let articles: Set<String> = ["a", "an", "the"]

    /// Small words that stand twice only by mistake ("the the", "to to"). A word that carries
    /// meaning may be repeated on purpose ("very very", "no no"), "had had" and "that that" are
    /// good English, and a word that closes one phrase and opens the next stands twice by right
    /// ("turn it on on Monday", "log in in the morning", "what it is is a mess", "gave her her
    /// keys", "should not not"): none of those is ever removed.
    static let wordsDoubledByMistake: Set<String> = ["the", "a", "an", "and", "or", "of", "to", "for", "we", "they", "my", "your", "our", "their", "be"]

    /// "The" in front of one of these was typed by mistake ("the there", "the my").
    static let neverAfterThe: Set<String> = [
        "there", "their", "this", "that", "these", "those", "my", "your", "his", "our",
    ]
    /// "A" and "an" are letters too ("plan a is cheaper", "option a that works"): they are removed
    /// only in front of a word that leaves no doubt.
    static let neverAfterA: Set<String> = ["my", "your", "his", "our", "their", "these", "those"]

    /// A word that already says "more" or "most" by itself ("more better").
    static let irregularComparatives: Set<String> = ["better", "worse", "best", "worst", "less", "least"]

    /// After one of these there is no "to" ("can to go").
    static let modals: Set<String> = ["can", "could", "will", "would", "should", "must", "may", "might"]

    /// Words that are never written without an article in front: the article that belongs there.
    static let articleCalledFor: [String: String] = ["same": "the", "lot": "a", "couple": "a"]

    /// Words after which an article is not missing, because they already do its work.
    static let determiners: Set<String> = [
        "a", "an", "the", "this", "that", "these", "those", "my", "your", "his", "her", "its",
        "our", "their", "some", "any", "no", "every", "each", "whole", "awful", "quite",
    ]

    /// The form of "be" that goes with a pronoun, now and in the past.
    static let beAfterPronoun: [String: Set<String>] = [
        "i": ["am", "was"], "he": ["is", "was"], "she": ["is", "was"], "it": ["is", "was"],
        "you": ["are", "were"], "we": ["are", "were"], "they": ["are", "were"],
    ]

    /// After one of these a verb follows with "to" ("want to go").
    static let toInfinitiveCallers: Set<String> = [
        "want", "wants", "wanted", "going", "trying", "tried", "supposed", "able", "used",
        "decided", "hoping", "planning", "forgot",
    ]

    /// Verbs that are not also an everyday noun or adjective. "To" is added only in front of one
    /// of these ("want go" -> "want to go"), never in front of "help", "home", "work" or "call",
    /// where it would change who does what.
    static let plainVerbs: Set<String> = [
        "go", "be", "have", "do", "see", "get", "make", "know", "take", "come", "give", "find",
        "tell", "ask", "say", "eat", "buy", "sell", "send", "bring", "keep", "let", "leave",
        "meet", "pay", "read", "write", "learn", "speak", "hear", "listen", "stay", "finish",
        "live", "sit", "win", "lose", "choose", "grow", "understand", "remember", "forget",
        "believe", "decide", "agree", "become", "begin", "continue", "explain", "describe",
        "discuss", "include", "receive", "provide", "consider", "happen", "arrive", "allow",
        "apply", "avoid", "prepare", "cancel", "confirm", "try", "use", "open", "close", "wait",
        "talk", "think", "feel", "seem", "put", "spend", "teach", "throw", "wear", "carry",
        "follow", "create", "add", "remove", "delete", "install", "update", "fix", "solve",
        "watch", "play", "move", "turn", "start", "stop", "run", "walk", "drive", "cook",
        "clean", "wash", "sleep", "study", "check", "show", "join",
    ]

    /// Words that end in "ing" and are not the -ing form of a verb.
    static let notAnIngForm: Set<String> = [
        "thing", "king", "ring", "sing", "wing", "bring", "string", "spring", "sting", "swing",
        "sling", "cling", "fling", "wring", "ding", "ping", "during", "morning", "evening",
        "nothing", "something", "anything", "everything", "ceiling", "sibling", "darling",
        "pudding", "wedding", "building", "meeting", "feeling",
    ]

    /// Words that end in "s" and are a word of their own, not the plural or the -s form of the
    /// word without it: "news" is not "new", "glasses" are not "glass".
    static let notAnSForm: Set<String> = [
        "news", "glasses", "thanks", "regards", "means", "maths", "clothes", "goods", "customs",
        "series", "species", "always", "sometimes", "perhaps", "besides", "towards", "afterwards",
        "pants", "jeans", "scissors", "physics", "politics", "economics", "mathematics",
        "headquarters", "as", "has", "was", "is", "his", "its", "this", "us", "yes", "plus",
        "bus", "gas", "lens", "does", "goes", "lots", "savings", "contents", "arms", "manners",
        "odds", "woods", "works", "looks", "brains", "spirits", "wages",
    ]

    /// Nouns that stay as they are behind a number: "twenty percent", "five thousand".
    static let countedWithoutPlural: Set<String> = [
        "percent", "hundred", "thousand", "million", "billion", "dozen", "foot", "head", "fish",
        "sheep", "deer", "aircraft", "series", "species",
    ]

    /// Words that end in "ed" and are not the past of a verb.
    static let notAPastForm: Set<String> = [
        "need", "feed", "seed", "weed", "speed", "bleed", "breed", "indeed", "hundred", "sacred",
        "naked", "wicked", "kindred", "exceed", "proceed", "succeed", "agreed",
    ]

    /// Plurals that do not end in "s", and their singular.
    static let irregularPlurals: [String: String] = [
        "children": "child", "men": "man", "women": "woman", "people": "person", "feet": "foot",
        "teeth": "tooth", "mice": "mouse", "geese": "goose",
    ]

    /// Words after which a noun stands in the singular.
    static let singularDeterminers: Set<String> = ["a", "an", "one", "every", "each", "another", "this", "that"]

    /// Words after which a noun stands in the plural: every number above one, and these.
    static let pluralQuantifiers: Set<String> = [
        "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve",
        "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen",
        "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety", "hundred",
        "thousand", "million", "billion", "dozen", "several", "many", "few", "both", "these",
        "those", "multiple", "various", "numerous",
    ]

    /// Subjects that take the -s form of a verb, and subjects that take the base form.
    static let singularSubjects: Set<String> = [
        "he", "she", "it", "this", "that", "everyone", "everybody", "someone", "somebody",
        "anyone", "anybody", "nobody", "everything", "something", "nothing",
    ]
    static let pluralSubjects: Set<String> = ["i", "you", "we", "they", "these", "those"]

    /// A small adverb that may stand between a subject and its verb, or between "have" and a
    /// participle ("my Mac only gets", "have already eaten").
    static let adverbsBetween: Set<String> = [
        "only", "also", "just", "still", "always", "never", "often", "usually", "really",
        "already", "even", "ever", "now", "not", "recently", "finally", "almost",
    ]

    /// Words that are never the noun a sentence is about: nothing after one of them is read as
    /// "noun, then its verb".
    static let notANoun: Set<String> = [
        "a", "an", "the", "this", "that", "these", "those", "my", "your", "his", "her", "its",
        "our", "their", "and", "or", "but", "so", "if", "when", "while", "because",
        "to", "for", "of", "in", "on", "at", "with", "from", "by", "about", "into", "as", "than",
        "then", "not", "no", "yes", "very", "too", "also", "just", "only", "still", "really",
        "is", "are", "am", "was", "were", "be", "been", "being", "do", "does", "did", "have",
        "has", "had", "can", "could", "will", "would", "should", "must", "may", "might", "i",
        "you", "we", "they", "he", "she", "it", "me", "him", "us", "them", "who", "what",
        "which", "where", "why", "how", "there", "here", "go", "get", "make", "let", "all",
        "some", "any", "every", "each", "more", "most", "much", "many", "now", "today",
    ]

    /// Words that open a clause: what follows one of them starts a new part of the sentence.
    static let clauseOpeners: Set<String> = [
        "and", "but", "or", "so", "because", "that", "if", "when", "while", "since", "though",
        "although", "then", "until", "before", "after", "once", "which", "who", "where",
    ]

    /// Words a clause may start with before its subject: "I think its fine", "ok lets go".
    static let leadIns: Set<String> = [
        "and", "but", "or", "so", "because", "that", "if", "when", "then", "since", "while",
        "though", "although", "think", "hope", "guess", "know", "said", "say", "sure", "ok",
        "okay", "yes", "yeah", "no", "well", "hey", "oh", "now", "maybe", "also", "plus",
        "hi", "hello", "sorry", "please", "anyway", "actually", "btw", "um",
    ]

    /// A clause that opens with one of these, with its verb right behind, may be moved into the
    /// past when the clause before it speaks of the past ("we were at the park when it start raining").
    static let pastCarriers: Set<String> = ["when", "while", "until", "before", "after", "once"]

    /// Words that say a clause speaks of now: its verb is not moved into the past.
    static let presentWords: Set<String> = [
        "now", "currently", "usually", "always", "today", "tomorrow", "every", "often", "sometimes",
    ]

    /// "To" is followed by the -ing form only after one of these ("look forward to hearing").
    static let ingAfterTo: Set<String> = ["forward", "addition", "committed", "dedicated", "opposed"]
    /// ...and after these when a form of "be" or "get" stands in front ("am used to working").
    static let ingAfterBeTo: Set<String> = ["used", "accustomed"]

    // MARK: Sentences

    /// Question words. A sentence that opens with one is a question, with the exceptions the
    /// rules name ("what a day", "when I get home, ...").
    static let questionWords: Set<String> = [
        "who", "what", "when", "where", "why", "how", "which", "whose", "whom",
        "what's", "who's", "where's", "how's", "when's", "why's",
        "whats", "whos", "wheres", "hows",
    ]

    /// Helper verbs that open a question when a subject follows ("is it", "could you"), and
    /// leave it open otherwise ("is fine", "could be").
    static let questionVerbs: Set<String> = [
        "is", "are", "am", "was", "were", "does", "did", "could", "would", "should", "shall",
        "isn't", "aren't", "wasn't", "weren't", "doesn't", "didn't", "couldn't", "wouldn't",
        "shouldn't",
    ]

    /// Helper verbs that open an order as often as a question ("do it now", "have fun",
    /// "don't touch"): a question only when a subject follows ("do you", "have they").
    static let questionOrOrderVerbs: Set<String> = [
        "do", "don't", "have", "haven't", "has", "hasn't", "had", "hadn't", "can", "can't",
        "will", "won't", "may", "might", "must",
    ]
    /// Of these, the ones an order opens with: "do it", "have the report ready".
    static let orderVerbs: Set<String> = ["do", "don't", "have", "had"]

    /// What stands behind the verb in a question: "do YOU", "is THERE", "has ANYONE".
    static let questionSubjects: Set<String> = [
        "i", "you", "we", "they", "he", "she", "there", "anyone", "anybody", "someone",
        "somebody", "everyone", "everybody", "any",
    ]
    static let pointingWords: Set<String> = ["it", "this", "that", "these", "those"]

    /// Sentences that open like this may be a question with its first words left out ("any news",
    /// "you coming", "still there"): the check cannot tell, so they get no closing mark at all.
    static let maybeQuestionOpeners: Set<String> = [
        "any", "anyone", "anybody", "anything", "still", "got", "need", "want", "wanna",
        "coming", "going", "ready", "really", "sure", "right", "everything", "everyone",
    ]

    /// What "how" asks about: "how much", "how do".
    static let afterHowInAQuestion: Set<String> = [
        "do", "does", "did", "is", "are", "was", "were", "can", "could", "will", "would",
        "should", "much", "many", "long", "far", "often", "old", "about", "come", "big", "soon",
        "late", "bad", "hard", "fast", "have", "has", "am",
    ]

    /// Capital letters that are a word and not a code: these may be proofread like any other word
    /// only when the dictionary knows them in small letters as well. The rest stay as typed.
    static let alwaysProtectedCapitals: Set<String> = ["todo", "fixme", "wip", "asap", "fyi", "eta", "tbd", "ok"]

    // MARK: Apostrophes

    /// A contraction typed without its apostrophe, and how it is spelt. An apostrophe is put
    /// into these forms and into no other word: never into a plural ("cats" is not "cat's").
    static let contractionsWithoutApostrophe: [String: String] = [
        "dont": "don't", "doesnt": "doesn't", "didnt": "didn't", "isnt": "isn't", "arent": "aren't",
        "wasnt": "wasn't", "werent": "weren't", "hasnt": "hasn't", "havent": "haven't",
        "hadnt": "hadn't", "couldnt": "couldn't", "wouldnt": "wouldn't", "shouldnt": "shouldn't",
        "cant": "can't", "wont": "won't", "mustnt": "mustn't", "aint": "ain't",
        "im": "i'm", "ive": "i've", "youre": "you're", "youve": "you've", "youll": "you'll",
        "youd": "you'd", "theyre": "they're", "theyve": "they've", "theyll": "they'll",
        "theyd": "they'd", "weve": "we've", "hes": "he's", "shes": "she's", "thats": "that's",
        "whats": "what's", "theres": "there's", "heres": "here's", "wheres": "where's",
        "whos": "who's", "hows": "how's", "lets": "let's", "its": "it's", "itll": "it'll",
        "ill": "i'll", "id": "i'd", "well": "we'll", "were": "we're", "wed": "we'd",
        "hell": "he'll", "shell": "she'll", "shed": "she'd", "oclock": "o'clock",
        "hed": "he'd", "itd": "it'd", "thatll": "that'll", "couldve": "could've",
        "wouldve": "would've", "shouldve": "should've", "mightve": "might've", "mustve": "must've",
        "neednt": "needn't", "whod": "who'd", "wholl": "who'll", "whatll": "what'll", "thatd": "that'd",
    ]

    /// What people type for an apostrophe: the key beside it, and an accent of its own.
    static let typedForAnApostrophe: Set<Character> = [";", "\u{B4}"]

    /// Of these, the ones that are a word of their own without the apostrophe ("well", "shell",
    /// "id"). They become the contraction only where a clause opens and a verb follows.
    static let contractionsThatAreWords: Set<String> = [
        "well", "were", "ill", "hell", "shell", "shed", "wed", "id", "lets", "its",
    ]

    /// A contraction and the two words it stands for. A model that answers "you are" for "your"
    /// repaired "your" to "you're" and wrote it out: the two words are accepted together or not at all.
    static let writtenOut: [String: [[String]]] = [
        "you're": [["you", "are"]], "they're": [["they", "are"]], "we're": [["we", "are"]],
        "it's": [["it", "is"], ["it", "has"]], "that's": [["that", "is"]],
        "what's": [["what", "is"]], "who's": [["who", "is"]], "where's": [["where", "is"]],
        "how's": [["how", "is"]], "there's": [["there", "is"]], "here's": [["here", "is"]],
        "he's": [["he", "is"]], "she's": [["she", "is"]], "i'm": [["i", "am"]],
        "let's": [["let", "us"]], "i'll": [["i", "will"]], "we'll": [["we", "will"]],
        "i've": [["i", "have"]], "we've": [["we", "have"]], "you've": [["you", "have"]],
        "they've": [["they", "have"]], "don't": [["do", "not"]], "doesn't": [["does", "not"]],
        "didn't": [["did", "not"]], "isn't": [["is", "not"]], "aren't": [["are", "not"]],
        "wasn't": [["was", "not"]], "weren't": [["were", "not"]], "won't": [["will", "not"]],
        "can't": [["can", "not"]], "couldn't": [["could", "not"]], "wouldn't": [["would", "not"]],
        "shouldn't": [["should", "not"]], "haven't": [["have", "not"]], "hasn't": [["has", "not"]],
    ]

    // MARK: Which word of a group the sentence calls for

    /// What follows "you're", "they're", "we're" and "it's" (besides an -ing form): a word that
    /// cannot follow "your", "their", "were" or "its".
    static let afterAContraction: Set<String> = [
        "a", "an", "the", "not", "going", "gonna", "all", "both", "here", "there", "still",
        "just", "also", "already", "always", "never", "really", "so", "too", "welcome", "right",
        "wrong", "sure", "late", "early", "ready", "done", "correct", "been", "about", "like",
        "ok", "okay", "fine", "sorry", "absolutely", "probably", "definitely", "supposed",
    ]

    /// Words that say where: "its on the way", "its in the box". A possessive "its" has a noun
    /// behind it, never one of these.
    static let placeWords: Set<String> = [
        "on", "in", "at", "for", "from", "with", "by", "under", "over", "near", "out", "up",
        "down", "off", "behind", "inside", "outside", "between", "around",
    ]

    /// Verbs that say something stands still: "stood stationary", "remained stationary".
    static let beforeStationary: Set<String> = [
        "remain", "remains", "remained", "stay", "stays", "stayed", "stand", "stands", "stood",
        "kept", "held", "completely", "almost", "nearly",
    ]

    /// Nouns that "stationery" stands in front of: "the stationery shop".
    static let afterStationery: Set<String> = [
        "shop", "shops", "store", "stores", "cupboard", "drawer", "supplies", "order", "orders",
        "items", "set", "sets", "box", "section", "aisle", "budget", "department",
    ]

    /// What follows "there" and not "their": a form of "be", a helper verb, a time or place word,
    /// a preposition.
    static let afterThere: Set<String> = [
        "is", "are", "was", "were", "will", "would", "has", "have", "had", "isn't", "aren't",
        "wasn't", "weren't", "might", "may", "must", "should", "could", "can", "seems", "be",
        "yesterday", "today", "tomorrow", "now", "again", "too", "soon", "before", "later",
        "already", "anymore", "tonight", "and", "but", "or", "when", "if", "because", "for",
        "with", "in", "on", "at", "by", "to", "from", "until", "since",
    ]

    /// Words that say "more" or "less": "than" follows one of them, "then" does not.
    static let comparers: Set<String> = ["more", "less", "rather", "other", "fewer", "better", "worse"]

    /// After one of these "of" was typed for "have" ("should of").
    static let haveCallers: Set<String> = [
        "should", "could", "would", "must", "might", "may", "shouldn't", "couldn't", "wouldn't",
    ]

    /// What "too" stands in front of: "too much", "too late".
    static let afterToo: Set<String> = [
        "much", "many", "late", "early", "big", "small", "long", "short", "hard", "easy", "heavy",
        "fast", "slow", "hot", "cold", "expensive", "good", "bad", "far", "high", "low", "old",
        "young", "soon", "often", "little", "few", "tired", "busy", "loud", "quiet", "bright",
        "dark", "close", "tight", "loose", "weak", "strong", "difficult", "tall", "large",
    ]

    /// The verb in a group of confused words whose other members are not verbs: "accept" and
    /// "except", "know" and "no", "hear" and "here". Where a verb stands ("I ... the answer",
    /// "please ... the terms") the verb is right; after "the" or a preposition it is not.
    static let verbOfAGroup: Set<String> = [
        "accept", "know", "knew", "hear", "write", "buy", "see", "meet", "wait", "wear", "lose",
        "affect", "advise", "seem", "been", "made", "threw", "passed", "heard", "steal",
        "breathe", "think", "won", "are", "would",
    ]

    /// What stands in front of a verb: a subject, a helper verb, "to", "please".
    static let beforeAVerb: Set<String> = [
        "i", "you", "we", "they", "he", "she", "it", "who", "to", "not", "never", "always",
        "don't", "doesn't", "didn't", "do", "does", "did", "please", "let's", "lets", "can",
        "can't", "cannot", "could", "couldn't", "will", "won't", "would", "wouldn't", "should",
        "shouldn't", "must", "may", "might", "just", "also", "really", "still", "already",
    ]

    /// What stands in front of a noun and never in front of a verb.
    static let beforeANoun: Set<String> = [
        "the", "a", "an", "my", "your", "his", "her", "its", "our", "their", "this", "that",
        "these", "those", "no", "some", "any", "of", "in", "on", "at", "with", "from", "by",
    ]

    /// Words that flip what a sentence says when one is put for another. A model that is
    /// allowed to replace a word by one a slip away (`GrammarGuard.Latitude.wide`) is still not
    /// allowed to touch these.
    static let meaningTurners: Set<String> = [
        "not", "now", "no", "on", "off", "of", "can", "can't", "cannot", "never", "ever", "in",
        "out", "up", "down", "with", "without", "yes", "all", "any", "none", "one", "two",
        "three", "four", "five", "six", "seven", "eight", "nine", "ten", "i", "you", "he", "she",
        "it", "we", "they", "me", "him", "her", "us", "them", "my", "your", "his", "our",
        "their", "hers", "ours", "yours", "theirs", "is", "isn't", "was", "wasn't", "do", "don't", "did", "didn't", "will", "won't",
        "should", "shouldn't", "more", "less", "most", "least", "before", "after", "to", "from",
        "buy", "sell", "add", "remove", "start", "stop", "open", "close", "accept", "reject",
        "then", "than", "if", "or", "and", "but",
    ]

    /// More of them, for the check that goes by the model's confidence: numbers, words that say no, and the
    /// rest of the pronouns. (Every word with "n't" counts as well, see `GrammarGuard.turnsTheMeaning`.)
    static let meaningTurnersToo: Set<String> = [
        "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen", "twenty", "thirty",
        "forty", "fifty", "sixty", "seventy", "eighty", "ninety", "hundred", "thousand", "million", "billion", "dozen", "half", "double",
        "zero", "once", "twice", "both", "last", "next", "trillion", "quarter",
        "first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth", "eleventh", "twelfth", "thirteenth",
        "fourteenth", "fifteenth", "sixteenth", "seventeenth", "eighteenth", "nineteenth", "twentieth", "thirtieth",
        "nor", "neither", "nobody", "nothing", "nowhere", "hardly", "barely",
        "its", "mine", "who", "whom", "whose", "myself", "yourself", "himself", "herself", "itself", "ourselves", "yourselves", "themselves",
    ]

    /// The small words of the grammar that a model may add or leave out when it is sure of it. No word that
    /// says no, may, must, if or but, none that says where a thing goes ("up", "off"), and of the pronouns only
    /// those that do not bring in somebody new.
    static let smallGrammarWords: Set<String> = [
        "a", "an", "the", "am", "is", "are", "was", "were", "be", "been", "being", "have", "has", "had", "do", "does", "did", "will", "would",
        "to", "of", "in", "on", "at", "for", "with", "from", "by", "about", "as", "into", "than", "that", "and", "so", "there", "it", "i", "you",
    ]

    // MARK: The shield of the check by confidence (GrammarGuardShield.swift)

    /// Short forms that stand in front of a name.
    static let abbreviationsBeforeAName: Set<String> = [
        "st", "ste", "mt", "ft", "pt", "capt", "cpt", "sgt", "lt", "col", "gen", "maj", "cpl", "cmdr", "cdr", "adm", "gov", "sen", "rep", "rev", "hon",
        "pres", "fr", "sr", "sra", "srta", "messrs", "mme", "mlle", "mx", "supt", "insp", "det",
    ]
    /// How a message or its last line begins, beside the words sentences, greetings and asides open with.
    static let opensAMessage: Set<String> = [
        "hi", "hey", "hello", "dear", "guys", "folks", "friends", "team", "everybody", "regards", "best", "kind", "warm", "sincerely", "love", "good",
        "congrats", "congratulations", "thank", "welcome", "bye",
    ]

    /// Names with a capital in the middle that the spell checker takes in small letters as well.
    static let namesWithCapitalsInside: Set<String> = [
        "YouTube", "PowerPoint", "GitHub", "LinkedIn", "WhatsApp", "FaceTime", "AirPods", "AirDrop", "MacBook", "JavaScript", "TypeScript", "PayPal", "PlayStation",
        "WordPress", "OneDrive", "OneNote", "iPhone", "iPad", "iMac", "iCloud", "iTunes", "iMessage", "macOS", "iOS", "TikTok", "eBay", "FedEx",
    ]

    /// A sentence with one of these speaks of a thing with a name, beside `nameNamesFollow`.
    static let thingsWithANameToo: Set<String> = [
        "password", "passwords", "passcode", "passphrase", "connect", "connected", "connecting", "hostname", "network", "wifi", "ssid", "account", "profile",
        "handle", "bucket", "vm", "nas",
    ]
    /// Behind "the ... is" stands the very thing that has to be typed.
    static let secrets: Set<String> = ["password", "passcode", "passphrase", "pin", "username", "login", "hostname", "host", "ssid", "name"]
    /// ...or how it is: "the password is wrong".
    static let saysHowASecretIs: Set<String> = [
        "correct", "incorrect", "right", "different", "expired", "same", "unknown", "long", "short", "secret", "valid", "invalid", "required", "stored", "saved",
        "weak", "strong", "written", "changed", "easy", "hard", "simple", "called",
    ]

    /// Names of commands that are no word of a sentence.
    static let commandsOnly: Set<String> = [
        "rm", "cp", "mv", "ls", "cd", "mkdir", "rmdir", "chmod", "chown", "ln", "scp", "rsync", "awk", "xargs", "pkill", "killall", "systemctl", "launchctl",
        "kubectl", "npx", "tar", "xcrun", "xcodebuild", "unzip", "gunzip", "ffmpeg", "psql",
    ]
    /// Names of tools that are spoken of as well ("git is great"), and what they are told to do.
    static let commandsWithOrders: Set<String> = [
        "git", "gh", "npm", "pnpm", "yarn", "bun", "pip", "pip3", "brew", "docker", "podman", "cargo", "helm", "terraform", "apt", "uv",
    ]
    static let ordersToACommand: Set<String> = [
        "push", "pull", "add", "commit", "checkout", "clone", "status", "merge", "rebase", "log", "diff", "fetch", "stash", "reset", "branch", "init", "switch",
        "restore", "tag", "remote", "config", "run", "install", "test", "build", "ps", "exec", "compose", "logs", "update", "upgrade", "uninstall",
        "publish", "audit", "ci", "blame", "bisect", "revert", "apply", "describe", "clean", "start", "stop",
    ]
    /// Commands that are everyday words: only in front of a flag or a path, or of an order and one of these ("go build ./cmd").
    static let commandsAndWords: Set<String> = [
        "cat", "kill", "find", "echo", "touch", "tail", "head", "sort", "cut", "make", "open", "export", "source", "zip", "node", "python3", "vi", "nano", "go", "swift",
        "top", "less", "more", "which", "man", "time", "watch", "date", "ping", "dig", "type", "say", "code", "sed", "sh", "du", "df", "su", "test", "diff",
    ]
    /// Where the sentence around a command goes on, beside the small words (`notANoun`).
    static let endsACommand: Set<String> = [
        "fails", "failed", "works", "worked", "breaks", "broke", "shows", "showed", "says", "said", "gives", "gave", "returns", "returned", "takes", "took",
        "please", "first", "again", "instead", "later", "tomorrow", "yesterday", "before", "after", "until", "without", "seems", "looks", "runs", "hangs",
    ]
    /// Signs between commands and in programs.
    static let operators: Set<String> = ["&&", "||", "|", ">", ">>", "<", "<<", "=", "==", "!=", "=>", "->", "+=", "-=", ":="]
    static let opensAnOrderToADatabase: Set<String> = ["select", "insert", "update", "delete", "create", "alter", "drop"]
    static let ordersToADatabase: Set<String> = opensAnOrderToADatabase.union(["from", "into", "set", "table", "where", "values", "join", "index", "database"])

    /// What a number counts. (Not "in", "a" and "m", which are more often something else behind one.)
    static let units: Set<String> = [
        "am", "pm", "mg", "g", "kg", "km", "cm", "mm", "ml", "l", "cl", "oz", "lb", "lbs", "mi", "ft", "yd", "mph", "kph", "kmh", "kb", "mb", "gb", "tb",
        "hz", "khz", "mhz", "ghz", "kw", "kwh", "mah", "degrees", "percent", "euro", "euros", "dollar", "dollars", "pound", "pounds", "cent", "cents", "pence",
        "yen", "franc", "francs", "crowns", "bucks", "quid", "gram", "grams", "kilo", "kilos", "kilogram", "kilograms", "kilometer", "kilometers", "kilometre",
        "kilometres", "meter", "meters", "metre", "metres", "centimeters", "centimetres", "millimeters", "millimetres", "mile", "miles", "foot", "feet", "inch",
        "inches", "yard", "yards", "liter", "liters", "litre", "litres", "gallon", "gallons", "pint", "pints", "cup", "cups", "ounce", "ounces", "ton", "tons",
        "tonnes", "spoons", "tablespoons", "teaspoons", "second", "seconds", "minute", "minutes", "hour", "hours", "day", "days", "night", "nights", "week", "weeks",
        "month", "months", "year", "years", "decades", "hundred", "thousand", "million", "billion", "trillion", "secs", "mins", "hrs", "hr", "min", "sec",
    ]
    /// The number a word stands for.
    static let valueOfANumber: [String: Int] = {
        var values: [String: Int] = [
            "zero": 0, "once": 1, "twice": 2, "dozen": 12, "hundred": 100, "thousand": 1000, "million": 1_000_000, "billion": 1_000_000_000,
            "trillion": 1_000_000_000_000, "hundreds": 100, "thousands": 1000, "millions": 1_000_000, "billions": 1_000_000_000,
        ]
        let ones = [
            ("one", "first"), ("two", "second"), ("three", "third"), ("four", "fourth"), ("five", "fifth"), ("six", "sixth"), ("seven", "seventh"),
            ("eight", "eighth"), ("nine", "ninth"), ("ten", "tenth"), ("eleven", "eleventh"), ("twelve", "twelfth"), ("thirteen", "thirteenth"),
            ("fourteen", "fourteenth"), ("fifteen", "fifteenth"), ("sixteen", "sixteenth"), ("seventeen", "seventeenth"), ("eighteen", "eighteenth"),
            ("nineteen", "nineteenth"),
        ]
        let tens = [
            ("twenty", "twentieth"), ("thirty", "thirtieth"), ("forty", "fortieth"), ("fifty", "fiftieth"), ("sixty", "sixtieth"), ("seventy", "seventieth"),
            ("eighty", "eightieth"), ("ninety", "ninetieth"),
        ]
        for (k, words) in ones.enumerated() { (values[words.0], values[words.1]) = (k + 1, k + 1) }
        for (k, words) in tens.enumerated() { (values[words.0], values[words.1]) = (10 * k + 20, 10 * k + 20) }
        return values
    }()
    /// Of each of these groups one is meant, and no other.
    static let oneOfAKind: [Set<String>] = [
        weekdays, months, ["today", "tomorrow", "yesterday", "tonight"], ["morning", "noon", "afternoon", "evening", "night", "midnight"], ["am", "pm"],
        ["left", "right"], ["north", "south", "east", "west"],
    ]
    /// Who is spoken of, as a number for each person. "Who" and "whose" ask, and are not in it.
    static let whoItIs: [String: Int] = {
        var who: [String: Int] = [:]
        for (k, words) in [
            ["i", "me", "my", "mine", "myself"], ["you", "your", "yours", "yourself", "yourselves"], ["he", "him", "his", "himself"], ["she", "her", "hers", "herself"],
            ["it", "its", "itself"], ["we", "us", "our", "ours", "ourselves"], ["they", "them", "their", "theirs", "themselves"],
        ].enumerated() {
            for word in words { who[word] = k }
        }
        return who
    }()

    /// Words that say no, beside those with "n't".
    static let wordsThatSayNo: Set<String> = ["not", "no", "never", "none", "nobody", "nothing", "nowhere", "neither", "nor", "cannot", "without"]
    static let helpersWithANo: Set<String> = [
        "do", "does", "did", "is", "are", "was", "were", "has", "have", "had", "can", "could", "will", "would", "should", "must", "need", "might",
    ]
    /// What makes the opposite of a word when it stands in front of it, and of which words. An empty list: of any.
    static let opposites: [(front: String, of: Set<String>)] = [
        ("un", []), ("ir", []), ("il", []),
        ("im", ["possible", "possibly", "patient", "mature", "polite", "perfect", "probable", "practical", "mobile", "moral", "mortal", "balance", "proper", "partial"]),
        ("in", [
            "correct", "correctly", "visible", "complete", "direct", "directly", "active", "valid", "secure", "formal", "accurate", "appropriate", "capable",
            "convenient", "dependent", "effective", "efficient", "experienced", "sane", "sufficient", "tolerant", "definite", "considerate", "consistent",
            "decisive", "accessible", "eligible", "stable", "frequent", "significant", "sensitive", "equality",
        ]),
        ("dis", [
            "agree", "agrees", "agreed", "agreement", "like", "likes", "liked", "connect", "connects", "connected", "appear", "appears", "appeared", "allow",
            "allows", "allowed", "approve", "approves", "approved", "honest", "advantage", "advantages", "respect", "trust", "obey", "continue", "continued",
            "satisfied", "loyal", "comfort", "able", "abled", "similar", "organized", "organised", "qualified",
        ]),
    ]

    // MARK: Who does it, and what is asked or done

    static let subjectPronouns: Set<String> = ["i", "you", "he", "she", "we", "they"]
    /// What somebody wants, thinks or feels: verbs for sure, and nothing a number or a machine does.
    static let verbsOfTheMind: Set<String> = [
        "want", "need", "like", "love", "hate", "know", "think", "believe", "hope", "wish", "feel", "agree", "prefer", "remember", "understand",
    ]
    /// Behind these somebody is made or seen to do something: "let them go", "we saw her leave".
    static let verbsThatHaveItDone: Set<String> = [
        "let", "lets", "letting", "make", "makes", "made", "making", "help", "helps", "helped", "helping", "see", "saw", "seen", "seeing",
        "hear", "heard", "watch", "watched", "watching",
    ]
    /// ...and behind these somebody is left or wanted in some way: "we found him locked out".
    static let verbsThatLeaveSomebodySo: Set<String> = [
        "find", "found", "keep", "kept", "get", "got", "getting", "leave", "left", "want", "wanted", "have", "had",
    ]
    /// Behind these somebody gets something: "give them water".
    static let verbsThatGive: Set<String> = [
        "give", "gives", "gave", "giving", "bring", "brings", "brought", "send", "sends", "sent", "show", "shows", "showed", "buy", "bought",
        "offer", "offered", "sell", "sold", "make", "made", "get", "got",
    ]
    /// Words that open the clause that comes first: "when I ask he says no".
    static let opensTheClauseInFront: Set<String> = [
        "if", "when", "whenever", "until", "till", "once", "before", "after", "while", "because", "since", "unless", "as", "though", "although",
    ]

    /// Said beside the sentence, at its end: "it was cheaper then lol".
    static let saidAside: Set<String> = ["thanks", "thx", "lol", "haha", "huh", "tho", "tbh", "ok", "okay", "yeah", "please", "sorry"]
    /// Words in front of a line that is meant for somebody: "thanks everyone have a nice evening".
    static let greetings: Set<String> = ["thanks", "bye", "goodbye", "goodnight", "morning", "night", "evening", "cheers", "welcome", "yo", "and"]
    /// People who are called by these words: "mom you seen my keys".
    static let wordsSpokenTo: Set<String> = ["mom", "mum", "dad", "grandma", "grandpa", "bro", "dude", "man", "babe", "guys", "buddy", "boss", "sir", "honey"]

    /// What is said of a person and never of a number: "I is tired" is a slip, "i is negative" speaks of a variable.
    static let howAPersonIs: Set<String> = [
        "tired", "hungry", "thirsty", "happy", "sad", "sick", "sorry", "glad", "angry", "afraid", "scared", "sure", "ready", "busy", "late",
        "bored", "excited", "worried", "married", "alone", "home", "here", "able", "from", "very", "so", "really",
    ]
    /// Words of somebody who writes about a program: "i starts at zero", "the loop ends when i reaches n".
    static let wordsAboutACounter: Set<String> = [
        "loop", "loops", "index", "array", "counter", "zero", "null", "nil", "value", "variable", "iteration", "reaches", "equals", "exceeds", "0",
        "j", "k", "n", "x", "y",
    ]
    /// Programs that take "i" as a command: "npm i".
    static let programsWithTheCommandI: Set<String> = ["npm", "pnpm", "yarn", "bun"]

    /// Behind "is" these say what is to be done, when one of them is what the sentence is about: "the
    /// plan is move in June".
    static let whatIsToBeDone: Set<String> = [
        "what", "whatever", "thing", "step", "plan", "goal", "job", "idea", "aim", "trick", "point", "option", "way", "task", "rule", "advice",
        "solution", "choice", "best",
    ]
    /// Verbs that say how a thing is as they stand: "the shop is open on Sunday".
    static let verbsThatSayHowItIs: Set<String> = [
        "open", "clean", "clear", "dry", "free", "complete", "separate", "empty", "present", "live", "warm", "cool", "slow", "calm", "correct",
        "secure", "welcome", "direct", "double", "equal", "fit", "lower", "narrow", "blind", "secret", "content", "quiet", "wet", "alert",
    ]
    /// Verbs of what nobody does to anything: a train is not "arrived".
    static let verbsWithoutAnObject: Set<String> = [
        "arrive", "happen", "go", "come", "stay", "live", "sleep", "sit", "stand", "work", "rain", "snow", "wait", "seem", "die", "fall", "walk",
        "talk", "laugh", "smile", "cry", "rest", "fun",
    ]
    /// Words with an -ing form in the dictionary that are hardly ever a verb ("evening", "outing").
    static let hardlyEverAVerb: Set<String> = [
        "last", "home", "back", "please", "well", "like", "right", "long", "even", "down", "out", "off", "over", "time", "past", "round",
    ]

    // MARK: Names and capitals

    /// Words written with a capital that are not the name of a person: days, months, languages
    /// and peoples, a few holidays. A misspelt one may be repaired ("Febuary", "Engish"); any
    /// other word typed with a capital may be somebody's name and is left alone.
    static let capitalisedWordsThatAreNotNames: Set<String> = [
        "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
        "january", "february", "march", "april", "june", "july", "august", "september",
        "october", "november", "december",
        "english", "french", "german", "spanish", "italian", "portuguese", "dutch", "russian",
        "chinese", "japanese", "korean", "arabic", "hebrew", "greek", "turkish", "polish",
        "swedish", "norwegian", "danish", "finnish", "irish", "scottish", "british", "american",
        "canadian", "australian", "indian", "mexican", "brazilian", "european", "african", "asian",
        "christmas", "easter", "halloween", "thanksgiving",
    ]

    /// Given names that are an everyday word as well. At the start of a sentence nothing tells
    /// the two apart, so such a first word is never exchanged for another word.
    static let givenNamesThatAreWords: Set<String> = [
        "angel", "will", "rose", "mark", "bill", "grace", "hope", "faith", "joy", "may", "april",
        "june", "august", "art", "dawn", "eve", "frank", "jack", "pat", "rob", "sue", "ray",
        "rich", "don", "herb", "lance", "miles", "norm", "chase", "drew", "dean", "earl", "gene",
        "guy", "nick", "penny", "summer", "autumn", "holly", "ivy", "lily", "daisy", "iris",
        "olive", "pearl", "ruby", "amber", "crystal", "jade", "christian", "destiny", "harmony",
        "melody", "wade", "ward", "cliff", "dale", "glen", "heath", "reed", "brook", "carol",
        "sandy", "rusty", "skip", "bob", "josh", "victor", "patience", "charity", "chance",
    ]

    /// More of them, as macOS takes many names in small letters for words, and some that are too short to ask it about (it takes "Ot" and "Wa"
    /// for names too). Only for what goes in without being asked (`SureFixes.mayTakeAName`): one that is missing here costs more than one too many.
    static let moreGivenNames: Set<String> = [
        "abe", "ace", "al", "alan", "alex", "alf", "ali", "amy", "ana", "andy", "ann", "anna", "anne", "barney", "bart", "bea", "becky", "bella",
        "ben", "benny", "bert", "bess", "beth", "betsy", "betty", "billie", "billy", "bo", "bobby", "brad", "brandy", "bret", "brett", "bruce",
        "bruno", "bryan", "bud", "carl", "cary", "casey", "cat", "cath", "chad", "chip", "chuck", "clara", "clark", "clay", "clem", "connie",
        "cora", "curt", "cy", "dan", "dana", "danny", "dave", "deb", "del", "dick", "di", "dirk", "dolly", "donna", "donnie", "dora", "dot", "doug",
        "duke", "dustin", "ed", "eddie", "eddy", "elle", "ella", "ellie", "emma", "erin", "ethan", "eva", "fay", "flo", "fran", "fred", "gail",
        "gale", "gary", "gill", "ginny", "gladys", "glenn", "graham", "grant", "greg", "gus", "hal", "hank", "harry", "hattie", "hazel", "heather",
        "hector", "henry", "hugh", "hugo", "hunter", "hu", "ian", "ida", "ike", "ira", "jackie", "jake", "jan", "jane", "jared", "jay", "jean", "jeff",
        "jen", "jenny", "jerry", "jess", "jessie", "jill", "jim", "jimmy", "jo", "jock", "joe", "joel", "joey", "john", "johnny", "jon", "jordan",
        "jose", "juan", "judy", "jules", "julie", "jun", "kate", "kay", "ken", "kim", "kirk", "kit", "kitty", "kurt", "kyle", "lana", "lars",
        "laura", "laurel", "lea", "lee", "len", "lena", "leo", "les", "lewis", "lex", "li", "lia", "liam", "lisa", "liz", "liza", "lola", "lou", "louie",
        "louis", "lucy", "luke", "lyle", "lynn", "mac", "maggie", "mandy", "manny", "mara", "marge", "maria", "marie", "martin", "mary", "mat",
        "matt", "maud", "max", "maya", "meg", "mel", "merry", "mia", "mick", "mike", "milo", "mimi", "mitch", "mo", "moe", "molly", "monty", "morris",
        "moses", "murray", "nan", "nancy", "nat", "nate", "ned", "nell", "neville", "nikki", "nina", "noel", "nora", "norma", "ole", "otto",
        "owen", "paddy", "pam", "patsy", "patty", "paul", "peg", "peggy", "per", "percy", "perry", "peter", "phil", "phill", "pip", "polly",
        "raj", "ralph", "ram", "ramona", "randy", "rex", "rick", "ricky", "rita", "robbie", "robin", "rod", "roger", "roman", "ron",
        "rory", "ross", "roxy", "roy", "russ", "ruth", "sal", "sally", "sam", "sara", "saul", "scott", "sean", "seth", "shaw", "shay", "sheila",
        "shelly", "sherry", "sid", "skye", "sonny", "stan", "stella", "stew", "stu", "suzy", "tad", "tai", "tam", "tamar", "tammy", "tania",
        "tanya", "tara", "ted", "terry", "tess", "thad", "theo", "tim", "timmy", "tina", "toby", "todd", "tom", "tommy", "toni", "tony", "tor",
        "tori", "tracy", "travis", "trent", "trevor", "trey", "tricia", "troy", "ty", "tyler", "uri", "urs", "val", "van", "vance", "vera", "vi", "vic",
        "vicky", "vince", "vivian", "walt", "wanda", "warren", "wendy", "wes", "willie", "willow", "wilma", "win", "winnie", "woody", "yu",
        "zach", "zoe",
    ]

    /// Abbreviations that are written in capitals in a sentence. Only these are put into
    /// capitals; a command or a short name typed small ("npm", "ssh", "tsc") stays as typed.
    static let abbreviationsInCapitals: Set<String> = [
        "vpn", "usb", "pdf", "url", "api", "sdk", "cpu", "gpu", "ssd", "hdd", "html", "css",
        "xml", "csv", "sql", "dns", "http", "https", "faq", "fyi", "asap", "ceo", "cto", "cfo",
        "tv", "dvd", "gps", "sms", "atm", "nasa", "fbi", "usa", "uk", "eu", "diy", "dna", "llm",
        "ocr", "png", "jpg", "jpeg", "svg", "lcd", "oled", "utc", "gmt",
    ]

    /// Two words that are often typed as one. Only these are split; any other word the
    /// dictionary does not know may be a host name, a user name or a code ("buildbox", "webadmin").
    static let writtenAsOne: [String: [String]] = [
        "everytime": ["every", "time"], "alot": ["a", "lot"], "noone": ["no", "one"],
        "aswell": ["as", "well"], "rightnow": ["right", "now"], "atleast": ["at", "least"],
        "infact": ["in", "fact"], "eachother": ["each", "other"], "incase": ["in", "case"],
        "ofcourse": ["of", "course"], "thankyou": ["thank", "you"], "eventhough": ["even", "though"],
        "infront": ["in", "front"], "abit": ["a", "bit"], "alittle": ["a", "little"],
        "aslong": ["as", "long"], "upto": ["up", "to"], "ontop": ["on", "top"],
        "highschool": ["high", "school"], "goodmorning": ["good", "morning"],
        "lastnight": ["last", "night"],
    ]

    // MARK: For a model that was measured (GrammarGuardMeasured.swift)

    /// Words that sound alike and are not among `confusableGroups`: the check cannot tell which
    /// one a sentence needs, a model that was measured can.
    static let soundAlikeGroups: [[String]] = [
        ["stair", "stare"], ["rain", "rein", "reign"], ["boar", "bore"], ["loss", "lost"], ["cell", "sell"],
        ["cent", "scent", "sent"], ["wine", "whine"], ["flea", "flee"], ["broach", "brooch"], ["martial", "marshal"],
        ["incidence", "incidents"], ["packed", "pact"], ["sighed", "side"], ["dough", "doe"], ["rational", "rationale"],
        ["read", "red"], ["ate", "eight"], ["feat", "feet"], ["blew", "blue"], ["aid", "aide"], ["air", "heir"],
        ["ant", "aunt"], ["ball", "bawl"], ["beach", "beech"], ["beat", "beet"], ["berry", "bury"],
        ["bolder", "boulder"], ["bridal", "bridle"], ["ceiling", "sealing"], ["chilly", "chili"], ["clause", "claws"],
        ["crews", "cruise"], ["days", "daze"], ["dew", "due"], ["fairy", "ferry"], ["feint", "faint"], ["fir", "fur"],
        ["foul", "fowl"], ["gait", "gate"], ["genes", "jeans"], ["groan", "grown"], ["guessed", "guest"],
        ["hail", "hale"], ["hair", "hare"], ["hall", "haul"], ["higher", "hire"], ["hoarse", "horse"],
        ["knead", "need"], ["lain", "lane"], ["loan", "lone"], ["main", "mane"], ["manner", "manor"],
        ["medal", "metal", "meddle"], ["missed", "mist"], ["morning", "mourning"], ["muscle", "mussel"],
        ["naval", "navel"], ["oar", "ore"], ["pail", "pale"], ["palate", "palette"], ["pause", "paws"],
        ["plum", "plumb"], ["profit", "prophet"], ["raise", "rays"], ["raw", "roar"], ["root", "route"],
        ["sew", "sow"], ["shoot", "chute"], ["soared", "sword"], ["straight", "strait"], ["sweet", "suite"],
        ["tear", "tier"], ["tide", "tied"], ["toe", "tow"], ["vale", "veil"], ["vary", "very"], ["wail", "whale"],
        ["ware", "wear"], ["warn", "worn"], ["rote", "wrote"], ["bread", "bred"], ["cellar", "seller"],
        ["creak", "creek"], ["dying", "dyeing"], ["flew", "flu"], ["foreword", "forward"], ["heroin", "heroine"],
        ["peal", "peel"], ["peer", "pier"], ["praise", "prays"], ["stile", "style"], ["throne", "thrown"],
        ["toad", "towed"], ["wet", "whet"], ["lid", "led"],
    ]
    static let soundAlike: [String: Set<String>] = {
        var partners: [String: Set<String>] = [:]
        for group in soundAlikeGroups {
            for word in group { partners[word, default: []].formUnion(group.filter { $0 != word }) }
        }
        return partners
    }()

    /// Words of a group that stay a matter of the words around them, whatever a model says.
    static let onlyWhereTheSentenceShowsIt: Set<String> = [
        "their", "there", "they're", "your", "you're", "peace", "piece", "then", "than", "to", "too", "two", "for", "four",
        "of", "off", "and", "an", "whose", "who's", "well", "we'll", "ill", "i'll", "hell", "he'll", "shell", "she'll",
        "immigrate", "emigrate", "no", "know", "one", "won",
    ]

    /// In front of "series" and hardly ever in front of a "serious" that ends there.
    static let beforeSeries: Set<String> = [
        "the", "whole", "entire", "first", "second", "third", "last", "next", "new", "old", "tv", "television", "web", "drama",
        "book", "comedy", "crime", "mini", "each", "every", "another", "favorite", "favourite", "netflix", "blog", "photo", "podcast",
        "video", "seminar", "lecture", "documentary", "concert", "fantasy", "film", "test", "limited", "original", "popular", "older",
        "earlier", "previous", "final",
    ]
    /// In front of "series" and never in front of "serious" with a noun behind it ("the web series problem").
    static let beforeSeriesOnly: Set<String> = [
        "tv", "television", "web", "drama", "book", "comedy", "crime", "mini", "netflix", "favorite", "favourite", "whole", "entire",
        "each", "every", "two", "three", "world", "time",
    ]
    /// What a series does, or what is told about it.
    static let whatASeriesDoes: Set<String> = [
        "starts", "ends", "begins", "runs", "has", "had", "will", "would", "finale", "airs", "comes", "goes", "gets", "got", "tells",
        "follows", "stars", "premieres", "continues", "returns", "loses", "knows", "covers", "premiere", "episode", "episodes", "available",
    ]
    /// What is serious, and what no series is called after: "a serious mistake".
    static let thingsThatAreSerious: Set<String> = [
        "mistake", "mistakes", "problem", "problems", "illness", "accident", "accidents", "injury", "injuries", "trouble", "doubt",
        "doubts", "concern", "concerns", "damage", "harm", "crime", "crimes", "offense", "offence", "matter", "conversation", "talk",
        "consequences", "threat", "risk", "risks", "condition", "discussion", "disease", "danger", "situation", "error", "errors",
        "delay", "delays", "relationship", "burn", "burns", "wound", "flaw", "flaws", "warning", "complaint", "complaints", "allegations",
        "gap", "gaps", "attention", "answer", "tone", "face", "note", "attempt", "question", "questions", "issue", "issues", "offer", "chat", "work", "money",
    ]
    static let numberWords: Set<String> = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]
    /// Verbs that say what somebody or something is, like the forms of "be": "looks serious".
    static let saysHowItIs: Set<String> = [
        "feel", "feels", "felt", "feeling", "look", "looks", "looked", "looking", "seem", "seems", "seemed", "sound", "sounds", "sounded",
        "smell", "smells", "smelled", "smelt", "taste", "tastes", "tasted", "become", "becomes", "became", "becoming", "get", "gets",
        "got", "getting", "gotten", "stay", "stays", "stayed", "keep", "keeps", "kept", "remain", "remains", "remained", "turn", "turns",
        "turned", "grow", "grows", "grew", "appear", "appears", "appeared", "prove", "proved",
    ]
    /// Verbs behind which one word says what somebody was like, and not how it was done: "he died
    /// happy", "she arrived safe", "act natural".
    static let leavesSomebodySomehow: Set<String> = [
        "die", "dies", "died", "act", "acts", "acted", "arrive", "arrived", "arrives", "come", "comes", "came", "leave", "leaves", "left",
        "return", "returned", "sit", "sits", "sat", "stand", "stands", "stood", "lie", "lay", "sleep", "sleeps", "slept", "marry", "married",
        "make", "makes", "made", "find", "found", "leave", "eat", "eats", "ate", "buy", "sell", "think", "run", "runs", "ran", "live",
        "lives", "lived", "born", "break", "broke", "hold", "held", "play", "plays", "played", "wake", "woke", "call", "called", "want",
        "like", "have", "has", "had", "shine", "shone", "fly", "flew", "drink", "drank", "serve", "served", "cut", "paint", "painted",
    ]
    /// When something is done, or how soon: no noun that a word in front of it could describe.
    static let whenItIsDone: Set<String> = timeAdverbs.union(weekdays).union([
        "morning", "afternoon", "evening", "night", "week", "weekend", "month", "year", "summer", "winter", "spring", "autumn", "fall", "time", "way",
    ])
    static let timeAdverbs: Set<String> = [
        "today", "tonight", "tomorrow", "yesterday", "now", "then", "once", "again", "later", "soon", "always", "often", "sometimes",
        "usually", "already", "yet",
    ]

    /// With "ly" these are another word ("hardly", "lately"), or they say how something is done as
    /// they stand ("drive slow").
    static let withLyAnotherWord: Set<String> = [
        "hard", "late", "near", "high", "deep", "close", "short", "fair", "right", "wrong", "loud", "tight", "slow",
        "clean", "even", "free", "flat", "just", "most", "like", "live", "love", "friend", "time", "week", "month",
        "year", "hour", "lone", "cost", "order", "elder", "kind", "sick", "dead", "home", "part", "sharp", "wide",
        "scarce", "present", "main", "large", "certain", "safe", "easy",
    ]

    /// Small words that run together with the word beside them when the space is missed.
    static let smallWordsRunTogether: Set<String> = [
        "a", "i", "the", "of", "to", "is", "are", "was", "were", "be", "been", "has", "have", "had", "will", "would",
        "could", "should", "can", "did", "does", "do", "and", "or", "that", "this", "these", "those", "there", "what",
        "which", "who", "how", "when", "where", "why", "for", "with", "from", "at", "by", "in", "on", "than", "then",
        "if", "it", "he", "she", "we", "they", "you", "me", "him", "her", "us", "them", "my", "your", "his", "our",
        "their", "its", "as", "an", "about", "before", "after", "because", "while", "until", "whether", "any", "all",
        "some", "every", "need", "already", "still", "just", "very",
    ]

    /// Of these, the ones no machine or project is called with at the end.
    static let neverTheEndOfAName: Set<String> = [
        "the", "of", "and", "my", "your", "his", "her", "our", "their", "was", "were", "is", "are", "to", "a", "an", "than",
        "with", "from", "that", "this", "have", "has", "had", "you", "we", "they",
    ]

    /// A sentence with one of these speaks of machines, projects and logins, and a word nobody
    /// knows in it is what one of them is called.
    static let nameNamesFollow: Set<String> = [
        "called", "named", "rename", "server", "servers", "host", "hosts", "machine", "repo", "repository", "branch",
        "branches", "deploy", "push", "pull", "container", "cluster", "database", "variable", "package", "folder",
        "user", "username", "login", "log", "logged", "ssh", "script", "app", "apps", "site", "website", "channel",
        "service", "domain", "module", "library", "command", "commit", "ticket", "config", "cron", "router", "function",
    ]

    /// What a sentence opens with. A first word that nobody knows may be a name; it becomes one
    /// of these and nothing else.
    static let wordsASentenceOpensWith: Set<String> = [
        "the", "this", "that", "these", "those", "there", "their", "they", "then", "can", "could", "you", "your", "we",
        "he", "she", "it", "his", "her", "our", "my", "is", "are", "was", "were", "am", "do", "does", "did", "have",
        "has", "had", "will", "would", "should", "what", "when", "where", "who", "why", "how", "which", "and", "but",
        "so", "if", "in", "on", "at", "for", "to", "by", "from", "with", "as", "or", "not", "no", "yes", "just", "all",
        "any", "some", "let", "also", "please", "thanks", "after", "before", "because", "since", "while", "every",
        "here", "one", "many", "most", "now", "only", "maybe", "everyone", "someone", "nobody",
    ]

    /// Names, and initials people type small, whose letters are those of a small word in another
    /// order ("aws" is not "was").
    static let shortNames: Set<String> = [
        "aws", "ian", "noa", "ana", "eda", "tim", "jim", "tom", "ted", "ned", "bob", "rob", "ron", "don", "dan", "sam",
        "max", "ben", "ken", "len", "lee", "leo", "ivy", "eva", "eve", "ann", "amy", "ada", "ali", "abe", "joe", "jon",
        "kim", "kit", "lea", "liz", "lou", "lin", "mae", "meg", "mia", "nan", "nat", "nia", "pat", "pam", "peg", "ray",
        "rae", "rex", "roy", "sal", "sid", "stu", "sue", "tad", "tod", "val", "viv", "wes", "zoe", "yan", "ori", "sol",
        "bea", "tia", "gus", "hal", "ira", "uma", "una", "ute", "ma", "pa",
    ]

    /// Small words that stand twice only by mistake where the words in front leave no room for two
    /// (`standsTwiceByMistake`): more than `wordsDoubledByMistake`, which counts for every model.
    /// Never "that", "had", "her", "very", "so", "no", "never", "do", "who": those stand twice by right too often.
    static let wordsDoubledByMistakeToo: Set<String> = [
        "at", "is", "in", "on", "it", "can", "was", "are", "were", "with", "has", "have", "me", "as", "i", "but", "if",
        "by", "from", "will", "would", "should", "could", "he", "she", "this", "when", "most", "than", "about",
    ]
    /// Verbs that take such a word behind them, near or a few words on.
    static let verbsWithAPlaceWord: Set<String> = [
        "turn", "turns", "turned", "turning", "switch", "switches", "switched", "switching", "log", "logs", "logged",
        "logging", "sign", "signs", "signed", "signing", "go", "goes", "going", "went", "gone", "come", "comes", "coming",
        "came", "move", "moves", "moved", "moving", "walk", "walks", "walked", "walking", "hand", "hands", "handed",
        "check", "checks", "checked", "checking", "put", "puts", "putting", "get", "gets", "got", "getting", "let", "lets",
        "call", "calls", "called", "bring", "brings", "brought", "drop", "drops", "dropped", "fill", "fills", "filled",
        "plug", "plugged", "carry", "carries", "carried", "carrying", "keep", "keeps", "kept", "hold", "holds", "held",
        "hang", "hangs", "hung", "stay", "stays", "stayed", "stand", "stands", "stood", "pass", "passed", "run", "ran",
        "send", "sent", "give", "gave", "settle", "settled", "break", "broke", "clock", "clocked", "set", "sets", "tune",
        "tuned", "dial", "dialed", "dialled", "chip", "cut", "stop", "stopped", "try", "tried", "add", "added", "step",
        "stepped", "jump", "jumped", "climb", "climbed", "pay", "paid", "zoom", "lights", "light", "leave", "leaves", "left", "have",
        "has", "had", "want", "wants", "wanted", "need", "needs", "needed", "with", "ask", "asked", "invite", "invited", "fall", "falls",
        "fell", "join", "joined", "cave", "caved", "pop", "popped", "kick", "kicked", "tuck", "tucked", "type", "typed", "phone", "phoned",
        "write", "vote", "opt", "cash", "close", "dig", "dive", "wear", "wore", "slept", "sleep", "play", "played", "press", "pressed",
        "flip", "flipped", "power", "powered", "leaving", "having",
    ]
    /// A clause that opens with one of these can itself be what the verb speaks of ("what it is is").
    static let opensAClauseThatIsASubject: Set<String> = [
        "what", "whatever", "who", "whoever", "where", "wherever", "how", "why", "when", "which", "all", "thing", "problem",
        "point", "question", "issue", "trouble", "truth", "fact", "reason", "idea", "that",
    ]

    /// In front of a month: "in august", "last august".
    static let beforeAMonth: Set<String> = [
        "in", "since", "until", "till", "by", "last", "next", "this", "of", "during", "early", "late", "mid", "every",
        "before", "after", "from", "through",
    ]
    /// In front of "march" only these: a band marches "after the last march", and "every march" ends.
    static let beforeTheMonthOfMarch: Set<String> = ["in", "since", "until", "till", "early", "late", "mid"]

    /// What stands behind a name at the start of a sentence (with the forms of "be", the modals and
    /// any past form).
    static let whatNamesDo: Set<String> = [
        "has", "had", "does", "did", "says", "said", "wants", "likes", "needs", "knows", "thinks", "asks", "and", "or", "s",
        "just", "also", "never", "always", "gets", "got", "goes", "comes", "makes", "takes", "lives", "works", "plays",
    ]
    /// Words a sentence opens with that take a comma, beside those in "ly".
    static let wordsBeforeAComma: Set<String> = [
        "however", "therefore", "meanwhile", "otherwise", "sorry", "hello", "okay", "well", "first", "second", "third",
        "next", "besides", "instead", "anyway", "overall", "today", "tomorrow", "yesterday", "tonight", "indeed", "still",
        "sure", "great", "right", "later", "sometimes", "nevertheless", "moreover", "furthermore",
    ]

    /// Names of tools and formats, and initials, that people type small, one slip away from an everyday word. (More of
    /// them are in `FastTypoCorrector.developerLexicon`, which counts for the instant fixer as well.)
    static let technicalWords: Set<String> = [
        "canva", "deliveroo", "glovo", "dagster", "wezterm", "ghostty", "revolut",
        "semver", "tsc", "numpy", "scipy", "conda", "deno", "vite", "nuxt", "redux", "svelte", "preact", "vuex", "gitea",
        "jira", "kafka", "grafana", "kibana", "ansible", "lodash", "eslint", "webpack", "esbuild", "oauth", "jwt", "sso",
        "grpc", "tqdm", "cuda", "pytorch", "keras", "nvme", "raid", "btrfs", "zfs", "ext4", "iptables", "systemd", "crontab",
        "regex", "mutex", "async", "stderr", "chroot", "sbin", "tmpfs", "initrd", "ffmpeg", "gcc", "llvm", "cmake", "ninja",
        "gradle", "maven", "kotlin", "golang", "rustc", "elixir", "erlang", "lua", "perl", "php", "ruby", "scala", "webgl",
        "wasm", "csv", "tsv", "yml", "xml", "svg", "webp", "repl", "noqa", "mypy", "flake8", "pylint", "tox", "venv", "poetry",
        "kpi", "okr", "roi", "eta", "crm", "erp", "mri", "gps", "ceo", "cfo", "cto", "faq", "pdf", "eod", "eow", "asap", "diy",
        "rsvp", "ngo", "vat", "iban", "isbn", "hdmi", "nas", "vps", "saas", "seo", "cms", "pos", "sla", "nda", "rfp",
        "emr", "hsa", "fsa", "oled", "qled", "lcd", "otp", "pto", "cve", "roas", "gpa", "cpa", "fda", "epa", "irs", "ssn", "isp", "lsat",
        "mcat", "gmat", "gre", "apr", "hoa", "tsa", "ekg", "ecg", "gdp", "dna", "rna", "cpi", "nps", "cpc", "cpm", "cpu", "gpu", "ctr", "arr", "mrr", "aov",
        "adhd", "ocd", "ptsd", "icu", "emt", "ivf", "iud", "hiv", "std", "uti", "bmi", "mba", "phd", "usps", "dhl", "dmv", "cdc", "nih", "fbi", "cia",
        "ocr", "rma", "hvac", "ide", "nfc", "rfid", "atm", "fyi",
        "bbc", "cnn", "nbc", "cbs", "hbo", "espn", "nyc", "jfk", "lax", "sfo", "aca", "aarp", "aaa", "ada", "bmw", "kfc", "nba", "nfl", "mlb", "nhl", "ufc",
        "nasa", "nato", "nsa", "dhs", "nhs", "dvd", "ssd", "hdd", "ram", "usb", "vpn", "dns", "url", "api", "sdk", "sql", "css", "html", "msa", "ngl", "iykyk", "tbf",
        "ootd", "nft", "etf", "ipo", "llc", "ceu", "pta", "esl", "gps", "suv", "bpm", "spf", "keymap", "iostream", "iostreams", "tado", "sonos",
    ]

    /// Slips that stand as well for one small word as for another ("the" or "that", "the" or
    /// "this", "the" or "when"): a wrong guess reads like a right sentence.
    static let halfOfTwoWords: Set<String> = ["tha", "ths", "whe"]

    /// Of the words that sound alike, the ones nobody types who did not mean them: "whet your appetite",
    /// "the rein broke", "hale and hearty". The everyday twin is never put in their place.
    static let rareTwins: Set<String> = [
        "whet", "rein", "hale", "peal", "plumb", "stile", "rote", "knead", "bawl", "beet", "mussel", "feint", "fir", "fowl", "gait",
        "lain", "mane", "oar", "doe", "dyeing", "wail", "creak", "hare", "strait", "vale", "chute", "pail",
    ]

    /// The small words sentences are made of. Two letters that changed places in a word of two or
    /// three letters make one of these, or the word is let be: "ihs" is "his", and "bao" is not "boa".
    static let smallWordsOfEverySentence: Set<String> = [
        "the", "to", "is", "of", "and", "you", "for", "was", "his", "her", "him", "not", "can", "in", "on", "at", "or", "it", "so", "do",
        "he", "she", "my", "me", "we", "us", "are", "has", "had", "but", "all", "how", "who", "now", "its", "out", "up", "be", "by", "as",
        "if", "no", "go", "an", "am", "our", "did", "get", "got", "say", "one", "two", "yes", "any", "off", "too", "day", "new", "old",
        "why", "way", "see", "let", "may", "use", "car", "says", "with", "this", "that", "from", "have", "they", "them", "then", "than",
        "when", "what", "will", "your", "just", "over", "been", "were", "there", "their", "which", "could", "would", "should", "about",
    ]
    /// Of the words that are no nouns, those that do follow an article: "the very end", "a while", "a must".
    static let standsBehindAnArticle: Set<String> = ["very", "only", "most", "more", "many", "still", "all", "every", "one", "way", "day", "use", "how", "why",
        "while", "must", "will", "can", "go", "do", "make", "now", "so", "let", "get"]

    /// Behind one of these a person is named.
    static let verbsWithAPerson: Set<String> = [
        "ask", "asks", "asked", "tell", "tells", "told", "met", "thank", "thanks", "call", "called", "text", "texted", "email", "emailed",
        "invite", "invited", "gave", "give", "hi", "hey", "hello", "dear", "bye",
    ]

    /// "whos next", "whos home tonight": behind "who's", beside the words behind every contraction.
    static let behindWhoIs: Set<String> = ["next", "back", "got", "home", "left", "online", "awake", "asleep", "alive", "sick", "first", "last", "new", "with", "to"]
    /// "i know your busy", "what your doing": words that a clause with "you" follows.
    static let beforeAClauseWithYou: Set<String> = [
        "know", "bet", "say", "says", "said", "heard", "glad", "what", "where", "how", "why", "who", "everything", "whatever", "wait", "omg", "lol", "hey",
    ]
    /// In front of somebody who is named together with the writer: "with aitor and me", "it's aitor and I".
    static let beforeANameAndI: Set<String> = ["with", "between", "for", "from", "me", "you", "him", "her", "it's", "its", "both", "that's"]
    /// Things that are spoken of without an article: "lunch is ready", "is school open", "traffic was bad".
    static let standsWithoutAnArticle: Set<String> = [
        "breakfast", "brunch", "lunch", "dinner", "supper", "dessert", "coffee", "water", "school", "college", "church", "class", "work", "homework",
        "practice", "traffic", "transport", "delivery", "service", "support", "weather", "music", "money", "laundry", "luggage", "medicine",
    ]

    /// What follows "we're" and does not follow "were" at the start of a sentence.
    static let afterWeAre: Set<String> = [
        "unable", "able", "out", "not", "all", "sorry", "glad", "happy", "sure", "almost", "nearly", "still", "just", "also", "back", "done", "ready",
        "on", "in", "at", "about", "really", "so", "low", "short", "late", "here", "open", "closed", "full", "good", "fine", "home", "having",
    ]
    /// What follows "let's" beside a verb, and does not follow "lets".
    static let afterLetUs: Set<String> = ["just", "not", "all", "also", "both", "never", "please", "maybe", "start", "first", "always", "try", "see", "be"]

    /// In front of "let's" inside a line: "ok lets go", "guys lets start". Not "and": "he grabs it and lets go".
    static let beforeLetUs: Set<String> = ["ok", "okay", "so", "then", "yes", "yeah", "hey", "now", "well", "guys", "but", "please", "omg", "alright", "cool", "sure"]

    /// People who are spoken to or of without a name: "thanks everyone", "ask somebody".
    static let wordsForPeople: Set<String> = [
        "someone", "somebody", "everyone", "everybody", "anyone", "anybody", "people", "mom", "mum", "dad", "guys", "folks", "again", "anyway", "team",
        "everything", "something", "anything", "nothing", "friends", "man", "buddy", "love", "yourself", "myself", "himself", "herself", "boss", "bro", "sir", "madam", "doctor",
    ]
    /// "The shop in open": behind "is", and not behind "in".
    static let saysHowAThingIs: Set<String> = [
        "wrong", "ready", "broken", "open", "closed", "late", "early", "full", "empty", "free", "busy", "fine", "good", "bad", "not", "very",
        "too", "so", "still", "now", "almost", "already", "missing", "done", "gone", "down", "up", "out", "off", "on", "due", "over", "here", "there",
    ]
    /// Slips that a dictionary has as a word of some trade, and hardly anybody means.
    static let slipsTheDictionaryKnows: [String: String] = ["stoped": "stopped", "nows": "knows"]

    /// "One of my family": many people in one word, and no plural is missing.
    static let manyInOneWord: Set<String> = [
        "family", "staff", "team", "crew", "class", "group", "people", "kin", "stuff", "equipment", "furniture", "clothing", "gang", "cast", "company",
        "audience", "public", "press", "police", "army", "party", "band", "board", "committee", "council", "household", "circle", "own", "kind", "age",
    ]
    /// "So exited about the trip": how somebody feels, and not where they went out.
    static let howMuchItIsFelt: Set<String> = ["so", "very", "really", "super", "too", "pretty", "quite", "extremely", "more", "most", "get", "getting", "got", "feel", "feeling"]

    /// Words of the dictionary that hardly anybody means: "i ment that", "at the airpot".
    static let slipsForAnotherWord: [String: String] = ["ment": "meant", "airpot": "airport"]

    /// "Talked about about the roof": what "about" belongs to and cannot close. "Out and about about noon."
    static let takesAbout: Set<String> = [
        "talk", "talks", "talked", "talking", "think", "thinks", "thought", "thinking", "worry", "worries", "worried", "ask", "asks", "asked", "know", "knew",
        "hear", "heard", "tell", "told", "write", "wrote", "read", "dream", "care", "complain", "complained", "forget", "forgot", "learn", "learned",
    ]

    static let weekdays: Set<String> = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
    static let months: Set<String> = [
        "january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december",
    ]

    /// Verbs and adjectives that take one small word behind them, and the ones people put instead.
    static let placeWordCalledForBy: [String: (right: String, typed: Set<String>)] = {
        var all: [String: (right: String, typed: Set<String>)] = [:]
        for word in ["arrive", "arrives", "arrived", "arriving"] { all[word] = ("at", ["to"]) }
        for word in ["depend", "depends", "depended", "insist", "insists", "insisted", "rely", "relies", "relied"] { all[word] = ("on", ["of", "in", "or", "from"]) }
        for word in ["based"] { all[word] = ("on", ["in"]) }
        for word in ["congratulations", "congrats"] { all[word] = ("on", ["for"]) }
        for word in ["married"] { all[word] = ("to", ["with"]) }
        for word in ["committed"] { all[word] = ("to", ["for"]) }
        for word in ["interested"] { all[word] = ("in", ["on", "at", "for", "of"]) }
        for word in ["afraid", "scared", "tired", "proud", "capable", "aware"] { all[word] = ("of", ["from", "or", "on"]) }
        return all
    }()
    /// In front of "of", and not in front of "or" with an article behind it.
    static let beforeOf: Set<String> = [
        "care", "lot", "kind", "sort", "member", "members", "part", "side", "end", "front", "out", "because", "instead", "middle", "top",
        "bottom", "back", "rest", "couple", "bit", "piece", "copy", "owner", "beginning",
    ]

    /// Nouns with an "s" that stand in front of another noun as they are: "savings account",
    /// "sports car", "farmers market". An apostrophe makes a mistake of a right word, or at best a
    /// matter of taste.
    static let standsWithAnSBeforeANoun: Set<String> = [
        "savings", "sports", "sales", "customs", "news", "arms", "physics", "politics", "mathematics", "economics", "athletics",
        "gymnastics", "electronics", "means", "goods", "jeans", "pants", "shorts", "scissors", "glasses", "jobs", "series", "species",
        "headquarters", "thanks", "operations", "systems", "communications", "accounts", "parks", "awards", "admissions", "benefits",
        "claims", "arts", "crafts", "games", "records", "human", "farmers", "veterans", "players", "girls", "boys", "ladies", "readers",
        "writers", "visitors", "users", "customers", "workers", "members", "drinks", "materials", "resources", "services", "minutes",
        "hours", "days", "weeks", "months", "years", "others", "needs", "plans", "sciences", "humanities", "contents", "proceeds",
        "nations", "woods", "brooks", "banks", "wheels", "heads", "tails", "odds", "stairs", "outdoors", "kids",
    ]
    static let peopleOfAFamily: Set<String> = [
        "dad", "mom", "mum", "mother", "father", "brother", "sister", "grandma", "grandpa", "uncle", "aunt", "cousin", "daughter", "son",
        "today", "yesterday", "tonight", "tomorrow", "everyone", "someone", "nobody", "everybody", "somebody",
    ]

    /// Names of firms and things that are written as one word and read as two.
    static let namesThatRunTogether: Set<String> = [
        "mychart", "myspace", "mybook", "myfitnesspal", "myheritage", "wetransfer", "wework", "wechat", "webex", "theworks", "theguardian",
        "theverge", "onstar", "onlyfans", "onedrive", "onenote", "oneplus", "onelogin", "ondeck", "justeat", "justgiving", "justdial",
        "ourtime", "youtube", "yougov", "hasbro", "andover", "andor", "andor's", "iphone", "ipad", "ipod", "imac", "imessage", "icloud",
        "itunes", "ibook", "ibooks", "iwatch", "imovie", "iheart", "iheartradio", "instacart", "inbev", "indeed", "allbirds", "alltrails",
        "allstate", "allrecipes", "anydesk", "anyconnect", "anydo", "atandt", "bytedance", "beyondmeat", "upwork", "upwards", "withings",
        "whatsapp", "whowhatwear", "whereby", "howcast", "somethingawful", "everydayhealth", "everlane", "evernote", "asos", "forbes",
        "fortnite", "forever21", "fromsoftware", "petsathome", "shopathome", "takeda", "hotornot", "toysrus", "bedbath", "inandout", "theknot", "thebay", "nowthis", "everyplate", "withu",
    ]
    /// Behind "I", beside the small words and the plain verbs: "ilove", "iguess".
    static let behindTheWordI: Set<String> = ["am", "love", "like", "want", "hope", "guess", "said", "got", "mean", "went", "saw", "thought", "wish", "really", "never", "don't"]
    static let wordsOfTwoLetters: Set<String> = ["go", "up", "so", "no", "us", "ok", "do", "am", "me", "my", "by", "to", "hi", "oh"]

    /// "undo-the", "did-we", "was-frustrating": no name and no compound ends, or begins, like that.
    static let noNameEndsWith: Set<String> = [
        "the", "my", "your", "our", "their", "his", "her", "was", "were", "had", "been", "we", "they", "she", "he", "when", "because", "which",
    ]
    static let noNameBeginsWith: Set<String> = ["was", "had", "because", "whether", "they"]

    /// In front of a clause that begins with "it", and no verb that takes "it" ("once you know it").
    static let opensAClauseWithoutAVerb: Set<String> = [
        "and", "but", "or", "so", "because", "that", "if", "when", "since", "while", "though", "although", "think", "hope", "guess",
        "sure", "maybe", "ok", "okay", "yes", "yeah", "no", "well", "then", "now", "today", "yesterday", "suddenly",
    ]
    /// Words that ask, or hang a clause on a noun: the clause may close with a word of place.
    static let asksOrRelates: Set<String> = [
        "what", "whatever", "who", "whoever", "whom", "where", "wherever", "which", "whichever", "that", "how", "what's", "who's", "somewhere", "nowhere", "anywhere",
    ]
    /// Behind these "in" or "on" belongs to the place or the time that follows.
    static let takesAPlaceBehindIt: Set<String> = [
        "live", "lives", "lived", "living", "work", "works", "worked", "working", "interested", "located", "based", "born", "stuck",
        "depends", "depend", "depending", "focus", "focused", "believe", "believes", "arrive", "arrives", "arrived", "arriving", "ends", "end",
        "ended", "starts", "started", "begins", "began", "opens", "opened", "closes", "closed", "expires", "expired", "happened", "happens",
        "documented", "written", "included", "highest", "lowest", "best", "participate", "sitting",
    ]
    /// "I ordered it on on Sunday": these take what they are done to, and no word of place with it.
    static let takesAnObjectAndNoPlaceWord: Set<String> = [
        "see", "saw", "seen", "met", "meet", "order", "ordered", "buy", "bought", "book", "booked", "made", "make", "finish", "finished",
        "find", "found", "read", "watch", "watched", "copy", "copied",
    ]

    /// The British way of writing and the American one, as patterns. Both words are put through all
    /// of them and compared, so it does not matter that some hit other words as well.
    static let britishAndAmerican: [(String, String)] = [
        ("our", "or"), ("re$", "er"), ("res$", "ers"), ("ll(?=ed$|ing$|er$|ers$|or$|ors$|ful$|ment$|ments$|$)", "l"),
        ("is(?=e$|es$|ed$|ing$|er$|ers$|ation$|ations$)", "iz"), ("ys(?=e$|es$|ed$|ing$)", "yz"), ("c(?=e$|es$|ed$|ing$)", "s"),
        ("ae|oe", "e"), ("ogue", "og"), ("gement", "gment"), ("geing$", "ging"), ("ph", "f"),
    ]
    /// How an American word may be written in Britain: "color", "center", "realized", "traveled", "license". (Only guesses:
    /// of "organizer" one is "ourganizer".)
    static func british(_ american: String) -> [String] {
        [
            ("or", "our"), ("er$", "re"), ("ers$", "res"), ("iz(?=(e[sdr]?|ers|ing|ations?)$)", "is"), ("yz(?=(e[sd]?|ing)$)", "ys"),
            ("(?<=[aeiou])l(?=(ed|ing|ers?)$)", "ll"), ("ense(?=s?$)", "ence"),
        ].map { american.replacingOccurrences(of: $0, with: $1, options: .regularExpression) }.filter { $0 != american }
    }
    static let writtenBothWays: Set<Set<String>> = [
        ["grey", "gray"], ["greys", "grays"], ["mum", "mom"], ["mums", "moms"], ["tyre", "tire"], ["tyres", "tires"],
        ["kerb", "curb"], ["mould", "mold"], ["moulds", "molds"], ["sceptic", "skeptic"], ["sceptical", "skeptical"],
        ["towards", "toward"], ["afterwards", "afterward"], ["learnt", "learned"], ["dreamt", "dreamed"], ["burnt", "burned"],
        ["pyjamas", "pajamas"], ["storey", "story"], ["disc", "disk"], ["discs", "disks"], ["draught", "draft"], ["arse", "ass"],
        ["whisky", "whiskey"], ["omelette", "omelet"], ["enquiry", "inquiry"], ["enquire", "inquire"], ["ensure", "insure"],
        ["amongst", "among"], ["whilst", "while"], ["yoghurt", "yogurt"], ["cosy", "cozy"], ["plough", "plow"],
        ["gaol", "jail"], ["gaol", "goal"], ["whinge", "whine"], ["whinging", "whining"], ["whinges", "whines"], ["whinged", "whined"],
        ["round", "around"], ["loos", "loose"], ["amoxycillin", "amoxicillin"],
    ]
    /// ...of which a model that reads the sentence knows which one was meant.
    static let alikeAndTwoWords: Set<Set<String>> = [["gaol", "goal"], ["loos", "loose"], ["ensure", "insure"], ["storey", "story"],
        ["prise", "prize"], ["prised", "prized"], ["prises", "prizes"], ["prising", "prizing"], ["refilled", "refiled"], ["refilling", "refiling"],
    ]
    /// Who it is that must not do it: "lest we forget", "lest anyone ask".
    static let wordsBehindLest: Set<String> = [
        "i", "you", "he", "she", "it", "we", "they", "there", "anyone", "anybody", "someone", "somebody", "people", "the", "a", "an", "this", "that", "these", "those", "my", "your",
        "his", "her", "its", "our", "their",
    ]
    /// Said twice on purpose: "so so good", "knock knock", "well well well", "a win win". Of any other word the second one is a slip.
    static let saidTwice: Set<String> = [
        "so", "very", "really", "way", "far", "much", "many", "big", "long", "no", "yes", "now", "there", "well", "knock", "hush", "bye", "night", "ha", "hey", "ok", "okay",
        "please", "wait", "chop", "hear", "come", "win",
    ]
    /// Countries, their peoples and languages, and some states and towns: what the check may give its capital when it was typed small and
    /// misspelt ("gemrany" -> "Germany"). No given names: one more or less letter makes another person of it.
    static let placesAndPeoples: Set<String> = {
        let english = Locale(identifier: "en_US")
        let countries = Locale.Region.isoRegions.compactMap { english.localizedString(forRegionCode: $0.identifier) }
        let languages = Locale.LanguageCode.isoLanguageCodes.filter { $0.identifier.count == 2 }.compactMap { english.localizedString(forLanguageCode: $0.identifier) }
        let named = (countries + languages).map { $0.lowercased() }.filter { name in name.count >= 4 && name.allSatisfy { ("a"..."z").contains($0) } }
        return Set(named).union([
            "africa", "europe", "asia", "antarctica", "england", "scotland", "wales", "britain", "holland", "america", "korea", "palestine", "czechia", "african", "european",
            "asian", "american", "mexican", "canadian", "brazilian", "argentinian", "colombian", "chilean", "peruvian", "cuban", "egyptian", "moroccan", "nigerian", "kenyan",
            "ethiopian", "israeli", "lebanese", "syrian", "iraqi", "iranian", "indian", "pakistani", "australian", "austrian", "belgian", "swiss", "scottish", "british", "roman",
            "alabama", "alaska", "arizona", "arkansas", "california", "colorado", "connecticut", "delaware", "florida", "hawaii", "idaho", "illinois", "indiana", "iowa", "kansas",
            "kentucky", "louisiana", "maryland", "massachusetts", "michigan", "minnesota", "mississippi", "missouri", "montana", "nebraska", "nevada", "ohio", "oklahoma",
            "oregon", "pennsylvania", "tennessee", "texas", "utah", "vermont", "wisconsin", "wyoming", "amsterdam", "athens", "atlanta", "bangkok", "barcelona", "beijing",
            "berlin", "boston", "brussels", "budapest", "chicago", "copenhagen", "dallas", "denver", "dublin", "edinburgh", "frankfurt", "geneva", "hamburg", "helsinki",
            "houston", "istanbul", "jerusalem", "johannesburg", "lisbon", "london", "manchester", "melbourne", "miami", "milan", "montreal", "moscow", "munich", "oslo",
            "paris", "philadelphia", "phoenix", "prague", "rome", "seattle", "seoul", "shanghai", "singapore", "stockholm", "sydney", "tokyo", "toronto", "vancouver",
            "venice", "vienna", "warsaw", "zurich",
        ])
    }()
}
