import AppKit
import SwiftUI
import WriteRightCore

/// An app WriteRight is paused in, as a person knows it: by name and icon. Settings store the
/// bundle identifier, which is all there is to show for an app that is not on this Mac.
struct PausedApp: Identifiable, Equatable {
    let bundleId: String
    /// Nil when macOS knows no app with this identifier.
    let name: String?
    let icon: NSImage?

    var id: String { bundleId }
    var isInstalled: Bool { name != nil }

    static func == (lhs: PausedApp, rhs: PausedApp) -> Bool {
        lhs.bundleId == rhs.bundleId && lhs.name == rhs.name
    }

    /// Looks the app up with Launch Services. Nothing is started and nothing is read from the app.
    static func lookUp(_ bundleId: String) -> PausedApp {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) else {
            return PausedApp(bundleId: bundleId, name: nil, icon: nil)
        }
        let name = FileManager.default.displayName(atPath: url.path)
            .replacingOccurrences(of: ".app", with: "")
        return PausedApp(bundleId: bundleId, name: name, icon: NSWorkspace.shared.icon(forFile: url.path))
    }

    /// Installed apps first, by name; then the rest, by identifier.
    static func sorted(_ bundleIds: Set<String>) -> (installed: [PausedApp], others: [PausedApp]) {
        let all = bundleIds.map(lookUp)
        let installed = all.filter(\.isInstalled)
            .sorted { ($0.name ?? "").localizedCaseInsensitiveCompare($1.name ?? "") == .orderedAscending }
        let others = all.filter { !$0.isInstalled }
            .sorted { $0.bundleId < $1.bundleId }
        return (installed, others)
    }
}

/// The rows of Settings › Paused Apps. Every paused app keeps its Resume button; apps that are not
/// on this Mac are folded away, because a first run starts with some thirty of them.
struct PausedAppsRows: View {
    @ObservedObject var settings: AppSettings
    @State private var showsOthers = false

    var body: some View {
        if settings.ignoredApps.isEmpty {
            Text("No apps are paused. You can pause any app from the menu bar.")
                .foregroundStyle(.secondary)
        } else {
            let apps = PausedApp.sorted(settings.ignoredApps)
            ForEach(apps.installed) { app in
                row(for: app)
            }
            if !apps.others.isEmpty {
                // A fold of its own making: the arrow stands in the column of the app icons, so
                // its text starts where the app names start.
                Button {
                    showsOthers.toggle()
                } label: {
                    HStack(spacing: Self.iconGap) {
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .rotationEffect(.degrees(showsOthers ? 90 : 0))
                            .frame(width: Self.iconSide, height: Self.iconSide)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: Design.lineSpacing) {
                            Text(apps.others.count == 1 ? "1 app not on this Mac" : "\(apps.others.count) apps not on this Mac")
                            Text("Paused in case you install them.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(showsOthers ? "Expanded" : "Collapsed")
                .accessibilityHint(showsOthers ? "Hides these apps" : "Lists these apps")
                if showsOthers {
                    ForEach(apps.others) { app in
                        row(for: app)
                    }
                }
            }
        }
    }

    private static let iconSide: CGFloat = 22
    private static let iconGap: CGFloat = 10

    private func row(for app: PausedApp) -> some View {
        HStack(spacing: Self.iconGap) {
            if let icon = app.icon {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: Self.iconSide, height: Self.iconSide)
                    .accessibilityHidden(true)
            } else {
                // No app, no icon: the outline of one keeps the column.
                Image(systemName: "app.dashed")
                    .font(.system(size: 17))
                    .foregroundStyle(.tertiary)
                    .frame(width: Self.iconSide, height: Self.iconSide)
                    .accessibilityHidden(true)
            }
            if let name = app.name {
                Text(name)
            } else {
                Text(verbatim: app.bundleId)
                    .font(.callout.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 12)
            Button("Resume") {
                settings.toggleIgnoredApp(app.bundleId)
            }
            .accessibilityLabel("Resume in \(app.name ?? app.bundleId)")
        }
    }
}
