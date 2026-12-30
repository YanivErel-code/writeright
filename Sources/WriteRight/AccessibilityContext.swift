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
    public let elementScreenFrame: CGRect?
    public let anchorRect: CGRect?
    public let badgeAnchorRect: CGRect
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

    /// Roles whose whole value is one plain string, so rewriting `AXValue` cannot destroy rich-text
    /// formatting, attachments or the undo history the way it does in a multi-line text view.
    public static func isPlainSingleLineTextRole(_ role: String?) -> Bool {
        role == (kAXTextFieldRole as String) || role == (kAXComboBoxRole as String)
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
    }

    /// Reads the focused element's kind and up to `maxUTF16Length` units of text before the caret.
    /// The live typo fixer uses this, not its own record of keystrokes, to decide what to delete:
    /// the keystroke log goes stale on every click, arrow key, paste or autocomplete, and
    /// Backspaces computed from stale text delete the wrong characters.
    public static func caretContext(maxUTF16Length: Int = 240) -> CaretContext {
        func context(_ kind: FocusKind, multiLine: Bool = false, _ text: String? = nil, _ atStart: Bool = false) -> CaretContext {
            CaretContext(kind: kind, isMultiLineText: multiLine, textBeforeCaret: text, reachesFieldStart: atStart)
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
        let multiLine = !isPlainSingleLineTextRole(role)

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
        let root = IORegistryGetRootEntry(kIOMainPortDefault)
        defer { IOObjectRelease(root) }
        guard let sessions = IORegistryEntryCreateCFProperty(
            root, "IOConsoleUsers" as CFString, kCFAllocatorDefault, 0
        )?.takeRetainedValue() as? [[String: Any]] else { return nil }
        for session in sessions {
            if let pid = (session["kCGSSessionSecureInputPID"] as? NSNumber)?.int32Value, pid > 0 {
                return NSRunningApplication(processIdentifier: pid)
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

    public static func readSelectedText(_ element: AXUIElement) -> String? {
        copyStringAttribute(element, kAXSelectedTextAttribute as CFString)
    }

    public static func captureFocusedContext() -> FocusedContext {
        let frontApp = NSWorkspace.shared.frontmostApplication
        let bundleId = frontApp?.bundleIdentifier ?? ""
        let appName = frontApp?.localizedName ?? "App"
        let isTerminal = KeystrokeBuffer.terminalBundleIDs.contains(bundleId)

        let defaultBadge = fallbackBadgeAnchor(for: frontApp)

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
                anchorRect: nil,
                badgeAnchorRect: defaultBadge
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
                anchorRect: fallbackWindowAnchor(for: frontApp),
                badgeAnchorRect: defaultBadge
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
        var anchorRect: CGRect?
        var badgeAnchorRect = defaultBadge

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
                selectedText = copyStringAttribute(element, kAXSelectedTextAttribute as CFString)

                var rangeRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &rangeRef) == .success,
                   let rangeRef
                {
                    var cfRange = CFRange(location: 0, length: 0)
                    if let rangeRefValue = axValue(rangeRef), AXValueGetValue(rangeRefValue, .cfRange, &cfRange), cfRange.location >= 0 {
                        caretLoc = cfRange.location
                    }
                }

                if !isTerminal {
                    fullValue = readElementText(element)
                }

                var valSettable: DarwinBoolean = false
                if AXUIElementIsAttributeSettable(element, kAXValueAttribute as CFString, &valSettable) == .success {
                    isValueSettable = valSettable.boolValue
                }

                var selSettable: DarwinBoolean = false
                if AXUIElementIsAttributeSettable(element, kAXSelectedTextAttribute as CFString, &selSettable) == .success {
                    isSelectedTextSettable = selSettable.boolValue
                }

                if !isTerminal {
                    if let rawFrame = copyAXFrame(element), rawFrame.width > 10 && rawFrame.height > 10 {
                        let appKitFrame = convertQuartzToAppKit(rawFrame)
                        elementScreenFrame = appKitFrame
                        if appKitFrame.width >= 120 && appKitFrame.height >= 26 {
                            badgeAnchorRect = CGRect(
                                x: appKitFrame.maxX - 80,
                                y: appKitFrame.minY + 10,
                                width: 68,
                                height: 32
                            )
                        }
                    }
                    anchorRect = caretOrElementAnchor(for: element)
                }
            }
        }

        if anchorRect == nil {
            anchorRect = fallbackWindowAnchor(for: frontApp)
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
            anchorRect: anchorRect,
            badgeAnchorRect: badgeAnchorRect
        )
    }

    /// Places the `[✦ 1]` badge cleanly at the right edge of the text field, vertically aligned
    /// with the flagged line so in tall compose boxes (like Gmail) it stays right beside the text.
    public static func alignedBadgeAnchor(
        elementScreenFrame: CGRect?,
        firstSpanRect: CGRect?,
        fallback: CGRect
    ) -> CGRect {
        guard let frame = elementScreenFrame, frame.width >= 120, frame.height >= 26 else {
            return fallback
        }
        let x = frame.maxX - 80
        let y: CGFloat
        if let span = firstSpanRect {
            let desiredY = span.minY - 8
            y = min(max(desiredY, frame.minY + 8), frame.maxY - 40)
        } else {
            y = frame.minY + 10
        }
        return CGRect(x: x, y: y, width: 68, height: 32)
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

    private static func caretOrElementAnchor(for element: AXUIElement) -> CGRect? {
        var rangeRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &rangeRef) == .success,
           let rangeRef
        {
            var boundsRef: CFTypeRef?
            let err = AXUIElementCopyParameterizedAttributeValue(
                element,
                kAXBoundsForRangeParameterizedAttribute as CFString,
                rangeRef,
                &boundsRef
            )
            if err == .success, let boundsRef {
                var rect = CGRect.zero
                if let boundsRefValue = axValue(boundsRef), AXValueGetValue(boundsRefValue, .cgRect, &rect),
                   rect.size.height > 0 && rect.size.height < 200
                {
                    return convertQuartzToAppKit(rect)
                }
            }
        }

        if let frame = copyAXFrame(element), frame.width > 10 && frame.height > 10 {
            let appKitFrame = convertQuartzToAppKit(frame)
            return CGRect(x: appKitFrame.minX + 12, y: appKitFrame.minY, width: 20, height: 22)
        }
        return nil
    }

    private static func fallbackWindowAnchor(for app: NSRunningApplication?) -> CGRect? {
        if let win = focusedWindowAppKitFrame(for: app) {
            return CGRect(x: win.maxX - 420, y: win.minY + 44, width: 24, height: 24)
        }
        let visible = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        return CGRect(x: visible.maxX - 420, y: visible.minY + 54, width: 24, height: 24)
    }

    private static func fallbackBadgeAnchor(for app: NSRunningApplication?) -> CGRect {
        if let win = focusedWindowAppKitFrame(for: app) {
            return CGRect(x: win.maxX - 88, y: win.minY + 20, width: 68, height: 32)
        }
        let visible = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        return CGRect(x: visible.maxX - 88, y: visible.minY + 28, width: 68, height: 32)
    }

    private static func focusedWindowAppKitFrame(for app: NSRunningApplication?) -> CGRect? {
        guard let pid = app?.processIdentifier, AXIsProcessTrusted() else { return nil }
        let appEl = AXUIElementCreateApplication(pid)
        var winRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appEl, kAXFocusedWindowAttribute as CFString, &winRef) == .success,
              let winRef,
              let windowElement = axElement(winRef), let frame = copyAXFrame(windowElement),
              frame.width > 100 && frame.height > 80
        else { return nil }
        return convertQuartzToAppKit(frame)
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
