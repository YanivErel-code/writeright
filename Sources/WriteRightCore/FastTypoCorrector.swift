import AppKit
import Foundation

public final class FastTypoCorrector {
    public var sessionIgnoredWords: Set<String> = []
    private let spellDocumentTag: Int
    /// What the spell checker said about the last words that were not in use (`SecondLook`).
    var unknownWords: [String: Bool] = [:]

    /// Asked when several real words are close to what was typed ("peece": piece or peace?), and whether it was a
    /// slip at all. Without one, see `correctWord`. Only `correctTrailingSpan`, `correctWord` and
    /// `applyLiveCorrectionsToSentence` ever ask it; `mayCorrectTrailingSpan` and
    /// `wouldCorrectTrailingSpan` never do.
    public var wordJudge: WordChoiceJudge?
    /// The notes about the word a key has just finished, while the debug log is on.
    var debugWord: DebugWord?

    /// Set while a whole sentence is cleaned in one go: how much the judge may still be asked.
    /// One finished word costs at most one question, which has its own time limit. A pasted text
    /// full of unknown words must not add those up, so a sentence gets a few questions and a
    /// little time, and the words after that are decided as without a judge.
    private var sentenceAllowance: (questions: Int, seconds: TimeInterval)?
    static let judgeQuestionsPerSentence = 6
    /// No new question once this much was spent waiting; with the judge's own limit of 80 ms for
    /// the question under way, cleaning a sentence never waits longer than 150 ms.
    static let judgeSecondsPerSentence: TimeInterval = 0.07

    /// How far into the last sentence its words were decided without a doubt, and what had become of
    /// it at the end of each. A sentence is checked again after nearly every word, and all but the
    /// last of them are the same: they need not go to the spell checker again, which is asked on the
    /// thread that also handles the keys and takes long whenever another app keeps it busy.
    ///
    /// Not private, so that a test can see what is kept of a text.
    struct GoneThrough {
        var typed = ""
        var personalDictionary: Set<String> = []
        var ignoredWords: Set<String> = []
        /// After each word: how many characters of `typed`, the text it became, the Caps-Lock streak.
        var stops: [(length: Int, result: String, streak: Bool)] = []
    }
    private(set) var goneThrough = GoneThrough()
    /// A longer text is not typed word by word: it was selected or pasted.
    private static let longestSentenceKept = 400
    /// Set when a word was decided between several. What comes of it depends on the judge, which may
    /// be busy now and answer the next time, so nothing from there on is kept.
    private var decidedBetweenWords = false
    /// Goes up with every word that was in doubt and the judge could not be heard about: it was late,
    /// it was busy, or the time for one sentence was used up. The next time the word may be decided
    /// otherwise, so what was made of its text is not the last word on it.
    public private(set) var wordsWithoutAnswer = 0

    /// The last sentence is somebody's text: it goes when checking is switched off.
    public func forgetLastSentence() {
        goneThrough = GoneThrough()
        forgetUnknownWords()
    }

    /// These are words somebody typed too, and go as well when secure keyboard entry begins.
    func forgetUnknownWords() {
        unknownWords = [:]
    }

    /// What to do with a word that a judge would be asked about.
    enum CloseWordsHandling {
        /// Decide: ask the judge when there is one, else follow the rule for having none.
        case decide
        /// Decide about a word nobody can take back: Return sends it. Without an answer of the judge, only what the letters settle.
        case decideForGood
        /// Only find out whether there is anything to decide. Nobody is asked, and with a judge such a
        /// word counts as one that may be corrected.
        case probe
    }

    public static let developerLexicon: Set<String> = [
        "git", "gh", "ssh", "scp", "rsync", "zsh", "bash", "brew",
        "npm", "npx", "pnpm", "yarn", "bun", "pip", "uv", "pytest",
        "python", "swift", "swiftc", "xcodebuild", "xcrun", "simctl",
        "devicectl", "lsof", "pkill", "chmod", "chown", "mkdir",
        "grep", "rg", "awk", "sed", "jq", "curl", "wget", "docker",
        "kubectl", "tmux", "nvim", "vim", "sudo", "codesign",
        "toml", "json", "yaml", "gguf", "onnx", "mlx", "lora",
        "subagent", "subagents", "worktree", "worktrees", "repo",
        "repos", "config", "configs", "env", "envs", "auth", "async",
        "init", "impl", "struct", "enum", "func", "var", "let",
        "const", "bool", "int", "str", "dict", "args", "kwargs",
        "stdin", "stdout", "stderr", "localhost", "wifi", "ble",
        "ota", "tts", "stt", "llm", "llms", "gpu", "cpu", "ram",
        "api", "apis", "ui", "ux", "cli", "tui", "sdk", "ide",
        "pr", "prs", "xcode", "macos", "ios", "ipados", "swiftui",
        "appkit", "tcc", "plist", "icns", "dmg", "pkg", "daemon",
        "localhost", "http", "https", "tcp", "udp", "dns", "mdns",
        "bonjour", "arp", "lan", "wan", "vpn", "subnet", "usb",
        "usbc", "thunderbolt", "popover", "hotkey", "hotkeys",
        "spellcheck", "spellchecker", "autocorrect", "untracked",
        "rebase", "squash", "changelog", "readme", "dockerfile",
        "sqlite", "postgres", "redis", "nginx", "caddy", "cloudflare",
        // Tools whose name is one slip away from a word ("uvicorn", "dayjs", "hono")
        "uvicorn", "gunicorn", "hypercorn", "dayjs", "hono", "zod", "vite", "vitest", "trpc", "prisma", "pydantic", "fastapi",
        "sqlalchemy", "sklearn", "matplotlib", "jupyter", "ollama", "langchain", "podman", "minikube", "etcd", "loki", "psql",
        "supabase", "vercel", "netlify", "nextjs", "vuejs", "tsx", "jsx", "axum", "tokio", "serde", "rustup", "gofmt", "rspec",
        "sidekiq", "asgi", "wsgi", "httpx", "aiohttp", "pyenv", "pipx", "mypy", "pylint", "htop", "ncdu", "fzf", "ripgrep",
        "zoxide", "junit", "ktor", "dbt", "duckdb", "wandb", "mlflow", "neovim", "emacs", "vscode", "cocoapods", "uikit"
    ]

    /// High-frequency fast-typing transpositions, omissions, and QWERTY neighbor slips.
    /// Values containing uppercase letters (e.g., "MagSafe", "I'm") keep exact brand/pronoun casing.
    public static let curatedSlips: [String: String] = [
        // Pronouns & contractions
        "i": "I",
        "im": "I'm",
        "ive": "I've",
        "id'": "I'd",
        "dont": "don't",
        "cant": "can't",
        "wont": "won't",
        "didnt": "didn't",
        "doesnt": "doesn't",
        "isnt": "isn't",
        "arent": "aren't",
        "wasnt": "wasn't",
        "werent": "weren't",
        "havent": "haven't",
        "hasnt": "hasn't",
        "hadnt": "hadn't",
        "wouldnt": "wouldn't",
        "shouldnt": "shouldn't",
        "couldnt": "couldn't",
        "coudnt": "couldn't",
        "coudn't": "couldn't",
        "shoudnt": "shouldn't",
        "woudnt": "wouldn't",
        "youre": "you're",
        "theyre": "they're",
        "thats": "that's",
        "whats": "what's",
        "heres": "here's",
        "theres": "there's",
        "wheres": "where's",

        // Common short-word & QWERTY neighbor slips
        "omn": "on",
        "tej": "the",
        "teh": "the",
        "hte": "the",
        "tge": "the",
        "oyu": "you",
        "yuo": "you",
        "yoru": "your",
        "yuor": "your",
        "adn": "and",
        "nad": "and",
        "taht": "that",
        "thta": "that",
        "htat": "that",
        "waht": "what",
        "whta": "what",
        "hwat": "what",
        "wiht": "with",
        "iwth": "with",
        "wtih": "with",
        "thier": "their",
        "theri": "their",
        "thsi": "this",
        "htis": "this",
        "tiem": "time",
        "tmei": "time",
        "fomr": "from",
        "form": "from", // wait: skip valid words! handled below via exclusion check if needed
        "woudl": "would",
        "shoudl": "should",
        "coudl": "could",
        "jsut": "just",
        "jstu": "just",
        "liek": "like",
        "lkie": "like",
        "knwo": "know",
        "konw": "know",
        "nto": "not",
        "ahve": "have",
        "hvae": "have",
        "hsa": "has",
        "abotu": "about",
        "baout": "about",
        "mkae": "make",
        "maek": "make",
        "tkae": "take",
        "taek": "take",
        "wrok": "work",
        "owrk": "work",
        "owrks": "works",
        "wroks": "works",
        "wroking": "working",
        "owrking": "working",
        "geting": "getting",
        "gettign": "getting",
        "goign": "going",
        "doign": "doing",
        "beign": "being",
        "havign": "having",
        "makign": "making",
        "takign": "taking",
        "runnign": "running",
        "runing": "running",
        "typign": "typing",
        "sayign": "saying",
        "talkign": "talking",
        "lookign": "looking",
        "speka": "speak",
        "spkeak": "speak",
        "speach": "speech",

        // Specific high-frequency slips & tech/brand words
        "grammer": "grammar",
        "coreect": "correct",
        "corerct": "correct",
        "corect": "correct",
        "corrrect": "correct",
        "tetst": "test",
        "tets": "test",
        "tset": "test",
        "defualt": "default",
        "deafult": "default",
        "defautl": "default",
        "moel": "model",
        "mdoel": "model",
        "modle": "model",
        "backgournd": "background",
        "backgorund": "background",
        "ackgorund": "background",
        "bvackground": "background",
        "magsapce": "MagSafe",
        "magsfe": "MagSafe",
        "ipad": "iPad",
        "iphone": "iPhone",
        "becuase": "because",
        "beacuse": "because",
        "becasue": "because",
        "chaneg": "change",
        "chnage": "change",
        "chagne": "change",
        "nothign": "nothing",
        "notihng": "nothing",
        "somethign": "something",
        "soemthing": "something",
        "anythign": "anything",
        "antyhign": "anything",
        "everythign": "everything",
        "evreything": "everything",
        "plite": "polite",
        "plitily": "politely",
        "britness": "brightness",
        "brithness": "brightness",
        "recoginse": "recognize",
        "recoginze": "recognize",
        "regonize": "recognize",
        "regiginze": "recognize",
        "recogize": "recognize",
        "recogrnise": "recognize",
        "remeber": "remember",
        "rememeber": "remember",
        "reemeber": "remember",
        "presisitent": "persistent",
        "persistant": "persistent",
        "locaiton": "location",
        "lcoation": "location",
        "wehatehr": "weather",
        "waulity": "quality",
        "wheather": "weather",
        "weahter": "weather",
        "qustion": "question",
        "quesiton": "question",
        "qeustion": "question",
        "ansewr": "answer",
        "ansered": "answered",
        "diffrent": "different",
        "diffrint": "different",
        "diiffrintiate": "differentiate",
        "simultor": "simulator",
        "simualtor": "simulator",
        "conneting": "connecting",
        "connecing": "connecting",
        "conecting": "connecting",
        "beckend": "backend",
        "bakcend": "backend",
        "humen": "human",
        "hmuman": "human",
        "memeory": "memory",
        "meomry": "memory",
        "repeaet": "repeat",
        "usaly": "usually",
        "usualy": "usually",
        "perosn": "person",
        "persno": "person",
        "repling": "replying",
        "replries": "replies",
        "poeple": "people",
        "peple": "people",
        "peopel": "people",
        "naem": "name",
        "ovice": "voice",
        "alwyas": "always",
        "alwasy": "always",
        "isntall": "install",
        "instlal": "install",
        "upadte": "update",
        "udpate": "update",
        "updte": "update",
        "mesage": "message",
        "messge": "message",
        "probem": "problem",
        "probelm": "problem",
        "porblem": "problem",
        "seperate": "separate",
        "definately": "definitely",
        "defintely": "definitely",
        "recieve": "receive",
        "acheive": "achieve",
        "occured": "occurred",
        "untill": "until",
        "beleive": "believe",
        "freind": "friend",
        "wierd": "weird",
        "tommorow": "tomorrow",
        "tomorow": "tomorrow",
        "calender": "calendar",
        "enviroment": "environment",
        "enviornment": "environment",
        "goverment": "government",
        "managment": "management",
        "independant": "independent",
        "immediatly": "immediately",
        "accomodate": "accommodate",
        "neccessary": "necessary",
        "necesary": "necessary",
        "sucessful": "successful",
        "occurence": "occurrence",
        "begining": "beginning",
        "refering": "referring",
        "performace": "performance",
        "preformance": "performance",
        "responce": "response",
        "resposne": "response",
        "fucntion": "function",
        "funciton": "function",
        "varible": "variable",
        "varaible": "variable",
        "docuemnt": "document",
        "documnet": "document",
        "serach": "search",
        "saerch": "search",
        "reuslt": "result",
        "reslut": "result",
        "buton": "button",
        "buttton": "button",
        "windwo": "window",
        "widnow": "window",
        "screne": "screen",
        "scren": "screen",
        "keybaord": "keyboard",
        "keyborad": "keyboard",
        "passowrd": "password",
        "pasword": "password",
        "setings": "settings",
        "settigns": "settings",
        "opitons": "options",
        "optinos": "options",
        "feautre": "feature",
        "featuer": "feature",
        "versoin": "version",
        "verison": "version",
        "conect": "connect",
        "conenct": "connect",
        "conection": "connection",
        "connetion": "connection",
        "interent": "internet",
        "intenet": "internet",
        "netowrk": "network",
        "netwrok": "network",
        "servre": "server",
        "sevrer": "server",
        "clinet": "client",
        "cleint": "client",
        "proejct": "project",
        "porject": "project",
        "systme": "system",
        "sytem": "system",
        "languge": "language",
        "langauge": "language",
        "sentance": "sentence",
        "sentnece": "sentence",
        "mistkae": "mistake",
        "misatke": "mistake",
        "mistkaes": "mistakes",
        "checkking": "checking",
        "cheking": "checking",
        "speling": "spelling",
        "speeling": "spelling",
        "writting": "writing",
        "writign": "writing",
        "exmaple": "example",
        "exampel": "example",
        "pacakge": "package",
        "pakcage": "package",
        "buildign": "building",
        "runnning": "running",
        "strating": "starting",
        "satrting": "starting",
        "stoping": "stopping",
        "stoppign": "stopping",
        "enabel": "enable",
        "enabeld": "enabled",
        "disabel": "disable",
        "disabeld": "disabled",
        "imporve": "improve",
        "impove": "improve",
        "improtant": "important",
        "importnat": "important",
        "diffficult": "difficult",
        "easly": "easily",
        "qucik": "quick",
        "quikc": "quick",
        "qick": "quick",
        "fatser": "faster",
        "fsater": "faster",
        "slower": "slower",
        "betetr": "better",
        "btter": "better",
        "beter": "better",
        "wrose": "worse",
        "agani": "again",
        "agin": "again",
        "agian": "again",
        "soem": "some",
        "smoe": "some",
        "mroe": "more",
        "moer": "more",
        "olny": "only",
        "onyl": "only",
        "alsready": "already",
        "alredy": "already",
        "alraedy": "already",
        "stll": "still",
        "sitll": "still",
        "realy": "really",
        "relaly": "really",
        "raelly": "really",
        "acutally": "actually",
        "actualy": "actually",
        "actully": "actually",
        "probaly": "probably",
        "probabaly": "probably",
        "porbably": "probably",
        "mayeb": "maybe",
        "mabye": "maybe",
        "beofre": "before",
        "befroe": "before",
        "atfer": "after",
        "afetr": "after",
        "thnk": "think",
        "thnik": "think",
        "htink": "think",
        "tihnk": "think",
        "wnat": "want",
        "watn": "want",
        "nede": "need",
        "ened": "need",
        "shoud": "should",
        "woud": "would",
        "coud": "could",
        "plesae": "please",
        "pealse": "please",
        "plase": "please",
        "thansk": "thanks",
        "thnaks": "thanks",
        "tahnsk": "thanks",
        "sorrry": "sorry",
        "sory": "sorry",
        "helo": "hello",
        "hlel": "hello",
        "wha": "what",
        "undderstand": "understand",
        "underssad": "understand",
        "understadn": "understand",
        "understnad": "understand",
        "udnerstand": "understand",
        "unerstand": "understand",

        // Misspellings with one meaning in every sentence. Not "happend" (happen, happened), "finaly" (finale), "adress"
        // (a dress) or "suprise" (surprised): there the sentence decides
        "ofline": "offline", "offlien": "offline", "onlien": "online", "artical": "article", "sandwhich": "sandwich",
        "allready": "already", "relase": "release", "realease": "release", "restaraunt": "restaurant",
        "resturant": "restaurant", "restarant": "restaurant", "teached": "taught", "accross": "across",
        "agressive": "aggressive", "apparantly": "apparently", "arguement": "argument", "basicly": "basically",
        "buisness": "business", "bussiness": "business", "collegue": "colleague", "comming": "coming", "commited": "committed",
        "completly": "completely", "concious": "conscious", "definatly": "definitely", "definitly": "definitely",
        "dissapear": "disappear", "dissapointed": "disappointed", "embarassing": "embarrassing", "embarassed": "embarrassed",
        "excercise": "exercise", "existance": "existence", "experiance": "experience", "familar": "familiar",
        "foriegn": "foreign", "futher": "further", "garantee": "guarantee", "imediately": "immediately", "intresting": "interesting",
        "interupt": "interrupt", "knowlege": "knowledge", "lenght": "length", "libary": "library", "maintenence": "maintenance",
        "maintainance": "maintenance", "noticable": "noticeable", "occassion": "occasion", "occuring": "occurring",
        "oppurtunity": "opportunity", "orignal": "original", "prefered": "preferred", "probally": "probably",
        "proffesional": "professional", "recomend": "recommend", "reccomend": "recommend", "refered": "referred",
        "relevent": "relevant", "rember": "remember", "shedule": "schedule", "scedule": "schedule", "similiar": "similar",
        "sincerly": "sincerely", "strenght": "strength", "succesful": "successful", "successfull": "successful",
        "suprised": "surprised", "togehter": "together", "truely": "truly", "unfortunatly": "unfortunately",
        "usefull": "useful", "vegtable": "vegetable", "writen": "written", "yesturday": "yesterday",
        // (These stand in the dictionary of 1934, see `plainWord`)
        "belive": "believe", "accidently": "accidentally", "tomatos": "tomatoes", "potatos": "potatoes", "themselfs": "themselves"
    ]

    /// Remove any accidental valid English words from curatedSlips at runtime lookup.
    private static let safeSlips: [String: String] = {
        var dict = curatedSlips
        dict.removeValue(forKey: "form")
        dict.removeValue(forKey: "slower")
        dict.removeValue(forKey: "id'")
        return dict
    }()

    /// A word of the table above that has only this one meaning: neither a name nor a word of a
    /// trade that nobody here knows. Not "youre", which is "your" as often, nor "wheather" ("whether").
    static func settledMeaning(of typed: String) -> String? {
        guard typed.count >= 5, typed != "wheather", let meant = safeSlips[typed], !meant.contains("'") else { return nil }
        return meant
    }

    static func isSettled(_ typed: String, as meant: String) -> Bool { settledMeaning(of: typed) == meant }

    public static let preservedAcronyms: Set<String> = [
        "AI", "UI", "UX", "OS", "IP", "ID", "OK", "PR", "QA", "CI", "CD", "DB", "VM", "IO", "TV", "PC",
        "US", "UK", "EU", "UN", "NY", "LA", "SF", "CA", "TX", "FL", "IL",
        "API", "SDK", "CLI", "GUI", "TUI", "IDE", "URL", "URI", "SSH", "SSL", "TLS", "TCP", "UDP", "DNS", "VPN",
        "HTTP", "HTTPS", "HTML", "CSS", "JSON", "YAML", "TOML", "XML", "CSV", "SQL", "JWT", "OIDC", "SAML",
        "CPU", "GPU", "NPU", "ANE", "RAM", "ROM", "SSD", "HDD", "USB", "LAN", "WAN", "WIFI", "BLE", "NFC",
        "LLM", "NLP", "GEC", "MLX", "GGUF", "LORA", "RAG", "TTS", "STT", "ASR", "OCR", "FPS", "DPI", "RGB",
        "PDF", "PNG", "JPG", "JPEG", "GIF", "SVG", "MP3", "MP4", "WAV", "ZIP", "TAR", "DMG", "PKG", "APP",
        "MAC", "IOS", "AWS", "GCP", "NAS", "RAID", "UPS", "LED", "LCD", "OLED", "HDR",
        "MB", "GB", "TB", "KB", "MS", "HZ", "GHZ", "MHZ", "KW", "MW", "WH", "KWH",
        "AM", "PM", "EST", "PST", "PDT", "EDT", "UTC", "GMT",
        "CEO", "CTO", "CFO", "COO", "VP", "FAQ", "FYI", "ASAP", "ETA", "TBD", "WIP",
        // Acronyms whose lowercase form is a typo in the table above ("hsa" -> "has")
        "HSA", "NAD", "ONT"
    ]

    public static let invertedCaseBrands: Set<String> = [
        "iOS", "iPadOS", "macOS", "tvOS", "watchOS", "visionOS",
        "iCloud", "iPhone", "iPad", "iMac", "iTunes", "iMessage",
        "eBay", "eSIM", "eBook", "mRNA", "cURL", "pH", "dB", "mW", "kW", "mAh"
    ]

    public private(set) var capsLockStreakActive: Bool = false

    public init() {
        self.spellDocumentTag = NSSpellChecker.uniqueSpellDocumentTag()
    }

    deinit {
        NSSpellChecker.shared.closeSpellDocument(withTag: spellDocumentTag)
    }

    public func resetCapsLockStreak() {
        capsLockStreakActive = false
    }

    public func ignoreForSession(_ word: String) {
        capsLockStreakActive = false
        for part in word.lowercased().split(whereSeparator: { $0.isWhitespace }) {
            sessionIgnoredWords.insert(String(part))
        }
    }

    /// The correction for one finished word, or nil to leave it as typed.
    ///
    /// Nobody sees the change before it is made, so a wrong one is worse than a slip left as typed: the check of the whole sentence
    /// finds that one a moment later, and shows it. What the spell checker does not know is as often a name, initials or a word of a
    /// trade as a slip, and its nearest word as often far-fetched. So a word comes in only if
    /// - what was typed is no word elsewhere: not in British spelling, not among the words in use (`WordLists`), no known name of a tool;
    /// - it is a word in use itself, written as one word without a hyphen, and not the American way of a word that was typed in
    ///   the British one ("favourte");
    /// - the judge says so, from the sentence in front: which of the close words it is, and that it was not meant as
    ///   it was typed. Where it only leans to one, that one has to be the spell checker's first guess too, which follows the sentence
    ///   as well. Nothing is changed when it is not sure;
    /// - or, where there is no judge or no word in front, the letters hardly leave a doubt (`plainWord`), and where its answer did not
    ///   come in time, none at all.
    ///
    /// That a word of the hand-made table ("teh") or a contraction without its apostrophe ("theyll") was a slip is settled. It is
    /// only asked whether the sentence wants another word than the one of the table.
    ///
    /// Two kinds of words keep that first guess from counting, because the spell checker's order says
    /// nothing about them: a word it never offers (`UnofferedWords`) that is as close as its
    /// guesses, and the typed letters themselves when they are a name without its capital ("ann",
    /// "kim"). Next to a never-offered word only an answer the judge is sure of changes anything.
    /// A name is never turned into another word: it gets its capital where the spell checker
    /// offers that first or the judge is sure of the name, and is otherwise left as typed.
    public func correctWord(
        _ word: String,
        inSentence sentenceContext: String = "",
        personalDictionary: Set<String> = AppSettings.defaultPersonalDictionary
    ) -> String? {
        correctWord(word, inSentence: sentenceContext, personalDictionary: personalDictionary, closeWords: .decide)
    }

    func correctWord(
        _ word: String,
        inSentence sentenceContext: String,
        personalDictionary: Set<String>,
        closeWords handling: CloseWordsHandling
    ) -> String? {
        debugWord?.begins()
        guard !word.isEmpty else { return nil }

        // Standalone lowercase "i" -> "I", unless the user undid it or keeps "i" as a word of their own
        if word == "i" {
            return (sessionIgnoredWords.contains("i") || personalDictionary.contains("i")) ? debugWord?.left(.ownWord) : "I"
        }

        // Skip single-character tokens
        guard word.count >= 2 else { return debugWord?.left(.oneLetter) }

        // Hard skip guards: only ASCII letters and apostrophes
        for scalar in word.unicodeScalars {
            let v = scalar.value
            let isUpper = (v >= 65 && v <= 90)
            let isLower = (v >= 97 && v <= 122)
            let isApostrophe = (v == 39)
            if !isUpper && !isLower && !isApostrophe {
                return debugWord?.left(.noWord)
            }
        }

        // Skip leading/trailing apostrophe weirdness
        if word.hasPrefix("'") || word.hasSuffix("'") {
            return debugWord?.left(.apostropheAtTheEdge)
        }

        let lower = word.lowercased()

        // Skip ALLCAPS acronyms (length >= 2)
        let lettersOnly = word.filter { $0.isLetter }
        if lettersOnly.count >= 2 && lettersOnly.allSatisfy({ $0.isUppercase }) {
            return debugWord?.left(.allCapitals)
        }

        // Skip camelCase / PascalCase with internal uppercase (e.g., macOS, iPad, camelCase, WriteRight)
        if word.count >= 2 {
            let tail = word.dropFirst()
            if tail.contains(where: { $0.isUppercase }) {
                return debugWord?.left(.capitalInside)
            }
        }

        // Skip personal dictionary, session-ignored words, and developer/CLI lexicon
        if personalDictionary.contains(lower)
            || sessionIgnoredWords.contains(lower)
            || Self.developerLexicon.contains(lower)
        {
            return debugWord?.left(Self.developerLexicon.contains(lower) ? .toolName : .ownWord)
        }

        // One half of two words, as in "fo rthe" and "ont he"
        let sentence = Self.text(sentenceContext, endingWith: word)
        if SlippedSpace.mayHaveALetterOfTheNext(lower) || SlippedSpace.lacksItsFirstLetter(in: Self.lastWord(of: sentence.dropLast(word.count)), lower),
           isMisspelt(word, endOf: sentence)
        {
            return debugWord?.left(.slippedSpace)
        }

        // 1. Curated high-confidence slip table
        if let mapped = Self.safeSlips[lower] {
            guard let meant = handling == .probe ? mapped : wordOfTheTable(mapped, typed: word, in: sentenceContext) else { return debugWord?.left(.tableDoubted) }
            let styled = applyCaseStyle(from: word, to: meant)
            return styled == word ? nil : styled
        }

        // A contraction without its apostrophe, or with it in the wrong place: these letters are nothing else ("theyll", "did'nt")
        if let meant = Self.contraction(lower), isMisspelt(word, endOf: Self.text(sentenceContext, endingWith: word)) {
            return applyCaseStyle(from: word, to: meant)
        }

        // A word typed with a capital letter that the dictionary does not know is far more often a
        // name, a product or a place than a typo. Only the curated table above may change one;
        // silently turning somebody's surname into a different word is the worst thing this can do.
        // (The first word of a sentence has one in any case: FirstWord.swift)
        if word.first?.isUppercase == true { return debugWord?.left(.capitalInFront) }

        // "infact" is two words, and "two partys" are parties: the right one is too far away to be seen here, and a wrong one is near
        // ("intact", "parts"). The check of the sentence sees both.
        if GrammarGuardData.writtenAsOne[lower] != nil || lower.range(of: "[^aeiou]ys$", options: .regularExpression) != nil { return debugWord?.left(.twoWords) }

        // 2. The spell checker's words, for words >= 3 characters
        let text = Self.text(sentenceContext, endingWith: word)
        guard word.count >= 3, isMisspelt(word, endOf: text) else { return debugWord?.left(.knownWord) }
        let close = closeWords(to: word, endOf: text)
        // Besides "there's" and "CEO's" the lists of words have none with an 's, no "government's": the word in front of it is looked
        // at, and what comes in for that has to be one that can have an 's. "Hsa's" is not "has's", and "dont's" not "don't's"
        if word.hasSuffix("'s"), close.words.isEmpty, close.caseFix == nil {
            let owner = correctWord(
                String(word.dropLast(2)), inSentence: String(text.dropLast(2)), personalDictionary: personalDictionary, closeWords: handling
            )
            return owner.flatMap { $0.contains("'") || GrammarGuardData.notANoun.contains($0) ? nil : $0 + "'s" }
        }

        // The same letters with a capital ("france" -> "France"), where no other word comes first
        if let name = close.caseFix, close.caseFixLeads || close.words.isEmpty { return name }
        // "brex" and "klarna" are companies, and no slip of "bred" and "karma". (With a capital to get, nothing else comes in below)
        if close.caseFix == nil, CompanyNames.isUnlikeAnyWord(word) { return debugWord?.left(.companyName) }
        // No slip: the name of a tool, a word in use that only this spell checker lacks, or one of another English ("colour")
        guard let first = close.words.first, !GrammarGuardData.technicalWords.contains(lower), !WordLists.shared.isInUse(lower),
              !isSpelledRight(lower, language: "en_GB")
        else { return debugWord?.left(close.words.isEmpty ? .nothingClose : .inUse) }

        let candidates = Self.contractionByItsLetters(among: close.words, typed: lower).map { [$0] } ?? close.candidates
        if candidates.count >= 2 { decidedBetweenWords = true }
        debugWord?.mayBe(candidates)
        var verdict = WordChoiceVerdict.unavailable
        if let judge = wordJudge {
            if handling == .probe { return first }
            if let sentence = WordChoiceContext.sentenceInFront(ofTrailingWord: word, in: text) {
                verdict = ask(judge, which: candidates, after: sentence, insteadOf: word)
                debugWord?.answered(verdict)
            }
        }

        let chosen: String
        switch verdict {
        case .sure(let picked):
            // An answer that is not one of the words asked about is no answer. And where the typed letters are a
            // name, a language model finds it far less probable than "him" or "and", whatever the sentence: its
            // being sure of another word says nothing here.
            guard candidates.contains(picked), close.caseFix == nil || picked == close.caseFix else { return debugWord?.left(.otherWord) }
            chosen = picked
        case .likely(let picked):
            // Two readings of the sentence agree: the model's leading word and the first close word of the spell
            // checker's list. That list says nothing about a word the spell checker never offers, or about a name
            // typed without its capital.
            guard close.unoffered.isEmpty, close.caseFix == nil, picked == first else { return debugWord?.left(.onlyLeans) }
            chosen = first
        case .notSure:
            return debugWord?.left(.notSure)
        case .gaveUp, .unavailable:
            guard close.unoffered.isEmpty, close.caseFix == nil,
                  let plain = Self.plainWord(among: close.words, typed: lower, leavingNoDoubt: verdict == .gaveUp || handling == .decideForGood)
            else { return debugWord?.left(verdict == .gaveUp ? .noAnswer : .nobodyToAsk) }
            chosen = plain
        }
        // "vnext" is a name and not "next", and "nou" may be somebody and not "you"
        return Slip.isALetterInFront(of: chosen.lowercased(), typed: lower) || SureFixes.mayBeSomebody(lower, insteadOf: chosen) ? debugWord?.left(.letterInFront) : chosen
    }

    /// Which of the words was meant, or, where there is only one, whether that one was: "saskia" and "bulgogi" have only one word
    /// close to them as well. (Not asked about a single one while a whole sentence is cleaned for a model: that one reads it all.)
    private func ask(_ judge: WordChoiceJudge, which candidates: [String], after sentence: String, insteadOf word: String) -> WordChoiceVerdict {
        guard candidates.count >= 2 else {
            return sentenceAllowance == nil ? judge.confirm(candidates[0], after: sentence, insteadOf: word) : .unavailable
        }
        var verdict = WordChoiceVerdict.unavailable
        if sentenceAllowance.map({ $0.questions > 0 && $0.seconds > 0 }) ?? true {
            let asked = DispatchTime.now().uptimeNanoseconds
            verdict = judge.choose(among: candidates, after: sentence, insteadOf: word)
            if let allowance = sentenceAllowance {
                let waited = Double(DispatchTime.now().uptimeNanoseconds - asked) / 1_000_000_000
                sentenceAllowance = (allowance.questions - 1, allowance.seconds - waited)
            }
        }
        if verdict == .gaveUp || verdict == .unavailable { wordsWithoutAnswer += 1 }
        return verdict
    }

    /// The word of the table, or another one the letters stand for as well, if the sentence asks for that: "I have no idea
    /// wnat", "the first agenda tiem". That it was a slip is settled, so nobody is asked about the typed letters: a model that
    /// has read much knows "teh" too. The table holds unless the model is sure of the other word; where it only leans to that
    /// one, the word stays as typed.
    private func wordOfTheTable(_ mapped: String, typed: String, in sentenceContext: String) -> String? {
        let text = Self.text(sentenceContext, endingWith: typed)
        guard sentenceAllowance == nil, let judge = wordJudge, Self.isPlainLowercaseWord(mapped), !mapped.contains("'"),
              let sentence = WordChoiceContext.sentenceInFront(ofTrailingWord: typed, in: text)
        else { return mapped }
        let others = closeWords(to: typed, endOf: text).words.filter { $0 != mapped }
        guard !others.isEmpty else { return mapped }
        debugWord?.mayBe([mapped] + others)
        let verdict = judge.choose(among: [mapped] + others, after: sentence, insteadOf: nil)
        debugWord?.answered(verdict)
        switch verdict {
        case .sure(let picked) where others.contains(picked): return picked
        case .likely(let picked) where others.contains(picked): return nil
        default: return mapped
        }
    }

    /// The contraction of these letters, if they are no word of their own ("well", "shell").
    static func contraction(_ typed: String) -> String? {
        let letters = typed.filter { $0 != "'" }
        // ("whos" is "whose" as well, and only the word behind it tells. The check of the sentence sees that one)
        guard letters != "whos", let meant = GrammarGuardData.contractionsWithoutApostrophe[letters], meant != typed,
              !GrammarGuardData.contractionsThatAreWords.contains(letters)
        else { return nil }
        return meant.hasPrefix("i'") ? "I" + meant.dropFirst() : meant
    }

    /// The model writes a contraction in several pieces and is never sure of one ("dosn't": doesn't or don't?). Where that is
    /// the nearest word the letters decide between them.
    static func contractionByItsLetters(among words: [String], typed: String) -> String? {
        func cost(_ word: String) -> Double { Slip.cost(typed: typed, meant: word) }
        guard let nearest = words.min(by: { cost($0) < cost($1) }), nearest.contains("'") else { return nil }
        return words.allSatisfy { $0 == nearest || cost(nearest) + Slip.mark <= cost($0) + 0.001 } ? nearest : nil
    }

    /// Nobody can be asked about the sentence: the word of the spell checker about which the letters hardly leave a doubt.
    /// - Parameter leavingNoDoubt: only what the letters settle is changed. So it is where there is a model and its answer came too
    ///   late: the check of the sentence will show what stays as typed. In 6,435 lines people typed, with every answer too late,
    ///   that made 499 right changes and 56 wrong ones, where leaving all those words as typed made 182 and 29. The words the letters
    ///   leave in some doubt ("nodejs", "distros") would have been 146 and 52 more. And so it is in front of Return, which nobody can
    ///   take back (`WordBeforeReturn`).
    static func plainWord(among words: [String], typed: String, leavingNoDoubt: Bool = false) -> String? {
        guard let first = words.first else { return nil }
        func cost(_ word: String) -> Double { Slip.cost(typed: typed, meant: word) }
        func isNearer(_ word: String, than other: String, by lead: Double) -> Bool { cost(word) + lead <= cost(other) }
        // The first one follows the sentence. Where another is clearly nearer, it is neither of them, unless the word is a longer one
        // and that one the nearest of them all: "adress" is "address" and not "dress", but "promt" may be "prom" or "prompt"
        var word = first
        if words.contains(where: { isNearer($0, than: first, by: Slip.doubled) }) {
            guard typed.count > 5, let nearest = words.first(where: { word in words.allSatisfy { $0 == word || isNearer(word, than: $0, by: Slip.swapped) } }),
                  cost(nearest) <= Slip.likely
            else { return nil }
            word = nearest
        }
        // Nothing is wrong but a letter more at the edge ("bnext"): a name of something new as often as a slip
        if cost(word) > Slip.doubled, GrammarGuard.losesTheLetterAtItsEdge(typed, as: word) { return nil }
        // Most of what stands in the old dictionary was meant ("acidemia")
        if typed.count >= 6, WordLists.shared.isInWebster(typed) { return nil }
        // Of a short word only the small ones everybody types all the time
        let doubt = Slip.doubt(that: word, wasMeantBy: typed)
        let isPlain = typed.count > 4 ? doubt == .none || doubt == .some && !leavingNoDoubt
            : GrammarGuardData.smallWordsOfEverySentence.contains(word) && (Set(typed) == Set(word) || typed.count == 4 && cost(word) <= Slip.oneSlip)
        return isPlain ? word : nil
    }

    /// The text in front of the caret, which ends with the word.
    private static func text(_ sentenceContext: String, endingWith word: String) -> String {
        sentenceContext.hasSuffix(word) ? sentenceContext : sentenceContext.isEmpty ? word : sentenceContext + " " + word
    }

    static func lastWord(of text: Substring) -> String { text.split(whereSeparator: \.isWhitespace).last.map(String.init) ?? "" }

    private static func range(of word: String, endOf text: String) -> NSRange {
        let length = (word as NSString).length
        return NSRange(location: (text as NSString).length - length, length: length)
    }

    func isMisspelt(_ word: String, endOf text: String, behind: String = "") -> Bool {
        let range = Self.range(of: word, endOf: text)
        return NSSpellChecker.shared.check(
            text + behind, range: range, types: NSTextCheckingResult.CheckingType.spelling.rawValue, options: nil,
            inSpellDocumentWithTag: spellDocumentTag, orthography: nil, wordCount: nil
        ).contains { $0.resultType == .spelling && NSEqualRanges($0.range, range) }
    }

    func isSpelledRight(_ word: String, language: String = "en_US") -> Bool {
        NSSpellChecker.shared.checkSpelling(
            of: word, startingAt: 0, language: language, wrap: false, inSpellDocumentWithTag: spellDocumentTag, wordCount: nil
        ).location == NSNotFound
    }

    /// The real words that are close to a misspelt word.
    private struct CloseWords {
        /// The spell checker's words one slip away, in its own order (which follows the sentence).
        let words: [String]
        /// The typed letters with other capitals ("france" -> "France", "kim" -> "Kim"), when the
        /// spell checker offers that among its guesses or as its first choice: what was typed is
        /// a name without its capital.
        let caseFix: String?
        /// True when that is the first thing the guess list offers: then it is taken.
        let caseFixLeads: Bool
        /// Words one edit away that the spell checker knows but never offers.
        let unoffered: [String]

        var candidates: [String] {
            words + (caseFix.map { [$0] } ?? []) + unoffered
        }
    }

    private func closeWords(to word: String, endOf text: String) -> CloseWords {
        let sc = NSSpellChecker.shared, range = Self.range(of: word, endOf: text), lower = word.lowercased()
        let guesses = sc.guesses(forWordRange: range, in: text, language: "en_US", inSpellDocumentWithTag: spellDocumentTag) ?? []
        let firstChoice = sc.correction(forWordRange: range, in: text, language: "en_US", inSpellDocumentWithTag: spellDocumentTag)
        let near = Self.wordsInUse(among: guesses, firstChoice: firstChoice, closeTo: lower) { self.isSpelledRight($0, language: "en_GB") }
        func isCaseFix(_ text: String) -> Bool { text.lowercased() == lower && text != word }
        let name = guesses.firstIndex(where: isCaseFix)
        return CloseWords(
            words: near,
            caseFix: name.map { guesses[$0] } ?? firstChoice.flatMap { isCaseFix($0) ? $0 : nil },
            caseFixLeads: name.map { $0 < near.first.flatMap(guesses.firstIndex) ?? guesses.count } ?? false,
            unoffered: UnofferedWords.oneEditFrom(lower).filter { !near.contains($0) }
        )
    }

    /// Those of the spell checker's guesses that may come in: words in use, which are written as one and without a hyphen. Some
    /// that it offers hardly anybody writes ("whit"). "Friday" is in use too, and only a capital for "friday" (`CloseWords.caseFix`).
    /// Whoever typed an 's meant one. Its first choice is not always among its guesses: for "importent" it lists only "impotent".
    ///
    /// The guesses are American, and so are the words in use. Where the British way of writing one is a slip away, the letters say
    /// which of the two was meant: "favourte" is "favourite". If they do not ("neighbur", "centr"), nothing comes in.
    static func wordsInUse(
        among guesses: [String], firstChoice: String? = nil, closeTo typed: String, isBritish: (String) -> Bool = { _ in false }
    ) -> [String] {
        func cost(_ word: String) -> Double { Slip.cost(typed: typed, meant: word) }
        func isNear(_ word: String) -> Bool { damerauLevenshteinDistance(typed, word) <= 1 || cost(word) <= Slip.oneSlip }
        var known = (guesses + [firstChoice].compactMap { $0 }.filter { !guesses.contains($0) }).filter {
            $0 != typed && isPlainLowercaseWord($0) && (!typed.hasSuffix("'s") || $0.contains("'"))
                && (WordLists.shared.isInUse($0) || GrammarGuardData.contractionsWithoutApostrophe.values.contains($0))
        }
        for (k, american) in known.enumerated() {
            guard let word = inTheEnglish(of: typed, american, isBritish: {
                damerauLevenshteinDistance(typed, $0) <= 1 && !known.contains($0) && isBritish($0)
            }) else { return [] }
            known[k] = word
        }
        let near = known.filter(isNear)
        // Two slips in a long word, when it can only be this one
        return near.isEmpty && typed.count >= 7 && known.count == 1 && damerauLevenshteinDistance(typed, known[0]) == 2 ? known : near
    }

    /// An American word, in the English that was typed: its British way where that is nearer to the letters ("favourte"), and nil where they
    /// do not say which of the two was meant ("neighbur", "centr"). Then nothing comes in, at the end of the word or later (`SecondLook`).
    /// - Parameter others: more ways to write it than the rules have.
    static func inTheEnglish(of typed: String, _ american: String, others: [String] = [], isBritish: (String) -> Bool) -> String? {
        guard let british = (GrammarGuardData.british(american) + others).first(where: isBritish) else { return american }
        let toBritish = Slip.cost(typed: typed, meant: british), toAmerican = Slip.cost(typed: typed, meant: american)
        if toBritish < toAmerican { return british }
        return toBritish < toAmerican + Slip.doubled ? nil : american
    }

    /// Lower-case ASCII letters and inner apostrophes only: one ordinary word, not a name, not
    /// "web-hook", not "a lot".
    static func isPlainLowercaseWord(_ text: String) -> Bool {
        guard !text.isEmpty, !text.hasPrefix("'"), !text.hasSuffix("'") else { return false }
        return text.unicodeScalars.allSatisfy { (97...122).contains($0.value) || $0.value == 39 }
    }

    private func isASCIIWordOrApostrophe(_ word: String) -> Bool {
        guard !word.isEmpty, !word.hasPrefix("'"), !word.hasSuffix("'") else { return false }
        for scalar in word.unicodeScalars {
            let v = scalar.value
            let isUpper = (v >= 65 && v <= 90)
            let isLower = (v >= 97 && v <= 122)
            let isApostrophe = (v == 39)
            if !isUpper && !isLower && !isApostrophe {
                return false
            }
        }
        return true
    }

    private func isAllCapsToken(_ word: String) -> Bool {
        guard isASCIIWordOrApostrophe(word) else { return false }
        let lettersOnly = word.filter { $0.isLetter }
        return lettersOnly.count >= 2 && lettersOnly.allSatisfy { $0.isUppercase }
    }

    private func isInvertedCapsLockWord(_ word: String) -> Bool {
        guard word.count >= 3,
              isASCIIWordOrApostrophe(word),
              !Self.invertedCaseBrands.contains(word),
              let first = word.first,
              first.isLowercase
        else { return false }
        let tailLetters = word.dropFirst().filter { $0.isLetter }
        return tailLetters.count >= 2 && tailLetters.allSatisfy { $0.isUppercase }
    }

    private func isPlainEnglishCapsWord(_ word: String, personalDictionary: Set<String>) -> Bool {
        guard isAllCapsToken(word) else { return false }
        let lower = word.lowercased()
        guard !Self.preservedAcronyms.contains(word),
              !sessionIgnoredWords.contains(lower)
        else { return false }

        if Self.safeSlips[lower] != nil {
            return true
        }
        if personalDictionary.contains(lower) {
            return false
        }
        // Check if lowercased form is a valid spelled English word in macOS dictionary
        return isSpelledRight(lower)
    }

    private func isAtSentenceStart(prefixBeforeWord: String, allowFieldStart: Bool) -> Bool {
        let trimmed = prefixBeforeWord.trimmingCharacters(in: CharacterSet(charactersIn: " \t([\"'"))
        if trimmed.isEmpty {
            return allowFieldStart
        }
        guard let last = trimmed.last else { return allowFieldStart }
        if last == "\n" || last == "\r" {
            return true
        }
        if last == "." || last == "?" || last == "!" {
            // "10 a.m. instead", "the U.S. but"
            return !GrammarGuardData.endsWithAnAbbreviation(trimmed)
        }
        return false
    }

    private func normalizeCapsWord(
        _ word: String,
        atSentenceStart: Bool,
        personalDictionary: Set<String>,
        closeWords handling: CloseWordsHandling
    ) -> String {
        let lower = word.lowercased()
        var fixed: String
        if lower == "i" {
            fixed = "I"
        } else if let slip = Self.safeSlips[lower] {
            fixed = slip
        } else if let corr = correctWord(lower, inSentence: lower, personalDictionary: personalDictionary, closeWords: handling) {
            fixed = corr
        } else {
            fixed = lower
        }
        if atSentenceStart, let first = fixed.first, first.isLowercase {
            fixed = fixed.prefix(1).uppercased() + fixed.dropFirst()
        }
        return fixed
    }

    /// Evaluates the trailing token (or 2-word accidental Caps-Lock pair) in `bufferText` right before a delimiter.
    /// Fixes typos, inverted Caps Lock (`tHIS` -> `This`), accidental Caps-Lock streaks (`ARE YOU DONE OR` -> `Are you done or`,
    /// `WHA IS THIS?` -> `What is this?`), and sentence-start capitalization (`? and` -> `? And`).
    /// - Parameter lettersSettleAFirstWord: a first word with a capital may be changed by its letters alone (`lettersSettleAFirstWord(before:isLookedAtAgain:)`).
    public func correctTrailingSpan(
        in bufferText: String,
        allowFieldStartCapitalization: Bool,
        personalDictionary: Set<String> = AppSettings.defaultPersonalDictionary,
        resumingCapsLockStreak: Bool? = nil,
        lettersSettleAFirstWord: Bool = false
    ) -> (oldLength: Int, original: String, replacement: String)? {
        // Lets a caller evaluate the same keystroke a second time (against the text read back from
        // the app) from the same starting state as the first.
        if let resumingCapsLockStreak {
            capsLockStreakActive = resumingCapsLockStreak
        }
        return correctTrailingSpanInternal(
            in: bufferText,
            allowFieldStartCapitalization: allowFieldStartCapitalization,
            personalDictionary: personalDictionary,
            closeWords: .decide,
            lettersSettleAFirstWord: lettersSettleAFirstWord,
            streakState: &capsLockStreakActive
        )
    }

    /// A first look at the word just finished, before anything is known about where it was typed:
    /// false when `correctTrailingSpan` would certainly change nothing. The judge is never asked
    /// here, so no text goes anywhere; a word with several equally close corrections counts as one
    /// that may be corrected. Moves the Caps-Lock streak on exactly as `correctTrailingSpan` does:
    /// follow a `true` with `correctTrailingSpan(..., resumingCapsLockStreak:)` from the state before.
    public func mayCorrectTrailingSpan(
        in bufferText: String,
        allowFieldStartCapitalization: Bool,
        personalDictionary: Set<String> = AppSettings.defaultPersonalDictionary,
        lettersSettleAFirstWord: Bool = false
    ) -> Bool {
        correctTrailingSpanInternal(
            in: bufferText,
            allowFieldStartCapitalization: allowFieldStartCapitalization,
            personalDictionary: personalDictionary,
            closeWords: .probe,
            lettersSettleAFirstWord: lettersSettleAFirstWord,
            streakState: &capsLockStreakActive
        ) != nil
    }

    /// True when `correctTrailingSpan` would, or with a judge's answer might, change the text. Leaves
    /// the Caps-Lock streak as it is, so a caller can ask "was there something to fix?" about a word
    /// it has decided not to touch. Never asks the judge.
    public func wouldCorrectTrailingSpan(
        in bufferText: String,
        allowFieldStartCapitalization: Bool,
        personalDictionary: Set<String> = AppSettings.defaultPersonalDictionary
    ) -> Bool {
        var streak = capsLockStreakActive
        return correctTrailingSpanInternal(
            in: bufferText,
            allowFieldStartCapitalization: allowFieldStartCapitalization,
            personalDictionary: personalDictionary,
            closeWords: .probe,
            streakState: &streak
        ) != nil
    }

    /// The fix for the end of `bufferText`, unless it would change a word of the personal
    /// dictionary. The rules below know such a word only as it stands in the dictionary; this
    /// keeps them from changing it in another shape ("bnext's", or a slip somebody taught as a
    /// word of their own, typed in capitals). Every way of asking the fixer goes through here.
    func correctTrailingSpanInternal(
        in bufferText: String,
        allowFieldStartCapitalization: Bool,
        personalDictionary: Set<String>,
        closeWords handling: CloseWordsHandling,
        lettersSettleAFirstWord: Bool = false,
        streakState: inout Bool
    ) -> (oldLength: Int, original: String, replacement: String)? {
        // Looked at before the rules run, so that the model is not asked about such a word.
        let lastToken = bufferText.lastIndex(where: { $0.isWhitespace })
            .map { bufferText[bufferText.index(after: $0)...] } ?? bufferText[...]
        if lastToken.contains(where: { $0 == "'" || $0 == "\u{2019}" }),
           PersonalWords.word(in: lastToken, of: personalDictionary) != nil
        {
            streakState = false
            return debugWord?.left(.ownWord)
        }
        guard let span = trailingSpanFix(
            in: bufferText,
            allowFieldStartCapitalization: allowFieldStartCapitalization,
            personalDictionary: personalDictionary,
            closeWords: handling,
            lettersSettleAFirstWord: lettersSettleAFirstWord,
            streakState: &streakState
        ) else { return nil }
        guard PersonalWords.areKept(from: span.original, in: span.replacement, of: personalDictionary) else {
            streakState = false
            return debugWord?.left(.ownWord)
        }
        return span
    }

    private func trailingSpanFix(
        in bufferText: String,
        allowFieldStartCapitalization: Bool,
        personalDictionary: Set<String>,
        closeWords handling: CloseWordsHandling,
        lettersSettleAFirstWord: Bool = false,
        streakState: inout Bool
    ) -> (oldLength: Int, original: String, replacement: String)? {
        guard !bufferText.isEmpty, let lastCh = bufferText.last, !lastCh.isWhitespace else {
            streakState = false
            return nil
        }

        // Split trailing whitespace-delimited raw token
        let tokenStartIdx: String.Index
        if let lastSpace = bufferText.lastIndex(where: { $0.isWhitespace }) {
            tokenStartIdx = bufferText.index(after: lastSpace)
        } else {
            tokenStartIdx = bufferText.startIndex
        }
        let prefixBeforeRaw = String(bufferText[..<tokenStartIdx])
        let rawToken = String(bufferText[tokenStartIdx...])
        let leadingPunct = String(rawToken.prefix { "([\"'".contains($0) })
        let word = String(rawToken.dropFirst(leadingPunct.count))
        guard !word.isEmpty else { return nil }

        let prefixBeforeWord = prefixBeforeRaw + leadingPunct

        // 1. Inverted Caps Lock (Shift held with Caps Lock on, e.g., "tHIS", "hELLO")
        if isInvertedCapsLockWord(word) {
            let atStart = isAtSentenceStart(prefixBeforeWord: prefixBeforeWord, allowFieldStart: true)
            let fixed = normalizeCapsWord(word, atSentenceStart: atStart, personalDictionary: personalDictionary, closeWords: handling)
            streakState = true
            return fixed == word ? nil : (word.count, word, fixed)
        }

        // 2. Accidental Caps Lock (ALL-CAPS typo like "WHA", active streak, or 2+ consecutive ALL-CAPS English words)
        if isAllCapsToken(word) {
            let lower = word.lowercased()
            if !Self.preservedAcronyms.contains(word) && !sessionIgnoredWords.contains(lower) {
                // 2a. Misspelled ALL-CAPS curated slip (e.g., "WHA" -> "What", "TEH" -> "The")
                if Self.safeSlips[lower] != nil {
                    let atStart = isAtSentenceStart(prefixBeforeWord: prefixBeforeWord, allowFieldStart: true)
                    let fixed = normalizeCapsWord(word, atSentenceStart: atStart, personalDictionary: personalDictionary, closeWords: handling)
                    streakState = true
                    return fixed == word ? nil : (word.count, word, fixed)
                }

                // 2b. Continuation of an active Caps-Lock streak ("DONE" -> "done", "OR" -> "or")
                if streakState && isPlainEnglishCapsWord(word, personalDictionary: personalDictionary) {
                    let atStart = isAtSentenceStart(prefixBeforeWord: prefixBeforeWord, allowFieldStart: true)
                    let fixed = normalizeCapsWord(word, atSentenceStart: atStart, personalDictionary: personalDictionary, closeWords: handling)
                    return fixed == word ? nil : (word.count, word, fixed)
                }

                // 2c. Two consecutive ALL-CAPS plain English words ("ARE YOU" -> "Are you"), preserving single emphasized words ("Do NOT")
                if leadingPunct.isEmpty,
                   prefixBeforeRaw.hasSuffix(" "),
                   !prefixBeforeRaw.hasSuffix("  "),
                   isPlainEnglishCapsWord(word, personalDictionary: personalDictionary)
                {
                    let beforeSpace = String(prefixBeforeRaw.dropLast())
                    let prevStartIdx: String.Index
                    if let prevSpace = beforeSpace.lastIndex(where: { $0.isWhitespace }) {
                        prevStartIdx = beforeSpace.index(after: prevSpace)
                    } else {
                        prevStartIdx = beforeSpace.startIndex
                    }
                    let prefixBeforePrevRaw = String(beforeSpace[..<prevStartIdx])
                    let prevRaw = String(beforeSpace[prevStartIdx...])
                    let prevPunct = String(prevRaw.prefix { "([\"'".contains($0) })
                    let prevWord = String(prevRaw.dropFirst(prevPunct.count))

                    if isPlainEnglishCapsWord(prevWord, personalDictionary: personalDictionary) {
                        let prevAtStart = isAtSentenceStart(
                            prefixBeforeWord: prefixBeforePrevRaw + prevPunct,
                            allowFieldStart: true
                        )
                        let fixedPrev = normalizeCapsWord(
                            prevWord,
                            atSentenceStart: prevAtStart,
                            personalDictionary: personalDictionary,
                            closeWords: handling
                        )
                        let fixedCurr = normalizeCapsWord(
                            word,
                            atSentenceStart: false,
                            personalDictionary: personalDictionary,
                            closeWords: handling
                        )
                        streakState = true
                        let origSpan = prevWord + " " + word
                        let replSpan = fixedPrev + " " + fixedCurr
                        return (origSpan.count, origSpan, replSpan)
                    }
                }
            }
            streakState = false
            return debugWord?.left(.allCapitals)
        }

        // 3. Space-shift rescue for "o t<word>" -> "to <word>" (e.g., "want o tpackge" -> "want to package")
        if leadingPunct.isEmpty,
           prefixBeforeRaw.hasSuffix(" "),
           !prefixBeforeRaw.hasSuffix("  "),
           word.count >= 4,
           word.lowercased().hasPrefix("t")
        {
            let beforeSpace = String(prefixBeforeRaw.dropLast())
            let prevStartIdx = beforeSpace.lastIndex(where: { $0.isWhitespace }).map { beforeSpace.index(after: $0) } ?? beforeSpace.startIndex
            let prevWord = String(beforeSpace[prevStartIdx...])
            if prevWord.lowercased() == "o" {
                let tail = String(word.dropFirst())
                if !isSpelledRight(word.lowercased()) {
                    let fixedTail: String?
                    if isSpelledRight(tail.lowercased()) {
                        fixedTail = tail
                    } else {
                        fixedTail = correctWord(tail, inSentence: tail, personalDictionary: personalDictionary, closeWords: handling)
                    }
                    if let fixedTail {
                        streakState = false
                        let origSpan = prevWord + " " + word
                        let toWord = prevWord == "O" ? "To" : "to"
                        return (origSpan.count, origSpan, "\(toWord) \(fixedTail)")
                    }
                }
            }
        }

        // 4. Standard spelling fix + sentence-start capitalization
        streakState = false
        let baseFix = correctWord(word, inSentence: bufferText, personalDictionary: personalDictionary, closeWords: handling)
            ?? (lettersSettleAFirstWord ? firstWordByItsLetters(word, endOf: bufferText, personalDictionary: personalDictionary) : nil)
        var candidate = baseFix ?? word

        let atStart = isAtSentenceStart(
            prefixBeforeWord: prefixBeforeWord,
            allowFieldStart: allowFieldStartCapitalization
        )
        if atStart,
           let first = candidate.first,
           first.isLowercase,
           isASCIIWordOrApostrophe(candidate),
           !candidate.dropFirst().contains(where: { $0.isUppercase }),
           !Self.developerLexicon.contains(candidate.lowercased()),
           !personalDictionary.contains(candidate.lowercased()),
           !sessionIgnoredWords.contains(word.lowercased())
        {
            candidate = candidate.prefix(1).uppercased() + candidate.dropFirst()
        }

        return candidate == word ? nil : (word.count, word, candidate)
    }

    public func applyLiveCorrectionsToSentence(
        _ sentence: String,
        personalDictionary: Set<String> = AppSettings.defaultPersonalDictionary
    ) -> String {
        var result = ""
        var localStreak = false
        let delimiters = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".,?!;:"))
        sentenceAllowance = (Self.judgeQuestionsPerSentence, Self.judgeSecondsPerSentence)
        defer { sentenceAllowance = nil }

        // From where it differs from the last sentence, or from where that one was in doubt
        var before = goneThrough
        goneThrough = GoneThrough()
        if before.personalDictionary != personalDictionary || before.ignoredWords != sessionIgnoredWords { before.stops = [] }
        let same = zip(before.typed, sentence).prefix { $0 == $1 }.count
        before.stops.removeAll { $0.length > same }
        var length = before.stops.last?.length ?? 0
        if let stop = before.stops.last {
            result = stop.result
            localStreak = stop.streak
        }
        var keeps = sentence.count <= Self.longestSentenceKept
        decidedBetweenWords = false

        for ch in sentence.dropFirst(length) {
            length += 1
            let isDelim = ch.unicodeScalars.allSatisfy { delimiters.contains($0) }
            if isDelim {
                if let span = correctTrailingSpanInternal(
                    in: result,
                    allowFieldStartCapitalization: true,
                    personalDictionary: personalDictionary,
                    closeWords: .decide,
                    streakState: &localStreak
                ) {
                    result.removeLast(min(span.oldLength, result.count))
                    result.append(span.replacement)
                }
                result.append(ch)
                keeps = keeps && !decidedBetweenWords
                if keeps { before.stops.append((length, result, localStreak)) }
            } else {
                result.append(ch)
            }
        }
        if !before.stops.isEmpty, sentence.count <= Self.longestSentenceKept {
            goneThrough = GoneThrough(
                typed: sentence, personalDictionary: personalDictionary, ignoredWords: sessionIgnoredWords, stops: before.stops
            )
        }
        return result
    }

    private func applyCaseStyle(from original: String, to replacement: String) -> String {
        // Preserve explicit capitalization built into replacement (e.g., MagSafe, iPad, I'm)
        if replacement.contains(where: { $0.isUppercase }) {
            return replacement
        }
        if let first = original.first, first.isUppercase {
            return replacement.prefix(1).uppercased() + replacement.dropFirst()
        }
        return replacement
    }

    /// Optimal string alignment (Damerau-Levenshtein) distance between two strings.
    public static func damerauLevenshteinDistance(_ lhs: String, _ rhs: String) -> Int {
        let a = Array(lhs)
        let b = Array(rhs)
        let m = a.count
        let n = b.count
        if m == 0 { return n }
        if n == 0 { return m }

        var d = Array(repeating: Array(repeating: 0, count: n + 1), count: m + 1)
        for i in 0...m { d[i][0] = i }
        for j in 0...n { d[0][j] = j }

        for i in 1...m {
            for j in 1...n {
                let cost = (a[i - 1] == b[j - 1]) ? 0 : 1
                var best = min(
                    d[i - 1][j] + 1,       // deletion
                    d[i][j - 1] + 1,       // insertion
                    d[i - 1][j - 1] + cost // substitution
                )
                if i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1] {
                    best = min(best, d[i - 2][j - 2] + cost) // transposition
                }
                d[i][j] = best
            }
        }
        return d[m][n]
    }
}
