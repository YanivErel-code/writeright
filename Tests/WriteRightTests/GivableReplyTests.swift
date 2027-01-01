import XCTest
@testable import WriteRightCore

/// The reply that comes word by word: put together, checked for its end, and asked for with the same
/// question as a reply in one piece. (What the model that is asked plainly gets: `ReaderWireTests`.)
final class GivableReplyTests: XCTestCase {
    /// Fails without: any part of the question being the same for a reply in one piece and for one that
    /// comes word by word.
    func testAsksTheSameQuestionAsForAReplyInOnePiece() async throws {
        for withExamples in [false, true] {
            let text = "  The boxes is still in the hall.\n"
            let whole = try StubServer(StubServer.refusal)
            _ = try? await LocalGrammarLLM().reply(to: text, port: whole.port, apiKey: "k", includeFewShot: withExamples, plainly: false)
            let inPieces = try StubServer(StubServer.refusal)
            _ = try? await GivableReply().reply(to: text, port: inPieces.port, apiKey: "k", includeFewShot: withExamples, plainly: false)

            let expected = try XCTUnwrap(whole.asked()[0].question.mutableCopy() as? NSMutableDictionary)
            XCTAssertEqual(expected["stream"] as? Bool, false)
            expected["stream"] = true // the only difference
            XCTAssertEqual(try inPieces.asked()[0].question, expected, "examples: \(withExamples)")
        }
    }

    /// Fails without: joining the pieces, and passing the reason to stop on.
    func testPutsTheReplyTogether() async throws {
        let server = try StubServer(StubServer.pieces([
            #"data: {"choices":[{"finish_reason":null,"index":0,"delta":{"role":"assistant","content":null}}]}"#,
            #"data: {"choices":[{"finish_reason":null,"index":0,"delta":{"content":"The boxes "}}]}"#,
            ": a line that says nothing",
            #"data: {"choices":[{"finish_reason":null,"index":0,"delta":{"content":"are — still “here”."}}]}"#,
            #"data: {"choices":[{"finish_reason":"stop","index":0,"delta":{}}]}"#,
            "data: [DONE]"
        ]))
        let answer = try await GivableReply().reply(to: "The boxes is still here.", port: server.port, apiKey: "k", includeFewShot: false, plainly: false)
        XCTAssertEqual(answer.content, "The boxes are — still “here”.")
        XCTAssertEqual(answer.finishReason, "stop")
    }

    /// A line separator, a paragraph separator and a "next line" are characters of the text. In JSON they need not be written as
    /// numbers, and llama-server sends them as they are.
    ///
    /// Fails without: a line of the answer ending at a line feed and nowhere else.
    func testACharacterThatBreaksLinesIsNoEndOfAPiece() async throws {
        for (feed, end) in [("\n\n", "\n\n"), ("\r\n\r\n", "")] {
            let answer = "HTTP/1.1 200 OK\r\nConnection: close\r\n\r\n" + [
                "data: {\"choices\":[{\"finish_reason\":null,\"index\":0,\"delta\":{\"content\":\"The boxes\u{2028}are\u{2029}still\u{85}here.\"}}]}",
                #"data: {"choices":[{"finish_reason":"stop","index":0,"delta":{}}]}"#,
            ].joined(separator: feed) + end
            let server = try StubServer(answer)
            let reply = try await GivableReply().reply(to: "The boxes is still here.", port: server.port, apiKey: "k", includeFewShot: false, plainly: false)
            XCTAssertEqual(reply.content, "The boxes\u{2028}are\u{2029}still\u{85}here.")
            XCTAssertEqual(reply.finishReason, "stop")
        }
    }

    /// Fails without: keeping the reason to stop that came first.
    func testAPieceBehindTheEndDoesNotTakeTheReasonAway() async throws {
        let server = try StubServer(StubServer.pieces([
            #"data: {"choices":[{"finish_reason":"length","index":0,"delta":{"content":"The boxes"}}]}"#,
            #"data: {"choices":[{"finish_reason":null,"index":0,"delta":{}}]}"#, #"data: {"choices":[],"usage":{"total_tokens":9}}"#, "data: [DONE]",
        ]))
        let answer = try await GivableReply().reply(to: "The boxes is here.", port: server.port, apiKey: "k", includeFewShot: false, plainly: false)
        XCTAssertEqual(answer.finishReason, "length")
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
        XCTAssertEqual(settings.timeoutIntervalForResource, 30, "a long reply on a slow Mac: see `longestReply`")
        // "Checking…" stands there as long
        XCTAssertTrue(
            try RepositoryFiles.code(of: "Sources/WriteRight/EventTapController.swift").contains("near: context, duration: GivableReply.longestReply)")
        )

        let server = try StubServer(StubServer.refusal)
        _ = try? await GivableReply().reply(to: "The boxes is here.", port: server.port, apiKey: "Key-of-this-start", includeFewShot: false, plainly: false)
        XCTAssertTrue(try server.asked()[0].head.contains("Authorization: Bearer Key-of-this-start"))
    }

    /// llama-server goes on until nobody is connected any more.
    ///
    /// This holds the outcome: on the macOS it was written on, the system closes the connection by itself
    /// when nobody reads on, and `reply` does not rely on that.
    ///
    /// Fails without: the connection being closed, however the reply ended.
    func testNothingIsLeftRunning() async throws {
        XCTAssertTrue(
            try RepositoryFiles.code(of: "Sources/WriteRightCore/GivableReply.swift").contains("defer { bytes.task.cancel() }\n"), "the system decides when it is closed"
        )
        let beginning = #"data: {"choices":[{"finish_reason":null,"index":0,"delta":{"content":"The boxes "}}]}"#
        let endings = [
            StubServer.pieces([beginning, #"data: {"error":{"code":500,"message":"out of memory"}}"#]),
            StubServer.pieces(["{}"], status: "503 Service Unavailable"),
            StubServer.pieces([beginning, #"data: {"choices":[{"finish_reason":"stop","index":0,"delta":{}}]}"#, "data: [DONE]"])
        ]
        let asking = GivableReply()
        for answer in endings {
            let server = try StubServer(answer, staysOpen: true)
            _ = try? await asking.reply(to: "The boxes is here.", port: server.port, apiKey: "k", includeFewShot: false, plainly: false)
            XCTAssertTrue(server.isHungUpOn(), answer)
        }

        // Given up in the middle of a reply.
        let server = try StubServer(StubServer.pieces([beginning]), staysOpen: true)
        let port = server.port
        let request = Task { try await asking.reply(to: "The boxes is here.", port: port, apiKey: "k", includeFewShot: false, plainly: false) }
        _ = try server.asked()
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
        let end = #"data: {"choices":[{"finish_reason":"stop","index":0,"delta":{}}]}"#
        let broken = [
            StubServer.pieces([beginning]),
            StubServer.pieces([beginning, "data: [DONE]"]),
            StubServer.pieces([beginning, #"data: {"error":{"code":500,"message":"out of memory"}}"#]),
            StubServer.pieces([beginning, "error: {\"code\":500}"]),
            // Something is missing in the middle, and the end looks as it should
            StubServer.pieces([beginning, "data: {\"choices\":[{\"finish_reason\":nu", end, "data: [DONE]"]),
            StubServer.pieces([beginning, "error: {\"code\":500}", end, "data: [DONE]"]),
            StubServer.pieces([], status: "503 Service Unavailable")
        ]
        for answer in broken {
            let server = try StubServer(answer)
            do {
                let answer = try await GivableReply().reply(to: "The boxes is here.", port: server.port, apiKey: "k", includeFewShot: false, plainly: false)
                XCTFail("taken for an answer: \(answer)")
            } catch {}
        }
    }
}
