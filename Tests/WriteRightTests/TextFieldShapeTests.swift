import XCTest
@testable import WriteRightCore

/// A box for a message, told from a field of one line.
final class TextFieldShapeTests: XCTestCase {
    func testTheBoxOfMessagesIsKnownByItsName() {
        XCTAssertTrue(TextFieldShape.isMessageBox(identifier: "messageBodyField"))
        for other in [nil, "", "searchField", "WEB_BROWSER_ADDRESS_AND_SEARCH_FIELD", "username"] { XCTAssertFalse(TextFieldShape.isMessageBox(identifier: other)) }
    }

    func testATextOnMoreThanOneLineIsNotOneLine() {
        let first = CGRect(x: 160, y: 649, width: 9, height: 16.6)
        XCTAssertTrue(TextFieldShape.standsOnSeveralLines("hello\nthere", first: nil, last: nil))
        XCTAssertTrue(TextFieldShape.standsOnSeveralLines("a text that goes on in the next line", first: first, last: CGRect(x: 200, y: 665.6, width: 9, height: 16.6)))
        XCTAssertFalse(TextFieldShape.standsOnSeveralLines("one line", first: first, last: CGRect(x: 210, y: 649, width: 9, height: 16.6)))
        XCTAssertFalse(TextFieldShape.standsOnSeveralLines("one line \u{1F642}", first: first, last: CGRect(x: 230, y: 647, width: 18, height: 21)), "a picture letter is higher")
        XCTAssertFalse(TextFieldShape.standsOnSeveralLines("one line", first: nil, last: first))
    }

    /// Fails without: each of these places in the app.
    func testTheAppAsksBeforeItTakesAFieldForOneLine() throws {
        let fields = try RepositoryFiles.code(of: "Sources/WriteRight/AccessibilityContext.swift")
        XCTAssertTrue(fields.contains("let multiLine = !isPlainSingleLineTextRole(role) || TextFieldShape.isMessageBox("))
        let replacer = try RepositoryFiles.code(of: "Sources/WriteRight/TextReplacer.swift")
        XCTAssertEqual(replacer.components(separatedBy: "kAXValueAttribute as CFString, newVal").count - 1, 2, "the whole value is set in two places")
        XCTAssertEqual(replacer.components(separatedBy: "AccessibilityContext.isOneLine(el, role: context.elementRole, holding: fullVal)").count - 1, 2)
    }
}
