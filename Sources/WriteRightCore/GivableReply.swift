import Foundation

/// Asks the local server about a sentence in a way that can be given up.
///
/// llama-server has one place to work in, and what it works on it finishes, unless it notices that
/// nobody waits any more. For a reply that is sent in one piece it looks for that once a second: a
/// request that was cancelled went on for up to a second (measured: the next question waited 720 to
/// 980 ms behind a long one). The reply that is sent word by word fails with the next word: then the
/// next question waited 15 to 25 ms. So the check that runs while somebody types asks for the reply
/// word by word, and puts it together again. The words are the same, and they take as long.
///
/// The question is `LocalGrammarLLM.question`, as for a reply in one piece.
public final class GivableReply: Sendable {
    /// As long as words keep coming a reply is waited for, but no longer than this. The longest text there is (1,500
    /// characters) took the 1.7B 16 seconds on the main processor with a fifth of the speed of an M4 Max; on the graphics
    /// processor of such a Mac it is about 4.
    public static let longestReply: TimeInterval = 30

    /// Not private, so that a test can read its settings.
    let session: URLSession

    /// - Parameters:
    ///   - timeoutSeconds: given up when nothing comes for this long.
    ///   - protocolClasses: for tests, to answer without a server.
    public init(timeoutSeconds: TimeInterval = 12.0, protocolClasses: [AnyClass]? = nil) {
        let config = URLSessionConfiguration.ephemeral
        // Loopback only: never hand the user's text to a system proxy or PAC-selected proxy
        config.connectionProxyDictionary = [:]
        config.timeoutIntervalForRequest = timeoutSeconds
        config.timeoutIntervalForResource = Self.longestReply
        config.urlCache = nil
        if let protocolClasses {
            config.protocolClasses = protocolClasses
        }
        self.session = URLSession(configuration: config)
    }

    deinit {
        session.invalidateAndCancel()
    }

    /// The model's answer as it came. Cancelling the task that waits here closes the connection.
    /// - Parameter plainly: see `LocalGrammarLLM.reply`.
    public func reply(
        to text: String,
        port: Int,
        apiKey: String?,
        includeFewShot: Bool,
        plainly: Bool
    ) async throws -> GrammarProofreader.Answer {
        let start = Date()
        var question = LocalGrammarLLM.question(text, includeFewShot: includeFewShot, plainly: plainly)
        var path = "/v1/chat/completions"
        if plainly {
            question = try await asPrompt(question, port: port, apiKey: apiKey)
            path = "/v1/completions"
        }
        question["stream"] = true

        let (bytes, response) = try await session.bytes(for: LocalGrammarLLM.request(path, question, port: port, apiKey: apiKey))
        // However this ends, nothing is left running: not when the task is cancelled, and not when
        // the reply is not what it should be.
        defer { bytes.task.cancel() }
        if (response as? HTTPURLResponse)?.statusCode == 400 {
            var body = Data()
            for try await byte in bytes { body.append(byte) }
            if LocalGrammarLLM.isTooLong(body) {
                return .withoutRoom(latencyMs: max(1, Int(Date().timeIntervalSince(start) * 1000)))
            }
        }
        try Self.checkStatus(of: response)

        var parts = Parts()
        // (`bytes.lines` ends a line at U+2028, U+2029 and U+0085 too, which stand in a text as they are)
        var line: [UInt8] = []
        for try await byte in bytes {
            guard byte == UInt8(ascii: "\n") else {
                line.append(byte)
                continue
            }
            try parts.take(String(decoding: line, as: UTF8.self))
            if parts.isComplete { break }
            line.removeAll(keepingCapacity: true)
        }
        if !parts.isComplete { try parts.take(String(decoding: line, as: UTF8.self)) }
        // Without its reason to stop the reply is the beginning of one.
        guard let finishReason = parts.finishReason else { throw LocalGrammarLLMError.invalidResponse }
        return GrammarProofreader.Answer(
            content: parts.content,
            finishReason: finishReason,
            latencyMs: max(1, Int(Date().timeIntervalSince(start) * 1000)),
            pieces: plainly ? ReplyConfidence.pieces(of: parts.tokens) : nil
        )
    }

    /// The same question as a prompt, which the server makes with the chat template in the model's file.
    ///
    /// A chat reply that is sent word by word lacks the last piece of a reply in one: the empty one that
    /// says how sure the model was that the text is over there (llama-server 1.2.0 sends the pieces of a
    /// chat only along with some text). `ReplyConfidence` needs it for whatever changed at the end. The
    /// answer to a prompt comes with every piece. Making the prompt takes a fifth of a millisecond, and
    /// the model has no part in it.
    private func asPrompt(_ question: [String: Any], port: Int, apiKey: String?) async throws -> [String: Any] {
        struct Made: Decodable { let prompt: String }
        let (data, response) = try await session.data(
            for: LocalGrammarLLM.request("/apply-template", question, port: port, apiKey: apiKey)
        )
        try Self.checkStatus(of: response)
        guard let made = try? JSONDecoder().decode(Made.self, from: data) else { throw LocalGrammarLLMError.invalidResponse }
        var question = question
        question["messages"] = nil
        question["prompt"] = made.prompt
        // Here this is the number of alternatives
        question["logprobs"] = question.removeValue(forKey: "top_logprobs")
        return question
    }

    private static func checkStatus(of response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { throw LocalGrammarLLMError.invalidResponse }
        guard (200...299).contains(http.statusCode) else { throw LocalGrammarLLMError.badHTTPStatus(http.statusCode) }
    }

    /// A reply that arrives in pieces, one line `data: {...}` for each.
    struct Parts {
        private struct Piece: Decodable {
            struct Choice: Decodable {
                struct Delta: Decodable { let content: String? }
                struct Logprobs: Decodable { let content: [ReplyConfidence.Token] }
                /// In a chat. The answer to a prompt has `text`.
                let delta: Delta?
                let text: String?
                let logprobs: Logprobs?
                let finish_reason: String?
            }
            let choices: [Choice]
        }

        private(set) var content = ""
        /// The model's tokens, when they were asked for. There can be any number of them in one piece.
        private(set) var tokens: [ReplyConfidence.Token] = []
        private(set) var finishReason: String?
        private(set) var isComplete = false

        mutating func take(_ line: String) throws {
            guard line.hasPrefix("data:") else {
                if line.hasPrefix("error:") { throw LocalGrammarLLMError.invalidResponse }
                return
            }
            let data = line.dropFirst(5).trimmingCharacters(in: .whitespacesAndNewlines)
            if data == "[DONE]" {
                isComplete = true
                return
            }
            // An error in the middle of a reply has no "choices" either
            guard let piece = try? JSONDecoder().decode(Piece.self, from: Data(data.utf8)) else {
                throw LocalGrammarLLMError.invalidResponse
            }
            guard let choice = piece.choices.first else { return }
            content += choice.delta?.content ?? choice.text ?? ""
            tokens += choice.logprobs?.content ?? []
            finishReason = choice.finish_reason ?? finishReason
        }
    }
}
