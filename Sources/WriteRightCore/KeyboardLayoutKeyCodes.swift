import Carbon.HIToolbox
import Foundation

/// Finds the physical key that produces a shortcut letter in a keyboard layout.
///
/// Synthetic Cmd+A / Cmd+C / Cmd+V must not be posted with fixed US key codes. An app matches a
/// shortcut by the character the key produces in the active layout: on French AZERTY the key at the
/// US "A" position is Q, so a fixed-code "select all" arrives as Cmd+Q and quits the app being
/// corrected; on Dvorak a fixed-code paste arrives as Cmd+K.
public enum KeyboardLayoutKeyCodes {
    /// The key code that, held with Command, produces `letter` in `layout` (the current keyboard
    /// layout when nil). Falls back to `usKeyCode` when the layout cannot be read or has no such key.
    /// Call on the main thread: Text Input Sources is main-thread only.
    public static func keyCode(
        forCommandShortcut letter: Character,
        usKeyCode: UInt16,
        layout: TISInputSource? = nil
    ) -> UInt16 {
        guard let source = layout ?? TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let rawData = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return usKeyCode }
        let layoutData = Unmanaged<CFData>.fromOpaque(rawData).takeUnretainedValue()
        guard let bytes = CFDataGetBytePtr(layoutData) else { return usKeyCode }
        let keyboardLayout = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
        let keyboardType = UInt32(LMGetKbdType())
        let wanted = String(letter).lowercased()

        func character(for keyCode: UInt16, modifiers: UInt32) -> String? {
            var deadKeyState: UInt32 = 0
            var length = 0
            var chars = [UniChar](repeating: 0, count: 4)
            let status = UCKeyTranslate(
                keyboardLayout,
                keyCode,
                UInt16(kUCKeyActionDown),
                modifiers,
                keyboardType,
                OptionBits(kUCKeyTranslateNoDeadKeysBit),
                &deadKeyState,
                chars.count,
                &length,
                &chars
            )
            guard status == noErr, length > 0 else { return nil }
            return String(utf16CodeUnits: chars, count: length).lowercased()
        }

        // With Command held first: that is what the receiving app sees, and non-Latin layouts
        // (Hebrew, Russian, Greek...) and "Dvorak - QWERTY Command" produce Latin letters only then.
        let commandHeld = UInt32((cmdKey >> 8) & 0xFF)
        for modifiers in [commandHeld, UInt32(0)] {
            if character(for: usKeyCode, modifiers: modifiers) == wanted {
                return usKeyCode
            }
            for keyCode in UInt16(0)..<UInt16(128) where character(for: keyCode, modifiers: modifiers) == wanted {
                return keyCode
            }
        }
        return usKeyCode
    }
}
