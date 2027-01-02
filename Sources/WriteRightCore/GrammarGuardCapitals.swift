import Foundation

/// Whose capital it is: that of the place, or that of the typed word itself.
///
/// A word that comes in for another one is written as that one was: "Teh" -> "The". But the word I has its capital wherever it stands, and
/// so has a letter by itself. When "he left his keys I the kitchen" becomes "in the kitchen", the capital goes with the I.
extension GrammarGuard {
    /// The typed word whose capitals go over to the one the model wrote for token `i` (`matchingCapitals`), or "" when they were its own.
    /// At the start of a sentence, and behind a mark that opens a quotation, the word needs one in any case. And where the model wrote a
    /// capital too, there is no reason to take it away. Nor where the word is still I ("Im" -> "i'm" is "I'm").
    static func capitalsToKeep(at i: Int, for proposed: String, _ context: Context) -> String {
        let typed = context.a[i], letters = without("'", in: straightened(typed.core))
        let isItsOwn = letters.count == 1 || ["Im", "Ive", "Ill", "Id"].contains(letters)
        let isStillI = proposed == "i" || straightened(proposed).hasPrefix("i'")
        return isItsOwn && !isStillI && proposed == proposed.lowercased() && typed.lead.isEmpty && !context.isSentenceStart(i) ? "" : typed.core
    }
}
