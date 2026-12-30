import Foundation

/// Words the macOS spell checker knows but never proposes.
///
/// It accepts every word below as correctly spelt, and yet none of them ever appears among its
/// guesses for a misspelling (checked on macOS 27.3 with each word's one-letter-off misspellings).
/// It keeps rude words to itself, and also plain words about sex, drugs, death and religion.
/// Somebody who mistypes one of them is therefore only ever offered other words: "sht" gets
/// "set", "she", "shut". The instant typo fixer adds the ones that are one edit away from what was
/// typed to the candidates, so that the word that was most likely meant is in the comparison and a
/// neighbour is not picked just because it was the only kind of word on offer.
///
/// Hand-collected, so not complete. Words that insult a group of people are left out on purpose.
enum UnofferedWords {
    static let all: [String] = [
        "abortion", "abuse", "abused", "abusive", "anal", "anus", "ass", "asshole", "badass",
        "balls", "barf", "bastard", "bigot", "bitch", "bitching", "bitchy", "boner", "bong",
        "boob", "boobs", "booty", "bullshit", "bum", "butt", "butthole", "cannabis", "cocaine",
        "cock", "coke", "condom", "crack", "crap", "crappy", "crotch", "cum", "cunt", "dammit",
        "damn", "damned", "damnit", "demon", "devil", "dick", "dickhead", "dildo", "dipshit",
        "dope", "douche", "douchebag", "drunk", "drunken", "dumbass", "erotic", "fart", "freaking",
        "fuck", "fucked", "fucker", "fucking", "fucks", "fuckup", "gay", "god", "goddamn", "hell",
        "heroin", "hooker", "horny", "incest", "jackass", "junkie", "killer", "lmao", "lol",
        "lust", "marijuana", "meth", "molest", "motherfucker", "murder", "murdered", "murderer",
        "nazi", "nude", "omg", "orgasm", "panties", "pedophile", "pee", "penis", "perv", "pervert",
        "pimp", "piss", "pissed", "pissing", "poop", "porn", "prick", "prostitute", "psycho",
        "puke", "pussy", "rape", "raped", "rapist", "satan", "sex", "shit", "shithead", "shitting",
        "shitty", "skank", "slut", "slutty", "snot", "stoned", "stoner", "stripper", "suicide",
        "terrorist", "tits", "torture", "turd", "twat", "vagina", "virgin", "vomit", "weirdo",
        "whore", "wtf"
    ]

    /// The words of the list that are one edit (one letter added, left out, changed or swapped
    /// with its neighbour) away from `lower`, which is lower case and not itself the word.
    static func oneEditFrom(_ lower: String) -> [String] {
        let length = lower.count
        return all.filter { word in
            abs(word.count - length) <= 1
                && word != lower
                && FastTypoCorrector.damerauLevenshteinDistance(lower, word) == 1
        }
    }
}
