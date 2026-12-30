import AppKit
import WriteRightCore

/// The few things the key listener needs to use `WordLearner`, kept out of `EventTapController`
/// so that file only holds the calls.
extension WordLearner {
    /// A learner that tells the person, with a short message, when a word was learned or a lesson
    /// was taken back.
    @MainActor
    static func announcing(
        settings: AppSettings,
        corrector: FastTypoCorrector,
        on pill: FloatingPillPanelController
    ) -> WordLearner {
        let learner = WordLearner(settings: settings, corrector: corrector)
        learner.onNotice = { [weak pill] text in
            // After the key is handled, never inside the event tap. The message is placed like
            // every other one, off the text field, and for that the app is asked where its field
            // is, not what it holds. The person is typing: the next key must not take the message
            // away before it was read.
            DispatchQueue.main.async {
                pill?.showToast(
                    text,
                    style: .info,
                    near: AccessibilityContext.captureFocusedContext(readsText: false),
                    duration: 3.0,
                    outlastsTyping: true
                )
            }
        }
        return learner
    }

    /// Every key press of another app, before the key listener handles it.
    /// - Parameter plainLayout: false while an input method (Japanese, Chinese, Korean...) is
    ///   active. The keys pressed are not the text then, so no key is read and none counts.
    func noteKeyDown(_ event: CGEvent, buffer: KeystrokeBuffer, plainLayout: @autoclosure () -> Bool) {
        let flags = event.flags
        // Which character the key types is looked at only while it matters (`awaitsNextKey`). It
        // is used to tell a letter from a punctuation mark and is not kept.
        var typed: String?
        if awaitsNextKey {
            guard plainLayout() else {
                noteKey(.other, buffer: buffer)
                return
            }
            var length = 0
            var characters = [UniChar](repeating: 0, count: 8)
            event.keyboardGetUnicodeString(
                maxStringLength: characters.count,
                actualStringLength: &length,
                unicodeString: &characters
            )
            typed = length > 0 ? String(utf16CodeUnits: characters, count: length) : nil
        }
        noteKey(
            .classify(
                keyCode: event.getIntegerValueField(.keyboardEventKeycode),
                command: flags.contains(.maskCommand),
                control: flags.contains(.maskControl),
                option: flags.contains(.maskAlternate),
                typed: typed
            ),
            buffer: buffer
        )
    }
}
