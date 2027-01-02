import Foundation

public struct GrammarCheckResult: Equatable, Sendable {
    public let original: String
    public let corrected: String
    public let latencyMs: Int
    /// Every change the model wanted and what was decided about it.
    /// Those that may go in by themselves are found here (`SentencePiece`).
    public let changes: [GrammarGuard.Change]

    public init(original: String, corrected: String, latencyMs: Int, changes: [GrammarGuard.Change] = []) {
        self.original = original
        self.corrected = corrected
        self.latencyMs = latencyMs
        self.changes = changes
    }
}

public enum LocalGrammarLLMError: Error, LocalizedError {
    case invalidURL
    case badHTTPStatus(Int)
    case invalidResponse

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid local server URL"
        case .badHTTPStatus(let code):
            return "Local LLM returned HTTP \(code)"
        case .invalidResponse:
            return "Could not decode response from local LLM"
        }
    }
}

public final class LocalGrammarLLM {
    private let session: URLSession

    public init(timeoutSeconds: TimeInterval = 12.0) {
        let config = URLSessionConfiguration.ephemeral
        // Loopback only: never hand the user's text to a system proxy or PAC-selected proxy
        config.connectionProxyDictionary = [:]
        config.timeoutIntervalForRequest = timeoutSeconds
        config.timeoutIntervalForResource = timeoutSeconds + 3.0
        self.session = URLSession(configuration: config)
    }

    /// Sends `text` to the local server as it is and returns the model's answer as it came, in one
    /// piece. The app asks the same question through `GivableReply`, which can be given up; this is
    /// for measuring, and what that one is held to.
    /// Whether the text is worth sending, and what may be offered for the answer, is decided by
    /// the caller (`GrammarProofreader.suggestion`).
    public func reply(
        to text: String,
        port: Int = AppSettings.defaultServerPort,
        apiKey: String? = nil
    ) async throws -> GrammarProofreader.Answer {
        let start = Date()
        let request = try Self.request("/v1/chat/completions", Self.question(text), port: port, apiKey: apiKey)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw LocalGrammarLLMError.invalidResponse
        }
        if http.statusCode == 400, Self.isTooLong(data) {
            return .withoutRoom(latencyMs: max(1, Int(Date().timeIntervalSince(start) * 1000)))
        }
        guard (200...299).contains(http.statusCode) else {
            throw LocalGrammarLLMError.badHTTPStatus(http.statusCode)
        }

        struct ChatCompletionResponse: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable {
                    let content: String?
                }
                let message: Message
                let finish_reason: String?
            }
            let choices: [Choice]
        }

        let decoded = try JSONDecoder().decode(ChatCompletionResponse.self, from: data)
        guard let choice = decoded.choices.first, let rawContent = choice.message.content else {
            throw LocalGrammarLLMError.invalidResponse
        }
        // (A reply that stopped at the token limit is the user's text with the end missing. It is
        // never offered: `GrammarProofreader.usableText` throws it away.)
        let latencyMs = max(1, Int(Date().timeIntervalSince(start) * 1000))
        return GrammarProofreader.Answer(
            content: rawContent, finishReason: choice.finish_reason, latencyMs: latencyMs,
            pieces: ReplyConfidence.pieces(ofResponse: data)
        )
    }

    /// A request to the local server.
    static func request(_ path: String, _ body: [String: Any], port: Int, apiKey: String?) throws -> URLRequest {
        guard let url = URL(string: "http://127.0.0.1:\(port)\(path)") else { throw LocalGrammarLLMError.invalidURL }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let apiKey, !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    /// The question about a text, for every way of asking. The model gets what it was trained and
    /// measured with, and that is written down here and nowhere else: the text and nothing around it, no instructions, no tags, no
    /// examples. The chat template in its file does the rest. The probability of every piece is asked for as well (one alternative
    /// each: the server sends twenty when no number is given).
    static func question(_ text: String) -> [String: Any] {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return [
            "model": "local-gemma",
            "temperature": 0.0,
            "max_tokens": tokenLimit(for: text),
            "stream": false,
            "messages": [["role": "user", "content": text]],
            "logprobs": true,
            "top_logprobs": 1
        ]
    }

    /// Whether the server refused a text because it has more tokens than there is room for (`LlamaServerManager.contextSize`).
    /// That is no failure: nothing is the matter with the server, or with the other paragraphs of the text.
    static func isTooLong(_ body: Data) -> Bool {
        struct Refusal: Decodable {
            struct Problem: Decodable { let type: String? }
            let error: Problem
        }
        return (try? JSONDecoder().decode(Refusal.self, from: body))?.error.type == "exceed_context_size_error"
    }

    /// The most tokens a reply to `text` may have: room for the text twice over.
    public static func tokenLimit(for text: String) -> Int {
        max(64, min(512, text.count * 2))
    }

    /// The reply as a corrected version of `original`, or nil. The three backticks around a block of code stay where the user typed
    /// some: the reply has to stay as the model wrote it, letter by letter.
    public static func sanitizeModelOutput(_ raw: String, original: String) -> String? {
        var cleaned = raw

        // Strip reasoning tags if any model emits them
        var tagPatterns = [
            "<\\|thought\\|>[\\s\\S]*?<\\|/thought\\|>",
            "<think>[\\s\\S]*?</think>"
        ]
        if !original.contains("```") {
            tagPatterns += ["```[a-zA-Z]*\\n?", "```"]
        }
        for pattern in tagPatterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: []) {
                let range = NSRange(location: 0, length: (cleaned as NSString).length)
                cleaned = regex.stringByReplacingMatches(in: cleaned, options: [], range: range, withTemplate: "")
            }
        }

        cleaned = cleaned
            .replacingOccurrences(of: "<text_to_proofread>", with: "")
            .replacingOccurrences(of: "</text_to_proofread>", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // Strip accidental surrounding double quotes if original didn't have them
        if cleaned.hasPrefix("\"") && cleaned.hasSuffix("\"") && cleaned.count >= 2
            && !(original.hasPrefix("\"") && original.hasSuffix("\""))
        {
            cleaned = String(cleaned.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        guard !cleaned.isEmpty else { return DebugCheck.drops(.empty) }
        let trimmedOrig = original.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleaned != trimmedOrig else { return DebugCheck.drops(.sameText) }

        // Hallucination / answer length guard
        let ratio = Double(cleaned.count) / Double(max(1, trimmedOrig.count))
        if ratio < 0.45 || ratio > 1.8 {
            return DebugCheck.drops(.length)
        }

        // A correction is the same text, repaired. Reject a reply that adds line breaks or invisible
        // characters (it would be typed into the user's document or shell), and one that shares too
        // few words with the original: that is an answer, a refusal or invented text, whatever its length.
        if introducesControlCharacters(cleaned, comparedTo: trimmedOrig) {
            return DebugCheck.drops(.lineBreak)
        }
        if !isPlausibleRewrite(of: trimmedOrig, as: cleaned) {
            return DebugCheck.drops(.otherWords)
        }

        // Conversational filler / question-answering guard
        // (Compare first alphabetic word for yes/no/sure so adding a comma like "yes I ..." -> "Yes, I ..." is NEVER rejected!)
        let lowerCleaned = cleaned.lowercased()
        let lowerOrig = trimmedOrig.lowercased()
        let firstOrigWord = lowerOrig.split(whereSeparator: { !$0.isLetter }).first.map(String.init) ?? ""

        let wordGuardedPrefixes: [(prefix: String, word: String)] = [
            ("sure,", "sure"),
            ("sure!", "sure"),
            ("yes,", "yes"),
            ("no,", "no")
        ]
        for entry in wordGuardedPrefixes {
            if lowerCleaned.hasPrefix(entry.prefix) && firstOrigWord != entry.word {
                return DebugCheck.drops(.answer)
            }
        }

        let fillerPrefixes = [
            "here is", "here's", "certainly", "of course",
            "i can help", "i would be happy", "corrected:"
        ]
        for prefix in fillerPrefixes {
            if lowerCleaned.hasPrefix(prefix) && !lowerOrig.hasPrefix(prefix) {
                return DebugCheck.drops(.answer)
            }
        }

        return cleaned
    }

    /// True when `candidate` contains a line break, control character or invisible formatting
    /// character (zero-width, bidi override...) that `original` does not.
    public static func introducesControlCharacters(_ candidate: String, comparedTo original: String) -> Bool {
        func isControlOrFormat(_ scalar: Unicode.Scalar) -> Bool {
            switch scalar.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator: return true
            default: return false
            }
        }
        let alreadyThere = Set(original.unicodeScalars.filter(isControlOrFormat))
        return candidate.unicodeScalars.contains { isControlOrFormat($0) && !alreadyThere.contains($0) }
    }

    /// True when `candidate` reads as a corrected version of `original`: most of the original words
    /// are still there (allowing for the misspellings that were fixed) and, for longer text, the
    /// ending survived. Short inputs are left to the length and prefix guards.
    public static func isPlausibleRewrite(of original: String, as candidate: String) -> Bool {
        func words(_ text: String) -> [String] {
            text.lowercased()
                .split(whereSeparator: { !($0.isLetter || $0.isNumber || $0 == "'") })
                .map(String.init)
        }
        func similar(_ a: String, _ b: String) -> Bool {
            if a == b { return true }
            let longer = max(a.count, b.count)
            guard longer >= 3, abs(a.count - b.count) <= 2 else { return false }
            return FastTypoCorrector.damerauLevenshteinDistance(a, b) <= (longer >= 6 ? 2 : 1)
        }

        let originalWords = words(original)
        guard originalWords.count >= 4 else { return true }
        var remaining = words(candidate)
        guard !remaining.isEmpty else { return false }
        let candidateTail = Array(remaining.suffix(5))

        var kept = 0
        for word in originalWords {
            if let index = remaining.firstIndex(of: word) ?? remaining.firstIndex(where: { similar(word, $0) }) {
                kept += 1
                remaining.remove(at: index)
            }
        }
        if Double(kept) / Double(originalWords.count) < 0.4 {
            return false
        }
        if originalWords.count >= 8 {
            let endSurvived = originalWords.suffix(3).contains { word in
                candidateTail.contains { similar(word, $0) }
            }
            if !endSurvived { return false }
        }
        return true
    }
}
