import AppKit
import ApplicationServices
import WriteRightCore

/// WriteRight's own reference to the element that is typed in, for asking where it is.
///
/// A time limit set on an element holds for that one reference, not for the element. This
/// reference gets a short limit of its own, and the one the rest of the app reads the text
/// through keeps its longer limit. It is asked for from the app in front and used only when it
/// is the same element.
@MainActor
struct FieldReference {
    let app: AXUIElement
    let element: AXUIElement
    /// The time one question may take.
    static let patience: Float = 0.02

    init?(pid: pid_t, sameAs element: AXUIElement) {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, Self.patience)
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &ref) == .success,
              let own = AXGeometry.element(ref), CFEqual(own, element)
        else { return nil }
        AXUIElementSetMessagingTimeout(own, Self.patience)
        self.app = app
        self.element = own
    }

    /// The whole element, in AppKit screen coordinates.
    func frame() -> CGRect? {
        AXGeometry.frame(of: element)
    }

    /// How many characters the field holds. The number only, never the characters.
    func characterCount() -> Int? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXNumberOfCharactersAttribute as CFString, &ref) == .success,
              let number = ref as? NSNumber
        else { return nil }
        return number.intValue
    }
}

extension FieldSurroundings {
    /// The same field as it is now. A check takes a moment, and a correction changes the text:
    /// by the time something is placed, the box may have grown by a line, or its window may be
    /// elsewhere. Frames only, each question with a short time limit, about 50 ms in all.
    ///
    /// Unchanged when there is nothing to read again (WriteRight's own window, a terminal, where the
    /// line is found right before it is shown), when the keyboard is in another element by now, and when the
    /// app does not answer in time.
    func readAgain() -> FieldSurroundings {
        guard AXIsProcessTrusted(), let pid, let element, field != nil else { return self }
        let started = ProcessInfo.processInfo.systemUptime
        func inTime() -> Bool { ProcessInfo.processInfo.systemUptime - started < 0.05 }

        guard let own = FieldReference(pid: pid, sameAs: element),
              let whole = own.frame(), whole.width > 10, whole.height > 10, inTime()
        else { return self }
        let characters = own.characterCount()
        let window = AXGeometry.focusedWindow(of: own.app, within: FieldReference.patience)?.frame ?? self.window
        guard inTime() else { return self }
        let visible = AXGeometry.visibleFrame(of: own.element, frame: whole, window: window, within: FieldReference.patience) ?? .null
        guard inTime() else { return self }
        // The caret that was read earlier still holds only when the field did not move.
        let caret = AXGeometry.caretFrame(of: own.element) ?? (FieldWatch.moved(from: field, to: visible) ? nil : self.caret)

        var now = FieldSurroundings(pid: pid, element: element, field: visible, window: window, caret: caret)
        now.asRead = FieldWatch(frame: whole, characters: characters)
        return now
    }
}

/// Looks at the field that is typed in a few times a second while something of WriteRight stands
/// where the field can reach it (`SignBoard.watchesField`), and tells when it has moved, changed
/// its size or holds another number of characters. No key press, click or turn of the wheel tells
/// of dictation, of text another app puts in, or of a box that grows by a line after a correction.
///
/// Three questions a look at most, each with a short time limit: where the element is, how large
/// it is, how many characters it holds. It stops with the first change and when the app stops
/// answering.
@MainActor
final class FieldWatcher {
    private var timer: Timer?
    private var reference: FieldReference?
    private var asRead: FieldWatch?
    private var onChange: ((FieldWatch) -> Void)?
    private var startedAt: TimeInterval = 0
    private var toldAt: TimeInterval = -.infinity

    /// False while only the place and the size of the field matter (`SignBoard.watchesCharacters`).
    /// Then it is not asked how many characters it holds.
    var countsCharacters = true

    /// The first look comes soon: the text may have changed while the signs were being placed.
    static let firstLook: TimeInterval = 0.15
    static let pace: TimeInterval = 0.7
    /// Something that has stood unchanged for a minute is looked at less often.
    static let slowPace: TimeInterval = 2

    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// - Parameters:
    ///   - asRead: the field as it was when the pieces were placed, when that was read.
    ///   - onChange: told once, with the field as it is now.
    func watch(pid: pid_t, element: AXUIElement, asRead: FieldWatch?, onChange: @escaping (FieldWatch) -> Void) {
        stop()
        guard AXIsProcessTrusted(), let reference = FieldReference(pid: pid, sameAs: element) else { return }
        let start = asRead ?? FieldWatch(frame: reference.frame(), characters: reference.characterCount())
        guard start.frame != nil || start.characters != nil else { return }
        self.reference = reference
        self.asRead = start
        self.onChange = onChange
        startedAt = Self.now
        // A field that has just changed and is watched again is not asked seven times a second.
        schedule(after: startedAt - toldAt < 1 ? Self.pace : Self.firstLook)
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        reference = nil
        asRead = nil
        onChange = nil
    }

    private func schedule(after seconds: TimeInterval) {
        let timer = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.look()
            }
        }
        timer.tolerance = seconds / 5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func look() {
        timer = nil
        guard let reference, let asRead else { return }
        let frame = reference.frame()
        let characters = countsCharacters ? reference.characterCount() : nil
        if frame == nil, characters == nil {
            // The app does not answer, or the element is gone: stop asking.
            stop()
            return
        }
        if asRead.hasChanged(frame: frame, characters: characters) {
            let tell = onChange
            stop()
            toldAt = Self.now
            tell?(FieldWatch(frame: frame, characters: characters))
            return
        }
        schedule(after: Self.now - startedAt > 60 ? Self.slowPace : Self.pace)
    }
}
