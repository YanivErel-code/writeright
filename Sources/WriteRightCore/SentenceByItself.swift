import Foundation
import Synchronization

/// Puts the sure part of a suggestion for a sentence in without being asked.
///
/// The check of the sentence (`GrammarProofreader`) finds "the old lamp doe snot work", and offers "does not" with an underline and a badge.
/// Somebody who types fast and sends with Return never sees them. What the model is certain of (`SureFixes`) therefore goes in by itself,
/// as the instant fixes do, and everything else stays an offer.
///
/// The text is asked about when a word is finished, and not when the person pauses, so that the answer is there while there is little to
/// take back. It goes in at once if no letter of the next word has been typed since, and else when that word is finished. What is being typed
/// is never touched. At Return the whole line is asked about, and waited for, but not for long.
///
/// Where keys may be sent at all, and how, is decided where it is decided for the instant fixes (`EventTapController`).
public final class SentenceByItself {
    /// Whether it is switched on for somebody who has never touched the switch in Settings ("Fix grammar as I type").
    public static let isOnAtFirst = true

    /// How long Return waits for an answer, the fix of its last word included.
    public static let longestHoldAtReturn: TimeInterval = 0.150
    /// With less time than this left no answer is to be had.
    static let shortestQuestion: TimeInterval = 0.030
    /// At most this many characters are taken back.
    static let furthestBack = 40

    /// When a fix would go in.
    public enum Moment: Sendable {
        case betweenWords
        /// The text is about to be sent, and Delete takes nothing back any more.
        case beforeReturn
    }

    /// What goes in, and what to remember of it.
    public struct Fix: Equatable, Sendable {
        public let keys: LiveFix
        /// The same, a piece at a time from the front to the back, each made in what the one before it left (`RejectionMemory`).
        public let steps: [LiveFix]
        /// What stands in front of them.
        let front: String
    }

    /// Why a piece of an answer did not go in, for the debug log.
    enum Left: String {
        /// Behind it, how sure the model has to be (`SureFixes.needs`).
        case unsure = "to go in by itself, which needs more than an offer, the model has to be sure to"
        case onlyOffered = "this kind of change is only offered"
        case mayBeAName = "it may take a name for another word"
        case putBack = "put back here before"
        case tooFarBack = "too far back to change it, too many keys for a terminal, or a mention in between"
        case notTyped = "not all of it was typed here just now"
        case textChanged = "the text is not the one the model read any more"
    }

    private struct Answer {
        let text: String
        let pieces: [SentencePiece]
    }

    private var latest: Answer?
    private var question: Task<Void, Never>?
    /// The line that Return changed last, as it was typed: after its first word, after its second one, and so on, the whole line last.
    /// Somebody who types it once more wants it so.
    private var lineChangedByReturn: [Int] = []
    private var failuresInARow = 0
    private var pausedUntil: DispatchTime?
    /// Told once for each line why a piece of an answer did not go in.
    public var onLeft: (_ typed: String, _ meant: String, _ why: String) -> Void = { _, _, _ in }
    private var told: Set<String> = []

    public init() {}

    private func leaves(_ pieces: [SentencePiece], _ why: Left, _ needed: Double? = nil) {
        for piece in pieces where told.insert(piece.name + why.rawValue).inserted {
            onLeft(piece.typed, piece.meant, why.rawValue + (needed.map { " " + String(format: "%.4g", $0) } ?? ""))
        }
    }

    /// The limits do not let it in.
    private func leaves(_ piece: SentencePiece, _ limits: SureFixes, at moment: Moment) {
        switch limits.needs(piece, at: moment) {
        case nil: leaves([piece], .onlyOffered)
        case let needed? where piece.changes.contains { $0.changeClass != .capital && $0.confidence ?? 0 < needed }: leaves([piece], .unsure, needed)
        default: leaves([piece], .mayBeAName)
        }
    }

    // MARK: Asking ahead

    /// A word was finished: asks about the sentence, in place of whatever is being asked about. The letters that follow do not stop it.
    ///
    /// The field is read for it on the thread that handles the keys. In an app that was slow to hand its text over the last time, nothing is
    /// read and asked here: that waits for a pause, as the check of the sentence does (`SentenceCheck.longestLookAhead`).
    /// - Parameters:
    ///   - check: knows how long the field took to read, and is told how long it takes now.
    ///   - read: the sentence, when the text field has taken the key in; nil as long as it has not.
    ///   - answered: the answer is there, and has been remembered.
    @MainActor
    public func wordEnded(
        beside check: SentenceCheck,
        read: @escaping @MainActor () -> String?,
        ask: @escaping @MainActor (String) async throws -> GrammarCheckResult?,
        answered: @escaping @MainActor () -> Void
    ) {
        giveUp()
        guard !check.readingIsSlow else { return }
        question = Task { @MainActor [weak self] in
            var text = check.lookAtAWord(read)
            if text == nil, !check.readingIsSlow {
                try? await Task.sleep(for: .milliseconds(25), tolerance: .milliseconds(5))
                guard !Task.isCancelled else { return }
                text = check.lookAtAWord(read)
            }
            guard let text, Self.isASentence(text) else { return }
            do {
                let result = try await ask(text)
                guard !Task.isCancelled else { return }
                self?.remember(result, about: text)
                answered()
            } catch {} // given up, or no model
        }
    }

    /// The next word is finished, or the text was left: the question stands in the way of others now.
    public func giveUp() {
        question?.cancel()
        question = nil
    }

    /// Nothing of the text is kept.
    public func forget() {
        giveUp()
        latest = nil
    }

    /// The newest answer, which may be that there is nothing to change.
    public func remember(_ result: GrammarCheckResult?, about text: String) {
        latest = Answer(text: text, pieces: result.flatMap { $0.original == text ? SentencePiece.pieces(of: $0) : nil } ?? [])
    }

    /// Whether anything of the last answer is sure enough to go in between two words, wherever it stands. Nobody is asked.
    public func hasAFix(_ limits: SureFixes) -> Bool {
        latest?.pieces.contains { limits.allow($0, at: .betweenWords) } ?? false
    }

    /// The answer is there: says of what the model is not certain.
    public func tellsWhatStays(_ limits: SureFixes) {
        for piece in latest?.pieces ?? [] where piece.wordsBehind > 0 && !limits.allow(piece, at: .betweenWords) { leaves(piece, limits, at: .betweenWords) }
    }

    // MARK: Asking at Return

    /// The answer about the whole line, if it can be had before `deadline`. Waits for it on this thread: the keys wait as well.
    /// - Parameters:
    ///   - debug: notes the question, when there is one.
    ///   - ask: runs on another thread.
    public func askBeforeReturn(
        about text: String, before deadline: DispatchTime, debug: () -> DebugCheck? = { nil },
        ask: @escaping @Sendable (String) async throws -> GrammarCheckResult?
    ) {
        guard latest?.text != text, Self.isASentence(text), Self.endsWithAPlainWord(text), DispatchTime.now() + Self.shortestQuestion < deadline else { return }
        if let pausedUntil, DispatchTime.now() < pausedUntil { return }
        let note = debug()
        defer { note?.returnGoesOn() }
        switch Self.answer(before: deadline, {
            guard let note else { return try await ask(text) }
            return try await note.around(text) { try await ask(text) }
        }) {
        case .some(let result):
            failuresInARow = 0
            pausedUntil = nil
            remember(result, about: text)
        case .none:
            failuresInARow += 1
            pausedUntil = .now() + ModelWordJudge.pause(afterFailuresInARow: failuresInARow, first: ModelWordJudge.defaultPauseAfterFailure)
        }
    }

    /// Nil when there was none in time.
    private static func answer(
        before deadline: DispatchTime, _ ask: @escaping @Sendable () async throws -> GrammarCheckResult?
    ) -> GrammarCheckResult?? {
        final class Box: Sendable { let result = Mutex<GrammarCheckResult??>(nil) }
        let box = Box(), isThere = DispatchSemaphore(value: 0)
        let task = Task.detached(priority: .userInitiated) {
            if let result = try? await ask() { box.result.withLock { $0 = .some(result) } } else if !Task.isCancelled { box.result.withLock { $0 = .some(nil) } }
            isThere.signal()
        }
        guard isThere.wait(timeout: deadline) == .success else {
            task.cancel()
            return nil
        }
        return box.result.withLock { $0 }
    }

    // MARK: Deciding

    /// What of the last answer may go in now, or nil.
    /// - Parameters:
    ///   - text: what stands in front of the caret.
    ///   - buffer: what was typed. Nothing else is changed.
    ///   - limits: those of the model that gave the answer.
    ///   - pace: how fast the program takes keys.
    ///   - cameBack: whether a word is to stay as it was typed behind this text, because the person put it back or typed it again, whichever
    ///     fix had changed it (`WordLearner.cameBack`).
    public func fix(
        in text: String, buffer: KeystrokeBuffer, limits: SureFixes, at moment: Moment, pace: KeyPace,
        cameBack: (_ word: String, _ front: String) -> Bool = { _, _ in false }
    ) -> Fix? {
        let line = Self.lastLine(of: text)
        guard let latest, Self.isASentence(line), !isTypedOnceMore(line, at: moment),
              moment == .betweenWords || Self.mayChange(line, inTerminal: buffer.isTerminalApp),
              let place = text.range(of: latest.text, options: [.backwards, .literal]),
              text[..<place.lowerBound].last.map(\.isWhitespace) ?? true
        else {
            if let latest, text.range(of: latest.text, options: [.backwards, .literal]) == nil { leaves(latest.pieces.filter { limits.allow($0, at: moment) }, .textChanged) }
            return nil
        }
        let behind = text[place.upperBound...]
        guard !behind.contains(where: \.isNewline), behind.first.map({ $0.isWhitespace || ".,!?;:".contains($0) }) ?? true else { return nil }

        let checked = Array(latest.text), inFront = String(text[..<place.lowerBound])
        var pieces = latest.pieces.filter { piece in
            guard limits.allow(piece, at: moment) else {
                // (With nothing behind it yet it is asked about again)
                if piece.wordsBehind > 0 || moment == .beforeReturn { leaves(piece, limits, at: moment) }
                return false
            }
            let front = inFront + String(checked[..<piece.place.lowerBound])
            guard !Self.words(of: piece.typed, behind: front).contains(where: { cameBack($0.word, $0.front) }) else {
                leaves([piece], .putBack)
                return false
            }
            return true
        }
        while let first = pieces.first, let last = pieces.last {
            let whole = Array(SentencePiece.text(latest.text, with: pieces)), rest = checked.count - last.place.upperBound
            let fix = LiveFix(
                word: String(checked[first.place.lowerBound..<last.place.upperBound]),
                meant: String(whole[first.place.lowerBound..<(whole.count - rest)]),
                behind: String(checked[last.place.upperBound...]) + behind
            )
            if Self.isShortEnough(fix, at: pace, moment), Self.wasTyped(fix, in: buffer) {
                return Fix(
                    keys: fix,
                    steps: pieces.map { LiveFix(word: $0.typed, meant: $0.meant, behind: String(checked[$0.place.upperBound...]) + behind) },
                    front: inFront + String(checked[..<first.place.lowerBound])
                )
            }
            // What stands further back stays an offer
            leaves([pieces.removeFirst()], Self.isShortEnough(fix, at: pace, moment) ? .notTyped : .tooFarBack)
        }
        return nil
    }

    /// The line that Return changed last is being typed once more, and nothing else so far.
    private func isTypedOnceMore(_ line: String, at moment: Moment) -> Bool {
        let now = Self.fingerprint(Self.wordsOfALine(line)[...])
        return moment == .beforeReturn ? lineChangedByReturn.last == now : lineChangedByReturn.contains(now)
    }

    /// In front of Return. Its last word has to be a plain one, as for the instant fixer: "fast:wq" was not typed into a text. And a line that
    /// begins like a command, or holds a flag, a path or a sign of the shell, stays in a terminal however much of a sentence there is in it:
    /// "git commit -m so the key it here".
    private static func mayChange(_ line: String, inTerminal: Bool) -> Bool {
        guard endsWithAPlainWord(line) else { return false }
        guard inTerminal else { return true }
        let first = line.split(whereSeparator: \.isWhitespace).first?.lowercased() ?? ""
        return !KeystrokeBuffer.containsShellSyntax(line)
            && (KeystrokeBuffer.everydayCommandWords.contains(first) || !KeystrokeBuffer.shellCommandTokens.contains(first))
    }

    /// Whether it takes few enough keys, and little enough time where a terminal wants them one by one.
    public static func isShortEnough(_ fix: LiveFix, at pace: KeyPace, _ moment: Moment) -> Bool {
        fix.back <= furthestBack && fix.isTypedSoonEnough(at: pace, beforeReturn: moment == .beforeReturn)
    }

    /// All of it came from the keys, from the start of a word on.
    private static func wasTyped(_ fix: LiveFix, in buffer: KeystrokeBuffer) -> Bool {
        let typed = straightened(buffer.text), original = straightened(fix.original)
        guard typed.hasSuffix(original) else { return false }
        return typed.dropLast(original.count).last.map(\.isWhitespace) ?? !buffer.mayContinueAWord
    }

    /// Words that hold a sentence together, and not a search, a name or a command: as in front of Return for the instant fixer
    /// (`WordBeforeReturn.mayBeFixed`). Whatever its last word is, a list that is open below it is not touched.
    static func isASentence(_ text: String) -> Bool {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        if words.first == "from", words.contains("import") { return false }
        if let last = words.last, last.count > 1, "@#:/".contains(last.prefix(1)) { return false }
        return words.lazy.filter(WordBeforeReturn.isOrdinary).prefix(fewestWords).count == fewestWords && KeystrokeBuffer.proseWordCount(in: words) > 0
    }

    static let fewestWords = 3

    /// Letters alone or a number, with or without the marks that close it.
    static func endsWithAPlainWord(_ text: String) -> Bool {
        guard let last = text.split(whereSeparator: \.isWhitespace).last else { return false }
        let word = last.trimmingCharacters(in: CharacterSet(charactersIn: "\"'\u{201C}\u{201D}\u{2018}\u{2019}()[].,!?;:"))
        return !word.isEmpty && (word.allSatisfy(\.isNumber) || word.allSatisfy { $0.isLetter || "'\u{2019}-".contains($0) })
    }

    // MARK: Remembering

    /// It is in the text now.
    public func noteMade() { latest = nil }

    /// Something was changed right in front of Return. `line`: as it was typed.
    public func noteChangedByReturn(_ line: String) {
        let words = Self.wordsOfALine(line)
        lineChangedByReturn = words.indices.map { Self.fingerprint(words[...$0]) }
    }

    /// Return goes on.
    public func lineEnded() {
        told.removeAll()
        forget()
    }

    private static func wordsOfALine(_ text: String) -> [String] { lastLine(of: straightened(text)).lowercased().split(whereSeparator: \.isWhitespace).map(String.init) }

    private static func fingerprint(_ words: ArraySlice<String>) -> Int { Array(words).hashValue }

    // MARK: Text

    /// The line the caret is in, up to there.
    static func lastLine(of text: String) -> String {
        String(text[(text.lastIndex(where: \.isNewline).map { text.index(after: $0) } ?? text.startIndex)...])
    }

    /// The sentence at the end of `text`, as the check of the sentence would take it out of a field. Nil where its beginning is not there,
    /// and where `text` does not end with the word that was typed last: the field has not taken that in yet, or shows something else.
    /// - Parameter isWhole: `text` begins where the field does.
    public static func sentence(atTheEndOf text: String, typed: String, isWhole: Bool) -> String? {
        guard let word = typed.split(whereSeparator: \.isWhitespace).last, straightened(text).trimmingCharacters(in: .whitespaces).hasSuffix(straightened(String(word))),
              let found = WordDiff.extractActiveSentence(from: text, caretUTF16Location: nil), isWhole || found.range.location > 0,
              text.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix(found.sentence)
        else { return nil }
        return found.sentence
    }

    /// The words of `text`, without the marks around them, each with what stands in front of it.
    static func words(of text: String, behind front: String) -> [(word: String, front: String)] {
        text.split(whereSeparator: \.isWhitespace).compactMap { piece in
            let word = piece.drop { !isOfAWord($0) }, end = word.lastIndex(where: isOfAWord)
            return end.map { (String(word[...$0]), front + String(text[..<word.startIndex])) }
        }
    }

    static func lastWord(of text: String) -> (word: String, front: String)? {
        let start = text.lastIndex(where: \.isWhitespace).map { text.index(after: $0) } ?? text.startIndex
        return words(of: String(text[start...]), behind: String(text[..<start])).last
    }

    private static func isOfAWord(_ character: Character) -> Bool { character.isLetter || character.isNumber }

    /// A space that does not break is a space, as web pages put one at the end of a line.
    /// `text`, which begins where the field does, is what was typed, with or without the last key.
    public static func isAllTyped(_ text: String, typed: String, key: String) -> Bool { [plain(text), plain(text + key)].contains(plain(typed)) }

    public static func plain(_ text: String) -> String { text.replacingOccurrences(of: "\u{00A0}", with: " ") }

    private static func straightened(_ text: String) -> String { GrammarGuard.straightened(plain(text)) }
}

extension SentencePiece {
    /// By which it is known that it was told of already: the words, and the one in front of them.
    var name: String { "\(wordInFront) \(typed)>\(meant)".lowercased() }
}

extension LiveFix {
    /// Two fixes of one text, the second made in what the first left, as one.
    public static func both(_ first: LiveFix, _ second: LiveFix, in text: String) -> LiveFix {
        let between = String(text.dropLast(first.original.count)) + first.replacement
        let length = max(first.replacement.count, second.original.count)
        let original = String(text.suffix(length - first.replacement.count + first.original.count))
        return LiveFix(word: original, meant: String(between.suffix(length).dropLast(second.original.count)) + second.replacement)
    }
}
