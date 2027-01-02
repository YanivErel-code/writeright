import Foundation
import XCTest
@testable import WriteRightCore

/// A settings store of its own for one test, kept in memory.
///
/// A real suite leaves a file behind in ~/Library/Preferences for every test run: macOS writes it
/// some seconds after the test process has ended, so a test cannot remove it. This store hands
/// nothing to the system at all. Reading goes through `UserDefaults` itself (`bool(forKey:)`,
/// `double(forKey:)`, `stringArray(forKey:)` and the others ask `object(forKey:)`), so values come
/// back converted exactly as from a real store.
final class MemoryDefaults: UserDefaults {
    private var values: [String: Any] = [:]
    private let lock = NSLock()

    init() {
        // The suite is never written to; its name only keeps a mistake away from real settings.
        super.init(suiteName: "writeright-tests-unused")!
    }

    override func object(forKey defaultName: String) -> Any? {
        lock.lock(); defer { lock.unlock() }
        return values[defaultName]
    }

    override func set(_ value: Any?, forKey defaultName: String) {
        lock.lock(); defer { lock.unlock() }
        values[defaultName] = value
    }

    override func removeObject(forKey defaultName: String) {
        lock.lock(); defer { lock.unlock() }
        values[defaultName] = nil
    }

    override func set(_ value: Int, forKey defaultName: String) { set(NSNumber(value: value), forKey: defaultName) }
    override func set(_ value: Float, forKey defaultName: String) { set(NSNumber(value: value), forKey: defaultName) }
    override func set(_ value: Double, forKey defaultName: String) { set(NSNumber(value: value), forKey: defaultName) }
    override func set(_ value: Bool, forKey defaultName: String) { set(NSNumber(value: value), forKey: defaultName) }
}

enum TestDefaults {
    static func make(_ testCase: XCTestCase) throws -> UserDefaults {
        MemoryDefaults()
    }
}

extension FastTypoCorrector {
    /// What becomes of a text that is typed from its beginning to its end.
    func typed(_ text: String, personalDictionary: Set<String> = AppSettings.defaultPersonalDictionary) -> String {
        resetCapsLockStreak()
        return text.reduce(into: "") { field, character in
            if character.isWhitespace || ".,?!;:".contains(character),
               let fix = correctTrailingSpan(in: field, allowFieldStartCapitalization: true, personalDictionary: personalDictionary) {
                field.removeLast(min(fix.oldLength, field.count))
                field += fix.replacement
            }
            field.append(character)
        }
    }
}

extension SecondLook.Limits {
    /// For tests that are not about the first word of a sentence.
    init(none: Double, some: Double, much: Double, split: Double) { self.init(none: none, some: some, much: much, split: split, firstWord: 0.98, firstWordIsTwo: 0.95) }
}
