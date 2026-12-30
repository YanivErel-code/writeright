import AppKit
import SwiftUI
import WriteRightCore

/// What the Playground holds: the text, the suggestion for it and one line of feedback. Owned by the
/// window, so it is still there after a look at another pane.
@MainActor
final class PlaygroundSession: ObservableObject {
    @Published var text: String = ""
    @Published var suggestion: GrammarSuggestion?
    @Published var status: String = ""
    @Published var isChecking = false
    var debounceTask: Task<Void, Never>?

    static let grammarSample = "hi, jgio do I change my setting?"
    static let typoSample = "i want an app omn my mac that will check my grammer and coreect my mistakes can oyu build it for me and install it on my mac to tetst it out?"
}

/// A place to try WriteRight without leaving its window: typos are fixed as in any app, and a
/// sentence with a mistake gets the same underlines, badge and suggestion card.
struct PlaygroundTab: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var llamaManager: LlamaServerManager
    @ObservedObject var controller: EventTapController
    @ObservedObject var session: PlaygroundSession

    private var hasText: Bool {
        !session.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Design.blockSpacing) {
            introduction
            editor
            feedback
            ShortcutsCard()
        }
        .padding(.horizontal, Design.margin)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    private var introduction: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Caption("Type a sentence with a mistake or two, or start from a sample.")
            Spacer(minLength: 12)
            Button("Grammar Sample") { load(PlaygroundSession.grammarSample) }
            Button("Typo Sample") { load(PlaygroundSession.typoSample) }
        }
    }

    private var editor: some View {
        ZStack(alignment: .bottomTrailing) {
            PlaygroundEditorView(
                text: $session.text,
                issueSpans: session.suggestion?.issueSpans ?? [],
                flaggedSentenceRange: session.suggestion?.sentenceRangeInField,
                onUserTextChange: { oldValue, newValue in
                    handleTextChanged(oldValue: oldValue, newValue: newValue)
                },
                onHoverIssueRect: { screenRect in
                    popCard(near: screenRect)
                },
                onApplyShortcut: {
                    guard let suggestion = session.suggestion else { return false }
                    apply(suggestion)
                    return true
                }
            )
            .overlay(alignment: .topLeading) {
                if session.text.isEmpty {
                    // Sits where the first line of text will be.
                    Text("Type here")
                        .font(.system(size: 16))
                        .foregroundStyle(.tertiary)
                        .padding(.leading, 15)
                        .padding(.top, 12)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            // Low enough that the pane still fits the smallest window when the status card is at its tallest.
            .frame(minHeight: 84)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
            )

            if session.suggestion != nil {
                badgeButton
                    .padding(2)
            }
        }
    }

    private var feedback: some View {
        HStack(alignment: .center, spacing: 8) {
            if session.isChecking {
                ProgressView()
                    .controlSize(.small)
            }
            Text(session.status)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 12)
            Button("Clear") {
                session.text = ""
                session.suggestion = nil
                controller.floatingPill.hideCardOnly()
                session.status = "Cleared."
            }
            .disabled(session.text.isEmpty)
            Button("Check Now") {
                runGrammarCheck(immediately: true)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!hasText || !llamaManager.state.isReady)
        }
        .frame(minHeight: 24)
    }

    /// The badge inside the Playground: opens the suggestion card on hover or click, like the one
    /// that floats over other apps.
    private var badgeButton: some View {
        Button(action: {
            let mouse = NSEvent.mouseLocation
            popCard(near: CGRect(x: mouse.x - 34, y: mouse.y - 16, width: 68, height: 32))
        }) {
            // Room for the badge's shadow inside the button, so it is not cut off at the edges.
            SuggestionBadge(count: 1)
                .padding(8)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Show the suggestion")
        .onHover { hovering in
            if hovering {
                let mouse = NSEvent.mouseLocation
                popCard(near: CGRect(x: mouse.x - 34, y: mouse.y - 16, width: 68, height: 32))
            }
        }
    }

    private func load(_ sample: String) {
        controller.floatingPill.hideCardOnly()
        session.text = sample
        runGrammarCheck(immediately: true)
    }

    private func popCard(near triggerScreenRect: CGRect) {
        guard let suggestion = session.suggestion else { return }
        controller.floatingPill.popPlaygroundCard(
            suggestion: suggestion,
            triggerScreenRect: triggerScreenRect,
            onApply: {
                apply(suggestion)
            },
            onDismiss: {
                session.suggestion = nil
                controller.floatingPill.hideCardOnly()
                session.status = "Suggestion dismissed."
            }
        )
    }

    /// Used by the card's button and by ⌥Tab in the editor.
    private func apply(_ suggestion: GrammarSuggestion) {
        if let range = suggestion.sentenceRangeInField,
           range.location >= 0,
           range.location + range.length <= (session.text as NSString).length
        {
            session.text = (session.text as NSString).replacingCharacters(in: range, with: suggestion.corrected)
        } else {
            session.text = suggestion.corrected
        }
        controller.recordCorrection(
            original: suggestion.original,
            corrected: suggestion.corrected,
            kind: .grammarFix,
            appName: "Playground"
        )
        session.suggestion = nil
        controller.floatingPill.hideCardOnly()
        session.status = "Correction applied."
    }

    private func handleTextChanged(oldValue: String, newValue: String) {
        controller.floatingPill.hideCardOnly()

        // Live typo, Caps-Lock & sentence-start fix right inside the Playground when user appends a delimiter
        if settings.liveTypoAutoCorrect,
           newValue.count == oldValue.count + 1,
           newValue.hasPrefix(oldValue),
           let lastChar = newValue.last,
           " .,?!;:".contains(lastChar)
        {
            let beforeDelim = String(newValue.dropLast())
            if let span = controller.corrector.correctTrailingSpan(
                in: beforeDelim,
                allowFieldStartCapitalization: true,
                personalDictionary: settings.personalDictionary
            ) {
                let updated = String(beforeDelim.dropLast(span.oldLength)) + span.replacement + String(lastChar)
                session.text = updated
                controller.recordCorrection(
                    original: span.original,
                    corrected: span.replacement,
                    kind: .liveTypo,
                    appName: "Playground"
                )
                session.status = "Typo fixed: \(span.original) → \(span.replacement)"
            }
        }

        runGrammarCheck(immediately: false)
    }

    private func runGrammarCheck(immediately: Bool) {
        session.debounceTask?.cancel()
        guard let extracted = WordDiff.extractActiveSentence(from: session.text, caretUTF16Location: nil),
              extracted.sentence.split(whereSeparator: { $0.isWhitespace }).count >= 3
        else {
            session.suggestion = nil
            return
        }
        guard llamaManager.state.isReady else {
            session.status = llamaManager.state.notReadyHint
            return
        }

        let sentence = extracted.sentence
        let baseRange = extracted.range

        session.debounceTask = Task { @MainActor in
            if !immediately {
                try? await Task.sleep(nanoseconds: 350_000_000)
            }
            guard !Task.isCancelled else { return }
            session.isChecking = true
            session.status = "Checking…"
            defer { session.isChecking = false }

            do {
                if let res = try await controller.proofreadText(sentence) {
                    guard !Task.isCancelled else { return }
                    controller.lastLatencyMs = res.latencyMs
                    let localSpans = WordDiff.issueSpans(original: res.original, corrected: res.corrected)
                    let absSpans = localSpans.map {
                        IssueSpan(
                            rangeInSentence: NSRange(
                                location: baseRange.location + $0.rangeInSentence.location,
                                length: $0.rangeInSentence.length
                            ),
                            originalText: $0.originalText,
                            replacementText: $0.replacementText
                        )
                    }
                    session.suggestion = GrammarSuggestion(
                        original: res.original,
                        corrected: res.corrected,
                        diffs: WordDiff.diff(original: res.original, corrected: res.corrected),
                        issueSpans: absSpans,
                        sentenceRangeInField: baseRange,
                        sourceAppBundleId: Bundle.main.bundleIdentifier,
                        isTerminalBuffer: false,
                        latencyMs: res.latencyMs
                    )
                    session.status = "Found a correction. Point at an underlined word or the badge to see it."
                } else {
                    session.suggestion = nil
                    session.status = "No mistakes found."
                }
            } catch {
                session.status = "The check did not work: \(error.localizedDescription)"
            }
        }
    }
}

/// The four things worth knowing by heart, with the keys drawn as keys.
struct ShortcutsCard: View {
    var body: some View {
        GroupBox {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                GridRow {
                    shortcut(["⌥", "⇥"], spoken: "Option Tab", does: "Apply the suggestion")
                    shortcut(["⌥", "⇧", "Space"], spoken: "Option Shift Space", does: "Check the selection or the current line")
                }
                GridRow {
                    shortcut(["⌫"], spoken: "Delete", does: "Undo a typo fix, right after it")
                    HStack(spacing: 8) {
                        Image(systemName: "cursorarrow.rays")
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 22)
                            .accessibilityHidden(true)
                        Text("Point at an underline or the badge to see a correction")
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(6)
        } label: {
            Text("In Any App")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
        }
    }

    private func shortcut(_ keys: [String], spoken: String, does: String) -> some View {
        HStack(spacing: 8) {
            KeyCombination(keys: keys, spokenName: spoken)
            Text(does)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
