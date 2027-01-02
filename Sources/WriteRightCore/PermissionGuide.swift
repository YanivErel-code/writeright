import Foundation

/// What WriteRight says before it sends somebody to System Settings for the one permission it needs.
///
/// macOS words this permission strongly, and it is a broad one. So the app says first, in plain
/// words, what the permission allows, what WriteRight does with it and what it never does. Every
/// statement about WriteRight is one the README's "Privacy & safety" section makes
/// (`PermissionGuideTests` reads the README to hold the two together).
///
/// About Apple's own windows the screen says as little as it can be sure of: the name of the list,
/// and, on the systems where that is long established, that the app is switched on there.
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

    /// True up to macOS 27.2, where the app appears in that list by itself, with a switch next to
    /// its name.
    ///
    /// From macOS 27.3 on the permission is given in another way, in several steps and with more
    /// than one choice. Which of them WriteRight needs has not been tried on a real screen yet, so
    /// for those systems the text names the list and gives no steps: a wrong step at this point
    /// would leave somebody stuck, or talk them into more access than is needed.
    public static func systemShowsASwitch(for version: OperatingSystemVersion) -> Bool {
        version.majorVersion < 27 || (version.majorVersion == 27 && version.minorVersion < 3)
    }

    public static let permissionTitle = "What the permission allows"

    /// Where the permission is given and how far it reaches. The reach is stated in full: an app
    /// with this permission could do all of it, whatever the app in front of you does.
    public static func systemPrompt(for version: OperatingSystemVersion) -> String {
        let list = settingsListName(for: version)
        if systemShowsASwitch(for: version) {
            return "In System Settings, under Privacy & Security › \(list), macOS asks you to switch WriteRight on. "
                + "The permission allows an app to read what you type and what other apps show, and to control them. "
                + "What WriteRight does with it is below."
        }
        return "The permission is given in System Settings, under Privacy & Security › \(list). "
            + "It allows an app to read what you type and what other apps show, to control your Mac and its apps, "
            + "and to reach your data. What WriteRight does with it is below."
    }

    public static let doesTitle = "What WriteRight does"
    public static let does: [String] = [
        "Reads the keys you type and the text field you are typing in, to find the current word and sentence.",
        "Types the correction into that field: a typo, and grammar it is certain of, as you type; anything else only when you accept "
            + "it or ask for it.",
        "Where an app does not allow that, it goes through the clipboard: it copies your selection or pastes the "
            + "sentence, then puts your clipboard back. If no way works, the corrected sentence is left on the "
            + "clipboard. The README has the details."
    ]

    public static let neverTitle = "What it never does"
    public static let never: [String] = [
        "Store or send what you type. Everything runs on this Mac, and your text is kept in memory only. "
            + "Two exceptions: a word whose correction you rejected is saved for your dictionary, and the debug log, "
            + "which is off unless you switch it on.",
        "Read password fields, or anything typed while macOS Secure Input is on. One known limit: a hidden "
            + "prompt in some terminals. The README says which, and how to pause WriteRight there.",
        "Use the internet without your say. Its only connections are the update check and a language-model "
            + "download, each only after you agreed."
    ]

    public static let openSourceNote = "WriteRight is open source, so anybody can check this:"
    /// The project page, as a person reads it and as a link opens it.
    public static let sourcePageName = AppSettings.sourcePage
    public static let sourcePageURL = URL(string: "https://\(AppSettings.sourcePage)")!

    /// Shown next to the way out. Declining must stay an ordinary choice.
    public static let declineNote =
        "Without the permission WriteRight cannot check your typing in other apps. You can allow it later."

    public static let allowButton = "Open System Settings…"
    public static let declineButton = "Not Now"
}
