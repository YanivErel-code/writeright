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
    /// The 0.6B model of version 1.3.7. It is given the text as it was typed and nothing else, and says how sure it was of
    /// every word; the check goes by that (`GrammarGuard.Latitude.byConfidence`). Nobody is offered it any more: `compactReader`
    /// has taken its place.
    case reader
    /// The 1.7B model of the same kind: it finds more, takes longer and needs much more memory.
    case largeReader
    /// The 0.6B model since version 1.3.8. Its table of words has the 48,000 entries that English needs, and not the 151,936 of
    /// the original, most of which are for other languages: the file is that much smaller, and so is what it takes of the memory.
    /// Which of this one and `largeReader` comes inside the app says `LargerModelPlan`.
    case compactReader

    /// One of those that are asked and checked alike: the text as it was typed, and how sure it was of every word. Whatever
    /// depends on how a model is asked goes by this, and not by which of them it is.
    public var isReader: Bool { self == .reader || self == .largeReader || self == .compactReader }

    /// What the names of its files begin with. Enough to put a file in its place in a list and to say
    /// what it claims to be; how far its suggestions are trusted never depends on it.
    var fileName: String {
        switch self {
        case .larger: return "writeright-gemma3-1b-gec"
        case .small: return "writeright-gemma3-270m-gec"
        case .reader: return "writeright-qwen3-0.6b-gec"
        case .largeReader: return "writeright-qwen3-1.7b-gec"
        case .compactReader: return "writeright-qwen3-0.6b-v2"
        }
    }

    /// The release of this project that holds its file for the download, which is a release of its own, without an app in it. Nil for
    /// a model that nobody is offered any more. A released file is never replaced: the next one gets a release with another name.
    /// (`scripts/enter_model.sh` reads it here, and `scripts/publish_release.sh` asks GitHub for it.)
    var release: String? {
        switch self {
        case .larger, .small, .reader: return nil
        case .largeReader: return "model-reader-1"
        case .compactReader: return "model-reader-2"
        }
    }

    /// What its server takes of the memory while somebody writes, with the file of the model in it: what Activity Monitor calls Real
    /// Memory. Settings says it beside a model that is offered, and the papers have to say the same. Empty for one that is not offered.
    var memory: String {
        switch self {
        // WITH ANOTHER FILE: its memory, here and in the papers.
        case .compactReader: return "510 MB"
        case .largeReader: return "1,340 MB"
        case .larger, .small, .reader: return ""
        }
    }

    /// How sure a reader has to be of a change. Each has a table of its own, fitted to its own answers. Nil for the models
    /// that do not say how sure they were.
    var thresholds: GrammarGuard.Thresholds? {
        switch self {
        case .reader: return .standard
        case .largeReader: return .largeReader
        case .compactReader: return .compactReader
        case .larger, .small: return nil
        }
    }

    /// How sure a reader has to be of a change that goes in without being asked. Nil for the models nothing was fitted for: their
    /// suggestions stay suggestions.
    public var sureFixes: SureFixes? {
        switch self {
        // WITH ANOTHER FILE: fit the table again, as SureFixes.swift says.
        case .largeReader: return .largeReader
        case .compactReader: return .compactReader
        case .reader, .larger, .small: return nil
        }
    }

    /// How it is asked about single words, and from which lead on it is believed: each has margins of its own. Nil for
    /// the one that was never measured for it.
    var wordAsking: WordAsking? {
        switch self {
        case .reader: return .inReply
        case .largeReader: return .inReplyOfTheLargeReader
        case .compactReader: return .inReplyOfTheCompactReader
        case .small: return .plain
        case .larger: return nil
        }
    }

    func isNamed(in path: String) -> Bool {
        (path as NSString).lastPathComponent.lowercased().contains(fileName)
    }

    /// The model the file at `path` claims to be.
    static func named(in path: String) -> MeasuredModel? { allCases.first { $0.isNamed(in: path) } }

    struct Mark: Equatable, Sendable {
        let bytes: Int64
        let samples: String
    }

    /// The files that were measured. A new training gets a new line here after it was measured; until
    /// then it is treated like any other model. `scripts/enter_model.sh` writes the lines of the readers,
    /// here and in `wholeFile`; nothing else in the repository holds their sizes or a checksum of them.
    static let marks: [MeasuredModel: [Mark]] = [
        .larger: [Mark(bytes: 806_064_992, samples: "d87d55527acb23c4aa7be4ba493b8ef4d89ba1a1648f35d469f582d006e0c28e")],
        .small: [Mark(bytes: 253_119_616, samples: "bcf1badbb1ecf75f9f8f2dad0126ef33c4c3abe3dd2f7d628a28f9f4942a4f68")],
        .reader: [
            Mark(bytes: 396_706_464, samples: "ce1558c2294b9032e956ced73fa0efc91399b38059a28715d2939d35d217d078"),
        ],
        .largeReader: [
            Mark(bytes: 1_107_410_592, samples: "87ae3ca9abca67700ed4361d94ab62d9ff05ccfaa65b74a1b9e51c0b9e47c9c0"),
        ],
        .compactReader: [
            Mark(bytes: 277_922_944, samples: "d1e38a0cc61ffa3dcd48d3f17bb49b4a0ec558e592313a38b7b9ed9dbcc989d1"),
        ],
    ]

    /// SHA-256 over the whole of the newest file of each: the one that is packed into WriteRight.dmg
    /// (`scripts/package_dmg.sh` takes no other) and those that are downloaded (`ModelDownloader`).
    static let wholeFile: [MeasuredModel: String] = [
        .larger: "80fc2f5aed900fa28cf31223b2054f245d59a90dace99f30e67978bd7a5b6849",
        .small: "40e934d11af44ee92b8c4033a7cfdea013cb6d8f8599a616de6b2d1f7c94fb68",
        .largeReader: "cf483bbe0b17daf937654164fe9c4863a0ad3732e8797371dd122aab0950317b",
        .reader: "86c91aeb96540500a9268923b9a529c1ef9b28372119b47c4b62c60510276bdd",
        .compactReader: "217207d3e2ad3f91b14489f834d5531c7a2be62a525fa7dec1d9983e1fbc56c5",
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
