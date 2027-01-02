import AppKit
import CoreGraphics
import WriteRightCore

/// What is to become of a key press, and what to do once that is certain.
struct KeyDecision {
    let answer: KeyTap.Delivery.Answer
    /// Run when the answer came in time. When it did not, the key has gone on as typed, and the
    /// key press is reported a second time with `mayAct: false`.
    var accepted: (() -> Void)?

    static let pass = KeyDecision(answer: .pass)
}

@MainActor
protocol KeyTapClient: AnyObject {
    /// - Parameter mayAct: false when the key goes on whatever is answered. It is only to be noted then.
    func decide(on event: CGEvent, mayAct: Bool) -> KeyDecision
    func correctionCameTooLate()
    func mouseWentDown()
    /// Key presses may have been missed.
    func listenerWasOff()
    /// Return is held until the letters in front of it are in the text. Nobody else lets the keys go then.
    var returnIsWaiting: Bool { get }
}

/// The key listener: the one place all keys go through, the person's and WriteRight's own.
///
/// It runs on a thread of its own and never waits for anybody to decide about a key. While that
/// happens on the main thread, the key and all behind it stand in a `KeyDelivery` queue. (When a
/// listener does not answer for about a second, macOS switches it off and throws away what is typed
/// meanwhile. The main thread waits for the spell checker and for other apps, and each of them can
/// take that long.)
///
/// Whatever leaves the queue is sent with `tapPostEvent` from inside the listener. That puts it at
/// the listener's own place in the stream of keys: in front of every key macOS has not shown to the
/// listener yet, and never in front of one it has. Keys posted from outside have no such place; the
/// person's next key can overtake them. So when the time for a waiting key has come and no key
/// arrives, WriteRight posts an empty event to its own listener, the marker, and sends the waiting
/// key in answer to it.
final class KeyTap: @unchecked Sendable {
    /// A key of WriteRight's own, ready to be sent.
    struct OwnKey {
        let down: CGEvent
        let up: CGEvent
        /// Run when the key is sent, with true, or when it is certain that it never will be, with false.
        var afterwards: (@MainActor (_ sent: Bool) -> Void)?

        func post(_ send: (CGEvent) -> Void) {
            send(down)
            send(up)
            isDone(sent: true)
        }

        func isDone(sent: Bool) {
            guard let afterwards else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { afterwards(sent) } }
        }
    }

    typealias Delivery = KeyDelivery<CGEvent, OwnKey>

    /// How long a key press waits for the decision about it. Then it goes on as typed.
    static let patience: TimeInterval = 0.5
    /// How long keys are held for a suggestion that is being applied.
    static let longestHold: TimeInterval = 1
    /// The same for Return in an app that was made for the iPad. It is held on after each look at the text, and where the app stands still
    /// one look is several questions of 0.35 seconds each: with one second, Return went in the middle of it.
    static let longestHoldAtReturn: TimeInterval = 2
    private static let markerTag: Int64 = kWriteRightEventTag + 1
    /// How long to wait for a marker before posting another one.
    private static let markerPatience: TimeInterval = 0.1
    /// Markers without an answer until the listener is given up. The stream of events may stand
    /// still for a moment. Then the markers come back, in their place, as soon as it moves again,
    /// while keys sent from outside would land behind what was typed in the meantime. So this is
    /// long, and only there so that no key can wait for ever.
    private static let markersUntilGivenUp = 30
    /// How often to look for secure keyboard entry while something waits. From the moment an app
    /// switches it on, what is typed goes past this listener: straight to the app, and in front of
    /// all that waits here. So nothing may wait any longer then.
    private static let secureEntryCheck: TimeInterval = 0.002

    /// Also held while keys are sent, so that two threads can never send theirs across each other.
    private let lock = NSLock()
    private var delivery = Delivery(patience: KeyTap.patience)
    /// Markers posted since the last one that came back.
    private var markersOut = 0
    /// When the listener has to be woken.
    private var wakeAt: TimeInterval?
    /// Set when the listener is to end: it sends everything that waits, says so here, and from then
    /// on lets every event pass.
    private var ending: DispatchSemaphore?
    /// WriteRight is switched off, or paused in the app in front: no key waits for anybody.
    private var isPaused = false

    private weak var client: KeyTapClient?
    private let port: CFMachPort
    private let box: Box
    private var runLoop: CFRunLoop?
    private let timer: DispatchSourceTimer

    /// Nil when macOS does not allow a listener (no Accessibility permission).
    @MainActor
    init?(client: KeyTapClient) {
        let types: [CGEventType] = [.null, .keyDown, .keyUp, .flagsChanged, .leftMouseDown, .rightMouseDown]
        let box = Box()
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) },
            callback: { proxy, type, event, box in
                guard let tap = box.map({ Unmanaged<Box>.fromOpaque($0).takeUnretainedValue() })?.tap else {
                    return Unmanaged.passUnretained(event)
                }
                return tap.handle(type, event, proxy)
            },
            userInfo: Unmanaged.passUnretained(box).toOpaque()
        ) else { return nil }

        self.client = client
        self.port = port
        self.box = box
        timer = DispatchSource.makeTimerSource(
            flags: .strict,
            queue: DispatchQueue(label: "com.yaniverel.writeright.keys", qos: .userInteractive)
        )
        timer.schedule(deadline: .distantFuture)
        timer.setEventHandler { [weak self] in self?.timeIsUp() }
        timer.activate()
        box.tap = self

        let running = DispatchSemaphore(value: 0)
        let thread = Thread { self.listen { running.signal() } } // keeps `self` until `stop()`
        thread.name = "WriteRight key listener"
        thread.qualityOfService = .userInteractive
        thread.start()
        running.wait()
    }

    private func listen(_ isListening: () -> Void) {
        runLoop = CFRunLoopGetCurrent()
        CFRunLoopAddSource(runLoop, CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0), .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        isListening()
        CFRunLoopRun()
    }

    /// The listener's callback gets this and not the `KeyTap`, which does not exist yet when the
    /// listener is made.
    private final class Box {
        weak var tap: KeyTap?
    }

    /// False when macOS would not let WriteRight have a listener now. `AXIsProcessTrusted` does not
    /// always notice: after WriteRight was taken off the list in System Settings while it runs, it
    /// goes on saying yes, the listener counts as switched on, and macOS drops every event it hands
    /// to it, so that no key reaches any app. Making another listener fails from then on. The one
    /// made here is for an event only a drawing tablet sends, so no key ever passes through it.
    static var isAllowed: Bool {
        guard let another = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .tailAppendEventTap,
            options: .defaultTap,
            eventsOfInterest: 1 << CGEventType.tabletProximity.rawValue,
            callback: { _, _, event, _ in Unmanaged.passUnretained(event) },
            userInfo: nil
        ) else { return false }
        CFMachPortInvalidate(another)
        return true
    }

    var isEnabled: Bool { CGEvent.tapIsEnabled(tap: port) }

    func enable() {
        CGEvent.tapEnable(tap: port, enable: true)
        nudge()
    }

    /// Ends the listener. Nothing that still waits is lost: it is sent at once, in order. That is
    /// done before the listener is switched off: macOS drops the first event sent right after.
    func stop() {
        let sent = DispatchSemaphore(value: 0)
        lock.withLock { ending = sent }
        nudge()
        _ = sent.wait(timeout: .now() + 0.3)
        CGEvent.tapEnable(tap: port, enable: false)
        sendDirectly() // if the listener did not answer
        timer.cancel()
        CFMachPortInvalidate(port)
        if let runLoop { CFRunLoopStop(runLoop) }
    }

    /// While paused, every event goes on at once and nobody is asked about it.
    func setPaused(_ paused: Bool) {
        lock.withLock { isPaused = paused }
    }

    func setReturnOvertakes(_ overtakes: Bool) {
        lock.withLock { delivery.returnOvertakes = overtakes }
    }

    // MARK: For a suggestion that is being applied

    /// Runs `apply` when every key press that has gone on so far is noted, with all later ones held
    /// until it has finished.
    @MainActor
    func whileKeysWait(_ apply: @escaping @MainActor () async -> Void) {
        hold()
        DispatchQueue.main.async {
            // (pressed a moment before the keys were held, and decided about since: letting them go here would send Return at once)
            if MainActor.assumeIsolated({ self.client?.returnIsWaiting == true }) { return }
            Task { @MainActor in
                await apply()
                self.release()
            }
        }
    }

    func hold() {
        lock.withLock { delivery.hold(for: Self.longestHold, at: now) }
    }

    /// The keys that are held wait on: to be called while what they wait for goes on. False when none are held (any more).
    @discardableResult
    func holdOn(for limit: TimeInterval = longestHold) -> Bool {
        lock.withLock { delivery.holdOn(for: limit, at: now) }
    }

    /// The last keys of WriteRight's own that were sent in one go. The app in front may not have put them into its text yet.
    var ownKeysSent: (count: Int, at: TimeInterval)? { lock.withLock { delivery.ownKeysSent } }

    func release() {
        lock.withLock { delivery.release() }
        nudge()
    }

    /// Sends these keys in front of all that is held. False when keys are not held (any more).
    func send(_ keys: [Delivery.Own], pace: TimeInterval) -> Bool {
        let taken = lock.withLock { delivery.insert(keys, pace: pace, at: now) }
        if taken { nudge() }
        return taken
    }

    /// Another app came to the front: what was still to be sent was not meant for it.
    func dropOwnKeys() {
        lock.withLock { delivery.dropOwnKeys().forEach { $0.isDone(sent: false) } }
    }

    // MARK: On the listener's thread

    private func handle(_ type: CGEventType, _ event: CGEvent, _ proxy: CGEventTapProxy) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            enable()
            onMain { $0.listenerWasOff() }
            return Unmanaged.passUnretained(event)
        }
        let tag = event.getIntegerValueField(.eventSourceUserData)
        // Keys WriteRight posted from outside the listener (Command-C)
        if tag == kWriteRightEventTag { return Unmanaged.passUnretained(event) }
        if let ending = lock.withLock({ ending }) {
            lock.withLock { _ = perform(delivery.flush(at: now), proxy) }
            if tag == Self.markerTag {
                ending.signal()
                return nil
            }
            return Unmanaged.passUnretained(event)
        }
        // What still waits from before the pause goes first.
        let paused = lock.withLock { isPaused && delivery.isIdle(at: now) }
        if paused, tag != Self.markerTag {
            if type == .leftMouseDown || type == .rightMouseDown { onMain { $0.mouseWentDown() } }
            return Unmanaged.passUnretained(event)
        }

        switch type {
        case .null where tag == Self.markerTag:
            lock.withLock {
                markersOut = 0
                let isSecure = AccessibilityContext.secureInputProcess() != nil
                _ = perform(isSecure ? delivery.flush(at: now) : delivery.steps(at: now), proxy)
            }
            waitForNextStep()
            return nil

        case .leftMouseDown, .rightMouseDown:
            // The click may move the cursor or bring another app to the front. What was typed before
            // it belongs before it.
            lock.withLock { _ = perform(delivery.flush(at: now), proxy) }
            let noted = DispatchSemaphore(value: 0)
            onMain {
                $0.mouseWentDown()
                noted.signal()
            }
            _ = noted.wait(timeout: .now() + 0.3)

        case .keyDown, .keyUp, .flagsChanged:
            let kind = Self.kind(of: event, type)
            if kind == .other, lock.withLock({ delivery.isIdle(at: now) }) { break }
            guard let copy = event.copy() else { break }
            let isRepeat = type == .keyDown && event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            let goesOn = lock.withLock {
                perform(delivery.arrive(copy, kind, isRepeat: isRepeat, at: now), proxy, arrived: copy)
            }
            waitForNextStep()
            return goesOn ? Unmanaged.passUnretained(event) : nil

        default:
            break
        }
        return Unmanaged.passUnretained(event)
    }

    /// Which key presses `EventTapController` may want to do more with than note them.
    private static func kind(of event: CGEvent, _ type: CGEventType) -> Delivery.Kind {
        guard type == .keyDown else { return .other }
        switch event.getIntegerValueField(.keyboardEventKeycode) {
        case 51: return .question // Backspace may take a correction back
        case 49: return .question // Space ends a word; with Option and Shift it is a shortcut
        // Return and Enter end the last word of a line, also with Shift or Option. With Command or Control they only send
        case 36, 76: return event.flags.isDisjoint(with: [.maskCommand, .maskControl]) ? .returnKey : .press
        case 48: return event.flags.contains(.maskAlternate) ? .question : .press // Option-Tab accepts a suggestion
        default:
            guard let typed = typedText(of: event) else { return .press }
            return EventTapController.delimiterSet.contains(typed) ? .question : .press
        }
    }

    static func typedText(of event: CGEvent) -> String? {
        var length = 0
        var chars = [UniChar](repeating: 0, count: 8)
        event.keyboardGetUnicodeString(maxStringLength: chars.count, actualStringLength: &length, unicodeString: &chars)
        guard length > 0 else { return nil }
        return String(utf16CodeUnits: chars, count: length)
    }

    /// - Returns: true when `arrived` is the last to go out. The listener then lets the event itself
    ///   go on instead of sending a copy.
    private func perform(_ steps: [Delivery.Step], _ proxy: CGEventTapProxy, arrived: CGEvent? = nil) -> Bool {
        var arrivedGoesLast = false
        for (index, step) in steps.enumerated() {
            switch step {
            case .send(let key):
                key.post { $0.tapPostEvent(proxy) }
            case .pass(let event):
                if event === arrived, index == steps.count - 1 {
                    arrivedGoesLast = true
                } else {
                    event.tapPostEvent(proxy)
                }
            case .report(let event):
                onMain { _ = $0.decide(on: event, mayAct: false) }
            case .ask(let event, let number):
                onMain { [weak self] in self?.answer(number, about: event, $0) }
            }
        }
        return arrivedGoesLast
    }

    @MainActor
    private func answer(_ number: Int, about event: CGEvent, _ client: KeyTapClient) {
        let decision = client.decide(on: event, mayAct: true)
        let inTime = lock.withLock { delivery.answer(number, with: decision.answer, at: now) }
        nudge()
        if inTime {
            decision.accepted?()
        } else if case .pass = decision.answer {
            // Noted already, and the key has gone on as the answer says.
        } else {
            client.correctionCameTooLate()
            _ = client.decide(on: event, mayAct: false)
        }
    }

    private func onMain(_ body: @escaping @MainActor (KeyTapClient) -> Void) {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                if let client = self?.client { body(client) }
            }
        }
    }

    // MARK: Waking the listener

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// Has the listener look at the queue as soon as it can.
    private func nudge() {
        lock.withLock {
            markersOut += 1
            // In case it does not come back. Set before it is posted: the answer sets the timer too.
            setTimer(Self.markerPatience)
        }
        guard let marker = CGEvent(source: nil) else { return }
        marker.setIntegerValueField(.eventSourceUserData, value: Self.markerTag)
        marker.post(tap: .cgSessionEventTap)
    }

    private func waitForNextStep() {
        lock.withLock {
            let seconds = delivery.secondsToNextStep(at: now)
            // Another marker may be on its way already.
            setTimer(markersOut > 0 ? min(seconds ?? .infinity, Self.markerPatience) : seconds)
        }
    }

    /// With `lock` held, so that what was decided last is also what is set last.
    private func setTimer(_ seconds: TimeInterval?) {
        wakeAt = seconds.map { now + $0 }
        startTimer()
    }

    /// The timer goes off when the listener has to be woken, and until then to look for secure entry.
    private func startTimer() {
        let next = wakeAt.map { DispatchTime.now() + min(max(0, $0 - now), Self.secureEntryCheck) }
        timer.schedule(deadline: next ?? .distantFuture, leeway: .nanoseconds(0))
    }

    private func timeIsUp() {
        let (somethingWaits, unanswered, isTime) = lock.withLock {
            (delivery.secondsToNextStep(at: now) != nil, markersOut, wakeAt.map { now >= $0 } ?? false)
        }
        guard somethingWaits else { return }
        // With a marker on its way there is nothing to do but wait for it.
        guard isTime || (unanswered == 0 && AccessibilityContext.secureInputProcess() != nil) else {
            return lock.withLock { startTimer() }
        }
        if unanswered >= Self.markersUntilGivenUp {
            onMain { $0.listenerWasOff() }
            sendDirectly()
        } else if unanswered >= 3, !isEnabled {
            enable()
            onMain { $0.listenerWasOff() }
        } else {
            nudge()
        }
    }

    /// Everything that waits, sent from outside the listener. Should the listener be alive after all,
    /// it gets the person's keys a second time. That is right: the record of what was typed is started
    /// afresh before that (`listenerWasOff`), and this is the order in which the app gets them.
    private func sendDirectly() {
        lock.withLock {
            markersOut = 0
            for step in delivery.flush(at: now) {
                switch step {
                case .send(let key): key.post { $0.post(tap: .cgSessionEventTap) }
                case .pass(let event): event.post(tap: .cgSessionEventTap)
                case .report, .ask: break
                }
            }
        }
    }
}
