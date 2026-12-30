import Carbon.HIToolbox
import Foundation

/// Tracks whether the active keyboard input source is a plain keyboard layout.
///
/// With an input method (Japanese, Chinese, Korean and others) the keys pressed are not the text that
/// ends up in the document: they feed a composition that the input method converts. The keystroke
/// buffer would then hold raw key characters that match nothing on screen, and Backspaces injected to
/// "fix" them would destroy the composition. Live correction and the typed-buffer path are therefore
/// only used while a plain layout is active.
@MainActor
final class InputSourceMonitor {
    private(set) var isPlainKeyboardLayout: Bool = true
    private var observer: NSObjectProtocol?

    init() {
        refresh()
        observer = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refresh()
            }
        }
    }

    isolated deinit {
        if let observer {
            DistributedNotificationCenter.default().removeObserver(observer)
        }
    }

    func refresh() {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let typePointer = TISGetInputSourceProperty(source, kTISPropertyInputSourceType)
        else {
            isPlainKeyboardLayout = true
            return
        }
        let type = Unmanaged<CFString>.fromOpaque(typePointer).takeUnretainedValue()
        isPlainKeyboardLayout = CFEqual(type, kTISTypeKeyboardLayout)
    }
}
