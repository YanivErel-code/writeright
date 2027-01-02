import Darwin
import Foundation

/// The file of the debug log, `~/Library/Logs/WriteRight/debug.jsonl`, and the one before it.
///
/// It holds what somebody typed. So the folder and the files can be opened by nobody else, they are left out of Time Machine, they do not
/// grow for ever, and nothing is ever written through a link: every folder on the way is opened by its name in the one before it, and one
/// that is a link is not opened. A file with the right name that is a link, or has a second name somewhere else, is taken away (the link,
/// and not what it points to) and a new one is made.
///
/// For one thread at a time. Every line is an opening, a write and a closing of its own: whoever deletes the file in the Finder gets a new
/// one with the next line.
struct DebugLogFile: Sendable {
    static let name = "debug.jsonl"
    static let olderName = "debug-older.jsonl"

    let home: String
    /// `WriteRight`; a copy of the app made for a test has a folder of its own (`AppSettings.appSupportFolderName`).
    let folderName: String
    /// With the one before it: about 10 MB.
    var largest = 5_000_000
    /// (A test puts a full disk in its place.)
    var put: @Sendable (Int32, UnsafeRawPointer, Int) -> Int = { Darwin.write($0, $1, $2) }

    struct Problem: LocalizedError, Equatable {
        let code: Int32
        var errorDescription: String? { code == ELOOP ? "a link stands in its place" : String(cString: strerror(code)) }
    }

    var folder: URL { URL(fileURLWithPath: home).appendingPathComponent("Library/Logs/\(folderName)", isDirectory: true) }
    var file: URL { folder.appendingPathComponent(Self.name) }
    var older: URL { folder.appendingPathComponent(Self.olderName) }
    var exists: Bool { [file, older].contains { FileManager.default.fileExists(atPath: $0.path) } }

    func append(_ line: Data) throws {
        guard let folder = try openFolder(makingIt: true) else { throw Problem(code: ENOENT) }
        defer { close(folder) }
        var (file, size) = try openFile(in: folder)
        defer { close(file) }
        if size > 0, size + line.count > largest {
            guard renameat(folder, Self.name, folder, Self.olderName) == 0 else { throw Problem(code: errno) }
            close(file)
            file = -1
            (file, size) = try openFile(in: folder)
        }
        var written = 0
        while written < line.count {
            let count = line.withUnsafeBytes { put(file, $0.baseAddress! + written, line.count - written) }
            if count < 0, errno == EINTR { continue }
            guard count > 0 else {
                let code = errno
                // Half a line would spoil the one behind it
                ftruncate(file, off_t(size))
                throw Problem(code: code)
            }
            written += count
        }
    }

    func remove() {
        guard let folder = try? openFolder(makingIt: false) else { return }
        defer { close(folder) }
        unlinkat(folder, Self.name, 0)
        unlinkat(folder, Self.olderName, 0)
        rmdir(self.folder.path) // stays when something else is in it
    }

    /// Nil when there is none and none is to be made.
    private func openFolder(makingIt: Bool) throws -> Int32? {
        var place = open(home, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard place >= 0 else { throw Problem(code: errno) }
        for name in ["Library", "Logs", folderName] {
            func step() -> Int32 { openat(place, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC) }
            var next = step()
            if next < 0, errno == ENOENT, makingIt {
                mkdirat(place, name, 0o700)
                next = step()
            }
            let code = errno
            close(place)
            guard next >= 0 else {
                if code == ENOENT, !makingIt { return nil }
                // (a link is no folder for `openat`)
                throw Problem(code: code == ENOTDIR ? ELOOP : code)
            }
            place = next
        }
        var about = stat()
        guard fstat(place, &about) == 0, about.st_uid == geteuid(), about.st_mode & 0o777 == 0o700 || fchmod(place, 0o700) == 0 else {
            close(place)
            throw Problem(code: EPERM)
        }
        return place
    }

    private func openFile(in folder: Int32) throws -> (file: Int32, size: Int) {
        let there = openat(folder, Self.name, O_WRONLY | O_APPEND | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        if there >= 0 {
            var about = stat()
            if fstat(there, &about) == 0, about.st_mode & S_IFMT == S_IFREG, about.st_uid == geteuid(), about.st_nlink == 1,
               about.st_mode & 0o777 == 0o600 || fchmod(there, 0o600) == 0
            {
                return (there, Int(about.st_size))
            }
            close(there)
        }
        unlinkat(folder, Self.name, 0)
        // Before there is anything in it
        leaveOutOfBackups()
        let made = openat(folder, Self.name, O_WRONLY | O_APPEND | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard made >= 0 else { throw Problem(code: errno) }
        return (made, 0)
    }

    private func leaveOutOfBackups() {
        var values = URLResourceValues(), folder = self.folder
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
    }
}
