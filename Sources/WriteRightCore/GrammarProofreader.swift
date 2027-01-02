import Foundation

/// The two texts behind the sample buttons of the Playground. A sample has to end in the suggestion
/// written here: a test holds the check to it, and a live test the model.
public enum PlaygroundSamples {
    public static let grammar = "The keys is on the kitchen table, but she dont see them."
    public static let grammarCorrected = "The keys are on the kitchen table, but she doesn't see them."

    public static let typos = "i want an app omn my mac that will check my grammer and coreect my mistakes can oyu build it for me and install it on my mac to tetst it out?"
    public static let typosCorrected = "I want an app on my mac that will check my grammar and correct my mistakes can you build it for me and install it on my mac to test it out?"
}

/// The way from a text to the suggestion the app shows. The app's ways of asking the model go through this one function, and so do the
/// tests and the measurements: what is tested here is what runs in the app.
///
///   1. The text is trimmed. Fewer than four characters: nothing.
///   2. A text with nothing to proofread (`GrammarGuard.hasSomethingToRead`) is not sent.
///   3. The model is asked about each paragraph, as it was typed. A reply that was cut off or is not a corrected version of the text is
///      thrown away (`usableText`).
///   4. The check goes through every change, with how sure the model was of it (GrammarGuardConfidence.swift). Nothing is offered that did
///      not pass it.
///
/// Nobody else has a say: a word that was changed afterwards would be one the model said nothing about.
///
/// Steps 2 and 4 ask the macOS spell checker and can take a moment for a long selection: they run off the caller's actor.
public enum GrammarProofreader {
    /// What a model answered, as it came.
    public struct Answer: Equatable, Sendable {
        public let content: String
        /// The server's finish reason; "length" means the reply stopped at the token limit.
        public let finishReason: String?
        public let latencyMs: Int
        /// The pieces the model wrote the reply in, each with how likely it was; nil when it was not
        /// asked for them.
        public let pieces: [ReplyConfidence.Piece]?

        public init(content: String, finishReason: String?, latencyMs: Int, pieces: [ReplyConfidence.Piece]? = nil) {
            self.content = content
            self.finishReason = finishReason
            self.latencyMs = latencyMs
            self.pieces = pieces
        }

        /// For a text that is too long for the server. The same as a reply that was cut off: it stays as it was typed.
        static func withoutRoom(latencyMs: Int) -> Answer { Answer(content: "", finishReason: "length", latencyMs: latencyMs) }
    }

    /// The questions the pipeline asks the check. The app uses `Gate.grammarGuard`; a test
    /// can put its own in to see where and with what it is called.
    public struct Gate: Sendable {
        /// False for a text that is not sent to the model at all.
        public var worthSending: @Sendable (_ text: String, _ personalDictionary: Set<String>) -> Bool = { text, personalDictionary in
            GrammarGuard.hasSomethingToRead(text, personalDictionary: personalDictionary)
        }
        /// What may be offered for `proposal`. How sure the model has to be is another matter for each `model` (`MeasuredModel.thresholds`).
        public var review: @Sendable (
            _ original: String, _ proposal: String, _ personalDictionary: Set<String>, _ confidence: ReplyConfidence, _ model: MeasuredModel
        ) -> GrammarGuard.Review = { original, proposal, personalDictionary, confidence, model in
            GrammarGuard.review(
                original: original, proposed: proposal, personalDictionary: personalDictionary, confidence: confidence, thresholds: model.thresholds
            )
        }

        public init() {}

        public static let grammarGuard = Gate()
    }

    /// "jgio do I ..." with its "how". The model does not know that word: it takes it for a name, or is not sure.
    private static func withTheQuestionWord(_ text: String, _ personalDictionary: Set<String>, isolation: isolated (any Actor)? = #isolation) async -> String {
        await offTheCallersActor { GrammarGuard.withTheQuestionWordThatWasMeant(in: text, personalDictionary: personalDictionary) }
    }

    /// The suggestion for `text`, or nil when there is nothing to offer.
    ///
    /// The model is asked about each paragraph by itself (`TextPart`): after a line break it often takes its reply for finished, and the
    /// rest of the text would be missing. The check then reads all of it together. Where a reply cannot be used, or has no pieces, or they
    /// do not add up to it, that part stays as it was typed.
    /// - Parameter ask: sends the text to the model and returns its answer as it came; nil when the model
    ///   has none. Not called for a text that is not worth sending.
    public static func suggestion(
        for text: String,
        model: MeasuredModel,
        personalDictionary: Set<String>,
        gate: Gate = .grammarGuard,
        isolation: isolated (any Actor)? = #isolation,
        ask: (_ text: String) async throws -> Answer?
    ) async throws -> GrammarCheckResult? {
        let original = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard original.count >= 4 else { return nil }
        let worthSending = await offTheCallersActor { gate.worthSending(original, personalDictionary) }
        DebugCheck.current?.sends(worthSending)
        guard worthSending else { return nil }
        var replies: [(gap: String, reply: ReplyConfidence)] = []
        var hasAnswer = false, latencyMs = 0
        let read = await withTheQuestionWord(original, personalDictionary), parts = TextPart.parts(of: read)
        for part in parts {
            var reply: ReplyConfidence?
            let isAsked = await offTheCallersActor {
                part.isToRead && part.text.count >= 4 && (parts.count == 1 || gate.worthSending(part.text, personalDictionary))
            }
            if isAsked {
                try Task.checkCancellation()
                if let answer = try await ask(part.text) {
                    latencyMs += answer.latencyMs
                    DebugCheck.current?.answered(part.text, answer)
                    // (A reply that changes nothing is none here. But where the question word was put in, it agrees with that)
                    hasAnswer = hasAnswer || read != original && answer.finishReason != "length"
                    if let proposal = usableText(of: answer, sent: part.text) {
                        reply = answer.pieces.flatMap { ReplyConfidence(pieces: $0, text: proposal) } ?? DebugCheck.drops(.noPieces)
                    }
                }
            }
            hasAnswer = hasAnswer || reply != nil
            guard let reply = reply ?? .certain(of: part.text) else { return nil }
            replies.append((part.gap, reply))
        }
        guard hasAnswer, let confidence = ReplyConfidence(parts: replies) else { return nil }
        let review = await offTheCallersActor { gate.review(original, confidence.text, personalDictionary, confidence, model) }
        guard review.text != original else { return nil }
        return GrammarCheckResult(original: original, corrected: review.text, latencyMs: latencyMs, changes: review.changes)
    }

    /// What to tell somebody who asked for a check when there is nothing to offer. "No mistakes" is
    /// said only when every word could be read.
    public struct NothingToOffer: Equatable, Sendable {
        public let unknownWords: [String]

        public var isClean: Bool { unknownWords.isEmpty }

        public var message: String {
            isClean ? "No mistakes found." : "No correction found, but WriteRight does not know \(named)."
        }

        /// For the small message beside a text field.
        public var shortMessage: String { isClean ? "No mistakes found" : "WriteRight does not know \(named)" }

        private var named: String {
            let quoted = unknownWords.prefix(2).map { "“\($0.count > 24 ? $0.prefix(24) + "…" : $0)”" }
            switch unknownWords.count {
            case 0...2: return quoted.joined(separator: " and ")
            case 3: return quoted.joined(separator: ", ") + " and 1 more word"
            default: return quoted.joined(separator: ", ") + " and \(unknownWords.count - 2) more words"
            }
        }
    }

    public static func nothingToOffer(for text: String, personalDictionary: Set<String>) async -> NothingToOffer {
        await offTheCallersActor {
            NothingToOffer(unknownWords: GrammarGuard.unknownWords(in: text, personalDictionary: personalDictionary))
        }
    }

    /// The reply as a text that can go on to the check, or nil: a reply that stopped at the token
    /// limit is the user's text with the end missing, and a reply that is an answer, a refusal or
    /// the unchanged text is no correction (`LocalGrammarLLM.sanitizeModelOutput`).
    public static func usableText(of answer: Answer, sent: String) -> String? {
        if answer.finishReason == "length" { return DebugCheck.drops(.cutOff) }
        return LocalGrammarLLM.sanitizeModelOutput(answer.content, original: sent)
    }

    /// Runs `work` on a thread of its own pool and waits for it: the check asks the spell
    /// checker, which must not hold up the actor that draws the interface and reads the keys.
    private static func offTheCallersActor<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        let debug = DebugCheck.current
        return await Task.detached(priority: .userInitiated) { DebugCheck.$current.withValue(debug) { work() } }.value
    }
}
