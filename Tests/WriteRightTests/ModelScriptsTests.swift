import XCTest
@testable import WriteRightCore

/// The scripts about the models: `enter_model.sh`, and the parts of `package_dmg.sh` and `publish_release.sh` that ask it.
/// They run on a copy of the two source files, with made-up models.
final class ModelScriptsTests: XCTestCase {
    private var folder = ""

    override func setUpWithError() throws {
        folder = NSTemporaryDirectory() + "writeright-scripts-\(UUID().uuidString)"
        addTeardownBlock { [folder] in try? FileManager.default.removeItem(atPath: folder) }
    }

    /// The script and a copy of the two source files it reads and writes. Nothing is entered in it.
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
                .replacingOccurrences(of: #"(?m)^            Mark\(bytes: .*\n"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"(?m)^        \.(reader|largeReader|compactReader): "[0-9a-f]{64}",\n"#, with: "", options: .regularExpression)
                .write(toFile: marks, atomically: true, encoding: .utf8)
            try choose(.current)
        }

        /// Turns the one switch.
        func choose(_ plan: LargerModelPlan) throws {
            let source = try RepositoryFiles.text(of: "Sources/WriteRightCore/LargerModelPlan.swift")
            let turned = source.replacingOccurrences(
                of: #"static let current: LargerModelPlan = \.\w+"#, with: "static let current: LargerModelPlan = .\(plan)", options: .regularExpression
            )
            XCTAssertTrue(turned.contains("\n    public static let current: LargerModelPlan = .\(plan)\n"))
            try turned.write(toFile: path + "/Sources/WriteRightCore/LargerModelPlan.swift", atomically: true, encoding: .utf8)
        }

        /// A made-up file with a header as the real ones have, its table of `words` among the values, and one tensor of `bytes` (the
        /// last one to three of them belong to nothing).
        func file(_ name: String, architecture: String = "qwen3", layers: UInt32 = 28, width: UInt32, words: Int = 2, bytes: Int) throws -> String {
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

    /// It counts as the app does, knows from the file which of the two it is, and what it writes is what packaging asks it
    /// for.
    func testTheScriptEntersWhatTheAppCounts() throws {
        let scripts = try ScriptsFolder(folder)
        func written() throws -> String { try String(contentsOfFile: scripts.marks, encoding: .utf8) }
        func sha256(_ path: String) throws -> String { try XCTUnwrap(ModelDownloader.sha256Hex(ofFileAtPath: path)) }
        func lines(_ path: String, _ model: MeasuredModel) throws -> [String] {
            let bytes = try XCTUnwrap(ModelDownloader.fileSize(atPath: path))
            let samples = try XCTUnwrap(MeasuredModel.sampleChecksum(ofFileAtPath: path, bytes: bytes))
            return ["samples: \"\(samples)\")", ".\(model): \"\(try sha256(path))\","]
        }

        // Nothing that is none of the two, whatever it is called
        let wrong = [
            try scripts.file("writeright-qwen3-0.6b-gec-Q4_K_M.gguf", architecture: "gemma3", width: 1024, bytes: 9_000),
            try scripts.file("qwen3moe.gguf", architecture: "qwen3moe", width: 1024, bytes: 9_000),
            try scripts.file("4b.gguf", layers: 36, width: 2560, bytes: 9_000),
            try scripts.file("other-layers.gguf", layers: 36, width: 1024, bytes: 9_000),
        ]
        for file in wrong { XCTAssertNotEqual(try scripts.enter(file).status, 0, file) }

        // (plan: the one of the two comes inside; names that say the opposite of what the files are)
        for (model, other, plan, width) in [
            (MeasuredModel.compactReader, MeasuredModel.largeReader, LargerModelPlan.offered, UInt32(1024)), (.largeReader, .compactReader, .inside, 2048),
        ] {
            try scripts.choose(plan)
            let first = try scripts.file("\(other.fileName)-a.gguf", width: width, bytes: 5_000_011)
            let second = try scripts.file("\(other.fileName)-b.gguf", width: width, bytes: 70_001)
            XCTAssertNotEqual(try scripts.enter("--checksum").status, 0, "packaging stops here")
            let before = try written()
            XCTAssertEqual(try scripts.enter("--print", first).status, 0)
            XCTAssertEqual(try written(), before)

            XCTAssertEqual(try scripts.enter(first).status, 0)
            for line in try lines(first, model) { XCTAssertTrue(try written().contains(line), line) }
            XCTAssertEqual(try scripts.enter("--checksum").output, try sha256(first))

            // A second one never takes its place by accident
            let once = try written()
            XCTAssertNotEqual(try scripts.enter(second).status, 0)
            XCTAssertEqual(try written(), once)
            XCTAssertEqual(try scripts.enter("--add", second).status, 0)
            XCTAssertTrue(try written().contains(try lines(first, model)[0]))
            XCTAssertTrue(try written().contains(try lines(second, model)[0]))
            XCTAssertEqual(try scripts.enter("--checksum").output, try sha256(second))
            XCTAssertEqual(try scripts.enter("--replace", second).status, 0)
            XCTAssertFalse(try written().contains(try lines(first, model)[0]))
            XCTAssertTrue(try written().contains(try lines(second, model)[0]))
        }
        // Each has its own lines: the first one's are still there
        XCTAssertEqual(try scripts.enter("--downloads").output.split(separator: "\n").count, 2)
    }

    /// Two of the models have the same layers, and the one of 1.3.7 has the longer table of words. What is entered as the other one would be
    /// asked and published as that.
    ///
    /// Fails without: the look at the table.
    func testTheTwoSmallOnesAreToldApart() throws {
        let scripts = try ScriptsFolder(folder)
        for (words, model) in [(151_936, MeasuredModel.reader), (48_000, .compactReader)] {
            let file = try scripts.file("\(words).gguf", width: 1024, words: words, bytes: 9_000), answer = try scripts.enter("--print", file)
            XCTAssertEqual(answer.status, 0, answer.output)
            XCTAssertTrue(answer.output.contains("to be published as \(ModelDownloader.readerFilename(model))\n"), answer.output)
            XCTAssertTrue(answer.output.contains("in MeasuredModel.marks, under .\(model):"), answer.output)
        }
    }

    /// A large file that is still being copied, or whose copy broke off. Its header is there, and the app and the two other
    /// scripts would take it for the model from then on.
    ///
    /// Fails without: the look at where the last tensor ends.
    func testAPartOfAModelIsNotEntered() throws {
        let scripts = try ScriptsFolder(folder), before = try String(contentsOfFile: scripts.marks, encoding: .utf8)
        let whole = try scripts.file("whole.gguf", width: 2048, bytes: 400_000), data = try Data(contentsOf: URL(fileURLWithPath: whole))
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
            ("Sources/WriteRightCore/GrammarGuardConfidence.swift", "static let compactReader ="),
            ("Sources/WriteRightCore/WordChoiceJudge.swift", "static let inReplyOfTheCompactReader ="),
            ("Sources/WriteRightCore/MeasuredModel.swift", "case .compactReader: return \"\(MeasuredModel.compactReader.memory)\""),
            ("Tests/WriteRightTests/PaperFigures.swift", "static let of:"), ("scripts/publish_release.sh", "INSIDE_LINE_MS="),
        ] {
            let text = try XCTUnwrap(RepositoryFiles.part(of: RepositoryFiles.text(of: file), from: mark, to: next), file)
            XCTAssertLessThan(text.split(separator: "\n").count, 6, "\(file): right above it")
        }
    }

    /// What is packed and what has to be published follow from the one switch, and so does what the notes of a release say.
    ///
    /// Fails without: the scripts asking `enter_model.sh`, that one reading the plan, and a time for each of the two.
    func testTheScriptsFollowThePlan() throws {
        let scripts = try ScriptsFolder(folder)
        let files: [MeasuredModel: String] = [
            .compactReader: try scripts.file("small.gguf", width: 1024, bytes: 2_000_000), .largeReader: try scripts.file("large.gguf", width: 2048, bytes: 5_000_000),
        ]
        /// As `--downloads` prints it, or as GitHub has it.
        func line(_ model: MeasuredModel, onGitHub: Bool = false) throws -> String {
            let file = try XCTUnwrap(files[model]), sha256 = try XCTUnwrap(ModelDownloader.sha256Hex(ofFileAtPath: file))
            return "\(ModelDownloader.readerFilename(model)) \(try XCTUnwrap(ModelDownloader.fileSize(atPath: file))) \(onGitHub ? "sha256:\(sha256)" : "\(sha256) \(try XCTUnwrap(model.release))")"
        }
        /// Stands in for GitHub: what the releases of the models hold.
        func publish(_ lines: [String], in release: String? = nil) throws {
            let gh = scripts.path + "/bin/gh"
            let releases = ["model-reader-1": "-1.7b-", "model-reader-2": "-0.6b-"].map { tag, size in
                let held = lines.filter { release.map { $0 == tag } ?? ($0.contains(size) || $0.hasPrefix("another")) }
                return "'release view \(tag) '*) printf '\(held.map { $0 + "\\n" }.joined())' ;;"
            }
            try "#!/bin/bash\ncase \"$*\" in\n\(releases.joined(separator: "\n"))\n*) exit 1 ;;\nesac\n"
                .write(toFile: gh, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: gh)
        }
        /// What `package_dmg.sh` wrote down about the app it made.
        func build(with model: MeasuredModel, name: String? = nil) throws {
            let sha256 = try XCTUnwrap(ModelDownloader.sha256Hex(ofFileAtPath: try XCTUnwrap(files[model])))
            try "version: 1.0.0 (1)\nmodel: \(name ?? ModelDownloader.readerFilename(model)) sha256 \(sha256)\nruntime: none\n"
                .write(toFile: scripts.path + "/BUILD_INFO.txt", atomically: true, encoding: .utf8)
        }
        func check() throws -> (status: Int32, output: String) {
            try scripts.run(
                [("DOWNLOADS=", "# The release before this one")], of: "scripts/publish_release.sh",
                before: #"BUILD_INFO="$ROOT_DIR/BUILD_INFO.txt""#, then: #"echo "$INSIDE_SIZE $INSIDE_MB MB, $INSIDE_LINE_MS ms""#
            )
        }
        func pack(_ file: String) throws -> (status: Int32, output: String) {
            try scripts.run(
                [("BUNDLE_MODEL_NAME=", "# In-app updates"), ("BUNDLE_MODEL=", "cd ")], of: "scripts/package_dmg.sh",
                before: "WRITERIGHT_BUNDLE_MODEL='\(file)'", then: #"echo "$BUNDLE_MODEL_NAME""#
            )
        }

        for (plan, size) in [(LargerModelPlan.offered, "0.6B 2 MB"), (.inside, "1.7B 5 MB")] {
            let size = "\(size), \(try RepositoryFiles.timeForALine(plan.modelInside)) ms"
            try scripts.choose(plan)
            try build(with: plan.modelInside)
            XCTAssertEqual(try scripts.enter("--name").output, ModelDownloader.readerFilename(plan.modelInside))
            let other: MeasuredModel = plan == .offered ? .largeReader : .compactReader
            if plan == .offered {
                XCTAssertNotEqual(try scripts.enter("--downloads").status, 0, "the one inside is not entered")
                // Only that one: Settings does not offer the other one yet
                XCTAssertEqual(try scripts.enter(try XCTUnwrap(files[.compactReader])).status, 0)
                XCTAssertEqual(try scripts.enter("--downloads").output, try line(.compactReader))
                try publish([try line(.compactReader, onGitHub: true)])
                XCTAssertEqual(try check().output, size)
                XCTAssertEqual(try scripts.enter(try XCTUnwrap(files[.largeReader])).status, 0)
            }
            XCTAssertEqual(try scripts.enter("--downloads").output, try [line(plan.modelInside), line(other)].joined(separator: "\n"))

            // Both are offered now: both have to be there, each with its size and its checksum
            let inside = try line(plan.modelInside, onGitHub: true), offered = try line(other, onGitHub: true)
            try publish([offered, inside])
            let good = try check()
            XCTAssertEqual(good.status, 0, good.output)
            XCTAssertEqual(good.output, size)
            for bad in [[inside], [offered], [inside, offered + "0"], [inside, offered.replacingOccurrences(of: "sha256:", with: "sha256:0")], ["another-file.gguf 12"]] {
                try publish(bad)
                let answer = try check()
                XCTAssertNotEqual(answer.status, 0, "\(bad)")
                XCTAssertTrue(answer.output.contains("does not hold"), answer.output)
            }

            // Each in its own release: the address of the download names it
            for release in ["model-reader-1", "model-reader-2"] {
                try publish([offered, inside], in: release)
                let answer = try check()
                XCTAssertNotEqual(answer.status, 0, release)
                XCTAssertTrue(answer.output.contains("The release \(release == "model-reader-1" ? "model-reader-2" : "model-reader-1") does not hold"), answer.output)
            }

            // And the DMG has to have that one inside, as it is entered
            try publish([offered, inside])
            for (model, name) in [(other, nil), (other, ModelDownloader.readerFilename(plan.modelInside)), (plan.modelInside, "trial.gguf")] {
                try build(with: model, name: name)
                let answer = try check()
                XCTAssertNotEqual(answer.status, 0, "\(model), \(name ?? "its own name")")
                XCTAssertTrue(answer.output.contains("does not have \(ModelDownloader.readerFilename(plan.modelInside)) inside"), answer.output)
            }

            XCTAssertEqual(try pack(try XCTUnwrap(files[plan.modelInside])).output, ModelDownloader.readerFilename(plan.modelInside))
            let refused = try pack(try XCTUnwrap(files[other]))
            XCTAssertNotEqual(refused.status, 0)
            XCTAssertTrue(refused.output.contains("is not the model this version was measured with"), refused.output)
        }
    }
}
