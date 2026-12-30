import AppKit

/// The app's own menu bar.
///
/// WriteRight is a menu-bar app started by hand, with no storyboard, so it gets no main menu for
/// free. Without one, the standard shortcuts do nothing in its own window: AppKit delivers ⌘V, ⌘C,
/// ⌘A, ⌘Z, ⌘W and ⌘Q only as key equivalents of main-menu items.
public enum MainMenuBuilder {
    public static func makeMainMenu(appName: String, aboutTarget: AnyObject?, aboutAction: Selector?) -> NSMenu {
        let main = NSMenu(title: "Main Menu")

        // Application menu
        let appMenu = NSMenu(title: appName)
        let about = NSMenuItem(title: "About \(appName)", action: aboutAction, keyEquivalent: "")
        about.target = aboutTarget
        appMenu.addItem(about)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide \(appName)", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = NSMenuItem(
            title: "Hide Others",
            action: #selector(NSApplication.hideOtherApplications(_:)),
            keyEquivalent: "h"
        )
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(hideOthers)
        appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit \(appName)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        attach(appMenu, to: main)

        // Edit menu: what makes copy and paste work in the Playground and the Dictionary field
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(redo)
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        attach(edit, to: main)

        // Window menu
        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        attach(window, to: main)

        return main
    }

    /// The Window submenu of a menu built by `makeMainMenu`, for `NSApp.windowsMenu`.
    public static func windowMenu(in mainMenu: NSMenu) -> NSMenu? {
        mainMenu.items.compactMap(\.submenu).first(where: { $0.title == "Window" })
    }

    private static func attach(_ submenu: NSMenu, to main: NSMenu) {
        let item = NSMenuItem(title: submenu.title, action: nil, keyEquivalent: "")
        item.submenu = submenu
        main.addItem(item)
    }
}

/// Keyboard shortcuts WriteRight handles inside its own window, where the global event tap stays out.
public enum OwnWindowShortcut {
    /// ⌥Tab, the "apply the suggestion" key shown on the suggestion card.
    public static func isApplySuggestion(keyCode: UInt16, modifierFlags: NSEvent.ModifierFlags) -> Bool {
        let relevant = modifierFlags.intersection([.command, .control, .option, .shift])
        return keyCode == 48 && relevant == .option
    }
}
