import Foundation

/// The names of companies (`CompanyNames`) in the check of the sentence, for every model: a name is not turned into another word,
/// however sure the model was.
///
/// "ramp" in "ramp card" is a company, and in "the ramp is steep" a word. What a name that is a word as well may become depends on
/// what stands around it. Measured on 2,546 lines with a mistake and 4,825 without one: a name of the list, typed as such a word, was
/// right more than 99 times in 100. So it keeps its letters, and the rules below are about the rest.
extension GrammarGuard {
    /// Token `i` is the name of a company, or may be one, and `proposed` (one word or two, in small letters) is something else.
    static func losesItsCompany(_ i: Int, becoming proposed: [String], _ context: Context) -> Bool {
        let token = context.a[i], typed = token.lower
        guard !typed.isEmpty, let first = proposed.first else { return false }
        // "wendys" -> "Wendy's", "shell" -> "she'll", "tmobile" -> "t-mobile": the same letters. ("sumup" is not "sum up")
        let letters = without("'-", in: first)
        if proposed.count == 1, without("'-", in: typed) == letters { return false }

        if let name = CompanyNames.nameUnlikeAnyWord(in: typed) {
            // "three jeep" -> "jeeps", and back
            let bare = without("'-", in: name)
            return proposed.count > 1 || ![bare, bare + "s", bare + "es"].contains(letters)
        }
        if isPartOfACompanyName(i, context) || losesACompanysThing(i, becoming: proposed, context) { return true }
        if CompanyNames.nearAWord.contains(companyForm(token)) { return hasACompanysThingBehind(i, context) }
        guard CompanyNames.thatAreWords.contains(companyForm(token)) else { return false }
        // One word is no slip of two
        if proposed.count > 1 { return true }
        let data = GrammarGuardData.self, previous = wordInFront(of: i, context)
        // "he chase it" -> "he chases it", also "he bill customers", and not "my square card" -> "my squared card"
        let isAForm = !Inflection.relations(from: typed, to: first).isEmpty
        if hasACompanysThingBehind(i, context) { return !isAForm || !doesSomething(behind: previous) }
        if isAForm { return false }
        if data.wordsInFrontOfACompany.contains(previous) { return true }
        // "the nest message", "would lime to": the small words everybody types are where most slips belong
        if data.notANoun.contains(first) || data.smallWordsOfEverySentence.contains(first) || data.wordsACompanyIsASlipOf.contains(first) { return false }
        return !standsWhereNoCompanyDoes(i, behind: previous, context)
    }

    /// "the boots of capitalism", "a wise range", "i lime it", "to clover the field", "very downy": a company has no article, stands behind
    /// no "i" or "will", and nobody says how much of one it is. ("moved to ramp" it is, and so may be whatever a sentence begins with.)
    private static func standsWhereNoCompanyDoes(_ i: Int, behind previous: String, _ context: Context) -> Bool {
        let data = GrammarGuardData.self
        if context.a[i].trail.isEmpty, context.word(i + 1) == "of" { return true }
        if previous == "to" {
            let inFront = max(context.sentenceStart(of: i), i - 5)..<(i - 1)
            return !inFront.contains { data.movesToACompany.contains(context.word($0)) }
        }
        return data.articles.contains(previous) || doesSomething(behind: previous) || data.wordsNoCompanyStandsBehind.contains(previous)
    }

    /// "i bill", "they will chase"
    private static func doesSomething(behind previous: String) -> Bool {
        GrammarGuardData.subjectPronouns.contains(previous) || GrammarGuardData.modals.contains(previous)
    }

    /// The word in front of token `i` in its sentence, if no mark stands between.
    private static func wordInFront(of i: Int, _ context: Context) -> String {
        i > context.sentenceStart(of: i) && context.a[i - 1].trail.isEmpty ? context.word(i - 1) : ""
    }

    /// The token without the "'s" of an owner.
    private static func companyForm(_ token: Token) -> String {
        let form = PersonalWords.dictionaryForm(of: token.core)
        return form.hasSuffix("'s") ? String(form.dropLast(2)) : form
    }

    /// "ramp card", "the chase account": right behind it stands what somebody has of a company or does with it.
    private static func hasACompanysThingBehind(_ i: Int, _ context: Context) -> Bool {
        guard i + 1 < context.a.count, context.a[i].trail.isEmpty, context.a[i + 1].lead.isEmpty,
              GrammarGuardData.thingsOfACompany.contains(companyForm(context.a[i + 1]))
        else { return false }
        // "the nest payment" is the next one
        return GrammarGuardData.companiesWithFewThings[companyForm(context.a[i])].map { $0.contains(companyForm(context.a[i + 1])) } ?? true
    }

    /// Nothing comes between the two words of "ramp card": not "ramp a card". ("we need to chase payment" -> "chase the payment" is
    /// another thing.)
    static func splitsACompany(before i: Int, _ context: Context) -> Bool {
        guard i > 0, i < context.a.count else { return false }
        if isPartOfACompanyName(i - 1, context), isPartOfACompanyName(i, context) { return true }
        let previous = wordInFront(of: i - 1, context)
        return isACompanysThing(i, context) && previous != "to" && !doesSomething(behind: previous)
    }

    /// The "card" of "ramp card" is no "car": with a company in front of it it is right as well.
    private static func losesACompanysThing(_ i: Int, becoming proposed: [String], _ context: Context) -> Bool {
        isACompanysThing(i, context) && (proposed.count > 1 || Inflection.relations(from: context.a[i].lower, to: proposed[0]).isEmpty)
    }

    private static func isACompanysThing(_ i: Int, _ context: Context) -> Bool {
        guard i > 0, hasACompanysThingBehind(i - 1, context) else { return false }
        let name = companyForm(context.a[i - 1])
        return CompanyNames.thatAreWords.contains(name) || CompanyNames.nearAWord.contains(name) || CompanyNames.isUnlikeAnyWord(name)
    }

    /// One of the words of "wells fargo", "best buy", "bank of america", with the others around it.
    static func isPartOfACompanyName(_ i: Int, _ context: Context) -> Bool {
        let a = context.a
        func plain(_ k: Int) -> String { CompanyNames.plain(a[k].text) }
        for start in max(0, i - 4)...i {
            guard let names = CompanyNames.ofSeveralWords[plain(start)] else { continue }
            for name in names where start + name.count > i && start + name.count <= a.count {
                let end = start + name.count - 1
                let stands = (1..<name.count).allSatisfy { k in
                    let word = plain(start + k)
                    return word == name[k] || start + k == end && word == name[k] + "'s"
                }
                // (a full stop behind "st." belongs to it)
                let isOnePiece = (start..<end).allSatisfy {
                    ["", "."].contains(a[$0].trail) && a[$0 + 1].lead.isEmpty || a[$0].core.isEmpty || a[$0 + 1].core.isEmpty
                }
                if stands, isOnePiece { return true }
            }
        }
        return false
    }

    /// Two words that are a company, or begin one, and no word with a space in it: "ramp card", "wells fargo".
    static func isACompanyInTwoWords(_ i: Int, becoming proposed: String, _ context: Context) -> Bool {
        let whole = without("'-", in: proposed)
        // "door dash" -> "doordash", "you tube" -> "youtube"
        if CompanyNames.unlikeAnyWord.contains(whole) { return false }
        if [i, i + 1].contains(where: { CompanyNames.isUnlikeAnyWord(context.a[$0].lower) }) { return true }
        return isPartOfACompanyName(i, context) && isPartOfACompanyName(i + 1, context) || isACompanysThing(i + 1, context)
    }
}

extension GrammarGuardData {
    /// What stands right behind the name of a company, when it is one: "ramp card", "chase account", "lime scooter".
    static let thingsOfACompany: Set<String> = [
        "card", "cards", "account", "accounts", "invoice", "invoices", "app", "apps", "login", "logins", "subscription", "subscriptions", "order",
        "orders", "store", "stores", "website", "site", "support", "stock", "stocks", "shares", "receipt", "receipts", "payment", "payments",
        "statement", "statements", "transaction", "transactions", "transfer", "transfers", "balance", "checkout", "purchase", "purchases", "refund",
        "reimbursement", "reimbursements", "membership", "rewards", "gift", "coupon", "coupons", "voucher", "delivery", "driver", "drivers", "ceo",
        "employee", "employees", "thermostat", "doorbell", "cam", "camera", "cameras", "hub", "api", "dashboard", "integration", "plugin",
        "extension", "profile", "workspace", "insurance", "credit", "debit", "bank", "banking", "loan", "mortgage", "portal", "laptop", "laptops",
        "tablet", "headphones", "scooter", "scooters", "processor", "processors", "cpu", "cpus", "gpu", "gpus", "chip", "chips", "page", "link",
        "email", "emails", "newsletter", "team", "rep", "prescription", "pills", "tablets", "dose", "bot", "customer", "customers", "reward",
        "cashback", "crm", "sdk", "ipo", "branch", "branches", "atm", "reader", "readers", "terminal", "flight", "flights", "warehouse", "outlet",
        "franchise",
    ]

    /// A company whose name is often a slip, with the things that are its own: "nest payment" is the next one.
    static let companiesWithFewThings: [String: Set<String>] = [
        "nest": ["app", "thermostat", "doorbell", "cam", "camera", "cameras", "hub"],
        "amd": ["processor", "processors", "cpu", "cpus", "gpu", "gpus", "chip", "chips", "laptop", "laptops", "driver", "drivers", "stock", "shares",
                "card", "cards"],
        "ge": ["app", "stock", "shares", "employee", "employees", "ceo"],
        "ea": ["app", "account", "store", "stock", "ceo"],
        // "our mobil app", "the chanel link", "we bilt apps", "i wii email you"
        "mobil": ["stock", "shares", "rewards", "gift"],
        "chanel": ["store", "stores", "outlet", "gift", "stock", "ceo"],
        "bilt": ["card", "cards", "rewards", "app", "account"],
        "automattic": ["stock", "shares", "employee", "employees", "ceo"],
        "gett": ["app", "driver", "drivers", "account"],
        "clal": ["insurance", "stock", "shares"],
        "productiv": ["app", "dashboard", "login"],
        "gree": ["stock", "shares", "ceo"],
        "wii": ["store"],
        "tock": ["app", "account"],
        "kong": ["api", "plugin", "dashboard"],
        "saks": ["card", "store", "stores", "outlet", "gift", "stock"],
        "nio": ["stock", "shares", "app", "ceo"],
        "noom": ["app", "account", "subscription", "membership"],
    ]

    /// In front of a company: "paid with chase", "we use slack", "have you tried wish".
    static let wordsInFrontOfACompany: Set<String> = [
        "on", "with", "from", "at", "via", "by", "in", "using", "use", "uses", "used", "through", "called", "named", "tried", "love", "hate",
    ]

    /// In front of "to" and a company: "we moved to ramp", "he talked to chase".
    static let movesToACompany: Set<String> = [
        "switch", "switched", "switching", "move", "moved", "moving", "migrate", "migrated", "migrating", "go", "goes", "gone", "went", "back",
        "came", "send", "sent", "sending", "talk", "talked", "talking", "spoke", "write", "wrote", "pay", "paid", "belongs", "connect", "connected",
        "add", "added", "upload", "uploaded", "post", "posted", "subscribe", "subscribed", "subscription", "access", "login", "similar", "compared",
    ]

    /// In front of a word that is none: how much, and which.
    static let wordsNoCompanyStandsBehind: Set<String> = [
        "this", "that", "these", "those", "some", "any", "no", "every", "each", "very", "so", "too", "quite", "really", "more", "most", "less", "as",
        "not", "one", "two", "three", "was", "were", "am", "been", "being", "be", "please",
    ]

    /// Words everybody types, one key or letter away from the name of a company, that `notANoun` and `smallWordsOfEverySentence` do not
    /// have: "would lime to" ("like"), "nest week" ("next").
    static let wordsACompanyIsASlipOf: Set<String> = [
        "like", "next", "need", "needs", "want", "know", "make", "take", "time", "back", "here", "help", "good", "last", "most", "much", "more",
        "come", "came", "give", "gave", "going", "really", "right", "think", "thing", "where", "these", "those", "some", "same", "well",
        "went", "work", "again", "down", "tell", "shall", "start", "chance", "case", "mind", "call", "voice", "lunch", "book", "room", "best",
        "safe", "sent", "team",
    ]
}
