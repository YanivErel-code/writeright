import XCTest
@testable import WriteRightCore

/// With Secure Keyboard Entry on, a terminal hides every key from WriteRight: nothing is corrected
/// and nothing is recorded as held back. WriteRight has to say so itself.
final class HiddenTypingTests: XCTestCase {
    private func notice(on: Bool = true, bundle: String?, name: String?, seconds: TimeInterval = 0) -> HiddenTypingNotice? {
        HiddenTypingNotice.make(secureInputOn: on, holderBundleId: bundle, holderName: name, secondsOn: seconds)
    }

    func testATerminalThatHidesTypingIsNamedAtOnce() {
        let terminal = notice(bundle: "com.apple.Terminal", name: "Terminal")
        XCTAssertEqual(terminal, HiddenTypingNotice(appName: "Terminal", isTerminal: true))
        XCTAssertEqual(terminal?.title, "Terminal Is Hiding What You Type")
        XCTAssertTrue(terminal?.detail.contains("menu Terminal → Secure Keyboard Entry") ?? false)
        XCTAssertEqual(terminal?.menuLine, "Terminal hides typing: Secure Keyboard Entry is on")

        XCTAssertEqual(notice(bundle: "com.googlecode.iterm2", name: "iTerm2")?.appName, "iTerm2")
        // Named even when macOS gives no name for it.
        XCTAssertEqual(notice(bundle: "com.apple.Terminal", name: nil)?.appName, "The terminal")
    }

    func testNothingIsSaidWhileTypingIsNotHidden() {
        XCTAssertNil(notice(on: false, bundle: "com.apple.Terminal", name: "Terminal", seconds: 3600))
        XCTAssertNil(notice(on: false, bundle: nil, name: nil, seconds: 3600))
    }

    func testAPasswordFieldIsNotWorthAWord() {
        // Every password field does this for as long as it has the cursor.
        XCTAssertNil(notice(bundle: "com.apple.Safari", name: "Safari", seconds: 0))
        XCTAssertNil(notice(bundle: "com.apple.Safari", name: "Safari", seconds: HiddenTypingNotice.patienceSeconds - 1))
        XCTAssertNil(notice(bundle: nil, name: nil, seconds: 5))
    }

    func testAnAppThatKeepsItOnIsNamedAfterAWhile() {
        let stuck = notice(bundle: "com.example.vault", name: "Vault", seconds: HiddenTypingNotice.patienceSeconds)
        XCTAssertEqual(stuck, HiddenTypingNotice(appName: "Vault", isTerminal: false))
        XCTAssertEqual(stuck?.title, "Typing Is Hidden by macOS")
        XCTAssertTrue(stuck?.detail.hasPrefix("Vault is keeping secure keyboard entry on") ?? false)
        XCTAssertEqual(stuck?.menuLine, "Vault is hiding all typing (secure keyboard entry)")

        let unknown = notice(bundle: nil, name: nil, seconds: 60)
        XCTAssertEqual(unknown?.appName, "")
        XCTAssertTrue(unknown?.detail.hasPrefix("An app is keeping") ?? false)
        XCTAssertEqual(unknown?.menuLine, "macOS is hiding all typing (secure keyboard entry)")
    }

    func testTheWatchSaysItOnceAndForgetsWhenItEnds() {
        var watch = HiddenTypingWatch()
        let start = Date(timeIntervalSince1970: 1_000)
        func look(_ on: Bool, bundle: String? = "com.apple.Terminal", name: String? = "Terminal", paused: Bool = false, after seconds: TimeInterval) -> Bool {
            watch.update(secureInputOn: on, holderBundleId: bundle, holderName: name, holderIsPaused: paused, now: start.addingTimeInterval(seconds))
        }
        XCTAssertFalse(look(false, after: 0))
        XCTAssertNil(watch.notice)
        // Begins once...
        XCTAssertTrue(look(true, after: 1.5))
        XCTAssertEqual(watch.notice?.appName, "Terminal")
        XCTAssertFalse(look(true, after: 3))
        XCTAssertFalse(look(true, after: 600))
        XCTAssertNotNil(watch.notice)
        // ...ends...
        XCTAssertFalse(look(false, after: 601))
        XCTAssertNil(watch.notice)
        // ...and begins again the next time.
        XCTAssertTrue(look(true, after: 700))
    }

    func testTheWatchCountsPatienceFromTheFirstLookAndStartsOverAfterABreak() {
        var watch = HiddenTypingWatch()
        let start = Date(timeIntervalSince1970: 1_000)
        func look(_ on: Bool, after seconds: TimeInterval) -> Bool {
            watch.update(secureInputOn: on, holderBundleId: "com.apple.Safari", holderName: "Safari", holderIsPaused: false, now: start.addingTimeInterval(seconds))
        }
        XCTAssertFalse(look(true, after: 0))
        XCTAssertFalse(look(true, after: HiddenTypingNotice.patienceSeconds - 1))
        XCTAssertNil(watch.notice)
        XCTAssertTrue(look(true, after: HiddenTypingNotice.patienceSeconds))
        XCTAssertEqual(watch.notice?.isTerminal, false)
        // A break in between: the count starts over.
        XCTAssertFalse(look(false, after: 30))
        XCTAssertFalse(look(true, after: 31))
        XCTAssertFalse(look(true, after: 31 + HiddenTypingNotice.patienceSeconds - 1))
        XCTAssertNil(watch.notice)
    }

    func testNothingIsSaidAboutAnAppWriteRightIsPausedIn() {
        var watch = HiddenTypingWatch()
        XCTAssertFalse(watch.update(secureInputOn: true, holderBundleId: "com.apple.Terminal", holderName: "Terminal", holderIsPaused: true))
        XCTAssertNil(watch.notice)
        XCTAssertTrue(watch.update(secureInputOn: true, holderBundleId: "com.apple.Terminal", holderName: "Terminal", holderIsPaused: false))
    }

    func testTheHeadlineDoesNotSayActiveWhileTypingIsHidden() {
        let hidden = HiddenTypingNotice(appName: "Terminal", isTerminal: true)
        let headline = AppStatusHeadline.make(accessibilityGranted: true, isEnabled: true, hiddenTyping: hidden)
        XCTAssertEqual(headline.tone, .typingHidden)
        XCTAssertEqual(headline.title, "Terminal Is Hiding What You Type")
        XCTAssertFalse((headline.title + headline.detail).contains("Active"))
        // What matters more comes first: no permission, or switched off.
        XCTAssertEqual(AppStatusHeadline.make(accessibilityGranted: false, isEnabled: true, hiddenTyping: hidden).tone, .needsPermission)
        XCTAssertEqual(AppStatusHeadline.make(accessibilityGranted: true, isEnabled: false, hiddenTyping: hidden).tone, .paused)
        // Without it, as before.
        XCTAssertEqual(AppStatusHeadline.make(accessibilityGranted: true, isEnabled: true, hiddenTyping: nil).tone, .active)
    }
}
