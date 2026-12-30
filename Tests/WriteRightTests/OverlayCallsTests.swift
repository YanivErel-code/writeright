import XCTest
@testable import WriteRightCore

/// The rules for what is on screen are in WriteRightCore and tested there. The app's part is to
/// call them, and a test cannot load the app. This holds its code to the calls: when one of them
/// is lost, in a merge for instance, everything else still passes, and this fails.
final class OverlayCallsTests: XCTestCase {
    /// Fails without: `floatingPill.keyPressed` in the key listener. It is what clears the view on
    /// Space, punctuation and Forward Delete, and what takes a message away that stands close to
    /// the field. Every key has to get there: before any of them is acted on, and after the check
    /// for secure input, which lets no key through.
    func testEveryKeyIsShownToTheBoard() throws {
        let listener = try RepositoryFiles.code(of: "Sources/WriteRight/EventTapController.swift")
        let beforeAnyKeyIsHandled = try XCTUnwrap(RepositoryFiles.part(
            of: listener,
            from: "noteStandingSkip(.secureInput)",
            to: "if keyCode == 49 && hasAlt && hasShift"
        ))
        XCTAssertTrue(beforeAnyKeyIsHandled.contains("""
                    floatingPill.keyPressed(
                        TypedKey.effect(keyCode: keyCode, command: hasCmd, control: hasCtrl, option: hasAlt, shift: hasShift)
                    )
            """), "the key listener no longer tells the board of every key")

        let panels = try RepositoryFiles.code(of: "Sources/WriteRight/FloatingPillPanel.swift")
        let keyPressed = try XCTUnwrap(RepositoryFiles.part(of: panels, from: "func keyPressed(", to: "func scrolled("))
        XCTAssertTrue(keyPressed.contains("let actions = board.key(effect, at: Self.now)"))
        XCTAssertTrue(keyPressed.contains("render()"))
        XCTAssertTrue(keyPressed.contains("carryOut(actions)"))
    }
}
