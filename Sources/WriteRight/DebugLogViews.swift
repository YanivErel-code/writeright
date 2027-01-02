import AppKit
import Carbon.HIToolbox
import SwiftUI
import WriteRightCore

/// The last section of Settings: the debug log, for finding out why something was or was not fixed.
struct DebugLogSection: View {
    @ObservedObject var log: DebugLog

    var body: some View {
        Section {
            Toggle(isOn: Binding(get: { log.isOn }, set: { $0 ? log.switchOn() : log.switchOff() })) {
                Text("Debug log")
                Text("Writes what you type in sentences WriteRight checks, and what it did, to a file on this Mac. Nothing is sent anywhere. Turn it on only to find out why something was or was not fixed.")
            }
            if let says = log.says(Self.inWords) {
                Text(says).foregroundStyle(.secondary)
            }
            if let problem = log.problem {
                Label("Nothing is written at the moment: \(problem).", systemImage: "exclamationmark.triangle.fill")
            }
            HStack {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([log.url]) }
                Button("Delete log") { log.deleteFile() }
            }
            .disabled(!log.hasFile)
        } header: {
            Text("Troubleshooting")
        }
    }

    static func inWords(_ date: Date) -> String { date.formatted(date: .long, time: .shortened) }
}

extension NSMenu {
    /// One line while the debug log is on. A click switches it off.
    @MainActor func addDebugLogLine() {
        guard DebugLog.shared.isOn else { return }
        let item = NSMenuItem(title: "Debug Log Is On. Switch It Off", action: #selector(DebugLogSwitch.switchOff), keyEquivalent: "")
        item.target = DebugLogSwitch.shared
        item.toolTip = DebugLog.shared.says(DebugLogSection.inWords)
        addItem(item)
    }
}

@MainActor private final class DebugLogSwitch: NSObject {
    static let shared = DebugLogSwitch()

    @objc func switchOff() { DebugLog.shared.switchOff() }
}

extension EventTapController {
    /// What the debug log asks about the moment something happens, and about this copy of WriteRight.
    func tellDebugLogWhereItIs() {
        debug.place = { [weak self] in
            guard let self else { return DebugApp(name: "", id: "", isLeftAlone: true) }
            let isLeftAlone = !self.settings.isEnabled || self.settings.isAppIgnored(self.frontmostBundleId) || IsSecureEventInputEnabled()
            return DebugApp(name: self.frontmostAppName, id: self.frontmostBundleId, isLeftAlone: isLeftAlone)
        }
        debug.about = { [weak self] in
            guard let self else { return [:] }
            let settings = self.settings, server = self.llamaManager
            return DebugLog.about(
                version: (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "development build",
                model: server.isUsingAppleIntelligence ? "Apple Intelligence" : AppSettings.displayName(forModelPath: server.modelPath),
                modelState: server.state.statusText, permission: self.isAccessibilityGranted, settings: settings
            )
        }
    }
}
