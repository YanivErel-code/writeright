import AppKit
import Carbon
import Combine
import SwiftUI
import WriteRightCore

@main
@MainActor
final class WriteRightAppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private let settings = AppSettings()
    private let downloader = ModelDownloader()
    private lazy var llamaManager = LlamaServerManager(
        port: settings.localServerPort,
        modelPath: settings.modelPath
    )
    private lazy var controller = EventTapController(
        settings: settings,
        llamaManager: llamaManager,
        downloader: downloader
    )

    private let updates = UpdateController()
    private let windowState = MainWindowState()

    private var statusItem: NSStatusItem?
    /// What the picture in the menu bar shows now; nil until the first one is set.
    private var shownStatusIcon: MenuBarIcon.State?
    private var mainWindow: NSWindow?
    /// True on the start that follows an automatic update: stay out of the way.
    private var isQuietRelaunch = false
    private var cancellables: Set<AnyCancellable> = []

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = WriteRightAppDelegate()
        app.delegate = delegate
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMainMenu()
        setupStatusItem()
        observeStatusChanges()

        // A build without a model (Lite) needs one large download. The server manager asks through
        // this before every such download, whichever button led to it.
        // WriteRight reopens by itself after an automatic update. That start must look like nothing
        // happened: no window, no question, no keyboard focus taken from the app in front.
        isQuietRelaunch = UpdateLaunchNotes.consumeQuietRelaunch(in: .standard)

        llamaManager.confirmModelDownload = { [weak self] in
            guard let self, !self.isQuietRelaunch, !self.staysHiddenForTest else { return false }
            return await self.confirmModelDownload()
        }

        controller.start()
        llamaManager.announceStart(engineMode: settings.engineMode)
        Task {
            await llamaManager.ensureReady(
                engineMode: settings.engineMode,
                settings: settings,
                downloader: downloader
            )
            // Only the start itself is quiet. A download asked for later is confirmed as usual.
            isQuietRelaunch = false
        }

        // A window minimized to the Dock is still open: an install would close it and lose what
        // is typed in the Playground.
        updates.ownWindowIsOpen = { [weak self] in
            guard let window = self?.mainWindow else { return false }
            return window.isVisible || window.isMiniaturized
        }
        updates.terminalLineIsOpen = { [weak self] in self?.controller.hasOpenTerminalLine ?? false }
        updates.suggestionIsShowing = { [weak self] in self?.controller.isShowingSuggestion ?? false }
        // Also one that was started in Settings, which the manager knows nothing of
        updates.modelIsDownloading = { [weak self] in self?.downloader.isDownloading ?? false }
        updates.start()

        // Open the window on every manual launch so users immediately see
        // WriteRight (even when Accessibility was already granted or the menu bar is crowded).
        // Stay quietly in the menu bar when macOS auto-starts WriteRight as a Login Item, and after
        // an automatic update.
        if isQuietRelaunch {
            updates.noteQuietStart()
        } else if !isLaunchedAsLoginItem() && !staysHiddenForTest {
            openPlaygroundWindow()
        }
    }

    /// `scripts/test_update_flow.sh` starts and restarts copies of the app while somebody may be
    /// working at the Mac. Such a copy, which has an identifier of its own and is never the real
    /// app, is told to open no window and ask no question by itself.
    private var staysHiddenForTest: Bool {
        Bundle.main.bundleIdentifier != AppSettings.productionBundleIdentifier
            && UserDefaults.standard.bool(forKey: "wr.test.staysHidden")
    }

    /// The question is asked from the run loop. Inside a block of the main queue (which a task on
    /// the main actor is) it would keep all other blocks of that queue waiting until it is answered,
    /// and the key listener hands its work to the main thread through that queue.
    private func confirmModelDownload() async -> Bool {
        await withCheckedContinuation { answered in
            RunLoop.main.perform {
                MainActor.assumeIsolated { answered.resume(returning: self.askWhetherToDownloadModel()) }
            }
        }
    }

    private func askWhetherToDownloadModel() -> Bool {
        let spec = LargerModelPlan.current.liteModel
        let alert = NSAlert()
        alert.messageText = "Download the language model?"
        alert.informativeText = """
        This copy of WriteRight does not include a model. It can download \(spec.displayName) \
        from \(spec.url.host ?? "github.com") now. Apart from its own updates, WriteRight downloads \
        nothing but its language models, and only when you say so; nothing you type ever leaves this Mac.

        \(spec.terms)

        You can also choose Apple Intelligence in Settings instead, or download later from Settings.
        """
        alert.addButton(withTitle: "Download")
        alert.addButton(withTitle: "Not Now")
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func isLaunchedAsLoginItem() -> Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent else { return false }
        return event.eventID == kAEOpenApplication
            && event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    func windowWillClose(_ notification: Notification) {
        if (notification.object as? NSWindow) === mainWindow {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openPlaygroundWindow()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller.stop()
        llamaManager.stop()
        DebugLog.shared.willQuit()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    /// The menu bar shown while WriteRight's own window is in front. It is also what makes the
    /// standard shortcuts (⌘V, ⌘C, ⌘A, ⌘Z, ⌘W, ⌘Q) work there.
    private func setupMainMenu() {
        let mainMenu = MainMenuBuilder.makeMainMenu(
            appName: "WriteRight",
            aboutTarget: self,
            aboutAction: #selector(aboutAction)
        )
        NSApp.mainMenu = mainMenu
        NSApp.windowsMenu = MainMenuBuilder.windowMenu(in: mainMenu)
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        self.statusItem = item
        updateStatusIcon()
    }

    private func observeStatusChanges() {
        Publishers.CombineLatest3(
            settings.$isEnabled,
            controller.$isAccessibilityGranted,
            llamaManager.$state
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self] _, _, _ in
            self?.updateStatusIcon()
        }
        .store(in: &cancellables)
    }

    private func updateStatusIcon() {
        guard let button = statusItem?.button else { return }
        let state: MenuBarIcon.State
        if !settings.isEnabled {
            state = .paused
        } else if !controller.isAccessibilityGranted {
            state = .needsPermission
        } else {
            state = .active
        }
        // The language model reports its state often; the picture only changes with these three.
        guard state != shownStatusIcon else { return }
        shownStatusIcon = state
        // The image carries its own spoken description, which names the state.
        button.image = MenuBarIcon.image(for: state)
    }

    func menuWillOpen(_ menu: NSMenu) {
        menu.removeAllItems()

        let statusText: String
        if !settings.isEnabled {
            statusText = "Paused"
        } else if !controller.isAccessibilityGranted {
            statusText = "Needs Permission"
        } else if let hidden = controller.hiddenTyping {
            statusText = hidden.menuLine
        } else if llamaManager.state.isReady || llamaManager.state == .starting {
            statusText = "Active · \(llamaManager.state.statusText)"
        } else {
            // Not "Active": without the model no sentence is checked.
            statusText = llamaManager.state.statusText
        }

        let header = NSMenuItem(title: "WriteRight: \(statusText)", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        let stats = NSMenuItem(
            title: "This session: \(SessionTally.text(typos: controller.typosFixedCount, sentences: controller.grammarFixesCount))",
            action: nil,
            keyEquivalent: ""
        )
        stats.isEnabled = false
        menu.addItem(stats)
        menu.addDebugLogLine()

        if !controller.isAccessibilityGranted {
            let grantItem = NSMenuItem(
                title: "Set Up WriteRight…",
                action: #selector(grantAccessibility),
                keyEquivalent: ""
            )
            grantItem.target = self
            menu.addItem(grantItem)
        }

        menu.addItem(.separator())

        let enableItem = NSMenuItem(
            title: "Enable WriteRight",
            action: #selector(toggleEnabled),
            keyEquivalent: ""
        )
        enableItem.target = self
        enableItem.state = settings.isEnabled ? .on : .off
        menu.addItem(enableItem)

        let typoItem = NSMenuItem(
            title: "Auto-Fix Typos as I Type",
            action: #selector(toggleLiveTypo),
            keyEquivalent: ""
        )
        typoItem.target = self
        typoItem.state = settings.liveTypoAutoCorrect ? .on : .off
        menu.addItem(typoItem)

        let pillItem = NSMenuItem(
            title: "Suggest Grammar Corrections",
            action: #selector(toggleFloatingPill),
            keyEquivalent: ""
        )
        pillItem.target = self
        pillItem.state = settings.floatingGrammarPill ? .on : .off
        menu.addItem(pillItem)

        if !controller.frontmostBundleId.isEmpty {
            let paused = settings.isAppIgnored(controller.frontmostBundleId)
            let appItem = NSMenuItem(
                title: paused ? "Resume in \(controller.frontmostAppName)" : "Pause in \(controller.frontmostAppName)",
                action: #selector(toggleFrontmostAppPause),
                keyEquivalent: ""
            )
            appItem.target = self
            menu.addItem(appItem)
        }

        menu.addItem(.separator())

        let fixNowItem = NSMenuItem(
            title: "Check Selection or Current Line (⌥⇧Space)",
            action: #selector(fixNowAction),
            keyEquivalent: ""
        )
        fixNowItem.target = self
        menu.addItem(fixNowItem)

        let openItem = NSMenuItem(
            title: "Open WriteRight…",
            action: #selector(openPlaygroundAction),
            keyEquivalent: ","
        )
        openItem.target = self
        menu.addItem(openItem)

        let aboutItem = NSMenuItem(
            title: "About WriteRight",
            action: #selector(aboutAction),
            keyEquivalent: ""
        )
        aboutItem.target = self
        menu.addItem(aboutItem)

        if updates.isAvailable {
            // What the last check found, or how far an update is. Without this line a check started
            // from this menu would end without a visible answer.
            if updates.phase != .idle {
                let updateStatus = NSMenuItem(
                    title: updates.phase.statusLine(currentVersion: updates.currentVersion),
                    action: nil,
                    keyEquivalent: ""
                )
                updateStatus.isEnabled = false
                menu.addItem(updateStatus)
            }
            // The Update button: "Check for Updates" or "Update to 1.2.1".
            if updates.phase.action != nil {
                let updateItem = NSMenuItem(
                    title: updates.phase.buttonTitle,
                    action: #selector(updateAction),
                    keyEquivalent: ""
                )
                updateItem.target = self
                menu.addItem(updateItem)
            }
        }

        menu.addItem(.separator())

        let creditItem = NSMenuItem(title: AppSettings.appAttribution, action: nil, keyEquivalent: "")
        creditItem.isEnabled = false
        menu.addItem(creditItem)

        let quitItem = NSMenuItem(
            title: "Quit WriteRight",
            action: #selector(quitAction),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)
    }

    /// Leads to the first-run screen, which says what the permission is for and how far it
    /// reaches. System Settings is opened from there, not from here.
    @objc private func grantAccessibility() {
        windowState.setupPostponed = false
        openPlaygroundWindow()
    }

    @objc private func toggleEnabled() {
        settings.isEnabled.toggle()
        if !settings.isEnabled {
            controller.floatingPill.hideAll()
        }
    }

    @objc private func toggleLiveTypo() {
        settings.liveTypoAutoCorrect.toggle()
    }

    @objc private func toggleFloatingPill() {
        settings.floatingGrammarPill.toggle()
        if !settings.floatingGrammarPill {
            controller.floatingPill.hideAll()
        }
    }

    @objc private func toggleFrontmostAppPause() {
        guard !controller.frontmostBundleId.isEmpty else { return }
        settings.toggleIgnoredApp(controller.frontmostBundleId)
        // A paused app gets no keys looked at, so nothing would take the signs off it again.
        controller.floatingPill.hideAll()
    }

    @objc private func fixNowAction() {
        controller.triggerOnDemandGrammarFix()
    }

    @objc private func openPlaygroundAction() {
        openPlaygroundWindow()
    }

    @objc private func aboutAction() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: NSAttributedString(
                string: AppSettings.appAttribution,
                attributes: [.font: NSFont.systemFont(ofSize: 12)]
            )
        ])
    }

    @objc private func updateAction() {
        updates.performAction()
    }

    @objc private func quitAction() {
        NSApp.terminate(nil)
    }

    private func openPlaygroundWindow() {
        NSApp.setActivationPolicy(.regular)
        if let existing = mainWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let contentView = MainWindowView(
            settings: settings,
            llamaManager: llamaManager,
            controller: controller,
            updates: updates,
            window: windowState
        )
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 620),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "WriteRight"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        window.contentView = NSHostingView(rootView: contentView)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.mainWindow = window
    }
}
