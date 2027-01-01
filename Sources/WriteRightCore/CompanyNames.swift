import Foundation

/// Companies, their products and their shops: the words WriteRight knows without having learned them, beside the personal dictionary.
///
/// "ramp card" had become "ram card": Ramp is a company with a card, and no dictionary of English says so. The names are in
/// CompanyNamesList.swift. They are of four kinds, because most of a company's names are words as well:
///
///   UNLIKE ANY WORD    "brex", "klarna", "zillow". Left alone like a word of the personal dictionary, by the instant fixer and by the
///                      check of the sentence: also typed small, with "'s" and with marks around it.
///   A WORD AS WELL     "ramp", "chase", "shell". Right as it was typed, so the instant fixer never looks at it. The check may turn it into
///                      a form of itself ("he chase" -> "he chases") and not into another word, except where it cannot be the name:
///                      "i bill be late". See GrammarGuardCompanies.swift.
///   NEAR A WORD        "chanel", "amd", "bilt": the company, or "channel", "and", "built" with one slip. Left alone beside what belongs
///                      to a company ("the amd processor"), and elsewhere treated like any other word.
///   SEVERAL WORDS      "wells fargo", "best buy". Each of its words is left alone where they all stand together.
///
/// Nothing here brings a name in: a word is not turned into one of these, and none gets a capital because it stands here.
public enum CompanyNames {
    /// All of them as their owners write them, in the order of the alphabet and the ones with a number last: what the Dictionary tab shows.
    public static let all: [String] = [unlikeAnyWordAsWritten, thatAreWordsAsWritten, nearAWordAsWritten, ofSeveralWordsAsWritten]
        .flatMap(names(in:)).sorted { $0.first!.isLetter == $1.first!.isLetter ? $0.caseInsensitiveCompare($1) == .orderedAscending : $0.first!.isLetter }

    /// What the Dictionary tab says about them.
    public static let summary = "WriteRight knows \(all.count.formatted()) names of companies and products, and leaves them alone where they can be the name."

    static let unlikeAnyWord = Set(names(in: unlikeAnyWordAsWritten).map(PersonalWords.dictionaryForm(of:)))
    static let thatAreWords = Set(names(in: thatAreWordsAsWritten).map(PersonalWords.dictionaryForm(of:)))
    static let nearAWord = Set(names(in: nearAWordAsWritten).map(PersonalWords.dictionaryForm(of:)))
    /// By their first word.
    static let ofSeveralWords = Dictionary(
        grouping: names(in: ofSeveralWordsAsWritten).map { $0.split(separator: " ").map { plain(String($0)) } }, by: { $0[0] }
    )

    /// Those with `text` in them, the ones that begin with it first; all of them for an empty text.
    public static func containing(_ text: String) -> [String] {
        let wanted = PersonalWords.dictionaryForm(of: text)
        guard !wanted.isEmpty else { return all }
        let found = all.filter { PersonalWords.dictionaryForm(of: $0).contains(wanted) }
        let first = found.filter { PersonalWords.dictionaryForm(of: $0).hasPrefix(wanted) }
        return first + found.filter { !PersonalWords.dictionaryForm(of: $0).hasPrefix(wanted) }
    }

    /// `word` is a name and no word of English, in any capitals, with "'s", or as several of its kind: "brex", "Brex's", "iphones".
    public static func isUnlikeAnyWord(_ word: some StringProtocol) -> Bool { nameUnlikeAnyWord(in: word) != nil }

    /// That name, in small letters.
    static func nameUnlikeAnyWord(in word: some StringProtocol) -> String? {
        if let name = PersonalWords.word(in: word, of: unlikeAnyWord) { return name }
        guard let last = word.last, last == "s" || last == "S", word.count >= 6 else { return nil }
        return PersonalWords.word(in: word.dropLast(), of: unlikeAnyWord)
    }

    /// A word of a name of several words, without the marks at its edges: "St." and "st", and "&" as it stands.
    static func plain(_ word: String) -> String {
        let form = PersonalWords.dictionaryForm(of: word), core = form.trimmingCharacters(in: .punctuationCharacters)
        return core.isEmpty ? form : core
    }

    private static func names(in list: String) -> [String] {
        list.split { $0 == "," || $0.isNewline }.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}
