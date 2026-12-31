import Darwin
import XCTest
@testable import WriteRightCore

/// The reply that comes word by word: put together, checked for its end, and asked for with the very
/// question `LocalGrammarLLM` asks.
final class GivableReplyTests: XCTestCase {
    /// A listener on a free loopback port that takes one request, keeps it and sends `answer`.
    private final class OneRequest: @unchecked Sendable {
        let port: Int
        private let listener: Int32
        private let answer: String
        private let staysOpen: Bool
        private let done = DispatchSemaphore(value: 0)
        private let hungUp = DispatchSemaphore(value: 0)
        private var received = Data()

        /// - Parameter staysOpen: does not end the connection behind the answer, like a server that has
        ///   more to say.
        init(answer: String, staysOpen: Bool = false) throws {
            self.answer = answer
            self.staysOpen = staysOpen
            listener = socket(AF_INET, SOCK_STREAM, 0)
            var address = sockaddr_in()
            address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            address.sin_family = sa_family_t(AF_INET)
            address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            let listener = self.listener
            let isBound = withUnsafeMutablePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.bind(listener, $0, length) == 0 && getsockname(listener, $0, &length) == 0
                }
            }
            port = Int(UInt16(bigEndian: address.sin_port))
            guard isBound, listen(listener, 1) == 0 else { throw XCTSkip("no free loopback port") }
            Thread.detachNewThread { [self] in serve() }
        }

        private func serve() {
            let connection = accept(listener, nil, nil)
            var buffer = [UInt8](repeating: 0, count: 65536)
            while body == nil {
                let count = read(connection, &buffer, buffer.count)
                guard count > 0 else { break }
                received.append(buffer, count: count)
            }
            let bytes = Array(answer.utf8)
            _ = write(connection, bytes, bytes.count)
            done.signal()
            if staysOpen {
                while read(connection, &buffer, buffer.count) > 0 {}
                hungUp.signal()
            }
            close(connection)
            close(listener)
        }

        /// Whether the one who asked closes the connection in the next five seconds.
        func isHungUpOn() -> Bool {
            hungUp.wait(timeout: .now() + 5) == .success
        }

        /// What stands in front of the body, in small letters.
        func head() throws -> [String] {
            XCTAssertEqual(done.wait(timeout: .now() + 5), .success)
            done.signal()
            return String(decoding: received, as: UTF8.self).lowercased().components(separatedBy: "\r\n\r\n")[0]
                .components(separatedBy: "\r\n")
        }

        /// The body, once all of it has come.
        private var body: Data? {
            guard let gap = received.range(of: Data("\r\n\r\n".utf8)) else { return nil }
            let head = String(decoding: received[..<gap.lowerBound], as: UTF8.self).lowercased()
            let length = head.components(separatedBy: "\r\n").first { $0.hasPrefix("content-length:") }
                .flatMap { Int($0.dropFirst(15).trimmingCharacters(in: .whitespaces)) } ?? 0
            let body = received[gap.upperBound...]
            return body.count >= length ? Data(body) : nil
        }

        func json() throws -> NSDictionary {
            XCTAssertEqual(done.wait(timeout: .now() + 5), .success)
            return try XCTUnwrap(try JSONSerialization.jsonObject(with: XCTUnwrap(body)) as? NSDictionary)
        }
    }

    private static func pieces(_ lines: [String], status: String = "200 OK") -> String {
        "HTTP/1.1 \(status)\r\nContent-Type: text/event-stream\r\nConnection: close\r\n\r\n"
            + lines.map { $0 + "\n\n" }.joined()
    }

    /// Two places build the question. A model gets what it was trained and measured with, whichever
    /// of them asks.
    ///
    /// Fails without: any part of the question being the same in both.
    func testAsksTheSameQuestionAsLocalGrammarLLM() async throws {
        for withExamples in [false, true] {
            let text = "  The boxes is still in the hall.\n"
            let whole = try OneRequest(answer: "HTTP/1.1 500 no\r\nConnection: close\r\n\r\n")
            _ = try? await LocalGrammarLLM().reply(to: text, port: whole.port, apiKey: "k", includeFewShot: withExamples)
            let inPieces = try OneRequest(answer: "HTTP/1.1 500 no\r\nConnection: close\r\n\r\n")
            _ = try? await GivableReply().reply(to: text, port: inPieces.port, apiKey: "k", includeFewShot: withExamples)

            let expected = try XCTUnwrap(whole.json().mutableCopy() as? NSMutableDictionary)
            XCTAssertEqual(expected["stream"] as? Bool, false)
            expected["stream"] = true // the only difference
            XCTAssertEqual(try inPieces.json(), expected, "examples: \(withExamples)")
        }
    }

    /// Fails without: joining the pieces, and passing the reason to stop on.
    func testPutsTheReplyTogether() async throws {
        let server = try OneRequest(answer: Self.pieces([
            #"data: {"choices":[{"finish_reason":null,"index":0,"delta":{"role":"assistant","content":null}}]}"#,
            #"data: {"choices":[{"finish_reason":null,"index":0,"delta":{"content":"The boxes "}}]}"#,
            ": a line that says nothing",
            #"data: {"choices":[{"finish_reason":null,"index":0,"delta":{"content":"are — still “here”."}}]}"#,
            #"data: {"choices":[{"finish_reason":"stop","index":0,"delta":{}}]}"#,
            "data: [DONE]"
        ]))
        let answer = try await GivableReply().reply(to: "The boxes is still here.", port: server.port, apiKey: "k", includeFewShot: false)
        XCTAssertEqual(answer.content, "The boxes are — still “here”.")
        XCTAssertEqual(answer.finishReason, "stop")
    }

    /// README promises that these requests never go through a proxy.
    ///
    /// Fails without: each of these settings, and the key that goes with the question.
    func testGoesToTheOwnServerOnlyAndNotForEver() async throws {
        let settings = GivableReply(timeoutSeconds: 7).session.configuration
        let proxies = settings.connectionProxyDictionary
        XCTAssertNotNil(proxies, "nil means: use the system's proxies")
        XCTAssertEqual(proxies?.count, 0)
        XCTAssertNil(settings.urlCache)
        XCTAssertEqual(settings.timeoutIntervalForRequest, 7)
        XCTAssertEqual(settings.timeoutIntervalForResource, 10)

        let server = try OneRequest(answer: "HTTP/1.1 500 no\r\nConnection: close\r\n\r\n")
        _ = try? await GivableReply().reply(to: "The boxes is here.", port: server.port, apiKey: "Key-of-this-start", includeFewShot: false)
        XCTAssertTrue(try server.head().contains("authorization: bearer key-of-this-start"))
    }

    /// llama-server goes on until nobody is connected any more.
    ///
    /// This holds the outcome: on the macOS it was written on, the system closes the connection by itself
    /// when nobody reads on, and `reply` does not rely on that.
    ///
    /// Fails without: the connection being closed, however the reply ended.
    func testNothingIsLeftRunning() async throws {
        let beginning = #"data: {"choices":[{"finish_reason":null,"index":0,"delta":{"content":"The boxes "}}]}"#
        let endings = [
            Self.pieces([beginning, #"data: {"error":{"code":500,"message":"out of memory"}}"#]),
            Self.pieces(["{}"], status: "503 Service Unavailable"),
            Self.pieces([beginning, #"data: {"choices":[{"finish_reason":"stop","index":0,"delta":{}}]}"#, "data: [DONE]"])
        ]
        let asking = GivableReply()
        for answer in endings {
            let server = try OneRequest(answer: answer, staysOpen: true)
            _ = try? await asking.reply(to: "The boxes is here.", port: server.port, apiKey: "k", includeFewShot: false)
            XCTAssertTrue(server.isHungUpOn(), answer)
        }

        // Given up in the middle of a reply.
        let server = try OneRequest(answer: Self.pieces([beginning]), staysOpen: true)
        let port = server.port
        let request = Task { try await asking.reply(to: "The boxes is here.", port: port, apiKey: "k", includeFewShot: false) }
        _ = try server.head()
        request.cancel()
        XCTAssertTrue(server.isHungUpOn())
        if case .success(let answer) = await request.result { XCTFail("taken for an answer: \(answer)") }
        withExtendedLifetime(asking) {}
    }

    /// Half a reply would be offered as the person's text with its end missing.
    ///
    /// Fails without: asking for the reason to stop, and reading an error as one.
    func testABrokenReplyIsAnErrorAndNotAnAnswer() async throws {
        let beginning = #"data: {"choices":[{"finish_reason":null,"index":0,"delta":{"content":"The boxes "}}]}"#
        let broken = [
            Self.pieces([beginning]),
            Self.pieces([beginning, "data: [DONE]"]),
            Self.pieces([beginning, #"data: {"error":{"code":500,"message":"out of memory"}}"#]),
            Self.pieces([beginning, "error: {\"code\":500}"]),
            Self.pieces([], status: "503 Service Unavailable")
        ]
        for answer in broken {
            let server = try OneRequest(answer: answer)
            do {
                let answer = try await GivableReply().reply(to: "The boxes is here.", port: server.port, apiKey: "k", includeFewShot: false)
                XCTFail("taken for an answer: \(answer)")
            } catch {}
        }
    }
}
