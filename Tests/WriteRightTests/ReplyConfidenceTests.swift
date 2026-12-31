import XCTest
@testable import WriteRightCore

// How sure a model was of each word of its reply, worked out from the pieces it wrote. The pieces and
// the texts are made up.

/// Pieces with a probability each, as they are easier to read than logarithms.
private func pieces(_ list: [(String, Double)]) -> [ReplyConfidence.Piece] { list.map { .init(text: $0.0, logprob: log($0.1)) } }

final class ReplyConfidenceTests: XCTestCase {
    func testAWordIsAsLikelyAsItsPiecesTogether() throws {
        let sure = try XCTUnwrap(ReplyConfidence(
            pieces: pieces([("The", 0.9), (" bi", 0.8), ("cycle", 0.5), (" is", 1), (" new", 0.7), (".", 0.6), ("", 0.3)]), text: "The bicycle is new."
        ))
        XCTAssertEqual(sure.ofWords(0...0), 0.9, accuracy: 1e-9)
        XCTAssertEqual(sure.ofWords(1...1), 0.4, accuracy: 1e-9)
        XCTAssertEqual(sure.ofWords(3...3), 0.7, accuracy: 1e-9, "without the full stop")
        XCTAssertEqual(sure.ofWords(1...3), 0.28, accuracy: 1e-9)
        XCTAssertEqual(sure.ofMarks(behind: 3), 0.6, accuracy: 1e-9)
        XCTAssertEqual(sure.ofMarks(behind: 1), 0, "there is none")
        XCTAssertEqual(sure.ofWords(4...4), 0, "there is no such word")
    }

    /// A piece that reaches over two words or takes the mark along counts for everything it touches.
    func testAPieceThatReachesFurtherCountsForEveryWordItTouches() throws {
        let sure = try XCTUnwrap(ReplyConfidence(pieces: pieces([("in the", 0.5), (" box.", 0.4)]), text: "in the box."))
        XCTAssertEqual(sure.ofWords(0...0), 0.5, accuracy: 1e-9)
        XCTAssertEqual(sure.ofWords(1...1), 0.5, accuracy: 1e-9)
        XCTAssertEqual(sure.ofWords(2...2), 0.4, accuracy: 1e-9)
    }

    /// Where a word was left out: what the model wrote where the word could have stood.
    func testWhatFollowsAWord() throws {
        let sure = try XCTUnwrap(ReplyConfidence(pieces: pieces([("Lift", 0.9), (" it", 0.8), (",", 0.7), (" please", 0.6), ("", 0.5)]), text: "Lift it, please"))
        XCTAssertEqual(sure.ofWhatFollows(word: -1), 0.9, accuracy: 1e-9)
        XCTAssertEqual(sure.ofWhatFollows(word: 0), 0.8, accuracy: 1e-9)
        XCTAssertEqual(sure.ofWhatFollows(word: 1), 0.7, accuracy: 1e-9, "the comma")
        XCTAssertEqual(sure.ofWhatFollows(word: 1, behindItsMarks: true), 0.6, accuracy: 1e-9)
        XCTAssertEqual(sure.ofWhatFollows(word: 2), 0.5, accuracy: 1e-9, "the end of the text")
        let open = try XCTUnwrap(ReplyConfidence(pieces: pieces([("Lift", 0.9)]), text: "Lift"))
        XCTAssertEqual(open.ofWhatFollows(word: 0), 0, "nobody said how likely the end was")
    }

    /// A piece without text says something at the very end only, and marks around a word are not the word.
    func testEmptyPiecesAndMarksDoNotCountForAWord() throws {
        let sure = try XCTUnwrap(ReplyConfidence(pieces: pieces([("(", 0.1), ("Li", 0.9), ("", 0.2), ("ft", 0.8), (")", 0.3), ("", 0.4), (" it", 0.7)]), text: "(Lift) it"))
        XCTAssertEqual(sure.ofWords(0...0), 0.72, accuracy: 1e-9)
        XCTAssertEqual(sure.ofWords(1...1), 0.7, accuracy: 1e-9)
        XCTAssertEqual(sure.ofWhatFollows(word: 1), 0, "the empty piece in the middle is not the end")
        XCTAssertEqual(ReplyConfidence.pieces(of: [.init(token: "<eos>", bytes: [], logprob: -1)]), [.init(text: "", logprob: -1)])
    }

    /// An accent that comes in a piece of its own makes one letter with the one in front of it.
    func testAnAccentInAPieceOfItsOwn() throws {
        let sure = try XCTUnwrap(ReplyConfidence(pieces: pieces([("cafe", 0.9), ("\u{301}", 0.8), (" ok", 0.7), ("", 0.6)]), text: "cafe\u{301} ok"))
        XCTAssertEqual(sure.ofWords(0...0), 0.72, accuracy: 1e-9)
        XCTAssertEqual(sure.ofWords(1...1), 0.7, accuracy: 1e-9)
        XCTAssertEqual(sure.ofWhatFollows(word: 1), 0.6, accuracy: 1e-9)
        let three = try XCTUnwrap(ReplyConfidence(pieces: pieces([("e\u{301}e\u{301}e\u{301}", 0.9), (" a", 0.8), (" b", 0.7)]), text: "e\u{301}e\u{301}e\u{301} a b"))
        XCTAssertEqual(three.ofWords(1...1), 0.8, accuracy: 1e-9)
    }

    /// A line break is a piece of its own and comes with every word that could stand there. It says nothing about this one.
    func testALineBreakIsNotWhatFollows() throws {
        let sure = try XCTUnwrap(ReplyConfidence(
            pieces: pieces([("Lift", 0.9), (" it", 0.8), ("\n", 1), ("\n", 0.9), ("Ple", 0.5), ("ase", 0.4), ("", 0.5)]), text: "Lift it\n\nPlease"
        ))
        XCTAssertEqual(sure.ofWhatFollows(word: 1), 0.45, accuracy: 1e-9)
        XCTAssertEqual(sure.ofWhatFollows(word: 0), 0.8, accuracy: 1e-9)
    }

    /// Logarithms of probabilities are never above 0. Raw scores of a model are, and would all pass for certain.
    func testAScoreThatIsNoLogarithmGivesNoConfidence() {
        for bad in [0.5, 12, .infinity] {
            XCTAssertNil(ReplyConfidence(pieces: [.init(text: "Close", logprob: -0.1), .init(text: " it", logprob: bad)], text: "Close it"))
            XCTAssertNil(ReplyConfidence.pieces(of: [.init(token: "Close", bytes: nil, logprob: bad), .init(token: " it", bytes: nil, logprob: -40)]))
        }
        XCTAssertNil(ReplyConfidence.pieces(of: [.init(token: "Close", bytes: nil, logprob: .nan)]))
        let rounded = ReplyConfidence(pieces: [.init(text: "Close it", logprob: 0.000_001)], text: "Close it")
        XCTAssertEqual(rounded?.ofWords(0...1), 1, "a rounding error is none")
    }

    /// The reply is trimmed before it is judged: white space and quotation marks go.
    func testTrimmingDoesNotMoveTheWords() throws {
        let raw = pieces([("\n", 0.1), (" \"", 0.2), ("Close", 0.9), (" the door", 0.8), ("\"", 0.3), ("\n", 0.4), ("", 0.5)])
        let text = try XCTUnwrap(LocalGrammarLLM.sanitizeModelOutput(raw.map(\.text).joined(), original: "Close teh door"))
        XCTAssertEqual(text, "Close the door")
        let sure = try XCTUnwrap(ReplyConfidence(pieces: raw, text: text))
        XCTAssertEqual(sure.ofWords(0...0), 0.9, accuracy: 1e-9)
        XCTAssertEqual(sure.ofWords(2...2), 0.8, accuracy: 1e-9)
        XCTAssertEqual(sure.ofWhatFollows(word: -1), 0.9, accuracy: 1e-9)
    }

    func testPiecesThatMakeAnotherTextGiveNoConfidence() {
        let right = pieces([("Close", 1), (" it", 1)])
        XCTAssertNotNil(ReplyConfidence(pieces: right, text: "Close it"))
        XCTAssertNil(ReplyConfidence(pieces: right, text: "Close"), "a word is left over")
        XCTAssertNil(ReplyConfidence(pieces: right, text: "Close it now"), "a word is missing")
        XCTAssertNil(ReplyConfidence(pieces: right, text: "Close  it"))
        XCTAssertNil(ReplyConfidence(pieces: pieces([("So: Close it", 1)]), text: "Close it"))
        XCTAssertNil(ReplyConfidence(pieces: [], text: "Close it"))
        XCTAssertNil(ReplyConfidence(pieces: right, text: ""))
        XCTAssertNil(ReplyConfidence(pieces: [.init(text: "Close it", logprob: .nan)], text: "Close it"))
        // Something was cut out of the middle
        XCTAssertNil(ReplyConfidence(pieces: pieces([("Close ```the``` door", 1)]), text: "Close the door"))
    }

    // MARK: What the server sends

    func testTheAnswerOfTheServerIsRead() throws {
        let answer = """
        {"choices":[{"finish_reason":"stop","index":0,"message":{"role":"assistant","content":"The tea"},"logprobs":{"content":[
        {"id":818,"token":"The","bytes":[84,104,101],"logprob":-0.125,"top_logprobs":[{"id":818,"token":"The","bytes":[84,104,101],"logprob":-0.125}]},
        {"id":9,"token":" tea","bytes":[32,116,101,97],"logprob":-0.5,"top_logprobs":[]},
        {"id":106,"token":"","bytes":[],"logprob":0.0,"top_logprobs":[]}]}}]}
        """
        XCTAssertEqual(
            ReplyConfidence.pieces(ofResponse: Data(answer.utf8)),
            [.init(text: "The", logprob: -0.125), .init(text: " tea", logprob: -0.5), .init(text: "", logprob: 0)]
        )
        XCTAssertNil(ReplyConfidence.pieces(ofResponse: Data(#"{"choices":[{"message":{"content":"The tea"}}]}"#.utf8)))
        XCTAssertNil(ReplyConfidence.pieces(ofResponse: Data(#"{"choices":[{"message":{"content":"The tea"},"logprobs":null}]}"#.utf8)))
        XCTAssertNil(ReplyConfidence.pieces(ofResponse: Data("nothing".utf8)))
    }

    /// "é" and a sign of four bytes, each cut in two by the model. `token` cannot say what half a character is.
    func testACharacterSpreadOverTokensIsOnePiece() throws {
        let made = try XCTUnwrap(ReplyConfidence.pieces(of: [
            .init(token: " caf\u{FFFD}", bytes: [32, 99, 97, 102, 0xC3], logprob: -1), .init(token: "\u{FFFD}", bytes: [0xA9], logprob: -2),
            .init(token: "\u{FFFD}", bytes: [0xF0, 0x9F], logprob: -0.5), .init(token: "\u{FFFD}", bytes: [0xA6, 0x8A], logprob: -0.25),
            .init(token: " ok", bytes: nil, logprob: -4),
        ]))
        XCTAssertEqual(made, [.init(text: " café", logprob: -3), .init(text: "🦊", logprob: -0.75), .init(text: " ok", logprob: -4)])
        let sure = try XCTUnwrap(ReplyConfidence(pieces: made, text: "café🦊 ok"))
        XCTAssertEqual(sure.ofWords(1...1), exp(-4), accuracy: 1e-9)
        XCTAssertNil(ReplyConfidence.pieces(of: [.init(token: "\u{FFFD}", bytes: [0xC3], logprob: -1)]), "the other half never came")
    }
}
