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

    static let objectPronouns: Set<String> = ["me", "him", "her", "us", "them"]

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

    /// Forms of "be", with the contractions that end in one.
    static let beForms: Set<String> = [
        "am", "is", "are", "was", "were", "be", "been", "being", "isn't", "aren't", "wasn't",
        "weren't", "i'm", "you're", "we're", "they're", "he's", "she's", "it's", "that's",
        "there's", "who's", "what's",
    ]

    /// Words that say the sentence is about the past. Only then may a verb be moved into the past.
    static let pastMarkers: Set<String> = [
        "yesterday", "ago", "was", "were", "did", "had", "wasn't", "weren't", "didn't", "hadn't",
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

    /// Words after which an article is not missing, because they already do its work.
    static let determiners: Set<String> = [
        "a", "an", "the", "this", "that", "these", "those", "my", "your", "his", "her", "its",
        "our", "their", "some", "any", "no", "every", "each", "whole", "awful", "quite",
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

    /// A contraction and the two words it stands for. A reply with "you are" for "your"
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

    /// Words that say where: "its on the way", "its in the box". A possessive "its" has a noun
    /// behind it, never one of these.
    static let placeWords: Set<String> = [
        "on", "in", "at", "for", "from", "with", "by", "under", "over", "near", "out", "up",
        "down", "off", "behind", "inside", "outside", "between", "around",
    ]

    /// Words that flip what a sentence says when one is put for another. The model has to be
    /// surer of these than of an ordinary word.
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
    /// Said beside the sentence, at its end: "it was cheaper then lol".
    static let saidAside: Set<String> = ["thanks", "thx", "lol", "haha", "huh", "tho", "tbh", "ok", "okay", "yeah", "please", "sorry"]
    /// Words in front of a line that is meant for somebody: "thanks everyone have a nice evening".
    static let greetings: Set<String> = ["thanks", "bye", "goodbye", "goodnight", "morning", "night", "evening", "cheers", "welcome", "yo", "and"]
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

    // MARK: Words that sound or look alike

    /// Words that sound alike and are not among `confusableGroups`.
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

    static let timeAdverbs: Set<String> = [
        "today", "tonight", "tomorrow", "yesterday", "now", "then", "once", "again", "later", "soon", "always", "often", "sometimes",
        "usually", "already", "yet",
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

    /// The small words sentences are made of. Two letters that changed places in a word of two or
    /// three letters make one of these, or the word is let be: "ihs" is "his", and "bao" is not "boa".
    static let smallWordsOfEverySentence: Set<String> = [
        "the", "to", "is", "of", "and", "you", "for", "was", "his", "her", "him", "not", "can", "in", "on", "at", "or", "it", "so", "do",
        "he", "she", "my", "me", "we", "us", "are", "has", "had", "but", "all", "how", "who", "now", "its", "out", "up", "be", "by", "as",
        "if", "no", "go", "an", "am", "our", "did", "get", "got", "say", "one", "two", "yes", "any", "off", "too", "day", "new", "old",
        "why", "way", "see", "let", "may", "use", "car", "says", "with", "this", "that", "from", "have", "they", "them", "then", "than",
        "when", "what", "will", "your", "just", "over", "been", "were", "there", "their", "which", "could", "would", "should", "about",
    ]
    /// "The shop in open": behind "is", and not behind "in".
    static let saysHowAThingIs: Set<String> = [
        "wrong", "ready", "broken", "open", "closed", "late", "early", "full", "empty", "free", "busy", "fine", "good", "bad", "not", "very",
        "too", "so", "still", "now", "almost", "already", "missing", "done", "gone", "down", "up", "out", "off", "on", "due", "over", "here", "there",
    ]
    static let weekdays: Set<String> = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
    static let months: Set<String> = [
        "january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december",
    ]

    static let peopleOfAFamily: Set<String> = [
        "dad", "mom", "mum", "mother", "father", "brother", "sister", "grandma", "grandpa", "uncle", "aunt", "cousin", "daughter", "son",
        "today", "yesterday", "tonight", "tomorrow", "everyone", "someone", "nobody", "everybody", "somebody",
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
    /// ...which are two words all the same: the model knows which one was meant.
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
