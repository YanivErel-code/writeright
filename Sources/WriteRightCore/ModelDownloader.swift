import Foundation
import Combine
import CryptoKit

public struct DownloadableModelSpec: Equatable, Identifiable, Sendable {
    public let id: String
    public let displayName: String
    public let filename: String
    public let url: URL
    public let approxSizeMB: Int
    /// Exact size and SHA-256 of the one file this build accepts. The model is parsed by native code
    /// running as the user, so "whatever the URL serves today" is not good enough.
    public let sizeBytes: Int64
    public let sha256: String
    /// Whose work it is and under which terms, in one sentence.
    public let terms: String

    public init(
        id: String,
        displayName: String,
        filename: String,
        url: URL,
        approxSizeMB: Int,
        sizeBytes: Int64,
        sha256: String,
        terms: String = ""
    ) {
        self.id = id
        self.displayName = displayName
        self.filename = filename
        self.url = url
        self.approxSizeMB = approxSizeMB
        self.sizeBytes = sizeBytes
        self.sha256 = sha256
        self.terms = terms
    }

    /// Where it comes from, for somebody who is about to download it.
    public var source: String {
        "\(approxSizeMB) MB from \(url.host ?? "github.com"), checked before it is installed. \(terms)"
    }
}

@MainActor
public final class ModelDownloader: NSObject, ObservableObject {
    /// The larger of the two earlier models (`MeasuredModel.larger`): what a Lite copy started with up to 1.3.6, and what
    /// the full app offered in Settings. Downloaded only while the numbers of its successor are missing (`LargerModelPlan`).
    nonisolated public static let largerModel = DownloadableModelSpec(
        id: "writeright-gemma3-1b-gec-1",
        displayName: "WriteRight Gemma 3 1B (769 MB)",
        filename: "writeright-gemma3-1b-gec-Q4_K_M.gguf",
        // A release of its own, which holds this one file: not "latest", which moves with every version
        url: URL(string: "https://github.com/YanivErel-code/writeright/releases/download/model-1b-1/writeright-gemma3-1b-gec-Q4_K_M.gguf")!,
        approxSizeMB: 769,
        sizeBytes: 806_064_992,
        sha256: "80fc2f5aed900fa28cf31223b2054f245d59a90dace99f30e67978bd7a5b6849",
        terms: "It is a version of Google's Gemma trained for WriteRight, provided under the Gemma Terms of Use (gemma.ai/resources/terms)."
    )

    /// One of the models that say how sure they were (`MeasuredModel.isReader`), as a download: the one inside the full
    /// app for a Lite copy, and the other one for whoever wants it. Nil until its numbers are entered
    /// (`scripts/enter_model.sh`), and for one that is not offered any more.
    nonisolated public static func readerModel(_ reader: MeasuredModel) -> DownloadableModelSpec? {
        readerModel(reader, entered: MeasuredModel.marks[reader] ?? [], sha256: MeasuredModel.wholeFile[reader])
    }

    /// Of the files that were entered the newest: the release holds that one, and `wholeFile` its checksum. The ones before it
    /// are only recognised.
    nonisolated static func readerModel(_ reader: MeasuredModel, entered: [MeasuredModel.Mark], sha256: String?) -> DownloadableModelSpec? {
        guard reader.isReader, let release = reader.release, let mark = entered.last, let sha256 else { return nil }
        let megabytes = megabytes(mark.bytes), filename = readerFilename(reader)
        return DownloadableModelSpec(
            id: reader.fileName + "-1",
            displayName: "\(readerName(reader)) (\(megabytes) MB)",
            filename: filename,
            url: URL(string: "https://github.com/YanivErel-code/writeright/releases/download/\(release)/\(filename)")!,
            approxSizeMB: megabytes,
            sizeBytes: mark.bytes,
            sha256: sha256,
            terms: "It is a version of Qwen3 by Alibaba Cloud trained for WriteRight, provided under the Apache License 2.0 (apache.org/licenses/LICENSE-2.0)."
        )
    }

    nonisolated static func readerName(_ reader: MeasuredModel) -> String { "WriteRight Qwen3 " + (reader == .largeReader ? "1.7B" : "0.6B") }
    /// (The names of the first two say how the numbers in them are kept. The next file of one model may keep them in another way.)
    nonisolated static func readerFilename(_ reader: MeasuredModel) -> String {
        reader.fileName + (reader == .compactReader ? "" : "-Q4_K_M") + ".gguf"
    }

    /// What the list in Settings calls it: two models have the same name there, and the older one of them says so.
    nonisolated static func readerNameInTheList(_ reader: MeasuredModel) -> String {
        if let spec = readerModel(reader) { return spec.displayName }
        guard reader.release == nil, let mark = MeasuredModel.marks[reader]?.last else { return readerName(reader) }
        return "\(readerName(reader)), version 1.3.7 (\(megabytes(mark.bytes)) MB)"
    }

    nonisolated private static func megabytes(_ bytes: Int64) -> Int { Int((Double(bytes) / 1_048_576).rounded()) }

    @Published public private(set) var isDownloading: Bool = false
    @Published public private(set) var progress: Double = 0
    @Published public private(set) var downloadedMB: Double = 0
    @Published public private(set) var totalMB: Double = 0
    @Published public private(set) var activeModelName: String = ""
    @Published public private(set) var errorMessage: String?
    /// True while the download cannot start or continue because the Mac is offline. Without this
    /// the progress bar just sits at zero and the app looks broken.
    @Published public private(set) var isWaitingForNetwork: Bool = false

    private var downloadTask: URLSessionDownloadTask?
    /// Everyone waiting for the running download: a second request for the same file joins it
    /// instead of failing or starting another one.
    private var continuations: [CheckedContinuation<String?, Never>] = []
    private var targetPath: String = ""
    private var activeSpec: DownloadableModelSpec?
    private var session: URLSession!
    private let modelsDirectory: String

    public init(modelsDirectory: String = AppSettings.appSupportModelsDirectory) {
        self.modelsDirectory = modelsDirectory
        super.init()
        let config = URLSessionConfiguration.default
        config.waitsForConnectivity = true
        self.session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }

    /// The running download, for tests.
    var currentTask: URLSessionTask? { downloadTask }

    /// One line for the status header.
    public var statusLine: String {
        Self.statusLine(
            modelName: activeModelName,
            downloadedMB: downloadedMB,
            totalMB: totalMB,
            isWaitingForNetwork: isWaitingForNetwork
        )
    }

    /// "WriteRight Gemma 3 1B (769 MB)" as "WriteRight Gemma 3 1B": a status line gives the size itself, or leaves it out.
    nonisolated public static func nameWithoutSize(_ modelName: String) -> String {
        if modelName.hasSuffix(")"), let open = modelName.range(of: " (", options: .backwards) {
            return String(modelName[..<open.lowerBound])
        }
        return modelName
    }

    /// The line before the first figures arrive, and where no figures are shown (the menu).
    nonisolated public static func startingLine(modelName: String) -> String {
        "Downloading \(nameWithoutSize(modelName))…"
    }

    /// The model's name is shown without its size in brackets, because the line gives the size.
    nonisolated public static func statusLine(
        modelName: String,
        downloadedMB: Double,
        totalMB: Double,
        isWaitingForNetwork: Bool
    ) -> String {
        let name = nameWithoutSize(modelName)
        if isWaitingForNetwork {
            return "Waiting for a network connection to download \(name)…"
        }
        return "Downloading \(name): \(Int(downloadedMB)) of \(Int(totalMB)) MB"
    }

    public func download(_ spec: DownloadableModelSpec) async -> String? {
        let dir = modelsDirectory
        let fm = FileManager.default
        try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true)

        let dest = (dir as NSString).appendingPathComponent(spec.filename)
        if fm.fileExists(atPath: dest) && Self.isValidGGUF(atPath: dest) && Self.fileSize(atPath: dest) == spec.sizeBytes {
            return dest
        }

        if isDownloading {
            // The same file is already on its way: wait for that download.
            guard activeSpec == spec else { return nil }
            return await withCheckedContinuation { cont in
                self.continuations.append(cont)
            }
        }

        isDownloading = true
        isWaitingForNetwork = false
        progress = 0
        downloadedMB = 0
        totalMB = Double(spec.approxSizeMB)
        activeModelName = spec.displayName
        errorMessage = nil
        targetPath = dest
        activeSpec = spec

        return await withCheckedContinuation { cont in
            self.continuations.append(cont)
            let task = self.session.downloadTask(with: spec.url)
            self.downloadTask = task
            task.resume()
        }
    }

    public func cancel() {
        // Forget the task first: what it still reports while being cancelled is then ignored.
        let task = downloadTask
        downloadTask = nil
        task?.cancel()
        isDownloading = false
        isWaitingForNetwork = false
        resumeWaiters(with: nil)
    }

    private func resumeWaiters(with path: String?) {
        let waiting = continuations
        continuations = []
        for cont in waiting {
            cont.resume(returning: path)
        }
    }

    nonisolated public static func fileSize(atPath path: String) -> Int64? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: path)
        return (attributes?[.size] as? NSNumber)?.int64Value
    }

    /// SHA-256 of a file as lowercase hex, read in chunks so a large model is never held in memory.
    nonisolated public static func sha256Hex(ofFileAtPath path: String) -> String? {
        guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = handle.readData(ofLength: 4 * 1024 * 1024)
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Nil when the file is exactly the expected model; otherwise the reason it was rejected.
    nonisolated public static func verificationFailure(ofFileAtPath path: String, against spec: DownloadableModelSpec) -> String? {
        guard isValidGGUF(atPath: path) else {
            return "Downloaded file is not a GGUF model."
        }
        guard fileSize(atPath: path) == spec.sizeBytes else {
            return "Downloaded model has the wrong size. It was not installed."
        }
        guard sha256Hex(ofFileAtPath: path) == spec.sha256.lowercased() else {
            return "Downloaded model does not match the expected checksum. It was not installed."
        }
        return nil
    }

    nonisolated public static func isValidGGUF(atPath path: String) -> Bool {
        guard let handle = FileHandle(forReadingAtPath: path) else { return false }
        defer { try? handle.close() }
        let header = handle.readData(ofLength: 4)
        return header == Data("GGUF".utf8)
    }
}

extension ModelDownloader: URLSessionDownloadDelegate {
    nonisolated public func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let writtenMB = Double(totalBytesWritten) / 1_048_576.0
        let expectedMB = totalBytesExpectedToWrite > 0 ? Double(totalBytesExpectedToWrite) / 1_048_576.0 : 0
        let pct = totalBytesExpectedToWrite > 0
            ? min(1.0, max(0.0, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)))
            : 0
        Task { @MainActor [weak self] in
            guard let self, downloadTask === self.downloadTask else { return }
            self.isWaitingForNetwork = false
            self.downloadedMB = writtenMB
            if expectedMB > 0 {
                self.totalMB = expectedMB
                self.progress = pct
            }
        }
    }

    nonisolated public func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        let fm = FileManager.default
        // A download that was cancelled, or replaced by a newer one, must not install anything.
        let (isCurrent, dest, spec) = DispatchQueue.main.sync {
            (downloadTask === self.downloadTask, self.targetPath, self.activeSpec)
        }
        guard isCurrent else { return }
        let partPath = dest + ".part"

        do {
            try? fm.removeItem(atPath: partPath)
            try fm.moveItem(at: location, to: URL(fileURLWithPath: partPath))
            // Verify before the file is put where the app would load it
            let failure = ModelDownloader.refusal(downloadTask.response)
                ?? spec.map { ModelDownloader.verificationFailure(ofFileAtPath: partPath, against: $0) }
                ?? "Downloaded model could not be verified."
            if let failure {
                try? fm.removeItem(atPath: partPath)
                Task { @MainActor [weak self] in
                    self?.finish(downloadTask, path: nil, error: failure)
                }
                return
            }
            try? fm.removeItem(atPath: dest)
            try fm.moveItem(atPath: partPath, toPath: dest)
            Task { @MainActor [weak self] in
                self?.finish(downloadTask, path: dest, error: nil)
            }
        } catch {
            try? fm.removeItem(atPath: partPath)
            Task { @MainActor [weak self] in
                self?.finish(downloadTask, path: nil, error: error.localizedDescription)
            }
        }
    }

    nonisolated public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        Task { @MainActor [weak self] in
            self?.finish(task, path: nil, error: error.localizedDescription)
        }
    }

    /// Called by the system instead of failing when there is no connection (`waitsForConnectivity`).
    nonisolated public func urlSession(_ session: URLSession, taskIsWaitingForConnectivity task: URLSessionTask) {
        Task { @MainActor [weak self] in
            guard let self, task === self.downloadTask else { return }
            self.isWaitingForNetwork = true
        }
    }

    /// What came is a page that says no, and not the file.
    nonisolated static func refusal(_ response: URLResponse?) -> String? {
        guard let status = (response as? HTTPURLResponse)?.statusCode, !(200..<300).contains(status) else { return nil }
        return "The server does not have the file at the moment (answer \(status)). Try again later."
    }

    @MainActor
    private func finish(_ task: URLSessionTask, path: String?, error: String?) {
        // Reports from a task that was cancelled or replaced are not about the current download.
        guard task === downloadTask else { return }
        isDownloading = false
        isWaitingForNetwork = false
        downloadTask = nil
        if let error {
            errorMessage = error
        } else {
            progress = 1.0
        }
        resumeWaiters(with: path)
    }
}
