import Foundation
import Combine

public struct DownloadableModelSpec: Equatable, Identifiable, Sendable {
    public let id: String
    public let displayName: String
    public let filename: String
    public let url: URL
    public let approxSizeMB: Int

    public init(id: String, displayName: String, filename: String, url: URL, approxSizeMB: Int) {
        self.id = id
        self.displayName = displayName
        self.filename = filename
        self.url = url
        self.approxSizeMB = approxSizeMB
    }
}

@MainActor
public final class ModelDownloader: NSObject, ObservableObject {
    nonisolated public static let defaultLiteModel = DownloadableModelSpec(
        id: "gemma-3-1b-it-q4km",
        displayName: "Gemma 3 1B (769 MB)",
        filename: "gemma-3-1b-it-Q4_K_M.gguf",
        url: URL(string: "https://huggingface.co/unsloth/gemma-3-1b-it-GGUF/resolve/main/gemma-3-1b-it-Q4_K_M.gguf")!,
        approxSizeMB: 769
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
        if fm.fileExists(atPath: dest) && Self.isValidGGUF(atPath: dest) {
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
        let dest = DispatchQueue.main.sync { self.targetPath }
        let partPath = dest + ".part"

        do {
            try? fm.removeItem(atPath: partPath)
            try fm.moveItem(at: location, to: URL(fileURLWithPath: partPath))
            guard ModelDownloader.isValidGGUF(atPath: partPath) else {
                try? fm.removeItem(atPath: partPath)
                Task { @MainActor [weak self] in
                    self?.finish(path: nil, error: "Downloaded file failed GGUF header validation.")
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
