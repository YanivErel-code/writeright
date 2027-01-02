import Foundation

/// Asks the app's own llama.cpp server how probable each candidate is as the next word.
///
/// The model is used as a plain language model: the prompt is the sentence so far, without
/// instructions (`WordAsking` says what stands in front of it), and exactly one token is evaluated. Nothing is generated for the
/// user, and nothing is kept: the sentence lives in the request and in the server's working memory
/// like any proofread sentence.
///
/// Called while a key press is being handled, on the thread that handles it, so every request
/// waits at most until the deadline it is given, is cancelled when that passes, and reports
/// failure as nil. The address and key are asked for at every question: when the app's server is
/// not running there is nobody to send to.
public final class LlamaNextWordScorer: NextWordScoring {
    public struct Endpoint: Equatable, Sendable {
        public let port: Int
        public let apiKey: String
        /// How the model on that server is asked.
        public let asking: WordAsking
        /// How often it had let go of its model and has loaded it again (`LlamaServerManager.stayAwake`).
        public let timesWoken: Int

        public init(port: Int, apiKey: String, asking: WordAsking = MeasuredModel.newest.wordAsking, timesWoken: Int = 0) {
            self.port = port
            self.apiKey = apiKey
            self.asking = asking
            self.timesWoken = timesWoken
        }
    }

    /// A question for the first key after a rest: the model reads the few marks that stand in front of every sentence it is asked about,
    /// and none of the text. Its next answer comes sooner then.
    static func warmUp(_ server: Endpoint) -> URLRequest? {
        request("/completion", body: [
            "prompt": server.asking.opening,
            "n_predict": 1,
            "cache_prompt": true,
            "temperature": 0.0,
            "response_fields": ["stop"]
        ], server: server)
    }

    let endpoint: () -> Endpoint?
    /// Not private, so that a test can read its settings.
    let session: URLSession

    /// Token ids of words already looked up, for the server they were looked up on. A new server
    /// start has a new key, and may have a newer version of the model, so the list starts again.
    private var tokensByWord: [String: [Int]] = [:]
    private var tokensBelongTo: Endpoint?
    private static let maximumRememberedWords = 4000

    /// - Parameters:
    ///   - endpoint: the app's own running server, or nil when there is none to ask.
    ///   - protocolClasses: for tests, to answer requests without a server.
    public init(endpoint: @escaping () -> Endpoint?, protocolClasses: [AnyClass]? = nil) {
        self.endpoint = endpoint
        let config = URLSessionConfiguration.ephemeral
        // Loopback only: never hand the user's text to a system proxy or PAC-selected proxy
        config.connectionProxyDictionary = [:]
        config.timeoutIntervalForRequest = 2.0
        config.timeoutIntervalForResource = 2.0
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        if let protocolClasses {
            config.protocolClasses = protocolClasses
        }
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        // The thread that waits for the answer is handling a key press
        queue.qualityOfService = .userInteractive
        self.session = URLSession(configuration: config, delegate: nil, delegateQueue: queue)
    }

    deinit {
        session.invalidateAndCancel()
    }

    public var isReady: Bool {
        endpoint() != nil
    }

    public var asking: WordAsking {
        endpoint()?.asking ?? MeasuredModel.newest.wordAsking
    }

    public var serverStart: String {
        endpoint().map { "\($0.apiKey) \($0.timesWoken)" } ?? ""
    }

    public func firstTokenScores(
        of candidates: [String],
        after textBefore: String,
        deadline: DispatchTime
    ) -> [NextWordScore]? {
        guard candidates.count >= 2, !textBefore.isEmpty, let server = endpoint() else { return nil }
        var tokens: [[Int]] = []
        for word in candidates {
            guard let ids = tokenIDs(of: word, server: server, deadline: deadline) else { return nil }
            tokens.append(ids)
        }
        var distinctFirst: [Int] = []
        for ids in tokens where !distinctFirst.contains(ids[0]) {
            distinctFirst.append(ids[0])
        }

        // A large bias on exactly these tokens removes every other one, so the answer lists how
        // probable each is relative to the others. The token that gets sampled is of no interest.
        let body: [String: Any] = [
            "prompt": server.asking.opening + textBefore,
            "n_predict": 1,
            "cache_prompt": true,
            "temperature": 1.0,
            "seed": 1,
            "samplers": ["top_k", "temperature"],
            "top_k": distinctFirst.count,
            "n_probs": distinctFirst.count,
            "post_sampling_probs": true,
            "logit_bias": distinctFirst.map { [$0, 100.0] as [Any] },
            "response_fields": ["completion_probabilities"]
        ]
        guard let reply = post("/completion", body: body, server: server, deadline: deadline),
              let listed = (reply["completion_probabilities"] as? [[String: Any]])?.first?["top_probs"] as? [[String: Any]]
        else { return nil }

        var probability: [Int: Double] = [:]
        for entry in listed {
            guard let id = (entry["id"] as? NSNumber)?.intValue,
                  let value = (entry["prob"] as? NSNumber)?.doubleValue,
                  distinctFirst.contains(id), value >= 0, value <= 1.0001
            else { return nil } // not the answer to this question: a server that works differently
            probability[id] = value
        }
        // The candidates together must be everything that was left to choose from.
        let total = probability.values.reduce(0, +)
        guard total > 0.98, total < 1.02 else { return nil }

        return zip(candidates, tokens).map { word, ids in
            let value = probability[ids[0]] ?? 0
            return NextWordScore(
                word: word,
                firstToken: ids[0],
                tokenCount: ids.count,
                firstTokenLogProbability: value > 0 ? log(value) : -.infinity
            )
        }
    }

    public func restOfWordLogProbability(
        of candidate: String,
        after textBefore: String,
        deadline: DispatchTime
    ) -> Double? {
        logProbability(of: candidate, fromToken: 1, after: textBefore, deadline: deadline)
    }

    public func wordLogProbability(of word: String, after textBefore: String, deadline: DispatchTime) -> Double? {
        logProbability(of: word, fromToken: 0, after: textBefore, deadline: deadline)
    }

    /// That the word goes on as it does from this one of its tokens on, when the ones before it stand there.
    private func logProbability(of word: String, fromToken first: Int, after textBefore: String, deadline: DispatchTime) -> Double? {
        guard !textBefore.isEmpty, let server = endpoint(),
              let ids = tokenIDs(of: word, server: server, deadline: deadline)
        else { return nil }

        var prompt: [Any] = [server.asking.opening + textBefore]
        prompt += ids.prefix(first).map { $0 as Any }
        var total = 0.0
        for index in ids.indices.dropFirst(first) {
            // With the next token forced and no sampling, the server reports that token's own
            // probability among all tokens, as the model computed it before the bias.
            let body: [String: Any] = [
                "prompt": prompt,
                "n_predict": 1,
                "cache_prompt": true,
                "temperature": 0.0,
                "n_probs": 1,
                "logit_bias": [[ids[index], 100.0] as [Any]],
                "response_fields": ["completion_probabilities"]
            ]
            guard let reply = post("/completion", body: body, server: server, deadline: deadline),
                  let step = (reply["completion_probabilities"] as? [[String: Any]])?.first,
                  (step["id"] as? NSNumber)?.intValue == ids[index],
                  let value = (step["logprob"] as? NSNumber)?.doubleValue,
                  !value.isNaN, value <= 0.0001
            else { return nil }
            total += min(0, value)
            prompt.append(ids[index])
        }
        return total
    }

    /// The model's tokens for the word as it stands after a space.
    func tokenIDs(of word: String, server: Endpoint, deadline: DispatchTime) -> [Int]? {
        if tokensBelongTo != server {
            tokensByWord.removeAll()
            tokensBelongTo = server
        }
        if let known = tokensByWord[word] { return known }
        guard let reply = post("/tokenize", body: ["content": " " + word], server: server, deadline: deadline),
              let raw = reply["tokens"] as? [NSNumber], !raw.isEmpty
        else { return nil }
        let ids = raw.map(\.intValue)
        if tokensByWord.count >= Self.maximumRememberedWords {
            tokensByWord.removeAll()
        }
        tokensByWord[word] = ids
        return ids
    }

    private final class Answer: @unchecked Sendable {
        var data: Data?
    }

    private static func request(_ path: String, body: [String: Any], server: Endpoint) -> URLRequest? {
        guard (1...65535).contains(server.port),
              let url = URL(string: "http://127.0.0.1:\(server.port)\(path)"),
              let payload = try? JSONSerialization.data(withJSONObject: body)
        else { return nil }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !server.apiKey.isEmpty {
            request.setValue("Bearer \(server.apiKey)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = payload
        return request
    }

    /// One request, answered before `deadline` or not at all.
    func post(_ path: String, body: [String: Any], server: Endpoint, deadline: DispatchTime) -> [String: Any]? {
        guard DispatchTime.now() < deadline, let request = Self.request(path, body: body, server: server) else { return nil }

        let answer = Answer()
        let done = DispatchSemaphore(value: 0)
        let task = session.dataTask(with: request) { data, response, _ in
            if let http = response as? HTTPURLResponse, http.statusCode == 200 {
                answer.data = data
            }
            done.signal()
        }
        task.resume()
        guard done.wait(timeout: deadline) == .success else {
            task.cancel()
            return nil
        }
        guard let data = answer.data else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}
