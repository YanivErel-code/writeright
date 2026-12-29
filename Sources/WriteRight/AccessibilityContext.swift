import AppKit
import ApplicationServices
import Carbon.HIToolbox
import WriteRightCore

public let kWriteRightEventTag: Int64 = 0x5752_4954

public struct FocusedContext {
    public let appBundleId: String
    public let appName: String
    public let isSecureField: Bool
    public let isTerminalApp: Bool
    public let element: AXUIElement?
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
               let focusedRef
            {
                return (focusedRef as! AXUIElement)
            }
        }
        let systemWide = AXUIElementCreateSystemWide()
        var focusedRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focusedRef) == .success,
           let focusedRef
        {
            return (focusedRef as! AXUIElement)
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
                    if AXValueGetValue(rangeRef as! AXValue, .cfRange, &cfRange), cfRange.location >= 0 {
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
        guard AXValueGetValue(boundsRef as! AXValue, .cgRect, &qRect) else { return nil }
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
                if AXValueGetValue(boundsRef as! AXValue, .cgRect, &rect),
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
              let frame = copyAXFrame(winRef as! AXUIElement),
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
        guard AXValueGetValue(posRef as! AXValue, .cgPoint, &origin),
              AXValueGetValue(sizeRef as! AXValue, .cgSize, &size)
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
