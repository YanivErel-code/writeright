import Foundation

/// How sure a model was of each word of its reply.
///
/// A model writes in pieces: a word, a part of one, a mark. The server says of each how likely the
/// model held it at that place. A word is as likely as all the pieces it is made of together. A word
/// that was left out has no piece: there the pieces that follow count, up to the first letter or mark
/// the model wrote where the word could have stood. `GrammarGuard` asks here about each change (`Latitude.byConfidence`).
///
/// The pieces and the text are lined up letter by letter. The text that is judged has been trimmed
/// (`LocalGrammarLLM.sanitizeModelOutput`): white space and quotation marks around it may be missing,
/// and nothing else. Where the pieces make another text, there is no confidence at all.
public struct ReplyConfidence: Equatable, Sendable {
    /// What the model wrote in one go, and the logarithm of its probability. The last one of a reply is
    /// empty: with it the model said that the text is over.
    public struct Piece: Equatable, Sendable, Codable {
        public let text: String
        public let logprob: Double

        public init(text: String, logprob: Double) {
            self.text = text
            self.logprob = logprob
        }
    }

    /// The text that is judged.
    public let text: String
    /// Where each piece ends, in Unicode scalars from the start of `text`, and its logarithm. Pieces that
    /// end before the text begins are left out.
    private let pieces: [(end: Int, logprob: Double)]
    /// The places of the text where a letter or a mark stands, and no white space.
    private let visible: [Int]
    /// Where each word begins and ends without the marks around it, and where the next white space begins.
    private let words: [(start: Int, end: Int, close: Int)]

    /// Nil when the pieces do not add up to `text`.
    public init?(pieces: [Piece], text: String) {
        guard !text.isEmpty, pieces.allSatisfy({ Self.isALogarithm($0.logprob) }) else { return nil }
        let written = pieces.flatMap { Array($0.text.unicodeScalars) }, used = Array(text.unicodeScalars)
        // White space and quotation marks are all that may stand around it
        func isAround(_ scalar: Unicode.Scalar) -> Bool { scalar == "\"" || CharacterSet.whitespacesAndNewlines.contains(scalar) }
        var begin = 0
        while !(written.dropFirst(begin).starts(with: used) && written.dropFirst(begin + used.count).allSatisfy(isAround)) {
            guard begin < written.count, isAround(written[begin]) else { return nil }
            begin += 1
        }

        var end = -begin
        var placed: [(end: Int, logprob: Double)] = []
        for piece in pieces {
            end += piece.text.unicodeScalars.count
            // (a probability is never above 1, whatever the rounding says)
            if end > 0 { placed.append((end, min(0, piece.logprob))) }
        }
        self.init(text: text, placed: placed)
    }

    private init(text: String, placed: [(end: Int, logprob: Double)]) {
        self.text = text
        pieces = placed
        let used = Array(text.unicodeScalars)
        visible = used.indices.filter { !CharacterSet.whitespacesAndNewlines.contains(used[$0]) }
        var place = 0
        words = GrammarGuard.tokenize(text).map { token in
            let start = place + (token.gap + token.lead).unicodeScalars.count
            place += (token.gap + token.text).unicodeScalars.count
            return (start, start + token.core.unicodeScalars.count, place)
        }
    }

    /// The parts of a text that were asked about one by one, put together again. `gap` is the white space in front
    /// of a part. It is as likely as it was that the part before it ends there: a word that is missing at the end of a line
    /// is asked about like one at the end of a text. Nil without any part.
    init?(parts: [(gap: String, reply: ReplyConfidence)]) {
        guard !parts.isEmpty else { return nil }
        var text = "", place = 0, theEnd = 0.0
        var placed: [(end: Int, logprob: Double)] = []
        for (k, (gap, reply)) in parts.enumerated() {
            if !gap.isEmpty {
                place += gap.unicodeScalars.count
                placed.append((place, theEnd))
            }
            let length = reply.text.unicodeScalars.count
            // (what the model wrote behind a part, and was cut off, is not behind the text)
            placed += reply.pieces.map { (place + (k == parts.count - 1 ? $0.end : min($0.end, length)), $0.logprob) }
            place += length
            text += gap + reply.text
            theEnd = log(reply.ofWhatFollows(word: reply.words.count - 1, behindItsMarks: true))
        }
        self.init(text: text, placed: placed)
    }

    /// The logarithm of a probability is never above 0, but for the last digits of a rounded one. Anything else is a
    /// score of another kind, and says nothing here.
    static func isALogarithm(_ value: Double) -> Bool { value <= 0.001 }

    /// A text the model is sure of from end to end: for comparing with a right one, and for a part of a text that stays
    /// as it was typed.
    static func certain(of text: String) -> ReplyConfidence? {
        ReplyConfidence(pieces: [Piece(text: text, logprob: 0), Piece(text: "", logprob: 0)], text: text)
    }

    /// The probability of the words `range` of the text, counted as `GrammarGuard.tokenize` counts them,
    /// without the marks around them and with everything between them.
    func ofWords(_ range: ClosedRange<Int>) -> Double {
        guard range.lowerBound >= 0, range.upperBound < words.count else { return 0 }
        return likelihood(from: words[range.lowerBound].start, to: words[range.upperBound].end)
    }

    /// The probability of the marks behind a word.
    func ofMarks(behind word: Int) -> Double {
        guard words.indices.contains(word) else { return 0 }
        return likelihood(from: words[word].end, to: words[word].close)
    }

    /// The probability of what follows a word: of what stands there instead of something else. That
    /// may be a mark ("lift it." -> "lift."), or with `behindItsMarks` what comes after the marks of the word.
    /// A line break is a piece of its own and comes either way: the word behind it counts with it.
    /// -1 asks for the start of the text. At the very end it is the end of the text, and 0 when the server
    /// did not say how likely that was.
    func ofWhatFollows(word: Int, behindItsMarks: Bool = false) -> Double {
        guard word < words.count else { return 0 }
        let place = word < 0 ? 0 : behindItsMarks ? words[word].close : words[word].end
        // (the empty piece at the end of the text ends where the text does)
        let last = place >= (words.last?.close ?? 0)
        guard let next = pieces.indices.first(where: { pieces[$0].end > place || last && isTheEnd($0) }) else { return 0 }
        guard let letter = visible.first(where: { $0 >= place }), let end = pieces.indices.first(where: { pieces[$0].end > letter }) else { return exp(pieces[next].logprob) }
        return exp(pieces[next...end].reduce(0) { $0 + $1.logprob })
    }

    private func isTheEnd(_ k: Int) -> Bool { k > 0 && k == pieces.count - 1 && pieces[k].end == pieces[k - 1].end }

    private func likelihood(from start: Int, to end: Int) -> Double {
        guard start < end else { return 0 }
        var sum = 0.0, begin = 0
        for piece in pieces {
            if piece.end > start, begin < end, piece.end > begin { sum += piece.logprob }
            begin = piece.end
        }
        return exp(sum)
    }

    public static func == (one: ReplyConfidence, other: ReplyConfidence) -> Bool {
        one.text == other.text && one.pieces.elementsEqual(other.pieces, by: ==)
    }
}

extension ReplyConfidence {
    /// The pieces in the answer of llama-server to a question with "logprobs": true. Nil when there are
    /// none, or when they cannot be read.
    static func pieces(ofResponse data: Data) -> [Piece]? {
        struct Response: Decodable {
            struct Choice: Decodable {
                struct Logprobs: Decodable { let content: [Token] }
                let logprobs: Logprobs
            }
            let choices: [Choice]
        }
        guard let tokens = (try? JSONDecoder().decode(Response.self, from: data))?.choices.first?.logprobs.content else { return nil }
        return pieces(of: tokens)
    }

    /// One token as the server sends it. `bytes` is what it stands for; `token` is only the same thing
    /// where it is whole characters.
    struct Token: Decodable {
        let token: String?
        let bytes: [UInt8]?
        let logprob: Double
    }

    /// One character can be spread over several tokens (a rare sign, an emoji). Such tokens become one
    /// piece, as likely as all of them together. Nil when the last character is not whole.
    static func pieces(of tokens: [Token]) -> [Piece]? {
        var pieces: [Piece] = []
        var bytes: [UInt8] = [], logprob = 0.0
        for token in tokens {
            guard isALogarithm(token.logprob) else { return nil }
            bytes += token.bytes ?? Array((token.token ?? "").utf8)
            logprob += token.logprob
            guard let text = String(bytes: bytes, encoding: .utf8) else { continue }
            pieces.append(Piece(text: text, logprob: logprob))
            bytes = []
            logprob = 0
        }
        return bytes.isEmpty ? pieces : nil
    }
}
