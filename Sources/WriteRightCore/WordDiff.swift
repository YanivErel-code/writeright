import Foundation

public enum HoverGeometry {
    /// Returns true if the mouse cursor is over the trigger rect, over the popup card,
    /// or traversing the narrow corridor connecting them (preventing hover flicker).
    public static func contains(mouse: NSPoint, triggerRect: CGRect?, cardFrame: CGRect?) -> Bool {
        if let trigger = triggerRect, trigger.insetBy(dx: -10, dy: -10).contains(mouse) {
            return true
        }
        if let card = cardFrame, card.insetBy(dx: -12, dy: -12).contains(mouse) {
            return true
        }
        if let trigger = triggerRect, let card = cardFrame {
            let minX = min(trigger.minX, card.minX) - 10
            let maxX = max(trigger.maxX, card.maxX) + 10
            if mouse.x >= minX && mouse.x <= maxX {
                // Card below trigger (AppKit coordinates: lower Y is further down)
                if card.maxY <= trigger.minY + 6 {
                    let gap = trigger.minY - card.maxY
                    if gap <= 36 && mouse.y >= card.maxY - 6 && mouse.y <= trigger.minY + 6 {
                        return true
                    }
                }
                // Card above trigger
                if trigger.maxY <= card.minY + 6 {
                    let gap = card.minY - trigger.maxY
                    if gap <= 36 && mouse.y >= trigger.maxY - 6 && mouse.y <= card.minY + 6 {
                        return true
                    }
                }
            }
        }
        return false
    }
}

public enum WordDiff {
    /// Computes a word-level diff between `original` and `corrected` using LCS,
    /// returning coalesced segments suitable for inline display.
    public static func diff(original: String, corrected: String) -> [DiffSegment] {
        let oldTokens = tokenize(original)
        let newTokens = tokenize(corrected)

        let m = oldTokens.count
        let n = newTokens.count

        var dp = Array(repeating: Array(repeating: 0, count: n + 1), count: m + 1)
        if m > 0 && n > 0 {
            for i in stride(from: m - 1, through: 0, by: -1) {
                for j in stride(from: n - 1, through: 0, by: -1) {
                    if oldTokens[i] == newTokens[j] {
                        dp[i][j] = dp[i + 1][j + 1] + 1
                    } else {
                        dp[i][j] = max(dp[i + 1][j], dp[i][j + 1])
                    }
                }
            }
        }

        var raw: [(DiffSegment.Kind, String)] = []
        var i = 0
        var j = 0
        while i < m && j < n {
            if oldTokens[i] == newTokens[j] {
                raw.append((.unchanged, oldTokens[i]))
                i += 1
                j += 1
            } else if dp[i + 1][j] >= dp[i][j + 1] {
                raw.append((.removed, oldTokens[i]))
                i += 1
            } else {
                raw.append((.added, newTokens[j]))
                j += 1
            }
        }
        while i < m {
            raw.append((.removed, oldTokens[i]))
            i += 1
        }
        while j < n {
            raw.append((.added, newTokens[j]))
            j += 1
        }

        var merged: [DiffSegment] = []
        for (kind, token) in raw {
            if let last = merged.last, last.kind == kind {
                merged[merged.count - 1] = DiffSegment(kind: kind, text: last.text + token)
            } else {
                merged.append(DiffSegment(kind: kind, text: token))
            }
        }
        return merged
    }

    /// Extracts exact UTF-16 `NSRange`s inside `original` for each erroneous/changed span,
    /// trimmed of surrounding whitespace so red underlines sit cleanly beneath characters.
    public static func issueSpans(original: String, corrected: String) -> [IssueSpan] {
        let segments = diff(original: original, corrected: corrected)
        let nsOriginal = original as NSString
        var spans: [IssueSpan] = []
        var utf16Cursor = 0
        var idx = 0

        while idx < segments.count {
            let seg = segments[idx]
            switch seg.kind {
            case .unchanged:
                utf16Cursor += (seg.text as NSString).length
                idx += 1

            case .removed:
                let removedLen = (seg.text as NSString).length
                let startOffset = utf16Cursor
                utf16Cursor += removedLen

                var replacement = ""
                if idx + 1 < segments.count && segments[idx + 1].kind == .added {
                    replacement = segments[idx + 1].text
                    idx += 2
                } else {
                    idx += 1
                }

                if let trimmed = trimWhitespaceRange(
                    NSRange(location: startOffset, length: removedLen),
                    in: nsOriginal
                ) {
                    let origSub = nsOriginal.substring(with: trimmed)
                    let replTrimmed = replacement.trimmingCharacters(in: .whitespacesAndNewlines)
                    spans.append(IssueSpan(
                        rangeInSentence: trimmed,
                        originalText: origSub,
                        replacementText: replTrimmed
                    ))
                }

            case .added:
                let addedText = seg.text.trimmingCharacters(in: .whitespacesAndNewlines)
                idx += 1
                guard !addedText.isEmpty else { continue }

                // Pure insertion: anchor underline to the adjacent word in `original`
                if let anchor = nearestWordRange(around: utf16Cursor, in: nsOriginal),
                   !spans.contains(where: { NSEqualRanges($0.rangeInSentence, anchor) })
                {
                    let origSub = nsOriginal.substring(with: anchor)
                    spans.append(IssueSpan(
                        rangeInSentence: anchor,
                        originalText: origSub,
                        replacementText: addedText
                    ))
                }
            }
        }

        // Fallback if there was a genuine text change but every segment was whitespace-only
        if spans.isEmpty && original != corrected,
           let fallback = trimWhitespaceRange(NSRange(location: 0, length: nsOriginal.length), in: nsOriginal)
        {
            spans.append(IssueSpan(
                rangeInSentence: fallback,
                originalText: nsOriginal.substring(with: fallback),
                replacementText: corrected
            ))
        }

        return spans
    }

    /// Isolates the active paragraph/sentence around `caretUTF16Location` and returns
    /// both the trimmed sentence text and its exact UTF-16 `NSRange` inside `fullText`.
    public static func extractActiveSentence(
        from fullText: String,
        caretUTF16Location: Int?
    ) -> (sentence: String, range: NSRange)? {
        let ns = fullText as NSString
        guard ns.length >= 3 else { return nil }

        // Split into lines preserving exact UTF-16 offsets
        var lineRanges: [NSRange] = []
        var pos = 0
        while pos <= ns.length {
            let lineRange = ns.lineRange(for: NSRange(location: min(pos, ns.length), length: 0))
            // Exclude trailing newline characters from lineRange
            var len = lineRange.length
            while len > 0 {
                let ch = ns.character(at: lineRange.location + len - 1)
                if ch == 10 || ch == 13 { // \n or \r
                    len -= 1
                } else {
                    break
                }
            }
            lineRanges.append(NSRange(location: lineRange.location, length: len))
            let nextPos = lineRange.location + lineRange.length
            if nextPos <= pos || nextPos >= ns.length {
                break
            }
            pos = nextPos
        }

        let targetCaret = min(max(0, caretUTF16Location ?? ns.length), ns.length)

        // Pick line containing caret, or fall back to nearest preceding non-empty line, or last non-empty line
        var chosenLine: NSRange?
        for (i, lr) in lineRanges.enumerated() {
            let end = lr.location + lr.length
            if targetCaret >= lr.location && targetCaret <= end {
                if let trimmed = trimWhitespaceRange(lr, in: ns) {
                    chosenLine = trimmed
                } else if i > 0 {
                    for back in stride(from: i - 1, through: 0, by: -1) {
                        if let prev = trimWhitespaceRange(lineRanges[back], in: ns) {
                            chosenLine = prev
                            break
                        }
                    }
                }
                break
            }
        }

        if chosenLine == nil {
            for lr in lineRanges.reversed() {
                if let trimmed = trimWhitespaceRange(lr, in: ns) {
                    chosenLine = trimmed
                    break
                }
            }
        }

        guard let lineRange = chosenLine, lineRange.length >= 3 else { return nil }

        if lineRange.length <= 320 {
            let text = ns.substring(with: lineRange)
            return text.count >= 3 ? (text, lineRange) : nil
        }

        // Long paragraph: isolate the sentence around targetCaret within lineRange
        let clampedCaret = min(max(lineRange.location, targetCaret), lineRange.location + lineRange.length)
        let lineEnd = lineRange.location + lineRange.length

        var sentStart = lineRange.location
        if clampedCaret > lineRange.location {
            var scan = clampedCaret - 1
            while scan > lineRange.location {
                let c = ns.character(at: scan)
                if (c == 46 || c == 33 || c == 63) && scan + 1 < lineEnd { // . ! ?
                    let next = ns.character(at: scan + 1)
                    if next == 32 || next == 9 { // space or tab
                        sentStart = scan + 1
                        break
                    }
                }
                scan -= 1
            }
        }

        var sentEnd = lineEnd
        var scanFwd = max(sentStart, clampedCaret)
        while scanFwd < lineEnd {
            let c = ns.character(at: scanFwd)
            if c == 46 || c == 33 || c == 63 {
                sentEnd = scanFwd + 1
                break
            }
            scanFwd += 1
        }

        let rawSent = NSRange(location: sentStart, length: max(0, sentEnd - sentStart))
        guard let trimmedSent = trimWhitespaceRange(rawSent, in: ns), trimmedSent.length >= 3 else {
            return nil
        }
        return (ns.substring(with: trimmedSent), trimmedSent)
    }

    private static func trimWhitespaceRange(_ range: NSRange, in ns: NSString) -> NSRange? {
        guard range.location >= 0, range.length > 0, range.location + range.length <= ns.length else {
            return nil
        }
        var start = range.location
        var end = range.location + range.length
        let ws = CharacterSet.whitespacesAndNewlines

        while start < end {
            if let scalar = UnicodeScalar(ns.character(at: start)), ws.contains(scalar) {
                start += 1
            } else {
                break
            }
        }
        while end > start {
            if let scalar = UnicodeScalar(ns.character(at: end - 1)), ws.contains(scalar) {
                end -= 1
            } else {
                break
            }
        }
        let len = end - start
        return len > 0 ? NSRange(location: start, length: len) : nil
    }

    private static func nearestWordRange(around utf16Offset: Int, in ns: NSString) -> NSRange? {
        guard ns.length > 0 else { return nil }
        let ws = CharacterSet.whitespacesAndNewlines

        // Try scanning backwards from utf16Offset for the preceding word
        var end = min(max(0, utf16Offset), ns.length)
        while end > 0 {
            if let scalar = UnicodeScalar(ns.character(at: end - 1)), ws.contains(scalar) {
                end -= 1
            } else {
                break
            }
        }
        if end > 0 {
            var start = end
            while start > 0 {
                if let scalar = UnicodeScalar(ns.character(at: start - 1)), !ws.contains(scalar) {
                    start -= 1
                } else {
                    break
                }
            }
            if end > start {
                return NSRange(location: start, length: end - start)
            }
        }

        // Otherwise scan forward from utf16Offset
        var start = min(max(0, utf16Offset), ns.length)
        while start < ns.length {
            if let scalar = UnicodeScalar(ns.character(at: start)), ws.contains(scalar) {
                start += 1
            } else {
                break
            }
        }
        var fwdEnd = start
        while fwdEnd < ns.length {
            if let scalar = UnicodeScalar(ns.character(at: fwdEnd)), !ws.contains(scalar) {
                fwdEnd += 1
            } else {
                break
            }
        }
        return fwdEnd > start ? NSRange(location: start, length: fwdEnd - start) : nil
    }

    /// Tokenizes into words, whitespace runs, and comma/semicolon/colon punctuation so
    /// `"hi, jgio"` cleanly separates `"hi"`, `","`, `" "`, `"jgio"` while keeping `"setting?"` intact.
    private static func tokenize(_ text: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        enum Mode { case word, space }
        var mode: Mode? = nil

        for ch in text {
            if ch == "," || ch == ";" || ch == ":" {
                if !current.isEmpty {
                    tokens.append(current)
                    current = ""
                }
                tokens.append(String(ch))
                mode = nil
                continue
            }
            let nextMode: Mode = ch.isWhitespace ? .space : .word
            if let prev = mode, prev != nextMode {
                tokens.append(current)
                current = String(ch)
                mode = nextMode
            } else {
                current.append(ch)
                mode = nextMode
            }
        }
        if !current.isEmpty {
            tokens.append(current)
        }
        return tokens
    }
}
