import Foundation

/// Why a line of the debug log holds nothing of what was typed.
///
/// What the record of keys holds may be a password. So a line holds words only where they are known to stand on screen. Whether they do is
/// decided in one place (`DebugLog.hides`), and what is left of a line where they do not in another: `leaves`, which every line goes through
/// on its way into the file (`DebugLine.json`), whoever made it and whatever was put into it.
enum DebugHidden: String, Sendable {
    case unreadableTerminal = "no words: this terminal does not let other apps read what it shows"
    case unreadableField = "no words: this field does not let other apps read its text"
    case notSeen = "no words: they are not known to stand on screen"

    func leaves(of fields: DebugFields, in kind: DebugLine.Kind) -> DebugFields {
        var left: DebugFields = [:]
        left.list = fields.list.filter { kind.saysOfSomethingHidden.contains($0.name) }.map { name, value in
            // (The mark that ended a word may be a part of the password)
            if case .text(let key) = value, key.count == 1 { return (name, .text("a mark")) }
            return (name, value)
        }
        if left.list.count < fields.list.count { left.list.append(("note", .text(rawValue))) }
        return left
    }
}

extension DebugLine.Kind {
    /// All that a line may say of something hidden, besides the time and the app: what ended the word, what became of it and why. None of
    /// it is typed text, a guess at it, an answer of the model about it, or a number that tells how long it is. A field that is not named
    /// here is left out, also one that is added later.
    var saysOfSomethingHidden: Set<String> {
        switch self {
        case .word, .secondLook: ["endedBy", "done", "why"]
        case .check: ["askedFor", "done"]
        case .fix: ["by", "at", "done"]
        case .putBack: []
        case .byItself: ["done", "why"]
        case .sign: ["came", "went", "underlined", "badge", "shownMs"]
        case .start, .noCheck, .left, .end: ["why"]
        }
    }
}

extension DebugHidden {
    /// Dots, or stars, in the place of letters. (Or a number: there is nothing to put right in one.)
    static func isMasked(_ text: String) -> Bool {
        let signs = text.filter { !$0.isWhitespace }
        return signs.filter(\.isLetter).count < min(2, signs.count)
    }

    /// Whether a terminal shows the line that was typed, for certain enough to write it into a file: word for word and in one piece. (Of a long
    /// one the last twelve words, for its beginning may have gone out of sight.)
    ///
    /// The check in front of the model is content when each of the last words stands somewhere on screen, also inside a longer one. By that
    /// the first letters of a password pass for text when a file name begins with them, and its first words when they are common ones. So
    /// there have to be two words here, and a line of no more than three has to stand by itself: behind a prompt, and with nothing behind it.
    ///
    /// A terminal breaks a long line anywhere, also inside a word, and an editor in it may indent its lines and draw a frame around them.
    static func isShown(_ typed: String, on screen: String) -> Bool {
        let words = typed.split(whereSeparator: \.isWhitespace).suffix(12).map(Array.init), screen = Array(screen)
        guard words.count > 1 else { return false }
        func isPartOfAWord(_ place: Int) -> Bool { screen.indices.contains(place) && (screen[place].isLetter || screen[place].isNumber) }
        func isBlank(_ place: Int) -> Bool {
            screen.indices.contains(place) && (screen[place].isWhitespace || screen[place] == "|" || ("\u{2500}"..."\u{259F}").contains(screen[place]))
        }
        func isBlankOnTheLine(_ place: Int) -> Bool { isBlank(place) && !screen[place].isNewline }

        func end(ofTheLineFrom start: Int) -> Int? {
            var place = start
            for (number, word) in words.enumerated() {
                for (letter, character) in word.enumerated() {
                    var next = place
                    while isBlank(next) { next += 1 }
                    if letter == 0, number > 0 {
                        guard next > place else { return nil }
                        place = next
                    } else if screen[place..<next].contains(where: \.isNewline) {
                        place = next
                    }
                    guard place < screen.count, screen[place] == character else { return nil }
                    place += 1
                }
            }
            return isPartOfAWord(place) ? nil : place
        }

        return screen.indices.reversed().contains { start in
            guard screen[start] == words[0][0], !isPartOfAWord(start - 1), var end = end(ofTheLineFrom: start) else { return false }
            guard words.count <= 3 else { return true }
            var front = start - 1
            while isBlankOnTheLine(front) { front -= 1 }
            // (a word may be looked at without the mark that closed it)
            while end < screen.count, ".,?!:;".contains(screen[end]) { end += 1 }
            while isBlankOnTheLine(end) { end += 1 }
            return !isPartOfAWord(front) && (end == screen.count || screen[end].isNewline)
        }
    }
}
