import SwiftUI
import WriteRightCore

/// The personal dictionary: words WriteRight never changes while you type.
struct DictionaryTab: View {
    @ObservedObject var settings: AppSettings
    @State private var newWordText: String = ""

    /// The words added by hand and the ones that came with the app.
    private var words: [String] {
        settings.personalDictionary.filter { settings.learnedWords[$0] == nil }.sorted()
    }

    /// The words WriteRight learned by itself, the latest first.
    private var learnedWords: [(word: String, learned: LearnedWord)] {
        settings.learnedWords
            .map { (word: $0.key, learned: $0.value) }
            .sorted { first, second in
                first.learned.learnedAt != second.learned.learnedAt
                    ? first.learned.learnedAt > second.learned.learnedAt
                    : first.word < second.word
            }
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

            Section {
                if learnedWords.isEmpty {
                    Text(LearnedWordsList.nothingYet)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(learnedWords, id: \.word) { entry in
                        row(for: entry.word, note: LearnedWordsList.note(for: entry.learned))
                    }
                }
            } header: {
                Text("Learned")
            } footer: {
                Text(LearnedWordsList.howToTeach)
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
                        row(for: word, note: nil)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    /// One word with its remove button. `note` is the line under a learned word.
    private func row(for word: String, note: String?) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: word)
                    .textSelection(.enabled)
                if let note {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 12)
            Button {
                // For a learned word this is the un-learning: it is corrected again.
                settings.removePersonalWord(word)
            } label: {
                Image(systemName: "minus.circle")
                    .font(.system(size: 15))
                    .frame(width: Design.minimumHitSize, height: Design.minimumHitSize)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            // The button is 24 points to be easy to hit; a row with one line stays one line high.
            .padding(.vertical, -4)
            .help("Remove “\(word)”")
            .accessibilityLabel("Remove \(word)")
        }
    }

    private func addWord() {
        settings.addPersonalWord(newWordText)
        newWordText = ""
    }
}
