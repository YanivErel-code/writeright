import Foundation

/// What the debug log notes about one check of a sentence, from the key that began it to its end. There is one only while the log is on.
///
/// The parts of a check that read, ask and decide find it as `DebugCheck.current`, so nothing has to be handed on to them. They run on more
/// than one thread.
public final class DebugCheck: @unchecked Sendable {
    @TaskLocal static var current: DebugCheck?

    /// What is looked at before a text is read. When the look ends there, it was for this reason.
    public enum Step: String, Sendable {
        case app = "paused in this app, or it is WriteRight itself"
        case switches = "checking is switched off"
        case secureField = "a password field"
        case commandLine = "a command line"
        case typedSince = "something was typed since"
        case onScreen = "too little text, it could not be seen on screen, or the field is not one for text"
        case length = "too short to check"
        case dismissed = "a suggestion for this sentence was dismissed"
        case picture = "it would take a picture or a mention out of the text"
    }

    /// Why a whole reply was dropped before anybody looked at the changes in it.
    enum Dropped: String {
        case cutOff = "it was cut off"
        case empty = "it was empty"
        case length = "it is too long or too short for the same text put right"
        case lineBreak = "it has a line break or an invisible character that the text does not have"
        case otherWords = "too few words of the text are in it"
        case answer = "it reads like an answer"
        case noPieces = "it is not known how sure the model was of each word"
        /// This one is no mistake: nothing was changed.
        case sameText
    }

    enum Ending: Equatable {
        /// Given up before the text went anywhere, as most checks are while somebody types on.
        case notSent
        case leftAlone(String)
        case givenUp
        case failed
        /// Return did not wait any longer.
        case tooLate
        case answered
    }

    private let log: DebugLog
    private let typed: String
    private let began: (time: Date, app: DebugApp)
    let isAskedFor: Bool
    /// Asked about while the person types on (`DebugLog.askedAhead`).
    let isAhead: Bool

    private let lock = NSLock()
    private var step: Step?
    private var sentence: String?
    private var hidden: DebugHidden?
    private var askedAt: Date?
    private var answeredAt: Date?
    private var endedAt: Date?
    private var sent: [String] = []
    private var replies: [String] = []
    private var modelMs: Int?
    private var isWorthSending = true
    private var isKnown = false
    private var dropped: [Dropped] = []
    private var changes: [DebugValue] = []
    private var offered: String?
    private var isShown = false
    private var notShownBecause: String?
    private var problem: String?
    private(set) var ending = Ending.notSent

    init(log: DebugLog, typed: String, at time: Date, in app: DebugApp, isAskedFor: Bool = false, isAhead: Bool = false) {
        self.log = log
        self.typed = typed
        began = (time, app)
        self.isAskedFor = isAskedFor
        self.isAhead = isAhead
    }

    private func note(_ change: () -> Void) { lock.withLock(change) }

    // MARK: From the look at the field

    public static func looks(at step: Step) {
        guard let current else { return }
        current.note { current.step = step }
    }

    func read<Reading>(_ look: SentenceCheck.Look<Reading>) {
        switch look {
        case .leaveAlone: leaves(because: lock.withLock { step }?.rawValue ?? "nothing to read")
        // (that there are only three letters yet is not said of a password)
        case .tooShort: leaves(because: (log.hides(in: began.app) == nil ? Step.length : .onScreen).rawValue)
        case .sentence(let text, _):
            // It has passed every check there is in front of the model.
            sees(text, hidden: log.hides(in: began.app))
            if !isAskedFor { log.settle(with: text, typed: typed) }
        }
    }

    /// Everything that was read is in the line, or belongs to an answer in it: one text that is hidden hides the line. The same text may
    /// come up on screen a moment later.
    private func sees(_ text: String, hidden now: DebugHidden?) {
        note {
            let isTheSame = sentence == text
            if sentence == nil || (isTheSame ? now == nil : hidden == nil) { hidden = now }
            sentence = text
        }
    }

    /// The answer is there, and something other than the field speaks against it.
    public static func doesNotShow(because step: Step) { current?.leaves(because: step.rawValue) }

    /// At the first look nothing was asked yet. At the one before something is shown there is an answer, and it is not shown.
    private func leaves(because why: String) {
        note { if ending == .answered { notShownBecause = why } else { ending = .leftAlone(why) } }
    }

    // MARK: From the model and the check of its reply

    func asks<Offer>(_ text: String, isolation: isolated (any Actor)? = #isolation, _ ask: () async throws -> Offer?) async throws -> Offer? {
        note {
            (askedAt, ending, sent, replies, changes, problem, isWorthSending) = (log.now(), .givenUp, [], [], [], nil, true)
            (isKnown, dropped) = (false, [])
        }
        do {
            let answer = try await ask()
            note { (answeredAt, ending, offered) = (log.now(), .answered, answer.map { ($0 as? GrammarCheckResult)?.corrected ?? "\($0)" }) }
            return answer
        } catch {
            note { if !(error is CancellationError) { (ending, problem) = (.failed, error.localizedDescription) } }
            throw error
        }
    }

    /// The text that goes to the model, or that it has nothing in it to check.
    func sends(_ isWorthSending: Bool) { note { self.isWorthSending = isWorthSending } }

    /// The answer is that of the last check of this text, and nobody is asked.
    func knowsTheAnswer() { note { isKnown = true } }

    /// In the place of `return nil`, where a whole reply is dropped.
    static func drops<Text>(_ why: Dropped) -> Text? {
        if let current { current.note { current.dropped.append(why) } }
        return nil
    }

    func answered(_ text: String, _ answer: GrammarProofreader.Answer) {
        note {
            sent.append(text)
            replies.append(answer.content)
            modelMs = (modelMs ?? 0) + answer.latencyMs
        }
    }

    /// Every change the reply makes, and which rule let it through or held it back.
    func wants(_ wanted: [GrammarGuard.Change], tooManyLookups: Bool, needed: (GrammarGuard.Change) -> Double?) {
        let lines = wanted.map { change -> DebugValue in
            let isKept = change.kept && !tooManyLookups, why = change.kept && tooManyLookups ? GrammarGuard.Reason.tooManyLookups : change.reason
            let needed = needed(change)
            return .fields([
                "from": .text(change.from), "to": .text(change.to), "done": .text(isKept ? "let through" : "held back"), "why": .text(why.rawValue),
                "sure": change.confidence.map(DebugValue.part), "needed": change.confidence == nil ? nil : needed.map { $0.isFinite ? .part($0) : .text("never") },
            ])
        }
        note { changes = lines }
    }

    /// `ask`, on another thread than the one that made this check.
    public func around(
        _ text: String, _ ask: @escaping @Sendable () async throws -> GrammarCheckResult?
    ) async throws -> GrammarCheckResult? {
        try await Self.$current.withValue(self) { try await asks(text, ask) }
    }

    // MARK: The end

    /// Called on the main thread when the waiting at Return is over.
    public func returnGoesOn() {
        note { if ending == .givenUp { ending = .tooLate } }
        isOver(wasGivenUp: false)
    }

    /// The reply is the text, letter for letter.
    var foundNothing: Bool {
        lock.withLock { ending == .answered && offered == nil && changes.isEmpty && dropped.allSatisfy { $0 == .sameText } }
    }

    func shows() { note { isShown = true } }

    func isOver(wasGivenUp: Bool) {
        let now = log.now()
        note {
            endedAt = now
            // An answer nobody saw: the next key came before the pause in which it would have been shown.
            if wasGivenUp, ending == .answered, !isShown, notShownBecause == nil { ending = .givenUp }
        }
        let (sentence, hidden) = lock.withLock { (self.sentence, self.hidden) }
        log.write(self, began: began, sentence: sentence, hidden: hidden)
    }

    /// All there is to say about it. What of that may be written is decided elsewhere (`DebugHidden`).
    var fields: DebugFields {
        lock.withLock {
            let text = sentence ?? "", sent = self.sent.joined(separator: "\n"), reply = replies.joined(separator: "\n")
            let took = askedAt.map { DebugValue.milliseconds((answeredAt ?? endedAt ?? $0).timeIntervalSince($0)) }
            var fields: DebugFields = [
                "text": .text(text), "askedFor": isAskedFor ? .yes(true) : nil, "sent": self.sent.isEmpty || sent == text ? nil : .text(sent),
                "reply": replies.isEmpty ? nil : .text(reply == sent ? "the same text" : reply), "modelMs": modelMs.map { .number($0) },
                "changes": changes.isEmpty ? nil : .list(changes), "done": .text(done), "why": whyNothingOfTheReply(isTheSame: reply == sent).map { .text($0) },
                "offered": offered.map { .text($0) },
                "askedAfterMs": askedAt.map { .milliseconds($0.timeIntervalSince(began.time)) }, "tookMs": took,
            ]
            if let problem { fields.list.append(("problem", .text(problem))) }
            return fields
        }
    }

    private var done: String {
        switch ending {
        case .givenUp: return "given up: the next key, a click or another app came first"
        case .failed: return "the model could not be asked"
        case .tooLate: return "no answer in the time that Return waits"
        case .notSent, .leftAlone: return "not checked"
        case .answered:
            if let notShownBecause { return "answered and not shown: \(notShownBecause)" }
            if offered != nil { return "offered" }
            if !isWorthSending { return "nothing in it to check" }
            if isKnown { return "nothing to offer, as at the last check of this text" }
            return replies.isEmpty ? "the model did not answer" : "nothing to offer"
        }
    }

    /// Somebody who sees a right reply and no change that was judged wants to know why.
    private func whyNothingOfTheReply(isTheSame: Bool) -> String? {
        guard ending == .answered, !replies.isEmpty, !isTheSame else { return nil }
        // (a text of several parts has a reply for each)
        if let why = dropped.first(where: { $0 != .sameText }) { return (replies.count > 1 ? "a whole part" : "the whole reply") + " was thrown away: " + why.rawValue }
        return changes.isEmpty && offered == nil && dropped.isEmpty ? "nothing of the reply could be used" : nil
    }

    // MARK: Around a check

    /// What a check reads, asks and shows, each with a note of it. Without a log they are handed back as they came.
    @MainActor static func watching<Reading, Offer>(
        _ check: DebugCheck?,
        _ read: @escaping @MainActor (Bool) -> SentenceCheck.Look<Reading>, _ ask: @escaping @MainActor (String) async throws -> Offer?,
        _ show: @escaping @MainActor (Offer, Reading) -> Void, _ showNothing: @escaping @MainActor () -> Void
    ) -> (
        read: @MainActor (Bool) -> SentenceCheck.Look<Reading>, ask: @MainActor (String) async throws -> Offer?,
        show: @MainActor (Offer, Reading) -> Void, showNothing: @MainActor () -> Void
    ) {
        guard let check else { return (read, ask, show, showNothing) }
        return (
            read: { toShow in
                let look = read(toShow)
                check.read(look)
                return look
            },
            ask: { sentence in try await check.asks(sentence) { try await ask(sentence) } },
            show: { offer, reading in
                check.shows()
                show(offer, reading)
            },
            showNothing: {
                check.shows()
                showNothing()
            }
        )
    }
}
