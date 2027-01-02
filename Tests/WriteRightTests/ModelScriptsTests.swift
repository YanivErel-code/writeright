import XCTest
@testable import WriteRightCore

/// The scripts about the model: `enter_model.sh`, and the parts of `package_dmg.sh` and `publish_release.sh` that ask it.
/// They run on a copy of the source file, with made-up models.
final class ModelScriptsTests: XCTestCase {
    private var folder = ""

    override func setUpWithError() throws {
        folder = NSTemporaryDirectory() + "writeright-scripts-\(UUID().uuidString)"
        addTeardownBlock { [folder] in try? FileManager.default.removeItem(atPath: folder) }
    }

    /// The script and a copy of the source file it reads and writes. The newest model is not entered in it, and the ones before are.
    private struct ScriptsFolder {
        let path: String
        var marks: String { path + "/Sources/WriteRightCore/MeasuredModel.swift" }

        init(_ folder: String) throws {
            try XCTSkipUnless(FileManager.default.isExecutableFile(atPath: "/usr/bin/python3"), "The script needs python3")
            path = folder
            for part in ["/Sources/WriteRightCore", "/scripts", "/bin"] {
                try FileManager.default.createDirectory(atPath: path + part, withIntermediateDirectories: true)
            }
            let script = path + "/scripts/enter_model.sh"
            try RepositoryFiles.text(of: "scripts/enter_model.sh").write(toFile: script, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script)
            try RepositoryFiles.text(of: "Sources/WriteRightCore/MeasuredModel.swift")
                .replacingOccurrences(of: #"(?m)^            Mark\(name: "\#(MeasuredModel.newest.filename)".*\n"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"(?m)^        \.\#(MeasuredModel.newest): "[0-9a-f]{64}",\n"#, with: "", options: .regularExpression)
                .write(toFile: marks, atomically: true, encoding: .utf8)
        }

        /// The file that comes next gets a name and a release of its own.
        func call(_ name: String, in release: String) throws {
            var source = try String(contentsOfFile: marks, encoding: .utf8)
            for (old, new) in [(MeasuredModel.newest.filename, name), (MeasuredModel.newest.release, release)] {
                let line = "        case .\(MeasuredModel.newest): return \"\(old)\"\n"
                XCTAssertTrue(source.contains(line), line)
                source = source.replacingOccurrences(of: line, with: "        case .\(MeasuredModel.newest): return \"\(new)\"\n")
            }
            try source.write(toFile: marks, atomically: true, encoding: .utf8)
        }

        /// A made-up file with a header as the real ones have, its table of `words` among the values, and one tensor of `bytes` (the
        /// last one to three of them belong to nothing).
        func file(_ name: String, architecture: String = "qwen3", layers: UInt32 = 28, width: UInt32 = 1024, words: Int = 2, bytes: Int) throws -> String {
            func littleEndian(_ value: some FixedWidthInteger) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
            func text(_ text: String) -> Data { littleEndian(UInt64(text.utf8.count)) + Data(text.utf8) }
            func number(_ key: String, _ value: UInt32) -> Data { text("\(architecture).\(key)") + littleEndian(UInt32(4)) + littleEndian(value) }
            var data = Data("GGUF".utf8) + littleEndian(UInt32(3)) + littleEndian(UInt64(1)) + littleEndian(UInt64(4))
            data += text("general.architecture") + littleEndian(UInt32(8)) + text(architecture)
            data += text("tokenizer.ggml.tokens") + littleEndian(UInt32(9)) + littleEndian(UInt32(8)) + littleEndian(UInt64(words))
            let word = text("the")
            for _ in 0..<words { data += word }
            data += number("block_count", layers) + number("embedding_length", width)
            data += text("output_norm.weight") + littleEndian(UInt32(1)) + littleEndian(UInt64(bytes / 4)) + littleEndian(UInt32(0)) + littleEndian(UInt64(0))
            data += Data(count: (32 - data.count % 32) % 32)
            data += Data((0..<bytes).map { UInt8(truncatingIfNeeded: $0 &* 31 ^ $0 >> 9) })
            try data.write(to: URL(fileURLWithPath: path + "/" + name))
            return path + "/" + name
        }

        func enter(_ arguments: String...) throws -> (status: Int32, output: String) { try run([path + "/scripts/enter_model.sh"] + arguments) }

        /// Lines of another script: from each that begins with the first of a pair up to the one that begins with the second.
        func run(_ parts: [(from: String, to: String)], of script: String, before: String = "", then: String) throws -> (status: Int32, output: String) {
            let text = "\n" + (try RepositoryFiles.text(of: script))
            let lines = try parts.map { part in
                let rest = text[try XCTUnwrap(text.range(of: "\n" + part.from), part.from).lowerBound...]
                return rest[..<(try XCTUnwrap(rest.range(of: "\n" + part.to), part.to)).lowerBound]
            }
            return try run(["-c", "set -euo pipefail\nROOT_DIR='\(path)'\nREPO=test\n\(before)\n\(lines.joined(separator: "\n"))\n\(then)"])
        }

        private func run(_ arguments: [String]) throws -> (status: Int32, output: String) {
            let process = Process(), pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/bin/bash")
            process.arguments = arguments
            process.environment = ["PATH": path + "/bin:/usr/bin:/bin", "HOME": path]
            process.standardOutput = pipe
            process.standardError = pipe
            try process.run()
            let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            process.waitUntilExit()
            return (process.terminationStatus, output.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    /// It counts as the app does, and what it writes is what packaging asks it for. A version that was published stays known.
    ///
    /// Fails without: `--add` keeping the line of the version before, with its own name.
    func testTheScriptEntersWhatTheAppCounts() throws {
        let scripts = try ScriptsFolder(folder), name = MeasuredModel.newest.filename
        func written() throws -> String { try String(contentsOfFile: scripts.marks, encoding: .utf8) }
        func sha256(_ path: String) throws -> String { try XCTUnwrap(ModelDownloader.sha256Hex(ofFileAtPath: path)) }
        func mark(_ path: String, _ name: String) throws -> String {
            let bytes = try XCTUnwrap(ModelDownloader.fileSize(atPath: path))
            let samples = try XCTUnwrap(MeasuredModel.sampleChecksum(ofFileAtPath: path, bytes: bytes))
            let digits = String(String(bytes).reversed()).enumerated().map { ($0.offset > 0 && $0.offset % 3 == 0 ? "_" : "") + String($0.element) }
            return "            Mark(name: \"\(name)\", bytes: \(String(digits.joined().reversed())), samples: \"\(samples)\"),\n"
        }
        func whole(_ path: String) throws -> String { "        .\(MeasuredModel.newest): \"\(try sha256(path))\",\n" }

        let first = try scripts.file("a.gguf", bytes: 5_000_011), second = try scripts.file("b.gguf", bytes: 70_001)
        XCTAssertNotEqual(try scripts.enter("--checksum").status, 0, "packaging stops here")
        let before = try written()
        XCTAssertEqual(try scripts.enter("--print", first).status, 0)
        XCTAssertEqual(try written(), before)
        XCTAssertEqual(try scripts.enter(first).status, 0)
        XCTAssertTrue(try written().contains("        .\(MeasuredModel.newest): [\n" + mark(first, name) + "        ],\n"))
        XCTAssertTrue(try written().contains(try whole(first)))
        XCTAssertEqual(try scripts.enter("--checksum").output, try sha256(first))
        // The models before it stay as they are
        for model in MeasuredModel.allCases where model != .newest {
            let mark = try XCTUnwrap(MeasuredModel.marks[model]?.last)
            XCTAssertTrue(try written().contains("samples: \"\(mark.samples)\""), "\(model)")
            XCTAssertTrue(try written().contains("        .\(model): \"\(try XCTUnwrap(MeasuredModel.wholeFile[model]))\",\n"), "\(model)")
        }

        // A second one never takes its place by accident, and not under the name of the first, which somebody may have
        let once = try written()
        for arguments in [[second], ["--add", second]] {
            XCTAssertNotEqual(try arguments.count == 1 ? scripts.enter(second).status : scripts.enter("--add", second).status, 0)
            XCTAssertEqual(try written(), once)
        }
        try scripts.call("the-next-one.gguf", in: "model-reader-4")
        XCTAssertNotEqual(try scripts.enter("--download").status, 0, "the numbers of the first, and the name of the next")
        XCTAssertEqual(try scripts.enter("--add", second).status, 0)
        XCTAssertTrue(try written().contains("        .\(MeasuredModel.newest): [\n" + mark(first, name) + mark(second, "the-next-one.gguf") + "        ],\n"))
        XCTAssertTrue(try written().contains(try whole(second)))
        XCTAssertFalse(try written().contains(try whole(first)))
        XCTAssertEqual(try scripts.enter("--download").output, "the-next-one.gguf \(try XCTUnwrap(ModelDownloader.fileSize(atPath: second))) \(try sha256(second)) model-reader-4")
        XCTAssertEqual(try scripts.enter("--replace", second).status, 0)
        XCTAssertTrue(try written().contains("        .\(MeasuredModel.newest): [\n" + mark(second, "the-next-one.gguf") + "        ],\n"))
    }

    /// Nothing that is another model, whatever it is called: the app would ask it in the wrong way, with limits that are not its own. The
    /// first version of this one has the whole table of words.
    ///
    /// Fails without: the looks at the kind, the size and the table.
    func testAnotherModelIsNotEntered() throws {
        let scripts = try ScriptsFolder(folder), name = MeasuredModel.newest.filename
        for (file, says) in [
            (try scripts.file(name, architecture: "gemma3", bytes: 9_000), "no Qwen3"), (try scripts.file("moe.gguf", architecture: "qwen3moe", bytes: 9_000), "no Qwen3"),
            (try scripts.file("1.7b.gguf", width: 2048, bytes: 9_000), "another size"), (try scripts.file("layers.gguf", layers: 36, bytes: 9_000), "another size"),
            (try scripts.file("whole-table.gguf", words: 151_936, bytes: 9_000), "the whole table of words"),
        ] {
            let answer = try scripts.enter("--print", file)
            XCTAssertNotEqual(answer.status, 0, file)
            XCTAssertTrue(answer.output.contains(says), answer.output)
        }
        let answer = try scripts.enter("--print", try scripts.file("right.gguf", words: 48_000, bytes: 9_000))
        XCTAssertEqual(answer.status, 0, answer.output)
        XCTAssertTrue(answer.output.contains("to be published as \(name) in the release \(MeasuredModel.newest.release)\n"), answer.output)
    }

    /// A large file that is still being copied, or whose copy broke off. Its header is there, and the app and the two other
    /// scripts would take it for the model from then on.
    ///
    /// Fails without: the look at where the last tensor ends.
    func testAPartOfAModelIsNotEntered() throws {
        let scripts = try ScriptsFolder(folder), before = try String(contentsOfFile: scripts.marks, encoding: .utf8)
        let whole = try scripts.file("whole.gguf", bytes: 400_000), data = try Data(contentsOf: URL(fileURLWithPath: whole))
        for (name, length, says) in [("half", data.count / 2, "only a part"), ("almost", data.count - 1, "only a part"), ("header", 60, "no whole GGUF")] {
            let part = scripts.path + "/\(name).gguf"
            try data.prefix(length).write(to: URL(fileURLWithPath: part))
            let answer = try scripts.enter(part)
            XCTAssertNotEqual(answer.status, 0, name)
            XCTAssertTrue(answer.output.contains(says), answer.output)
        }
        XCTAssertEqual(try String(contentsOfFile: scripts.marks, encoding: .utf8), before)
        XCTAssertEqual(try scripts.enter(whole).status, 0)
    }

    /// A file brings more with it than its checksum: limits, margins, figures. `enter_model.sh` ends with a list of the places.
    ///
    /// Fails without: one of the marks, or the script looking for them.
    func testThePlacesThatBelongToAFileAreListed() throws {
        let script = try RepositoryFiles.text(of: "scripts/enter_model.sh"), mark = "WITH ANOTHER" + " FILE: "
        XCTAssertTrue(script.contains("grep -rn \"\(mark)\" Sources Tests scripts/publish_release.sh"))
        for (file, next) in [
            ("Sources/WriteRightCore/GrammarGuardConfidence.swift", "static let \(MeasuredModel.newest) ="),
            ("Sources/WriteRightCore/WordChoiceJudge.swift", "static let inReplyOfTheCompactReader3 ="),
            ("Sources/WriteRightCore/MeasuredModel.swift", "case .\(MeasuredModel.newest): return .\(MeasuredModel.newest)\n"),
            ("Tests/WriteRightTests/PaperFigures.swift", "static let repaired ="), ("scripts/publish_release.sh", "MODEL_LINE_MS="),
        ] {
            let text = try XCTUnwrap(RepositoryFiles.part(of: RepositoryFiles.text(of: file), from: mark, to: next), file)
            XCTAssertLessThan(text.split(separator: "\n").count, 6, "\(file): right above it")
        }
    }

    /// What is packed and what has to be published is the one that is entered, and the notes of a release say its size and its time.
    ///
    /// Fails without: the scripts asking `enter_model.sh`.
    func testTheScriptsAskForTheOneModel() throws {
        let scripts = try ScriptsFolder(folder), name = MeasuredModel.newest.filename, release = MeasuredModel.newest.release
        let file = try scripts.file("model.gguf", bytes: 2_000_000), other = try scripts.file("other.gguf", bytes: 5_000_000)
        func sha256(_ path: String) throws -> String { try XCTUnwrap(ModelDownloader.sha256Hex(ofFileAtPath: path)) }
        let bytes = try XCTUnwrap(ModelDownloader.fileSize(atPath: file))
        /// Stands in for GitHub: what the release holds.
        func publish(_ lines: [String], in release: String) throws {
            let gh = scripts.path + "/bin/gh"
            try "#!/bin/bash\ncase \"$*\" in\n'release view \(release) '*) printf '\(lines.map { $0 + "\\n" }.joined())' ;;\n*) exit 1 ;;\nesac\n"
                .write(toFile: gh, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: gh)
        }
        /// What `package_dmg.sh` wrote down about the app it made.
        func build(with file: String, name: String) throws {
            try "version: 1.0.0 (1)\nmodel: \(name) sha256 \(try sha256(file))\nruntime: none\n"
                .write(toFile: scripts.path + "/BUILD_INFO.txt", atomically: true, encoding: .utf8)
        }
        func check() throws -> (status: Int32, output: String) {
            try scripts.run(
                [("MODEL_ENTERED=", "# The release before this one")], of: "scripts/publish_release.sh",
                before: #"BUILD_INFO="$ROOT_DIR/BUILD_INFO.txt""#, then: #"echo "$MODEL_MB MB, $MODEL_LINE_MS ms""#
            )
        }
        func pack(_ file: String) throws -> (status: Int32, output: String) {
            try scripts.run(
                [("BUNDLE_MODEL_NAME=", "# In-app updates"), ("BUNDLE_MODEL=", "cd ")], of: "scripts/package_dmg.sh",
                before: "WRITERIGHT_BUNDLE_MODEL='\(file)'", then: #"echo "$BUNDLE_MODEL_NAME""#
            )
        }

        let published = "\(name) \(bytes) sha256:\(try sha256(file))"
        try publish([published], in: release)
        try build(with: file, name: name)
        XCTAssertEqual(try scripts.enter("--name").output, name)
        XCTAssertNotEqual(try scripts.enter("--download").status, 0, "nothing is entered")
        XCTAssertNotEqual(try check().status, 0, "nothing is entered")
        XCTAssertNotEqual(try pack(file).status, 0, "nothing is entered")
        XCTAssertEqual(try scripts.enter(file).status, 0)
        XCTAssertEqual(try scripts.enter("--download").output, "\(name) \(bytes) \(try sha256(file)) \(release)")

        // It has to be there, with its size and its checksum, in the release the address of the download names
        try publish(["another-file.gguf 12", published], in: release)
        let good = try check()
        XCTAssertEqual(good.status, 0, good.output)
        XCTAssertEqual(good.output, "2 MB, \(try RepositoryFiles.timeForALine()) ms")
        for (lines, release) in [
            ([], release), (["another-file.gguf 12"], release), ([published + "0"], release), ([published.replacingOccurrences(of: "sha256:", with: "sha256:0")], release),
            ([published.replacingOccurrences(of: " \(bytes) ", with: " 1 ")], release), ([published], "model-reader-1"),
        ] {
            try publish(lines, in: release)
            let answer = try check()
            XCTAssertNotEqual(answer.status, 0, "\(lines) \(release)")
            XCTAssertTrue(answer.output.contains("The release \(MeasuredModel.newest.release) does not hold \(name)"), answer.output)
        }

        // And the DMG has to have that one inside, as it is entered
        try publish([published], in: release)
        for (inside, itsName) in [(other, name), (file, "trial.gguf")] {
            try build(with: inside, name: itsName)
            let answer = try check()
            XCTAssertNotEqual(answer.status, 0, itsName)
            XCTAssertTrue(answer.output.contains("does not have \(name) inside"), answer.output)
        }
        XCTAssertEqual(try pack(file).output, name)
        let refused = try pack(other)
        XCTAssertNotEqual(refused.status, 0)
        XCTAssertTrue(refused.output.contains("is not the model this version was measured with"), refused.output)
    }
}
