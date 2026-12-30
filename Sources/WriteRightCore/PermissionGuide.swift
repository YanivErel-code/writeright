import Foundation

/// What WriteRight says before it sends somebody to System Settings for the one permission it needs.
///
/// macOS asks in strong words, and since macOS 27.3 with a list of everything an app with this
/// access could do. That list describes the permission, not the app. So the app says first, in plain
/// words, what it does with the access and what it never does. Every statement here is one the
/// README's "Privacy & safety" section makes; nothing is promised about Apple's own window.
public enum PermissionGuide {
    public static let title = "One Permission to Get Started"

    public static let introduction =
        "WriteRight reads the text field you are typing in and types corrections into it. "
        + "macOS lets an app do that only with your permission."

    /// The name of the list under System Settings › Privacy & Security in which WriteRight has to be
    /// allowed. Apple renamed it twice within macOS 27.
    public static func settingsListName(for version: OperatingSystemVersion) -> String {
        if version.majorVersion < 27 {
            return "Accessibility"
        }
        if version.majorVersion == 27 && version.minorVersion < 3 {
            return "Device Control and Data Access"
        }
        return "System & App Protection Override"
    }

    /// True from the version on in which macOS makes the person confirm a list of capabilities.
    public static func systemAsksWithCapabilityList(for version: OperatingSystemVersion) -> Bool {
        version.majorVersion > 27 || (version.majorVersion == 27 && version.minorVersion >= 3)
    }

    /// What macOS is about to show, without promising anything about its wording.
    public static func systemPrompt(for version: OperatingSystemVersion) -> String {
        let list = settingsListName(for: version)
        if systemAsksWithCapabilityList(for: version) {
            return "In System Settings, under Privacy & Security › \(list), macOS asks you to confirm a list of "
                + "everything an app with this access is able to do, such as seeing all that you type and "
                + "controlling your Mac. The list says what the permission makes possible. What WriteRight does with it is below."
        }
        return "In System Settings, under Privacy & Security › \(list), macOS asks you to switch WriteRight on. "
            + "The permission allows an app to see what you type and to control other apps. "
            + "What WriteRight does with it is below."
    }

    public static let doesTitle = "What WriteRight does"
    public static let does: [String] = [
        "Reads the keys you type and the text field you are typing in, to find the current word and sentence.",
        "Types the correction into that field: a typo as you type, a whole sentence only when you accept its "
            + "correction or ask for one."
    ]

    public static let neverTitle = "What it never does"
    public static let never: [String] = [
        "Store or send what you type. Everything runs on this Mac, and your text is kept in memory only.",
        "Read password fields, or anything typed while macOS Secure Input is on.",
        "Use the internet without your say. Its only connections are the update check and a language-model "
            + "download, each only after you agreed."
    ]

    public static let openSource = "WriteRight is open source, so anybody can check this: \(AppSettings.sourcePage)"

    /// Shown next to the way out. Declining must stay an ordinary choice.
    public static let declineNote =
        "Without the permission WriteRight cannot check your typing in other apps. You can allow it later."

    public static let allowButton = "Open System Settings…"
    public static let declineButton = "Not Now"
}
