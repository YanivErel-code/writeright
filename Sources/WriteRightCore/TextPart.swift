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
    /// False for code between two fences (```), which is not for a proofreader.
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
        return parts
    }

    private static func goesOn(_ text: String, in next: String, gap: String) -> Bool {
        let above = text.split(whereSeparator: \.isNewline).last ?? ""
        return gap.filter(\.isNewline).count == 1 && above.count >= narrowestWrap
            && !(above.last.map { ".!?:;\u{2026}".contains($0) } ?? true) && next.first?.isLowercase == true
    }
}
