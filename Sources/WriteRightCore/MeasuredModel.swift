import CryptoKit
import Foundation
import Synchronization

/// The language model of WriteRight. There is one: nobody chooses, and nothing else is ever started.
///
/// It was trained for WriteRight, and its repairs were counted, kind by kind, against thousands of right answers. It is given the
/// text as it was typed and nothing else, and says how sure it was of every word; the check goes by that (`GrammarGuard`).
///
/// It is recognised by what is in the file and never by its name: anybody can give a file that name. Reading all of it at every start
/// would take seconds, so `Mark` is a checksum over samples: `sampleCount` pieces spread evenly over the
/// file, the first and the last bytes among them. No other file has it by accident. Whether a
/// download arrived whole is not decided here (`ModelDownloader` checks every byte of it).
///
/// The next training of it: a file that goes by the limits below is entered beside the one before (`scripts/enter_model.sh --add`),
/// with a name and a release of its own. One with limits of its own gets a case of its own here, which `newest` names then. Either
/// way the file before stays known, and a Lite copy goes on with it until somebody downloads the new one.
public enum MeasuredModel: String, CaseIterable, Sendable {
    /// The 0.6B model of versions 1.3.8 and 1.3.9. Its table of words has the 48,000 entries that English needs, and not the 151,936 of
    /// the original, most of which are for other languages: the file is that much smaller, and so is what it takes of the memory. A Lite
    /// copy that has it goes on with it, and with the limits that were fitted to it.
    case compactReader
    /// The same one trained further, since version 1.3.10. It is surer of what is right, so its limits are other ones.
    case compactReader3

    /// The one that comes inside the full app, and that a Lite copy downloads. (`scripts/enter_model.sh` reads this line, for itself and
    /// for `package_dmg.sh` and `publish_release.sh`.) The cases above stand in the order of their age.
    public static let newest: MeasuredModel = .compactReader3

    /// What the app calls it.
    public var name: String {
        switch self {
        // (One name for both: in the window there is one model)
        case .compactReader, .compactReader3: return "WriteRight Qwen3 0.6B"
        }
    }

    /// The name of its newest file, in the app, in the release and in the folder of a Lite copy.
    var filename: String {
        switch self {
        case .compactReader: return "writeright-qwen3-0.6b-v2.gguf"
        case .compactReader3: return "writeright-qwen3-0.6b-v3.gguf"
        }
    }

    /// The release of this project that holds that file for the download, which is a release of its own, without an app in it. A
    /// released file is never replaced: the next one gets a release with another name.
    /// (`scripts/enter_model.sh` reads it here, and `scripts/publish_release.sh` asks GitHub for it.)
    var release: String {
        switch self {
        case .compactReader: return "model-reader-2"
        case .compactReader3: return "model-reader-3"
        }
    }

    /// How sure it has to be of a change. The table was fitted to its own answers.
    var thresholds: GrammarGuard.Thresholds {
        switch self {
        case .compactReader: return .compactReader
        case .compactReader3: return .compactReader3
        }
    }

    /// How sure it has to be of a change that goes in without being asked.
    public var sureFixes: SureFixes {
        switch self {
        case .compactReader: return .compactReader
        // WITH ANOTHER FILE: fit the table again, as SureFixes.swift says.
        case .compactReader3: return .compactReader3
        }
    }

    /// How it is asked about single words, and from which lead on it is believed.
    public var wordAsking: WordAsking {
        switch self {
        case .compactReader: return .inReplyOfTheCompactReader
        case .compactReader3: return .inReplyOfTheCompactReader3
        }
    }

    struct Mark: Equatable, Sendable {
        /// What the file was called when it was published. Only for finding those that are not used any more (`ModelPlace.clearOut`).
        let name: String
        let bytes: Int64
        let samples: String
    }

    /// The files that were measured, the oldest first. A new training gets a new line here after it was measured; until
    /// then the app does not start it. `scripts/enter_model.sh` writes the lines, here and in `wholeFile`; nothing else
    /// in the repository holds their sizes or a checksum of them.
    static let marks: [MeasuredModel: [Mark]] = [
        .compactReader: [
            Mark(name: "writeright-qwen3-0.6b-v2.gguf", bytes: 277_922_944, samples: "d1e38a0cc61ffa3dcd48d3f17bb49b4a0ec558e592313a38b7b9ed9dbcc989d1"),
        ],
        .compactReader3: [
            Mark(name: "writeright-qwen3-0.6b-v3.gguf", bytes: 277_922_976, samples: "f27b89f1ff6190ffd92d4b5c843a4cf8c163dc675183637b12ce51ff364a4e75"),
        ],
    ]

    /// SHA-256 over the whole of the newest file of each: that of `newest` is the one that is packed into WriteRight.dmg
    /// (`scripts/package_dmg.sh` takes no other) and the one that is downloaded (`ModelDownloader`).
    static let wholeFile: [MeasuredModel: String] = [
        .compactReader: "217207d3e2ad3f91b14489f834d5531c7a2be62a525fa7dec1d9983e1fbc56c5",
        .compactReader3: "baac1d74ae7a2a00205508fde5877a07c2be3b5cc281457be6377d6061a83e14",
    ]

    /// What versions 1.3.6 to 1.3.9 downloaded beside it, for those who wanted a larger or a smaller model. No version uses them any
    /// more, and they are deleted (`ModelPlace.clearOut`).
    static let earlierFiles: [Mark] = [
        Mark(name: "writeright-gemma3-1b-gec-Q4_K_M.gguf", bytes: 806_064_992, samples: "d87d55527acb23c4aa7be4ba493b8ef4d89ba1a1648f35d469f582d006e0c28e"),
        Mark(name: "writeright-qwen3-0.6b-gec-Q4_K_M.gguf", bytes: 396_706_464, samples: "ce1558c2294b9032e956ced73fa0efc91399b38059a28715d2939d35d217d078"),
        Mark(name: "writeright-qwen3-1.7b-gec-Q4_K_M.gguf", bytes: 1_107_410_592, samples: "87ae3ca9abca67700ed4361d94ab62d9ff05ccfaa65b74a1b9e51c0b9e47c9c0"),
    ]

    static let sampleCount = 64
    static let sampleBytes = 64 * 1024

    /// The model in the file at `path`, or nil for any other file. The answer for a file is remembered as long
    /// as the file stays the same, so that only the first question reads it (4 MB, some
    /// milliseconds). `ModelPlace` is asked off the main thread for that.
    public static func recognise(atPath path: String) -> MeasuredModel? { recognise(atPath: path, among: marks) }

    static func recognise(atPath path: String, among marks: [MeasuredModel: [Mark]]) -> MeasuredModel? { file(atPath: path, among: marks)?.model }

    /// The same, and which of its files it is.
    static func file(atPath path: String, among marks: [MeasuredModel: [Mark]]) -> (model: MeasuredModel, mark: Mark)? {
        let resolved = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        guard let file = Identity(path: resolved) else { return nil }
        // Hardly any other file has the size to the byte: those are never read
        let sameSize = marks.flatMap { model, marks in marks.filter { $0.bytes == file.bytes }.map { (model: model, mark: $0) } }
        guard !sameSize.isEmpty else { return nil }
        let samples: String
        if let known = remembered.withLock({ $0[file] }) {
            samples = known
        } else {
            guard let read = sampleChecksum(ofFileAtPath: resolved, bytes: file.bytes) else { return nil }
            remembered.withLock { $0[file] = read }
            samples = read
        }
        return sameSize.first { $0.mark.samples == samples }
    }

    /// The same file, unchanged: a file that is replaced has another number or another date.
    private struct Identity: Hashable {
        let path: String
        let bytes: Int64
        let number: UInt64
        let changed: Date

        init?(path: String) {
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: path),
                  attributes[.type] as? FileAttributeType == .typeRegular,
                  let bytes = attributes[.size] as? NSNumber, let changed = attributes[.modificationDate] as? Date
            else { return nil }
            self.path = path
            self.bytes = bytes.int64Value
            self.number = (attributes[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0
            self.changed = changed
        }
    }

    private static let remembered = Mutex<[Identity: String]>([:])

    /// SHA-256 over the size and the samples, as lowercase hex. Nil when the file cannot be read.
    static func sampleChecksum(ofFileAtPath path: String, bytes: Int64) -> String? {
        guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }
        return sampleChecksum(of: handle, bytes: bytes)
    }

    static func sampleChecksum(of handle: FileHandle, bytes: Int64) -> String? {
        var hasher = SHA256()
        hasher.update(data: Data("\(bytes)\n".utf8))
        let last = max(0, bytes - Int64(sampleBytes))
        for k in 0..<Int64(sampleCount) {
            let place = last / Int64(sampleCount - 1) * k + (k == Int64(sampleCount - 1) ? last % Int64(sampleCount - 1) : 0)
            guard (try? handle.seek(toOffset: UInt64(place))) != nil,
                  let piece = try? handle.read(upToCount: sampleBytes), !piece.isEmpty
            else { return nil }
            hasher.update(data: piece)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
