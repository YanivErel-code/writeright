import Foundation

/// Small, pure calculations used when text on screen is replaced.
public enum TextEditMath {
    /// `replacement` wrapped in the leading and trailing whitespace of `original`.
    ///
    /// A selection often carries whitespace that is not part of the sentence: the newline a
    /// triple-click includes, or a space before the next word. The model sees the trimmed text, so
    /// its answer has none of it. Replacing the whole selection with the bare answer would join the
    /// paragraph to the next one.
    public static func reattachingOuterWhitespace(of original: String, to replacement: String) -> String {
        let leading = String(original.prefix(while: { $0.isWhitespace }))
        guard leading.count < original.count else { return replacement }
        let trailing = String(original.reversed().prefix(while: { $0.isWhitespace }).reversed())
        let core = replacement.trimmingCharacters(in: .whitespacesAndNewlines)
        return leading + core + trailing
    }

    /// Where the caret belongs (UTF-16 offset) after a text view's contents change from `old` to `new`
    /// under a caret that was at `caret`.
    ///
    /// A change in front of the caret moves the caret by the difference in length, so it stays behind
    /// the same character ("dont |" -> "don't |"). A change behind the caret leaves it where it was.
    public static func caretAfterTextChange(old: String, new: String, caret: Int) -> Int {
        let oldUnits = Array(old.utf16)
        let newUnits = Array(new.utf16)
        let position = max(0, min(caret, oldUnits.count))
        var commonPrefix = 0
        let limit = min(oldUnits.count, newUnits.count)
        while commonPrefix < limit && oldUnits[commonPrefix] == newUnits[commonPrefix] {
            commonPrefix += 1
        }
        guard commonPrefix < position else {
            return min(position, newUnits.count)
        }
        let shifted = position + (newUnits.count - oldUnits.count)
        return max(commonPrefix, min(shifted, newUnits.count))
    }
}
