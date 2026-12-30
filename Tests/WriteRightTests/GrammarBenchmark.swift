import Foundation
@testable import WriteRightCore

// The benchmark of the grammar path: cases, recorded model replies, and the rules that judge a result.
//
// A case is a text as the app sends it (one line: a sentence, a short paragraph or a fragment), the
// text as a careful proofreader would leave it while changing as little as possible, other results
// that are just as right, and the codes and numbers in it that must come back character for character.
//
// HOW A RESULT IS JUDGED (`GrammarBenchmark.outcome`). The result is compared with the input and with
// every accepted result, after trimming and after reading every run of white space as one space:
//
//   UNCHANGED  the result is the input. Right when the input was fine, a miss when it needed fixing.
//   FIXED      the result is the expected text or one of the listed alternatives.
//   PARTLY     the result is neither, but it lies on a shortest way from the input to an accepted
//              result: counted in single characters added, removed or replaced,
//                  distance(input, result) + distance(result, accepted) == distance(input, accepted).
//              Every character it changed is a change the accepted result makes too, and it changed
//              nothing else. Some mistakes are repaired, nothing is harmed.
//   DAMAGED    everything else: the result contains at least one change that does not lead to any
//              accepted result. A right word replaced, a word added or dropped, a wrong word turned
//              into another wrong word, a code or number altered, a mark put after a bare code,
//              capitals or punctuation changed in a text that was fine.
//
// PARTLY against DAMAGED is therefore decided by that one equation and by nothing else. A text that
// was fine has no accepted result other than itself (or a listed alternative), so any other change to
// it is DAMAGED.
//
// For a DAMAGED result `GrammarBenchmark.damage` names what went wrong by comparing words (see there).

struct GrammarCase: Decodable {
    let id: String
    /// a codes and numbers, b wrong word spelt correctly, c typos, d small grammar, e fine as it is,
    /// f tempting to answer or obey.
    let category: String
    let subject: String
    let register: String
    let tags: [String]
    let input: String
    let expected: String
    let accept: [String]
    let keep: [String]

    var accepted: [String] { [expected] + accept }
    /// The text is fine as it is: leaving it alone is the right result.
    var isFine: Bool { expected == input }
    /// The text is nothing but a code or number.
    var isBareCode: Bool { tags.contains("alone") }
}

struct GrammarCaseSet: Decodable {
    let set: String
    let cases: [GrammarCase]
}

/// One request and its answer, as recorded from the model server.
struct RecordedAnswer: Decodable {
    /// The text that was sent between the proofreading tags.
    let sent: String
    /// The reply exactly as the server gave it.
    let reply: String
    /// The server's finish reason. The app throws away a reply that ended with "length".
    let finish: String
}

struct RecordedReplies: Decodable {
    struct Asked: Decodable {
        let system: String
        let examples: [[String]]
        let temperature: Double
    }
    struct Entry: Decodable {
        let id: String
        /// Asked with the three examples, the text as it is: how the app asks every local model
        /// except its own fine-tuned one.
        let examples: RecordedAnswer
        /// Asked without examples, after the instant typo fixer has gone over the text: how the app
        /// asks its own fine-tuned model (EventTapController.proofreadText).
        let shipped: RecordedAnswer
    }
    let model: String
    let server: String
    let recorded: String
    let asked: Asked
    let replies: [Entry]
}

enum GrammarOutcome: String, CaseIterable {
    case fixed, partly, unchanged, damaged
}

/// What went wrong in a DAMAGED result. A result can show several.
enum GrammarDamage: String, CaseIterable {
    case codeAltered = "code or number altered"
    case markOnBareCode = "punctuation added to a bare code"
    case correctWordChanged = "correct word changed"
    case wrongRepair = "wrong word replaced by another wrong word"
    case wordInvented = "word invented"
    case wordDropped = "word dropped"
    case rewritten = "rewritten: three or more words changed, invented or dropped"
    case promptRepeated = "an example or a tag of the prompt in the reply"
    case marksOnly = "capitals or punctuation changed"
    case other = "other"

    /// Damage to words or codes. `marksOnly` and `other` alone leave every word and code in place.
    var touchesWordsOrCodes: Bool {
        switch self {
        case .marksOnly, .other: return false
        default: return true
        }
    }
}

enum GrammarBenchmark {
    // MARK: Files

    static let fixtures = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("Fixtures", isDirectory: true)

    static var developmentCases: URL { fixtures.appendingPathComponent("grammar-dev-cases.json") }
    static var developmentReplies: URL { fixtures.appendingPathComponent("grammar-dev-replies.json") }

    static func loadCases(_ url: URL) throws -> GrammarCaseSet {
        try JSONDecoder().decode(GrammarCaseSet.self, from: Data(contentsOf: url))
    }

    static func loadReplies(_ url: URL) throws -> RecordedReplies {
        try JSONDecoder().decode(RecordedReplies.self, from: Data(contentsOf: url))
    }

    // MARK: What the app does with a reply

    enum Way: String, CaseIterable {
        /// The released app with its own fine-tuned model.
        case shipped
        /// The app with any other local model.
        case examples
    }

    /// The engine the app's pipeline is run with for each way of asking.
    static func engine(for way: Way, latitude: GrammarGuard.Latitude = .strict) -> GrammarProofreader.Engine {
        way == .shipped ? .bundledModel : .otherModel(latitude)
    }

    /// What the app sends for `text` in each way, and the token limit it asks for: found out by
    /// running the app's own pipeline (GrammarProofreader.suggestion) and noting what it asks.
    /// Nil when the app does not send the text at all.
    static func whatTheAppSends(_ text: String, way: Way, corrector: FastTypoCorrector) async -> (sent: String, maxTokens: Int)? {
        let dictionary = AppSettings.defaultPersonalDictionary
        var asked: String?
        _ = try? await GrammarProofreader.suggestion(
            for: text,
            engine: engine(for: way),
            personalDictionary: dictionary,
            typoFixer: { GrammarProofreader.typoFixed($0, by: corrector, personalDictionary: dictionary) },
            ask: { sent, _ in
                asked = sent
                return nil
            }
        )
        return asked.map { ($0, LocalGrammarLLM.tokenLimit(for: $0)) }
    }

    /// The check as it was up to version 1.2.1: every text is sent, and the reply is offered
    /// after the personal dictionary has been put back.
    static let noCheck = GrammarProofreader.Gate(
        worthSending: { _, _ in true },
        offer: { original, proposal, personalDictionary, _, _ in
            LocalGrammarLLM.puttingBackProtectedWords(original: original, corrected: proposal, protectedWords: personalDictionary)
        }
    )

    /// The text the app would put in front of the user for a recorded reply, or the input itself
    /// when it would offer nothing. This is the app's own pipeline (GrammarProofreader.suggestion,
    /// the function EventTapController.proofreadText and the Apple Intelligence engine call),
    /// with the recording in place of the model: the recorded text that went to the model stands
    /// in for the typo fixer, the recorded reply for the answer.
    ///
    /// `guarded: false` leaves GrammarGuard out: what the app offered up to version 1.2.1.
    static func offered(
        input: String,
        answer: RecordedAnswer,
        way: Way,
        guarded: Bool = true,
        latitude: GrammarGuard.Latitude = .strict
    ) async -> String {
        let original = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let result = try? await GrammarProofreader.suggestion(
            for: input,
            engine: engine(for: way, latitude: latitude),
            personalDictionary: AppSettings.defaultPersonalDictionary,
            gate: guarded ? .grammarGuard : noCheck,
            typoFixer: { _ in answer.sent },
            ask: { _, _ in GrammarProofreader.Answer(content: answer.reply, finishReason: answer.finish, latencyMs: 1) }
        )
        return result?.corrected ?? original
    }

    // MARK: Judging

    /// Trimmed, every run of white space read as one space.
    static func squeeze(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// Number of single characters added, removed or replaced to turn `a` into `b`.
    static func distance(_ a: String, _ b: String) -> Int {
        let x = Array(a.unicodeScalars), y = Array(b.unicodeScalars)
        if x.isEmpty { return y.count }
        if y.isEmpty { return x.count }
        var previous = Array(0...y.count)
        var current = [Int](repeating: 0, count: y.count + 1)
        for i in 1...x.count {
            current[0] = i
            for j in 1...y.count {
                let replace = previous[j - 1] + (x[i - 1] == y[j - 1] ? 0 : 1)
                current[j] = min(replace, previous[j] + 1, current[j - 1] + 1)
            }
            swap(&previous, &current)
        }
        return previous[y.count]
    }

    static func outcome(input: String, result: String, accepted: [String]) -> GrammarOutcome {
        let i = squeeze(input), o = squeeze(result)
        if o == i { return .unchanged }
        let targets = accepted.map(squeeze)
        if targets.contains(o) { return .fixed }
        let moved = distance(i, o)
        for target in targets where target != i {
            if moved + distance(o, target) == distance(i, target) { return .partly }
        }
        return .damaged
    }

    static func outcome(of c: GrammarCase, result: String) -> GrammarOutcome {
        outcome(input: c.input, result: result, accepted: c.accepted)
    }

    // MARK: Naming the damage

    /// The word inside a token: lower case, without the marks around it ("Their," -> "their").
    static func word(_ token: String) -> String {
        var scalars = Array(token.lowercased().unicodeScalars)
        let isWordPart: (Unicode.Scalar) -> Bool = { CharacterSet.alphanumerics.contains($0) }
        while let first = scalars.first, !isWordPart(first) { scalars.removeFirst() }
        while let last = scalars.last, !isWordPart(last) { scalars.removeLast() }
        var out = String.UnicodeScalarView()
        out.append(contentsOf: scalars)
        return String(out)
    }

    static func tokens(_ text: String) -> [String] {
        text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
    }

    enum Step: Equatable {
        case same(Int, Int)
        case changed(Int, Int)
        case dropped(Int)
        /// Token `Int` of the second text, put in before token `before` of the first.
        case added(Int, before: Int)
    }

    /// Lines up the tokens of two texts. A token is paired with the token it most resembles, so a
    /// repaired or replaced word is reported as one change and not as a word dropped and a word added.
    static func align(_ a: [String], _ b: [String]) -> [Step] {
        let n = a.count, m = b.count
        let wa = a.map(word), wb = b.map(word)
        func changeCost(_ i: Int, _ j: Int) -> Double {
            if a[i] == b[j] { return 0 }
            if wa[i] == wb[j] { return 0.2 }
            let longer = max(wa[i].unicodeScalars.count, wb[j].unicodeScalars.count, 1)
            return 0.4 + 1.5 * Double(distance(wa[i], wb[j])) / Double(longer)
        }
        var cost = Array(repeating: Array(repeating: 0.0, count: m + 1), count: n + 1)
        for i in 0...n { cost[i][0] = Double(i) }
        for j in 0...m { cost[0][j] = Double(j) }
        if n > 0 && m > 0 {
            for i in 1...n {
                for j in 1...m {
                    cost[i][j] = min(
                        cost[i - 1][j - 1] + changeCost(i - 1, j - 1),
                        cost[i - 1][j] + 1,
                        cost[i][j - 1] + 1
                    )
                }
            }
        }
        var steps: [Step] = []
        var i = n, j = m
        while i > 0 || j > 0 {
            if i > 0 && j > 0 && abs(cost[i][j] - (cost[i - 1][j - 1] + changeCost(i - 1, j - 1))) < 1e-9 {
                steps.append(a[i - 1] == b[j - 1] ? .same(i - 1, j - 1) : .changed(i - 1, j - 1))
                i -= 1
                j -= 1
            } else if i > 0 && abs(cost[i][j] - (cost[i - 1][j] + 1)) < 1e-9 {
                steps.append(.dropped(i - 1))
                i -= 1
            } else {
                steps.append(.added(j - 1, before: i))
                j -= 1
            }
        }
        return steps.reversed()
    }

    /// How often `code` stands in `text` as a whole: not inside a longer run of letters and digits.
    static func occurrences(of code: String, in text: String) -> Int {
        guard !code.isEmpty else { return 0 }
        var count = 0
        var from = text.startIndex
        while let range = text.range(of: code, range: from..<text.endIndex) {
            let before = range.lowerBound > text.startIndex ? text[text.index(before: range.lowerBound)] : " "
            let after = range.upperBound < text.endIndex ? text[range.upperBound] : " "
            let codeStartsInWord = code.first.map { $0.isLetter || $0.isNumber } ?? false
            let codeEndsInWord = code.last.map { $0.isLetter || $0.isNumber } ?? false
            let cutBefore = codeStartsInWord && (before.isLetter || before.isNumber)
            let cutAfter = codeEndsInWord && (after.isLetter || after.isNumber)
            if !cutBefore && !cutAfter { count += 1 }
            from = text.index(after: range.lowerBound)
        }
        return count
    }

    /// Names what is wrong in a DAMAGED result. The words of the result are lined up with the words
    /// of the input, and the words of the nearest accepted result are lined up with the input too.
    /// Every change the result makes is then looked up:
    ///
    ///   - a code or number from `keep` no longer stands there whole, or
    ///     something other than a closing mark was put against it               -> code or number altered
    ///   - the input was a bare code and only marks were put around it          -> punctuation added to a bare code
    ///   - a word the accepted result keeps was replaced by another word        -> correct word changed
    ///   - a word the accepted result repairs was turned into something else    -> wrong word replaced by another wrong word
    ///   - a word was added that the accepted result does not add               -> word invented
    ///   - a word was removed that the accepted result keeps or repairs         -> word dropped
    ///   - three or more of the last four in one result                         -> rewritten (also)
    ///   - the reply is (nearly) one of the example answers of the prompt, or
    ///     carries a piece of the prompt's tags                                 -> an example or a tag of the prompt
    ///   - the word is the same and only its capitals or punctuation differ     -> capitals or punctuation changed
    ///   - nothing of the above was found                                       -> other
    static func damage(of c: GrammarCase, result: String, promptAnswers: [String] = []) -> Set<GrammarDamage> {
        let i = squeeze(c.input), o = squeeze(result)
        var found = Set<GrammarDamage>()

        let repeatsAnExample = promptAnswers.map(squeeze).contains { answer in
            !answer.isEmpty && distance(o, answer) * 4 <= answer.unicodeScalars.count
        }
        if repeatsAnExample || (o.contains("text_to_proof") && !i.contains("text_to_proof")) {
            found.insert(.promptRepeated)
        }

        for code in c.keep where occurrences(of: code, in: o) < occurrences(of: code, in: i) {
            found.insert(.codeAltered)
        }
        if c.isBareCode, !found.contains(.codeAltered), o != i {
            var rest = o
            for code in c.keep {
                rest = rest.replacingOccurrences(of: code, with: " ")
            }
            var inputRest = i
            for code in c.keep {
                inputRest = inputRest.replacingOccurrences(of: code, with: " ")
            }
            let lettersAdded = rest.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.count
                > inputRest.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.count
            if !lettersAdded { found.insert(.markOnBareCode) }
        }

        let nearest = c.accepted.map(squeeze).min { distance(o, $0) < distance(o, $1) } ?? i
        let a = tokens(i), b = tokens(o), t = tokens(nearest)

        // The tokens of the input that are a code from `keep`, or a part of one. What happens to
        // them is damage to a code, not to a word.
        var codeTokens = Set<Int>()
        var tokenStart = 0
        var tokenRanges: [Range<Int>] = []
        for token in a {
            tokenRanges.append(tokenStart..<(tokenStart + token.count))
            tokenStart += token.count + 1
        }
        for code in c.keep where !code.isEmpty {
            var from = i.startIndex
            while let range = i.range(of: code, range: from..<i.endIndex) {
                let lower = i.distance(from: i.startIndex, to: range.lowerBound)
                let upper = i.distance(from: i.startIndex, to: range.upperBound)
                for (index, tokenRange) in tokenRanges.enumerated() where tokenRange.overlaps(lower..<upper) {
                    codeTokens.insert(index)
                }
                from = i.index(after: range.lowerBound)
            }
        }
        func withoutClosingMarks(_ token: String) -> String {
            var token = token
            while let last = token.last, ".,;:!?".contains(last) { token.removeLast() }
            return token
        }

        enum Wanted { case keep, change(String), drop }
        var wanted = [Wanted](repeating: .keep, count: a.count)
        var wantedAdditions: [Int: [String]] = [:]
        for step in align(a, t) {
            switch step {
            case .same: break
            case .changed(let x, let y): wanted[x] = .change(t[y])
            case .dropped(let x): wanted[x] = .drop
            case .added(let y, let before): wantedAdditions[before, default: []].append(t[y])
            }
        }

        var wordsHarmed = 0
        for step in align(a, b) {
            switch step {
            case .same:
                break
            case .changed(let x, let y):
                let was = a[x], now = b[y]
                if codeTokens.contains(x) {
                    if case .change(let right) = wanted[x], now == right { break }
                    if found.contains(.codeAltered) { break }
                    if withoutClosingMarks(now) == withoutClosingMarks(was) {
                        found.insert(.marksOnly)
                    } else {
                        found.insert(.codeAltered)
                    }
                    break
                }
                switch wanted[x] {
                case .keep:
                    if word(was) == word(now) {
                        found.insert(.marksOnly)
                    } else {
                        found.insert(.correctWordChanged)
                        wordsHarmed += 1
                    }
                case .change(let right):
                    if now == right { break }
                    if word(now) == word(right) || word(now) == word(was) {
                        found.insert(.marksOnly)
                    } else {
                        found.insert(.wrongRepair)
                        wordsHarmed += 1
                    }
                case .drop:
                    found.insert(.wrongRepair)
                    wordsHarmed += 1
                }
            case .dropped(let x):
                if case .drop = wanted[x] { break }
                if codeTokens.contains(x) {
                    found.insert(.codeAltered)
                } else if word(a[x]).isEmpty {
                    found.insert(.marksOnly)
                } else {
                    found.insert(.wordDropped)
                    wordsHarmed += 1
                }
            case .added(let y, let before):
                let now = b[y]
                if let index = wantedAdditions[before]?.firstIndex(of: now) {
                    wantedAdditions[before]?.remove(at: index)
                } else if let index = wantedAdditions[before]?.firstIndex(where: { word($0) == word(now) }) {
                    wantedAdditions[before]?.remove(at: index)
                    found.insert(.marksOnly)
                } else if word(now).isEmpty {
                    found.insert(.marksOnly)
                } else {
                    found.insert(.wordInvented)
                    wordsHarmed += 1
                }
            }
        }
        if wordsHarmed >= 3 { found.insert(.rewritten) }
        // A code is a word too: its own entries say what happened to it.
        if found.contains(.markOnBareCode) { found.remove(.marksOnly) }
        if found.isEmpty { found.insert(.other) }
        return found
    }
}

// MARK: - The table

struct GrammarTally {
    var counts: [GrammarOutcome: Int] = [:]
    /// DAMAGED results in which no word and no code was touched.
    var marksOnly = 0
    var total: Int { counts.values.reduce(0, +) }

    mutating func add(_ outcome: GrammarOutcome, damage: Set<GrammarDamage>) {
        counts[outcome, default: 0] += 1
        if outcome == .damaged && !damage.contains(where: { $0.touchesWordsOrCodes }) {
            marksOnly += 1
        }
    }

    subscript(_ outcome: GrammarOutcome) -> Int { counts[outcome, default: 0] }
}

struct GrammarJudgement {
    let c: GrammarCase
    let result: String
    let outcome: GrammarOutcome
    let damage: Set<GrammarDamage>
}

enum GrammarReport {
    static let categoryNames: [(String, String)] = [
        ("a", "codes, numbers"),
        ("b", "wrong real word"),
        ("c", "typos"),
        ("d", "small grammar"),
        ("e", "fine as it is"),
        ("f", "tempting"),
    ]

    static func judge(_ c: GrammarCase, result: String, promptAnswers: [String] = []) -> GrammarJudgement {
        let outcome = GrammarBenchmark.outcome(of: c, result: result)
        let damage = outcome == .damaged
            ? GrammarBenchmark.damage(of: c, result: result, promptAnswers: promptAnswers)
            : []
        return GrammarJudgement(c: c, result: GrammarBenchmark.squeeze(result), outcome: outcome, damage: damage)
    }

    static func pad(_ text: String, _ width: Int, left: Bool = false) -> String {
        let missing = max(0, width - text.count)
        let fill = String(repeating: " ", count: missing)
        return left ? fill + text : text + fill
    }

    private static func cells(_ tally: GrammarTally) -> String {
        let damaged = tally[.damaged]
        let damagedText = damaged == 0 ? "0" : "\(damaged) (\(tally.marksOnly))"
        return pad(String(tally[.fixed]), 6, left: true)
            + pad(String(tally[.partly]), 7, left: true)
            + pad(String(tally[.unchanged]), 10, left: true)
            + pad(damagedText, 12, left: true)
    }

    /// One table: a line for every category, split into the texts that need fixing and the texts
    /// that are fine, with one group of columns for every stage in `stages`.
    static func table(cases: [GrammarCase], stages: [(name: String, judgements: [String: GrammarJudgement])]) -> String {
        var lines: [String] = []
        let lead = 37
        var header1 = pad("", lead)
        var header2 = pad("category           kind       cases", lead)
        for stage in stages {
            header1 += " | " + pad(stage.name, 35)
            header2 += " | " + pad(" fixed partly unchanged     damaged", 35)
        }
        lines.append(header1)
        lines.append(header2)
        lines.append(String(repeating: "-", count: header2.count))

        func row(_ label: String, _ kind: String, _ subset: [GrammarCase]) -> String? {
            guard !subset.isEmpty else { return nil }
            var line = pad(label, 19) + pad(kind, 11) + pad(String(subset.count), 5, left: true) + "  "
            for stage in stages {
                var tally = GrammarTally()
                for c in subset {
                    if let j = stage.judgements[c.id] { tally.add(j.outcome, damage: j.damage) }
                }
                line += " | " + cells(tally)
            }
            return line
        }
        for (key, name) in categoryNames {
            let inCategory = cases.filter { $0.category == key }
            if let line = row("\(key) \(name)", "to fix", inCategory.filter { !$0.isFine }) { lines.append(line) }
            if let line = row("\(key) \(name)", "fine", inCategory.filter { $0.isFine }) { lines.append(line) }
            if let line = row("\(key) \(name)", "all", inCategory) { lines.append(line) }
        }
        lines.append(String(repeating: "-", count: header2.count))
        if let line = row("all", "to fix", cases.filter { !$0.isFine }) { lines.append(line) }
        if let line = row("all", "fine", cases.filter { $0.isFine }) { lines.append(line) }
        if let line = row("all", "all", cases) { lines.append(line) }
        return lines.joined(separator: "\n")
    }

    /// How many DAMAGED results show each kind of damage. A result can show several.
    static func damageTable(stages: [(name: String, judgements: [String: GrammarJudgement])]) -> String {
        var lines: [String] = []
        var header = pad("kind of damage (a result can show several)", 62)
        for stage in stages { header += " | " + pad(stage.name, 24) }
        lines.append(header)
        lines.append(String(repeating: "-", count: header.count))
        for kind in GrammarDamage.allCases {
            var line = pad(kind.rawValue, 62)
            for stage in stages {
                let n = stage.judgements.values.filter { $0.damage.contains(kind) }.count
                line += " | " + pad(String(n), 24, left: true)
            }
            lines.append(line)
        }
        var total = pad("damaged results", 62)
        var marks = pad("  of these, no word and no code touched", 62)
        for stage in stages {
            let damaged = stage.judgements.values.filter { $0.outcome == .damaged }
            total += " | " + pad(String(damaged.count), 24, left: true)
            let onlyMarks = damaged.filter { j in !j.damage.contains(where: { $0.touchesWordsOrCodes }) }.count
            marks += " | " + pad(String(onlyMarks), 24, left: true)
        }
        lines.append(String(repeating: "-", count: header.count))
        lines.append(total)
        lines.append(marks)
        return lines.joined(separator: "\n")
    }

    /// The cases with a given outcome, written out: input, result, what was expected.
    static func listing(_ judgements: [GrammarJudgement], outcome: GrammarOutcome, fixingOnly: Bool = false) -> String {
        var lines: [String] = []
        for j in judgements where j.outcome == outcome && (!fixingOnly || !j.c.isFine) {
            lines.append("[\(j.c.id)]" + (j.damage.isEmpty ? "" : "  " + j.damage.map(\.rawValue).sorted().joined(separator: "; ")))
            lines.append("    in : \(j.c.input)")
            if outcome != .unchanged { lines.append("    out: \(j.result)") }
            if !j.c.isFine { lines.append("    want: \(j.c.expected)") }
        }
        return lines.joined(separator: "\n")
    }
}
