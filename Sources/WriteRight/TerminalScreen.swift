import AppKit
import ApplicationServices
import Carbon.HIToolbox
import WriteRightCore

/// Asks a terminal the questions of a `TypedLineLook`, through Accessibility: what is on screen, where the cursor stands and
/// where single characters are.
///
/// Only ever used for a line the terminal has been seen to show. Until then nothing here is asked, so a password prompt is
/// read no further than it was for that check.
@MainActor
struct TerminalScreen: @preconcurrency TerminalQuestions {
    private let view: AXUIElement
    private let window: CGRect?

    /// Nil when the keyboard is no longer in this terminal.
    init?(pid: pid_t, view: AXUIElement, window: CGRect?) {
        guard AXIsProcessTrusted(), !IsSecureEventInputEnabled(), let own = FieldReference(pid: pid, sameAs: view) else { return nil }
        self.view = own.element
        self.window = window
    }

    /// Where the line stands that somebody is typing there. Nil where the terminal does not say enough for that.
    static func place(of line: String, flagged: [NSRange], in around: FieldSurroundings) -> TypedLinePlace? {
        guard let pid = around.pid, let view = around.element, let screen = TerminalScreen(pid: pid, view: view, window: around.window)
        else { return nil }
        return TypedLineLook(asker: screen, clock: { ProcessInfo.processInfo.systemUptime }).find(line, flagged: flagged)
    }

    private func setTimeLimit(_ seconds: TimeInterval) {
        AXUIElementSetMessagingTimeout(view, Float(seconds))
    }

    private func attribute(_ name: String, within seconds: TimeInterval) -> CFTypeRef? {
        setTimeLimit(seconds)
        var ref: CFTypeRef?
        return AXUIElementCopyAttributeValue(view, name as CFString, &ref) == .success ? ref : nil
    }

    private func answer(to name: String, about range: NSRange, within seconds: TimeInterval) -> CFTypeRef? {
        setTimeLimit(seconds)
        var wanted = CFRange(location: range.location, length: range.length)
        guard let value = AXValueCreate(.cfRange, &wanted) else { return nil }
        var ref: CFTypeRef?
        return AXUIElementCopyParameterizedAttributeValue(view, name as CFString, value, &ref) == .success ? ref : nil
    }

    private func range(_ name: String, within seconds: TimeInterval) -> NSRange? {
        var range = CFRange(location: 0, length: 0)
        guard let value = AXGeometry.value(attribute(name, within: seconds)), AXValueGetValue(value, .cfRange, &range),
              range.location >= 0, range.length >= 0
        else { return nil }
        return NSRange(location: range.location, length: range.length)
    }

    func area(within seconds: TimeInterval) -> CGRect? {
        setTimeLimit(seconds)
        return AXGeometry.frame(of: view).flatMap {
            AXGeometry.visibleFrame(of: view, frame: $0, window: window, within: Float(seconds))
        }
    }

    func length(within seconds: TimeInterval) -> Int? {
        (attribute(kAXNumberOfCharactersAttribute as String, within: seconds) as? NSNumber)?.intValue
    }

    func visibleRange(within seconds: TimeInterval) -> NSRange? {
        range(kAXVisibleCharacterRangeAttribute as String, within: seconds)
    }

    func selection(within seconds: TimeInterval) -> NSRange? {
        range(kAXSelectedTextRangeAttribute as String, within: seconds)
    }

    func text(in range: NSRange, within seconds: TimeInterval) -> String? {
        answer(to: kAXStringForRangeParameterizedAttribute as String, about: range, within: seconds) as? String
    }

    func bounds(of range: NSRange, within seconds: TimeInterval) -> CGRect? {
        var bounds = CGRect.zero
        guard let value = AXGeometry.value(answer(to: kAXBoundsForRangeParameterizedAttribute as String, about: range, within: seconds)),
              AXValueGetValue(value, .cgRect, &bounds)
        else { return nil }
        return AXGeometry.bottomLeft(bounds)
    }
}

/// Looks at the line in a terminal about three times a second while its underlines and its badge are on screen, and tells when
/// they are at the wrong place (`TypedLineWatch`), or while the badge waits in the title bar for the line to come to rest. A key,
/// a click and the wheel take the signs away before that, and the looking ends with them. It runs from a timer, so never while a
/// key is being handled.
@MainActor
final class TypedLineWatcher {
    /// The first look comes soon: more output may have come while the signs were being placed.
    static let firstLook: TimeInterval = 0.15
    static let pace: TimeInterval = 0.35
    /// After a look that found something different (`TypedLineWatch.Verdict.lookAgain`).
    static let secondLook: TimeInterval = 0.05
    /// Signs that have stood for a minute are looked at less often.
    static let slowPace: TimeInterval = 1

    private var timer: Timer?
    private var watch: TypedLineWatch?
    private var unrest = TypedLineUnrest()
    private var around: FieldSurroundings?
    private var badge: (() -> CGRect?)?
    private var onMove: ((TypedLinePlace?) -> Void)?
    private var startedAt: TimeInterval = 0

    /// True while the line moves too often for signs beside it (`TypedLineUnrest`).
    var lineIsRestless: Bool { unrest.keepsSignsAway(at: ProcessInfo.processInfo.systemUptime) }

    /// The line was found higher or lower than a moment ago, while its signs were not on screen.
    func lineMoved() { unrest.moved(at: ProcessInfo.processInfo.systemUptime) }

    /// - Parameters:
    ///   - waitsForRest: the signs keep off the line until it has come to rest. `onMove` is told of that, and not of moves.
    ///   - badge: where the badge is at the moment.
    ///   - onMove: told once, with the line as it is found then.
    func watch(
        _ line: String, flagged: [NSRange], at place: TypedLinePlace, in around: FieldSurroundings, waitsForRest: Bool,
        badge: @escaping () -> CGRect?, onMove: @escaping (TypedLinePlace?) -> Void
    ) {
        stop()
        watch = TypedLineWatch(line: line, flagged: flagged, place: place, waitsForRest: waitsForRest)
        self.around = around
        self.badge = badge
        self.onMove = onMove
        startedAt = ProcessInfo.processInfo.systemUptime
        schedule(after: Self.firstLook)
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        watch = nil
        around = nil
        badge = nil
        onMove = nil
    }

    private func schedule(after seconds: TimeInterval) {
        let timer = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.look() }
        }
        timer.tolerance = seconds / 5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func look() {
        timer = nil
        guard let around, let pid = around.pid, let view = around.element else { return }
        let clock = { ProcessInfo.processInfo.systemUptime }
        var verdict = TypedLineWatch.Verdict.moved(nil)
        if let screen = TerminalScreen(pid: pid, view: view, window: around.window) {
            verdict = watch?.look(with: screen, badge: badge?(), unrest: &unrest, clock: clock) ?? .same
        }
        if case .moved(let now) = verdict {
            let tell = onMove
            stop()
            tell?(now)
            return
        }
        if verdict == .lookAgain { return schedule(after: Self.secondLook) }
        schedule(after: clock() - startedAt > 60 ? Self.slowPace : Self.pace)
    }
}
