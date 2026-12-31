import Foundation

/// The two texts behind the sample buttons of the Playground. A sample has to end in the suggestion
/// written here: a test holds the check to it, and a live test the model.
public enum PlaygroundSamples {
    public static let grammar = "The keys is on the kitchen table, but she dont see them."
    public static let grammarCorrected = "The keys are on the kitchen table, but she doesn't see them."

    public static let typos = "i want an app omn my mac that will check my grammer and coreect my mistakes can oyu build it for me and install it on my mac to tetst it out?"
    public static let typosCorrected = "I want an app on my mac that will check my grammar and correct my mistakes can you build it for me and install it on my mac to test it out?"
}

/// The way from a text to the suggestion the app shows, for every engine. The app's three ways of
/// asking a model go through this one function, and so do the tests and the measurements: what is
/// tested here is what runs in the app.
///
///   1. The text is trimmed. Fewer than four characters: nothing.
///   2. For Apple Intelligence and for the bundled model the instant typo fixer goes over the
///      text first. Any other local model gets the text as it was typed.
///   3. A text with nothing to proofread (`GrammarGuard.hasSomethingToProofread`) is not sent:
///      neither when the text as typed has nothing, nor when what the typo fixer made of it has.
///   4. The model is asked: the bundled model and Apple Intelligence without examples, any other
///      model with them. A reply that was cut off or is not a corrected version of the text is
///      thrown away (`usableText`).
///   5. What is about to be offered (the reply; for the first two engines the typo fixer's text
///      when there is no reply) goes through the check: the personal dictionary is put back and
///      GrammarGuard goes through every change. Nothing is offered that did not pass it.
///
/// Steps 3 and 5 ask the macOS spell checker and can take a moment for a long selection: they run
/// off the caller's actor. Step 2 runs on the caller's actor (the typo fixer belongs to it).
public enum GrammarProofreader {
    /// Which model is asked, and so how.
    public enum Engine: Equatable, Sendable {
        case appleIntelligence
        /// The fine-tuned model that comes with the app.
        case bundledModel
        /// Any other local model file.
        case otherModel(GrammarGuard.Latitude)

        /// The file name of the bundled model starts with this.
        public static let bundledModelName = "writeright-gemma3-270m-gec"

        /// The engine for a local model file. `paths`: the file the server runs, and the one the
        /// settings name (the bundled model is recognised by either).
        public static func localModel(served: String, chosen: String) -> Engine {
            let isBundled = [served, chosen].contains { $0.lowercased().contains(bundledModelName) }
            return isBundled ? .bundledModel : .otherModel(GrammarGuard.Latitude.forModel(atPath: served))
        }

        /// The instant typo fixer goes over the text before the model sees it.
        public var typoFixerGoesFirst: Bool {
            switch self {
            case .appleIntelligence, .bundledModel: return true
            case .otherModel: return false
            }
        }

        /// The model is shown the three examples of the prompt.
        public var asksWithExamples: Bool { !typoFixerGoesFirst }

        /// How much the check lets the model change.
        public var latitude: GrammarGuard.Latitude {
            switch self {
            case .appleIntelligence, .bundledModel: return .strict
            case .otherModel(let latitude): return latitude
            }
        }
    }

    /// What a model answered, as it came.
    public struct Answer: Equatable, Sendable {
        public let content: String
        /// The server's finish reason; "length" means the reply stopped at the token limit.
        public let finishReason: String?
        public let latencyMs: Int

        public init(content: String, finishReason: String?, latencyMs: Int) {
            self.content = content
            self.finishReason = finishReason
            self.latencyMs = latencyMs
        }
    }

    /// The two questions the pipeline asks the check. The app uses `Gate.grammarGuard`; a test
    /// can put its own in to see where and with what it is called.
    public struct Gate: Sendable {
        /// False for a text that is not sent to a model at all.
        public var worthSending: @Sendable (_ text: String, _ personalDictionary: Set<String>) -> Bool
        /// The text that may be offered for `proposal`, or `original` when nothing may.
        /// `typoFixes`: what the instant typo fixer made of a word (`typoFixes(from:to:)`).
        public var offer: @Sendable (
            _ original: String, _ proposal: String, _ personalDictionary: Set<String>, _ latitude: GrammarGuard.Latitude,
            _ typoFixes: [String: String]
        ) -> String

        public init(
            worthSending: @escaping @Sendable (String, Set<String>) -> Bool,
            offer: @escaping @Sendable (String, String, Set<String>, GrammarGuard.Latitude, [String: String]) -> String
        ) {
            self.worthSending = worthSending
            self.offer = offer
        }

        public static let grammarGuard = Gate(
            worthSending: { text, personalDictionary in
                GrammarGuard.hasSomethingToProofread(text, personalDictionary: personalDictionary)
            },
            offer: { original, proposal, personalDictionary, latitude, typoFixes in
                LocalGrammarLLM.restoreProtectedWords(
                    original: original, corrected: proposal, protectedWords: personalDictionary, latitude: latitude,
                    typoFixes: typoFixes
                )
            }
        )
    }

    /// The suggestion for `text`, or nil when there is nothing to offer.
    ///
    /// - Parameters:
    ///   - typoFixer: what the instant typo fixer makes of the trimmed text (`typoFixed`). Called
    ///     on the caller's actor, and only for an engine that has it go first.
    ///   - ask: sends the text to the model and returns its answer as it came; nil when the model
    ///     has none. Not called for a text that is not worth sending.
    public static func suggestion(
        for text: String,
        engine: Engine,
        personalDictionary: Set<String>,
        gate: Gate = .grammarGuard,
        isolation: isolated (any Actor)? = #isolation,
        typoFixer: (String) -> String,
        ask: (_ text: String, _ withExamples: Bool) async throws -> Answer?
    ) async throws -> GrammarCheckResult? {
        let original = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard original.count >= 4 else { return nil }

        // "Its his bike" needs no model: see `withCertainApostrophes`.
        let toSend = engine.typoFixerGoesFirst
            ? GrammarGuard.withCertainApostrophes(typoFixer(original).trimmingCharacters(in: .whitespacesAndNewlines))
            : original

        var fromModel: String?
        var latencyMs = 1
        // Both the text as typed and the text that would go out must have something to
        // proofread: nothing is ever offered for a text that has not, whatever comes back.
        let worthSending = await offTheCallersActor {
            gate.worthSending(original, personalDictionary) && (toSend == original || gate.worthSending(toSend, personalDictionary))
        }
        if worthSending, toSend.count >= 4, let answer = try await ask(toSend, engine.asksWithExamples) {
            latencyMs = answer.latencyMs
            fromModel = usableText(of: answer, sent: toSend)
        }

        // What is about to be offered. Without a usable reply, the typo fixer's own repairs are
        // still offered where it went first; any other model has nothing to offer then.
        let proposal: String
        if let fromModel {
            // The model may have taken an apostrophe out again that stands beyond doubt
            proposal = GrammarGuard.withCertainApostrophes(fromModel)
        } else if engine.typoFixerGoesFirst {
            proposal = toSend
        } else {
            return nil
        }
        guard proposal != original else { return nil }

        let latitude = engine.latitude
        let fixes = typoFixes(from: original, to: toSend)
        let offered = await offTheCallersActor { gate.offer(original, proposal, personalDictionary, latitude, fixes) }
        guard offered != original else { return nil }
        return GrammarCheckResult(original: original, corrected: offered, latencyMs: latencyMs)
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

    /// The words the typo fixer replaced, in small letters: what was typed, and what it became.
    /// Empty when the two texts do not have the same number of words.
    static func typoFixes(from original: String, to fixed: String) -> [String: String] {
        guard original != fixed else { return [:] }
        let words = { (text: String) in
            text.split(whereSeparator: \.isWhitespace).map { $0.lowercased().trimmingCharacters(in: .punctuationCharacters) }
        }
        let typed = words(original), now = words(fixed)
        guard typed.count == now.count else { return [:] }
        return Dictionary(zip(typed, now).filter { $0 != $1 && !$0.isEmpty }, uniquingKeysWith: { first, _ in first })
    }

    /// The reply as a text that can go on to the check, or nil: a reply that stopped at the token
    /// limit is the user's text with the end missing, and a reply that is an answer, a refusal or
    /// the unchanged text is no correction (`LocalGrammarLLM.sanitizeModelOutput`).
    public static func usableText(of answer: Answer, sent: String) -> String? {
        if answer.finishReason == "length" { return nil }
        return LocalGrammarLLM.sanitizeModelOutput(answer.content, original: sent)
    }

    /// What the instant typo fixer makes of a whole text. (It is built for words as they are
    /// typed: it repairs a word when the space after it arrives, so a text without a closing
    /// mark is given one space for the last word, which is taken off again.)
    public static func typoFixed(
        _ text: String,
        by corrector: FastTypoCorrector,
        personalDictionary: Set<String>
    ) -> String {
        let hasClosingMark = text.last.map { ".,?!;:".contains($0) } ?? false
        let fixed = corrector.applyLiveCorrectionsToSentence(
            hasClosingMark ? text : text + " ",
            personalDictionary: personalDictionary
        )
        return hasClosingMark || !fixed.hasSuffix(" ") ? fixed : String(fixed.dropLast())
    }

    /// Runs `work` on a thread of its own pool and waits for it: the check asks the spell
    /// checker, which must not hold up the actor that draws the interface and reads the keys.
    private static func offTheCallersActor<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await Task.detached(priority: .userInitiated) { work() }.value
    }
}
