import CryptoKit
import Foundation
import Synchronization

/// A model that was trained for WriteRight and whose repairs were counted, kind by kind, against
/// thousands of right answers. The check (`GrammarGuard`) lets such a model change more than one
/// nothing is known about, and it is asked in the way it was trained for.
///
/// It is recognised by what is in the file and never by its name: two models of WriteRight have had
/// the same file name, and anybody can give a file that name. Reading 800 MB at every start would
/// take seconds, so `Mark` is a checksum over samples: `sampleCount` pieces spread evenly over the
/// file, the first and the last bytes among them. No other file has it by accident. Whether a
/// download arrived whole is not decided here (`ModelDownloader` checks every byte of it).
public enum MeasuredModel: String, CaseIterable, Sendable {
    /// The 1B model. It reads the text as it was typed.
    case larger
    /// The 270M model, which came with the app up to 1.3.6. The instant typo fixer goes over the text first.
    case small
    /// The 0.6B model that comes with the app from 1.3.7 on. It is given the text as it was typed and nothing else, and
    /// says how sure it was of every word; the check goes by that (`GrammarGuard.Latitude.byConfidence`).
    case reader

    /// What the names of its files begin with. Enough to put a file in its place in a list and to say
    /// what it claims to be; how far its suggestions are trusted never depends on it.
    var fileName: String {
        switch self {
        case .larger: return "writeright-gemma3-1b-gec"
        case .small: return "writeright-gemma3-270m-gec"
        case .reader: return "writeright-qwen3-0.6b-gec"
        }
    }

    func isNamed(in path: String) -> Bool {
        (path as NSString).lastPathComponent.lowercased().contains(fileName)
    }

    struct Mark: Equatable, Sendable {
        let bytes: Int64
        let samples: String
    }

    /// The files that were measured. A new training gets a new line here after it was measured; until
    /// then it is treated like any other model. `scripts/enter_model.sh` writes the lines of `reader`,
    /// here and in `wholeFile`; nothing else in the repository holds its size or a checksum of it.
    static let marks: [MeasuredModel: [Mark]] = [
        .larger: [Mark(bytes: 806_064_992, samples: "d87d55527acb23c4aa7be4ba493b8ef4d89ba1a1648f35d469f582d006e0c28e")],
        .small: [Mark(bytes: 253_119_616, samples: "bcf1badbb1ecf75f9f8f2dad0126ef33c4c3abe3dd2f7d628a28f9f4942a4f68")],
        .reader: [
        ],
    ]

    /// SHA-256 over the whole of the newest file of each: the one that is packed into WriteRight.dmg
    /// (`scripts/package_dmg.sh` takes no other) and those that are downloaded (`ModelDownloader`).
    static let wholeFile: [MeasuredModel: String] = [
        .larger: "80fc2f5aed900fa28cf31223b2054f245d59a90dace99f30e67978bd7a5b6849",
        .small: "40e934d11af44ee92b8c4033a7cfdea013cb6d8f8599a616de6b2d1f7c94fb68",
    ]

    static let sampleCount = 64
    static let sampleBytes = 64 * 1024

    /// The measured model in the file at `path`, or nil. The answer for a file is remembered as long
    /// as the file stays the same, so that only the first question reads it (4 MB, some
    /// milliseconds). `LlamaServerManager` asks that one off the main thread when it starts a model.
    public static func recognise(atPath path: String) -> MeasuredModel? { recognise(atPath: path, among: marks) }

    static func recognise(atPath path: String, among marks: [MeasuredModel: [Mark]]) -> MeasuredModel? {
        let resolved = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        guard let file = Identity(path: resolved) else { return nil }
        // Hardly any other file has the size to the byte: those are never read
        let sameSize = marks.filter { $0.value.contains { $0.bytes == file.bytes } }
        guard !sameSize.isEmpty else { return nil }
        let samples: String
        if let known = remembered.withLock({ $0[file] }) {
            samples = known
        } else {
            guard let read = sampleChecksum(ofFileAtPath: resolved, bytes: file.bytes) else { return nil }
            remembered.withLock { $0[file] = read }
            samples = read
        }
        return sameSize.first { $0.value.contains(Mark(bytes: file.bytes, samples: samples)) }?.key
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
