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

    func testWhatMacOSShowsIsDescribedForThatSystem() {
        XCTAssertFalse(PermissionGuide.systemAsksWithCapabilityList(for: version(26, 4)))
        XCTAssertFalse(PermissionGuide.systemAsksWithCapabilityList(for: version(27, 2)))
        XCTAssertTrue(PermissionGuide.systemAsksWithCapabilityList(for: version(27, 3)))
        XCTAssertTrue(PermissionGuide.systemAsksWithCapabilityList(for: version(28, 0)))

        for system in [version(15, 0), version(27, 1), version(27, 3, 1)] {
            let text = PermissionGuide.systemPrompt(for: system)
            XCTAssertTrue(text.contains(PermissionGuide.settingsListName(for: system)), text)
            // Says what is coming; never tells the person what to answer.
            for pushy in ["must", "have to", "safe to", "just click", "ignore"] {
                XCTAssertFalse(text.localizedCaseInsensitiveContains(pushy), "\(pushy): \(text)")
            }
        }
    }

    /// The screen may only repeat what the README's "Privacy & safety" section says. These are the
    /// promises it leans on; a change to one of them has to be made in both places.
    func testEveryPromiseIsOneTheReadmeMakes() {
        let never = PermissionGuide.never.joined(separator: " ")
        XCTAssertTrue(never.contains("kept in memory only"))
        XCTAssertTrue(never.contains("password fields"))
        XCTAssertTrue(never.contains("Secure Input"))
        XCTAssertTrue(never.contains("update check"))
        XCTAssertTrue(never.contains("only after you agreed"))
        XCTAssertEqual(PermissionGuide.never.count, 3)
        XCTAssertEqual(PermissionGuide.does.count, 2)
        // Declining is an ordinary choice with an ordinary name.
        XCTAssertEqual(PermissionGuide.declineButton, "Not Now")
        XCTAssertFalse(PermissionGuide.declineNote.isEmpty)
    }
}
