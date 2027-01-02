import Foundation
@testable import WriteRightCore

/// A terminal window that exists only in a test. It answers as Terminal does on macOS 27.3 (measured on a real window): every
/// letter has a cell, the sign that ends a row has the rest of that row, and a range that goes over the end of a row is given
/// as a rectangle of the full width.
final class MadeUpTerminal: TerminalQuestions {
    /// The room of one letter. 7 by 14 is Terminal's usual size.
    let cell: CGSize

    /// The rows that are on screen, from the top down.
    var rows: [String]
    /// Rows that the terminal itself broke, because the line was longer than the window is wide: there is no line break in the
    /// text behind them.
    var runsOn: Set<Int> = []
    let columns: Int
    /// How many rows the window has room for.
    let height: Int
    /// What has scrolled away above.
    var scrolledAway = "some output from before\n"
    var cursor: NSRange?
    /// The upper left corner of the window's content, below a title bar.
    var corner = CGPoint(x: 400, y: 700)

    /// What is answered in place of the truth, for a terminal that can do less.
    var answersWholeViewForBounds = false
    var boundsReachToTheEndOfTheRow = false
    var boundsAreOffBy = CGVector.zero
    var knowsWhatIsVisible = true
    var answersNothing = false
    var secondsPerQuestion: TimeInterval = 0.0001

    private(set) var questions = 0
    private(set) var now: TimeInterval = 100

    /// - Parameter cursorBehind: the cursor stands behind the last time this is on screen.
    init(_ rows: [String], columns: Int = 80, height: Int = 24, cell: CGSize = CGSize(width: 7, height: 14), cursorBehind: String? = nil) {
        self.rows = rows
        self.columns = columns
        self.height = height
        self.cell = cell
        if let cursorBehind { putCursor(behind: cursorBehind) }
    }

    func putCursor(behind text: String) {
        let found = (shown as NSString).range(of: text, options: .backwards)
        precondition(found.location != NSNotFound, "not on screen: \(text)")
        cursor = NSRange(location: scrolledAway.utf16.count + found.location + found.length, length: 0)
    }

    private var shown: String {
        rows.enumerated().map { $1 + (runsOn.contains($0) || $0 == rows.count - 1 ? "" : "\n") }.joined()
    }

    var content: CGRect {
        let size = CGSize(width: CGFloat(columns) * cell.width, height: CGFloat(height) * cell.height)
        return CGRect(x: corner.x, y: corner.y - size.height, width: size.width, height: size.height)
    }

    /// The window around it, with a title bar of 28 points.
    var window: CGRect {
        CGRect(x: content.minX - 10, y: content.minY - 10, width: content.width + 20, height: content.height + 10 + 28)
    }

    /// Where a word stands, the last time it is in that row.
    func frame(of word: String, inRow row: Int) -> CGRect {
        let before = rows[row].range(of: word, options: .backwards).map { rows[row][..<$0.lowerBound] } ?? ""
        return CGRect(
            x: content.minX + CGFloat(width(of: before)) * cell.width,
            y: content.maxY - CGFloat(row + 1) * cell.height,
            width: CGFloat(width(of: word[...])) * cell.width,
            height: cell.height
        )
    }

    private func width(of text: Substring) -> Int { text.reduce(0) { $0 + Self.cells(of: $1) } }
    /// Chinese, Japanese and Korean letters and emoji take two cells.
    private static func cells(of letter: Character) -> Int { (letter.unicodeScalars.first?.value ?? 0) >= 0x2E80 ? 2 : 1 }

    func wait(_ seconds: TimeInterval) { now += seconds }

    // MARK: - Its answers

    private func answer<Answer>(within seconds: TimeInterval, _ answer: () -> Answer?) -> Answer? {
        questions += 1
        now += min(seconds, secondsPerQuestion)
        return answersNothing || secondsPerQuestion > seconds ? nil : answer()
    }

    func area(within seconds: TimeInterval) -> CGRect? {
        answer(within: seconds) { CGRect(x: window.minX, y: window.minY, width: window.width, height: content.height + 10) }
    }

    func length(within seconds: TimeInterval) -> Int? {
        answer(within: seconds) { (scrolledAway + shown).utf16.count }
    }

    func visibleRange(within seconds: TimeInterval) -> NSRange? {
        answer(within: seconds) {
            knowsWhatIsVisible ? NSRange(location: scrolledAway.utf16.count, length: shown.utf16.count) : nil
        }
    }

    func selection(within seconds: TimeInterval) -> NSRange? {
        answer(within: seconds) { cursor }
    }

    func text(in range: NSRange, within seconds: TimeInterval) -> String? {
        answer(within: seconds) { ((scrolledAway + shown) as NSString).substring(with: range) }
    }

    func bounds(of range: NSRange, within seconds: TimeInterval) -> CGRect? {
        answer(within: seconds) {
            if answersWholeViewForBounds { return content }
            var place = scrolledAway.utf16.count
            var found: [(row: Int, frame: CGRect)] = []
            for (number, row) in rows.enumerated() {
                let y = content.maxY - CGFloat(number + 1) * cell.height
                var x = content.minX
                func add(_ units: Int, _ width: CGFloat) {
                    if NSIntersectionRange(range, NSRange(location: place, length: units)).length > 0 {
                        found.append((number, CGRect(x: x, y: y, width: width, height: cell.height)))
                    }
                    place += units
                    x += width
                }
                for letter in row { add(letter.utf16.count, CGFloat(Self.cells(of: letter)) * cell.width) }
                if !runsOn.contains(number), number < rows.count - 1 { add(1, content.maxX - x) }
            }
            guard let first = found.first, let last = found.last else { return nil }
            let all = found.reduce(CGRect.null) { $0.union($1.frame) }
            if boundsReachToTheEndOfTheRow { return CGRect(x: all.minX, y: all.minY, width: content.maxX - all.minX, height: all.height) }
            guard first.row != last.row else { return all.offsetBy(dx: boundsAreOffBy.dx, dy: boundsAreOffBy.dy) }
            return CGRect(x: content.minX, y: all.minY, width: content.width, height: all.height)
        }
    }

    // MARK: - What the app makes of it

    func look(limit: TimeInterval = 0.030) -> TypedLineLook<MadeUpTerminal> {
        TypedLineLook(asker: self, limit: limit, clock: { self.now })
    }

    /// The line as somebody typed it, with these of its words flagged.
    func place(of line: String, flagging words: [String] = []) -> TypedLinePlace? {
        look().find(line, flagged: Self.ranges(of: words, in: line))
    }

    static func ranges(of words: [String], in line: String) -> [NSRange] {
        words.map { (line as NSString).range(of: $0, options: .backwards) }
    }

    /// The badge, with a window that has nothing but this text and a title bar.
    func badge(for place: TypedLinePlace?, titleBarIsTaken: Bool = false) -> OverlayPlacement.Result? {
        let scene = OverlayScene(
            field: nil, flagged: place?.flagged ?? [], window: window, screen: CGRect(x: 0, y: 0, width: 1600, height: 1000), line: place
        )
        return OverlayPlacement.badge(
            size: CGSize(width: 52, height: 26), scene: scene, underlinesShown: place?.flagged.isEmpty == false,
            occupancy: { frame, _ in frame.minY >= self.content.maxY && titleBarIsTaken ? .content : .free }
        )
    }
}
