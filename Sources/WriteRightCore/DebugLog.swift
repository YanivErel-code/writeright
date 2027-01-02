import Combine
import Foundation

/// Writes down what WriteRight did with each word and each sentence, and why, for somebody who wants to find out why something was or was
/// not fixed. Off unless the person switches it on in Settings; then it is on for seven days (`DebugLogPeriod`). The file is
/// `~/Library/Logs/WriteRight/debug.jsonl` (`DebugLogFile`), and `scripts/read_debug_log.py` tells it as a story.
///
/// It is the one thing in WriteRight that puts what somebody types on disk. So
/// - nothing is written that was typed in an app that is paused, or while WriteRight is, or while macOS hides the typing (`DebugApp.isLeftAlone`);
/// - words get in only when they are known to stand on screen. What the record of keys holds may be a password, and a word of it waits in
///   memory until it was seen (`waiting`). Of one that never is, and of a terminal or a field whose text cannot be read, there are times and
///   reasons and nothing that says anything of the words (`hides`, `DebugHidden`): a guess that is good enough for the model on this Mac is
///   not good enough for a file;
/// - the key of the model server is not in any of it.
///
/// Off, each call is one look at a switch, and nothing is put together. On, the calls of the key path note what happened and hand it to a
/// queue of this class, which makes the line and writes it. Nothing that goes wrong there is noticed anywhere but in Settings.
///
/// Everything here is called on the main thread, except what `DebugCheck` says of itself.
public final class DebugLog: ObservableObject, @unchecked Sendable {
    /// That of the app. (Nothing is made on disk before it is switched on.)
    public static let shared = DebugLog(defaults: .standard, file: DebugLogFile(
        home: NSHomeDirectory(), folderName: AppSettings.appSupportFolderName(bundleIdentifier: Bundle.main.bundleIdentifier)
    ))

    @Published private var period: DebugLogPeriod
    /// Why the last line could not be written.
    @Published public private(set) var problem: String?
    public private(set) var isOn: Bool

    /// Where somebody writes now. Set by the app.
    public var place: () -> DebugApp = { DebugApp(name: "", id: "", isLeftAlone: true) }
    /// The version, the model and the switches that matter. Set by the app.
    public var about: () -> DebugFields = { [:] }

    private let defaults: UserDefaults
    private let file: DebugLogFile
    private let writer: DebugLogWriter
    let now: () -> Date

    /// What the last line of the kind `start` said.
    private var lastAbout: String?
    /// The word that is being looked at, from the key that finished it until it is known what becomes of it.
    private var word: DebugWord?
    private weak var fixer: FastTypoCorrector?
    /// Words that were left before anybody asked whether they stand on screen, the oldest first.
    private var waiting: [DebugWord] = []
    static let mostWaiting = 30, longestWait: TimeInterval = 30
    /// What the last look at a field or a terminal said: in which app, and why its words are hidden. Before the first one they all are.
    private var look: (app: String, hidden: DebugHidden?)?
    /// What was found about the last fix, and about the last text somebody asked about: more may have been typed since.
    private var fixWas: DebugHidden?, askedWas: DebugHidden?
    private var keyTime: UInt64 = 0
    private var lastNoCheck: (why: String, app: DebugApp, at: Date)?, lastHidden: (why: String, app: DebugApp, at: Date)?
    private var screen = DebugScreen()
    private var fixedBy = DebugFixer.badge

    init(defaults: UserDefaults, file: DebugLogFile, now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.file = file
        self.now = now
        let period = DebugLogPeriod(storedIn: defaults)
        self.period = period
        isOn = period.isOn
        writer = DebugLogWriter(file: file)
        writer.onProblem = { [weak self] problem in
            DispatchQueue.main.async { self?.problem = problem }
        }
        endsInTime()
    }

    // MARK: On and off

    public var url: URL { file.file }
    public var hasFile: Bool { file.exists }
    /// What the list of fixes in the app says of itself. True of fixes that are older than the log, and of those that outlast it.
    public var whereFixesAre: String {
        "They are kept in memory until WriteRight quits" + (hasFile
            ? ". Those made while the debug log was on are in its file as well, until that is deleted."
            : ", and none of them is on disk.")
    }
    public var offDate: Date? { period.goesOff }

    public func switchOn() {
        guard !isOn else { return }
        lastAbout = nil
        period.switchOn(at: now())
        keep()
        start("switched on")
        fileChanged()
    }

    public func switchOff() {
        guard isOn else { return }
        stop("switched off")
        period.switchOff(at: now())
        keep()
    }

    /// The file goes at once. While the log is on, a new one begins.
    public func deleteFile() {
        writer.removeFile()
        period.fileDeleted()
        keep()
        lastAbout = nil
        start("the log was deleted")
        fileChanged()
    }

    /// Called every now and then.
    public func timePasses() {
        endsInTime()
        forgetWaiting()
        if isOn { start(lastAbout == nil ? "WriteRight was started" : "something changed") }
    }

    private func endsInTime() {
        let before = period, mustGo = period.timePasses(to: now())
        if before != period {
            if isOn, !period.isOn { stop("seven days are over") }
            keep()
        }
        if mustGo { writer.removeFile() }
    }

    /// WriteRight is about to quit. Waits for the last lines, but not for a disk that does not answer.
    public func willQuit() {
        stop("WriteRight was quit")
        writer.wait(atMost: 0.5)
    }

    /// For tests: what was noted so far is on disk.
    func flush() { writer.wait(atMost: 10) }

    /// For Settings: until when it is on, and when the file goes.
    public func says(_ date: (Date) -> String) -> String? { period.says(date) }

    /// Settings looks whether there is one.
    private func fileChanged() {
        writer.wait(atMost: 0.5)
        objectWillChange.send()
    }

    private func keep() {
        isOn = period.isOn
        period.store(in: defaults)
        if !isOn { problem = nil }
    }

    private func start(_ why: String) {
        let about = self.about(), text = "\(about.list)"
        guard isOn, text != lastAbout else { return }
        lastAbout = text
        write(.start, in: nil, hidden: nil) { ["why": .text(why)] + about }
    }

    private func stop(_ why: String) {
        guard isOn else { return }
        wordStays()
        look = nil
        waiting.forEach { _ in writer.noteUnseen() }
        waiting = []
        write(.end, in: nil, hidden: nil) { ["why": .text(why)] }
        screen = DebugScreen()
        lastNoCheck = nil
    }

    // MARK: Lines

    /// - Parameters:
    ///   - hidden: what `hides` says. Nil as well where nothing that was typed is in the line.
    ///   - fields: put together on the queue.
    private func write(
        _ kind: DebugLine.Kind, at time: Date? = nil, in app: DebugApp?, hidden: DebugHidden?, _ fields: @escaping @Sendable () -> DebugFields
    ) {
        guard isOn else { return }
        writer.write(time ?? now(), kind, app, hidden, fields)
    }

    /// A line that has something in it that was typed.
    /// - Parameter began: when and in which app it was typed, where that is a while ago: the person may be in another one by now.
    private func writeTyped(
        _ kind: DebugLine.Kind, _ began: (time: Date, app: DebugApp)? = nil, hidden: DebugHidden?, _ fields: @escaping @Sendable () -> DebugFields
    ) {
        let here = place(), app = began?.app ?? here
        guard !here.isLeftAlone, !app.isLeftAlone else { return }
        write(kind, at: began?.time, in: app, hidden: hidden, fields)
    }

    /// The one place where it is decided whether a line may hold what was typed: nil where it may, and otherwise why not. Without a look
    /// that says it stands on screen it may not.
    func hides(in app: DebugApp) -> DebugHidden? {
        guard let look, look.app == app.id else { return .notSeen }
        return look.hidden
    }

    /// Said at each look at a terminal, before anything is made of it.
    /// - Parameter screen: the last of what it shows; nil where it does not let other apps read that.
    public func terminalShows(_ screen: String?, typed: String) {
        guard isOn else { return }
        look = (place().id, screen == nil ? .unreadableTerminal : screen.map { DebugHidden.isShown(typed, on: $0) } == true ? nil : .notSeen)
    }

    /// Said at each look at a field elsewhere.
    /// - Parameter text: what was read in it; nil where that is not possible, and all there is is the record of keys.
    public func fieldShows(_ text: String?) {
        guard isOn else { return }
        look = (place().id, text == nil ? .unreadableField : text.map(DebugHidden.isMasked) == true ? .notSeen : nil)
    }

    // MARK: Words

    /// When the key was pressed that is being handled now (`CGEvent.timestamp`).
    public func keyPressed(at time: UInt64) { keyTime = time }

    /// A word was finished, and the instant fixer is about to look at it. It may be anything that was typed, also a password.
    public func word(_ typed: String, endedBy key: String, fixer: FastTypoCorrector) {
        guard isOn else { return }
        wordStays()
        let app = place()
        guard !app.isLeftAlone else { return }
        word = DebugWord(typed: typed, endedBy: key, at: now(), in: app)
        self.fixer = fixer
        fixer.debugWord = word
    }

    /// Nothing was changed about it. (Also called where there was no word.)
    public func wordStays() {
        guard let done = word else { return }
        word = nil
        fixer?.debugWord = nil
        finish(done)
    }

    private func finish(_ done: DebugWord) {
        let hidden = hides(in: done.app) ?? (done.textOnScreen == nil ? .notSeen : nil)
        settle(with: done.textOnScreen, typed: done.typed)
        // One that was left and may come up on screen yet, and one nobody looked at, can wait. Of the others there is a line in any case
        if !done.isFixed, done.heldBack == nil, done.textOnScreen == nil || hidden == .notSeen {
            waiting.append(done)
            if waiting.count > Self.mostWaiting {
                waiting.removeFirst()
                writer.noteUnseen()
            }
        } else if hidden == nil || done.isFixed || isFirstInARow(done) {
            writer.write(done, hidden)
        } else {
            writer.noteUnseen()
        }
    }

    /// Of words that are left without being seen there is one line until ten seconds go by without one. A line for each would tell how many
    /// words a hidden passphrase has, and how fast they were typed.
    private func isFirstInARow(_ word: DebugWord) -> Bool {
        let why = word.heldBack?.title ?? "", last = lastHidden
        lastHidden = (why, word.app, word.time)
        return last.map { $0.why != why || $0.app != word.app || word.time.timeIntervalSince($0.at) >= 10 } ?? true
    }

    /// `text` has passed the check in front of the model. If it is known to stand on screen, words that waited for that and are in it can be
    /// written.
    /// - Parameter typed: what the record of keys holds now. It begins anew with a click, another app, Tab and much else, and what was
    ///   typed before then is no part of this text, whatever it looks like.
    func settle(with text: String?, typed: String) {
        let app = place(), text = hides(in: app) == nil ? text : nil
        waiting.removeAll { word in
            guard word.app.id == app.id, typed.hasPrefix(word.typed) else {
                writer.noteUnseen()
                return true
            }
            guard let text, word.stands(in: text) else { return false }
            writer.write(word, nil)
            return true
        }
    }

    /// A sentence is looked at within a second or so. What was not seen by then is not kept longer.
    private func forgetWaiting() {
        let time = now()
        waiting.removeAll { word in
            guard time.timeIntervalSince(word.time) > Self.longestWait else { return false }
            writer.noteUnseen()
            return true
        }
    }

    /// The fixer held a word back, or WriteRight does not look at what is typed now.
    public func left(_ reason: SkipReason) {
        guard isOn else { return }
        if let word, reason.isAboutAWord {
            word.heldBack = reason
            if reason == .tookTooLong { wordStays() }
            return
        }
        write(.left, in: place(), hidden: nil) { ["why": .text(reason.title)] }
    }

    /// In the place of a fix, in front of Return: the field offers a list, and the word stays.
    /// - Parameter text: what was read in front of the caret.
    public func returnMayChoose(behind text: String) -> LiveFix? {
        word?.reads(text)
        return word?.left(.offersAList)
    }

    /// An instant fix is on its way into the text.
    public func fixed(_ fix: LiveFix) {
        guard isOn else { return }
        // From the key to here. (An event that has no time of its own, or an odd one, says nothing.)
        let now = ProcessInfo.processInfo.systemUptime, held = now - WritingRhythm.time(ofEvent: keyTime, now: now)
        let key = word?.endedBy, by = word?.isFixed(by: fix) == true ? DebugFixer.secondLook : .typoFixer
        fixWas = hides(in: place())
        wordStays()
        writeTyped(.fix, hidden: fixWas) {
            DebugFixer.fields(by, from: fix.original, to: fix.replacement) + ["at": key.map { .text($0) }, "keyWaitedMs": held > 0 ? .milliseconds(held) : nil]
        }
    }

    /// Delete right behind a fix.
    public func putBack(_ fixed: String, _ typed: String) {
        guard isOn else { return }
        writeTyped(.putBack, hidden: fixWas ?? hides(in: place())) { ["from": .text(fixed), "to": .text(typed)] }
    }

    // MARK: Sentences

    /// Whether a sentence can be checked at all. Each of the four is a reason of its own why none is.
    public func checksNeed(permission: Bool, isEnabled: Bool, suggestions: Bool, model: Bool) {
        guard isOn else { return }
        if !permission { return noCheck("WriteRight does not have the Accessibility permission") }
        if !isEnabled { return noCheck("WriteRight is switched off") }
        if !suggestions { return noCheck("suggestions are switched off in Settings") }
        if !model { return noCheck("the model is not ready") }
    }

    /// Nothing of what is typed is in this line, so it is written for a paused app as well. The same one is written again only after ten seconds
    /// without it: one every ten seconds would tell how long somebody typed at a hidden prompt.
    func noCheck(_ why: String) {
        let app = place()
        if isNew(why, in: app) { write(.noCheck, in: app, hidden: nil) { ["why": .text(why)] } }
    }

    private func isNew(_ why: String, in app: DebugApp) -> Bool {
        let time = now(), last = lastNoCheck
        lastNoCheck = (why, app, time)
        return last.map { $0.why != why || $0.app != app || time.timeIntervalSince($0.at) >= 10 } ?? true
    }

    /// A check is about to begin. Nil while the log is off.
    /// - Parameter typed: what the record of keys holds.
    public func check(typed: String) -> DebugCheck? {
        isOn ? DebugCheck(log: self, typed: typed, at: now(), in: place()) : nil
    }

    /// Somebody asked for a check of `text` (Option-Shift-Space, or the menu).
    public func askedFor(
        _ text: String, isolation: isolated (any Actor)? = #isolation, _ ask: () async throws -> GrammarCheckResult?
    ) async throws -> GrammarCheckResult? {
        guard isOn else { return try await ask() }
        askedWas = hides(in: place())
        return try await watch(DebugCheck(log: self, typed: "", at: now(), in: place(), isAskedFor: true), text, ask)
    }

    /// A word was finished, and the sentence is asked about ahead of the pause in which a check would show something (`SentenceByItself`).
    /// - Parameter typed: what the record of keys held then.
    public func askedAhead(
        _ text: String, typed: String, isolation: isolated (any Actor)? = #isolation, _ ask: () async throws -> GrammarCheckResult?
    ) async throws -> GrammarCheckResult? {
        guard isOn else { return try await ask() }
        return try await watch(DebugCheck(log: self, typed: typed, at: now(), in: place(), isAhead: true), text, ask)
    }

    private func watch(
        _ check: DebugCheck, _ text: String, isolation: isolated (any Actor)? = #isolation, _ ask: () async throws -> GrammarCheckResult?
    ) async throws -> GrammarCheckResult? {
        check.read(.sentence(text, ()))
        return try await DebugCheck.$current.withValue(check) {
            defer { check.isOver(wasGivenUp: Task.isCancelled) }
            return try await check.asks(text, ask)
        }
    }

    /// The same at Return, which waits for the answer on this thread. Afterwards, `DebugCheck.returnGoesOn`.
    public func askedAtReturn(_ text: String, typed: String) -> DebugCheck? {
        let check = check(typed: typed)
        check?.read(.sentence(text, ()))
        return check
    }

    func write(_ check: DebugCheck, began: (time: Date, app: DebugApp), sentence: String?, hidden: DebugHidden?) {
        switch check.ending {
        case .notSent: writer.noteNotSent()
        case .leftAlone(let why): noCheck(why)
        // (There is one for each word: only those that found something)
        case .givenUp where check.isAhead: writer.noteNotSent()
        case .answered where check.isAhead && check.foundNothing: break
        // (A line for each key would say how many there were: one in ten seconds is enough to see that something is checked there)
        case .givenUp where hidden != nil: writer.noteNotSent()
        case .answered, .givenUp, .failed, .tooLate:
            guard sentence != nil, hidden == nil || check.isAskedFor || isNew("a check without its words", in: began.app) else { return }
            writeTyped(.check, began, hidden: hidden) { check.fields }
        }
    }

    /// Who puts in the suggestion that is on screen. Without it, a click on the badge or its card.
    public func suggestionIsTaken(by fixer: DebugFixer) { fixedBy = fixer }

    /// A suggestion was put into the text, or a part of it, or could only be copied.
    public func applied(_ from: String, _ to: String, _ outcome: TextChange.Outcome, by asked: DebugFixer? = nil) {
        let by = asked ?? fixedBy
        fixedBy = .badge
        guard isOn else { return }
        let done: String? = switch outcome {
        case .done: nil
        case .untouched: "not put in: copied to the clipboard"
        case .partly: "only a part of it went in: all of it is on the clipboard"
        }
        writeTyped(.fix, hidden: (by == .askedFor ? askedWas : nil) ?? hides(in: place())) {
            DebugFixer.fields(by, from: from, to: to) + ["done": done.map { .text($0) }]
        }
    }

    /// For a sentence that is put right without anybody asking: what went in, or, with a reason, what could have and did not. (The reason is
    /// written also where the words are not: it must not have any of them in it.)
    public func byItself(_ from: String, _ to: String, leftBecause why: String? = nil) {
        guard isOn else { return }
        let hidden = hides(in: place())
        if why == nil { fixWas = hidden }
        writeTyped(.byItself, hidden: hidden) {
            ["done": .text(why == nil ? "fixed" : "left"), "why": why.map { .text($0) }, "from": .text(from), "to": .text(to)]
        }
    }

    // MARK: On screen

    /// The signs of a suggestion were placed.
    /// - Parameter badge: nil where no place was found for it.
    public func signs(underlines: Int, badge: OverlayPlacement.Result?) {
        fixedBy = .badge
        guard isOn else { return }
        let placed = badge.map { $0.place.inWords + ($0.isClear ? "" : ", over something else") }
        writeSign {
            ["underlined": .yes(underlines > 0), "badge": .text(placed ?? "no place found"), "came": .text("a suggestion")]
        }
    }

    /// Something was found at its place after all.
    public func badgeMoves(to badge: OverlayPlacement.Result?) {
        guard isOn else { return }
        writeSign { ["came": .text("the badge, at another place"), "badge": .text(badge?.place.inWords ?? "no place found")] }
    }

    /// The answer is there and its signs are not shown yet.
    public func signsWait() {
        guard isOn else { return }
        writeSign { ["came": .text("nothing yet: the text moves, a mouse button is held or the field has changed")] }
    }

    /// Called after everything that changes what is on screen. Most of it changes nothing here.
    public func onScreen(_ signs: Bool, card: Bool, message: String?) {
        guard isOn, screen != DebugScreen(signs: signs, card: card, message: message) else { return }
        for change in screen.changes(to: DebugScreen(signs: signs, card: card, message: message), at: now()) { writeSign { change } }
    }

    /// (Signs come up over paused apps as well, when one of WriteRight's own goes away there.)
    private func writeSign(_ fields: @escaping @Sendable () -> DebugFields) {
        let app = place()
        write(.sign, in: app, hidden: app.isLeftAlone ? .notSeen : hides(in: app), fields)
    }
}

/// Who put a fix into the text.
public enum DebugFixer: String, Sendable {
    case typoFixer = "the typo fixer"
    case secondLook = "the second look"
    case optionTab = "Option-Tab or Option-Shift-Space"
    case badge = "a click on the suggestion"
    case askedFor = "Option-Shift-Space or the menu"

    static func fields(_ by: DebugFixer, from: String, to: String) -> DebugFields {
        let (backspaces, typed) = KeystrokeBuffer.minimalSuffixReplacement(from: from, to: to)
        return ["by": .text(by.rawValue), "from": .text(from), "to": .text(to), "takenBack": .text(String(from.suffix(backspaces))), "typed": .text(typed)]
    }
}

/// What of WriteRight is on screen, and since when.
struct DebugScreen: Equatable {
    private var signs = false, card = false
    private var message: String?
    private var since: [String: Date] = [:]

    static func == (one: DebugScreen, other: DebugScreen) -> Bool {
        one.signs == other.signs && one.card == other.card && one.message == other.message
    }

    init(signs: Bool = false, card: Bool = false, message: String? = nil) {
        self.signs = signs
        self.card = card
        self.message = message
    }

    /// (That the signs came is said where they are placed: `DebugLog.signs`.)
    mutating func changes(to next: DebugScreen, at now: Date) -> [DebugFields] {
        var changes: [DebugFields] = []
        func went(_ name: String) -> DebugFields {
            ["went": .text(name), "shownMs": since[name].map { .milliseconds(now.timeIntervalSince($0)) }]
        }
        if signs, !next.signs { changes.append(went("the suggestion")) }
        if card != next.card { changes.append(next.card ? ["came": .text("the card")] : went("the card")) }
        if message != next.message {
            if message != nil { changes.append(went("the message")) }
            if let text = next.message { changes.append(["came": .text("a message"), "message": .text(text)]) }
        }
        for (name, was, isThere) in [("the suggestion", signs, next.signs), ("the card", card, next.card)] where isThere && !was { since[name] = now }
        if next.message != nil, next.message != message { since["the message"] = now }
        (signs, card, message) = (next.signs, next.card, next.message)
        return changes
    }
}

extension OverlayPlacement.Place {
    /// (By its name, so that a further place needs nothing here.)
    var inWords: String {
        [
            "above": "above the field", "below": "below the field", "right": "right of the field", "left": "left of the field",
            "titleStrip": "in the title bar", "besideTheLine": "beside the line", "clearInside": "inside the field, where it is empty",
            "leastText": "inside the field", "screenCorner": "in the corner of the screen",
        ]["\(self)"] ?? "\(self)"
    }
}

extension SkipReason {
    /// The others are about all that is typed, for a while.
    var isAboutAWord: Bool { ![.secureInput, .inputMethod, .listenerRestarted].contains(self) }
}

/// The part of the debug log that is not on the main thread: makes the lines and writes them, one after the other.
final class DebugLogWriter: @unchecked Sendable {
    /// More than this is not kept in memory for a disk that is slow: then lines are left out, and the next one says how many.
    static let mostInLine = 2_000

    private let file: DebugLogFile
    private let queue = DispatchQueue(label: "debug log", qos: .utility)
    var onProblem: (String?) -> Void = { _ in }
    private let lock = NSLock()
    private var inLine = 0, lost = 0

    // Only on the queue
    private let clock = DebugLine.clock()
    /// What gets no line of its own. The next line about a word or a sentence has it. Only words that were seen are counted. Of the others,
    /// and of the checks that a key gave up, it says that there were some: their number would tell how long a password is.
    private var plainWords = 0, others: Set<String> = []
    private var problem: String?

    init(file: DebugLogFile) {
        self.file = file
    }

    func write(_ time: Date, _ kind: DebugLine.Kind, _ app: DebugApp?, _ hidden: DebugHidden?, _ fields: @escaping @Sendable () -> DebugFields) {
        later { [self] in put(time, kind, app, hidden, fields()) }
    }

    func write(_ word: DebugWord, _ hidden: DebugHidden?) {
        later { [self] in
            if !word.isPlain {
                put(word.time, .word, word.app, hidden, word.fields)
            } else if hidden != nil {
                others.insert("wordsNotSeenOnScreen")
            } else if !word.wasFinishedBefore, word.token.contains(where: { $0.isLetter || $0.isNumber }) {
                plainWords += 1
            }
            for look in word.looks where hidden == nil { put(word.time, .secondLook, word.app, hidden, look.fields) }
        }
    }

    /// A word nobody saw on screen: that there was one is all that is said.
    func noteUnseen() { later { [self] in others.insert("wordsNotSeenOnScreen") } }

    /// A check that the next key gave up before anything was read.
    func noteNotSent() { later { [self] in others.insert("checksGivenUpBefore") } }

    func removeFile() { later(always: true) { [self] in file.remove() } }

    func wait(atMost seconds: TimeInterval) {
        let done = DispatchSemaphore(value: 0)
        queue.async { done.signal() }
        _ = done.wait(timeout: .now() + seconds)
    }

    private func later(always: Bool = false, _ work: @escaping @Sendable () -> Void) {
        let isTaken = lock.withLock {
            guard always || inLine < Self.mostInLine else {
                lost += 1
                return false
            }
            inLine += 1
            return true
        }
        guard isTaken else { return }
        queue.async { [self] in
            work()
            lock.withLock { inLine -= 1 }
        }
    }

    private func put(_ time: Date, _ kind: DebugLine.Kind, _ app: DebugApp?, _ hidden: DebugHidden?, _ fields: DebugFields) {
        var fields = fields
        // (A line that hides its words has room for none of this)
        if hidden == nil {
            if [.word, .secondLook, .check, .noCheck, .end].contains(kind) {
                if plainWords > 0 { fields.list.append(("plainWords", .number(plainWords))) }
                fields.list += others.sorted().map { ($0, .yes(true)) }
                (plainWords, others) = (0, [])
            }
            let lost = lock.withLock { () -> Int in
                defer { self.lost = 0 }
                return self.lost
            }
            if lost > 0 { fields.list.append(("linesLeftOut", .number(lost))) }
        }
        var problem: String?
        do {
            try file.append(DebugLine(time: time, kind: kind, app: app, hidden: hidden, fields: fields).json(clock))
        } catch {
            problem = error.localizedDescription
        }
        if problem != self.problem {
            self.problem = problem
            onProblem(problem)
        }
    }
}

extension DebugLog {
    /// What the line at the start says: what one has to know to make sense of all that follows.
    public static func about(version: String, model: String, modelState: String, permission: Bool, settings: AppSettings) -> DebugFields {
        [
            "version": .text(version), "macOS": .text(ProcessInfo.processInfo.operatingSystemVersionString),
            "model": .text(model), "modelState": .text(modelState), "accessibility": .yes(permission),
            "isEnabled": .yes(settings.isEnabled), "fixesTypos": .yes(settings.liveTypoAutoCorrect), "checksSentences": .yes(settings.floatingGrammarPill),
            "fixesSentences": .yes(settings.fixesGrammarAsYouType),
            "fixesInCodeEditors": .yes(settings.autoCorrectInCodeEditors), "leavesCommandsAlone": .yes(settings.smartTerminalCommandGuard),
            "pausedApps": .number(settings.ignoredApps.count), "ownWords": .number(settings.personalDictionary.count),
        ]
    }
}
