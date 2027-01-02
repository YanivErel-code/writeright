import AppKit
import ApplicationServices
import WriteRightCore

/// Positions, sizes and kinds of another app's elements, read through Accessibility.
///
/// Nothing in this file reads what an element contains: no value, no title, no selected text. It
/// asks where an element is, what kind it is (its role), how many children it has, and where a
/// character sits. That is all the placement of the badge needs.
enum AXGeometry {
    /// Other apps decide what their attributes hold, and a Swift cast to a Core Foundation type
    /// checks nothing at run time: check the type first.
    static func element(_ ref: CFTypeRef?) -> AXUIElement? {
        guard let ref, CFGetTypeID(ref) == AXUIElementGetTypeID() else { return nil }
        return (ref as! AXUIElement)
    }

    static func value(_ ref: CFTypeRef?) -> AXValue? {
        guard let ref, CFGetTypeID(ref) == AXValueGetTypeID() else { return nil }
        return (ref as! AXValue)
    }

    static func role(of element: AXUIElement) -> String? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &ref) == .success else { return nil }
        return ref as? String
    }

    /// The element's frame as Accessibility gives it: origin at the top left of the main display.
    static func topLeftFrame(of element: AXUIElement) -> CGRect? {
        var positionRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &positionRef) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let position = value(positionRef), let size = value(sizeRef)
        else { return nil }
        var origin = CGPoint.zero
        var extent = CGSize.zero
        guard AXValueGetValue(position, .cgPoint, &origin), AXValueGetValue(size, .cgSize, &extent) else { return nil }
        return CGRect(origin: origin, size: extent)
    }

    /// The element's frame in AppKit screen coordinates (origin at the bottom left).
    static func frame(of element: AXUIElement) -> CGRect? {
        topLeftFrame(of: element).map(bottomLeft)
    }

    private static var mainDisplayHeight: CGFloat {
        NSScreen.screens.first?.frame.height ?? NSScreen.main?.frame.height ?? 900
    }

    static func bottomLeft(_ topLeft: CGRect) -> CGRect {
        CGRect(
            x: topLeft.origin.x,
            y: mainDisplayHeight - topLeft.origin.y - topLeft.size.height,
            width: topLeft.size.width,
            height: topLeft.size.height
        )
    }

    static func topLeft(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x, y: mainDisplayHeight - point.y)
    }

    /// The frame of the window that has the keyboard in the app `pid`.
    static func focusedWindow(pid: pid_t) -> (element: AXUIElement, frame: CGRect)? {
        focusedWindow(of: AXUIElementCreateApplication(pid))
    }

    /// - Parameter seconds: a time limit for the questions to the window, when the caller has one.
    static func focusedWindow(of app: AXUIElement, within seconds: Float? = nil) -> (element: AXUIElement, frame: CGRect)? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &ref) == .success,
              let window = element(ref)
        else { return nil }
        if let seconds {
            AXUIElementSetMessagingTimeout(window, seconds)
        }
        guard let frame = frame(of: window), frame.width > 100, frame.height > 80 else { return nil }
        return (window, frame)
    }

    /// The part of a text element that is on screen. A text view inside a scroll view reports the
    /// frame of its whole document; the scroll view around it and the window say how much of
    /// that can be seen. Nil when nothing of it can.
    /// - Parameter seconds: a time limit for the questions to the scroll view, when the caller
    ///   has one.
    static func visibleFrame(of element: AXUIElement, frame: CGRect, window: CGRect?, within seconds: Float? = nil) -> CGRect? {
        var scrollArea: CGRect?
        var ref: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXParentAttribute as CFString, &ref) == .success,
           let parent = self.element(ref)
        {
            if let seconds {
                AXUIElementSetMessagingTimeout(parent, seconds)
            }
            if role(of: parent) == (kAXScrollAreaRole as String) {
                scrollArea = self.frame(of: parent)
            }
        }
        return OverlayGround.visiblePart(of: frame, clippedBy: [scrollArea, window])
    }

    /// Where the caret is, when the element tells it.
    static func caretFrame(of element: AXUIElement) -> CGRect? {
        var rangeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &rangeRef) == .success,
              let rangeRef
        else { return nil }
        var boundsRef: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXBoundsForRangeParameterizedAttribute as CFString,
            rangeRef,
            &boundsRef
        ) == .success, let bounds = value(boundsRef) else { return nil }
        var rect = CGRect.zero
        guard AXValueGetValue(bounds, .cgRect, &rect), rect.height > 0, rect.height < 200 else { return nil }
        return bottomLeft(rect)
    }

    /// The usable part of the display that holds most of `rect`: without the menu bar and the Dock.
    @MainActor
    static func displayArea(holding rect: CGRect?) -> CGRect {
        let fallback = NSScreen.main ?? NSScreen.screens.first
        guard let rect, !rect.isNull, !rect.isInfinite else {
            return fallback?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        }
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let screen = NSScreen.screens.first { $0.frame.contains(center) }
            ?? NSScreen.screens.max { area($0.frame.intersection(rect)) < area($1.frame.intersection(rect)) }
            ?? fallback
        return screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
    }

    private static func area(_ rect: CGRect) -> CGFloat {
        rect.isNull ? 0 : rect.width * rect.height
    }
}

/// Asks the app in front the questions of a `GroundLook`, through Accessibility.
///
/// Every question gets its own short time limit, set on the reference it is asked through: on
/// this struct's own reference to the app, and on the elements the app hands back. The element
/// that is typed in is never asked through the reference the rest of WriteRight holds, which
/// keeps its own, longer limit.
struct AXGroundAsker: GroundQuestions {
    private let app: AXUIElement

    /// - Parameter pid: the app that owns the window (see `OverlayGround.processToAsk`).
    init(pid: pid_t) {
        app = AXUIElementCreateApplication(pid)
    }

    func element(at point: CGPoint, within seconds: TimeInterval) -> AXUIElement? {
        AXUIElementSetMessagingTimeout(app, Float(seconds))
        let asked = AXGeometry.topLeft(point)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(app, Float(asked.x), Float(asked.y), &hit) == .success else { return nil }
        return hit
    }

    func isSame(_ first: AXUIElement, _ second: AXUIElement) -> Bool {
        CFEqual(first, second)
    }

    func role(of element: AXUIElement, within seconds: TimeInterval) -> String? {
        AXUIElementSetMessagingTimeout(element, Float(seconds))
        return AXGeometry.role(of: element)
    }

    func character(at point: CGPoint, in field: AXUIElement, within seconds: TimeInterval) -> GroundReply<NSRange> {
        AXUIElementSetMessagingTimeout(field, Float(seconds))
        var asked = AXGeometry.topLeft(point)
        guard let pointValue = AXValueCreate(.cgPoint, &asked) else { return .noAnswer }
        var ref: CFTypeRef?
        let error = AXUIElementCopyParameterizedAttributeValue(
            field,
            kAXRangeForPositionParameterizedAttribute as CFString,
            pointValue,
            &ref
        )
        // No answer in time says nothing. Any other failure means this field does not tell
        // which character is where; the look then goes by what the field is made of.
        if error == .cannotComplete { return .noAnswer }
        var range = CFRange(location: 0, length: 0)
        guard error == .success, let value = AXGeometry.value(ref), AXValueGetValue(value, .cfRange, &range) else {
            return .notSupported
        }
        return .answer(NSRange(location: range.location, length: range.length))
    }

    func bounds(of characters: NSRange, in field: AXUIElement, within seconds: TimeInterval) -> GroundReply<CGRect> {
        AXUIElementSetMessagingTimeout(field, Float(seconds))
        var range = CFRange(location: characters.location, length: characters.length)
        guard let rangeValue = AXValueCreate(.cfRange, &range) else { return .noAnswer }
        var ref: CFTypeRef?
        let error = AXUIElementCopyParameterizedAttributeValue(
            field,
            kAXBoundsForRangeParameterizedAttribute as CFString,
            rangeValue,
            &ref
        )
        guard error == .success else { return .failure(code: error.rawValue) }
        var bounds = CGRect.zero
        guard let value = AXGeometry.value(ref), AXValueGetValue(value, .cgRect, &bounds) else { return .noAnswer }
        return .answer(AXGeometry.bottomLeft(bounds))
    }

    func childCount(of field: AXUIElement, within seconds: TimeInterval) -> Int? {
        AXUIElementSetMessagingTimeout(field, Float(seconds))
        var count: CFIndex = 0
        guard AXUIElementGetAttributeValueCount(field, kAXChildrenAttribute as CFString, &count) == .success else { return nil }
        return count
    }
}

/// The look at another app's window. The rules are in `GroundLook` (WriteRightCore), where they
/// are tested; this is the same look asking through Accessibility.
///
/// It runs on the main thread, which also passes on every key press, so it is bounded (see
/// `GroundLook`). It is used after a check has answered and when a card opens, never while a key
/// is being handled.
typealias OccupancyProbe = GroundLook<AXGroundAsker>

extension GroundLook where Asker == AXGroundAsker {
    /// The slow second look, with the pause a browser needs to work out its true answer.
    @MainActor
    func lookAgainSlowly(_ frame: CGRect) async -> Occupancy? {
        await lookAgainSlowly(frame) {
            try? await Task.sleep(nanoseconds: 12_000_000)
        }
    }
}

/// The field that is typed in, with what is needed to place something beside it.
@MainActor
struct FieldSurroundings {
    /// The app that owns the window: the one that is asked what lies where.
    var pid: pid_t?
    var element: AXUIElement?
    /// The part of the field that is on screen. Nil when it is not known.
    var field: CGRect?
    var window: CGRect?
    var caret: CGRect?
    /// The usable part of the display the field is on.
    var display: CGRect
    /// Where the whole field was and how many characters it held when this was read again
    /// (`readAgain`). What a watch of the field starts from.
    var asRead: FieldWatch?
    /// In a terminal, the line that is typed, when it was found.
    var line: TypedLinePlace?

    init(pid: pid_t?, element: AXUIElement?, field: CGRect?, window: CGRect?, caret: CGRect?) {
        self.pid = pid
        self.element = element
        self.field = field
        self.window = window
        self.caret = caret
        self.display = AXGeometry.displayArea(holding: OverlayScene.usable(field, least: 10) ?? window)
    }
}

/// Places the badge, a message and the card for one field: the rule of `OverlayPlacement`, asked
/// with what the app in front answers about its own window.
///
/// Sizes and frames here are those of the visible piece, without the transparent room for its
/// shadow that the panel around it has. The room each piece keeps from the field is set in
/// `OverlayPlacement.Metrics`, not here.
@MainActor
struct OverlayPlacer {
    let surroundings: FieldSurroundings
    var flagged: [CGRect] = []
    /// Set by the dry run to see what was asked.
    var keepsTrace = false
    /// What slow second looks have ruled out for the piece being placed, and how often it may
    /// still move.
    var trial = PlaceTrial()

    var scene: OverlayScene {
        OverlayScene(
            field: surroundings.field,
            flagged: flagged,
            caret: surroundings.caret,
            window: surroundings.window,
            screen: surroundings.display,
            line: surroundings.line
        )
    }

    /// - Parameter slow: for a second look, which asks in small steps spread over time and may
    ///   spend more of it in all.
    func makeProbe(slow: Bool = false) -> OccupancyProbe? {
        guard AXIsProcessTrusted(), let pid = surroundings.pid else { return nil }
        return OccupancyProbe(
            asker: AXGroundAsker(pid: pid),
            focused: surroundings.element,
            field: scene.field,
            window: scene.window,
            written: surroundings.line?.written,
            limit: slow ? 0.120 : 0.040,
            clock: { ProcessInfo.processInfo.systemUptime },
            keepsTrace: keepsTrace
        )
    }

    private func ask(_ probe: OccupancyProbe?) -> (CGRect, Scrutiny) -> Occupancy {
        OverlayGround.answers(ruledOut: trial.ruledOut, look: probe.map { probe in { probe.occupancy($0, $1) } })
    }

    func badge(size: CGSize, underlinesShown: Bool, keepOff: [CGRect] = [], probe: OccupancyProbe?) -> OverlayPlacement.Result? {
        OverlayPlacement.badge(size: size, scene: scene, underlinesShown: underlinesShown, keepOff: keepOff, occupancy: ask(probe))
    }

    /// - Parameter outlastsTyping: see `SignBoard.messageShown`.
    func message(
        size: CGSize,
        outlastsTyping: Bool,
        keepOff: [CGRect] = [],
        probe: OccupancyProbe?
    ) -> OverlayPlacement.Result? {
        OverlayPlacement.message(
            size: size,
            scene: scene,
            outlastsTyping: outlastsTyping,
            keepOff: keepOff,
            occupancy: ask(probe)
        )
    }

    func card(size: CGSize, trigger: CGRect, keepOff: [CGRect] = [], probe: OccupancyProbe?) -> OverlayPlacement.Result? {
        OverlayPlacement.card(size: size, trigger: trigger, scene: scene, keepOff: keepOff, occupancy: ask(probe))
    }
}
