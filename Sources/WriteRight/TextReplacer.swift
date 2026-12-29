import AppKit
import ApplicationServices
import Carbon.HIToolbox
import WriteRightCore

public struct LastAutoCorrection {
    public let originalWord: String
    public let correctedWord: String
    public let delimiter: String
    public let timestamp: Date
    public let appBundleId: String
}

public final class TextReplacer {
    private let queue = DispatchQueue(label: "com.yaniverel.writeright.replacer", qos: .userInteractive)

    public init() {}

    /// Sends `oldLength` tagged Backspaces followed by `replacement + delimiter` via tagged UTF-16 CGEvents.
    public func replaceWordInPlace(oldLength: Int, replacement: String, delimiter: String) {
        let textToType = replacement + delimiter
        queue.async { [weak self] in
            guard let self else { return }
            self.sendBackspacesSync(count: oldLength)
            self.sendUnicodeStringSync(textToType)
        }
    }

    /// Reverts a live auto-correction right after the user presses Backspace.
    public func revertAutoCorrection(_ last: LastAutoCorrection) {
        let charsToDelete = last.correctedWord.count + last.delimiter.count
        let restore = last.originalWord + last.delimiter
        queue.async { [weak self] in
            guard let self else { return }
            self.sendBackspacesSync(count: charsToDelete)
            self.sendUnicodeStringSync(restore)
        }
    }

    /// Applies a full grammar suggestion using exact UTF-16 range selection/replacement
    /// (works in Gmail/Chrome contenteditable, Electron, native Cocoa apps) or minimal-suffix
    /// backspace + paste/type for Terminal / CLIs.
    public func applyFullSuggestion(
        _ suggestion: GrammarSuggestion,
        currentBufferText: String,
        cursorMoved: Bool,
        context: FocusedContext
    ) -> Bool {
        // 1. If user has highlighted text matching the suggestion, replace selection directly
        if let sel = context.selectedText, !sel.isEmpty {
            let trimmedSel = sel.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedSel == suggestion.original || sel == suggestion.original {
                if let el = context.element, context.isSelectedTextSettable {
                    let res = AXUIElementSetAttributeValue(
                        el,
                        kAXSelectedTextAttribute as CFString,
                        suggestion.corrected as CFTypeRef
                    )
                    if res == .success {
                        return true
                    }
                }
                pasteViaClipboardPreservingContents(suggestion.corrected)
                return true
            }
        }

        // 2. Non-terminal editable field with known exact UTF-16 sentenceRangeInField (Gmail, Mail, Notes, Slack, etc.)
        if !context.isTerminalApp,
           let el = context.element,
           let fullVal = context.fullValue ?? AccessibilityContext.readElementText(el),
           let range = suggestion.sentenceRangeInField
        {
            let nsFull = fullVal as NSString
            if range.location >= 0,
               range.location + range.length <= nsFull.length,
               nsFull.substring(with: range) == suggestion.original
            {
                let newVal = nsFull.replacingCharacters(in: range, with: suggestion.corrected)

                // Step A: Direct AXValue write (instant & cleanest for native AppKit controls)
                if context.isValueSettable {
                    let setRes = AXUIElementSetAttributeValue(el, kAXValueAttribute as CFString, newVal as CFTypeRef)
                    if setRes == .success,
                       let verified = AccessibilityContext.readElementText(el),
                       verified == newVal
                    {
                        var endCaret = CFRange(location: range.location + (suggestion.corrected as NSString).length, length: 0)
                        if let axRange = AXValueCreate(.cfRange, &endCaret) {
                            AXUIElementSetAttributeValue(el, kAXSelectedTextRangeAttribute as CFString, axRange)
                        }
                        return true
                    }
                }

                // Step B: Select exact UTF-16 range via AXSelectedTextRange and VERIFY selection readback
                var targetRange = CFRange(location: range.location, length: range.length)
                if let axRange = AXValueCreate(.cfRange, &targetRange),
                   AXUIElementSetAttributeValue(el, kAXSelectedTextRangeAttribute as CFString, axRange) == .success,
                   let selectedAfter = AccessibilityContext.readSelectedText(el),
                   selectedAfter == suggestion.original
                {
                    if context.isSelectedTextSettable {
                        let setSel = AXUIElementSetAttributeValue(
                            el,
                            kAXSelectedTextAttribute as CFString,
                            suggestion.corrected as CFTypeRef
                        )
                        if setSel == .success,
                           let verified = AccessibilityContext.readElementText(el),
                           verified.contains(suggestion.corrected)
                        {
                            return true
                        }
                    }

                    pasteViaClipboardPreservingContents(suggestion.corrected)
                    return true
                }

                // Step C: Chrome/Gmail contenteditable where AXSelectedTextRange did not select multi-node text:
                // if the suggestion covers the entire field draft, Cmd+A + preserved-clipboard Cmd+V replaces it cleanly!
                if fullVal.trimmingCharacters(in: .whitespacesAndNewlines)
                    == suggestion.original.trimmingCharacters(in: .whitespacesAndNewlines)
                {
                    selectAllAndPastePreservingContents(suggestion.corrected)
                    return true
                }
            }
        }

        // 3. Fallback AXValue suffix replacement for native controls when sentenceRangeInField wasn't recorded
        if !context.isTerminalApp,
           context.isValueSettable,
           let el = context.element,
           let fullVal = context.fullValue
        {
            if fullVal == suggestion.original || fullVal.hasSuffix(suggestion.original) {
                let prefixLen = fullVal.count - suggestion.original.count
                let newVal = String(fullVal.prefix(prefixLen)) + suggestion.corrected
                let setRes = AXUIElementSetAttributeValue(el, kAXValueAttribute as CFString, newVal as CFTypeRef)
                if setRes == .success,
                   let verified = AccessibilityContext.readElementText(el),
                   verified == newVal
                {
                    var range = CFRange(location: (newVal as NSString).length, length: 0)
                    if let axRange = AXValueCreate(.cfRange, &range) {
                        AXUIElementSetAttributeValue(el, kAXSelectedTextRangeAttribute as CFString, axRange)
                    }
                    return true
                }
            }
        }

        // 4. Terminal / CLI (agy, codex) & fallback via minimal-suffix diff
        if !cursorMoved && !currentBufferText.isEmpty {
            let (backspaces, suffix) = KeystrokeBuffer.minimalSuffixReplacement(
                from: currentBufferText,
                to: suggestion.corrected
            )
            let usePaste = (context.isTerminalApp && suffix.count > 16) || suffix.count > 40
            if usePaste {
                queue.async { [weak self] in
                    guard let self else { return }
                    self.sendBackspacesSync(count: backspaces)
                    Thread.sleep(forTimeInterval: 0.015)
                    DispatchQueue.main.async {
                        self.pasteViaClipboardPreservingContents(suffix)
                    }
                }
            } else {
                queue.async { [weak self] in
                    guard let self else { return }
                    self.sendBackspacesSync(count: backspaces)
                    self.sendUnicodeStringSync(suffix)
                }
            }
            return true
        }

        // 5. Last-resort safe fallback: copy to clipboard so nothing is lost
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(suggestion.corrected, forType: .string)
        return false
    }

    /// Captures highlighted text via Cmd+C when Accessibility doesn't expose AXSelectedText.
    public func captureSelectionViaCopyCommand(completion: @escaping (String?) -> Void) {
        let pb = NSPasteboard.general
        let saved = snapshotPasteboard(pb)
        let beforeCount = pb.changeCount

        queue.async { [weak self] in
            self?.sendKeySync(keyCode: 8, flags: .maskCommand) // Cmd+C
            Thread.sleep(forTimeInterval: 0.08)
            DispatchQueue.main.async {
                let afterCount = pb.changeCount
                let copied = (afterCount != beforeCount) ? pb.string(forType: .string) : nil
                if afterCount != beforeCount {
                    self?.restorePasteboard(saved, to: pb)
                }
                completion(copied)
            }
        }
    }

    public func selectAllAndPastePreservingContents(_ text: String) {
        let pb = NSPasteboard.general
        let saved = snapshotPasteboard(pb)
        pb.clearContents()
        pb.setString(text, forType: .string)
        let injectedChangeCount = pb.changeCount

        queue.async { [weak self] in
            self?.sendKeySync(keyCode: 0, flags: .maskCommand) // Cmd+A
            Thread.sleep(forTimeInterval: 0.025)
            self?.sendKeySync(keyCode: 9, flags: .maskCommand) // Cmd+V
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                if pb.changeCount == injectedChangeCount {
                    self?.restorePasteboard(saved, to: pb)
                }
            }
        }
    }

    public func pasteViaClipboardPreservingContents(_ text: String) {
        let pb = NSPasteboard.general
        let saved = snapshotPasteboard(pb)
        pb.clearContents()
        pb.setString(text, forType: .string)
        let injectedChangeCount = pb.changeCount

        queue.async { [weak self] in
            Thread.sleep(forTimeInterval: 0.02)
            self?.sendKeySync(keyCode: 9, flags: .maskCommand) // Cmd+V
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                if pb.changeCount == injectedChangeCount {
                    self?.restorePasteboard(saved, to: pb)
                }
            }
        }
    }

    private func sendBackspacesSync(count: Int) {
        guard count > 0 else { return }
        for _ in 0..<count {
            sendKeySync(keyCode: 51, flags: [])
            Thread.sleep(forTimeInterval: 0.0014)
        }
    }

    private func sendUnicodeStringSync(_ text: String) {
        guard !text.isEmpty else { return }
        let utf16 = Array(text.utf16)
        let chunkSize = 12
        var idx = 0
        let source = CGEventSource(stateID: .privateState)
        while idx < utf16.count {
            let end = min(idx + chunkSize, utf16.count)
            var slice = Array(utf16[idx..<end])

            if let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
               let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false)
            {
                down.setIntegerValueField(.eventSourceUserData, value: kWriteRightEventTag)
                up.setIntegerValueField(.eventSourceUserData, value: kWriteRightEventTag)
                down.keyboardSetUnicodeString(stringLength: slice.count, unicodeString: &slice)
                up.keyboardSetUnicodeString(stringLength: slice.count, unicodeString: &slice)
                down.post(tap: .cgSessionEventTap)
                up.post(tap: .cgSessionEventTap)
            }
            idx = end
            Thread.sleep(forTimeInterval: 0.0016)
        }
    }

    private func sendKeySync(keyCode: CGKeyCode, flags: CGEventFlags) {
        let source = CGEventSource(stateID: .privateState)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        else { return }

        down.flags = flags
        up.flags = flags
        down.setIntegerValueField(.eventSourceUserData, value: kWriteRightEventTag)
        up.setIntegerValueField(.eventSourceUserData, value: kWriteRightEventTag)

        down.post(tap: .cgSessionEventTap)
        up.post(tap: .cgSessionEventTap)
    }

    private func snapshotPasteboard(_ pb: NSPasteboard) -> [[(NSPasteboard.PasteboardType, Data)]] {
        guard let items = pb.pasteboardItems else { return [] }
        return items.map { item in
            item.types.compactMap { type in
                guard let data = item.data(forType: type) else { return nil }
                return (type, data)
            }
        }
    }

    private func restorePasteboard(_ snapshot: [[(NSPasteboard.PasteboardType, Data)]], to pb: NSPasteboard) {
        pb.clearContents()
        guard !snapshot.isEmpty else { return }
        var restored: [NSPasteboardItem] = []
        for entry in snapshot {
            let item = NSPasteboardItem()
            for (type, data) in entry {
                item.setData(data, forType: type)
            }
            restored.append(item)
        }
        pb.writeObjects(restored)
    }
}
