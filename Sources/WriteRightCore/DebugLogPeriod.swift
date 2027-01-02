import Foundation

/// How long the debug log is on, and how long its file stays. Nobody has to remember either: it goes off by itself after seven days,
/// and its file goes seven days after that.
struct DebugLogPeriod: Equatable, Sendable {
    static let length: TimeInterval = 7 * 24 * 60 * 60

    private(set) var onSince: Date?
    /// Since then nothing was written, and the file is still there.
    private(set) var offSince: Date?
    private(set) var endedByItself = false

    var isOn: Bool { onSince != nil }
    var goesOff: Date? { onSince?.addingTimeInterval(Self.length) }
    var fileGoes: Date? { offSince?.addingTimeInterval(Self.length) }

    mutating func switchOn(at now: Date) {
        self = DebugLogPeriod()
        onSince = now
    }

    mutating func switchOff(at now: Date) {
        guard isOn else { return }
        self = DebugLogPeriod()
        offSince = now
    }

    mutating func fileDeleted() {
        if !isOn { self = DebugLogPeriod() }
    }

    /// - Returns: whether the file has to go now. It counts from the day the log went off, also when WriteRight was not running then.
    mutating func timePasses(to now: Date) -> Bool {
        // (the clock of the Mac was ahead, and was put right)
        onSince = onSince.map { min($0, now) }
        offSince = offSince.map { min($0, now) }
        if let goesOff, now >= goesOff {
            switchOff(at: goesOff)
            endedByItself = true
        }
        guard let fileGoes, now >= fileGoes else { return false }
        fileDeleted()
        return true
    }

    // MARK: Between two starts of WriteRight

    private static let onKey = "wr.debugLog.onSince", offKey = "wr.debugLog.offSince", byItselfKey = "wr.debugLog.endedByItself"

    init() {}

    init(storedIn defaults: UserDefaults) {
        onSince = defaults.object(forKey: Self.onKey) as? Date
        offSince = onSince == nil ? defaults.object(forKey: Self.offKey) as? Date : nil
        endedByItself = offSince != nil && defaults.bool(forKey: Self.byItselfKey)
    }

    func store(in defaults: UserDefaults) {
        for (key, value) in [(Self.onKey, onSince as Any?), (Self.offKey, offSince), (Self.byItselfKey, endedByItself ? true : nil)] {
            if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
        }
    }

    // MARK: In Settings

    /// What the switch in Settings says below it. Nil while there is nothing to say.
    func says(_ date: (Date) -> String) -> String? {
        if let goesOff { return "On. It switches itself off on \(date(goesOff))." }
        guard let offSince, let fileGoes else { return nil }
        return (endedByItself ? "It switched itself off after 7 days, on \(date(offSince)). " : "") + "The file will be deleted on \(date(fileGoes))."
    }
}
