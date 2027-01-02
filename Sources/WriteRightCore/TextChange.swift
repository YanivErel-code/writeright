import Foundation

/// One of the places where a corrected sentence differs from the typed one: what goes, and what comes in for it.
///
/// A message that was not sent yet may hold more than letters: a mention, a link, a picture, a word in bold. Text that is put in
/// for the whole sentence has none of that. So only these places are replaced, and all else stays as it is.
public struct TextChange: Equatable {
    /// In UTF-16 units of the sentence as typed. Without a length where something only comes in.
    public let range: NSRange
    public let text: String

    public init(range: NSRange, text: String) {
        self.range = range
        self.text = text
    }

    /// The character that stands for a picture or another thing in a text that is not text.
    public static let placeholder: Character = "\u{FFFC}"

    /// The changes from the front to the back, as `WordDiff` finds them, word by word, and without the letters both words begin or end
    /// with. Nil when one of them would take a picture away or bring one in: a model that was shown such a sentence does not know
    /// what the character is.
    public static func changes(from original: String, to corrected: String) -> [TextChange]? {
        guard original.filter({ $0 == placeholder }).count == corrected.filter({ $0 == placeholder }).count else { return nil }
        var changes: [TextChange] = []
        var at = 0, removed = "", added = ""
        func note() {
            guard !removed.isEmpty || !added.isEmpty else { return }
            let front = zip(removed, added).prefix { $0 == $1 }.count
            let restOld = removed.dropFirst(front), restNew = added.dropFirst(front)
            let back = zip(restOld.reversed(), restNew.reversed()).prefix { $0 == $1 }.count
            let goes = String(restOld.dropLast(back)), comes = String(restNew.dropLast(back))
            let start = at - removed.utf16.count + String(removed.prefix(front)).utf16.count
            changes.append(TextChange(range: NSRange(location: start, length: goes.utf16.count), text: comes))
            (removed, added) = ("", "")
        }
        for segment in WordDiff.diff(original: original, corrected: corrected) {
            switch segment.kind {
            case .unchanged:
                note()
                at += segment.text.utf16.count
            case .removed:
                removed += segment.text
                at += segment.text.utf16.count
            case .added:
                added += segment.text
            }
        }
        note()
        return changes.contains { (original as NSString).substring(with: $0.range).contains(placeholder) } ? nil : changes
    }

    /// The text after these changes, each at its place in `text`.
    public static func applying(_ changes: [TextChange], to text: String) -> String {
        let result = NSMutableString(string: text)
        for change in changes.reversed() { result.replaceCharacters(in: change.range, with: change.text) }
        return result as String
    }
    /// The same change in a text in which the sentence begins at `start`.
    public func moved(by start: Int) -> TextChange {
        TextChange(range: NSRange(location: start + range.location, length: range.length), text: text)
    }

    /// Where a cursor that was at `caret` belongs after these changes: behind the same letter as before, and behind what came in there.
    /// (That cannot be told from the two texts: an "s" that came in right at the cursor looks as if it had come in behind it, and the next
    /// word would be typed into "apple|s".) One that stood in a word that was replaced is put behind the new one.
    public static func caret(_ caret: Int, after changes: [TextChange]) -> Int {
        changes.reduce(caret) { place, change in
            let start = change.range.location
            guard start < caret || (start == caret && change.range.length == 0) else { return place }
            return place + change.text.utf16.count - min(change.range.length, caret - start)
        }
    }
}

/// A text box of another app, into which changes are typed.
@MainActor
public protocol BoxToTypeIn {
    var now: TimeInterval { get }
    /// What was typed into it. Nil when it does not answer: it may be busy.
    var text: String? { get }
    /// Whether keys go to its app. Another one may have come to the front.
    var isInFront: Bool { get }
    /// Selects this part, or places the cursor. False when that did not work.
    func select(_ part: NSRange) -> Bool
    /// Sends the keys of this text, or a Backspace for none. False when that is not possible (any more); then nothing was sent.
    func type(_ text: String) -> Bool
    /// A few milliseconds, in which the keys of the person wait on.
    func pause() async
}

extension TextChange {
    public enum Outcome: Equatable, Sendable {
        case done
        /// Nothing was typed.
        case untouched
        /// Keys were sent, and the text is not what it should have become.
        case partly
    }

    /// How long a box may be busy before something can be selected in it.
    private static let patience: TimeInterval = 1

    /// Selects each of these places and types over it, as a person would do it, the last one first. To be called while the keys of the
    /// person are held. The cursor ends where it belongs, whatever comes of it.
    /// - Parameters:
    ///   - changes: from the front to the back, at their places in `typed`, which is all that is in the box.
    ///   - caret: where the cursor was; the end of what was selected if something was.
    @MainActor
    public static func type(_ changes: [TextChange], into box: some BoxToTypeIn, holding typed: String, caret: Int) async -> Outcome {
        var text = typed, made: [TextChange] = [], outcome = Outcome.done
        for change in changes.reversed() {
            let began = box.now
            var isSelected = false
            while box.isInFront, !isSelected {
                isSelected = box.select(change.range)
                if isSelected || box.now - began >= patience { break }
                await box.pause()
            }
            // (looked at once more: selecting takes as long as the box is busy)
            guard isSelected, box.isInFront, box.type(change.text) else {
                outcome = made.isEmpty ? .untouched : .partly
                break
            }
            made.append(change)
            let wanted = applying([change], to: text)
            var letters = LettersOnTheirWay(from: text, untilAllOfItIs: wanted, keys: change.text.count, at: box.now), now = box.text
            while !letters.haveArrived(now, at: box.now) {
                await box.pause()
                now = box.text
            }
            text = now ?? text
            guard letters.areIn else {
                outcome = .partly
                break
            }
        }
        // For a change that is not in as it should be, the letters behind the cursor tell where it was.
        let length = typed.utf16.count + made.reduce(0) { $0 + $1.text.utf16.count - $1.range.length }
        var place = Self.caret(caret, after: made)
        if let last = made.last, place > last.range.location { place += text.utf16.count - length }
        _ = box.select(NSRange(location: max(0, min(place, text.utf16.count)), length: 0))
        return outcome
    }
}
