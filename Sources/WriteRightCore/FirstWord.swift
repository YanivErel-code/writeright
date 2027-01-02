import Foundation

/// The first word of a text, of a line or of a sentence, when it has a capital.
///
/// A capital inside a sentence makes a name, and the instant fixer leaves names alone. In front of a sentence it says nothing: macOS and
/// phones put it there by themselves, in every chat on every first word. So such a word is looked up, asked about and judged as if it had
/// been typed small, and what comes in for it keeps the capital.
///
/// Names open messages too ("Saskia is here", "Bulgogi tonight?"), so less is enough to leave it:
/// - a dictionary knows it, in small letters or with its capital (`mayBeASlip`), or one of the lists of names does;
/// - nothing stands in front of it to judge it by. What stands behind it can, so it is left to the second look (`SecondLook`) where there is
///   one to come, and the model is shown the capital there;
/// - without a model it is changed in front of a space, if its letters leave no doubt at all;
/// - in front of Return and of every mark it stays. A name stands there as often ("Thanks for the help. Persson", "Persson, can you call me",
///   "Persson?"), letters alone made "Person" of it, and what Return sends nobody takes back.
///
/// In 6,435 lines people typed, each given a capital at the start, the second look puts 38 first words right and none wrong (with the larger
/// model 49 and none). Letters asked first would do harm: of the 46 first words no list knew in 4,035 of them, the second look alone would put
/// 29 right and none wrong, and with the letters in front of it 34 and 3 ("pihole" became "pinhole").
extension FastTypoCorrector {
    /// Whether the letters alone may settle a first word with a capital in front of this delimiter.
    /// - Parameter isLookedAtAgain: there is a model that takes a second look at the word when the next one is finished. Only words may stand
    ///   behind a word that is looked at again, so in front of a mark there is nothing to wait for, and too little to go by.
    public static func lettersSettleAFirstWord(before delimiter: String, isLookedAtAgain: Bool) -> Bool {
        delimiter == " " && !isLookedAtAgain
    }

    /// - Parameter text: what stands in front of the caret, and ends with the word.
    func firstWordByItsLetters(_ word: String, endOf text: String, personalDictionary: Set<String>) -> String? {
        guard Self.hasOnlyAFirstCapital(word), !word.contains("'"), Self.opensASentence(word, endOf: text),
              mayBeASlip(word, endOf: text, personalDictionary: personalDictionary)
        else { return nil }
        let small = word.lowercased()
        guard let meant = correctWord(small, inSentence: small, personalDictionary: personalDictionary, closeWords: .decideForGood),
              Self.isPlainLowercaseWord(meant)
        else { return nil }
        return GrammarGuard.capitalisingFirstLetter(meant)
    }

    /// "Openning", and not "openning", "OPENNING" or "OpenNing".
    static func hasOnlyAFirstCapital(_ word: String) -> Bool {
        word.first?.isUppercase == true && isPlainLowercaseWord(word.lowercased()) && !word.dropFirst().contains(where: \.isUppercase)
    }

    /// Nothing of the same sentence stands in front of the word. ("E. Tarnow", "Capt. Hollvik": that full stop ends no sentence.)
    static func opensASentence(_ word: String, endOf text: String) -> Bool {
        let front = text.dropLast(word.count)
        guard text.hasSuffix(word), front.last.map(\.isWhitespace) ?? true, WordChoiceContext.sentenceInFront(ofTrailingWord: word, in: text) == nil else { return false }
        guard front.last?.isNewline == false, let previous = front.split(whereSeparator: \.isWhitespace).last, previous.last == "." else { return true }
        let short = previous.dropLast()
        return !GrammarGuardData.abbreviationsBeforeAName.contains(short.lowercased()) && !(short != "I" && short.split(separator: ".").allSatisfy { $0.count == 1 && $0.first!.isUppercase })
    }
}
