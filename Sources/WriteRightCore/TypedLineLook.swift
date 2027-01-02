import Foundation

/// The questions a look asks of a terminal. The terminal answers them through Accessibility, the tests with made-up screens.
/// Each gets a time limit and is nil without an answer. Places in the text are counted in UTF-16 units, rectangles are in
/// AppKit screen coordinates.
public protocol TerminalQuestions {
    /// The part of the text view that is on screen.
    func area(within seconds: TimeInterval) -> CGRect?
    /// How many characters the terminal holds, with everything that has scrolled away.
    func length(within seconds: TimeInterval) -> Int?
    /// Which of them are on screen.
    func visibleRange(within seconds: TimeInterval) -> NSRange?
    /// Where the cursor is, or what is selected.
    func selection(within seconds: TimeInterval) -> NSRange?
    func text(in range: NSRange, within seconds: TimeInterval) -> String?
    func bounds(of range: NSRange, within seconds: TimeInterval) -> CGRect?
}

/// Finds out where the line that is typed in a terminal stands: its flagged words, for the underlines, and what is written
/// around it, for the badge.
///
/// It is for a line the terminal has been seen to show (`KeystrokeBuffer.isTypedTextEchoed`), never for one that may be a
/// password, and the caller sees to that. Everything else is found out from the terminal's own answers and nothing is guessed:
/// a terminal that does not say where a character is, or says something that cannot be, gets no underline.
///
/// One look asks for about 30 ms in all at the most.
public final class TypedLineLook<Asker: TerminalQuestions> {
    /// The longest stretch of the screen that is read: as much as before a line is corrected.
    static var longestText: Int { 6000 }
    /// Rows of the line or near it that are measured. A line of more is none that anybody has in view.
    static var mostRows: Int { 24 }

    private let asker: Asker
    private let clock: () -> TimeInterval
    private let budget: ProbeBudget
    public private(set) var questions = 0
    /// False once a question was not answered in time: what was not found then may be there all the same.
    public private(set) var isAnswered = true

    public init(asker: Asker, limit: TimeInterval = 0.030, clock: @escaping () -> TimeInterval) {
        self.asker = asker
        self.clock = clock
        self.budget = ProbeBudget(startedAt: clock(), limit: limit)
    }

    private func ask<Answer>(_ question: (TimeInterval) -> Answer?) -> Answer? {
        let now = clock()
        var answer: Answer?
        if !budget.isSpent(at: now) {
            questions += 1
            answer = question(budget.callTimeout(at: now))
        }
        if answer == nil { isAnswered = false }
        return answer
    }

    /// What is on screen now. Of a terminal that does not say what that is, the last stretch of its text.
    public func read() -> TerminalText? {
        let shown: NSRange
        let visible = ask(asker.visibleRange)
        if let visible, visible.location >= 0, visible.length > 0 {
            shown = visible
        } else {
            guard let length = ask(asker.length), length > 0 else { return nil }
            shown = NSRange(location: 0, length: length)
        }
        let length = min(shown.length, Self.longestText)
        let wanted = NSRange(location: shown.location + shown.length - length, length: length)
        guard let text = ask({ asker.text(in: wanted, within: $0) }), !text.isEmpty else { return nil }
        let selection = ask(asker.selection)
        return TerminalText(
            text: text,
            start: wanted.location,
            cursor: selection.flatMap { $0.length == 0 && $0.location >= 0 ? $0.location : nil },
            beginsAtTheTop: visible != nil && length == shown.length
        )
    }

    /// - Parameters:
    ///   - line: the line as it was typed, without spaces at its ends.
    ///   - flagged: the words to underline, as places in `line`.
    ///   - screen: what is on screen, when that was read just now.
    /// - Returns: nil when the line is not found for certain, or the terminal does not say where all of it is.
    public func find(_ line: String, flagged: [NSRange], in screen: TerminalText? = nil) -> TypedLinePlace? {
        guard let text = screen ?? read() else { return nil }
        let shown = ScreenLetters(text)
        guard let match = TypedLineSearch.find(line, in: shown, cursor: text.cursor),
              let area = OverlayScene.usable(ask(asker.area), least: 40),
              let rows = rows(of: match, on: shown), let first = rows.first, let last = rows.last,
              rows.allSatisfy({ area.insetBy(dx: -2, dy: -2).contains($0.frame) }),
              zip(rows, rows.dropFirst()).allSatisfy({ $0.frame.midY > $1.frame.midY })
        else { return nil }

        var words: [CGRect] = []
        for range in flagged {
            guard let pieces = pieces(of: range, in: line, match: match, rows: rows, on: shown), !pieces.isEmpty else { return nil }
            words += pieces
        }
        return TypedLinePlace(
            flagged: words,
            rows: rows.map(\.frame),
            written: ground(around: first, last, on: shown, area: area, beginsAtTheTop: text.beginsAtTheTop),
            start: shown.place(of: first.letters.lowerBound),
            cursorRoom: CGFloat(1 + Self.blanks(behind: last.letters.upperBound, on: shown, cursor: text.cursor)) * last.cell
        )
    }

    /// The spaces between the line and the cursor. At least the one that ended the last word, and that one alone where the cursor
    /// is not behind the line: some programs draw a cursor of their own there, and the terminal says it is somewhere else.
    private static func blanks(behind end: Int, on screen: ScreenLetters, cursor: Int?) -> Int {
        guard let cursor else { return 1 }
        var count = 0
        while screen.isBlank(at: end + count), screen.place(of: end + count) < cursor { count += 1 }
        return screen.place(of: end + count) == cursor ? max(1, count) : 1
    }

    /// Where the letter that begins there is. For a look that only wants to know whether anything has moved.
    func frame(ofLetterAt place: Int) -> CGRect? {
        ask { asker.bounds(of: NSRange(location: place, length: 1), within: $0) }
    }

    // MARK: - Rows

    /// Letters that stand in one row, and where.
    private struct Row {
        let letters: Range<Int>
        let frame: CGRect
        /// The width of a letter: of the wider one of the two at its ends.
        let cell: CGFloat
    }

    /// One letter. Nil when the answer cannot be the place of a letter: a terminal may answer with its whole text view.
    private func cell(_ index: Int, on screen: ScreenLetters) -> CGRect? {
        let range = screen.range(of: index)
        guard let frame = OverlayScene.usable(ask { asker.bounds(of: range, within: $0) }, least: 1),
              frame.height >= 5, frame.height <= UnderlineGeometry.tallestLine * 1.5,
              frame.width <= 1.8 * frame.height
        else { return nil }
        return frame
    }

    private func isLevel(_ first: CGRect, _ second: CGRect) -> Bool {
        abs(first.midY - second.midY) < first.height / 2
    }

    /// The rows a stretch of text without a line break takes. A range that goes over the end of a row is answered with a
    /// rectangle of the full width, so only single letters are asked about: the first, the last, and where they are not in the
    /// same row, some in between to find the one that ends it.
    private func rows(of letters: Range<Int>, on screen: ScreenLetters) -> [Row]? {
        var found: [Row] = []
        var rest = letters
        while !rest.isEmpty {
            guard found.count < Self.mostRows, let first = cell(rest.lowerBound, on: screen),
                  let last = cell(rest.upperBound - 1, on: screen)
            else { return nil }
            var end = (index: rest.upperBound - 1, cell: last)
            if !isLevel(first, last) {
                var next = end.index
                end = (rest.lowerBound, first)
                while next - end.index > 1 {
                    let middle = (next + end.index) / 2
                    guard let between = cell(middle, on: screen) else { return nil }
                    if isLevel(first, between) { end = (middle, between) } else { next = middle }
                }
            }
            // Letters stand side by side. A terminal that gives the same place for all of them does not know it.
            let steps = CGFloat(end.index - rest.lowerBound)
            let width = end.cell.minX - first.minX
            guard width >= steps * 0.25 * first.height, width <= steps * 1.8 * first.height else { return nil }
            found.append(Row(letters: rest.lowerBound..<end.index + 1, frame: first.union(end.cell), cell: max(first.width, end.cell.width)))
            rest = end.index + 1..<rest.upperBound
        }
        return found
    }

    private func rows(of match: TypedLineSearch.Match, on screen: ScreenLetters) -> [Row]? {
        var found: [Row] = []
        var run: Range<Int>?
        func finish() -> Bool {
            guard let letters = run else { return true }
            run = nil
            guard let rows = rows(of: letters, on: screen) else { return false }
            found += rows
            return found.count <= Self.mostRows
        }
        for index in match.compactMap({ $0 }) {
            if let letters = run, letters.upperBound == index {
                run = letters.lowerBound..<index + 1
            } else {
                guard finish() else { return nil }
                run = index..<index + 1
            }
        }
        return finish() ? found : nil
    }

    /// The pieces of one flagged word, one for each row it stands in.
    private func pieces(
        of range: NSRange, in line: String, match: TypedLineSearch.Match, rows: [Row], on screen: ScreenLetters
    ) -> [CGRect]? {
        var place = 0
        var letters: [Int] = []
        for (letter, index) in zip(line, match) {
            defer { place += letter.utf16.count }
            if let index, NSLocationInRange(place, range), !ScreenLetters.isBlank(letter) { letters.append(index) }
        }
        var pieces: [CGRect] = []
        for row in rows {
            let here = letters.filter(row.letters.contains)
            guard let from = here.first, let to = here.last else { continue }
            guard let first = cell(from, on: screen), let last = cell(to, on: screen),
                  isLevel(first, row.frame), isLevel(last, row.frame)
            else { return nil }
            pieces.append(first.union(last))
        }
        return pieces
    }

    // MARK: - What is written around the line

    /// What is drawn through the middle of a row: the upper and the lower edge of a box, a rule.
    private static var rules: Set<Character> { ["─", "━", "═", "╌", "╍", "┄", "┅", "┈", "┉"] }
    /// Words closer together than this are looked at as one: nothing would fit between them.
    private static var narrowGap: Int { 4 }

    /// The rows from a little above the line to a little below it: enough for a badge on either side.
    private func ground(around first: Row, _ last: Row, on screen: ScreenLetters, area: CGRect, beginsAtTheTop: Bool) -> WrittenGround? {
        let height = first.frame.height
        let near = max(2, min(5, Int((36 / height).rounded(.up)))) + OverlayPlacement.rowsPassedOver
        let widest = Int(area.width / (height * 0.3))

        var ink: [CGRect] = []
        func look(at letters: Range<Int>) -> Bool {
            for run in Self.runs(in: letters, on: screen) {
                guard let rows = rows(of: run.letters, on: screen) else { return false }
                ink += rows.map { run.isRule ? CGRect(x: $0.frame.minX, y: $0.frame.midY - 1, width: $0.frame.width, height: 2) : $0.frame }
            }
            return true
        }

        // The rows of the line itself, with the prompt in front of it and everything behind it.
        var above = first.letters.lowerBound
        while above > 0, !screen.endsRow(at: above - 1) { above -= 1 }
        var below = last.letters.upperBound
        while below < screen.letters.count, !screen.endsRow(at: below) { below += 1 }
        guard look(at: above..<below) else { return nil }

        // One line of text takes one row or more, so as many rows on either side are known as lines were looked at.
        var rowsAbove = 0
        while above > 0, rowsAbove < near {
            let end = above - 1
            var start = end
            while start > 0, !screen.endsRow(at: start - 1) { start -= 1 }
            if start == 0, !beginsAtTheTop { break } // may be the rest of a row
            guard look(at: max(start, end - widest * near)..<end) else { return nil }
            above = start
            rowsAbove += 1
        }
        var rowsBelow = 0
        while below < screen.letters.count, rowsBelow < near {
            let start = below + 1
            var end = start
            while end < screen.letters.count, !screen.endsRow(at: end) { end += 1 }
            guard look(at: start..<min(end, start + widest * near)) else { return nil }
            below = end
            rowsBelow += 1
        }
        let top = above == 0 && beginsAtTheTop ? area.maxY : min(area.maxY, first.frame.maxY + CGFloat(rowsAbove) * height)
        let bottom = below >= screen.letters.count ? area.minY : max(area.minY, last.frame.minY - CGFloat(rowsBelow) * height)
        return WrittenGround(area: CGRect(x: area.minX, y: bottom, width: area.width, height: top - bottom), ink: ink)
    }

    /// Splits text into pieces of what is written, leaving out the wide gaps between them, and rules from words.
    private static func runs(in letters: Range<Int>, on screen: ScreenLetters) -> [(letters: Range<Int>, isRule: Bool)] {
        var runs: [(letters: Range<Int>, isRule: Bool)] = []
        for index in letters where !screen.isBlank(at: index) && !screen.endsRow(at: index) {
            let isRule = rules.contains(screen.letters[index])
            if let last = runs.last, last.isRule == isRule, index - last.letters.upperBound < (isRule ? 1 : narrowGap),
               !screen.letters[last.letters.upperBound..<index].contains(where: \.isNewline)
            {
                runs[runs.count - 1].letters = last.letters.lowerBound..<index + 1
            } else {
                runs.append((index..<index + 1, isRule))
            }
        }
        return runs
    }
}
