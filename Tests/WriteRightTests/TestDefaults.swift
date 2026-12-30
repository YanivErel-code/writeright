import Foundation
import XCTest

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
