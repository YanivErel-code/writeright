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

    public init(
        id: String,
        displayName: String,
        filename: String,
        url: URL,
        approxSizeMB: Int,
        sizeBytes: Int64,
        sha256: String
    ) {
        self.id = id
        self.displayName = displayName
        self.filename = filename
        self.url = url
        self.approxSizeMB = approxSizeMB
        self.sizeBytes = sizeBytes
        self.sha256 = sha256
    }
}

@MainActor
public final class ModelDownloader: NSObject, ObservableObject {
    nonisolated public static let defaultLiteModel = DownloadableModelSpec(
        id: "gemma-3-1b-it-q4km",
        displayName: "Gemma 3 1B (769 MB)",
        filename: "gemma-3-1b-it-Q4_K_M.gguf",
        // Pinned to one commit of the repository, not to its moving `main` branch
        url: URL(string: "https://huggingface.co/unsloth/gemma-3-1b-it-GGUF/resolve/f0b45be0aac41bd6a100a4b5734cad5f67255bfb/gemma-3-1b-it-Q4_K_M.gguf")!,
        approxSizeMB: 769,
        sizeBytes: 806_058_272,
        sha256: "8270790f3ab69fdfe860b7b64008d9a19986d8df7e407bb018184caa08798ebd"
    )

    @Published public private(set) var isDownloading: Bool = false
    @Published public private(set) var progress: Double = 0
    @Published public private(set) var downloadedMB: Double = 0
    @Published public private(set) var totalMB: Double = 0
    @Published public private(set) var activeModelName: String = ""
    @Published public private(set) var errorMessage: String?

    private var downloadTask: URLSessionDownloadTask?
    private var continuation: CheckedContinuation<String?, Never>?
    private var targetPath: String = ""
    private var activeSpec: DownloadableModelSpec?
    private var session: URLSession!

    public override init() {
        super.init()
        let config = URLSessionConfiguration.default
        config.waitsForConnectivity = true
        self.session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }

    public func download(_ spec: DownloadableModelSpec = ModelDownloader.defaultLiteModel) async -> String? {
        let dir = AppSettings.appSupportModelsDirectory
        let fm = FileManager.default
        try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true)

        let dest = (dir as NSString).appendingPathComponent(spec.filename)
        if fm.fileExists(atPath: dest) && Self.isValidGGUF(atPath: dest) && Self.fileSize(atPath: dest) == spec.sizeBytes {
            return dest
        }

        if isDownloading {
            return nil
        }

        isDownloading = true
        progress = 0
        downloadedMB = 0
        totalMB = Double(spec.approxSizeMB)
        activeModelName = spec.displayName
        errorMessage = nil
        targetPath = dest
        activeSpec = spec

        return await withCheckedContinuation { cont in
            self.continuation = cont
            let task = self.session.downloadTask(with: spec.url)
            self.downloadTask = task
            task.resume()
        }
    }

    public func cancel() {
        downloadTask?.cancel()
        downloadTask = nil
        isDownloading = false
        if let cont = continuation {
            continuation = nil
            cont.resume(returning: nil)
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
            guard let self else { return }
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
        let (dest, spec) = DispatchQueue.main.sync { (self.targetPath, self.activeSpec) }
        let partPath = dest + ".part"

        do {
            try? fm.removeItem(atPath: partPath)
            try fm.moveItem(at: location, to: URL(fileURLWithPath: partPath))
            // Verify before the file is put where the app would load it
            let failure = spec.map { ModelDownloader.verificationFailure(ofFileAtPath: partPath, against: $0) }
                ?? "Downloaded model could not be verified."
            if let failure {
                try? fm.removeItem(atPath: partPath)
                Task { @MainActor [weak self] in
                    self?.finish(path: nil, error: failure)
                }
                return
            }
            try? fm.removeItem(atPath: dest)
            try fm.moveItem(atPath: partPath, toPath: dest)
            Task { @MainActor [weak self] in
                self?.finish(path: dest, error: nil)
            }
        } catch {
            try? fm.removeItem(atPath: partPath)
            Task { @MainActor [weak self] in
                self?.finish(path: nil, error: error.localizedDescription)
            }
        }
    }

    nonisolated public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        Task { @MainActor [weak self] in
            self?.finish(path: nil, error: error.localizedDescription)
        }
    }

    @MainActor
    private func finish(path: String?, error: String?) {
        isDownloading = false
        downloadTask = nil
        if let error {
            errorMessage = error
        } else {
            progress = 1.0
        }
        if let cont = continuation {
            continuation = nil
            cont.resume(returning: path)
        }
    }
}
