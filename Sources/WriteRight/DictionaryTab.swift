import SwiftUI
import WriteRightCore

/// The personal dictionary: words WriteRight never changes while you type.
struct DictionaryTab: View {
    @ObservedObject var settings: AppSettings
    @State private var newWordText: String = ""
    @State private var showsCompanies = false
    @State private var companySearch: String = ""
    /// Kept, so that the list is gone through once for each letter of the search and not for everything else that is drawn.
    /// Nil while the section is closed.
    @State private var companies: [String]?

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
                    // (on macOS 26 the form sets the second line against the right edge)
                    .multilineTextAlignment(.leading)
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

            Section("Company Names") {
                DisclosureGroup(isExpanded: $showsCompanies) {
                    companyList
                } label: {
                    Text(CompanyNames.summary)
                }
                .onChange(of: showsCompanies) { _, _ in findCompanies() }
            }
        }
        .formStyle(.grouped)
    }

    /// The names that came with the app, to look through or to search. Only the rows in sight are made: there are thousands.
    private var companyList: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Search company names", text: $companySearch, prompt: Text("Search"))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("Search company names")
                .onChange(of: companySearch) { _, _ in findCompanies() }
            if companies?.isEmpty == true {
                Text("No such name. You can add it above.")
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(companies ?? [], id: \.self) { name in
                            Text(verbatim: name)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.trailing, 12)
                }
                .frame(height: 220)
            }
        }
        .padding(.top, 4)
    }

    private func findCompanies() {
        companies = showsCompanies ? CompanyNames.containing(companySearch) : nil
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
