import SwiftUI
import WriteRightCore

/// The personal dictionary: words WriteRight never changes while you type.
struct DictionaryTab: View {
    @ObservedObject var settings: AppSettings
    @State private var newWordText: String = ""

    private var words: [String] {
        Array(settings.personalDictionary).sorted()
    }

    private var canAdd: Bool {
        !newWordText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 8) {
                    TextField(
                        "New word",
                        text: $newWordText,
                        prompt: Text("A name, a product or an abbreviation")
                    )
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { addWord() }
                    .accessibilityLabel("New word")
                    Button("Add") { addWord() }
                        .disabled(!canAdd)
                }
            } header: {
                Text("Add a Word")
            } footer: {
                Text("Words in your dictionary are never auto-corrected while you type.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Section(words.isEmpty ? "Your Words" : (words.count == 1 ? "1 Word" : "\(words.count) Words")) {
                if words.isEmpty {
                    Text("No words yet. Add the names and terms you do not want changed.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(words, id: \.self) { word in
                        HStack {
                            Text(verbatim: word)
                                .textSelection(.enabled)
                            Spacer(minLength: 12)
                            Button {
                                settings.removePersonalWord(word)
                            } label: {
                                Image(systemName: "minus.circle")
                                    .font(.system(size: 15))
                                    .frame(width: Design.minimumHitSize, height: Design.minimumHitSize)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.borderless)
                            // The button is 24 points to be easy to hit; the row stays one line high.
                            .padding(.vertical, -4)
                            .help("Remove “\(word)”")
                            .accessibilityLabel("Remove \(word)")
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func addWord() {
        settings.addPersonalWord(newWordText)
        newWordText = ""
    }
}
