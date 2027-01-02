import Foundation

/// The text a terminal has on screen, as the terminal tells it. Places are counted in UTF-16 units from the beginning of all
/// its text, as Accessibility counts them.
public struct TerminalText: Equatable, Sendable {
    public let text: String
    /// Where `text` begins in all the text of the terminal.
    public let start: Int
    /// Where the cursor stands. Nil when it is not told, and while something is selected.
    public let cursor: Int?
    /// True when `text` begins in the top row of the window: nothing on screen was left out above it.
    public let beginsAtTheTop: Bool

    public init(text: String, start: Int, cursor: Int?, beginsAtTheTop: Bool) {
        self.text = text
        self.start = start
        self.cursor = cursor
        self.beginsAtTheTop = beginsAtTheTop
    }
}

/// The same text letter by letter, each with its place. A letter can be longer than one unit (an emoji).
struct ScreenLetters {
    let letters: [Character]
    /// Where each letter begins, and where the last one ends.
    private let places: [Int]

    init(_ screen: TerminalText) {
        letters = Array(screen.text)
        var place = screen.start
        var places = [place]
        places.reserveCapacity(letters.count + 1)
        for letter in letters {
            place += letter.utf16.count
            places.append(place)
        }
        self.places = places
    }

    func range(of index: Int) -> NSRange {
        NSRange(location: places[index], length: places[index + 1] - places[index])
    }

    func place(of index: Int) -> Int { places[index] }

    /// True when the letter there is a space. Programs also put a space that does not break behind their prompt sign.
    func isBlank(at index: Int) -> Bool { letters.indices.contains(index) && Self.isBlank(letters[index]) }
    func endsRow(at index: Int) -> Bool { letters.indices.contains(index) && letters[index].isNewline }

    func skippingBlanks(from index: Int) -> Int {
        var index = index
        while isBlank(at: index) { index += 1 }
        return index
    }

    static func isBlank(_ letter: Character) -> Bool { letter.isWhitespace && !letter.isNewline }
}

/// Finds the line somebody typed in what a terminal shows.
///
/// WriteRight knows the line from the keys. On screen it can stand in pieces: a program breaks it over several rows and begins
/// each with a border or with spaces, and the space at which it was broken is gone. What is found has to be every letter of the
/// line, in its order, with nothing between two of them but such a break. Anything less is no match: a red line under a word
/// that is not the one meant is worse than none.
enum TypedLineSearch {
    /// Where the letters of the line are: for each letter its index on screen, nil for a space that a row's end swallowed.
    typealias Match = [Int?]

    /// Signs that stand at the left and the right edge of a box.
    private static let borders: Set<Character> = ["│", "┃", "║", "|", "▏", "▕", "▌", "▐", "╎", "┆", "┊"]
    /// A line found away from the cursor has to have as many letters. A short one is on many a screen twice.
    static let leastLettersAwayFromTheCursor = 8

    /// - Returns: nil when it is not there, and when it is there more than once and the cursor does not say which one is meant.
    static func find(_ typed: String, in screen: ScreenLetters, cursor: Int?) -> Match? {
        let line = Array(typed)
        guard let first = line.first, let last = line.last, !ScreenLetters.isBlank(first), !ScreenLetters.isBlank(last) else { return nil }

        var elsewhere: [Match] = []
        for start in screen.letters.indices where screen.letters[start] == first {
            guard let (match, end) = follow(line, from: start, on: screen) else { continue }
            if let cursor, onlyBlanksLie(between: end, and: cursor, on: screen) { return match }
            if standsAlone(from: start, to: end, on: screen) { elsewhere.append(match) }
        }
        // The cursor is not on this part of the text: the person has scrolled, and what is in view now is older.
        if let cursor, let end = screen.letters.indices.last.map({ screen.place(of: $0 + 1) }), !(screen.place(of: 0)...end).contains(cursor) {
            return nil
        }
        // A program that draws its own input box may leave the cursor somewhere else.
        guard elsewhere.count == 1, line.count(where: { !ScreenLetters.isBlank($0) }) >= leastLettersAwayFromTheCursor else { return nil }
        return elsewhere[0]
    }

    private static func follow(_ line: [Character], from start: Int, on screen: ScreenLetters) -> (match: Match, end: Int)? {
        var match: Match = []
        match.reserveCapacity(line.count)
        var here = start
        var index = 0
        while index < line.count {
            if ScreenLetters.isBlank(line[index]) {
                guard let next = line[index...].firstIndex(where: { !ScreenLetters.isBlank($0) }) else { return nil }
                let behind = screen.skippingBlanks(from: here)
                if behind - here == next - index, screen.letters.indices.contains(behind), screen.letters[behind] == line[next] {
                    match += (here..<behind).map { $0 }
                    here = behind
                } else if let below = nextRow(from: here, on: screen) {
                    match += Array(repeating: nil, count: next - index)
                    here = below
                } else {
                    return nil
                }
                index = next
                continue
            }
            if screen.letters.indices.contains(here), screen.letters[here] == line[index] {
                match.append(here)
            } else if let below = nextRow(from: here, on: screen), screen.letters[below] == line[index] {
                match.append(below)
                here = below
            } else {
                return nil
            }
            here += 1
            index += 1
        }
        return (match, here)
    }

    /// The first letter of the next row, when nothing but spaces and the border of a box is left in this one.
    private static func nextRow(from index: Int, on screen: ScreenLetters) -> Int? {
        var index = skippingABorder(from: index, on: screen)
        guard screen.endsRow(at: index) else { return nil }
        index = skippingABorder(from: index + 1, on: screen)
        guard screen.letters.indices.contains(index), !screen.endsRow(at: index) else { return nil }
        return index
    }

    private static func skippingABorder(from index: Int, on screen: ScreenLetters) -> Int {
        let index = screen.skippingBlanks(from: index)
        guard screen.letters.indices.contains(index), borders.contains(screen.letters[index]) else { return index }
        return screen.skippingBlanks(from: index + 1)
    }

    private static func onlyBlanksLie(between end: Int, and cursor: Int, on screen: ScreenLetters) -> Bool {
        guard screen.place(of: end) <= cursor else { return false }
        var index = end
        while index < screen.letters.count, screen.place(of: index) < cursor {
            guard screen.isBlank(at: index) else { return false }
            index += 1
        }
        return true
    }

    /// False for a line that is only part of a longer word or begins in one.
    private static func standsAlone(from start: Int, to end: Int, on screen: ScreenLetters) -> Bool {
        func isInAWord(_ index: Int) -> Bool {
            guard screen.letters.indices.contains(index) else { return false }
            return screen.letters[index].isLetter || screen.letters[index].isNumber
        }
        return !isInAWord(start - 1) && !isInAWord(end)
    }
}
