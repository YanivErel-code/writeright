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
        case .needsPermission: kind = .attention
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
        case .problem: return "xmark.octagon.fill"
        }
    }

    private var color: Color {
        switch kind {
        case .working: return .green
        case .paused: return .secondary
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

/// A shortcut made of several keys, read by VoiceOver as one phrase.
struct KeyCombination: View {
    let keys: [String]
    let spokenName: String

    var body: some View {
        HStack(spacing: 3) {
            ForEach(keys, id: \.self) { Keycap($0) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenName)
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
