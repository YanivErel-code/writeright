import AppKit
import SwiftUI
import WriteRightCore

/// The card at the top of the window. It answers one question at a glance: is WriteRight working,
/// and if not, why not and what is the one thing to do about it.
///
/// Three rows at most: the app itself, the language model, and (only when there is something to
/// say) updates.
struct StatusHeader: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var llamaManager: LlamaServerManager
    @ObservedObject var controller: EventTapController
    @ObservedObject var downloader: ModelDownloader
    @ObservedObject var updates: UpdateController
    @ObservedObject var window: MainWindowState

    private var headline: AppStatusHeadline {
        AppStatusHeadline.make(
            accessibilityGranted: controller.isAccessibilityGranted,
            isEnabled: settings.isEnabled,
            hiddenTyping: controller.hiddenTyping,
            model: llamaManager.state,
            fixesTypos: settings.liveTypoAutoCorrect
        )
    }

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 0) {
                appRow
                rowDivider
                ModelStatusRow(
                    llamaManager: llamaManager,
                    controller: controller,
                    downloader: downloader
                )
                if UpdateNotice.kind(for: updates) != nil {
                    rowDivider
                    UpdateNotice(updates: updates)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
        }
        .padding(.horizontal, Design.margin)
        .padding(.top, 12)
        .padding(.bottom, 4)
    }

    private var rowDivider: some View {
        Divider().padding(.vertical, 8)
    }

    private var appRow: some View {
        let headline = self.headline
        return HStack(alignment: .center, spacing: 10) {
            StatusSymbol(tone: headline.tone)
            VStack(alignment: .leading, spacing: Design.lineSpacing) {
                Text(headline.title)
                    .font(.headline)
                Caption(headline.detail)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 12)
            accessory(for: headline.tone)
        }
    }

    /// The way to the first-run screen. It is the filled button of the card unless the update row
    /// shows one: two filled buttons in one card would each claim to be the thing to press.
    @ViewBuilder
    private var setUpButton: some View {
        let button = Button("Set Up…") { window.setupPostponed = false }
            .accessibilityHint("Shows what the permission is for before System Settings opens")
        if UpdateNotice.showsFilledButton(for: updates) {
            button
        } else {
            button.buttonStyle(.borderedProminent)
        }
    }

    @ViewBuilder
    private func accessory(for tone: AppStatusHeadline.Tone) -> some View {
        switch tone {
        case .needsPermission:
            setUpButton
        case .paused:
            Button("Turn On") { settings.isEnabled = true }
        case .active, .typingHidden, .modelMissing, .modelOnItsWay:
            SessionCount(typos: controller.typosFixedCount, sentences: controller.grammarFixesCount)
        }
    }
}

/// How much was fixed since WriteRight was started. Plain secondary text: it is a figure, not a state.
struct SessionCount: View {
    let typos: Int
    let sentences: Int

    var body: some View {
        VStack(alignment: .trailing, spacing: Design.lineSpacing) {
            if typos == 0 && sentences == 0 {
                Text("No fixes yet this session")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                Text(SessionTally.text(typos: typos, sentences: sentences))
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                Text("fixed this session")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(SessionTally.spokenText(typos: typos, sentences: sentences))
    }
}

/// The language model: quiet while it is ready, and with the one button that helps while it is not.
struct ModelStatusRow: View {
    @ObservedObject var llamaManager: LlamaServerManager
    @ObservedObject var controller: EventTapController
    @ObservedObject var downloader: ModelDownloader

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            switch llamaManager.state {
            case .ready(let modelName):
                icon("cpu", color: .secondary)
                VStack(alignment: .leading, spacing: Design.lineSpacing) {
                    Text(modelName)
                        .font(.subheadline)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if llamaManager.device == .mainProcessor {
                        Caption(LlamaServerManager.mainProcessorNote)
                    }
                }
                Spacer(minLength: 12)
                Text(readyText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .fixedSize()
            case .downloading:
                icon("arrow.down.circle", color: .secondary)
                VStack(alignment: .leading, spacing: 4) {
                    Text(downloader.statusLine)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                    ProgressView(value: downloader.progress)
                        .frame(maxWidth: 280)
                        .accessibilityLabel("Model download")
                }
                Spacer(minLength: 12)
                button
            case .starting:
                ProgressView()
                    .controlSize(.small)
                    .frame(width: 26)
                Text("Starting the language model on 127.0.0.1:\(String(llamaManager.port))…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            case .preparing:
                ProgressView()
                    .controlSize(.small)
                    .frame(width: 26)
                Text(LlamaServerState.preparingLine)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            case .stopped:
                icon("stop.circle", color: .secondary)
                Text("The language model is stopped.")
                    .font(.subheadline)
                Spacer(minLength: 12)
                button
            case .noModel:
                icon("arrow.down.circle", color: .secondary)
                VStack(alignment: .leading, spacing: Design.lineSpacing) {
                    Text("\(llamaManager.state.statusText).")
                        .font(.subheadline)
                    Caption(llamaManager.state.explanation(download: llamaManager.download) ?? "")
                }
                Spacer(minLength: 12)
                button
            case .failed(let message):
                icon("exclamationmark.triangle.fill", color: .orange)
                // What the model's process said when it gave up is behind "Details".
                LimitedText(message, details: llamaManager.failureDetails)
                Spacer(minLength: 12)
                button
            }
        }
    }

    private var button: some View { ModelButtonView(llamaManager: llamaManager, downloader: downloader) }

    private var readyText: String {
        if let ms = controller.lastLatencyMs {
            return "Ready · last check \(ms) ms"
        }
        return "Ready"
    }

    private func icon(_ name: String, color: Color) -> some View {
        Image(systemName: name)
            .font(.system(size: 15))
            .foregroundStyle(color)
            .frame(width: 26)
            .accessibilityHidden(true)
    }
}

/// The one button that helps where the language model does not work, in the header and in Settings.
struct ModelButtonView: View {
    @ObservedObject var llamaManager: LlamaServerManager
    let downloader: ModelDownloader

    var body: some View {
        if let button = llamaManager.state.button, button != .download || llamaManager.download != nil {
            Button(button.title) { Task { await llamaManager.press(button, downloader: downloader) } }
        }
    }
}

/// Updates, shown only when there is something to say: the one-time question, a new version, the
/// progress of an update, or its failure.
struct UpdateNotice: View {
    enum Kind: Equatable {
        case question
        case progress
        case failure
    }

    @ObservedObject var updates: UpdateController

    static func kind(for updates: UpdateController) -> Kind? {
        guard updates.isAvailable else { return nil }
        if !updates.preferenceAsked { return .question }
        if updates.phase.newerVersion != nil || updates.phase.isBusy { return .progress }
        if case .failed = updates.phase { return .failure }
        return nil
    }

    /// True while this row shows a filled button ("Update Automatically", "Update to …"). The card
    /// has room for one of those.
    static func showsFilledButton(for updates: UpdateController) -> Bool {
        switch kind(for: updates) {
        case .question: return true
        case .progress: return updates.phase.action != nil
        case .failure, nil: return false
        }
    }

    var body: some View {
        switch Self.kind(for: updates) {
        case .question:
            question
        case .progress:
            HStack(alignment: .center, spacing: 10) {
                icon("arrow.down.circle.fill", color: .accentColor)
                UpdateProgressText(updates: updates)
                Spacer(minLength: 12)
                if updates.phase.action != nil {
                    Button(updates.phase.buttonTitle) { updates.performAction() }
                        .buttonStyle(.borderedProminent)
                }
            }
        case .failure:
            HStack(alignment: .center, spacing: 10) {
                icon("exclamationmark.triangle.fill", color: .orange)
                UpdateProgressText(updates: updates, lineLimit: 3)
                Spacer(minLength: 12)
                Button("Try Again") { updates.performAction() }
            }
        case nil:
            EmptyView()
        }
    }

    private var question: some View {
        HStack(alignment: .top, spacing: 10) {
            icon("arrow.triangle.2.circlepath", color: .accentColor)
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: Design.lineSpacing) {
                    Text("Keep WriteRight up to date?")
                        .font(.subheadline.weight(.semibold))
                    Caption("It can look for a new version on github.com once an hour. Nothing about you or your typing is sent.")
                }
                .accessibilityElement(children: .combine)
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    Button("Not Now") { updates.setPreference(.manual) }
                    Button("Just Tell Me") { updates.setPreference(.notify) }
                    Button("Update Automatically") { updates.setPreference(.automatic) }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
    }

    private func icon(_ name: String, color: Color) -> some View {
        Image(systemName: name)
            .font(.system(size: 15))
            .foregroundStyle(color)
            .frame(width: 26)
            .accessibilityHidden(true)
    }
}

/// What the updater is doing, with a bar while it downloads or unpacks. Used in the header and in
/// Settings.
struct UpdateProgressText: View {
    @ObservedObject var updates: UpdateController
    /// The header is set a size smaller than a row of Settings.
    var font: Font = .subheadline
    /// The header has little room: there a long failure text is cut and offers "Details". Settings
    /// scroll and show all of it.
    var lineLimit: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let lineLimit {
                LimitedText(updates.phase.statusLine(currentVersion: updates.currentVersion), lines: lineLimit, font: font)
            } else {
                Text(updates.phase.statusLine(currentVersion: updates.currentVersion))
                    .font(font)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if updates.phase.isBusy {
                if let progress = updates.phase.progress {
                    ProgressView(value: progress)
                        .frame(maxWidth: 280)
                        .accessibilityLabel("Update progress")
                } else {
                    ProgressView()
                        .progressViewStyle(.linear)
                        .frame(maxWidth: 280)
                        .accessibilityLabel("Update progress")
                }
            }
        }
    }
}
