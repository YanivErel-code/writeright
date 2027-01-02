import Foundation

/// What the debug log notes about one finished word while a key is handled: what the fixer looked at, what the model said and why the word
/// was left. The fixer and the learner hold it only while the log is on and only for the word a key has just finished
/// (`FastTypoCorrector.debugWord`), so each of their calls is nothing at all otherwise.
///
/// Reasons overwrite each other: the last one is the one that counts.
public final class DebugWord: @unchecked Sendable {
    /// Why a word was left.
    enum Why: String {
        case knownWord = "a known word"
        case oneLetter = "a single letter"
        case noWord = "not only letters"
        case markAtIt = "a mark right in front of it or behind it: left to the check of the sentence"
        case apostropheAtTheEdge = "an apostrophe at its edge"
        case allCapitals = "all capitals"
        case capitalInside = "a capital inside the word"
        case capitalInFront = "a capital at the front: it may be a name"
        case ownWord = "in the personal dictionary, or put back since WriteRight was started"
        case toolName = "the name of a tool"
        case companyName = "the name of a company"
        case twoWords = "two words written as one, or a plural in -ys: left to the check of the sentence"
        case slippedSpace = "the space beside it may be in the wrong place: left to the check of the sentence"
        case inUse = "a word people use, though the spell checker does not know it"
        case nothingClose = "no word is close to it"
        case tableDoubted = "the model leans to another word than the one of the table"
        case otherWord = "the model is sure of another word than those that may come in"
        case onlyLeans = "the model only leans to a word, and that is not the spell checker's first guess"
        case notSure = "the model is not sure"
        case noAnswer = "the model did not answer in time, and the letters leave a doubt"
        case nobodyToAsk = "no model to ask, and the letters leave a doubt"
        case letterInFront = "a known word with a letter in front: it may be a name"
        case beforeReturn = "Return sends the line, and too little of a sentence stands in front of the word"
        case offersAList = "the field offers a list, and Return may choose from it"
        case putBackBefore = "put back here before"
        case sameWord = "the model wrote the same word, or none that may come in"
        case noReply = "the model did not answer in time"
        case tooFarBack = "too far back to change it, too many keys for a terminal, or a mention in between"
        case brokenOnScreen = "the terminal does not show it in one piece with the words behind it"
    }

    /// Why a word was changed, where it was not the model that said so.
    private enum WhyFixed: String {
        case theWordI = "the word I has a capital"
        case startOfSentence = "a capital at the start of the sentence"
        case name = "a name that is written with a capital"
        case capsLock = "Caps Lock was on"
        case letters = "the letters leave no doubt, or it is a common slip"
    }

    /// A word that was looked at once more when there were words behind it.
    final class Look {
        let typed: String
        let behind: String
        fileprivate(set) var why: Why?
        fileprivate(set) var reply: String?
        fileprivate(set) var answer: SecondLook.Answer?
        fileprivate(set) var tookMs: Double?
        fileprivate(set) var isFixed = false

        fileprivate init(_ word: SecondLook.Word) {
            typed = word.typed
            behind = word.behind
        }

        var fields: DebugFields {
            [
                "word": .text(typed), "behindIt": .text(behind.trimmingCharacters(in: .whitespaces)), "reply": reply.map { .text($0) },
                "model": answer.map { .text($0.word) }, "sure": answer.map { .part($0.probability) }, "needed": answer.map { .part($0.limit) },
                "modelMs": tookMs.map(DebugValue.part), "done": .text(isFixed ? "fixed" : "left"), "why": isFixed ? nil : why.map { .text($0.rawValue) },
            ]
        }
    }

    let time: Date
    let app: DebugApp
    let endedBy: String
    /// What the record of keys held. Never written as it is: it may be a password.
    let typed: String
    /// The text in front of the caret, once the check in front of the model has let it through.
    private(set) var textOnScreen: String?
    private(set) var why: Why?
    private(set) var looks: [Look] = []
    var heldBack: SkipReason?
    private var fix: LiveFix?
    var isFixed: Bool { fix != nil }

    private var mayBe: [String] = []
    private var askedAt: DispatchTime?
    private var verdict: WordChoiceVerdict?
    private var tookMs: Double?

    init(typed: String, endedBy key: String, at time: Date, in app: DebugApp) {
        self.typed = typed
        self.time = time
        self.app = app
        endedBy = [" ": "Space", "\r": "Return"][key] ?? key
    }

    // MARK: From the fixer and the learner

    /// The gate is open: this text may be corrected, and shown to the model. (From the learner, which is asked before the fixer: when
    /// that one is not asked at all, the word was put back here before.)
    func reads(_ text: String) {
        if looks.isEmpty { textOnScreen = text }
        stays(.putBackBefore)
    }

    /// The fixer begins with the word.
    func begins() {
        stays(nil)
        mayBe = []
        verdict = nil
    }

    func stays(_ why: Why?) {
        if let look = looks.last { look.why = why } else { self.why = why }
    }

    /// In the place of `return nil`.
    func left<Fix>(_ why: Why) -> Fix? {
        stays(why)
        return nil
    }

    func mayBe(_ words: [String]) {
        mayBe = words
        askedAt = .now()
    }

    func answered(_ verdict: WordChoiceVerdict) {
        self.verdict = verdict
        tookMs = askedAt.map(Self.milliseconds)
    }

    func looksAgain(at word: SecondLook.Word) { looks.append(Look(word)) }

    func asksAgain() { askedAt = .now() }

    func wrote(_ reply: SecondLook.Reply) { looks.last?.reply = reply.pieces.map(\.text).joined().trimmingCharacters(in: .whitespaces) }

    func answeredAgain(_ answer: SecondLook.Answer?) {
        guard let look = looks.last else { return }
        look.answer = answer
        look.tookMs = askedAt.map(Self.milliseconds)
        look.why = answer == nil ? (look.reply == nil ? .noReply : .sameWord) : .notSure
    }

    private static func milliseconds(since start: DispatchTime) -> Double {
        Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000
    }

    // MARK: For the line

    /// The word as it was typed, with the marks around it.
    var token: String { Self.words(of: textOnScreen ?? typed).last ?? "" }

    static func words(of text: String) -> [String] { text.split(whereSeparator: \.isWhitespace).map(String.init) }

    /// Whether the word stands in this text, with whatever marks around it.
    func stands(in text: String) -> Bool {
        func bare(_ word: String) -> String { word.trimmingCharacters(in: .punctuationCharacters) }
        let word = bare(token)
        return !word.isEmpty && Self.words(of: text).contains { bare($0) == word }
    }

    /// Nothing to say about it. A word with a capital is most often the first of a sentence.
    var isPlain: Bool {
        guard heldBack == nil, fix == nil else { return false }
        switch why {
        case nil, .knownWord, .oneLetter: return true
        // ("teh?", "(teh)" and "well-konwn" are something to say)
        case .noWord: return wasFinishedBefore || pieces.allSatisfy { $0.count < 2 || Self.isInUse($0) }
        case .capitalInFront: return Self.isInUse(token.trimmingCharacters(in: .punctuationCharacters))
        default: return false
        }
    }

    /// Of "word, " the Space finishes nothing: the comma did, and the word had its line then. Only in a terminal does a mark finish nothing.
    var wasFinishedBefore: Bool { !KeystrokeBuffer.terminalBundleIDs.contains(app.id) && token.last.map { ".,?!;:".contains($0) } == true }

    /// The words in what was typed between two spaces.
    private var pieces: [String] {
        token.replacingOccurrences(of: "\u{2019}", with: "'").split { !$0.isLetter && $0 != "'" }
            .map { $0.trimmingCharacters(in: .punctuationCharacters) }
    }

    private static func isInUse(_ word: String) -> Bool {
        WordLists.shared.isInUse(word.lowercased()) || GrammarGuardData.contractionsWithoutApostrophe.values.contains(word.lowercased())
    }

    /// All there is to say about it. What of that may be written is decided elsewhere (`DebugHidden`).
    var fields: DebugFields {
        [
            "word": .text(fix?.word ?? token), "endedBy": .text(endedBy),
            "couldBe": mayBe.isEmpty ? nil : .list(mayBe.map { .text($0) }), "model": verdict.map { .text($0.inWords) },
            "modelMs": verdict == nil || verdict == .unavailable ? nil : tookMs.map(DebugValue.part),
            "done": .text(isFixed ? "fixed" : "left"), "to": fix.map { .text($0.meant) }, "why": isFixed ? whyFixed.map { .text($0.rawValue) } : reason,
        ]
    }

    private var reason: DebugValue {
        // (one word, and the marks are all around it)
        let isOneWord = pieces.count == 1 && token.trimmingCharacters(in: .punctuationCharacters).count == pieces[0].count
        return .text(heldBack?.title ?? (why == .noWord && isOneWord ? .markAtIt : why)?.rawValue ?? "")
    }

    private var whyFixed: WhyFixed? {
        guard let fix, verdict?.word?.lowercased() != fix.meant.lowercased() else { return nil }
        guard fix.word.lowercased() == fix.meant.lowercased() else { return .letters }
        if ["i", "i'", "i\u{2019}"].contains(fix.word.prefix(2)) { return .theWordI }
        guard fix.word.dropFirst() == fix.meant.dropFirst() else { return fix.word.dropFirst().contains(where: \.isUppercase) ? .capsLock : .name }
        // The fixer left the word, and the capital came with its place. Where it gave it the capital itself there is no reason to leave it
        return why == nil ? .name : .startOfSentence
    }

    /// - Returns: whether the fix came from the last look, and not from the word that was finished.
    func isFixed(by fix: LiveFix) -> Bool {
        guard let look = looks.last, look.typed == fix.word, look.answer?.word == fix.meant else {
            self.fix = fix
            return false
        }
        look.isFixed = true
        return true
    }
}

extension WordChoiceVerdict {
    /// The word the model is for.
    var word: String? {
        switch self {
        case .sure(let word), .likely(let word): word
        case .notSure, .gaveUp, .unavailable: nil
        }
    }

    var inWords: String {
        switch self {
        case .sure(let word): "sure of \(word)"
        case .likely(let word): "leans to \(word)"
        case .notSure: "not sure"
        case .gaveUp: "no answer in time"
        case .unavailable: "not asked"
        }
    }
}
