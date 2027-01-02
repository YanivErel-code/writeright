import Foundation

/// Where the one language model is (`MeasuredModel`): inside the app, or, for a copy that came without it (Lite), in the folder it is
/// downloaded to. Nobody chooses. Any other file is passed over, whatever it is called.
///
/// Recognising a file reads 4 MB of it the first time: not on the main thread.
public struct ModelPlace: Sendable {
    /// A file that was recognised.
    public struct Model: Equatable, Sendable {
        public let path: String
        public let version: MeasuredModel
        /// False for one that was published before the newest: it goes on working until somebody downloads that.
        let isNewest: Bool
    }

    /// `Contents/Resources` of the app.
    let resources: String?
    /// WriteRight's own folder in Application Support.
    let models: String
    var marks = MeasuredModel.marks
    var earlierFiles = MeasuredModel.earlierFiles
    /// What the button Download loads. Nil while the numbers of the model are not entered: a file that cannot be checked is never downloaded.
    var download = ModelDownloader.model
    /// Only the packaged app tidies up: a tool or a test that runs outside of it leaves the person's folder alone.
    var tidiesUp = true

    public static let ofThisApp = ModelPlace(
        resources: Bundle.main.resourceURL?.path, models: AppSettings.appSupportModelsDirectory,
        tidiesUp: Bundle.main.bundleIdentifier?.hasPrefix(AppSettings.productionBundleIdentifier) ?? false
    )

    /// False for a Lite copy.
    var isFullApp: Bool { resources.map { !Self.files(in: $0).isEmpty } ?? false }

    /// The model to start: the one inside the app, and in a Lite copy the newest in its folder.
    func model() -> Model? {
        if let inside = resources.flatMap({ newest(in: $0) }) { return inside }
        return isFullApp ? nil : newest(in: models)
    }

    private func newest(in folder: String) -> Model? {
        let age = MeasuredModel.allCases.flatMap { marks[$0] ?? [] }
        let found = Self.files(in: folder).compactMap { path in MeasuredModel.file(atPath: path, among: marks).map { (path: path, file: $0) } }
        return found.max { (age.firstIndex(of: $0.file.mark) ?? 0) < (age.firstIndex(of: $1.file.mark) ?? 0) }.map {
            Model(path: $0.path, version: $0.file.model, isNewest: $0.file.mark == marks[.newest]?.last)
        }
    }

    private static func files(in folder: String) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter { $0.hasSuffix(".gguf") }.sorted()
            .map { (folder as NSString).appendingPathComponent($0) }
    }

    // MARK: - What nobody uses any more

    /// Whether the folder holds a file `clearOut` would look at.
    func mayHaveSomethingToClearOut(inUse path: String) -> Bool {
        let used = (path as NSString).lastPathComponent, isInside = (path as NSString).deletingLastPathComponent != models
        return tidiesUp && Self.files(in: models).map { ($0 as NSString).lastPathComponent }
            .contains { name in published.contains { $0.name == name } && (isInside || name != used) }
    }

    private var published: [MeasuredModel.Mark] { earlierFiles + MeasuredModel.allCases.flatMap { marks[$0] ?? [] } }

    /// Deletes the models WriteRight downloaded once and does not use any more: up to a gigabyte each. Only a file that has the name, the
    /// size and the samples of one that was published for this folder, that lies in it itself, and that is not the one in use.
    /// - Returns: the bytes that are free now.
    @discardableResult
    func clearOut(inUse path: String) -> Int64 {
        var used = stat()
        // (Without this nobody could say which one is in use)
        guard tidiesUp, stat(path, &used) == 0, let folder = Folder(models) else { return 0 }
        return Set(published.map(\.name)).sorted().reduce(0) { freed, name in
            freed + folder.delete(name) { file, handle in
                guard file.st_dev != used.st_dev || file.st_ino != used.st_ino else { return false }
                let sameSize = published.filter { $0.name == name && $0.bytes == Int64(file.st_size) }
                guard !sameSize.isEmpty, let samples = MeasuredModel.sampleChecksum(of: handle, bytes: Int64(file.st_size)) else { return false }
                return sameSize.contains { $0.samples == samples }
            }
        }
    }

    /// Deletes what a download left that broke off while it was put in its place (`ModelDownloader`), of every file but the one that is
    /// downloaded now.
    func deleteRests() {
        guard tidiesUp, let folder = Folder(models) else { return }
        for name in Set(published.map(\.name)) where name != download?.filename { _ = folder.delete(name + ".part") { _, _ in true } }
    }

    /// The folder itself, held open: what lies in it is looked at and deleted through this, so that no link leads anywhere else.
    private final class Folder {
        private let number: Int32

        /// Nil when it is not there, or when it or WriteRight's folder around it is a link.
        init?(_ path: String) {
            var around = stat()
            guard lstat((path as NSString).deletingLastPathComponent, &around) == 0, around.st_mode & S_IFMT == S_IFDIR else { return nil }
            number = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
            guard number >= 0 else { return nil }
        }

        deinit { close(number) }

        /// Deletes the file `name` if it is a file of its own, no link, and `isOurs` says so. Returns its size, or 0 when it stays.
        func delete(_ name: String, if isOurs: (_ file: stat, _ contents: FileHandle) -> Bool) -> Int64 {
            let opened = openat(number, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
            guard opened >= 0 else { return 0 }
            let handle = FileHandle(fileDescriptor: opened, closeOnDealloc: true)
            var file = stat(), now = stat()
            guard fstat(opened, &file) == 0, file.st_mode & S_IFMT == S_IFREG, isOurs(file, handle),
                  // Still the same one
                  fstatat(number, name, &now, AT_SYMLINK_NOFOLLOW) == 0, now.st_ino == file.st_ino, now.st_dev == file.st_dev,
                  unlinkat(number, name, 0) == 0
            else { return 0 }
            return Int64(file.st_size)
        }
    }
}
