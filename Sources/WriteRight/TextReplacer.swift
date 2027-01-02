import AppKit
import ApplicationServices
import Carbon.HIToolbox
import WriteRightCore

public struct LastAutoCorrection {
    public let originalWord: String
    public let correctedWord: String
    /// What stands behind the word, up to the key that came after the fix.
    public let delimiter: String
    public let timestamp: Date
    public let appBundleId: String
    /// Set when it was no instant fix but one of the sentence.
    var ofTheSentence: SentenceByItself.Fix?
}

public final class TextReplacer {
    typealias OwnKey = KeyTap.Delivery.Own

    /// Sends keys to the app in front, ahead of every key the person has pressed since
    /// `KeyTap.hold()`. False when that is not possible (any more); then nothing was sent.
    var send: (_ keys: [OwnKey], _ pace: TimeInterval) -> Bool = { _, _ in false }

    /// Lets the keys of the person wait on, for what takes more than one round of keys. False when they do not wait any more.
    var holdOn: () -> Bool = { false }

    private let copyQueue = DispatchQueue(label: "com.yaniverel.writeright.replacer", qos: .userInteractive)
    private let source = CGEventSource(stateID: .privateState)

    public init() {}

    // MARK: Keys

    /// Who reads what is typed in the terminal in front. Looked at with every key that may be corrected at.
    var terminal = TerminalProgram()

    /// How fast the program that is typed in takes keys.
    func keyPace(inTerminal: Bool) -> KeyPace {
        inTerminal ? terminal.pace() : AccessibilityContext.isMadeForIPad(NSWorkspace.shared.frontmostApplication) ? .appForIPad : .app
    }

    /// The pause between two keys, WriteRight's own and those of the person that waited behind them.
    func pace(inTerminal: Bool) -> TimeInterval { keyPace(inTerminal: inTerminal).betweenKeys }

    /// The keys that turn `old`, right before the cursor, into `new`; nil when macOS cannot make
    /// every one of them.
    /// - Parameter beforeReturn: the key they go in front of is Return.
    func keys(replacing old: String, with new: String, inTerminal: Bool, beforeReturn: Bool = false) -> [OwnKey]? {
        ownKeys(CorrectionKeys.replacing(old, with: new, layout: layoutKeys), inTerminal: inTerminal, beforeReturn: beforeReturn)
    }

    /// Read again for every correction: the person may have switched to another keyboard layout.
    private var layoutKeys: [Character: LayoutKey] { KeyboardLayoutKeyCodes.typingKeys() }

    private func ownKeys(_ keys: [CorrectionKey], inTerminal: Bool, beforeReturn: Bool = false) -> [OwnKey]? {
        let timed = CorrectionKeys.timed(keys, at: keyPace(inTerminal: inTerminal), beforeReturn: beforeReturn)
        let own = timed.compactMap {
            ownKey(
                keyCode: $0.key.keyCode,
                flags: $0.key.shift ? .maskShift : [],
                text: $0.key.text,
                pauseAfter: $0.pauseAfter,
                returnAfter: $0.returnAfter
            )
        }
        return own.count == timed.count ? own : nil
    }

    private func ownKey(
        keyCode: CGKeyCode,
        flags: CGEventFlags,
        text: String? = nil,
        pauseAfter: TimeInterval,
        returnAfter: TimeInterval = 0
    ) -> OwnKey? {
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        else { return nil }
        for event in [down, up] {
            event.flags = flags
            event.setIntegerValueField(.eventSourceUserData, value: kWriteRightEventTag)
            if let text {
                let units = Array(text.utf16)
                event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            }
        }
        return OwnKey(KeyTap.OwnKey(down: down, up: up), pauseAfter: pauseAfter, returnAfter: returnAfter)
    }

    /// Sends the keys of a suggestion. `afterwards` is run with true when the last of them is sent,
    /// with false when the rest was dropped because another app came to the front.
    private func send(
        suggestion keys: [OwnKey],
        inTerminal: Bool,
        afterwards: @escaping @MainActor (_ sent: Bool) -> Void
    ) -> Bool {
        var keys = keys
        if let last = keys.popLast() {
            var key = last.key
            key.afterwards = afterwards
            keys.append(OwnKey(key, pauseAfter: last.pauseAfter, returnAfter: last.returnAfter))
        }
        return send(keys, pace(inTerminal: inTerminal))
    }

    /// Applies a suggestion. To be called while the keys are held (`KeyTap.hold()`).
    /// - Parameter brokenOff: run later if another app came to the front before all its keys were
    ///   sent. Part of the old sentence is gone then; the suggestion is on the clipboard.
    /// - Returns: when it could not be applied, or only a part of it, it is on the clipboard, so nothing is lost.
    @MainActor
    public func applyFullSuggestion(
        _ suggestion: GrammarSuggestion,
        currentBufferText: String,
        cursorMoved: Bool,
        context: FocusedContext,
        brokenOff: @escaping @MainActor () -> Void
    ) async -> TextChange.Outcome {
        let outcome = await apply(suggestion, currentBufferText: currentBufferText, cursorMoved: cursorMoved, context: context) { [weak self] in
            self?.copyToClipboard(suggestion.corrected)
            brokenOff()
        }
        if outcome != .done { copyToClipboard(suggestion.corrected) }
        return outcome
    }

    @MainActor
    private func apply(
        _ suggestion: GrammarSuggestion,
        currentBufferText: String,
        cursorMoved: Bool,
        context: FocusedContext,
        brokenOff: @escaping @MainActor () -> Void
    ) async -> TextChange.Outcome {
        // An app that was made for the iPad. Where this does not work, the suggestion stays on the clipboard: every other way replaces
        // the whole sentence, with the mention or the picture in it.
        if let app = NSWorkspace.shared.frontmostApplication, AccessibilityContext.isMadeForIPad(app),
           let element = context.element, let typed = context.fullValue,
           let sentence = suggestion.sentenceRangeInField ?? AccessibilityContext.place(of: suggestion.original, inSelectionOf: element, holding: typed),
           NSMaxRange(sentence) <= typed.utf16.count, (typed as NSString).substring(with: sentence) == suggestion.original
        {
            guard let changes = TextChange.changes(from: suggestion.original, to: suggestion.corrected) else { return .untouched }
            let box = SuggestionInIPadApps(element: element, app: app.processIdentifier, holdOn: holdOn) { [self] text in
                let keys = text.isEmpty ? [.backspace] : CorrectionKeys.typing(text, layout: layoutKeys)
                return ownKeys(keys, inTerminal: false).map { send($0, pace(inTerminal: false)) } ?? false
            }
            return await TextChange.type(
                changes.map { $0.moved(by: sentence.location) }, into: box, holding: typed,
                caret: AccessibilityContext.caretLocation(in: element) ?? NSMaxRange(sentence)
            )
        }
        return applyAtOnce(suggestion, currentBufferText: currentBufferText, cursorMoved: cursorMoved, context: context, brokenOff: brokenOff)
            ? .done : .untouched
    }

    /// Applies a full grammar suggestion using exact UTF-16 range selection/replacement
    /// (works in Gmail/Chrome contenteditable, Electron, native Cocoa apps) or minimal-suffix
    /// backspace + paste/type for Terminal / CLIs.
    private func applyAtOnce(
        _ suggestion: GrammarSuggestion,
        currentBufferText: String,
        cursorMoved: Bool,
        context: FocusedContext,
        brokenOff: @escaping @MainActor () -> Void
    ) -> Bool {
        // 1. If user has highlighted text matching the suggestion, replace selection directly
        if let sel = context.selectedText, !sel.isEmpty {
            let trimmedSel = sel.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedSel == suggestion.original || sel == suggestion.original {
                // The whole selection is replaced, so whitespace around the sentence (the newline a
                // triple-click includes) has to go back in with it.
                let replacement = sel == suggestion.original
                    ? suggestion.corrected
                    : TextEditMath.reattachingOuterWhitespace(of: sel, to: suggestion.corrected)
                if let el = context.element, context.isSelectedTextSettable {
                    let res = AXUIElementSetAttributeValue(
                        el,
                        kAXSelectedTextAttribute as CFString,
                        replacement as CFTypeRef
                    )
                    if res == .success {
                        return true
                    }
                }
                return pasteViaClipboardPreservingContents(replacement, inTerminal: context.isTerminalApp, brokenOff: brokenOff)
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
                // All that follows puts text in for the whole sentence, and a picture in it would be gone.
                guard !suggestion.original.contains(TextChange.placeholder) else { return false }

                let newVal = nsFull.replacingCharacters(in: range, with: suggestion.corrected)

                // Step A: Direct AXValue write, only for plain single-line fields. Writing AXValue
                // replaces the WHOLE value: in a multi-line or rich-text view that would flatten the
                // document to plain text (formatting, links and attachments gone) and reset undo, so
                // those go through the range-selection path below, which edits only the sentence.
                if context.isValueSettable, AccessibilityContext.isOneLine(el, role: context.elementRole, holding: fullVal) {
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

                    return pasteViaClipboardPreservingContents(suggestion.corrected, brokenOff: brokenOff)
                }

                // Step C: Chrome/Gmail contenteditable where AXSelectedTextRange did not select multi-node text:
                // if the suggestion covers the entire field draft, Cmd+A + preserved-clipboard Cmd+V replaces it cleanly!
                if fullVal.trimmingCharacters(in: .whitespacesAndNewlines)
                    == suggestion.original.trimmingCharacters(in: .whitespacesAndNewlines)
                {
                    return selectAllAndPastePreservingContents(suggestion.corrected, brokenOff: brokenOff)
                }
            }
        }

        // 3. Fallback AXValue suffix replacement for plain single-line fields when sentenceRangeInField
        //    wasn't recorded (never for multi-line / rich text: see Step A above)
        if !context.isTerminalApp,
           context.isValueSettable,
           let el = context.element,
           let fullVal = context.fullValue,
           AccessibilityContext.isOneLine(el, role: context.elementRole, holding: fullVal)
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

        // 4. Terminal / CLI (agy, codex) & fallback via minimal-suffix diff.
        //    Only when the typed buffer still ends with the exact text the suggestion was made for;
        //    otherwise the Backspaces would delete text the suggestion never covered.
        if !cursorMoved,
           let plan = KeystrokeBuffer.tailReplacementPlan(
               buffer: currentBufferText,
               original: suggestion.original,
               corrected: suggestion.corrected
           )
        {
            let suffix = plan.suffixToInsert
            let deleting = Array(repeating: CorrectionKey.backspace, count: plan.backspaces)
            let usePaste = (context.isTerminalApp && suffix.count > 16) || suffix.count > 40
            let typing = usePaste ? [] : CorrectionKeys.typing(suffix, layout: layoutKeys)
            // All that is typed meanwhile waits for these keys. Not for longer than this.
            guard let keys = ownKeys(deleting + typing, inTerminal: context.isTerminalApp),
                  keys.reduce(0, { $0 + $1.pauseAfter }) <= Self.longestDelivery,
                  !context.isTerminalApp || deleting.count <= Self.mostBackspacesInATerminal
            else { return false }
            if usePaste {
                return pasteViaClipboardPreservingContents(
                    suffix,
                    after: keys,
                    inTerminal: context.isTerminalApp,
                    brokenOff: brokenOff
                )
            }
            return send(suggestion: keys, inTerminal: context.isTerminalApp) { sent in
                if !sent { brokenOff() }
            }
        }
        return false
    }

    /// The key that produces this shortcut letter in the user's keyboard layout (see
    /// `KeyboardLayoutKeyCodes`). Main thread only.
    private static func shortcutKeyCode(_ letter: Character, us: UInt16) -> CGKeyCode {
        CGKeyCode(KeyboardLayoutKeyCodes.keyCode(forCommandShortcut: letter, usKeyCode: us))
    }

    /// A suggestion that would take longer than this to type is copied to the clipboard instead: all
    /// that is typed meanwhile waits. In a terminal where the keys go one by one that is one whose
    /// first change lies more than about 75 characters before the cursor.
    private static let longestDelivery: TimeInterval = 1.5

    /// Nor is it typed where the keys go at once: more than this was not tried there, and a
    /// terminal line holds about a thousand keys nobody has read yet.
    private static let mostBackspacesInATerminal = 75

    /// The app in front handles Command-V and Command-A in a round of its own: a browser asks the
    /// page first. A key right behind them could be taken before the text is in.
    private static let pauseAfterShortcut: TimeInterval = 0.05

    /// How long the corrected text stays on the clipboard before the user's own contents come back.
    /// Long enough for a busy app to handle Cmd+V first; restoring too early pastes the old clipboard.
    private static let pasteRestoreDelay: TimeInterval = 0.6

    /// Marker types (nspasteboard.org) that tell clipboard managers not to record this entry.
    private static let transientPasteboardTypes = [
        NSPasteboard.PasteboardType("org.nspasteboard.TransientType"),
        NSPasteboard.PasteboardType("org.nspasteboard.AutoGeneratedType")
    ]

    /// Puts text on the clipboard only long enough to paste it, marked so clipboard-history tools skip it.
    private func writeTransientString(_ text: String, to pb: NSPasteboard) {
        pb.clearContents()
        pb.declareTypes([.string] + Self.transientPasteboardTypes, owner: nil)
        pb.setString(text, forType: .string)
        for type in Self.transientPasteboardTypes {
            pb.setData(Data(), forType: type)
        }
    }

    public func copyToClipboard(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }

    /// Captures highlighted text via Cmd+C when Accessibility doesn't expose AXSelectedText.
    public func captureSelectionViaCopyCommand(completion: @escaping (String?) -> Void) {
        let pb = NSPasteboard.general
        let saved = snapshotPasteboard(pb)
        let beforeCount = pb.changeCount
        let copyKey = Self.shortcutKeyCode("c", us: 8)

        copyQueue.async { [weak self] in
            self?.postCommandKey(copyKey) // Cmd+C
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

    private func selectAllAndPastePreservingContents(_ text: String, brokenOff: @escaping @MainActor () -> Void) -> Bool {
        let selectAll = ownKey(
            keyCode: Self.shortcutKeyCode("a", us: 0),
            flags: .maskCommand,
            pauseAfter: Self.pauseAfterShortcut
        )
        return pasteViaClipboardPreservingContents(text, after: selectAll.map { [$0] } ?? [], brokenOff: brokenOff)
    }

    /// Sends `keys`, then Command-V with `text` on the clipboard. The user's own clipboard comes back
    /// some time after that; not after `brokenOff`, which has put something else there. False when
    /// nothing could be sent.
    private func pasteViaClipboardPreservingContents(
        _ text: String,
        after keys: [OwnKey] = [],
        inTerminal: Bool = false,
        brokenOff: @escaping @MainActor () -> Void
    ) -> Bool {
        let pb = NSPasteboard.general
        let saved = snapshotPasteboard(pb)
        writeTransientString(text, to: pb)
        let injectedChangeCount = pb.changeCount
        let paste = ownKey(
            keyCode: Self.shortcutKeyCode("v", us: 9),
            flags: .maskCommand,
            pauseAfter: Self.pauseAfterShortcut
        )
        let taken = paste.map {
            send(suggestion: keys + [$0], inTerminal: inTerminal) { [weak self] sent in
                guard sent else { return brokenOff() }
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.pasteRestoreDelay) {
                    if pb.changeCount == injectedChangeCount {
                        self?.restorePasteboard(saved, to: pb)
                    }
                }
            }
        } ?? false
        if !taken { restorePasteboard(saved, to: pb) }
        return taken
    }

    /// Command and a key, posted from outside the key listener.
    private func postCommandKey(_ keyCode: CGKeyCode) {
        guard let key = ownKey(keyCode: keyCode, flags: .maskCommand, pauseAfter: 0)?.key else { return }
        key.post { $0.post(tap: .cgSessionEventTap) }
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
