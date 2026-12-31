import Carbon.HIToolbox
import Foundation

/// The key that types a character, alone or with Shift.
public struct LayoutKey: Equatable, Sendable {
    public let keyCode: UInt16
    public let shift: Bool

    public init(keyCode: UInt16, shift: Bool) {
        self.keyCode = keyCode
        self.shift = shift
    }
}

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

    /// The keys of the number pad. They type digits and marks too, but no letters come from there.
    private static let numberPad: Set<UInt16> = [65, 67, 69, 71, 75, 76, 78, 81, 82, 83, 84, 85, 86, 87, 88, 89, 91, 92]

    /// Every character that one key types in `layout` (the current keyboard layout when nil), alone
    /// or with Shift. Characters that need Option or a dead key are not in it.
    /// Call on the main thread: Text Input Sources is main-thread only.
    public static func typingKeys(layout: TISInputSource? = nil) -> [Character: LayoutKey] {
        guard let source = layout ?? TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let rawData = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return [:] }
        let layoutData = Unmanaged<CFData>.fromOpaque(rawData).takeUnretainedValue()
        guard let bytes = CFDataGetBytePtr(layoutData) else { return [:] }
        let keyboardLayout = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
        let keyboardType = UInt32(LMGetKbdType())

        var keys: [Character: LayoutKey] = [:]
        for (shift, modifiers) in [(false, UInt32(0)), (true, UInt32((shiftKey >> 8) & 0xFF))] {
            for keyCode in UInt16(0)..<UInt16(128) where !numberPad.contains(keyCode) {
                var deadKeyState: UInt32 = 0
                var length = 0
                var chars = [UniChar](repeating: 0, count: 4)
                let status = UCKeyTranslate(
                    keyboardLayout, keyCode, UInt16(kUCKeyActionDown), modifiers, keyboardType, 0,
                    &deadKeyState, chars.count, &length, &chars
                )
                guard status == noErr, deadKeyState == 0, length > 0 else { continue }
                let typed = String(utf16CodeUnits: chars, count: length)
                guard typed.count == 1, let character = typed.first, keys[character] == nil,
                      typed.unicodeScalars.allSatisfy({ $0.value >= 32 && $0.value != 127 && !(0xF700...0xF8FF).contains($0.value) })
                else { continue }
                keys[character] = LayoutKey(keyCode: keyCode, shift: shift)
            }
        }
        return keys
    }
}
