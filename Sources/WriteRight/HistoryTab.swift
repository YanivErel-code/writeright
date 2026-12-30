import SwiftUI
import WriteRightCore

/// What WriteRight did since it was started, and when it held back. Both lists live in memory only.
struct HistoryTab: View {
    @ObservedObject var controller: EventTapController

    private var isEmpty: Bool {
        controller.recentRecords.isEmpty && controller.skipLog.records.isEmpty
    }

    var body: some View {
        if isEmpty {
            ContentUnavailableView {
                Label("No Fixes Yet", systemImage: "checkmark.bubble")
            } description: {
                Text("Fixes made since WriteRight was started appear here. They are kept in memory only and never written to disk.")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Form {
                Section {
                    if controller.recentRecords.isEmpty {
                        Text("No fixes yet.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(controller.recentRecords) { record in
                            FixRow(record: record)
                        }
                    }
                } header: {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Fixes")
                        Spacer()
                        Button("Clear") { controller.clearHistory() }
                            .controlSize(.small)
                            .accessibilityLabel("Clear history")
                    }
                } footer: {
                    footer("Kept in memory only, until WriteRight quits. Never written to disk.")
                }

                if !controller.skipLog.records.isEmpty {
                    Section {
                        ForEach(controller.skipLog.records) { skip in
                            SkipRow(skip: skip)
                        }
                    } header: {
                        Text("Not Corrected")
                    } footer: {
                        footer("Times WriteRight saw something it could fix and left it alone, and why. The words themselves are not kept.")
                    }
                }
            }
            .formStyle(.grouped)
        }
    }

    private func footer(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One fix: what was written, what it became, where and when. The old text is struck through and
/// the new text is the stronger one, so the two are told apart without colour.
private struct FixRow: View {
    let record: CorrectionRecord

    private var isSentence: Bool { record.kind == .grammarFix }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                if isSentence {
                    Text(record.original)
                        .strikethrough()
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(record.corrected)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(record.original)
                            .strikethrough()
                            .foregroundStyle(.secondary)
                        Image(systemName: "arrow.right")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                        Text(record.corrected)
                            .fontWeight(.medium)
                    }
                }
                Text("\(record.kind.rawValue) · \(record.appName)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            Text(record.timestamp, style: .time)
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(record.kind.rawValue) fix in \(record.appName): \(record.original) became \(record.corrected)")
    }
}

/// Why an instant fix was not made. Shows the reason, the app and the time; never the text.
private struct SkipRow: View {
    let skip: SkipRecord

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(skip.reason.title)
                        .fontWeight(.medium)
                    if skip.count > 1 {
                        Text("\(skip.count) times")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(.quaternary, in: Capsule())
                    }
                }
                Text(skip.reason.explanation)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(skip.appName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            Text(skip.lastSeen, style: .time)
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}
