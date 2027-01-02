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
///   2. For Apple Intelligence and for the 270M model the instant typo fixer goes over the
///      text first. The larger measured model (`MeasuredModel`) and any other local model get the
///      text as it was typed.
///   3. A text with nothing to proofread (`GrammarGuard.hasSomethingToProofread`) is not sent:
///      neither when the text as typed has nothing, nor when what the typo fixer made of it has.
///   4. The model is asked: a model trained for WriteRight and Apple Intelligence without
///      examples, any other model with them. A reply that was cut off or is not a corrected version of the text is
///      thrown away (`usableText`).
///   5. What is about to be offered (the reply; where the typo fixer went first its text when
///      there is no reply; for the larger measured model with the apostrophes it left out) goes
///      through the check: the personal dictionary is put back and GrammarGuard goes through every change. Nothing is offered that did not pass it.
///
/// A model that says how sure it was of every word (`MeasuredModel.isReader`) has a shorter way: the
/// text goes out as it was typed, the reply is judged as it came, and nobody else has a say. A word
/// that was changed afterwards would be one the model said nothing about.
///
/// Steps 3 and 5 ask the macOS spell checker and can take a moment for a long selection: they run
/// off the caller's actor. Step 2 runs on the caller's actor (the typo fixer belongs to it).
public enum GrammarProofreader {
    /// Which model is asked, and so how.
    public enum Engine: Equatable, Sendable {
        case appleIntelligence
        /// A model that was trained for WriteRight and measured, whatever its file is called.
        case measuredModel(MeasuredModel)
        /// The 270M model that came with the app up to 1.3.6, in a version that was not measured.
        case bundledModel
        /// One of the readers, in a version that was not measured. It is asked in the
        /// way it was trained for (told what to do, it repeats the instructions), and the check lets it
        /// do no more than a model nothing is known about.
        case unmeasuredReader
        /// Any other local model file.
        case otherModel(GrammarGuard.Latitude)

        /// The engine for a local model file. `paths`: the file the server runs, and the one the
        /// settings name (the 270M model is recognised by either).
        public static func localModel(served: String, chosen: String) -> Engine {
            localModel(served: served, chosen: chosen, measured: MeasuredModel.recognise(atPath: served))
        }

        /// The same with what was found out when the server was started (`LlamaServerManager.measuredModel`).
        public static func localModel(served: String, chosen: String, measured: MeasuredModel?) -> Engine {
            if let measured { return .measuredModel(measured) }
            if MeasuredModel.named(in: served)?.isReader == true { return .unmeasuredReader }
            let isBundled = [served, chosen].contains { MeasuredModel.small.isNamed(in: $0) }
            return isBundled ? .bundledModel : .otherModel(GrammarGuard.Latitude.forModel(atPath: served))
        }

        /// The instant typo fixer goes over the text before the model sees it.
        public var typoFixerGoesFirst: Bool {
            switch self {
            case .appleIntelligence, .bundledModel, .measuredModel(.small): return true
            // The larger one repairs more by itself, and the typo fixer's rare mistakes stay out
            case .otherModel, .measuredModel, .unmeasuredReader: return false
            }
        }

        /// The model is shown the three examples of the prompt. One that was trained to repair a text
        /// is given the text and nothing else.
        public var asksWithExamples: Bool {
            if case .otherModel = self { return true }
            return false
        }

        /// The measured model whose word on how sure it was counts.
        var reader: MeasuredModel? {
            if case .measuredModel(let model) = self, model.isReader { return model }
            return nil
        }

        /// The model is sent the text and nothing around it: no instructions, no tags, no examples. The
        /// chat template in its file does the rest. It is also asked how sure it was of every word.
        public var asksPlainly: Bool { reader != nil || self == .unmeasuredReader }

        /// A word the typo fixer changed that may be two words without their space ("oftea") goes to
        /// the model as it was typed: the fixer only knows words, and makes "often" of it.
        var leavesRunTogetherWordsToTheModel: Bool { self == .measuredModel(.small) }

        /// The typo fixer does not go first, and is a second opinion on words of two and three letters
        /// ("wqs", "pwy"): there are too few letters to see how close two words are.
        var asksTheTypoFixerAboutShortWords: Bool { self == .measuredModel(.larger) }

        /// The larger one leaves many an apostrophe out as it was left out ("i cant find it", "lets go home").
        /// Where it did, the typo fixer's is put in, and the check judges it like any other change.
        var takesApostrophesFromTheTypoFixer: Bool { self == .measuredModel(.larger) }

        /// How much the check lets the model change.
        public var latitude: GrammarGuard.Latitude {
            switch self {
            case .appleIntelligence, .bundledModel, .unmeasuredReader: return .strict
            case .otherModel(let latitude): return latitude
            case .measuredModel(.larger): return .measuredLarger
            case .measuredModel(.small): return .measuredSmall
            case .measuredModel(.reader), .measuredModel(.largeReader), .measuredModel(.compactReader): return .byConfidence
            }
        }
    }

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
        /// False for a text that is not sent to a model at all.
        public var worthSending: @Sendable (_ text: String, _ personalDictionary: Set<String>) -> Bool
        /// The text that may be offered for `proposal`, or `original` when nothing may.
        /// `typoFixes`: what the instant typo fixer made of a word (`typoFixes(from:to:)`).
        public var offer: @Sendable (
            _ original: String, _ proposal: String, _ personalDictionary: Set<String>, _ latitude: GrammarGuard.Latitude,
            _ typoFixes: [String: String]
        ) -> String
        /// The first question for a model that says how sure it was: a text in which every word is misspelt goes to it as well.
        public var worthSendingByConfidence: @Sendable (_ text: String, _ personalDictionary: Set<String>) -> Bool = { text, personalDictionary in
            GrammarGuard.hasSomethingToRead(text, personalDictionary: personalDictionary)
        }
        /// The second one for a model that said how sure it was of every word of `proposal`. How sure it has to be is another
        /// matter for each `reader` (`MeasuredModel.thresholds`).
        public var reviewByConfidence: @Sendable (
            _ original: String, _ proposal: String, _ personalDictionary: Set<String>, _ confidence: ReplyConfidence, _ reader: MeasuredModel
        ) -> GrammarGuard.Review = { original, proposal, personalDictionary, confidence, reader in
            guard let thresholds = reader.thresholds else { return GrammarGuard.Review(text: original, changes: []) }
            return GrammarGuard.review(
                original: original, proposed: proposal, personalDictionary: personalDictionary, latitude: .byConfidence, dictionaryQuestions: nil,
                confidence: confidence, thresholds: thresholds
            )
        }
        /// In its place, for a test or a tool that answers with a text and nothing else.
        public var offerByConfidence: (@Sendable (
            _ original: String, _ proposal: String, _ personalDictionary: Set<String>, _ confidence: ReplyConfidence, _ reader: MeasuredModel
        ) -> String)?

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
    ///     on the caller's actor: for an engine that has it go first, and for the larger measured
    ///     model with a sentence of the text in which that one changed a word of two or three letters.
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
        if let reader = engine.reader {
            return try await suggestionByConfidence(for: original, reader: reader, personalDictionary: personalDictionary, gate: gate, ask: ask)
        }

        // "Its his bike" needs no model: see `withCertainApostrophes`. Nor does "jgio do I ...", see `withTheQuestionWord`.
        var read = original
        if case .measuredModel = engine { read = await withTheQuestionWord(original, personalDictionary) }
        var toSend = engine.typoFixerGoesFirst
            ? GrammarGuard.withCertainApostrophes(typoFixer(read).trimmingCharacters(in: .whitespacesAndNewlines))
            : read
        if engine.leavesRunTogetherWordsToTheModel, toSend != original {
            let fixed = toSend
            toSend = await offTheCallersActor { GrammarGuard.leavingRunTogetherWords(of: original, in: fixed) }
        }

        var fromModel: String?
        var answered = false
        var latencyMs = 1
        // Both the text as typed and the text that would go out must have something to
        // proofread: nothing is ever offered for a text that has not, whatever comes back.
        let sent = toSend
        let worthSending = await offTheCallersActor {
            gate.worthSending(original, personalDictionary) && (sent == original || gate.worthSending(sent, personalDictionary))
        }
        DebugCheck.current?.sends(worthSending)
        if worthSending, sent.count >= 4, let answer = try await ask(sent, engine.asksWithExamples) {
            DebugCheck.current?.answered(sent, answer)
            latencyMs = answer.latencyMs
            answered = answer.finishReason != "length"
            fromModel = usableText(of: answer, sent: sent)
        }

        // What is about to be offered. Without a usable reply, the typo fixer's own repairs are
        // still offered where it went first; any other model has nothing to offer then.
        var aboutToOffer: String
        if let fromModel {
            // The model may have taken an apostrophe out again that stands beyond doubt
            aboutToOffer = GrammarGuard.withCertainApostrophes(fromModel)
        } else if engine.typoFixerGoesFirst {
            aboutToOffer = sent
        } else if engine.takesApostrophesFromTheTypoFixer, answered {
            aboutToOffer = sent
        } else {
            return nil
        }
        if engine.takesApostrophesFromTheTypoFixer {
            // The typo fixer gets the few words that matter, one by one, and not the text
            var fixes: [String: String] = [:]
            for word in GrammarGuard.wordsWithoutTheirApostrophe(in: original) { fixes[word] = typoFixer(word) }
            let reply = aboutToOffer, apostrophes = fixes
            aboutToOffer = await offTheCallersActor { GrammarGuard.withApostrophesLeftOut(of: reply, fixes: apostrophes) }
        }
        if case .measuredModel = engine {
            let reply = aboutToOffer
            aboutToOffer = await offTheCallersActor { GrammarGuard.withSettledWords(in: reply, for: original) }
        }
        let proposal = aboutToOffer
        guard proposal != original else { return nil }

        let latitude = engine.latitude
        var fixes = typoFixes(from: original, to: sent)
        if engine.asksTheTypoFixerAboutShortWords {
            // The typo fixer works on the caller's actor, which also reads the keys: it gets the few
            // sentences that matter, one at a time, and not a whole long text.
            for sentence in sentencesWithAChangedShortWord(from: original, to: proposal) {
                fixes.merge(typoFixes(from: sentence, to: typoFixer(sentence)), uniquingKeysWith: { first, _ in first })
                await Task.yield()
            }
        }
        let secondOpinion = fixes
        let offered = await offTheCallersActor { gate.offer(original, proposal, personalDictionary, latitude, secondOpinion) }
        guard offered != original else { return nil }
        return GrammarCheckResult(original: original, corrected: offered, latencyMs: latencyMs)
    }

    /// "jgio do I ..." with its "how". None of the measured models knows that word: they take it for a name, or are not sure.
    private static func withTheQuestionWord(_ text: String, _ personalDictionary: Set<String>, isolation: isolated (any Actor)? = #isolation) async -> String {
        await offTheCallersActor { GrammarGuard.withTheQuestionWordThatWasMeant(in: text, personalDictionary: personalDictionary) }
    }

    /// The way of a model that says how sure it was of every word. `original` is trimmed. It is asked about each
    /// paragraph by itself (`TextPart`): after a line break it often takes its reply for finished, and the rest of the
    /// text would be missing. The check then reads all of it together. Where a reply cannot be used, or has no pieces, or they
    /// do not add up to it, that part stays as it was typed.
    private static func suggestionByConfidence(
        for original: String,
        reader: MeasuredModel,
        personalDictionary: Set<String>,
        gate: Gate,
        isolation: isolated (any Actor)? = #isolation,
        ask: (_ text: String, _ withExamples: Bool) async throws -> Answer?
    ) async throws -> GrammarCheckResult? {
        let worthSending = await offTheCallersActor { gate.worthSendingByConfidence(original, personalDictionary) }
        DebugCheck.current?.sends(worthSending)
        guard worthSending else { return nil }
        var replies: [(gap: String, reply: ReplyConfidence)] = []
        var hasAnswer = false, latencyMs = 0
        let read = await withTheQuestionWord(original, personalDictionary), parts = TextPart.parts(of: read)
        for part in parts {
            var reply: ReplyConfidence?
            let isAsked = await offTheCallersActor {
                part.isToRead && part.text.count >= 4 && (parts.count == 1 || gate.worthSendingByConfidence(part.text, personalDictionary))
            }
            if isAsked {
                try Task.checkCancellation()
                if let answer = try await ask(part.text, Engine.measuredModel(reader).asksWithExamples) {
                    latencyMs += answer.latencyMs
                    DebugCheck.current?.answered(part.text, answer)
                    // (A reply that changes nothing is none here. But where the question word was put in, it agrees with that)
                    hasAnswer = hasAnswer || read != original && answer.finishReason != "length"
                    if let proposal = usableText(of: answer, sent: part.text, keepingFences: true) {
                        reply = answer.pieces.flatMap { ReplyConfidence(pieces: $0, text: proposal) } ?? DebugCheck.drops(.noPieces)
                    }
                }
            }
            hasAnswer = hasAnswer || reply != nil
            guard let reply = reply ?? .certain(of: part.text) else { return nil }
            replies.append((part.gap, reply))
        }
        guard hasAnswer, let confidence = ReplyConfidence(parts: replies) else { return nil }
        let review = await offTheCallersActor {
            gate.offerByConfidence.map { GrammarGuard.Review(text: $0(original, confidence.text, personalDictionary, confidence, reader), changes: []) }
                ?? gate.reviewByConfidence(original, confidence.text, personalDictionary, confidence, reader)
        }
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

    /// The sentences of `original` with a word of two or three letters that the proposal does not have
    /// any more: four of them at most, and none that is very long.
    static func sentencesWithAChangedShortWord(from original: String, to proposal: String) -> [String] {
        func words(_ text: Substring) -> [Substring] {
            text.lowercased().split { !$0.isLetter && $0 != "'" && $0 != "\u{2019}" }.filter { (2...3).contains($0.count) }
        }
        let kept = Set(words(proposal[...]))
        var sentences: [Substring] = [], start = original.startIndex
        for place in original.indices where original[place].isWhitespace {
            guard original[place].isNewline || original[start..<place].last.map({ ".!?".contains($0) }) ?? false else { continue }
            sentences.append(original[start..<place])
            start = original.index(after: place)
        }
        sentences.append(original[start...])
        return sentences.lazy
            .filter { $0.count <= 400 && !Set(words($0)).subtracting(kept).isEmpty }
            .prefix(4).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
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
    public static func usableText(of answer: Answer, sent: String, keepingFences: Bool = false) -> String? {
        if answer.finishReason == "length" { return DebugCheck.drops(.cutOff) }
        return LocalGrammarLLM.sanitizeModelOutput(answer.content, original: sent, keepingFences: keepingFences)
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
        let debug = DebugCheck.current
        return await Task.detached(priority: .userInitiated) { DebugCheck.$current.withValue(debug) { work() } }.value
    }
}
