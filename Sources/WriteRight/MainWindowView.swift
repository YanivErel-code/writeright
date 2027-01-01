import AppKit
import ServiceManagement
import SwiftUI
import WriteRightCore

enum MainTab: String, CaseIterable, Identifiable {
    case playground = "Playground"
    case settings = "Settings"
    case dictionary = "Dictionary"
    case history = "History"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .playground: return "text.cursor"
        case .settings: return "gearshape"
        case .dictionary: return "character.book.closed"
        case .history: return "clock"
        }
    }
}

/// What the window is showing, kept outside the view so the menu-bar menu can lead back to the
/// first-run screen.
@MainActor
final class MainWindowState: ObservableObject {
    @Published var selectedTab: MainTab = .playground
    /// Set by "Not Now" on the first-run screen: the window then shows the app itself, and its
    /// header keeps saying that the permission is missing.
    @Published var setupPostponed = false
}

/// The window of the app: the first-run screen until WriteRight is allowed to work, and after that
/// a status header above the four panes.
struct MainWindowView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var llamaManager: LlamaServerManager
    @ObservedObject var controller: EventTapController
    @ObservedObject var downloader: ModelDownloader
    @ObservedObject var updates: UpdateController
    @ObservedObject var window: MainWindowState

    /// Lives here and not in the Playground pane, so what was typed there survives a look at
    /// another pane.
    @StateObject private var playground = PlaygroundSession()

    @State private var launchAtLogin: Bool = (SMAppService.mainApp.status == .enabled)
    @State private var availableModels: [String] = AppSettings.availableModels()
    @State private var appleIntelligenceReady: Bool = false
    @State private var appleIntelligenceStatus: String = "Checking…"

    init(
        settings: AppSettings,
        llamaManager: LlamaServerManager,
        controller: EventTapController,
        updates: UpdateController,
        window: MainWindowState
    ) {
        self.settings = settings
        self.llamaManager = llamaManager
        self.controller = controller
        self.downloader = controller.downloader
        self.updates = updates
        self.window = window
    }

    private var showsSetup: Bool {
        !controller.isAccessibilityGranted && !window.setupPostponed
    }

    var body: some View {
        Group {
            if showsSetup {
                SetupView(
                    onAllow: { AccessibilityContext.openAccessibilitySettings() },
                    onDecline: { window.setupPostponed = true }
                )
            } else {
                panes
            }
        }
        .frame(minWidth: 700, minHeight: 540)
        .onAppear {
            controller.refreshAccessibilityAndTap()
            availableModels = AppSettings.availableModels()
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
            if settings.engineMode == .appleIntelligence {
                Task {
                    let ready = await AppleFoundationGrammarEngine.probeAvailability(forceRefresh: true)
                    appleIntelligenceReady = ready
                    appleIntelligenceStatus = AppleFoundationGrammarEngine.availabilityDescription
                }
            }
        }
        // A start can find another file than the one that was chosen: it has to be in the list
        .onChange(of: settings.modelPath) { _, _ in availableModels = AppSettings.availableModels() }
        .onChange(of: llamaManager.state) { _, _ in
            // Or it downloads the first one. The settings named that file before it was there, so their path stays the same
            availableModels = AppSettings.availableModels()
            if settings.engineMode == .appleIntelligence {
                appleIntelligenceReady = AppleFoundationGrammarEngine.isAvailable
                appleIntelligenceStatus = AppleFoundationGrammarEngine.availabilityDescription
            }
        }
    }

    private var panes: some View {
        VStack(spacing: 0) {
            StatusHeader(
                settings: settings,
                llamaManager: llamaManager,
                controller: controller,
                downloader: downloader,
                updates: updates,
                window: window
            )
            tabs
            footer
        }
    }

    @ViewBuilder
    private var tabs: some View {
        let tabView = TabView(selection: $window.selectedTab) {
            PlaygroundTab(
                settings: settings,
                llamaManager: llamaManager,
                controller: controller,
                session: playground
            )
            .tabItem { Label(MainTab.playground.rawValue, systemImage: MainTab.playground.icon) }
            .tag(MainTab.playground)

            SettingsTab(
                settings: settings,
                llamaManager: llamaManager,
                downloader: downloader,
                updates: updates,
                launchAtLogin: $launchAtLogin,
                availableModels: $availableModels,
                appleIntelligenceReady: $appleIntelligenceReady,
                appleIntelligenceStatus: $appleIntelligenceStatus
            )
            .tabItem { Label(MainTab.settings.rawValue, systemImage: MainTab.settings.icon) }
            .tag(MainTab.settings)

            DictionaryTab(settings: settings)
                .tabItem { Label(MainTab.dictionary.rawValue, systemImage: MainTab.dictionary.icon) }
                .tag(MainTab.dictionary)

            HistoryTab(controller: controller)
                .tabItem { Label(MainTab.history.rawValue, systemImage: MainTab.history.icon) }
                .tag(MainTab.history)
        }
        if #available(macOS 26.0, *) {
            // The system moves the tabs into the title bar; the panes keep their own margins.
            tabView
        } else {
            // Older systems draw the tabs and a frame around the panes inside the window.
            tabView.padding(16)
        }
    }

    /// The credit and the one promise that matters most, on every pane, out of the way.
    private var footer: some View {
        VStack(spacing: 0) {
            // A scrolled pane ends on a line, not in the middle of a row.
            Divider()
            Text("\(AppSettings.appAttribution)  ·  Runs entirely on this Mac")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Design.margin)
                .padding(.vertical, 8)
        }
    }
}
