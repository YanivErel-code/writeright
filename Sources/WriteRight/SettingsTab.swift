import AppKit
import ServiceManagement
import SwiftUI
import WriteRightCore

/// Settings, grouped the way System Settings groups them: a short label for every switch, and the
/// explanation in a second line under it instead of in brackets.
struct SettingsTab: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var llamaManager: LlamaServerManager
    @ObservedObject var downloader: ModelDownloader
    @ObservedObject var updates: UpdateController

    @Binding var launchAtLogin: Bool

    var body: some View {
        Form {
            generalSection
            correctionsSection
            modelSection
            updatesSection
            pausedAppsSection
            aboutSection
            DebugLogSection(log: .shared)
        }
        .formStyle(.grouped)
    }

    // MARK: - General

    private var generalSection: some View {
        Section("General") {
            Toggle(isOn: $settings.isEnabled) {
                Text("Enable WriteRight")
                Text("While off, WriteRight reads nothing and changes nothing.")
            }
            Toggle("Launch at login", isOn: $launchAtLogin)
                .onChange(of: launchAtLogin) { _, enabled in
                    do {
                        if enabled {
                            try SMAppService.mainApp.register()
                        } else {
                            try SMAppService.mainApp.unregister()
                        }
                    } catch {
                        launchAtLogin = (SMAppService.mainApp.status == .enabled)
                    }
                }
        }
    }

    // MARK: - Corrections

    private var correctionsSection: some View {
        Section("Corrections") {
            Toggle(isOn: $settings.liveTypoAutoCorrect) {
                Text("Auto-fix obvious typos as I type")
                Text("When you press Space or a punctuation mark. Press Delete right after a fix to undo it; keep typing and WriteRight learns the word.")
            }
            Toggle(isOn: $settings.fixesGrammarAsYouType) {
                Text("Fix grammar as I type")
                Text("What is certain in a sentence is put right while you go on typing, and before Return sends it. Press Delete right after a fix to change it back.")
            }
            // It is a part of the suggestions: without them no sentence is read.
            .disabled(!settings.floatingGrammarPill)
            Toggle(isOn: $settings.autoCorrectInCodeEditors) {
                Text("Also auto-fix in code editors")
                Text("Off keeps code untouched in VS Code, Xcode, JetBrains and similar editors.")
            }
            // Belongs to the switches above and does nothing without one of them.
            .disabled(!settings.liveTypoAutoCorrect && !settings.fixesGrammarAsYouType)
            Toggle(isOn: $settings.floatingGrammarPill) {
                Text("Suggest grammar corrections")
                Text("After a pause in typing, a sentence with a mistake gets red underlines and a small badge.")
            }
            Toggle(isOn: $settings.smartTerminalCommandGuard) {
                Text("Leave terminal commands alone")
                Text("Shell commands and lines that start with a slash are skipped. Plain sentences are still corrected.")
            }
        }
    }

    // MARK: - Language model

    private var modelSection: some View {
        Section {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: Design.lineSpacing) {
                    Text(llamaManager.state.isReady ? (llamaManager.measuredModel ?? .newest).name : MeasuredModel.newest.name)
                    if let explanation {
                        Caption(explanation)
                    }
                }
                Spacer(minLength: 12)
                Text(llamaManager.state.inAWord)
                    .foregroundStyle(.secondary)
                    .fixedSize()
                if !downloader.isDownloading {
                    ModelButtonView(llamaManager: llamaManager, downloader: downloader)
                }
            }

            if downloader.isDownloading {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(downloader.statusLine)
                            .monospacedDigit()
                            .fixedSize(horizontal: false, vertical: true)
                        ProgressView(value: downloader.progress)
                            .frame(maxWidth: 280)
                            .accessibilityLabel("Model download")
                    }
                    Spacer(minLength: 12)
                    Button("Cancel") { downloader.cancel() }
                }
            } else if let newer = llamaManager.newerModel {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: Design.lineSpacing) {
                        Text("A newer version of it is there")
                        Caption((downloader.errorMessage.map { "The download did not finish. \($0) " } ?? "") + newer.source)
                    }
                    Spacer(minLength: 12)
                    Button(ModelButton.download.title) { Task { await llamaManager.press(.download, downloader: downloader) } }
                }
            }
        } header: {
            Text("Language Model")
        } footer: {
            sectionFooter("It runs on this Mac. Nothing you type is sent anywhere.")
        }
    }

    /// What is the matter with the model, or that it is slow here. Nil when nothing is.
    private var explanation: String? {
        if llamaManager.state.isReady { return llamaManager.device == .mainProcessor ? LlamaServerManager.mainProcessorNote : nil }
        return llamaManager.state.explanation(download: llamaManager.download)
    }

    // MARK: - Updates

    private var updatesSection: some View {
        Section {
            HStack(alignment: .center, spacing: 12) {
                UpdateProgressText(updates: updates, font: .body)
                Spacer(minLength: 12)
                if updates.phase.action != nil {
                    Button(updates.phase.buttonTitle) { updates.performAction() }
                }
            }
            if let before = updates.updatedFromVersion {
                Text("Updated from version \(before) to \(updates.currentVersion).")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if updates.isAvailable {
                Picker("New versions", selection: Binding(
                    get: { updates.preference },
                    set: { updates.setPreference($0) }
                )) {
                    ForEach(UpdatePreference.allCases, id: \.self) { choice in
                        Text(choice.title).tag(choice)
                    }
                }
            }
        } header: {
            Text("Updates")
        } footer: {
            if updates.isAvailable {
                sectionFooter("A check fetches one small file from github.com and sends nothing about you or what you type. A new version is installed only when it is signed with this project's update key. Automatic installs wait until you have not typed for half a minute.")
            }
        }
    }

    // MARK: - Paused apps

    private var pausedAppsSection: some View {
        Section {
            PausedAppsRows(settings: settings)
        } header: {
            Text("Paused Apps")
        } footer: {
            sectionFooter("WriteRight reads nothing in a paused app. Password managers, remote-desktop and virtual-machine apps start out paused. To pause or resume the app in front, use the menu bar icon.")
        }
    }

    // MARK: - About

    private var aboutSection: some View {
        Section {
            LabeledContent("Version") {
                Text(updates.currentVersion)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            LabeledContent("Author") {
                Text(AppSettings.appAttribution)
                    .foregroundStyle(.secondary)
            }
            LabeledContent("License") {
                Text("MIT License")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("About")
        } footer: {
            sectionFooter("The license texts of WriteRight and of the software and model it includes are inside the app, under Contents/Resources/licenses.")
        }
    }

    @ViewBuilder
    private func sectionFooter(_ text: String) -> some View {
        let footer = Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        if #available(macOS 27.0, *) {
            footer
        } else {
            // On macOS 26 the form sets the second line of a footer against the right edge.
            footer.multilineTextAlignment(.leading)
        }
    }
}
