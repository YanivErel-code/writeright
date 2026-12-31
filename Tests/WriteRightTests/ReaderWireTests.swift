import CryptoKit
import Foundation
import XCTest
@testable import WriteRightCore

// What goes over the wire to the local server and what comes back, with a small server in the place of llama-server. The
// sentences are made up.

final class ReaderWireTests: XCTestCase {
    /// Answers one request with `answer` and keeps what was asked.
    private final class OneAnswerServer: @unchecked Sendable {
        let port: Int
        private let listening: Int32
        private let lock = NSLock()
        private var request = Data()

        init(answer: String) throws {
            let listening = socket(AF_INET, SOCK_STREAM, 0)
            var address = sockaddr_in()
            address.sin_family = sa_family_t(AF_INET)
            address.sin_addr.s_addr = inet_addr("127.0.0.1")
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            let isBound = withUnsafeMutablePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(listening, $0, length) == 0 && getsockname(listening, $0, &length) == 0 }
            }
            guard listening >= 0, isBound, listen(listening, 1) == 0 else { throw POSIXError(.EADDRNOTAVAIL) }
            self.listening = listening
            port = Int(UInt16(bigEndian: address.sin_port))
            Thread.detachNewThread { [self] in serve(answer) }
        }

        private func serve(_ answer: String) {
            let connection = accept(listening, nil, nil)
            close(listening)
            guard connection >= 0 else { return }
            var on: Int32 = 1
            setsockopt(connection, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
            var read = Data(), buffer = [UInt8](repeating: 0, count: 16_384)
            while !Self.isWhole(read) {
                let count = recv(connection, &buffer, buffer.count, 0)
                guard count > 0 else { break }
                read.append(contentsOf: buffer[..<count])
            }
            lock.withLock { request = read }
            let reply = Data("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(answer.utf8.count)\r\nConnection: close\r\n\r\n\(answer)".utf8)
            _ = reply.withUnsafeBytes { send(connection, $0.baseAddress, reply.count, 0) }
            close(connection)
        }

        private static func parts(_ request: Data) -> (head: String, body: Data)? {
            guard let gap = request.range(of: Data("\r\n\r\n".utf8)) else { return nil }
            return (String(decoding: request[..<gap.lowerBound], as: UTF8.self), request[gap.upperBound...])
        }

        private static func isWhole(_ request: Data) -> Bool {
            guard let (head, body) = parts(request) else { return false }
            let length = head.split(separator: "\r\n").first { $0.lowercased().hasPrefix("content-length:") }?.split(separator: ":").last
            return body.count >= length.flatMap { Int($0.trimmingCharacters(in: .whitespaces)) } ?? 0
        }

        var head: String { lock.withLock { Self.parts(request)?.head ?? "" } }
        var question: NSDictionary? {
            lock.withLock { Self.parts(request).flatMap { try? JSONSerialization.jsonObject(with: $0.body) as? NSDictionary } }
        }
    }

    private let answer = """
    {"choices":[{"finish_reason":"stop","index":0,"message":{"role":"assistant","content":"the lake is cold"},"logprobs":{"content":[
    {"token":"the","bytes":[116,104,101],"logprob":-0.03125},{"token":" lake is cold","bytes":[32,108,97,107,101,32,105,115,32,99,111,108,100],"logprob":0.0},
    {"token":"","bytes":[],"logprob":-0.25}]}}]}
    """

    private func ask(_ engine: GrammarProofreader.Engine) async throws -> (server: OneAnswerServer, offered: String?, pieces: [ReplyConfidence.Piece]?) {
        let server = try OneAnswerServer(answer: answer)
        var pieces: [ReplyConfidence.Piece]?
        let result = try await GrammarProofreader.suggestion(
            for: "teh lake is cold", engine: engine, personalDictionary: [], typoFixer: { $0 },
            ask: { sent, withExamples in
                let answer = try await LocalGrammarLLM().reply(
                    to: sent, port: server.port, apiKey: "key-1", includeFewShot: withExamples, plainly: engine.asksPlainly
                )
                pieces = answer.pieces
                return answer
            }
        )
        return (server, result?.corrected, pieces)
    }

    func testTheReaderIsSentTheTextAloneAndAskedHowSureItIs() async throws {
        let (server, offered, pieces) = try await ask(.measuredModel(.reader))
        XCTAssertTrue(server.head.hasPrefix("POST /v1/chat/completions "))
        XCTAssertTrue(server.head.contains("Authorization: Bearer key-1"))
        XCTAssertEqual(server.question, [
            "model": "local-gemma", "temperature": 0, "max_tokens": 64, "stream": false, "logprobs": true, "top_logprobs": 1,
            "messages": [["role": "user", "content": "teh lake is cold"]],
        ])
        XCTAssertEqual(pieces, [.init(text: "the", logprob: -0.03125), .init(text: " lake is cold", logprob: 0), .init(text: "", logprob: -0.25)])
        XCTAssertEqual(offered, "the lake is cold")
    }

    /// The question of the other models, to the letter: every measurement of them was made with it. (Whoever changes it on
    /// purpose measures again, and puts the new checksum here.)
    func testTheOtherModelsAreSentWhatTheyWereAlwaysSent() async throws {
        let cases: [(GrammarProofreader.Engine, Int, String)] = [
            (.measuredModel(.larger), 2, "9742e2b06a097a92"), (.measuredModel(.small), 2, "9742e2b06a097a92"),
            (.bundledModel, 2, "9742e2b06a097a92"), (.otherModel(.strict), 8, "99a86d1e70ef6a9b"),
        ]
        for (engine, count, checksum) in cases {
            let (server, offered, pieces) = try await ask(engine)
            let question = try XCTUnwrap(server.question)
            XCTAssertEqual(Set(question.allKeys.compactMap { $0 as? String }), ["model", "temperature", "max_tokens", "stream", "messages"])
            XCTAssertEqual(question["stream"] as? Bool, false)
            let messages = try XCTUnwrap(question["messages"] as? [[String: String]])
            XCTAssertEqual(messages.count, count)
            XCTAssertEqual(messages.last, ["role": "user", "content": "<text_to_proofread>teh lake is cold</text_to_proofread>"])
            let written = try JSONSerialization.data(withJSONObject: messages, options: [.sortedKeys, .withoutEscapingSlashes])
            let digest = SHA256.hash(data: written).map { String(format: "%02x", $0) }.joined()
            XCTAssertTrue(digest.hasPrefix(checksum), digest)
            XCTAssertNil(pieces)
            XCTAssertEqual(offered, "the lake is cold")
        }
    }
}
