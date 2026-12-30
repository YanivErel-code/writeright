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
    @Binding var availableModels: [String]
    @Binding var appleIntelligenceReady: Bool
    @Binding var appleIntelligenceStatus: String

    var body: some View {
        Form {
            generalSection
            correctionsSection
            modelSection
            updatesSection
            pausedAppsSection
            aboutSection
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
                Text("When you press Space or a punctuation mark. Press Delete right after a fix to undo it.")
            }
            Toggle(isOn: $settings.autoCorrectInCodeEditors) {
                Text("Also auto-fix in code editors")
                Text("Off keeps code untouched in VS Code, Xcode, JetBrains and similar editors.")
            }
            .disabled(!settings.liveTypoAutoCorrect)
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
            Picker("Proofread with", selection: $settings.engineMode) {
                ForEach(GrammarEngineMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .onChange(of: settings.engineMode) { _, newMode in
                Task {
                    if newMode == .appleIntelligence {
                        let ready = await AppleFoundationGrammarEngine.probeAvailability(forceRefresh: true)
                        appleIntelligenceReady = ready
                        appleIntelligenceStatus = AppleFoundationGrammarEngine.availabilityDescription
                    }
                    await llamaManager.ensureReady(engineMode: newMode, settings: settings, downloader: downloader)
                }
            }

            if settings.engineMode == .appleIntelligence {
                LabeledContent("Apple Intelligence") {
                    HStack(spacing: 8) {
                        Text(appleIntelligenceStatus)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.trailing)
                            .fixedSize(horizontal: false, vertical: true)
                        if !appleIntelligenceReady {
                            Button("Check Again") {
                                Task {
                                    let ready = await AppleFoundationGrammarEngine.probeAvailability(forceRefresh: true)
                                    appleIntelligenceReady = ready
                                    appleIntelligenceStatus = AppleFoundationGrammarEngine.availabilityDescription
                                    if ready && settings.engineMode == .appleIntelligence {
                                        await llamaManager.ensureReady(
                                            engineMode: settings.engineMode,
                                            settings: settings,
                                            downloader: downloader
                                        )
                                    }
                                }
                            }
                            .controlSize(.small)
                        }
                    }
                }
            }

            if settings.engineMode == .localGGUF {
                if !availableModels.isEmpty {
                    Picker("Model", selection: $settings.modelPath) {
                        ForEach(availableModels, id: \.self) { path in
                            Text(AppSettings.displayName(forModelPath: path)).tag(path)
                        }
                    }
                    .onChange(of: settings.modelPath) { _, newPath in
                        Task {
                            await llamaManager.restart(
                                modelPath: newPath,
                                port: settings.localServerPort,
                                engineMode: settings.engineMode,
                                settings: settings,
                                downloader: downloader
                            )
                        }
                    }
                }

                let hasGemma1B = availableModels.contains { $0.localizedCaseInsensitiveContains("gemma-3-1b") }
                if !downloader.isDownloading && !hasGemma1B {
                    LabeledContent {
                        Button("Download Gemma 3 1B") { downloadLargerModel() }
                    } label: {
                        Text("Larger model")
                        Text("Higher accuracy. 769 MB from huggingface.co, checked before it is installed. Gemma is provided under the Gemma Terms of Use (gemma.ai/resources/terms).")
                    }
                }
            }

            // Shown for either engine: a download keeps running after a switch to Apple
            // Intelligence, and must stay visible and cancellable.
            if downloader.isDownloading {
                HStack(spacing: 10) {
                    ProgressView(value: downloader.progress)
                        .accessibilityLabel("Model download")
                    Text(downloader.isWaitingForNetwork
                         ? "Waiting for a network connection…"
                         : "\(Int(downloader.downloadedMB)) of \(Int(downloader.totalMB)) MB")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .fixedSize()
                    Button("Cancel") { downloader.cancel() }
                }
            }

            LabeledContent("Where it runs") {
                Text(verbatim: llamaManager.isUsingAppleIntelligence
                     ? "Inside WriteRight (Apple FoundationModels)"
                     : "127.0.0.1:\(llamaManager.port) (this app only)")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .textSelection(.enabled)
            }
        } header: {
            Text("Language Model")
        } footer: {
            sectionFooter("Either model runs on this Mac. Nothing you type is sent anywhere.")
        }
    }

    private func downloadLargerModel() {
        Task {
            if let path = await downloader.download(ModelDownloader.defaultLiteModel) {
                availableModels = AppSettings.availableModels()
                // Still the local engine? Then use the new model now. After a switch
                // to Apple Intelligence it is only kept for later.
                guard settings.engineMode == .localGGUF else { return }
                settings.modelPath = path
                await llamaManager.restart(
                    modelPath: path,
                    port: settings.localServerPort,
                    engineMode: settings.engineMode,
                    settings: settings,
                    downloader: downloader
                )
            }
        }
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

    private func sectionFooter(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
