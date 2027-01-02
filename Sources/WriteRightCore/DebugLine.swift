import Foundation

/// A line of the debug log (`DebugLog`): what happened, when, and in which app. The file has one JSON object for each of them, in the order the fields
/// are written here, so that a person can read it as well as a program.
struct DebugLine: Sendable {
    enum Kind: String, CaseIterable, Sendable {
        /// The log was switched on, WriteRight was started, or something changed that matters for all that follows.
        case start
        /// A word that was finished, and what the instant fixer made of it.
        case word
        /// The same for a word that was looked at once more with words behind it (`SecondLook`).
        case secondLook = "second look"
        /// A check of a sentence, from the last key to its end.
        case check
        /// Why no sentence is checked.
        case noCheck = "no check"
        /// What came up on screen, or went away.
        case sign
        /// A fix that was put into the text, whoever made it.
        case fix
        /// Delete took a fix back.
        case putBack = "put back"
        /// A sentence that was put right without anybody asking, or was not.
        case byItself = "by itself"
        /// Something was typed that WriteRight does not look at.
        case left
        case end
    }

    let time: Date
    let kind: Kind
    let app: DebugApp?
    /// Nil where the words in it are known to stand on screen, or where it is about nothing that was typed.
    let hidden: DebugHidden?
    let fields: DebugFields

    /// The line as it is written, with its line break.
    func json(_ clock: DateFormatter) -> Data {
        let front: DebugFields = [
            "time": .text(clock.string(from: time)), "kind": .text(kind.rawValue), "app": app.map { .text($0.name) }, "id": app.map { .text($0.id) },
        ]
        var out = ""
        DebugValue.fields(front + (hidden?.leaves(of: fields, in: kind) ?? fields)).write(to: &out)
        return Data((out + "\n").utf8)
    }

    /// Milliseconds, and how far the clock here is from that of Greenwich. (For one thread at a time.)
    static func clock(_ timeZone: TimeZone = .current) -> DateFormatter {
        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.timeZone = timeZone
        clock.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSxxx"
        return clock
    }
}

/// The app somebody writes in.
public struct DebugApp: Equatable, Sendable {
    let name: String
    let id: String
    /// Paused, or WriteRight is, or macOS hides the typing: nothing that was written there gets into the log.
    let isLeftAlone: Bool

    public init(name: String, id: String, isLeftAlone: Bool) {
        self.name = name
        self.id = id
        self.isLeftAlone = isLeftAlone
    }
}

/// Names and values in the order they were given. One without a value is left out.
public struct DebugFields: ExpressibleByDictionaryLiteral, Sendable {
    public var list: [(name: String, value: DebugValue)]

    public init(dictionaryLiteral fields: (String, DebugValue?)...) {
        list = fields.compactMap { name, value in value.map { (name, $0) } }
    }

    public static func + (one: DebugFields, other: DebugFields) -> DebugFields {
        var both = one
        both.list += other.list
        return both
    }
}

public enum DebugValue: Sendable {
    case text(String)
    case number(Int)
    /// Written with three digits behind the point.
    case part(Double)
    case yes(Bool)
    case list([DebugValue])
    case fields(DebugFields)

    /// Longer texts are cut. WriteRight checks no sentence that is as long as this.
    static let longestText = 4_000

    static func milliseconds(_ seconds: TimeInterval) -> DebugValue { .number(Int((seconds * 1000).rounded())) }

    func write(to out: inout String) {
        switch self {
        case .text(let text): Self.quote(text, to: &out)
        case .number(let number): out += String(number)
        case .part(let number): out += number.isFinite ? String((number * 1000).rounded() / 1000) : "null"
        case .yes(let yes): out += yes ? "true" : "false"
        case .list(let values):
            out += "["
            for (place, value) in values.enumerated() {
                if place > 0 { out += "," }
                value.write(to: &out)
            }
            out += "]"
        case .fields(let fields):
            out += "{"
            for (place, field) in fields.list.enumerated() {
                out += (place > 0 ? "," : "") + "\"\(field.name)\":"
                field.value.write(to: &out)
            }
            out += "}"
        }
    }

    private static func quote(_ text: String, to out: inout String) {
        out += "\""
        for scalar in text.prefix(longestText).unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\t": out += "\\t"
            case "\r": out += "\\r"
            // (these two end a line for some programs)
            case _ where scalar.value < 32 || scalar.value == 127 || scalar == "\u{2028}" || scalar == "\u{2029}":
                out += String(format: "\\u%04x", scalar.value)
            default: out.unicodeScalars.append(scalar)
            }
        }
        if text.dropFirst(longestText).first != nil { out += "…" }
        out += "\""
    }
}
