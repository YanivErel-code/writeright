import AppKit
import ApplicationServices
import Carbon.HIToolbox
import IOKit
import WriteRightCore

public let kWriteRightEventTag: Int64 = 0x5752_4954

public struct FocusedContext {
    public let appBundleId: String
    public let appName: String
    public let isSecureField: Bool
    public let isTerminalApp: Bool
    public let element: AXUIElement?
    /// Accessibility role of the focused element (e.g. `AXTextField`, `AXTextArea`), when known.
    public let elementRole: String?
    public let selectedText: String?
    public let fullValue: String?
    public let caretUTF16Location: Int?
    public let isValueSettable: Bool
    public let isSelectedTextSettable: Bool
    /// The part of the focused element that is on screen, in AppKit coordinates. A text view
    /// inside a scroll view reports its whole document; this is what of it can be seen. An empty
    /// rectangle (`CGRect.null`) when it is scrolled out of sight; nil when the app does not tell
    /// the frame, and for a terminal: there `TerminalScreen` finds the line that is typed, once it
    /// has been seen on screen.
    public let elementScreenFrame: CGRect?
    /// Where the caret is, when the element tells it.
    public let caretRect: CGRect?
    /// The window the element is in.
    public let windowFrame: CGRect?
}

public enum AccessibilityContext {
    private static var enabledManualAXPIDs: Set<pid_t> = []

    public static func isTrusted(prompt: Bool = false) -> Bool {
        if prompt {
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            return AXIsProcessTrustedWithOptions(options)
        }
        return AXIsProcessTrusted()
    }

    public static func openAccessibilitySettings() {
        _ = isTrusted(prompt: true)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Wakes up Chromium (Chrome/Brave/Arc) and Electron (Slack/WhatsApp/Claude/VS Code)
    /// accessibility trees so they expose AXTextArea, AXValue, AXStaticText leaves, and AXBoundsForRange.
    public static func enableManualAccessibilityIfNeeded(for app: NSRunningApplication?) {
        guard AXIsProcessTrusted(), let pid = app?.processIdentifier else { return }
        guard !enabledManualAXPIDs.contains(pid) else { return }
        enabledManualAXPIDs.insert(pid)
        let appEl = AXUIElementCreateApplication(pid)
        AXUIElementSetAttributeValue(appEl, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(appEl, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
    }

    /// Bounds every Accessibility call this process makes. All of them run on the main thread, which
    /// also services the keyboard event tap, so the default 6-second timeout would freeze typing
    /// system-wide whenever the frontmost app stops answering Accessibility requests.
    public static func configureMessagingTimeout(seconds: Float = 0.35) {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), seconds)
    }

    private static var madeForIPad: [URL: Bool] = [:]

    /// True for an app that was made for the iPad and runs on the Mac (Messages, among others). Its text boxes are UIKit's, which differ
    /// from those of a Mac app in more than one way. It says so in the description every app carries; looked at once for each app.
    public static func isMadeForIPad(_ app: NSRunningApplication?) -> Bool {
        guard let url = app?.bundleURL else { return false }
        if let known = madeForIPad[url] { return known }
        let isIt = Bundle(url: url)?.object(forInfoDictionaryKey: "UIDeviceFamily") != nil
        madeForIPad[url] = isIt
        return isIt
    }

    /// Roles whose whole value is one plain string, so rewriting `AXValue` cannot destroy rich-text
    /// formatting, attachments or the undo history the way it does in a multi-line text view.
    public static func isPlainSingleLineTextRole(_ role: String?) -> Bool {
        role == (kAXTextFieldRole as String) || role == (kAXComboBoxRole as String)
    }

    /// True when the whole value of this element may be replaced at once. Never in an app that was made for the iPad: it is not told.
    static func isOneLine(_ element: AXUIElement, role: String?, holding text: String) -> Bool {
        guard isPlainSingleLineTextRole(role), !isMadeForIPad(NSWorkspace.shared.frontmostApplication) else { return false }
        func letter(_ place: Int) -> CGRect? { queryBounds(for: NSRange(location: place, length: 1), on: element, clippedTo: nil) }
        return !TextFieldShape.standsOnSeveralLines(text, first: letter(0), last: letter(text.utf16.count - 1))
    }

    /// The last `maxUTF16Length` UTF-16 units of the focused element's text, read with
    /// `AXStringForRange` so a terminal's whole scrollback is never copied. Returns nil when the
    /// element does not expose its text through Accessibility.
    public static func focusedElementTextTail(maxUTF16Length: Int = 800) -> String? {
        guard AXIsProcessTrusted(),
              let element = copyFocusedElement(for: NSWorkspace.shared.frontmostApplication)
        else { return nil }

        var countRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXNumberOfCharactersAttribute as CFString, &countRef) == .success,
           let total = (countRef as? NSNumber)?.intValue, total > 0
        {
            let length = min(total, maxUTF16Length)
            var cfRange = CFRange(location: total - length, length: length)
            if let axRange = AXValueCreate(.cfRange, &cfRange) {
                var strRef: CFTypeRef?
                let err = AXUIElementCopyParameterizedAttributeValue(
                    element,
                    kAXStringForRangeParameterizedAttribute as CFString,
                    axRange,
                    &strRef
                )
                if err == .success, let str = strRef as? String {
                    return str
                }
            }
        }
        if let value = copyStringAttribute(element, kAXValueAttribute as CFString), !value.isEmpty {
            return String(value.suffix(maxUTF16Length))
        }
        return nil
    }

    /// Other apps decide what their Accessibility attributes contain, and a Swift cast to a Core
    /// Foundation type checks nothing at run time. Check the type before treating a value as one.
    static func axValue(_ ref: CFTypeRef?) -> AXValue? {
        guard let ref, CFGetTypeID(ref) == AXValueGetTypeID() else { return nil }
        return (ref as! AXValue)
    }

    static func axElement(_ ref: CFTypeRef?) -> AXUIElement? {
        guard let ref, CFGetTypeID(ref) == AXUIElementGetTypeID() else { return nil }
        return (ref as! AXUIElement)
    }

    /// What is really in the focused element right before the caret.
    public struct CaretContext {
        public let kind: FocusKind
        /// A multi-line text area or editable document, as opposed to a one-line field (search box,
        /// address bar, user name, file name) where a leading capital is usually unwanted.
        public let isMultiLineText: Bool
        /// The text immediately before the caret, nil when it cannot be read.
        public let textBeforeCaret: String?
        /// True when `textBeforeCaret` starts at the very beginning of the element's text.
        public let reachesFieldStart: Bool
        /// True for a field that offers a list to choose from: people to write to, pages, what was searched before. Only
        /// looked for when asked.
        public var offersAList = false
    }

    /// Reads the focused element's kind and up to `maxUTF16Length` units of text before the caret.
    /// The live typo fixer uses this, not its own record of keystrokes, to decide what to delete:
    /// the keystroke log goes stale on every click, arrow key, paste or autocomplete, and
    /// Backspaces computed from stale text delete the wrong characters.
    /// - Parameter looksForAList: Return is about to be pressed, and may choose from a list (`CaretContext.offersAList`).
    public static func caretContext(maxUTF16Length: Int = 240, looksForAList: Bool = false) -> CaretContext {
        var offersAList = false
        func context(_ kind: FocusKind, multiLine: Bool = false, _ text: String? = nil, _ atStart: Bool = false) -> CaretContext {
            CaretContext(kind: kind, isMultiLineText: multiLine, textBeforeCaret: text, reachesFieldStart: atStart, offersAList: offersAList)
        }
        guard AXIsProcessTrusted(),
              let element = copyFocusedElement(for: NSWorkspace.shared.frontmostApplication)
        else { return context(.other) }

        let role = copyStringAttribute(element, kAXRoleAttribute as CFString)
        let subrole = copyStringAttribute(element, kAXSubroleAttribute as CFString)
        if subrole == (kAXSecureTextFieldSubrole as String) || subrole == "AXSecureTextField"
            || role == "AXSecureTextField"
        {
            return context(.secure)
        }
        guard isEditableTextElement(role: role, element: element) else { return context(.other) }
        let multiLine = !isPlainSingleLineTextRole(role) || TextFieldShape.isMessageBox(identifier: copyStringAttribute(element, kAXIdentifierAttribute as CFString))
        if looksForAList {
            // A search field and a combo box always may. A text field can say of itself that it is expanded, which is meant for a list
            // that is open below it. One that does not say so is not recognised.
            offersAList = role == (kAXComboBoxRole as String) || subrole == (kAXSearchFieldSubrole as String)
                || isExpanded(element)
        }

        var rangeRef: CFTypeRef?
        var selection = CFRange(location: 0, length: 0)
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &rangeRef) == .success,
              let rangeValue = axValue(rangeRef),
              AXValueGetValue(rangeValue, .cfRange, &selection),
              selection.location >= 0, selection.length == 0
        else { return context(.editableText, multiLine: multiLine) }

        let start = max(0, selection.location - maxUTF16Length)
        let length = selection.location - start
        if length == 0 {
            return context(.editableText, multiLine: multiLine, "", true)
        }
        var wanted = CFRange(location: start, length: length)
        if let axRange = AXValueCreate(.cfRange, &wanted) {
            var stringRef: CFTypeRef?
            if AXUIElementCopyParameterizedAttributeValue(
                element,
                kAXStringForRangeParameterizedAttribute as CFString,
                axRange,
                &stringRef
            ) == .success, let text = stringRef as? String {
                return context(.editableText, multiLine: multiLine, text, start == 0)
            }
        }
        if let value = copyStringAttribute(element, kAXValueAttribute as CFString) {
            let whole = value as NSString
            if selection.location <= whole.length {
                let text = whole.substring(with: NSRange(location: start, length: length))
                return context(.editableText, multiLine: multiLine, text, start == 0)
            }
        }
        return context(.editableText, multiLine: multiLine)
    }

    private static func isExpanded(_ element: AXUIElement) -> Bool {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, kAXExpandedAttribute as CFString, &value) == .success && (value as? NSNumber)?.boolValue == true
    }

    public enum FocusKind: Equatable {
        /// A password field
        case secure
        /// A text field, text area or editable web document: typed characters become text here
        case editableText
        /// Anything else: a canvas, list, button, game view, remote screen, or nothing at all
        case other
    }

    private static let editableTextRoles: Set<String> = [
        kAXTextFieldRole as String, kAXTextAreaRole as String, kAXComboBoxRole as String
    ]

    /// True when keys typed into this element become text in it. Text fields and text areas always;
    /// a web area only when the page itself is editable (a mail composer), never an ordinary page.
    public static func isEditableTextElement(role: String?, element: AXUIElement?) -> Bool {
        guard let role else { return false }
        if editableTextRoles.contains(role) { return true }
        if role == "AXWebArea", let element {
            var settable: DarwinBoolean = false
            return AXUIElementIsAttributeSettable(element, kAXValueAttribute as CFString, &settable) == .success
                && settable.boolValue
        }
        return false
    }

    /// What kind of element has keyboard focus. Typed text is only ever rewritten in `.editableText`:
    /// elsewhere a key press is a command (a tool shortcut, a list selection, a game key) or goes to
    /// a screen this app cannot see, and a "correction" would send Backspace into it.
    public static func focusedElementKind() -> FocusKind {
        guard AXIsProcessTrusted(),
              let element = copyFocusedElement(for: NSWorkspace.shared.frontmostApplication)
        else { return .other }
        let role = copyStringAttribute(element, kAXRoleAttribute as CFString)
        let subrole = copyStringAttribute(element, kAXSubroleAttribute as CFString)
        if subrole == (kAXSecureTextFieldSubrole as String) || subrole == "AXSecureTextField"
            || role == "AXSecureTextField"
        {
            return .secure
        }
        return isEditableTextElement(role: role, element: element) ? .editableText : .other
    }

    /// The app that has switched secure keyboard entry on, when macOS names it. While it is on, no
    /// key press reaches any other app.
    public static func secureInputHolder() -> NSRunningApplication? {
        secureInputProcess().flatMap { NSRunningApplication(processIdentifier: $0) }
    }

    /// The process that holds secure keyboard entry, nil while it is off. For any thread
    /// (`IsSecureEventInputEnabled` is documented as not thread safe).
    nonisolated static func secureInputProcess() -> pid_t? {
        let root = IORegistryGetRootEntry(kIOMainPortDefault)
        defer { IOObjectRelease(root) }
        guard let sessions = IORegistryEntryCreateCFProperty(
            root, "IOConsoleUsers" as CFString, kCFAllocatorDefault, 0
        )?.takeRetainedValue() as? [[String: Any]] else { return nil }
        for session in sessions {
            if let pid = (session["kCGSSessionSecureInputPID"] as? NSNumber)?.int32Value, pid > 0 {
                return pid
            }
        }
        return nil
    }

    public static func isSecureInputActive() -> Bool {
        if IsSecureEventInputEnabled() {
            return true
        }
        return isFocusedElementSecure()
    }

    public static func isFocusedElementSecure() -> Bool {
        guard AXIsProcessTrusted() else { return false }
        let frontApp = NSWorkspace.shared.frontmostApplication
        guard let element = copyFocusedElement(for: frontApp) else { return false }

        if let subrole = copyStringAttribute(element, kAXSubroleAttribute as CFString),
           subrole == (kAXSecureTextFieldSubrole as String) || subrole == "AXSecureTextField"
        {
            return true
        }
        if let role = copyStringAttribute(element, kAXRoleAttribute as CFString),
           role == "AXSecureTextField"
        {
            return true
        }
        return false
    }

    /// Queries kAXFocusedUIElementAttribute on the frontmost app element first (most reliable
    /// when non-activating floating panels exist), falling back to system-wide AXUIElement.
    public static func copyFocusedElement(for app: NSRunningApplication?) -> AXUIElement? {
        guard AXIsProcessTrusted() else { return nil }
        if let pid = app?.processIdentifier {
            let appEl = AXUIElementCreateApplication(pid)
            var focusedRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(appEl, kAXFocusedUIElementAttribute as CFString, &focusedRef) == .success,
               let focused = axElement(focusedRef)
            {
                return focused
            }
        }
        let systemWide = AXUIElementCreateSystemWide()
        var focusedRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focusedRef) == .success,
           let focused = axElement(focusedRef)
        {
            return focused
        }
        return nil
    }

    /// Reads the text of an AXUIElement, using AXValue first and falling back to
    /// AXNumberOfCharacters + AXStringForRange for Chromium contenteditable elements (e.g. Gmail).
    public static func readElementText(_ element: AXUIElement) -> String? {
        if let val = copyStringAttribute(element, kAXValueAttribute as CFString), !val.isEmpty {
            return val
        }
        var countRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXNumberOfCharactersAttribute as CFString, &countRef) == .success,
           let num = countRef as? NSNumber
        {
            let count = min(num.intValue, 4000)
            if count > 0 {
                var cfRange = CFRange(location: 0, length: count)
                if let axRange = AXValueCreate(.cfRange, &cfRange) {
                    var strRef: CFTypeRef?
                    let err = AXUIElementCopyParameterizedAttributeValue(
                        element,
                        kAXStringForRangeParameterizedAttribute as CFString,
                        axRange,
                        &strRef
                    )
                    if err == .success, let str = strRef as? String, !str.isEmpty {
                        return str
                    }
                }
            }
        }
        return nil
    }

    /// The text without what the system only proposes. While somebody types, it may show the rest of the word or of the sentence in grey
    /// behind the cursor ("on my way h|ome"). For other programs that stands in the text like all the rest, with a mark.
    private static func withoutProposal(_ text: String, caret: Int?, in element: AXUIElement) -> String {
        guard let caret else { return text }
        let proposed = lettersProposed(behind: caret, in: element, holding: text.utf16.count)
        return proposed == 0 ? text : (text as NSString).replacingCharacters(in: NSRange(location: caret, length: proposed), with: "")
    }

    /// How many of the letters right behind the caret the system only proposes.
    /// - Parameter length: how long the text is, with them.
    static func lettersProposed(behind caret: Int, in element: AXUIElement, holding length: Int) -> Int {
        guard caret < length else { return 0 }
        var behind = CFRange(location: caret, length: min(length - caret, 200))
        var ref: CFTypeRef?
        guard let range = AXValueCreate(.cfRange, &behind),
              AXUIElementCopyParameterizedAttributeValue(element, kAXAttributedStringForRangeParameterizedAttribute as CFString, range, &ref) == .success,
              let marked = ref as? NSAttributedString, marked.length > 0
        else { return 0 }
        var proposed = NSRange()
        let proposal = NSAttributedString.Key(NSAccessibilityTextCompletionAttribute)
        return marked.attribute(proposal, at: 0, longestEffectiveRange: &proposed, in: NSRange(location: 0, length: marked.length)) == nil ? 0 : proposed.length
    }

    /// What was typed into the element, without a proposal of the system.
    static func typedText(in element: AXUIElement) -> String? {
        readElementText(element).map { withoutProposal($0, caret: caretLocation(in: element), in: element) }
    }

    /// Where the caret is, in UTF-16 units from the start of the text. Nil while something is selected.
    static func caretLocation(in element: AXUIElement) -> Int? {
        var ref: CFTypeRef?
        var selection = CFRange(location: -1, length: 0)
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &ref) == .success,
              let value = axValue(ref), AXValueGetValue(value, .cfRange, &selection), selection.location >= 0, selection.length == 0
        else { return nil }
        return selection.location
    }

    /// Where this sentence is, when it is in what is selected.
    static func place(of sentence: String, inSelectionOf element: AXUIElement, holding text: String) -> NSRange? {
        var ref: CFTypeRef?
        var selected = CFRange()
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &ref) == .success,
              let value = axValue(ref), AXValueGetValue(value, .cfRange, &selected),
              selected.location >= 0, selected.length > 0, selected.location + selected.length <= text.utf16.count
        else { return nil }
        let found = (text as NSString).range(of: sentence, range: NSRange(location: selected.location, length: selected.length))
        return found.location == NSNotFound ? nil : found
    }

    /// Selects this part of the text, or places the caret for a part without a length. False when the element does not do it.
    static func select(_ part: NSRange, in element: AXUIElement) -> Bool {
        var wanted = CFRange(location: part.location, length: part.length), selected = CFRange()
        var ref: CFTypeRef?
        guard let value = AXValueCreate(.cfRange, &wanted),
              AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, value) == .success,
              AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &ref) == .success,
              let now = axValue(ref), AXValueGetValue(now, .cfRange, &selected)
        else { return false }
        return selected.location == part.location && selected.length == part.length
    }

    public static func readSelectedText(_ element: AXUIElement) -> String? {
        copyStringAttribute(element, kAXSelectedTextAttribute as CFString)
    }

    /// - Parameter readsText: false for something that is only to be placed beside the field: then
    ///   the text and the selection in it are not read.
    /// - Parameter readsPlaces: false for a text that is only to be sent to the model. Then the app in
    ///   front is asked a third of the questions: this happens between two words of somebody typing.
    public static func captureFocusedContext(readsText: Bool = true, readsPlaces: Bool = true) -> FocusedContext {
        let frontApp = NSWorkspace.shared.frontmostApplication
        let bundleId = frontApp?.bundleIdentifier ?? ""
        let appName = frontApp?.localizedName ?? "App"
        let isTerminal = KeystrokeBuffer.terminalBundleIDs.contains(bundleId)

        let windowFrame = readsPlaces ? frontApp.flatMap { AXGeometry.focusedWindow(pid: $0.processIdentifier)?.frame } : nil

        if IsSecureEventInputEnabled() {
            return FocusedContext(
                appBundleId: bundleId,
                appName: appName,
                isSecureField: true,
                isTerminalApp: isTerminal,
                element: nil,
                elementRole: nil,
                selectedText: nil,
                fullValue: nil,
                caretUTF16Location: nil,
                isValueSettable: false,
                isSelectedTextSettable: false,
                elementScreenFrame: nil,
                caretRect: nil,
                windowFrame: windowFrame
            )
        }

        guard AXIsProcessTrusted() else {
            return FocusedContext(
                appBundleId: bundleId,
                appName: appName,
                isSecureField: false,
                isTerminalApp: isTerminal,
                element: nil,
                elementRole: nil,
                selectedText: nil,
                fullValue: nil,
                caretUTF16Location: nil,
                isValueSettable: false,
                isSelectedTextSettable: false,
                elementScreenFrame: nil,
                caretRect: nil,
                windowFrame: windowFrame
            )
        }

        enableManualAccessibilityIfNeeded(for: frontApp)

        let element = copyFocusedElement(for: frontApp)

        var isSecure = false
        var elementRole: String?
        var selectedText: String?
        var fullValue: String?
        var caretLoc: Int?
        var isValueSettable = false
        var isSelectedTextSettable = false
        var elementScreenFrame: CGRect?
        var caretRect: CGRect?

        if let element {
            let subrole = copyStringAttribute(element, kAXSubroleAttribute as CFString)
            let role = copyStringAttribute(element, kAXRoleAttribute as CFString)
            elementRole = role
            if subrole == (kAXSecureTextFieldSubrole as String)
                || subrole == "AXSecureTextField"
                || role == "AXSecureTextField"
            {
                isSecure = true
            }

            if !isSecure {
                if readsText, readsPlaces {
                    selectedText = copyStringAttribute(element, kAXSelectedTextAttribute as CFString)
                }

                var rangeRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &rangeRef) == .success,
                   let rangeRef
                {
                    var cfRange = CFRange(location: 0, length: 0)
                    if let rangeRefValue = axValue(rangeRef), AXValueGetValue(rangeRefValue, .cfRange, &cfRange), cfRange.location >= 0 {
                        caretLoc = cfRange.location
                    }
                }

                if readsText, !isTerminal {
                    fullValue = readElementText(element).map { withoutProposal($0, caret: caretLoc, in: element) }
                }

                var valSettable: DarwinBoolean = false
                if readsPlaces, AXUIElementIsAttributeSettable(element, kAXValueAttribute as CFString, &valSettable) == .success {
                    isValueSettable = valSettable.boolValue
                }

                var selSettable: DarwinBoolean = false
                if readsPlaces, AXUIElementIsAttributeSettable(element, kAXSelectedTextAttribute as CFString, &selSettable) == .success {
                    isSelectedTextSettable = selSettable.boolValue
                }

                if readsPlaces, !isTerminal {
                    if let rawFrame = copyAXFrame(element), rawFrame.width > 10 && rawFrame.height > 10 {
                        // Underlines are clipped to this and nothing is placed over it, so it has
                        // to be what can be seen of the field, not the whole document.
                        elementScreenFrame = AXGeometry.visibleFrame(
                            of: element,
                            frame: convertQuartzToAppKit(rawFrame),
                            window: windowFrame
                        ) ?? .null
                    }
                    caretRect = AXGeometry.caretFrame(of: element)
                }
            }
        }

        return FocusedContext(
            appBundleId: bundleId,
            appName: appName,
            isSecureField: isSecure,
            isTerminalApp: isTerminal,
            element: element,
            elementRole: elementRole,
            selectedText: selectedText,
            fullValue: fullValue,
            caretUTF16Location: caretLoc,
            isValueSettable: isValueSettable,
            isSelectedTextSettable: isSelectedTextSettable,
            elementScreenFrame: elementScreenFrame,
            caretRect: caretRect,
            windowFrame: windowFrame
        )
    }

    /// Queries exact screen rectangles (in AppKit bottom-left coordinates) for UTF-16 character ranges
    /// inside an AXUIElement, clipped to the visible field frame.
    /// Automatically falls back to descendant `AXStaticText` leaf nodes for Chrome/Gmail/Electron
    /// `contenteditable` elements where the parent `AXTextArea` returns `0x0` bounds!
    public static func screenRectsForUTF16Ranges(
        _ ranges: [NSRange],
        in element: AXUIElement,
        fullText: String? = nil,
        clippedTo clipFrame: CGRect?
    ) -> [CGRect] {
        guard AXIsProcessTrusted(), !ranges.isEmpty else { return [] }

        // 1. Try direct AXBoundsForRange on the element itself (works for AppKit NSTextView, Safari, etc.)
        var directRects: [CGRect] = []
        for r in ranges {
            if let rect = queryBounds(for: r, on: element, clippedTo: clipFrame) {
                directRects.append(rect)
            }
        }
        if directRects.count == ranges.count {
            return directRects
        }

        // 2. Fallback for Chromium / Gmail / Electron: walk descendant AXStaticText leaf nodes
        let text = fullText ?? readElementText(element) ?? ""
        let nsFull = text as NSString
        guard nsFull.length > 0 else { return directRects }

        var leaves: [(AXUIElement, String)] = []
        collectStaticTextLeaves(element, depth: 0, out: &leaves)
        guard !leaves.isEmpty else { return directRects }

        var searchCursor = 0
        var mappedLeaves: [(AXUIElement, NSRange)] = []
        for (leafEl, leafStr) in leaves {
            guard searchCursor < nsFull.length else { break }
            let searchRange = NSRange(location: searchCursor, length: nsFull.length - searchCursor)
            let found = nsFull.range(of: leafStr, options: [], range: searchRange)
            if found.location != NSNotFound {
                mappedLeaves.append((leafEl, found))
                searchCursor = found.location + found.length
            }
        }
        guard !mappedLeaves.isEmpty else { return directRects }

        var leafResolvedRects: [CGRect] = []
        for target in ranges {
            guard target.location >= 0, target.length > 0 else { continue }
            var combinedRect: CGRect?
            for (leafEl, leafRange) in mappedLeaves {
                let inter = NSIntersectionRange(target, leafRange)
                guard inter.length > 0 else { continue }
                let localRange = NSRange(location: inter.location - leafRange.location, length: inter.length)
                let rect = queryBounds(for: localRange, on: leafEl, clippedTo: clipFrame)
                    ?? clippedFrame(of: leafEl, clippedTo: clipFrame)
                if let rect {
                    combinedRect = combinedRect.map { $0.union(rect) } ?? rect
                }
            }
            if let combinedRect {
                leafResolvedRects.append(combinedRect)
            }
        }

        return leafResolvedRects.isEmpty ? directRects : leafResolvedRects
    }

    private static func collectStaticTextLeaves(
        _ root: AXUIElement,
        depth: Int,
        out: inout [(AXUIElement, String)]
    ) {
        if depth > 10 || out.count > 250 { return }
        let role = copyStringAttribute(root, kAXRoleAttribute as CFString) ?? ""
        if role == "AXStaticText", let val = copyStringAttribute(root, kAXValueAttribute as CFString), !val.isEmpty {
            out.append((root, val))
            return
        }
        var kidsRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(root, kAXChildrenAttribute as CFString, &kidsRef) == .success,
           let kids = kidsRef as? [AXUIElement]
        {
            for kid in kids {
                collectStaticTextLeaves(kid, depth: depth + 1, out: &out)
            }
        }
    }

    private static func queryBounds(
        for range: NSRange,
        on element: AXUIElement,
        clippedTo clipFrame: CGRect?
    ) -> CGRect? {
        guard range.location >= 0, range.length > 0 else { return nil }
        var cf = CFRange(location: range.location, length: range.length)
        guard let axRange = AXValueCreate(.cfRange, &cf) else { return nil }
        var boundsRef: CFTypeRef?
        let err = AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXBoundsForRangeParameterizedAttribute as CFString,
            axRange,
            &boundsRef
        )
        guard err == .success, let boundsRef else { return nil }
        var qRect = CGRect.zero
        guard let boundsRefValue = axValue(boundsRef), AXValueGetValue(boundsRefValue, .cgRect, &qRect) else { return nil }
        guard qRect.width >= 2 && qRect.height >= 4 && qRect.height <= 140 else { return nil }

        let appKitRect = convertQuartzToAppKit(qRect)
        return applyClip(appKitRect, to: clipFrame)
    }

    private static func clippedFrame(of element: AXUIElement, clippedTo clipFrame: CGRect?) -> CGRect? {
        guard let qRect = copyAXFrame(element),
              qRect.width >= 2 && qRect.height >= 4 && qRect.height <= 140
        else { return nil }
        return applyClip(convertQuartzToAppKit(qRect), to: clipFrame)
    }

    private static func applyClip(_ appKitRect: CGRect, to clipFrame: CGRect?) -> CGRect? {
        if let clip = clipFrame {
            let paddedClip = clip.insetBy(dx: -4, dy: -4)
            guard appKitRect.intersects(paddedClip) else { return nil }
            let clipped = appKitRect.intersection(paddedClip)
            return (clipped.width >= 2 && clipped.height >= 4) ? clipped : nil
        }
        return appKitRect
    }

    private static func copyStringAttribute(_ element: AXUIElement, _ attr: CFString) -> String? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, attr, &value)
        guard err == .success, let str = value as? String else { return nil }
        return str
    }

    private static func copyAXFrame(_ element: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posRef, let sizeRef
        else { return nil }

        var origin = CGPoint.zero
        var size = CGSize.zero
        guard let posRefValue = axValue(posRef), AXValueGetValue(posRefValue, .cgPoint, &origin),
              let sizeRefValue = axValue(sizeRef), AXValueGetValue(sizeRefValue, .cgSize, &size)
        else { return nil }

        return CGRect(origin: origin, size: size)
    }

    /// Accessibility coordinates use top-left of the primary screen; AppKit windows use bottom-left.
    public static func convertQuartzToAppKit(_ quartzRect: CGRect) -> CGRect {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? NSScreen.main?.frame.height ?? 900
        let flippedY = primaryHeight - quartzRect.origin.y - quartzRect.size.height
        return CGRect(x: quartzRect.origin.x, y: flippedY, width: quartzRect.size.width, height: quartzRect.size.height)
    }
}
