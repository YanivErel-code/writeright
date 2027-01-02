import XCTest
@testable import WriteRightCore

/// A folder with a stand-in for the model's server in it, which takes the same arguments, and with the two places a model is looked
/// for. No model is loaded.
@MainActor
final class StandInServer {
    /// What it does when it is started for the graphics processor, or for the main one.
    enum Behaviour: String {
        case serves
        /// Prints a line and ends, as llama-server does when it cannot use the graphics processor.
        case fails
        /// Stays alive and never listens.
        case hangs
        /// Listens after a second and a half.
        case slow
        /// Says that it is ready, and has no answer to any question.
        case answersNothing
    }

    private static let perl = "/usr/bin/perl"

    private static func program(graphics: Behaviour, main: Behaviour, log: String) -> String {
        """
        #!\(perl)
        use strict;
        use IO::Socket::INET;
        open(my $log, '>>', '\(log)') or exit 4;
        print $log join(' ', 'metal=' . ($ENV{GGML_METAL_DEVICES} // 'unset'), @ARGV), "\\n";
        close $log;
        my $what = (join(' ', @ARGV) =~ /--device none/) ? '\(main.rawValue)' : '\(graphics.rawValue)';
        if ($what eq 'fails') { print STDERR "stand-in: no command queue\\n"; exit 1; }
        if ($what eq 'hangs') { sleep 60; exit 5; }
        select(undef, undef, undef, 1.5) if $what eq 'slow';
        my $port = 0;
        for my $i (0 .. $#ARGV - 1) { $port = $ARGV[$i + 1] if $ARGV[$i] eq '--port'; }
        my $server = IO::Socket::INET->new(LocalAddr => '127.0.0.1', LocalPort => $port, Listen => 5, ReuseAddr => 1) or exit 3;
        while (my $client = $server->accept) {
            my $first = <$client>;
            if (defined($first) && open(my $asked, '>>', '\(log).asked')) { print $asked $first; close $asked; }
            while (defined(my $line = <$client>)) { last if $line =~ /^\\r?\\n$/; }
            my $status = ($what eq 'answersNothing' && $first !~ m{/health}) ? '500 Internal Server Error' : '200 OK';
            my $body = '{"status":"ok"}';
            print $client "HTTP/1.1 $status\\r\\nContent-Type: application/json\\r\\nContent-Length: " . length($body) . "\\r\\nConnection: close\\r\\n\\r\\n" . $body;
            close $client;
        }

        """
    }

    let folder: String
    /// `Contents/Resources` of the app, and WriteRight's own folder in Application Support.
    let resources: String, models: String
    private let binary: String, log: String
    private(set) var manager: LlamaServerManager!

    /// The versions of the model that exist for this test, the oldest first, and the files of earlier models: a few bytes each, with marks of their own.
    private(set) var versions: [MeasuredModel.Mark] = []
    /// The models before it that are still known, each with its one file.
    private(set) var before: [MeasuredModel: [MeasuredModel.Mark]] = [:]
    private(set) var earlier: [MeasuredModel.Mark] = []
    /// What is in the newest version.
    private var newestContents = StandInServer.contents(StandInServer.now)

    init(_ test: XCTestCase, graphics: Behaviour = .serves, main: Behaviour = .serves) throws {
        try XCTSkipUnless(FileManager.default.isExecutableFile(atPath: Self.perl), "The stand-in server needs \(Self.perl)")
        folder = (NSTemporaryDirectory() as NSString).appendingPathComponent("writeright-start-test-\(UUID().uuidString)")
        binary = folder + "/stand-in-server"
        log = folder + "/starts.txt"
        resources = folder + "/WriteRight.app/Contents/Resources"
        models = folder + "/WriteRight/models"
        for path in [resources, models] { try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true) }
        test.addTeardownBlock { @MainActor [folder] in
            self.manager?.stop()
            try? FileManager.default.removeItem(atPath: folder)
        }
        try Self.program(graphics: graphics, main: main, log: log).write(toFile: binary, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: binary)
        versions = [try mark(Self.now)]
        for model in MeasuredModel.allCases where model != .newest { before[model] = [try mark(model.filename)] }
        earlier = try MeasuredModel.earlierFiles.map { try mark($0.name) }
    }

    static let now = MeasuredModel.newest.filename

    /// What is in the file that was published under this name.
    nonisolated static func contents(_ name: String) -> Data { Data("GGUF, which stands for \(name)".utf8) }

    private func mark(_ name: String, _ contents: Data? = nil) throws -> MeasuredModel.Mark {
        let path = folder + "/published-\(name)", data = contents ?? Self.contents(name)
        try data.write(to: URL(fileURLWithPath: path))
        defer { try? FileManager.default.removeItem(atPath: path) }
        let bytes = Int64(data.count)
        return MeasuredModel.Mark(name: name, bytes: bytes, samples: try XCTUnwrap(MeasuredModel.sampleChecksum(ofFileAtPath: path, bytes: bytes)))
    }

    /// From now on there is another version after the ones before.
    func publish(_ name: String, contents: Data? = nil) throws {
        newestContents = contents ?? Self.contents(name)
        versions.append(try mark(name, newestContents))
    }

    @discardableResult
    func put(_ name: String, in folder: String, contents: Data? = nil) throws -> String {
        let path = folder + "/" + name
        try (contents ?? Self.contents(name)).write(to: URL(fileURLWithPath: path))
        return path
    }

    func has(_ name: String) -> Bool { FileManager.default.fileExists(atPath: models + "/" + name) }

    func place(download: DownloadableModelSpec? = nil, tidiesUp: Bool = true) -> ModelPlace {
        ModelPlace(resources: resources, models: models, marks: before.merging([.newest: versions]) { $1 }, earlierFiles: earlier, download: download, tidiesUp: tidiesUp)
    }

    /// The newest version as a download, from a file on this Mac.
    func download(contents: Data? = nil) throws -> DownloadableModelSpec {
        let newest = try XCTUnwrap(versions.last), server = folder + "/release-\(newest.name)"
        try (contents ?? newestContents).write(to: URL(fileURLWithPath: server))
        let right = folder + "/right-\(newest.name)"
        try newestContents.write(to: URL(fileURLWithPath: right))
        return DownloadableModelSpec(
            displayName: MeasuredModel.newest.name, filename: newest.name, url: URL(fileURLWithPath: server), approxSizeMB: 265,
            sizeBytes: newest.bytes, sha256: try XCTUnwrap(ModelDownloader.sha256Hex(ofFileAtPath: right))
        )
    }

    @discardableResult
    func makeManager(download: DownloadableModelSpec? = nil, startTimeLimit: TimeInterval = 20, slowStartAfter: TimeInterval = 10) throws -> LlamaServerManager {
        manager?.stop()
        manager = LlamaServerManager(
            // A port the system picks: never the app's own
            port: try XCTUnwrap(LlamaServerManager.availableLoopbackPort(preferred: 0)), place: place(download: download),
            binaryPath: binary, stateDirectory: folder + "/state", startTimeLimit: startTimeLimit, slowStartAfter: slowStartAfter
        )
        return manager
    }

    // MARK: - What it was told

    private func lines(_ path: String) -> [String] {
        ((try? String(contentsOfFile: path, encoding: .utf8)) ?? "").split(whereSeparator: \.isNewline).map(String.init)
    }

    /// The setting for the graphics processor and the argument list of every start so far.
    var starts: [String] { lines(log) }

    /// The files that were started so far.
    var started: [String] {
        starts.compactMap { start in start.range(of: #"(?<=-m ).*?\.gguf(?= )"#, options: .regularExpression).map { String(start[$0]) } }
    }

    /// What it was asked so far, but for the health checks.
    var asked: [String] { lines(log + ".asked").filter { !$0.contains("/health") } }

    func assertUses(_ path: String, _ message: String = "", line: UInt = #line) {
        XCTAssertTrue(manager.isServing, "\(manager.state) " + message, line: line)
        XCTAssertEqual(started.last, path, "started " + message, line: line)
        XCTAssertEqual(manager.modelPath, path, "in use " + message, line: line)
        XCTAssertEqual(manager.state, .ready(modelName: MeasuredModel.newest.name), message, line: line)
    }
}
