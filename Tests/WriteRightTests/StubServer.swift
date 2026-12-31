import Darwin
import XCTest

/// Stands in for llama-server: a listener on a free loopback port that takes one request after the
/// other, keeps each and sends the answer that was written down for it.
final class StubServer: @unchecked Sendable {
    let port: Int
    private let listener: Int32
    private let answers: [String]
    private let staysOpen: Bool
    private let done = DispatchSemaphore(value: 0)
    private let hungUp = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var requests: [Data] = []

    /// - Parameters:
    ///   - answers: whole HTTP answers, one for each request (`json`, `pieces`).
    ///   - staysOpen: does not end the connection behind the last one, like a server that has more to say.
    init(_ answers: String..., staysOpen: Bool = false) throws {
        self.answers = answers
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
        guard isBound, listen(listener, 5) == 0 else { throw XCTSkip("no free loopback port") }
        Thread.detachNewThread { [self] in serve() }
    }

    static func json(_ body: String) -> String {
        "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
    }

    /// The lines of a reply that comes word by word.
    static func pieces(_ lines: [String], status: String = "200 OK") -> String {
        "HTTP/1.1 \(status)\r\nContent-Type: text/event-stream\r\nConnection: close\r\n\r\n"
            + lines.map { $0 + "\n\n" }.joined()
    }

    static let refusal = "HTTP/1.1 500 no\r\nConnection: close\r\n\r\n"

    private func serve() {
        for (number, answer) in answers.enumerated() {
            let connection = accept(listener, nil, nil)
            guard connection >= 0 else { break }
            var on: Int32 = 1
            setsockopt(connection, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
            var received = Data(), buffer = [UInt8](repeating: 0, count: 65536)
            while Self.parts(of: received) == nil {
                let count = read(connection, &buffer, buffer.count)
                guard count > 0 else { break }
                received.append(buffer, count: count)
            }
            lock.withLock { requests.append(received) }
            let bytes = Array(answer.utf8)
            _ = write(connection, bytes, bytes.count)
            done.signal()
            if staysOpen, number == answers.count - 1 {
                while read(connection, &buffer, buffer.count) > 0 {}
                hungUp.signal()
            }
            close(connection)
        }
        close(listener)
    }

    /// What stands in front of the body, and the body, once all of it has come.
    private static func parts(of request: Data) -> (head: String, body: Data)? {
        guard let gap = request.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let head = String(decoding: request[..<gap.lowerBound], as: UTF8.self)
        let length = head.lowercased().components(separatedBy: "\r\n").first { $0.hasPrefix("content-length:") }
            .flatMap { Int($0.dropFirst(15).trimmingCharacters(in: .whitespaces)) } ?? 0
        let body = request[gap.upperBound...]
        return body.count >= length ? (head, Data(body)) : nil
    }

    /// Whether the one who asked closes the connection in the next five seconds.
    func isHungUpOn() -> Bool {
        hungUp.wait(timeout: .now() + 5) == .success
    }

    /// The requests in the order they came, when all of them have come: the lines of the head and the question.
    func asked() throws -> [(head: [String], question: NSDictionary)] {
        for _ in answers { XCTAssertEqual(done.wait(timeout: .now() + 5), .success, "a request did not come") }
        for _ in answers { done.signal() }
        return try lock.withLock { requests }.map { request in
            let (head, body) = try XCTUnwrap(Self.parts(of: request))
            return (head.components(separatedBy: "\r\n"), try XCTUnwrap(try JSONSerialization.jsonObject(with: body) as? NSDictionary))
        }
    }
}
