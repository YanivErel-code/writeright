import Foundation

/// The order in which the key handler decides about the word that was just finished.
///
/// A correction is typed into another app, and the decision may show the sentence to the local
/// model. Neither may happen before it is known that this text may be corrected at all, so the
/// steps run in one fixed order, and each later step runs only if the one before it allows:
///
/// 1. `heldBackHere`: a place where words are left alone on purpose (a code editor, a command
///    line). Nothing is changed; `wouldFix` only says whether there was something to report.
/// 2. `firstLook`: could there be anything to fix? Most words need nothing, and then no other
///    app is queried. This asks nobody.
/// 3. `gate`: proof that the text may be corrected (the terminal shows the line, or the word was
///    read back from an editable text field). A closed gate ends it.
/// 4. `decide`: the correction itself, on the text the gate handed over. Only here may the model
///    be asked.
///
/// The steps are closures so that the order can be tested without a keyboard or another app.
public enum LiveCorrectionSteps {
    public enum Gate<Text, Reason> {
        /// The text may be corrected; this is the text to decide on.
        case open(Text)
        /// It may not, for this reason.
        case closed(Reason)
    }

    public enum Outcome<Span, Reason> {
        case fix(Span)
        /// There was, or may have been, something to fix, and it was left alone for this reason.
        case heldBack(Reason)
        case nothingToFix
    }

    public static func run<Text, Span, Reason>(
        heldBackHere: Reason?,
        wouldFix: () -> Bool,
        firstLook: () -> Bool,
        gate: () -> Gate<Text, Reason>,
        decide: (Text) -> Span?
    ) -> Outcome<Span, Reason> {
        if let heldBackHere {
            return wouldFix() ? .heldBack(heldBackHere) : .nothingToFix
        }
        guard firstLook() else { return .nothingToFix }
        switch gate() {
        case .closed(let reason):
            return .heldBack(reason)
        case .open(let text):
            guard let span = decide(text) else { return .nothingToFix }
            return .fix(span)
        }
    }
}

extension LiveCorrectionSteps.Outcome: Equatable where Span: Equatable, Reason: Equatable {}

/// Says, for every question of the instant typo fixer, whether there is a model to ask right now.
///
/// The fixer puts its question to the server that proofreads sentences. It may do so only
/// - while grammar suggestions are switched on, or for a sentence that is on its way to that
///   server anyway (one the user asked to have proofread). With suggestions off, typing sends
///   nothing to the model, as before the fixer learned to ask;
/// - while the server is not busy proofreading: it handles one request at a time, and the key
///   press would only wait for nothing. A check that runs while the person types is no reason to
///   wait: the key gives it up first (`giveUpTypingCheck`), and the server is free at once;
/// - on the main thread, where the key handler and all proofreading run.
/// In every other case there is nobody to ask, and the fixer decides without the model.
@MainActor
public final class WordJudgeAccess {
    /// Sentences the grammar model is working on right now.
    public var proofreadsInFlight: Int { inFlight.count }
    /// Each with whether the next key gives it up.
    private var inFlight: [Int: Bool] = [:]
    private var lastNumber = 0
    /// Above zero while a sentence is cleaned up to be sent to the grammar model.
    public private(set) var cleaningForProofread = 0

    public init() {}

    /// Runs one proofread, counted as in flight until it has ended, however it ends.
    /// - Parameter isTypingCheck: nobody asked for it; it runs because a word was finished, and the
    ///   next key gives it up.
    public func whileProofreading<Value>(
        isTypingCheck: Bool = false,
        _ proofread: () async throws -> Value
    ) async rethrows -> Value {
        lastNumber += 1
        let number = lastNumber
        inFlight[number] = isTypingCheck
        defer { inFlight[number] = nil }
        return try await proofread()
    }

    /// The check of what is being typed was given up, and its request is cancelled. It is not counted
    /// from now on, and not only once it has noticed: that takes until the key has been handled, and
    /// the question about the word this key finishes comes before.
    public func giveUpTypingCheck() {
        inFlight = inFlight.filter { !$0.value }
    }

    /// Returns when the model has done what somebody asked for, a Fix Now for instance. A check that
    /// nobody asked for has to wait for that in any case. It does so before the typo fixer goes over
    /// its sentence: that one cannot ask a busy model about a word, and would leave the word as it is.
    public func untilFreeForATypingCheck() async throws {
        while inFlight.values.contains(false) {
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    /// Runs the cleaning of a sentence that is about to be proofread by the model.
    public func whileCleaningForProofread<Value>(_ clean: () throws -> Value) rethrows -> Value {
        cleaningForProofread += 1
        defer { cleaningForProofread -= 1 }
        return try clean()
    }

    /// The server to ask now, or nil.
    /// - Parameters:
    ///   - suggestionsOn: the user's switch for grammar suggestions.
    ///   - server: the app's own running server with the measured model
    ///     (`LlamaServerManager.wordJudgeEndpoint`).
    public func endpoint(
        suggestionsOn: Bool,
        server: (port: Int, apiKey: String)?
    ) -> LlamaNextWordScorer.Endpoint? {
        guard suggestionsOn || cleaningForProofread > 0, proofreadsInFlight == 0, let server else { return nil }
        return LlamaNextWordScorer.Endpoint(port: server.port, apiKey: server.apiKey)
    }

    /// For the scorer, which asks from whatever thread it is called on: off the main thread
    /// there is nobody to ask.
    public nonisolated static func onMainThread(
        _ read: @MainActor () -> LlamaNextWordScorer.Endpoint?
    ) -> LlamaNextWordScorer.Endpoint? {
        guard Thread.isMainThread else { return nil }
        return MainActor.assumeIsolated { read() }
    }
}
