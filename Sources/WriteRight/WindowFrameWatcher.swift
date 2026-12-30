import AppKit
import ApplicationServices

/// Tells when the window that is typed in moves or changes its size.
///
/// The underlines, the badge and the card are placed at positions on the screen. When the window
/// under them is dragged away or resized they would stay behind, over whatever comes to lie
/// there. macOS reports both through Accessibility to whoever asked for it; this asks for the one
/// window that holds the current suggestion and for nothing else, and stops when the suggestion
/// is gone.
@MainActor
final class WindowFrameWatcher {
    private var observer: AXObserver?
    private var watchedPid: pid_t = 0
    private var watchedWindow: AXUIElement?
    private var onChange: (() -> Void)?

    private static let notifications = [kAXMovedNotification, kAXResizedNotification]

    isolated deinit {
        stop()
    }

    /// True while a window is being watched.
    var isWatching: Bool { observer != nil }

    /// Watches the window that has the keyboard in the app `pid`. Asking again for the same
    /// window costs nothing.
    /// - Returns: false when the app did not accept the request; nothing is watched then.
    @discardableResult
    func watch(pid: pid_t, onChange: @escaping () -> Void) -> Bool {
        self.onChange = onChange
        let app = AXUIElementCreateApplication(pid)
        // A short wait on this reference only: an app that is busy must not hold up the rest.
        AXUIElementSetMessagingTimeout(app, 0.05)
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &ref) == .success,
              let ref, CFGetTypeID(ref) == AXUIElementGetTypeID()
        else {
            stop()
            return false
        }
        let window = ref as! AXUIElement
        if observer != nil, watchedPid == pid, let watchedWindow, CFEqual(watchedWindow, window) {
            return true
        }
        stop()
        self.onChange = onChange

        var created: AXObserver?
        guard AXObserverCreate(pid, Self.callback, &created) == .success, let created else { return false }
        AXUIElementSetMessagingTimeout(window, 0.05)
        let context = Unmanaged.passUnretained(self).toOpaque()
        var accepted = false
        for name in Self.notifications
        where AXObserverAddNotification(created, window, name as CFString, context) == .success {
            accepted = true
        }
        guard accepted else { return false }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
        observer = created
        watchedPid = pid
        watchedWindow = window
        return true
    }

    func stop() {
        if let observer {
            // Releasing the observer ends its requests; no further call reaches this object.
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        observer = nil
        watchedWindow = nil
        watchedPid = 0
        onChange = nil
    }

    /// Called by macOS on the main run loop, where the observer's source was added. Only two
    /// addresses go on into the main actor's part: which watcher, and which observer called.
    private static let callback: AXObserverCallback = { observer, _, _, context in
        guard let context else { return }
        let caller = UInt(bitPattern: Unmanaged.passUnretained(observer).toOpaque())
        let address = UInt(bitPattern: context)
        MainActor.assumeIsolated {
            guard let pointer = UnsafeRawPointer(bitPattern: address) else { return }
            let watcher = Unmanaged<WindowFrameWatcher>.fromOpaque(pointer).takeUnretainedValue()
            // A notification that was already on its way when the watching stopped.
            guard let current = watcher.observer,
                  UInt(bitPattern: Unmanaged.passUnretained(current).toOpaque()) == caller
            else { return }
            watcher.onChange?()
        }
    }
}
