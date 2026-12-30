import XCTest
@testable import WriteRightCore

/// A made-up screen: a display, a window, the text field that is typed in, and what lies around it.
/// All numbers are invented; the layouts are modelled on the kinds of window people write in.
struct TestLayout {
    var screen = CGRect(x: 0, y: 70, width: 1512, height: 880)
    var window: CGRect?
    var field: CGRect?
    var caret: CGRect?
    var flagged: [CGRect] = []
    /// Buttons, labels, lines of other people's messages.
    var content: [CGRect] = []
    /// Other text fields, and the lines of text in the field itself.
    var text: [CGRect] = []

    var scene: OverlayScene {
        OverlayScene(field: field, flagged: flagged, caret: caret, window: window, screen: screen)
    }

    func occupancy(_ frame: CGRect) -> Occupancy {
        if text.contains(where: { $0.intersects(frame) }) { return .text }
        if content.contains(where: { $0.intersects(frame) }) { return .content }
        return .free
    }

    /// The answer the app gives: a quick look stops at the first thing it finds, so it may say
    /// "something" where a full look says "text".
    private func look(_ frame: CGRect, _ scrutiny: Scrutiny) -> Occupancy {
        let full = occupancy(frame)
        return scrutiny == .isItFree && full == .text && content.contains(where: { $0.intersects(frame) }) ? .content : full
    }

    static let badge = CGSize(width: 52, height: 26)
    static let toast = CGSize(width: 210, height: 32)
    static let card = CGSize(width: 398, height: 124)

    func badge(underlines: Bool = true, keepOff: [CGRect] = []) -> OverlayPlacement.Result? {
        OverlayPlacement.badge(size: Self.badge, scene: scene, underlinesShown: underlines, keepOff: keepOff, occupancy: look)
    }

    func toast(
        _ size: CGSize = TestLayout.toast,
        whileTyping: Bool = false,
        keepOff: [CGRect] = []
    ) -> OverlayPlacement.Result? {
        whileTyping
            ? OverlayPlacement.toastWhileTyping(size: size, scene: scene, keepOff: keepOff, occupancy: look)
            : OverlayPlacement.toast(size: size, scene: scene, keepOff: keepOff, occupancy: look)
    }

    func card(trigger: CGRect, size: CGSize = TestLayout.card, keepOff: [CGRect] = []) -> OverlayPlacement.Result? {
        OverlayPlacement.card(size: size, trigger: trigger, scene: scene, keepOff: keepOff, occupancy: look)
    }

    /// What nothing may lie on: the field, or a terminal's window below its title bar.
    var textArea: CGRect? {
        OverlayPlacement.textArea(of: scene)
    }
}

/// The owner's report was that the badge lay over the text he was writing. These tests hold the
/// rule that came out of it: the badge and the messages never cover the text field, whatever the
/// window looks like, and they do not sit on a button or on somebody's message either when there
/// is free ground.
///
/// Each test names the part of `OverlayPlacement` it stands on. Taking that part out makes the
/// test fail (checked by doing it, see the notes of the change).
final class OverlayPlacementTests: XCTestCase {
    // MARK: - What every result has to satisfy

    /// The rule itself, checked on a layout: nothing over the field, everything on the display,
    /// nothing on a button while a free place exists.
    private func assertRule(_ layout: TestLayout, file: StaticString = #filePath, line: UInt = #line) {
        for underlines in [true, false] {
            guard let badge = layout.badge(underlines: underlines) else { continue }
            assertOffTheField(badge, layout, "badge", file: file, line: line)
            XCTAssertTrue(layout.screen.contains(badge.frame), "badge off the display: \(badge)", file: file, line: line)
            if badge.isClear {
                XCTAssertEqual(layout.occupancy(badge.frame), .free, "badge on something: \(badge)", file: file, line: line)
            }
            XCTAssertNotEqual(layout.occupancy(badge.frame), .text, "badge on text: \(badge)", file: file, line: line)
        }
        if let toast = layout.toast() {
            XCTAssertTrue(layout.screen.contains(toast.frame), "message off the display: \(toast)", file: file, line: line)
            switch toast.place {
            case .leastText:
                break
            case .clearInside:
                // The one way into a field, and for a message only: a spot that holds none of
                // its text, in a field that reaches every corner of the display.
                XCTAssertEqual(layout.occupancy(toast.frame), .free, "message on text inside the field", file: file, line: line)
            default:
                assertOffTheField(toast, layout, "message", file: file, line: line)
                if toast.place != .screenCorner {
                    XCTAssertNotEqual(layout.occupancy(toast.frame), .text, "message on text: \(toast)", file: file, line: line)
                }
            }
        } else {
            XCTFail("a message has to be shown somewhere", file: file, line: line)
        }
    }

    private func assertOffTheField(
        _ result: OverlayPlacement.Result,
        _ layout: TestLayout,
        _ name: String,
        file: StaticString,
        line: UInt
    ) {
        // No way into the field, and none into a terminal's window below its title bar.
        guard let field = layout.textArea else { return }
        XCTAssertFalse(result.frame.intersects(field), "\(name) over the field: \(result)", file: file, line: line)
    }

    // MARK: - A chat box

    /// A chat window: a list of messages, and at the bottom the box to write in, with a row of
    /// formatting buttons above it and a row of buttons below it.
    private func chatBox(lines: Int) -> TestLayout {
        let boxHeight = CGFloat(20 + 18 * lines)
        var layout = TestLayout()
        layout.window = CGRect(x: 180, y: 140, width: 1080, height: 760)
        layout.field = CGRect(x: 456, y: 196, width: 788, height: boxHeight)
        let top = 196 + boxHeight
        layout.caret = CGRect(x: 640, y: 206, width: 1, height: 18)
        layout.flagged = [CGRect(x: 520, y: 206, width: 44, height: 18)]
        layout.content = [
            CGRect(x: 462, y: 156, width: 238, height: 28),      // buttons below the box
            CGRect(x: 1200, y: 156, width: 36, height: 28),      // the send button
            CGRect(x: 462, y: top + 6, width: 300, height: 28),  // formatting buttons above the box
            CGRect(x: 456, y: top + 56, width: 620, height: 18), // messages
            CGRect(x: 456, y: top + 82, width: 700, height: 18),
        ]
        // What is written in the box: every line runs to its right edge.
        layout.text = (0..<lines).map { CGRect(x: 466, y: 206 + CGFloat($0) * 18, width: 768, height: 18) }
        return layout
    }

    /// Stands on: the candidates hug the field from outside (`outsideCandidates`, the `keepOut`
    /// test). With the 1.3.0 anchor (80 points inside the right edge, on the flagged line) the
    /// badge lies on the last words of the line.
    func testOneLineChatBoxGetsTheBadgeAboveItsRightEnd() throws {
        let layout = chatBox(lines: 1)
        let badge = try XCTUnwrap(layout.badge())
        XCTAssertEqual(badge.place, .above)
        XCTAssertEqual(badge.frame, CGRect(x: 1192, y: 240, width: 52, height: 26))
        XCTAssertFalse(badge.frame.intersects(try XCTUnwrap(layout.field)))
        XCTAssertTrue(badge.isClear)
        assertRule(layout)
    }

    /// Stands on: the same, for a box that has grown. The place that was right for one line is
    /// inside the box of five lines, which is why the badge is taken off the screen with every
    /// key and placed anew after the next check (`FloatingPillPanelController.keyPressed`).
    func testTheSameBoxGrownToFiveLinesMovesTheBadgeUpWithIt() throws {
        let oneLine = try XCTUnwrap(chatBox(lines: 1).badge())
        let grown = chatBox(lines: 5)
        let field = try XCTUnwrap(grown.field)
        XCTAssertTrue(oneLine.frame.intersects(field), "the old place is over the fifth line now")

        let badge = try XCTUnwrap(grown.badge())
        XCTAssertEqual(badge.place, .above)
        XCTAssertEqual(badge.frame.minY, field.maxY + 6)
        XCTAssertFalse(badge.frame.intersects(field))
        assertRule(grown)
    }

    /// Stands on: the messages go through the same places as the badge (`toast`).
    func testAMessageGoesAboveTheChatBoxToo() throws {
        let layout = chatBox(lines: 5)
        let toast = try XCTUnwrap(layout.toast())
        XCTAssertEqual(toast.place, .above)
        XCTAssertFalse(toast.frame.intersects(try XCTUnwrap(layout.field)))
        XCTAssertEqual(layout.occupancy(toast.frame), .free)
    }

    /// Stands on: a place with a button under it is skipped (`firstClearPlace` asks `occupancy`).
    func testFormattingButtonsAboveTheRightEndPushTheBadgeLeftAlongTheEdge() throws {
        var layout = chatBox(lines: 1)
        layout.content.append(CGRect(x: 1196, y: 240, width: 44, height: 28)) // a button at the right end too
        let badge = try XCTUnwrap(layout.badge())
        XCTAssertEqual(badge.place, .above)
        XCTAssertEqual(badge.frame.minX, 1192 - 58, "one step to the left of the right end")
        XCTAssertEqual(layout.occupancy(badge.frame), .free)
        assertRule(layout)
    }

    /// Stands on: the order of the edges (top, then bottom) in `outsideCandidates`.
    func testAFullRowAboveSendsTheBadgeBelowTheBox() throws {
        var layout = chatBox(lines: 1)
        layout.content.append(CGRect(x: 456, y: 240, width: 788, height: 28)) // the row above is full
        let badge = try XCTUnwrap(layout.badge())
        XCTAssertEqual(badge.place, .below)
        // Right end first: but the send button is there. One step left is free.
        XCTAssertEqual(badge.frame, CGRect(x: 1192 - 58, y: 196 - 6 - 26, width: 52, height: 26))
        assertRule(layout)
    }

    // MARK: - A narrow side pane

    private func sidePane() -> TestLayout {
        var layout = TestLayout()
        layout.window = CGRect(x: 860, y: 110, width: 600, height: 800)
        layout.field = CGRect(x: 1172, y: 150, width: 276, height: 56)
        layout.caret = CGRect(x: 1190, y: 170, width: 1, height: 18)
        layout.content = [
            CGRect(x: 1172, y: 214, width: 276, height: 60), // the last message, right above the box
            CGRect(x: 1172, y: 118, width: 276, height: 26), // buttons below the box
            CGRect(x: 880, y: 320, width: 220, height: 400), // the main pane's messages, further up
        ]
        return layout
    }

    /// Stands on: the places beside the field (`.right`, `.left`), and on leaving out the ones
    /// that would stick out of the window.
    func testANarrowSidePaneGetsTheBadgeBesideTheBox() throws {
        let layout = sidePane()
        let badge = try XCTUnwrap(layout.badge())
        XCTAssertEqual(badge.place, .left, "above and below are taken, right of the box the window ends")
        XCTAssertEqual(badge.frame.maxX, 1172 - 6)
        // Level with the caret's line.
        XCTAssertEqual(badge.frame.midY, 179, accuracy: 0.5)
        let window = try XCTUnwrap(layout.window)
        XCTAssertTrue(window.contains(badge.frame))
        assertRule(layout)
    }

    /// Stands on: the title bar as a place for every window (`stripCandidates`), `badge`
    /// answering nil while underlines are shown, and `firstPlaceWithoutText` when they are not.
    func testACrowdedPaneShowsNoBadgeWhileUnderlinesMarkThePlace() throws {
        var layout = sidePane()
        layout.content.append(CGRect(x: 880, y: 120, width: 286, height: 160)) // the main pane is full down here too
        // Nothing beside the box is free. The title bar is.
        XCTAssertEqual(layout.badge()?.place, .titleStrip)

        // With buttons along the title bar nothing is free: the underline is the sign.
        let window = try XCTUnwrap(layout.window)
        layout.content.append(CGRect(x: window.minX, y: window.maxY - 28, width: window.width, height: 28))
        XCTAssertNil(layout.badge(underlines: true))

        // Without an underline one sign has to show: the first place that holds no text.
        let forced = try XCTUnwrap(layout.badge(underlines: false))
        XCTAssertFalse(forced.isClear)
        XCTAssertEqual(forced.place, .above)
        XCTAssertFalse(forced.frame.intersects(try XCTUnwrap(layout.field)))
        XCTAssertEqual(layout.occupancy(forced.frame), .content)
        assertRule(layout)
    }

    // MARK: - Mail

    private func mailCompose() -> TestLayout {
        var layout = TestLayout()
        layout.window = CGRect(x: 300, y: 150, width: 720, height: 640)
        layout.field = CGRect(x: 300, y: 150, width: 720, height: 536) // the body
        layout.caret = CGRect(x: 420, y: 640, width: 1, height: 18)
        layout.flagged = [CGRect(x: 340, y: 640, width: 50, height: 18)]
        layout.text = [
            CGRect(x: 380, y: 726, width: 630, height: 24), // "To"
            CGRect(x: 380, y: 694, width: 630, height: 24), // "Subject", right above the body
            CGRect(x: 320, y: 640, width: 400, height: 18), // the first line of the mail
        ]
        return layout
    }

    /// Stands on: another text field counts as text (never covered, `occupancy != .text`), and
    /// on the title bar as the next place (`stripCandidates`).
    func testMailBodyUnderASubjectFieldSendsTheBadgeToTheTitleBar() throws {
        let layout = mailCompose()
        let badge = try XCTUnwrap(layout.badge())
        XCTAssertEqual(badge.place, .titleStrip)
        XCTAssertEqual(badge.frame, CGRect(x: 958, y: 763, width: 52, height: 26))
        XCTAssertEqual(layout.occupancy(badge.frame), .free)

        // Even when one sign has to be shown it does not go onto the subject.
        let forced = try XCTUnwrap(layout.badge(underlines: false))
        XCTAssertNotEqual(layout.occupancy(forced.frame), .text)
        assertRule(layout)
    }

    // MARK: - A search field

    /// Stands on: a place that would stick out of the window is left out (`withinWindow`), and a
    /// list under the field counts as taken.
    func testASmallSearchFieldInAToolbarGetsTheBadgeBesideIt() throws {
        var layout = TestLayout()
        layout.window = CGRect(x: 200, y: 200, width: 900, height: 600)
        layout.field = CGRect(x: 860, y: 758, width: 220, height: 30)
        layout.content = [
            CGRect(x: 760, y: 760, width: 36, height: 26),  // a toolbar button
            CGRect(x: 220, y: 700, width: 860, height: 40), // the first rows of the list below
        ]
        let badge = try XCTUnwrap(layout.badge())
        XCTAssertEqual(badge.place, .left)
        XCTAssertEqual(badge.frame, CGRect(x: 802, y: 760, width: 52, height: 26))
        assertRule(layout)
    }

    // MARK: - A document that fills its window

    private func document(maximized: Bool, linesOfText: Int) -> TestLayout {
        var layout = TestLayout()
        let window = maximized ? layout.screen : CGRect(x: 100, y: 90, width: 1000, height: 800)
        layout.window = window
        let field = CGRect(x: window.minX, y: window.minY, width: window.width, height: window.height - 28)
        layout.field = field
        // Lines from the top down, each running to the right margin.
        layout.text = (0..<linesOfText).map {
            CGRect(x: field.minX + 20, y: field.maxY - 30 - CGFloat($0) * 22, width: field.width - 40, height: 18)
        }
        let last = layout.text.last ?? CGRect(x: field.minX + 20, y: field.maxY - 30, width: 0, height: 18)
        layout.caret = CGRect(x: last.minX + 300, y: last.minY, width: 1, height: 18)
        layout.flagged = [CGRect(x: last.minX + 120, y: last.minY, width: 48, height: 18)]
        return layout
    }

    /// Stands on: `stripCandidates`. No place outside such a field is inside its window.
    func testADocumentThatFillsItsWindowGetsTheBadgeInTheTitleBar() throws {
        for maximized in [false, true] {
            let layout = document(maximized: maximized, linesOfText: 12)
            let badge = try XCTUnwrap(layout.badge())
            XCTAssertEqual(badge.place, .titleStrip)
            let window = try XCTUnwrap(layout.window)
            // A plain title bar is two points higher than the badge: it stands at the top of the
            // window, inside it, with those two points to the document.
            XCTAssertEqual(badge.frame.maxY, window.maxY)
            XCTAssertEqual(badge.frame.minY, try XCTUnwrap(layout.field).maxY + 2)
            XCTAssertFalse(badge.frame.intersects(try XCTUnwrap(layout.field)))
            assertRule(layout)
        }
    }

    /// Stands on: `candidates` holding no place inside the field. The page below the written
    /// lines is empty, and it is where the next lines go: no badge there. In the first version
    /// of this rule a field of this size got the badge inside, at its edge.
    func testWithButtonsInTheTitleBarADocumentGetsNoBadgeInsideIt() throws {
        var layout = document(maximized: true, linesOfText: 12)
        let window = try XCTUnwrap(layout.window)
        let field = try XCTUnwrap(layout.field)
        layout.content.append(CGRect(x: window.minX, y: window.maxY - 28, width: window.width, height: 28))

        XCTAssertNil(layout.badge(underlines: true), "the underlines are the sign")
        // Without underlines one sign has to show: on the buttons of the title bar.
        let forced = try XCTUnwrap(layout.badge(underlines: false))
        XCTAssertEqual(forced.place, .titleStrip)
        XCTAssertFalse(forced.isClear)
        XCTAssertFalse(forced.frame.intersects(field))
        assertRule(layout)
    }

    /// Stands on: `linesToKeepClear`, for the one piece that may go inside a field: a message in
    /// a field that fills the display. The end of a short line is empty, and it is where the
    /// next words go.
    func testAMessageInsideAFullScreenDocumentKeepsOffTheLineThatIsBeingWritten() throws {
        var layout = TestLayout()
        layout.screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        layout.window = layout.screen
        layout.field = layout.screen
        // One short line at the top of an otherwise empty page.
        let line = CGRect(x: 20, y: 940, width: 260, height: 18)
        layout.text = [line]
        layout.flagged = [CGRect(x: line.minX + 120, y: line.minY, width: 48, height: 18)]
        layout.caret = CGRect(x: line.maxX, y: line.minY, width: 1, height: 18)

        let toast = try XCTUnwrap(layout.toast())
        XCTAssertEqual(toast.place, .clearInside)
        XCTAssertEqual(layout.occupancy(toast.frame), .free)
        // A line and a half of room: 27 points for a line of 18.
        XCTAssertTrue(
            toast.frame.maxY < line.minY - 27 || toast.frame.minY > line.maxY + 27,
            "the message is level with the line that is being written: \(toast.frame)"
        )
        assertRule(layout)
    }

    /// Stands on: nil when nothing is free, and no fallback into the field's text.
    func testADocumentFullOfTextShowsNoBadgeInsideIt() throws {
        var layout = document(maximized: true, linesOfText: 40)
        let window = try XCTUnwrap(layout.window)
        let field = try XCTUnwrap(layout.field)
        layout.content.append(CGRect(x: window.minX, y: window.maxY - 28, width: window.width, height: 28))
        // The lines reach the right edge and the bottom of the page.
        XCTAssertLessThan(try XCTUnwrap(layout.text.last).minY, field.minY + 40)

        XCTAssertNil(layout.badge(underlines: true))
        // One sign has to show: over the buttons of the title bar, not over the text.
        let forced = try XCTUnwrap(layout.badge(underlines: false))
        XCTAssertEqual(forced.place, .titleStrip)
        XCTAssertFalse(forced.isClear)
        XCTAssertFalse(forced.frame.intersects(field))
    }

    /// Stands on: the order in `toast`: outside the field on something that is no text, then a
    /// corner of the display off the field, and only then a spot inside. A message is read and
    /// gone; a spot inside the document is where the next lines go.
    func testAMessageStaysOutOfADocumentEvenWhenASpotInsideIsEmpty() throws {
        // Buttons all along the title bar, an empty page below it.
        var layout = document(maximized: false, linesOfText: 3)
        let window = try XCTUnwrap(layout.window)
        let field = try XCTUnwrap(layout.field)
        layout.content.append(CGRect(x: window.minX, y: window.maxY - 28, width: window.width, height: 28))
        XCTAssertNil(layout.badge(), "no badge in the empty page either")

        // A message is higher than a plain title bar: it stands above the document, across the
        // top edge of the window, on the buttons.
        let acrossTheTitleBar = try XCTUnwrap(layout.toast())
        XCTAssertEqual(acrossTheTitleBar.place, .above)
        XCTAssertFalse(acrossTheTitleBar.isClear)
        XCTAssertEqual(acrossTheTitleBar.frame.minY, field.maxY + 8)
        XCTAssertFalse(acrossTheTitleBar.frame.intersects(field))

        // The title bar holds a text field (an address bar): then beside the window, on
        // whatever lies there.
        layout.text.append(CGRect(x: window.minX, y: window.maxY - 28, width: window.width, height: 28))
        layout.content = [CGRect(x: 0, y: 70, width: 1512, height: 880)] // other windows all around
        let besideTheWindow = try XCTUnwrap(layout.toast())
        XCTAssertEqual(besideTheWindow.place, .right)
        XCTAssertFalse(besideTheWindow.isClear)
        XCTAssertFalse(besideTheWindow.frame.intersects(window))

        // Text fields all around as well: a corner of the display that the document does not
        // reach, before any spot inside the document.
        layout.text.append(CGRect(x: window.maxX, y: 70, width: 1512 - window.maxX, height: 880))
        layout.text.append(CGRect(x: 0, y: 70, width: window.minX, height: 880))
        let inACorner = try XCTUnwrap(layout.toast())
        XCTAssertEqual(inACorner.place, .screenCorner)
        XCTAssertFalse(inACorner.frame.intersects(field))
    }

    /// Stands on: `lastResort`, the last resort of a message. A message answers something
    /// the person asked for, so it is shown even here: as far from the caret as the field allows.
    func testAMessageInAFullScreenDocumentFullOfTextKeepsAwayFromTheCaret() throws {
        var layout = TestLayout()
        layout.screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        layout.window = layout.screen
        layout.field = layout.screen
        layout.text = [layout.screen]
        layout.caret = CGRect(x: 400, y: 120, width: 1, height: 18) // near the bottom

        XCTAssertNil(layout.badge(underlines: true))
        XCTAssertNil(layout.badge(underlines: false), "no place outside the text: no badge at all")

        let toast = try XCTUnwrap(layout.toast())
        XCTAssertEqual(toast.place, .leastText)
        XCTAssertGreaterThan(toast.frame.minY, 800, "the caret is at the bottom, the message at the top")
        XCTAssertTrue(layout.screen.contains(toast.frame))
    }

    // MARK: - A terminal

    private func terminal() -> TestLayout {
        var layout = TestLayout()
        layout.window = CGRect(x: 431, y: 150, width: 965, height: 589)
        layout.field = nil // a terminal's text view is not asked for its frame
        return layout
    }

    /// Stands on: `stripCandidates` for a window whose field is not known. In 1.3.0 the badge
    /// went 20 points inside the lower right corner of the window, onto the prompt line.
    func testATerminalGetsTheBadgeInItsTitleBar() throws {
        let layout = terminal()
        let window = try XCTUnwrap(layout.window)
        let badge = try XCTUnwrap(layout.badge(underlines: false))
        XCTAssertEqual(badge.place, .titleStrip)
        XCTAssertEqual(badge.frame, CGRect(x: 1334, y: 712, width: 52, height: 26))
        XCTAssertGreaterThanOrEqual(badge.frame.minY, window.maxY - 28, "inside the title bar")
        // Nowhere near the last line, where the prompt is.
        XCTAssertGreaterThan(badge.frame.minY, window.minY + 500)
        assertRule(layout)
    }

    /// Stands on: `textArea`: a window whose field is not known is all text below its title bar,
    /// and nothing goes there. The right end of the output's lines is empty now and full a
    /// moment later, without a key being pressed. In the first version of this rule the badge
    /// took such an empty spot at the right edge.
    func testATerminalWithTabsInItsTitleBarGetsTheBadgeOnTheTabsNotInItsText() throws {
        var layout = terminal()
        let window = try XCTUnwrap(layout.window)
        layout.content = [CGRect(x: window.minX, y: window.maxY - 28, width: window.width, height: 28)]
        // Output: the first three lines run to the right edge, the rest are short.
        layout.text = (0..<20).map {
            CGRect(x: 441, y: 690 - CGFloat($0) * 16, width: $0 < 3 ? 945 : 420, height: 14)
        }
        // A terminal gives no underlines, so one sign has to show.
        let badge = try XCTUnwrap(layout.badge(underlines: false))
        XCTAssertEqual(badge.place, .titleStrip)
        XCTAssertFalse(badge.isClear)
        XCTAssertGreaterThanOrEqual(badge.frame.minY, window.maxY - 28, "inside the title bar")
        XCTAssertFalse(badge.frame.intersects(try XCTUnwrap(layout.textArea)))
        // Output that fills every line to the right edge later finds nothing of the badge there.
        let laterOutput = (0..<34).map { CGRect(x: 441, y: 690 - CGFloat($0) * 16, width: 945, height: 14) }
        XCTAssertFalse(laterOutput.contains { $0.intersects(badge.frame) })
        assertRule(layout)
    }

    /// Stands on: `firstPlaceWithoutText` refusing a place with text under it.
    func testAFullScreenTerminalFullOfTextShowsNoBadge() {
        var layout = TestLayout()
        layout.screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        layout.window = layout.screen
        layout.text = [layout.screen] // every cell holds a character
        XCTAssertNil(layout.badge(underlines: false))
    }

    /// Stands on: `screenCorner`, when neither the field nor the window is known.
    func testWithNothingKnownTheBadgeGoesToTheCornerOfTheDisplay() throws {
        let layout = TestLayout()
        let badge = try XCTUnwrap(layout.badge(underlines: false))
        XCTAssertEqual(badge.place, .screenCorner)
        XCTAssertTrue(layout.screen.contains(badge.frame))
        XCTAssertGreaterThan(badge.frame.minX, layout.screen.maxX - 100)
        XCTAssertNil(layout.badge(underlines: true))
    }

    // MARK: - The edges of the display

    /// Stands on: the test that a place lies fully on the display (`contains(area, frame)`), and
    /// on sliding along the edge (`clamp`).
    func testAFieldAtEachEdgeOfTheDisplayKeepsTheBadgeOnTheDisplay() throws {
        let screen = TestLayout().screen
        let fields: [(String, CGRect, OverlayPlacement.Place)] = [
            ("top", CGRect(x: 400, y: screen.maxY - 30, width: 500, height: 30), .below),
            ("bottom", CGRect(x: 400, y: screen.minY, width: 500, height: 30), .above),
            ("right", CGRect(x: screen.maxX - 300, y: 400, width: 300, height: 30), .above),
            ("left", CGRect(x: screen.minX, y: 400, width: 300, height: 30), .above),
            ("top right corner", CGRect(x: screen.maxX - 40, y: screen.maxY - 30, width: 40, height: 30), .below),
        ]
        for (name, field, expected) in fields {
            var layout = TestLayout()
            layout.window = screen
            layout.field = field
            let badge = try XCTUnwrap(layout.badge(), name)
            XCTAssertEqual(badge.place, expected, name)
            XCTAssertTrue(screen.insetBy(dx: 4, dy: 4).contains(badge.frame), "\(name): \(badge.frame)")
            XCTAssertFalse(badge.frame.intersects(field), name)
            assertRule(layout)
        }
    }

    /// Stands on: nothing in the engine assuming that coordinates are positive.
    func testASecondDisplayLeftOfTheMainOneWithNegativeCoordinates() throws {
        var layout = TestLayout()
        layout.screen = CGRect(x: -1920, y: -100, width: 1920, height: 1025)
        layout.window = CGRect(x: -1700, y: -40, width: 1300, height: 800)
        layout.field = CGRect(x: -1280, y: -10, width: 860, height: 44)
        layout.flagged = [CGRect(x: -1200, y: 2, width: 40, height: 18)]

        let badge = try XCTUnwrap(layout.badge())
        XCTAssertEqual(badge.frame, CGRect(x: -472, y: 40, width: 52, height: 26))
        XCTAssertTrue(layout.screen.contains(badge.frame))

        let card = try XCTUnwrap(layout.card(trigger: layout.flagged[0]))
        XCTAssertEqual(card.place, .above)
        XCTAssertTrue(layout.screen.contains(card.frame))
        XCTAssertFalse(card.frame.intersects(try XCTUnwrap(layout.field)))
        assertRule(layout)
    }

    func testAFullScreenWindow() throws {
        var layout = TestLayout()
        layout.screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        layout.window = layout.screen
        layout.field = CGRect(x: 320, y: 24, width: 1160, height: 44) // a chat box at the bottom
        let badge = try XCTUnwrap(layout.badge())
        XCTAssertEqual(badge.place, .above)
        assertRule(layout)

        // The same window with a document that fills it and holds little text: no title bar in
        // full screen, nothing beside the document, and no badge inside it.
        layout.field = layout.screen
        layout.text = [CGRect(x: 20, y: 900, width: 900, height: 60)]
        layout.caret = CGRect(x: 600, y: 900, width: 1, height: 18)
        XCTAssertNil(layout.badge(underlines: true))
        XCTAssertNil(layout.badge(underlines: false))
        // A message still has to be shown: where the page holds no text.
        let message = try XCTUnwrap(layout.toast())
        XCTAssertEqual(message.place, .clearInside)
        XCTAssertEqual(layout.occupancy(message.frame), .free)
        assertRule(layout)
    }

    // MARK: - The message that comes while somebody types

    /// "Will not change … again" comes up between two keys. Where there is room it stands so far
    /// off the box that the box can grow by two lines without reaching it.
    ///
    /// Stands on: the first pass of `toastWhileTyping`, with `Metrics.messageWhileTyping`.
    func testTheMessageAboutALearnedWordStandsFurtherOffTheBox() throws {
        var layout = chatBox(lines: 1)
        layout.content.removeAll { $0.minY > 240 } // no row of buttons and no messages right above
        let field = try XCTUnwrap(layout.field)

        let usual = try XCTUnwrap(layout.toast())
        XCTAssertEqual(usual.place, .above)
        XCTAssertEqual(usual.frame.minY, field.maxY + 8)

        let whileTyping = try XCTUnwrap(layout.toast(whileTyping: true))
        XCTAssertEqual(whileTyping.place, .above)
        XCTAssertTrue(whileTyping.isClear)
        XCTAssertGreaterThanOrEqual(whileTyping.frame.minY, field.maxY + SignBoard.reachOfAGrowingField)
        XCTAssertEqual(layout.occupancy(whileTyping.frame), .free)

        var board = SignBoard()
        board.messageShown(at: whileTyping.frame, field: field, outlastsTyping: true)
        XCTAssertFalse(board.messageIsNearField, "a line or two more do not come that far")
        // Two more lines of 18 points: the message is still off the box.
        let grown = CGRect(x: field.minX, y: field.minY, width: field.width, height: field.height + 36)
        _ = board.key(.changesText, at: 101)
        XCTAssertFalse(try XCTUnwrap(board.message).intersects(grown))
    }

    /// What brings the box to that message all the same: Return pressed three times while it is on
    /// screen, or a page scrolled under it. Neither takes the message away, so it has to move.
    ///
    /// Stands on: `SignBoard.watchesField` for a message that outlasts typing.
    func testTheMessageMovesWhenTheBoxComesToIt() throws {
        func box(lines: Int, movedUp: CGFloat = 0) -> TestLayout {
            var layout = chatBox(lines: lines)
            layout.content.removeAll()
            layout.text = []
            layout.flagged = []
            layout.field = layout.field?.offsetBy(dx: 0, dy: movedUp)
            layout.caret = layout.caret?.offsetBy(dx: 0, dy: movedUp)
            return layout
        }
        let before = box(lines: 1)
        for (after, keys) in [(box(lines: 4), true), (box(lines: 1, movedUp: 60), false)] {
            let place = try XCTUnwrap(before.toast(whileTyping: true))
            var board = SignBoard()
            board.messageShown(at: place.frame, field: before.field, outlastsTyping: true)
            for tick in 0..<3 {
                let now = 101 + Double(tick) * 0.3
                if keys {
                    _ = board.key(.changesText, at: now)
                    _ = board.lineEnded()
                } else {
                    _ = board.scrolled(at: now)
                }
            }
            let field = try XCTUnwrap(after.field)
            XCTAssertTrue(try XCTUnwrap(board.message).intersects(field), "the box did not reach the message")

            // The look at the field finds that out, and the message is placed again.
            XCTAssertTrue(board.watchesField)
            let start = FieldWatch(frame: before.field, characters: nil)
            XCTAssertTrue(start.hasChanged(frame: field, characters: nil))
            XCTAssertEqual(board.fieldChanged(at: 102), [.placeMessageAgain])
            let next = try XCTUnwrap(after.toast(whileTyping: true))
            XCTAssertFalse(next.frame.intersects(field))
        }
    }

    /// Stands on: the second pass of `toastWhileTyping`. With other people's messages further up,
    /// a list of rooms on the left and buttons in the title bar, the free row right above the
    /// box is taken, as for every message, and the box is watched.
    func testWithoutRoomFurtherOffTheMessageStandsRightAboveTheBoxAndTheBoxIsWatched() throws {
        func crowdedChatBox(lines: Int) -> TestLayout {
            var layout = chatBox(lines: lines)
            layout.content.append(CGRect(x: 190, y: 150, width: 240, height: 700))
            layout.content.append(CGRect(x: 180, y: 860, width: 1080, height: 40))
            return layout
        }
        let layout = crowdedChatBox(lines: 1)
        let field = try XCTUnwrap(layout.field)
        let toast = try XCTUnwrap(layout.toast(whileTyping: true))
        XCTAssertEqual(toast.place, .above)
        XCTAssertEqual(toast, layout.toast())
        XCTAssertFalse(toast.frame.intersects(field))

        var board = SignBoard()
        board.messageShown(at: toast.frame, field: field, outlastsTyping: true)
        XCTAssertTrue(board.watchesField)
        XCTAssertEqual(board.fieldChanged(at: 101), [.placeMessageAgain])

        // The box grew by a line meanwhile. The new place is off the box as it is now.
        let grown = crowdedChatBox(lines: 2)
        let moved = try XCTUnwrap(grown.toast(whileTyping: true))
        XCTAssertFalse(moved.frame.intersects(try XCTUnwrap(grown.field)))
    }

    /// Stands on: `toastWhileTyping` going back to the usual room for the title bar. The caret is
    /// on the first line, right under it: with the larger room the title bar would count as too
    /// close, and the message would end up in the page.
    func testInAMaximizedDocumentTheMessageStandsInTheTitleBarAlsoWithTheCaretOnTheFirstLine() throws {
        var layout = TestLayout()
        layout.window = layout.screen
        let window = layout.screen
        layout.field = CGRect(x: window.minX, y: window.minY, width: window.width, height: window.height - 52)
        layout.caret = CGRect(x: 300, y: window.maxY - 52 - 20, width: 1, height: 18)
        let toast = try XCTUnwrap(layout.toast(whileTyping: true))
        XCTAssertEqual(toast.place, .titleStrip)
        XCTAssertFalse(toast.frame.intersects(try XCTUnwrap(layout.field)))
    }

    /// A page that fills the display: an empty spot of it, off the line that is being written.
    /// When every spot holds text, nothing is shown. "Fixed" answers a key and is shown there all
    /// the same; this message was not asked for.
    ///
    /// Stands on: nil for `.leastText` in `toastWhileTyping`.
    func testTheMessageAboutALearnedWordIsNeverPutOnTheTextBeingWritten() throws {
        var layout = TestLayout()
        layout.screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        layout.window = layout.screen
        layout.field = layout.screen
        layout.text = [CGRect(x: 20, y: 900, width: 900, height: 60)]
        layout.caret = CGRect(x: 600, y: 900, width: 1, height: 18)
        let toast = try XCTUnwrap(layout.toast(whileTyping: true))
        XCTAssertEqual(toast.place, .clearInside)
        XCTAssertEqual(layout.occupancy(toast.frame), .free)

        layout.text = [layout.screen]
        XCTAssertEqual(layout.toast()?.place, .leastText)
        XCTAssertNil(layout.toast(whileTyping: true))
    }

    /// Around the field it is a message like any other. In a chat whose conversation reaches down
    /// to the box, with a list of rooms and a title beside it, it stands on a line of that
    /// conversation; with other text fields all around the box it stands in a corner of the
    /// display. Off the box it is both times, and that is what the documents promise.
    ///
    /// Stands on: `toastWhileTyping` going back to `toast`. The second half fails when a document
    /// promises more.
    func testWithNoFreePlaceTheMessageIsStillOffTheBoxAndNoMoreIsPromised() throws {
        var chat = chatBox(lines: 1)
        let box = try XCTUnwrap(chat.field)
        chat.content = stride(from: box.maxY + 4, to: 860, by: 20).map { CGRect(x: 456, y: $0, width: 788, height: 18) }
        chat.content.append(CGRect(x: 190, y: 150, width: 240, height: 700))
        chat.content.append(CGRect(x: 180, y: 860, width: 1080, height: 40))
        chat.content.append(CGRect(x: 456, y: 146, width: 788, height: 44))
        let onTheConversation = try XCTUnwrap(chat.toast(whileTyping: true))
        XCTAssertEqual(onTheConversation.place, .above)
        XCTAssertFalse(onTheConversation.isClear)
        XCTAssertEqual(chat.occupancy(onTheConversation.frame), .content)
        XCTAssertFalse(onTheConversation.frame.intersects(box))

        var crowded = TestLayout()
        crowded.window = crowded.screen
        let field = CGRect(x: 300, y: 300, width: 900, height: 200)
        crowded.field = field
        crowded.caret = CGRect(x: 320, y: 470, width: 1, height: 18)
        crowded.text = [
            CGRect(x: 0, y: 500, width: 1512, height: 450), CGRect(x: 0, y: 70, width: 1512, height: 230),
            CGRect(x: 0, y: 300, width: 300, height: 200), CGRect(x: 1200, y: 300, width: 312, height: 200),
        ]
        let inTheCorner = try XCTUnwrap(crowded.toast(whileTyping: true))
        XCTAssertEqual(inTheCorner.place, .screenCorner)
        XCTAssertFalse(inTheCorner.frame.intersects(field))

        for document in ["README.md", "CHANGELOG.md"] {
            let text = try RepositoryFiles.text(of: document)
            XCTAssertFalse(text.contains("never lies on text"), document)
            XCTAssertTrue(
                text.contains("It is never put on the text of the field you are typing in: when that field fills the whole display and has no empty spot, the message is left out."),
                document
            )
        }
    }

    /// Stands on: `OverlayPlacement.message`, which the app asks for every message. It gives each
    /// kind its own rule. One that answers a key is always shown, on a display smaller than the
    /// message too; one that comes by itself is left out where its rule has no place.
    func testEachKindOfMessageGetsItsOwnRule() throws {
        func message(_ layout: TestLayout, outlastsTyping: Bool, keepOff: [CGRect] = []) -> OverlayPlacement.Result? {
            OverlayPlacement.message(
                size: TestLayout.toast, scene: layout.scene, outlastsTyping: outlastsTyping, keepOff: keepOff,
                occupancy: { frame, _ in layout.occupancy(frame) }
            )
        }
        var layout = chatBox(lines: 1)
        layout.content.removeAll { $0.minY > 240 }
        let badge = try XCTUnwrap(layout.badge()).frame
        let answer = try XCTUnwrap(message(layout, outlastsTyping: false, keepOff: [badge]))
        let byItself = try XCTUnwrap(message(layout, outlastsTyping: true, keepOff: [badge]))
        XCTAssertEqual(answer, layout.toast(keepOff: [badge]))
        XCTAssertEqual(byItself, layout.toast(whileTyping: true, keepOff: [badge]))
        XCTAssertNotEqual(answer.frame, byItself.frame)

        var full = TestLayout()
        full.screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        full.window = full.screen
        full.field = full.screen
        full.text = [full.screen]
        full.caret = CGRect(x: 600, y: 900, width: 1, height: 18)
        XCTAssertEqual(message(full, outlastsTyping: false)?.place, .leastText)
        XCTAssertNil(message(full, outlastsTyping: true))

        var tiny = TestLayout()
        tiny.screen = CGRect(x: 0, y: 0, width: 200, height: 150)
        XCTAssertNil(tiny.toast())
        let shown = try XCTUnwrap(message(tiny, outlastsTyping: false))
        XCTAssertEqual(shown.frame, CGRect(x: 200 - 210 - 28, y: 62, width: 210, height: 32))
        XCTAssertFalse(shown.isClear)
        XCTAssertNil(message(tiny, outlastsTyping: true))
    }

    /// Stands on: `keepOff` reaching both passes of `toastWhileTyping`.
    func testTheMessageKeepsOffTheBadge() throws {
        for lines in [1, 5] {
            let layout = chatBox(lines: lines)
            let badge = try XCTUnwrap(layout.badge())
            let toast = try XCTUnwrap(layout.toast(whileTyping: true, keepOff: [badge.frame]))
            XCTAssertFalse(toast.frame.intersects(badge.frame))
            XCTAssertFalse(toast.frame.intersects(try XCTUnwrap(layout.field)))
        }
    }

    // MARK: - The order of the places

    /// Stands on: `candidates` listing the places in the documented order, and the first free
    /// one being taken.
    func testThePlacesAreTriedInOrder() throws {
        var layout = TestLayout()
        layout.window = CGRect(x: 100, y: 100, width: 1200, height: 800)
        layout.field = CGRect(x: 400, y: 400, width: 600, height: 200)
        let places = OverlayPlacement.candidates(size: TestLayout.badge, scene: layout.scene).map(\.place)
        XCTAssertEqual(places, [
            .above, .above, .above, .below, .below, .below, .right, .left,
            // The title bar comes last. The field is large, and there is still no place in it.
            .titleStrip, .titleStrip, .titleStrip,
        ])

        // Block them one after the other: the result walks down the list.
        let all = OverlayPlacement.candidates(size: TestLayout.badge, scene: layout.scene)
        for index in all.indices {
            layout.content = all[..<index].map(\.frame)
            let badge = try XCTUnwrap(layout.badge())
            XCTAssertEqual(badge.frame, all[index].frame, "with the first \(index) places taken")
        }
        layout.content = all.map(\.frame)
        XCTAssertNil(layout.badge(), "nil when nothing is free")
    }

    /// Stands on: `Memo`. Asking costs time in another app, so a place is asked once with a quick
    /// look, and once more in full only when a sign has to be shown on something.
    func testAPlaceIsLookedAtQuicklyFirstAndInFullOnlyWhenASignHasToBeShown() {
        var layout = TestLayout()
        layout.window = CGRect(x: 100, y: 100, width: 1200, height: 800)
        layout.field = CGRect(x: 400, y: 400, width: 600, height: 60)

        var asked: [(CGRect, Scrutiny)] = []
        let withUnderlines = OverlayPlacement.badge(size: TestLayout.badge, scene: layout.scene, underlinesShown: true) { frame, scrutiny in
            asked.append((frame, scrutiny))
            return .content
        }
        XCTAssertNil(withUnderlines)
        XCTAssertFalse(asked.isEmpty)
        XCTAssertTrue(asked.allSatisfy { $0.1 == .isItFree }, "underlines mark the place: quick looks only")
        for (frame, _) in asked {
            XCTAssertEqual(asked.filter { $0.0 == frame }.count, 1, "asked twice: \(frame)")
        }

        asked = []
        let alone = OverlayPlacement.badge(size: TestLayout.badge, scene: layout.scene, underlinesShown: false) { frame, scrutiny in
            asked.append((frame, scrutiny))
            return .content
        }
        XCTAssertNotNil(alone)
        let full = asked.filter { $0.1 == .holdsText }
        XCTAssertEqual(full.count, 1, "the first place is looked at in full, and taken")
        XCTAssertEqual(full.first?.0, alone?.frame)

        // A place that was found to hold text is not asked about a second time.
        asked = []
        let none = OverlayPlacement.badge(size: TestLayout.badge, scene: layout.scene, underlinesShown: false) { frame, scrutiny in
            asked.append((frame, scrutiny))
            return .text
        }
        XCTAssertNil(none)
        for (frame, _) in asked {
            XCTAssertEqual(asked.filter { $0.0 == frame }.count, 1, "asked twice: \(frame)")
        }
    }

    /// Stands on: the second, full look in `firstPlaceWithoutText`. A quick look that stopped at
    /// a button does not know that a text field begins a few points further.
    func testASignThatHasToBeShownStillKeepsOffTextTheQuickLookDidNotSee() throws {
        var layout = TestLayout()
        layout.window = CGRect(x: 100, y: 100, width: 1200, height: 800)
        layout.field = CGRect(x: 400, y: 400, width: 600, height: 60)
        let all = OverlayPlacement.candidates(size: TestLayout.badge, scene: layout.scene)
        // Something on every place; on the first of them there is another text field as well.
        layout.content = all.map(\.frame)
        layout.text = [all[0].frame.insetBy(dx: 10, dy: 6)]

        let badge = try XCTUnwrap(layout.badge(underlines: false))
        XCTAssertFalse(badge.isClear)
        XCTAssertEqual(badge.frame, all[1].frame, "the first place holds text: the second is taken")
        XCTAssertNotEqual(layout.occupancy(badge.frame), .text)
    }

    /// Stands on: `OverlayScene.usable`. Frames come from other apps.
    func testFramesThatMakeNoSenseCountAsNotKnown() {
        let screen = TestLayout().screen
        XCTAssertNil(OverlayScene(field: .null, screen: screen).field)
        XCTAssertNil(OverlayScene(field: .infinite, screen: screen).field)
        XCTAssertNil(OverlayScene(field: CGRect(x: CGFloat.nan, y: 0, width: 100, height: 30), screen: screen).field)
        XCTAssertNil(OverlayScene(field: CGRect(x: 0, y: 0, width: 4, height: 30), screen: screen).field)
        XCTAssertNil(OverlayScene(field: nil, window: CGRect(x: 0, y: 0, width: 10, height: 10), screen: screen).window)
        // A frame given with a negative size is the same rectangle.
        XCTAssertEqual(
            OverlayScene(field: CGRect(x: 500, y: 300, width: -200, height: -40), screen: screen).field,
            CGRect(x: 300, y: 260, width: 200, height: 40)
        )
    }

    // MARK: - The card

    /// Stands on: `card` going around the field (`cardFrame`). In 1.3.0 the card opened 6 points
    /// below the word, over the other lines of the box.
    func testTheCardOpensAboveAChatBoxNotOverItsLines() throws {
        let layout = chatBox(lines: 5)
        let field = try XCTUnwrap(layout.field)
        let word = CGRect(x: 520, y: 260, width: 44, height: 18) // on the second line from the top
        let card = try XCTUnwrap(layout.card(trigger: word))
        XCTAssertEqual(card.place, .above)
        XCTAssertFalse(card.frame.intersects(field))
        XCTAssertEqual(card.frame.minY, field.maxY + 8)
        XCTAssertEqual(card.frame.minX, word.minX - 6, "near the word")
        XCTAssertTrue(layout.screen.contains(card.frame))
    }

    /// Stands on: the order above, below, beside in `sidesInOrder`, each tested for room.
    func testTheCardGoesBelowOrBesideWhenThereIsNoRoomAbove() throws {
        let screen = TestLayout().screen
        var layout = TestLayout()
        layout.window = screen
        // A field at the top of the display: below.
        layout.field = CGRect(x: 300, y: screen.maxY - 60, width: 600, height: 50)
        var card = try XCTUnwrap(layout.card(trigger: CGRect(x: 340, y: screen.maxY - 40, width: 40, height: 18)))
        XCTAssertEqual(card.place, .below)
        XCTAssertFalse(card.frame.intersects(try XCTUnwrap(layout.field)))

        // A field as high as the display and half as wide: beside it.
        layout.field = CGRect(x: 0, y: screen.minY, width: 700, height: screen.height)
        card = try XCTUnwrap(layout.card(trigger: CGRect(x: 560, y: 500, width: 40, height: 18)))
        XCTAssertEqual(card.place, .right)
        XCTAssertFalse(card.frame.intersects(try XCTUnwrap(layout.field)))
        XCTAssertEqual(card.frame.midY, 509, accuracy: 0.5, "level with the word")
        XCTAssertTrue(screen.contains(card.frame))
    }

    /// Stands on: `cardReach`. Found with the dry run on a real window: a badge in the title bar
    /// got its card below the window, 700 points away.
    func testACardThatWouldOpenOutOfReachOpensAtTheWordInstead() throws {
        // A mail of many lines; the flagged word is near the bottom of the body.
        var layout = TestLayout()
        layout.window = CGRect(x: 300, y: 150, width: 720, height: 640)
        layout.field = CGRect(x: 300, y: 150, width: 720, height: 536)
        let low = CGRect(x: 340, y: 220, width: 50, height: 18)
        let far = try XCTUnwrap(layout.card(trigger: low))
        XCTAssertEqual(far.place, .leastText, "above the body would be 448 points from the word")
        XCTAssertLessThanOrEqual(OverlayPlacement.distance(far.frame, low), 8)
        XCTAssertFalse(far.frame.intersects(low))

        // The same word near the top of the body: the card goes above the body.
        let high = CGRect(x: 340, y: 640, width: 50, height: 18)
        let near = try XCTUnwrap(layout.card(trigger: high))
        XCTAssertEqual(near.place, .above)
        XCTAssertFalse(near.frame.intersects(try XCTUnwrap(layout.field)))
    }

    /// Stands on: the trigger being kept clear as well (`max(keep.maxY, trigger.maxY)`), so that
    /// a click meant for the badge cannot land on the card's "apply" sentence.
    func testTheCardOpenedFromTheBadgeDoesNotCoverTheBadge() throws {
        let layout = chatBox(lines: 1)
        let badge = try XCTUnwrap(layout.badge())
        let card = try XCTUnwrap(layout.card(trigger: badge.frame))
        XCTAssertEqual(card.place, .above)
        XCTAssertFalse(card.frame.intersects(badge.frame))
        XCTAssertFalse(card.frame.intersects(try XCTUnwrap(layout.field)))
        XCTAssertEqual(card.frame.minY, badge.frame.maxY + 8)
        XCTAssertEqual(card.frame.maxX, badge.frame.maxX, "its right edge on the badge's")

        // A badge below the box gets the card below it, not across the box.
        var higher = TestLayout()
        higher.window = CGRect(x: 200, y: 200, width: 900, height: 600)
        higher.field = CGRect(x: 300, y: 500, width: 600, height: 38)
        let lowBadge = CGRect(x: 848, y: 468, width: 52, height: 26)
        let lowCard = try XCTUnwrap(higher.card(trigger: lowBadge))
        XCTAssertEqual(lowCard.place, .below)
        XCTAssertFalse(lowCard.frame.intersects(lowBadge))
        XCTAssertEqual(lowCard.frame.maxY, lowBadge.minY - 8)
        XCTAssertFalse(lowCard.frame.intersects(try XCTUnwrap(higher.field)))
    }

    /// Stands on: the comparison in `card` for a field too large to go around
    /// (`amountCovered`): the side of the flagged line with less under it.
    func testInADocumentThatFillsTheDisplayTheCardTakesTheSideWithLessText() throws {
        // Twelve lines from the top, the flagged word on the last of them: below it is empty.
        let atTheEnd = document(maximized: true, linesOfText: 12)
        let word = atTheEnd.flagged[0]
        var card = try XCTUnwrap(atTheEnd.card(trigger: word))
        XCTAssertEqual(card.place, .leastText)
        XCTAssertEqual(card.frame.maxY, word.minY - 8, "below the flagged line")
        XCTAssertFalse(card.frame.intersects(word))

        // The same page with text below the flagged line and none above it.
        var above = atTheEnd
        above.text = (0..<12).map { CGRect(x: 20, y: word.minY - 22 - CGFloat($0) * 22, width: 1400, height: 18) }
        card = try XCTUnwrap(above.card(trigger: word))
        XCTAssertEqual(card.frame.minY, word.maxY + 8, "above the flagged line")
        XCTAssertFalse(card.frame.intersects(word))
        XCTAssertTrue(above.screen.contains(card.frame))
    }

    /// Stands on: the window being what the card goes around when the field is not known.
    func testTheCardOfATerminalOpensOutsideItsWindow() throws {
        let layout = terminal()
        let window = try XCTUnwrap(layout.window)
        let badge = try XCTUnwrap(layout.badge(underlines: false))
        let card = try XCTUnwrap(layout.card(trigger: badge.frame))
        XCTAssertEqual(card.place, .above)
        XCTAssertFalse(card.frame.intersects(window))
        XCTAssertTrue(layout.screen.contains(card.frame))
    }

    // MARK: - Underlines

    /// Stands on: `UnderlineGeometry.drawable`. Without it a word that wraps got one line under
    /// the second of its two lines, across the full width of the field.
    func testARectangleOverTwoLinesIsNotUnderlined() {
        let caret = CGRect(x: 300, y: 500, width: 1, height: 18)
        let word = CGRect(x: 320, y: 500, width: 46, height: 18)
        let wrapped = CGRect(x: 120, y: 464, width: 700, height: 38)   // two lines of 18, joined
        let paragraph = CGRect(x: 120, y: 380, width: 700, height: 130) // a whole paragraph
        let kept = UnderlineGeometry.drawable(spans: [word, wrapped, paragraph], sentence: [], caret: caret)
        XCTAssertEqual(kept.spans, [word])

        // Without a caret to measure a line by, 44 points is the limit.
        let loose = UnderlineGeometry.drawable(spans: [word, wrapped, paragraph], sentence: [], caret: nil)
        XCTAssertEqual(loose.spans, [word, wrapped])

        // Large type has high lines: measured by its own caret it is kept.
        let bigCaret = CGRect(x: 300, y: 500, width: 2, height: 56)
        let bigWord = CGRect(x: 320, y: 500, width: 160, height: 58)
        XCTAssertEqual(UnderlineGeometry.drawable(spans: [bigWord], sentence: [], caret: bigCaret).spans, [bigWord])
    }

    /// Stands on: the tint being kept only where an underlined word is.
    func testTheTintStaysOnTheLineOfAnUnderlinedWord() {
        let caret = CGRect(x: 300, y: 500, width: 1, height: 18)
        let word = CGRect(x: 320, y: 500, width: 46, height: 18)
        let itsLine = CGRect(x: 120, y: 499, width: 520, height: 20)
        let anotherLine = CGRect(x: 120, y: 420, width: 520, height: 20)
        let block = CGRect(x: 120, y: 420, width: 520, height: 100)
        let kept = UnderlineGeometry.drawable(spans: [word], sentence: [itsLine, anotherLine, block], caret: caret)
        XCTAssertEqual(kept.sentence, [itsLine])
        // No underline, no tint.
        XCTAssertTrue(UnderlineGeometry.drawable(spans: [], sentence: [itsLine], caret: caret).sentence.isEmpty)
    }
}
