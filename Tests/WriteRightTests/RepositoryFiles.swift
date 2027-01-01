import Foundation
@testable import WriteRightCore

/// Files of this repository, for the tests that hold two of them against each other: the app's
/// own code, which a test cannot load, and the documents.
enum RepositoryFiles {
    static func text(of path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    /// The code without the lines that are comments: a call that is commented out is no call.
    static func code(of path: String) throws -> String {
        try text(of: path)
            .components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
    }

    /// How many milliseconds one of the two models takes for a line of text, as README.md says it below its table of results.
    /// The other places that say it have to say the same, also while it is still to be filled in.
    static func timeForALine(_ model: MeasuredModel) throws -> String {
        let readme = try text(of: "README.md"), size = model == .largeReader ? "1.7B" : "0.6B"
        guard let end = readme.range(of: " ms with the \(size)"),
              let time = readme[..<end.lowerBound].range(of: #"(TO FILL IN|\S+)$"#, options: .regularExpression)
        else { return "no time of the \(size) in README.md" }
        return String(readme[time])
    }

    /// The part of `code` from the first `start` up to the next `end`, or nil when one is missing.
    static func part(of code: String, from start: String, to end: String) -> String? {
        guard let from = code.range(of: start),
              let to = code.range(of: end, range: from.upperBound..<code.endIndex)
        else { return nil }
        return String(code[from.lowerBound..<to.lowerBound])
    }
}
