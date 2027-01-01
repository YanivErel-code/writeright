import AppKit
import Foundation

public final class FastTypoCorrector {
    public var sessionIgnoredWords: Set<String> = []
    private let spellDocumentTag: Int

    /// Asked when several real words are equally close to what was typed ("peece": piece or
    /// peace?), and whether a word with one close to it was a slip at all. Without one, see `correctWord`. Only `correctTrailingSpan`, `correctWord` and
    /// `applyLiveCorrectionsToSentence` ever ask it; `mayCorrectTrailingSpan` and
    /// `wouldCorrectTrailingSpan` never do.
    public var wordJudge: WordChoiceJudge?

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
    }

    /// What to do with a word that has several equally close corrections.
    enum CloseWordsHandling {
        /// Decide: ask the judge when there is one, else follow the rule for having none.
        case decide
        /// Only find out whether there is anything to decide. Nobody is asked, and such a word
        /// counts as one that may be corrected.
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
        "ont": "not",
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
        "usefull": "useful", "vegtable": "vegetable", "writen": "written", "yesturday": "yesterday"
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

    /// The instant typo fixer makes this of it at the next space, and asks nobody.
    static func isMended(_ typed: String, as meant: String) -> Bool { safeSlips[typed] == meant }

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
    /// When the spell checker has one close word for what was typed, that word is taken. When
    /// several real words are equally close (one edit away each), no fixed choice can be right:
    /// "peece" is "piece" in one sentence and "peace" in the next. Then the sentence decides:
    /// - with a `wordJudge`, the word it is sure of is taken. A word it only finds likely is taken
    ///   when the spell checker's guess list, which is ordered by the sentence, starts with the
    ///   same word. Nothing is changed when it is not sure, or when it was asked and gave up;
    /// - without one (or when there was nobody to ask), the word is changed only if the spell
    ///   checker's two own answers agree: its first choice, which ignores the sentence, and the
    ///   first close word of its guess list. Where they differ, the first choice was the wrong
    ///   word in almost every measured case, and nothing is changed.
    /// And where only one word is close, a judge that knows many words is asked whether what was typed is one
    /// of its own (`WordChoiceJudge.confirm`): then it stays. The same is asked about the word a judge picked.
    /// Two kinds of words keep an agreement from counting, because the spell checker's order says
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
        guard !word.isEmpty else { return nil }

        // Standalone lowercase "i" -> "I", unless the user undid it or keeps "i" as a word of their own
        if word == "i" {
            return (sessionIgnoredWords.contains("i") || personalDictionary.contains("i")) ? nil : "I"
        }

        // Skip single-character tokens
        guard word.count >= 2 else { return nil }

        // Hard skip guards: only ASCII letters and apostrophes
        for scalar in word.unicodeScalars {
            let v = scalar.value
            let isUpper = (v >= 65 && v <= 90)
            let isLower = (v >= 97 && v <= 122)
            let isApostrophe = (v == 39)
            if !isUpper && !isLower && !isApostrophe {
                return nil
            }
        }

        // Skip leading/trailing apostrophe weirdness
        if word.hasPrefix("'") || word.hasSuffix("'") {
            return nil
        }

        let lower = word.lowercased()

        // Skip ALLCAPS acronyms (length >= 2)
        let lettersOnly = word.filter { $0.isLetter }
        if lettersOnly.count >= 2 && lettersOnly.allSatisfy({ $0.isUppercase }) {
            return nil
        }

        // Skip camelCase / PascalCase with internal uppercase (e.g., macOS, iPad, camelCase, WriteRight)
        if word.count >= 2 {
            let tail = word.dropFirst()
            if tail.contains(where: { $0.isUppercase }) {
                return nil
            }
        }

        // Skip personal dictionary, session-ignored words, and developer/CLI lexicon
        if personalDictionary.contains(lower)
            || sessionIgnoredWords.contains(lower)
            || Self.developerLexicon.contains(lower)
        {
            return nil
        }

        // 1. Curated high-confidence slip table
        if let mapped = Self.safeSlips[lower] {
            let styled = applyCaseStyle(from: word, to: mapped)
            return styled == word ? nil : styled
        }

        // A word typed with a capital letter that the dictionary does not know is far more often a
        // name, a product or a place than a typo. Only the curated table above may change one;
        // silently turning somebody's surname into a different word is the worst thing this can do.
        if word.first?.isUppercase == true { return nil }

        // 2. Contextual NSSpellChecker fallback for words >= 3 characters
        guard word.count >= 3 else { return nil }

        let contextString: String
        let wordNSRange: NSRange
        if !sentenceContext.isEmpty && sentenceContext.hasSuffix(word) {
            contextString = sentenceContext
            let fullLen = (contextString as NSString).length
            let wordLen = (word as NSString).length
            wordNSRange = NSRange(location: fullLen - wordLen, length: wordLen)
        } else if !sentenceContext.isEmpty {
            contextString = sentenceContext + " " + word
            let fullLen = (contextString as NSString).length
            let wordLen = (word as NSString).length
            wordNSRange = NSRange(location: fullLen - wordLen, length: wordLen)
        } else {
            contextString = word
            wordNSRange = NSRange(location: 0, length: (word as NSString).length)
        }

        let sc = NSSpellChecker.shared
        let checkResults = sc.check(
            contextString,
            range: wordNSRange,
            types: NSTextCheckingResult.CheckingType.spelling.rawValue,
            options: nil,
            inSpellDocumentWithTag: spellDocumentTag,
            orthography: nil,
            wordCount: nil
        )

        // Confirm the word itself is actually flagged as misspelled
        let isMisspelled = checkResults.contains { result in
            result.resultType == .spelling && NSEqualRanges(result.range, wordNSRange)
        }
        guard isMisspelled else { return nil }

        let rawCorrection = sc.correction(
            forWordRange: wordNSRange,
            in: contextString,
            language: "en_US",
            inSpellDocumentWithTag: spellDocumentTag
        )
        let guesses = sc.guesses(
            forWordRange: wordNSRange,
            in: contextString,
            language: "en_US",
            inSpellDocumentWithTag: spellDocumentTag
        ) ?? []

        let inputIsAllLower = word.allSatisfy { !$0.isUppercase }
        let maxDist = 1

        var chosen: String?
        if let exactCaseFix = guesses.first(where: { $0.lowercased() == lower && $0 != word }) {
            // Exact same letters, capitalization-only fix (e.g. "france" -> "France", "english" -> "English")
            chosen = exactCaseFix
        } else if let corr = rawCorrection, !corr.contains(" ") {
            let corrLower = corr.lowercased()
            let corrDist = Self.damerauLevenshteinDistance(lower, corrLower)
            let corrStartsUpper = corr.first?.isUppercase == true
            let unambiguousLongTwoEdit = (
                word.count >= 7
                && !corrStartsUpper
                && corrDist == 2
                && guesses.count == 1
                && corrLower.first == lower.first
            )
            if inputIsAllLower && corrStartsUpper {
                if corrLower == lower {
                    chosen = corr
                } else {
                    // Different-word proper noun (e.g. "moel" -> "Joel"): reject proper noun and pick lowercase guess
                    chosen = guesses.first { candidate in
                        guard !candidate.contains(" "),
                              candidate.first?.isUppercase == false
                        else { return false }
                        return Self.damerauLevenshteinDistance(lower, candidate.lowercased()) <= maxDist
                    }
                }
            } else if corrDist <= maxDist || unambiguousLongTwoEdit {
                chosen = corr
            } else {
                chosen = nil
            }
        } else {
            // If NSSpellChecker.correction returned nil, only take a high-confidence single-word guess
            // within tight edit distance (1 for <= 4 chars, 2 for >= 7 chars when unambiguous).
            let matchingGuesses = guesses.filter { candidate in
                guard !candidate.contains(" ") else { return false }
                if inputIsAllLower && candidate.first?.isUppercase == true { return false }
                let d = Self.damerauLevenshteinDistance(lower, candidate.lowercased())
                return d <= maxDist || (word.count >= 7 && guesses.count == 1 && d == 2)
            }
            if let first = matchingGuesses.first,
               Self.damerauLevenshteinDistance(lower, first.lowercased()) == 1
                || (word.count >= 6 && matchingGuesses.count == 1)
            {
                chosen = first
            } else {
                chosen = nil
            }
        }

        // Several real words are equally close to what was typed. Which one is right depends on
        // the sentence, so the choice above (made without it) does not stand.
        let close = closeWords(to: word, lower: lower, guesses: guesses, firstChoice: rawCorrection)
        if !close.caseFixLeads {
            var candidates = close.candidates
            var others = 0
            if let first = chosen, !candidates.contains(first) {
                if Self.isPlainLowercaseWord(first) {
                    candidates.append(first)
                } else {
                    others = 1 // "web-hook", "web hook": a rival, but not a word to compare
                }
            }
            if candidates.count + others >= 2 {
                switch handling {
                case .probe:
                    chosen = close.near.first ?? candidates.first ?? chosen
                case .decide:
                    decidedBetweenWords = true
                    var verdict = WordChoiceVerdict.unavailable
                    let mayAsk = sentenceAllowance.map { $0.questions > 0 && $0.seconds > 0 } ?? true
                    if candidates.count >= 2, let judge = wordJudge,
                       let sentence = WordChoiceContext.sentenceInFront(ofTrailingWord: word, in: contextString)
                    {
                        if mayAsk {
                            let asked = DispatchTime.now().uptimeNanoseconds
                            verdict = judge.choose(among: candidates, after: sentence, insteadOf: word)
                            if let allowance = sentenceAllowance {
                                let waited = Double(DispatchTime.now().uptimeNanoseconds - asked) / 1_000_000_000
                                sentenceAllowance = (allowance.questions - 1, allowance.seconds - waited)
                            }
                        }
                        // With too few words in front there is never an answer.
                        if verdict == .gaveUp || verdict == .unavailable,
                           ModelWordJudge.wordCount(sentence) >= ModelWordJudge.minimumWordsInFront
                        {
                            wordsWithoutAnswer += 1
                        }
                    }
                    switch verdict {
                    case .sure(let picked):
                        // An answer that is not one of the words asked about is no answer.
                        guard candidates.contains(picked) else { return nil }
                        // The typed letters are a name. A language model finds any one name far
                        // less probable than "him" or "and", whatever the sentence: its being
                        // sure of another word says nothing here.
                        if let name = close.caseFix, picked != name { return nil }
                        chosen = picked
                    case .likely(let picked):
                        // Two readings of the sentence agree: the model's leading word and the
                        // first close word of the spell checker's list.
                        guard close.unoffered.isEmpty, close.caseFix == nil,
                              let topGuess = close.near.first, picked == topGuess
                        else { return nil }
                        chosen = topGuess
                    case .notSure, .gaveUp:
                        return nil
                    case .unavailable:
                        // The spell checker's two answers agreeing says nothing about a word it
                        // never offers, or about a name typed without its capital: with one of
                        // those in reach, nothing is changed.
                        guard close.unoffered.isEmpty, close.caseFix == nil,
                              let firstChoice = rawCorrection, let topGuess = close.near.first,
                              firstChoice == topGuess
                        else { return nil }
                        chosen = topGuess
                    }
                }
                guard let candidate = chosen else { return nil }
                // "vnext" is a name and not "next"
                if Slip.isALetterInFront(of: candidate.lowercased(), typed: lower) { return nil }
                let styled = applyCaseStyle(from: word, to: candidate)
                return styled == word ? nil : styled
            }
        }

        // QWERTY first-character neighbor rescue for >= 5-char slips (e.g., "waulity" -> "quality", "wuestion" -> "question", "srite" -> "write")
        // Not when a word nobody is offered is one slip away: "fuckign" is not "ducking".
        if chosen == nil, word.count >= 5, close.unoffered.isEmpty, let rescued = qwertyFirstKeyRescue(lower) {
            chosen = rescued
        }

        guard let candidate = chosen else { return nil }
        // "vnext" is a name and not "next"
        if Slip.isALetterInFront(of: candidate.lowercased(), typed: lower) { return nil }
        // That no other word is close does not say that this one was meant: "webhook", "ansible" and "saskia"
        // are words the spell checker does not know. A model that knows more of them is asked. (Not while a whole
        // sentence is cleaned for a model: that one reads it all.)
        if handling == .decide, sentenceAllowance == nil, candidate.lowercased() != lower, let judge = wordJudge,
           let sentence = WordChoiceContext.sentenceInFront(ofTrailingWord: word, in: contextString)
        {
            switch judge.confirm(candidate, after: sentence, insteadOf: word) {
            case .notSure, .gaveUp: return nil
            case .sure, .likely, .unavailable: break
            }
        }
        let styled = applyCaseStyle(from: word, to: candidate)
        return styled == word ? nil : styled
    }

    /// The real words that are equally close to a misspelt word.
    private struct CloseWords {
        /// The spell checker's guesses one edit away, in its own order (which follows the sentence).
        let near: [String]
        /// The typed letters with other capitals ("france" -> "France", "kim" -> "Kim"), when the
        /// spell checker offers that among its guesses or as its first choice: what was typed is
        /// a name without its capital.
        let caseFix: String?
        /// True when that is the first thing the guess list offers: then it is taken, as before.
        let caseFixLeads: Bool
        /// Words one edit away that the spell checker knows but never offers.
        let unoffered: [String]

        var candidates: [String] {
            near + (caseFix.map { [$0] } ?? []) + unoffered
        }
    }

    private func closeWords(to word: String, lower: String, guesses: [String], firstChoice: String?) -> CloseWords {
        var near: [String] = []
        var firstNearIndex: Int?
        for (index, guess) in guesses.enumerated()
        where guess != lower
            && Self.isPlainLowercaseWord(guess)
            && !near.contains(guess)
            && Self.damerauLevenshteinDistance(lower, guess) <= 1
        {
            near.append(guess)
            if firstNearIndex == nil { firstNearIndex = index }
        }
        func isCaseFix(_ text: String) -> Bool {
            text.lowercased() == lower && text != word
        }
        let caseFixIndex = guesses.firstIndex(where: isCaseFix)
        let caseFixLeads: Bool
        if let caseFixIndex {
            caseFixLeads = firstNearIndex.map { caseFixIndex < $0 } ?? true
        } else {
            caseFixLeads = false
        }
        return CloseWords(
            near: near,
            caseFix: caseFixIndex.map { guesses[$0] } ?? firstChoice.flatMap { isCaseFix($0) ? $0 : nil },
            caseFixLeads: caseFixLeads,
            unoffered: UnofferedWords.oneEditFrom(lower).filter { !near.contains($0) }
        )
    }

    /// Lower-case ASCII letters and inner apostrophes only: one ordinary word, not a name, not
    /// "web-hook", not "a lot".
    static func isPlainLowercaseWord(_ text: String) -> Bool {
        guard !text.isEmpty, !text.hasPrefix("'"), !text.hasSuffix("'") else { return false }
        return text.unicodeScalars.allSatisfy { (97...122).contains($0.value) || $0.value == 39 }
    }

    private static let qwertyNeighbors: [Character: [Character]] = [
        "q": ["w", "a"], "w": ["q", "e", "s"], "e": ["w", "r", "d"], "r": ["e", "t", "f"], "t": ["r", "y", "g"],
        "y": ["t", "u", "h"], "u": ["y", "i", "j"], "i": ["u", "o", "k"], "o": ["i", "p", "l"], "p": ["o", "l"],
        "a": ["q", "s", "z"], "s": ["a", "w", "d", "x"], "d": ["s", "e", "f", "c"], "f": ["d", "r", "g", "v"],
        "g": ["f", "t", "h", "b"], "h": ["g", "y", "j", "n"], "j": ["h", "u", "k", "m"], "k": ["j", "i", "l"],
        "l": ["k", "o", "p"], "z": ["a", "s", "x"], "x": ["z", "s", "d", "c"], "c": ["x", "d", "f", "v"],
        "v": ["c", "f", "g", "b"], "b": ["v", "g", "h", "n"], "n": ["b", "h", "j", "m"], "m": ["n", "j", "k"]
    ]

    private func qwertyFirstKeyRescue(_ lower: String) -> String? {
        let chars = Array(lower)
        guard chars.count >= 5, let neighbors = Self.qwertyNeighbors[chars[0]] else { return nil }
        let sc = NSSpellChecker.shared
        // 1) Direct exact dictionary match after 1 adjacent-key swap on char 0 (e.g. "wuestion" -> "question", "srite" -> "write")
        for nb in neighbors {
            var mod = chars
            mod[0] = nb
            let s = String(mod)
            if sc.checkSpelling(of: s, startingAt: 0, language: "en_US", wrap: false, inSpellDocumentWithTag: spellDocumentTag, wordCount: nil).location == NSNotFound {
                return s
            }
        }
        // 2) Adjacent-key swap on char 0 + single-edit/transposition fix (e.g. "waulity" -> "qaulity" -> "quality")
        if chars.count >= 6 {
            for nb in neighbors {
                var mod = chars
                mod[0] = nb
                let s = String(mod)
                let r = NSRange(location: 0, length: s.utf16.count)
                if let c = sc.correction(forWordRange: r, in: s, language: "en_US", inSpellDocumentWithTag: spellDocumentTag),
                   !c.contains(" "),
                   c.first == nb,
                   Self.damerauLevenshteinDistance(s, c.lowercased()) == 1
                {
                    return c
                }
            }
        }
        return nil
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
        let range = NSSpellChecker.shared.checkSpelling(
            of: lower,
            startingAt: 0,
            language: "en_US",
            wrap: false,
            inSpellDocumentWithTag: spellDocumentTag,
            wordCount: nil
        )
        return range.location == NSNotFound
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
            let lowerTrimmed = trimmed.lowercased()
            let abbreviations = ["e.g.", "i.e.", "etc.", "vs.", "mr.", "mrs.", "ms.", "dr."]
            if abbreviations.contains(where: { lowerTrimmed.hasSuffix($0) }) {
                return false
            }
            return true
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
    public func correctTrailingSpan(
        in bufferText: String,
        allowFieldStartCapitalization: Bool,
        personalDictionary: Set<String> = AppSettings.defaultPersonalDictionary,
        resumingCapsLockStreak: Bool? = nil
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
        personalDictionary: Set<String> = AppSettings.defaultPersonalDictionary
    ) -> Bool {
        correctTrailingSpanInternal(
            in: bufferText,
            allowFieldStartCapitalization: allowFieldStartCapitalization,
            personalDictionary: personalDictionary,
            closeWords: .probe,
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
    private func correctTrailingSpanInternal(
        in bufferText: String,
        allowFieldStartCapitalization: Bool,
        personalDictionary: Set<String>,
        closeWords handling: CloseWordsHandling,
        streakState: inout Bool
    ) -> (oldLength: Int, original: String, replacement: String)? {
        // Looked at before the rules run, so that the model is not asked about such a word.
        let lastToken = bufferText.lastIndex(where: { $0.isWhitespace })
            .map { bufferText[bufferText.index(after: $0)...] } ?? bufferText[...]
        if lastToken.contains(where: { $0 == "'" || $0 == "\u{2019}" }),
           PersonalWords.word(in: lastToken, of: personalDictionary) != nil
        {
            streakState = false
            return nil
        }
        guard let span = trailingSpanFix(
            in: bufferText,
            allowFieldStartCapitalization: allowFieldStartCapitalization,
            personalDictionary: personalDictionary,
            closeWords: handling,
            streakState: &streakState
        ) else { return nil }
        guard PersonalWords.areKept(from: span.original, in: span.replacement, of: personalDictionary) else {
            streakState = false
            return nil
        }
        return span
    }

    private func trailingSpanFix(
        in bufferText: String,
        allowFieldStartCapitalization: Bool,
        personalDictionary: Set<String>,
        closeWords handling: CloseWordsHandling,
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
            return nil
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
                let sc = NSSpellChecker.shared
                let wordMisspelled = sc.checkSpelling(of: word.lowercased(), startingAt: 0, language: "en_US", wrap: false, inSpellDocumentWithTag: spellDocumentTag, wordCount: nil).location != NSNotFound
                if wordMisspelled {
                    let fixedTail: String?
                    if sc.checkSpelling(of: tail.lowercased(), startingAt: 0, language: "en_US", wrap: false, inSpellDocumentWithTag: spellDocumentTag, wordCount: nil).location == NSNotFound {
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
