import Foundation

/// A part of a text that a model is asked about by itself: a paragraph, an item of a list, a line of code.
///
/// A line break ends a part, but not where a line only goes on in the next one: in a mail that was wrapped at a
/// certain width, half a sentence would be all the model sees.
struct TextPart: Equatable, Sendable {
    /// The line breaks and the other white space in front of it.
    let gap: String
    /// Without white space around it.
    let text: String
    /// False for code between two fences (```) and for sentences in another script, which are not for a proofreader of English.
    let isToRead: Bool

    /// No mail is wrapped at less.
    private static let narrowestWrap = 50

    /// Together with their gaps they are `text`, but for white space at its end.
    static func parts(of text: String) -> [TextPart] {
        var parts: [TextPart] = []
        var gap = "", isCode = false
        for line in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            // (the line break in front of it: every line but the first has one)
            if line.startIndex > text.startIndex { gap.append(text[text.index(before: line.startIndex)]) }
            guard let first = line.firstIndex(where: { !$0.isWhitespace }), let last = line.lastIndex(where: { !$0.isWhitespace }) else {
                gap += line
                continue
            }
            gap += line[..<first]
            let words = String(line[first...last])
            let isFence = words.components(separatedBy: "```").count % 2 == 0
            let isToRead = !isCode && !isFence
            if isFence { isCode.toggle() }
            if let above = parts.last, above.isToRead, isToRead, goesOn(above.text, in: words, gap: gap) {
                parts[parts.count - 1] = TextPart(gap: above.gap, text: above.text + gap + words, isToRead: true)
            } else {
                parts.append(TextPart(gap: gap, text: words, isToRead: isToRead))
            }
            gap = String(line[line.index(after: last)...])
        }
        return parts.flatMap { $0.isToRead && $0.text.contains(where: isOfAnotherScript) ? $0.withOtherScriptsByThemselves : [$0] }
    }

    /// "Meet me at nine. До завтра! Bring the kee." as three parts, the one in the middle not to read. The models know English:
    /// what they write for a sentence in Hebrew, Russian or Japanese is never of any use, often has no end, and then costs the English
    /// sentences around it their corrections too. A single word of such a script stays in its sentence.
    private var withOtherScriptsByThemselves: [TextPart] {
        var parts: [TextPart] = []
        var gap = gap, rest = text[...]
        while let first = rest.firstIndex(where: { !$0.isWhitespace }) {
            gap += rest[..<first]
            let end = Self.endOfTheSentence(in: rest[first...]), sentence = String(rest[first..<end])
            let letters = sentence.filter(\.isLetter), others = letters.filter(Self.isOfAnotherScript)
            let isToRead = others.count * 2 <= letters.count
            if let before = parts.last, before.isToRead == isToRead {
                parts[parts.count - 1] = TextPart(gap: before.gap, text: before.text + gap + sentence, isToRead: isToRead)
            } else {
                parts.append(TextPart(gap: gap, text: sentence, isToRead: isToRead))
            }
            gap = ""
            rest = rest[end...]
        }
        return parts
    }

    /// Behind the first ".", "!" or "?" with white space behind it, and the marks that close with it. Other scripts have marks of their
    /// own for that (Arabic, Urdu, Hindi), and Chinese and Japanese no white space behind theirs.
    private static func endOfTheSentence(in text: Substring) -> String.Index {
        var place = text.startIndex
        while place < text.endIndex {
            let mark = text[place]
            place = text.index(after: place)
            guard ".!?\u{2026}\u{61F}\u{6D4}\u{964}\u{3002}\u{FF01}\u{FF1F}".contains(mark) else { continue }
            while place < text.endIndex, text[place].isPunctuation { place = text.index(after: place) }
            if place == text.endIndex || text[place].isWhitespace || "\u{3002}\u{FF01}\u{FF1F}".contains(mark) { return place }
        }
        return place
    }

    /// A letter that is not of the Latin alphabet, accents and all its additions included.
    static func isOfAnotherScript(_ character: Character) -> Bool {
        guard character.isLetter, let value = character.unicodeScalars.first?.value, value >= 0x370 else { return false }
        // Sounds and letters with two accents; letters as signs (numbers, units); more Latin ones; ligatures; letters drawn as bold or in italics
        return ![0x1D00...0x1EFF, 0x2071...0x218F, 0x2C60...0x2C7F, 0xA720...0xA7FF, 0xAB30...0xAB6F, 0xFB00...0xFB06, 0xFF21...0xFF5A, 0x1D400...0x1D7FF]
            .contains { $0.contains(value) }
    }

    private static func goesOn(_ text: String, in next: String, gap: String) -> Bool {
        let above = text.split(whereSeparator: \.isNewline).last ?? ""
        return gap.filter(\.isNewline).count == 1 && above.count >= narrowestWrap
            && !(above.last.map { ".!?:;\u{2026}".contains($0) } ?? true) && next.first?.isLowercase == true
    }
}
