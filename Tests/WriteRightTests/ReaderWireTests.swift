import Foundation
import XCTest
@testable import WriteRightCore

// What goes over the wire to the local server and what comes back, with a small server in the place of llama-server. The
// sentences are made up.

final class ReaderWireTests: XCTestCase {
    /// The text that was typed is asked about the way the app does it.
    private func ask(_ server: StubServer) async throws -> (result: GrammarCheckResult?, pieces: [ReplyConfidence.Piece]?) {
        var pieces: [ReplyConfidence.Piece]?
        let result = try await GrammarProofreader.suggestion(
            for: "teh lake is cold", model: .newest, personalDictionary: [],
            ask: { sent in
                let answer = try await GivableReply().reply(to: sent, port: server.port, apiKey: "key-1")
                pieces = answer.pieces
                return answer
            }
        )
        return (result, pieces)
    }

    /// What llama-server sends for a prompt, and one line with two pieces in it, as another version may when it guesses ahead.
    private let inPieces = StubServer.pieces([
        #"data: {"choices":[{"text":"the","index":0,"logprobs":{"content":[{"id":1,"token":"the","bytes":[116,104,101],"logprob":-0.03125}]},"finish_reason":null}]}"#,
        #"data: {"choices":[{"text":" lake is","index":0,"logprobs":{"content":[{"token":" lake","bytes":[32,108,97,107,101],"logprob":0.0},{"token":" is","bytes":[32,105,115],"logprob":-0.5}]},"finish_reason":null}]}"#,
        #"data: {"choices":[{"text":" cold","index":0,"logprobs":{"content":[{"token":" cold","bytes":[32,99,111,108,100],"logprob":0.0}]},"finish_reason":null}]}"#,
        #"data: {"choices":[{"text":"","index":0,"logprobs":{"content":[{"token":"","bytes":[],"logprob":-0.25}]},"finish_reason":null}]}"#,
        #"data: {"choices":[{"text":"","index":0,"logprobs":null,"finish_reason":"stop"}]}"#,
        "data: [DONE]",
    ])

    /// Fails without: the prompt being made of the model's own template, every piece of every line, and the empty one at the
    /// end, which a chat that is sent word by word leaves out.
    func testTheModelIsSentTheTextAloneAndAskedHowSureItIs() async throws {
        let server = try StubServer(StubServer.json(#"{"prompt":"<user>teh lake is cold</user>"}"#), inPieces)
        let (result, pieces) = try await ask(server)
        let asked = try server.asked()
        XCTAssertEqual(asked.map(\.head[0]), ["POST /apply-template HTTP/1.1", "POST /v1/completions HTTP/1.1"])
        XCTAssertTrue(asked.allSatisfy { $0.head.contains("Authorization: Bearer key-1") })
        XCTAssertEqual(asked[0].question["messages"] as? [[String: String]], [["role": "user", "content": "teh lake is cold"]])
        XCTAssertEqual(asked[1].question, [
            "model": "local-gemma", "temperature": 0, "max_tokens": 64, "stream": true, "logprobs": 1, "prompt": "<user>teh lake is cold</user>",
        ])
        // (`true` and 1 are equal there. To a prompt the server takes `true` for no number)
        let alternatives = try XCTUnwrap(asked[1].question["logprobs"] as? NSNumber)
        XCTAssertNotEqual(CFGetTypeID(alternatives), CFBooleanGetTypeID())
        XCTAssertEqual(pieces, [
            .init(text: "the", logprob: -0.03125), .init(text: " lake", logprob: 0), .init(text: " is", logprob: -0.5), .init(text: " cold", logprob: 0),
            .init(text: "", logprob: -0.25),
        ])
        XCTAssertEqual(result?.corrected, "the lake is cold")
    }

    /// Fails without: an answer without a prompt, no answer at all, or a prompt that came with an error, being an error.
    func testWithoutAPromptTheModelIsNotAsked() async throws {
        let withAnError = StubServer.json(#"{"prompt":"<user>teh lake is cold</user>"}"#).replacingOccurrences(of: "200 OK", with: "500 no")
        for answer in [StubServer.json(#"{"error":"no template"}"#), StubServer.refusal, withAnError] {
            let server = try StubServer(answer)
            do {
                let answer = try await ask(server)
                XCTFail("taken for an answer: \(answer)")
            } catch is LocalGrammarLLMError {}
            XCTAssertEqual(try server.asked().count, 1)
        }
    }

    /// A text with more tokens than the server has room for: it stays as it was typed, like one whose reply was cut off. Any other
    /// refusal is a failure as before.
    ///
    /// Fails without: the look at why the server refused, in either way of asking. (The whole check failed, the other paragraphs of the
    /// text with it.)
    func testATextThatIsTooLongForTheServerIsNoFailure() async throws {
        let prompt = StubServer.json(#"{"prompt":"<user>teh lake is cold</user>"}"#)
        func refusal(_ type: String) -> String {
            StubServer.json(#"{"error":{"code":400,"message":"no","type":"\#(type)","n_prompt_tokens":1200,"n_ctx":1024}}"#)
                .replacingOccurrences(of: "200 OK", with: "400 Bad Request")
        }
        func inOnePiece(_ server: StubServer) async throws -> GrammarProofreader.Answer {
            try await LocalGrammarLLM().reply(to: "teh lake is cold", port: server.port, apiKey: "key-1")
        }
        let (result, pieces) = try await ask(StubServer(prompt, refusal("exceed_context_size_error")))
        XCTAssertNil(result)
        XCTAssertNil(pieces)
        let answer = try await inOnePiece(StubServer(refusal("exceed_context_size_error")))
        XCTAssertEqual(answer.finishReason, "length")
        XCTAssertNil(GrammarProofreader.usableText(of: answer, sent: "teh lake is cold"))
        do {
            _ = try await ask(StubServer(prompt, refusal("invalid_request_error")))
            XCTFail("taken for an answer")
        } catch LocalGrammarLLMError.badHTTPStatus(400) {}
        do {
            _ = try await inOnePiece(StubServer(refusal("invalid_request_error")))
            XCTFail("taken for an answer")
        } catch LocalGrammarLLMError.badHTTPStatus(400) {}
    }

    /// Fails without: an answer being kept for as long as the same server runs, and not for another one.
    @MainActor
    func testWhatTheModelAnsweredIsNotAskedAgain() async throws {
        let server = try StubServer(StubServer.json(#"{"prompt":"<user>teh lake is cold</user>"}"#), inPieces) // for one question
        let answers = SentenceAnswers()
        func look(at serverKey: String) async throws -> String? {
            try await answers.answer(
                to: "teh lake is cold",
                under: .init(serverKey: serverKey, personalDictionary: [], ignoredWords: []),
                mayKeep: { true },
                find: { try await self.ask(server).result }
            )?.corrected
        }
        for _ in 0..<3 {
            let offered = try await look(at: "key-1")
            XCTAssertEqual(offered, "the lake is cold")
        }
        XCTAssertEqual(try server.asked().count, 2, "the prompt and the reply, once")
        do {
            _ = try await look(at: "key-2")
            XCTFail("the answer of another model")
        } catch {}
    }

    /// The way of the measurements: the same question, answered in one piece.
    func testTheReplyInOnePieceBringsTheSamePieces() async throws {
        let server = try StubServer(StubServer.json("""
        {"choices":[{"finish_reason":"stop","index":0,"message":{"role":"assistant","content":"the lake is cold"},"logprobs":{"content":[
        {"token":"the","bytes":[116,104,101],"logprob":-0.03125},{"token":" lake is cold","bytes":[32,108,97,107,101,32,105,115,32,99,111,108,100],"logprob":0.0},
        {"token":"","bytes":[],"logprob":-0.25}]}}]}
        """))
        let answer = try await LocalGrammarLLM().reply(to: "teh lake is cold", port: server.port, apiKey: "key-1")
        let asked = try server.asked()[0]
        XCTAssertEqual(asked.head[0], "POST /v1/chat/completions HTTP/1.1")
        XCTAssertEqual(asked.question, [
            "model": "local-gemma", "temperature": 0, "max_tokens": 64, "stream": false, "logprobs": true, "top_logprobs": 1,
            "messages": [["role": "user", "content": "teh lake is cold"]],
        ])
        XCTAssertEqual(answer.pieces, [.init(text: "the", logprob: -0.03125), .init(text: " lake is cold", logprob: 0), .init(text: "", logprob: -0.25)])
    }
}
