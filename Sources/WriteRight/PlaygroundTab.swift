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
    let editorPlace = PlaygroundEditorPlace()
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
            Button("Grammar Sample") { load(PlaygroundSamples.grammar) }
            Button("Typo Sample") { load(PlaygroundSamples.typos) }
        }
    }

    private var editor: some View {
        ZStack(alignment: .bottomTrailing) {
            PlaygroundEditorView(
                text: $session.text,
                issueSpans: session.suggestion?.issueSpans ?? [],
                flaggedSentenceRange: session.suggestion?.sentenceRangeInField,
                place: session.editorPlace,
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
            // Low enough that the pane still fits the smallest window when the status card is at
            // its tallest: three rows of three lines, each with its "Details".
            .frame(minHeight: 64)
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
                // A check that is still running is about the text that goes.
                session.debounceTask?.cancel()
                session.debounceTask = nil
                session.isChecking = false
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

    /// The badge inside the Playground: opens the suggestion card when pointed at or clicked,
    /// like the one that floats over other apps.
    private var badgeButton: some View {
        Button(action: {
            let mouse = NSEvent.mouseLocation
            popCard(near: CGRect(x: mouse.x - 34, y: mouse.y - 16, width: 68, height: 32), atOnce: true)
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

    /// The pointer is on an underlined word or on the badge. The card opens after a moment (at
    /// once for a click), outside the editor.
    private func popCard(near triggerScreenRect: CGRect, atOnce: Bool = false) {
        guard let suggestion = session.suggestion else { return }
        controller.floatingPill.popPlaygroundCard(
            suggestion: suggestion,
            triggerScreenRect: triggerScreenRect,
            editorScreenFrame: session.editorPlace.screenFrame,
            atOnce: atOnce,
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
        // Typing closes the card and keeps it shut for a moment, as in any other app.
        controller.floatingPill.keyPressed(.changesText)
        controller.floatingPill.hideCardOnly()
        llamaManager.stayAwake(isWriting: true, settings: settings)
        // The typo fixer may need the model now: a check of the text as it was goes first.
        session.debounceTask?.cancel()
        controller.giveUpCheck()

        // Live typo, Caps-Lock & sentence-start fix right inside the Playground when user appends a delimiter
        if settings.liveTypoAutoCorrect,
           newValue.count == oldValue.count + 1,
           newValue.hasPrefix(oldValue),
           let lastChar = newValue.last,
           " .,?!;:\n".contains(lastChar)
        {
            let beforeDelim = String(newValue.dropLast())
            let dictionary = settings.personalDictionary
            let latest = DispatchTime.now() + SecondLook.longestHold
            let span = lastChar == "\n"
                ? controller.corrector.fixBeforeReturn(in: beforeDelim, personalDictionary: dictionary)
                : controller.corrector.correctTrailingSpan(
                    in: beforeDelim, allowFieldStartCapitalization: true, personalDictionary: dictionary,
                    lettersSettleAFirstWord: FastTypoCorrector.lettersSettleAFirstWord(before: String(lastChar), isLookedAtAgain: controller.looksAgain)
                )
            if let fix = span.map({ LiveFix($0) })
                ?? controller.secondLookInThePlayground(at: beforeDelim, before: latest, beforeReturn: lastChar == "\n")
            {
                let updated = String(beforeDelim.dropLast(fix.original.count)) + fix.replacement + String(lastChar)
                session.text = updated
                controller.recordCorrection(
                    original: fix.word,
                    corrected: fix.meant,
                    kind: .liveTypo,
                    appName: "Playground"
                )
                session.status = "Typo fixed: \(fix.word) → \(fix.meant)"
            }
        }

        runGrammarCheck(immediately: false)
    }

    private func runGrammarCheck(immediately: Bool) {
        session.debounceTask?.cancel()
        // (as short as in every other app: "hapy birthday", "tommorow")
        guard let extracted = WordDiff.extractActiveSentence(from: session.text, caretUTF16Location: nil), extracted.sentence.count >= 4 else {
            session.suggestion = nil
            if session.isChecking {
                // The check that was just called off leaves no line of its own.
                session.isChecking = false
                session.status = ""
            }
            return
        }
        guard llamaManager.state.isReady else {
            session.status = llamaManager.state.notReadyHint
            return
        }

        llamaManager.stayAwake(isWriting: true, settings: settings)

        let sentence = extracted.sentence
        let baseRange = extracted.range

        // Asked ahead and shown in a pause, as in any other app (see `SentenceCheck`).
        let clock = SentenceCheck.Clock.system, start = clock.now()
        let pace = immediately ? CheckPace(ask: 0, show: 0) : controller.pace(afterTyping: session.text.suffix(1).description)

        session.debounceTask = Task { @MainActor in
            await clock.sleep(start + pace.ask)
            guard !Task.isCancelled else { return }
            // Says so only when there is something to wait for.
            let waiting = Task { @MainActor in
                await clock.sleep(start + pace.show)
                guard !Task.isCancelled else { return }
                session.isChecking = true
                session.status = "Checking…"
            }
            defer {
                waiting.cancel()
                session.isChecking = false
            }

            do {
                let result = try await controller.proofreadText(sentence, isTypingCheck: !immediately)
                await clock.sleep(start + pace.show)
                waiting.cancel()
                guard !Task.isCancelled else { return }
                if let res = result {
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
                    // The pointer may lie on the word that just got its underline: the card
                    // waits until it moves.
                    controller.floatingPill.pointerRestsNow()
                    session.status = "Found a correction. Point at an underlined word or the badge to see it."
                } else {
                    let answer = await GrammarProofreader.nothingToOffer(
                        for: sentence, personalDictionary: controller.settings.personalDictionary
                    )
                    guard !Task.isCancelled else { return }
                    session.suggestion = nil
                    session.status = answer.message
                }
            } catch {
                // Called off, by Clear or by the next key: nothing went wrong, and the line under
                // the text already says something else.
                guard !Task.isCancelled else { return }
                session.status = "The check did not work: \(error.localizedDescription)"
            }
        }
    }
}

/// The four things worth knowing by heart, with the keys drawn as keys.
struct ShortcutsCard: View {
    var body: some View {
        GroupBox {
            // Four columns: keys, what they do, keys, what they do. The keys of a column share its
            // width, so the texts of a column start at the same place.
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow {
                    keys(["⌥", "⇥"])
                    action("Apply the suggestion", spokenKeys: "Option Tab")
                    keys(["⌥", "⇧", "Space"])
                    action("Check the selection or the current line", spokenKeys: "Option Shift Space", takesTheRest: true)
                }
                GridRow {
                    keys(["⌫"])
                    action("Undo a typo fix, right after it", spokenKeys: "Delete")
                    Image(systemName: "cursorarrow.rays")
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 22, minHeight: 20)
                        .accessibilityHidden(true)
                    action("Point at an underline or the badge to see a correction", spokenKeys: nil, takesTheRest: true)
                }
            }
            .padding(6)
        } label: {
            Text("In Any App")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
        }
    }

    /// The keys are a picture of what the text next to them says aloud.
    private func keys(_ keys: [String]) -> some View {
        HStack(spacing: 3) {
            ForEach(keys, id: \.self) { Keycap($0) }
        }
        .accessibilityHidden(true)
    }

    /// The first text column is as wide as its longer text, with some air after it; the second
    /// takes what is left of the width, and wraps when that is not enough.
    @ViewBuilder
    private func action(_ text: String, spokenKeys: String?, takesTheRest: Bool = false) -> some View {
        let label = Text(text)
            .font(.subheadline)
            .accessibilityLabel(spokenKeys.map { "\($0): \(text)" } ?? text)
        if takesTheRest {
            label
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            label
                .fixedSize()
                .padding(.trailing, 20)
        }
    }
}
