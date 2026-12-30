import AppKit
import SwiftUI
import WriteRightCore

/// The few measures and building blocks WriteRight's own window is made of.
///
/// The window uses the system's controls, colours and grouped forms throughout. What is defined here
/// is only what the system has no ready-made piece for: one set of distances, the status symbol and
/// the picture of a key.
enum Design {
    /// From the window edge to content: the distance a grouped form keeps.
    static let margin: CGFloat = 20
    /// Between blocks that belong to one pane.
    static let blockSpacing: CGFloat = 14
    /// Between a line and the line that explains it.
    static let lineSpacing: CGFloat = 2
    /// The smallest thing a pointer has to hit.
    static let minimumHitSize: CGFloat = 24
}

/// One state of the app as a symbol. Shape and colour both change, so the colour is never the only
/// thing that tells the states apart; the title next to it says it in words.
struct StatusSymbol: View {
    enum Kind: Equatable {
        case working
        case paused
        case attention
        case hidden
        case waiting
        case problem
    }

    let kind: Kind
    var size: CGFloat = 22

    init(_ kind: Kind, size: CGFloat = 22) {
        self.kind = kind
        self.size = size
    }

    init(tone: AppStatusHeadline.Tone, size: CGFloat = 22) {
        switch tone {
        case .active: kind = .working
        case .paused: kind = .paused
        case .needsPermission, .modelMissing: kind = .attention
        case .modelOnItsWay: kind = .waiting
        case .typingHidden: kind = .hidden
        }
        self.size = size
    }

    private var symbolName: String {
        switch kind {
        case .working: return "checkmark.circle.fill"
        case .paused: return "pause.circle.fill"
        case .attention: return "exclamationmark.triangle.fill"
        case .hidden: return "eye.slash.circle.fill"
        case .waiting: return "ellipsis.circle.fill"
        case .problem: return "xmark.octagon.fill"
        }
    }

    private var color: Color {
        switch kind {
        case .working: return .green
        case .paused, .waiting: return .secondary
        case .attention, .hidden: return .orange
        case .problem: return .red
        }
    }

    var body: some View {
        Image(systemName: symbolName)
            .symbolRenderingMode(.hierarchical)
            .font(.system(size: size, weight: .regular))
            .foregroundStyle(color)
            .frame(width: size + 4, height: size + 4)
            .accessibilityHidden(true)
    }
}

/// A key as it is printed on the keyboard: ⌥, ⇥, Space.
struct Keycap: View {
    let label: String

    init(_ label: String) {
        self.label = label
    }

    var body: some View {
        Text(label)
            .font(.system(.caption, design: .rounded).weight(.medium))
            .foregroundStyle(.primary)
            .padding(.horizontal, 6)
            .frame(minWidth: 22, minHeight: 20)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.18), lineWidth: 1)
            )
    }
}

/// A short explanation under a control or a heading.
struct Caption: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A message of unknown length in a place with little room, such as what a failed process printed.
/// It shows at most `lines` lines. When that is not all of it, a "Details" button opens the whole
/// text, selectable, and the tooltip carries it too. `details` is more that belongs to the message
/// but not into the window, such as the output of a program; the button then always shows.
struct LimitedText: View {
    let text: String
    var details: String?
    var lines: Int = 3
    var font: Font = .subheadline

    @State private var isCut = false
    @State private var showsAll = false

    init(_ text: String, details: String? = nil, lines: Int = 3, font: Font = .subheadline) {
        self.text = text
        self.details = details
        self.lines = lines
        self.font = font
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(text)
                .font(font)
                .lineLimit(lines)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .help(text)
                .background(measure)
            if isCut || details != nil {
                Button("Details") { showsAll = true }
                    .buttonStyle(.link)
                    .font(.caption)
                    .accessibilityLabel("Details of the message")
                    .popover(isPresented: $showsAll, arrowEdge: .bottom) {
                        FullMessage(text: details.map { "\(text)\n\n\($0)" } ?? text)
                    }
            }
        }
    }

    /// The same text without a limit, laid out at the same width and never drawn: if it comes out
    /// higher than the limited one, something was cut.
    private var measure: some View {
        GeometryReader { limited in
            Text(text)
                .font(font)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: limited.size.width, alignment: .leading)
                .hidden()
                .background(
                    GeometryReader { whole in
                        Color.clear.preference(key: IsCutKey.self, value: whole.size.height > limited.size.height + 1)
                    }
                )
        }
        .accessibilityHidden(true)
        .onPreferenceChange(IsCutKey.self) { isCut = $0 }
    }

    private struct IsCutKey: PreferenceKey {
        static let defaultValue = false
        static func reduce(value: inout Bool, nextValue: () -> Bool) {
            value = value || nextValue()
        }
    }
}

/// The whole of a long message, in a popover: selectable, and scrolling when it is very long.
struct FullMessage: View {
    let text: String

    var body: some View {
        ScrollView {
            Text(text)
                .font(.callout)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
        }
        .frame(width: 400)
        .frame(maxHeight: 260)
        .fixedSize(horizontal: false, vertical: true)
    }
}
