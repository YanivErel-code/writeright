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
            to: "if mayAct && keyCode == 49 && hasAlt && hasShift"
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

    /// The message about a learned word is one that outlasts typing. It has a placement rule of
    /// its own, it is left out where it could only lie on the text being written, and the field is
    /// watched as long as it is on screen, also after it was placed again.
    ///
    /// Fails without: each of the calls below in the app's code.
    func testAMessageThatOutlastsTypingIsPlacedAndWatchedAsOne() throws {
        let panels = try RepositoryFiles.code(of: "Sources/WriteRight/FloatingPillPanel.swift")
        func part(_ start: String, to end: String, file: StaticString = #filePath, line: UInt = #line) throws -> String {
            try XCTUnwrap(RepositoryFiles.part(of: panels, from: start, to: end), "no longer there: \(start)", file: file, line: line)
        }

        // Which rule it gets, and what happens when that rule has no place for it.
        let shown = try part("public func showToast(", to: "private func placeToast(")
        XCTAssertTrue(shown.contains("outlastsTyping: outlastsTyping"))
        let placed = try part("private func placeToast(", to: "private func confirmToast(")
        XCTAssertTrue(placed.contains("""
                    guard let place = placer.message(
                        size: body,
                        outlastsTyping: outlastsTyping,
            """))
        XCTAssertTrue(placed.contains("""
                    ) else {
                        hideToast()
                        return
                    }
            """), "a message that has no place stays on screen where it was")
        let placer = try RepositoryFiles.code(of: "Sources/WriteRight/OverlayProbe.swift")
        let rule = try XCTUnwrap(RepositoryFiles.part(of: placer, from: "func message(", to: "func card("))
        XCTAssertTrue(rule.contains("OverlayPlacement.message("))
        XCTAssertTrue(rule.contains("outlastsTyping: outlastsTyping,"))

        // The board knows it as one, and the field is watched when the board says so.
        let onScreen = try part("board.messageShown(", to: "private func confirmToast(")
        XCTAssertTrue(onScreen.contains("outlastsTyping: outlastsTyping"))
        XCTAssertTrue(onScreen.contains("""
                    if board.watchesField, !board.signsOnScreen {
                        watchField(of: placer.surroundings)
                    }
            """), "nothing watches the field beside a message")

        // Placed again, because the field came to it or a second look found something there, it
        // stays what it is.
        let again = try part("case .placeMessageAgain:", to: "func presentSuggestion(")
        XCTAssertTrue(again.contains("outlastsTyping: board.messageOutlastsTyping"))
        let secondLook = try part("private func confirmToast(", to: "func handleMouseMoved(")
        XCTAssertTrue(secondLook.contains("outlastsTyping: self.board.messageOutlastsTyping"))

        // For a message alone the letters typed are not counted: it would be placed again all the
        // time while somebody types.
        let render = try part("private func render() {", to: "private func show(")
        XCTAssertTrue(render.contains("fieldWatcher.countsCharacters = board.watchesCharacters"))
        let watcher = try RepositoryFiles.code(of: "Sources/WriteRight/FieldReading.swift")
        XCTAssertTrue(watcher.contains("let characters = countsCharacters ? reference.characterCount() : nil"))
    }
}
