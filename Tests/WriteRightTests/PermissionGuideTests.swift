import XCTest
@testable import WriteRightCore

final class PermissionGuideTests: XCTestCase {
    private func version(_ major: Int, _ minor: Int, _ patch: Int = 0) -> OperatingSystemVersion {
        OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: patch)
    }

    /// The list in Privacy & Security was renamed twice within macOS 27. Sending somebody to a list
    /// that no longer holds ordinary apps would leave them stuck at the one step that matters.
    func testSettingsListIsNamedAsThatSystemNamesIt() {
        XCTAssertEqual(PermissionGuide.settingsListName(for: version(15, 6)), "Accessibility")
        XCTAssertEqual(PermissionGuide.settingsListName(for: version(26, 4)), "Accessibility")
        XCTAssertEqual(PermissionGuide.settingsListName(for: version(27, 0)), "Device Control and Data Access")
        XCTAssertEqual(PermissionGuide.settingsListName(for: version(27, 2, 1)), "Device Control and Data Access")
        XCTAssertEqual(PermissionGuide.settingsListName(for: version(27, 3)), "System & App Protection Override")
        XCTAssertEqual(PermissionGuide.settingsListName(for: version(27, 3, 1)), "System & App Protection Override")
        XCTAssertEqual(PermissionGuide.settingsListName(for: version(28, 0)), "System & App Protection Override")
    }

    func testEverySystemIsToldWhereThePermissionIsGiven() {
        for system in [version(15, 0), version(26, 4), version(27, 1), version(27, 3, 1), version(28, 0)] {
            let text = PermissionGuide.systemPrompt(for: system)
            XCTAssertTrue(text.contains("Privacy & Security › \(PermissionGuide.settingsListName(for: system))"), text)
            XCTAssertTrue(text.hasSuffix("What WriteRight does with it is below."), text)
            // Says where to go; never tells the person what to answer.
            for pushy in ["must", "have to", "safe to", "just click", "ignore", "don't worry", "only says"] {
                XCTAssertFalse(text.localizedCaseInsensitiveContains(pushy), "\(pushy): \(text)")
            }
        }
    }

    /// Up to macOS 27.2 the app is listed with a switch. That is long established, so the text says it.
    func testOlderSystemsAreToldAboutTheSwitch() {
        XCTAssertTrue(PermissionGuide.systemShowsASwitch(for: version(15, 0)))
        XCTAssertTrue(PermissionGuide.systemShowsASwitch(for: version(26, 4)))
        XCTAssertTrue(PermissionGuide.systemShowsASwitch(for: version(27, 2, 1)))
        XCTAssertFalse(PermissionGuide.systemShowsASwitch(for: version(27, 3)))
        XCTAssertFalse(PermissionGuide.systemShowsASwitch(for: version(28, 0)))

        XCTAssertEqual(
            PermissionGuide.systemPrompt(for: version(26, 4)),
            "In System Settings, under Privacy & Security › Accessibility, macOS asks you to switch WriteRight on. "
                + "The permission allows an app to read what you type and what other apps show, and to control them. "
                + "What WriteRight does with it is below."
        )
        XCTAssertTrue(PermissionGuide.systemPrompt(for: version(27, 1)).contains("macOS asks you to switch WriteRight on"))
    }

    /// From macOS 27.3 on the permission is given in several steps, with a choice between a narrow
    /// and a full grant. Which of them WriteRight needs has not been tried on a real screen. Until
    /// it has, the screen names the list and nothing else: no steps, no button names, and no
    /// statement about what Apple's window asks.
    func testNewerSystemsGetTheNameOfTheListAndNoSteps() {
        XCTAssertEqual(
            PermissionGuide.systemPrompt(for: version(27, 3, 1)),
            "The permission is given in System Settings, under Privacy & Security › System & App Protection Override. "
                + "It allows an app to read what you type and what other apps show, to control your Mac and its apps, "
                + "and to reach your data. What WriteRight does with it is below."
        )
        for system in [version(27, 3), version(27, 4), version(28, 0)] {
            let text = PermissionGuide.systemPrompt(for: system)
            for claim in [
                "asks you", "confirm", "a list of", "switch WriteRight on", "click", "choose", "press", "+",
                "Choose Apps", "Override System Protections", "Bypass", "Recently Requested", "password"
            ] {
                XCTAssertFalse(text.localizedCaseInsensitiveContains(claim), "\(claim): \(text)")
            }
        }
    }

    /// The reach of the permission is not played down on any system: reading what is typed, reading
    /// what other apps show (WriteRight itself reads the text field) and controlling them.
    func testTheReachOfThePermissionIsStatedInFull() {
        for system in [version(15, 0), version(27, 1), version(27, 3, 1)] {
            let text = PermissionGuide.systemPrompt(for: system)
            XCTAssertTrue(text.contains("read what you type"), text)
            XCTAssertTrue(text.contains("what other apps show"), text)
            XCTAssertTrue(text.contains("control"), text)
            XCTAssertFalse(text.contains("such as"), text)
        }
        let newer = PermissionGuide.systemPrompt(for: version(27, 3))
        XCTAssertTrue(newer.contains("control your Mac and its apps"), newer)
        XCTAssertTrue(newer.contains("reach your data"), newer)
    }

    // MARK: - The README

    /// README.md at the package root, with emphasis marks and line breaks taken out.
    private func readme() throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: root.appendingPathComponent("README.md"), encoding: .utf8)
        return text
            .replacingOccurrences(of: "*", with: "")
            .replacingOccurrences(of: "`", with: "")
            .components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
    }

    private func privacySection() throws -> String {
        let text = try readme()
        let start = try XCTUnwrap(text.range(of: "## Privacy & safety"), "the README has no Privacy & safety section")
        let end = try XCTUnwrap(text.range(of: "## Build, Test", range: start.upperBound..<text.endIndex))
        return String(text[start.upperBound..<end.lowerBound])
    }

    /// The screen may only repeat what the README's "Privacy & safety" section says. Each line of
    /// the screen is held against the sentence of the README it rests on: take that sentence out of
    /// the README, or change what the screen says, and this fails.
    func testEveryPromiseIsOneTheReadmeMakes() throws {
        let privacy = try privacySection()
        func readmeSays(_ sentence: String, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(privacy.contains(sentence), "The README no longer says: \(sentence)", file: file, line: line)
        }

        XCTAssertEqual(PermissionGuide.does.count, 3)
        // 1. Reads the keys and the text field.
        XCTAssertTrue(PermissionGuide.does[0].contains("keys you type"))
        XCTAssertTrue(PermissionGuide.does[0].contains("text field"))
        readmeSays("the keys you type (to know the current word) and the text of the focused text field (to find the current sentence)")
        // 2. Types the correction; a sentence only when accepted or asked for.
        XCTAssertTrue(PermissionGuide.does[1].contains("only when you accept"))
        readmeSays("An accepted grammar suggestion replaces only that sentence.")
        // 3. The clipboard, with the case in which it is not put back.
        XCTAssertTrue(PermissionGuide.does[2].contains("clipboard"))
        XCTAssertTrue(PermissionGuide.does[2].contains("copies your selection"))
        XCTAssertTrue(PermissionGuide.does[2].contains("pastes the sentence"))
        XCTAssertTrue(PermissionGuide.does[2].contains("left on the clipboard"))
        XCTAssertTrue(PermissionGuide.does[2].contains("README"))
        readmeSays("WriteRight pastes the sentence instead: your clipboard is restored right after")
        readmeSays("the corrected sentence is left on your clipboard for you to paste")
        readmeSays("it presses ⌘C in the front app to copy it and then puts your previous clipboard back")

        XCTAssertEqual(PermissionGuide.never.count, 3)
        // 1. Nothing stored or sent.
        XCTAssertTrue(PermissionGuide.never[0].contains("kept in memory only"))
        readmeSays("Both are kept in memory only.")
        readmeSays("Nothing you type is sent over the network.")
        // What is stored: a word WriteRight learned, and the debug log while somebody wants it. The screen and the README name it.
        XCTAssertTrue(PermissionGuide.never[0].contains("Two exceptions: a word whose correction you rejected is saved for your dictionary, and the debug log"))
        readmeSays("Nothing you type is written to disk either, with two exceptions: a word whose correction you rejected is saved")
        // Also a word that was rejected once and is not learned yet: the README and SECURITY.md say so.
        readmeSays("is kept in the settings with a count and the day and time of the first rejection, for a week at most")
        // 2. Password fields and Secure Input, with the limit the README and SECURITY.md name.
        XCTAssertTrue(PermissionGuide.never[1].contains("password fields"))
        XCTAssertTrue(PermissionGuide.never[1].contains("Secure Input"))
        XCTAssertTrue(PermissionGuide.never[1].contains("One known limit"))
        XCTAssertTrue(PermissionGuide.never[1].contains("terminals"))
        XCTAssertTrue(PermissionGuide.never[1].contains("README"))
        readmeSays("Password fields, and anywhere macOS Secure Input is on.")
        readmeSays("a hidden prompt from any other program is treated as ordinary typing")
        readmeSays("pause WriteRight for that app")
        // 3. Two connections, each after a yes.
        XCTAssertTrue(PermissionGuide.never[2].contains("update check"))
        XCTAssertTrue(PermissionGuide.never[2].contains("language-model download"))
        XCTAssertTrue(PermissionGuide.never[2].contains("only after you agreed"))
        readmeSays("WriteRight connects to the internet for two things, each only after you said yes")
        readmeSays("Nothing you type ever leaves your Mac.")
    }

    func testTheSourceIsALinkToTheProjectPage() {
        XCTAssertEqual(PermissionGuide.sourcePageURL.scheme, "https")
        XCTAssertEqual(PermissionGuide.sourcePageURL.host, "github.com")
        XCTAssertTrue(PermissionGuide.sourcePageURL.absoluteString.hasSuffix(PermissionGuide.sourcePageName))
    }

    func testDecliningIsAnOrdinaryChoice() {
        XCTAssertEqual(PermissionGuide.declineButton, "Not Now")
        XCTAssertFalse(PermissionGuide.declineNote.isEmpty)
    }
}
