import Foundation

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

    /// The part of `code` from the first `start` up to the next `end`, or nil when one is missing.
    static func part(of code: String, from start: String, to end: String) -> String? {
        guard let from = code.range(of: start),
              let to = code.range(of: end, range: from.upperBound..<code.endIndex)
        else { return nil }
        return String(code[from.lowerBound..<to.lowerBound])
    }
}
