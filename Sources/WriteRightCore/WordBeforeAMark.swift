import Foundation

/// The end of a line in a terminal: a word, and the marks that closed it ("befroe?", "tommorow,").
///
/// Everywhere else a mark ends the word in front of it, and the word is looked at when the mark is typed. In a terminal a dot, a colon or a
/// comma is as often a part of a file name, a host or an address, so nothing happens there until Space or Return follows. Then it is clear
/// what the mark was: with nothing but letters in front of it and a space behind it, it closed a word. That word is looked at as it stood
/// before the mark was typed, and the mark is typed again behind it.
public struct WordBeforeAMark: Equatable, Sendable {
    /// What was typed up to the end of the word. Everything that was typed, where no such word stands at the end.
    public let typed: KeystrokeBuffer
    /// The marks behind it; empty, where no such word stands at the end.
    public let marks: String

    public init(endOf buffer: KeystrokeBuffer) {
        marks = buffer.isTerminalApp ? Self.marks(endOf: buffer.text) : ""
        var typed = buffer
        for _ in marks { typed.handleBackspace() }
        self.typed = typed
    }

    /// The marks that close the word at the end of `line`. Empty for everything that is no word with its mark: "notes.txt", "host:22",
    /// "v1.2.", "--all,", "e.g.", "etc.", "...", ":)", "say("hi");".
    static func marks(endOf line: String) -> String {
        guard let piece = line.last?.isWhitespace == false ? line.split(whereSeparator: \.isWhitespace).last : nil else { return "" }
        let marks = String(piece.reversed().prefix { ".,?!:;".contains($0) }.reversed())
        // (an opening mark in front is the fixer's business, as elsewhere)
        let word = piece.dropLast(marks.count).drop { "([\"'".contains($0) }
        guard isOneClosing(marks), isAWord(word, before: marks), !GrammarGuardData.endsWithAnAbbreviation(line) else { return "" }
        return ",:;".contains(marks) && !standsInASentence(word, endOf: line, before: marks) ? "" : marks
    }

    /// One mark, dots that trail off, or "?!" and the like.
    private static func isOneClosing(_ marks: String) -> Bool {
        marks.count == 1 || marks.count >= 3 && marks.allSatisfy { $0 == "." } || (2...3).contains(marks.count) && marks.allSatisfy { "?!".contains($0) }
    }

    /// Of one letter only "i", and only in front of "?" and "!": "i." counts a list, and "i, n" and "i:" are code.
    private static func isAWord(_ word: Substring, before marks: String) -> Bool {
        SecondLook.isAWord(word) && word.last?.isLetter == true && (word.count >= 2 || word == "i" && marks.allSatisfy { "?!".contains($0) })
    }

    /// A comma, a colon and a semicolon stand in code and lists of names as well ("import os, sys", "width: 3"). So a word that holds
    /// sentences together has to stand in front of them on the line. ("from" and "into" do not count: "from numpy import pi, cos", "insert into
    /// users, groups", "SELECT id FROM users, groups". Nor does what stands in quotes: print("loss is", loss, step).) The first word of a line has nothing in front of it, and "elems, attrs = parse(doc)" begins like "thansk, that is fine":
    /// there only a slip with one meaning counts. And in Python a line that begins like this ends with a colon: "while not fuond:".
    private static func standsInASentence(_ word: Substring, endOf line: String, before marks: String) -> Bool {
        let front = line[(line.lastIndex(where: \.isNewline).map { line.index(after: $0) } ?? line.startIndex)...]
            // log('this is it', x): the quotation begins at the bracket, and not at a space
            .replacingOccurrences(of: #"([(\[{=,\s][bfru]?)'"#, with: "$1 '", options: .regularExpression)
            .split(whereSeparator: \.isWhitespace).dropLast().map(String.init)
        if marks == ":", let first = front.first, wordsInFrontOfAColon.contains(first) { return false }
        if front.isEmpty { return marks == "," && FastTypoCorrector.settledMeaning(of: word.lowercased()) != nil }
        let spoken = KeystrokeBuffer.tokensOutsideQuotes(front).filter { !["from", "into"].contains($0.lowercased()) }
        return KeystrokeBuffer.proseWordCount(in: spoken) > 0
    }

    private static let wordsInFrontOfAColon: Set<String> = [
        "if", "elif", "else", "for", "while", "with", "try", "except", "finally", "def", "class", "async", "match", "case",
    ]
}
