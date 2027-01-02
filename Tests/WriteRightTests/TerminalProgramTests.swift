import XCTest
@testable import WriteRightCore

/// Which program reads what is typed in a terminal, and how close together it gets the keys of a correction.
final class TerminalProgramTests: XCTestCase {
    private typealias Job = TerminalProgram.Job

    /// Fails without: each of the names in `measured`, `job.isAlone`, `job.isTypedIn`, the larger of two pauses, nil for any other name and
    /// for none.
    func testOnlyProgramsThatWereMeasuredGetTheKeysAtOnce() {
        func pause(_ jobs: Job...) -> TimeInterval? { TerminalProgram.pauseBeforeReturn(for: jobs) }
        func shell(_ name: String, isAlone: Bool = true, isTypedIn: Bool = true) -> Job { Job(name: name, isAlone: isAlone, isTypedIn: isTypedIn) }
        func program(_ name: String?, _ version: [Int]? = nil) -> Job { Job(name: name, version: version, isAlone: false) }
        for name in ["zsh", "bash", "fish"] {
            XCTAssertEqual(pause(shell(name)), 0.06, name)
            XCTAssertNil(pause(shell(name, isAlone: false)), "a script that runs a program of its own, which reads the keys: \(name)")
            XCTAssertNil(pause(shell(name, isTypedIn: false)), "a script that reads the keys itself: \(name)")
        }
        for name in ["vim", "nvim", "nano", "claude.exe"] { XCTAssertEqual(pause(program(name)), 0.06, name) }
        XCTAssertEqual(pause(program("claude", [2, 1, 358])), 0.06)
        XCTAssertEqual(pause(program("codex", [0, 180, 0])), 0.24, "it takes a Return 120 ms behind letters for part of a pasted text")
        XCTAssertEqual(pause(program("node gemini")), 0.24, "and this one did so now and then on a busy Mac")
        for name in ["ssh", "python3.12", "node", "-zsh", "less", "sudo", "", nil, "gemini", "node zsh", "node vim"] {
            XCTAssertNil(pause(Job(name: name, isAlone: true, isTypedIn: true)), name ?? "no name")
        }

        let tmux = program("tmux")
        XCTAssertNil(pause(), "nobody has read anything")
        XCTAssertNil(pause(tmux), "and who reads it behind tmux?")
        XCTAssertEqual(pause(tmux, shell("zsh")), 0.06)
        XCTAssertEqual(pause(tmux, program("codex", [0, 180, 0]), program("claude", [2, 1, 358])), 0.24)
        XCTAssertNil(pause(tmux, shell("zsh"), program("ssh")), "one of them is not known")
    }

    /// A chat has one name for all its versions, and the older ones lose nearly every word that is put right without a pause.
    ///
    /// Fails without: the first version of each, nil for a version nobody knows, and versions compared number by number.
    func testAChatCountsFromTheFirstVersionThatWasMeasured() {
        func isKnown(_ name: String, _ version: [Int]?) -> Bool {
            TerminalProgram.pauseBeforeReturn(for: [Job(name: name, version: version, isAlone: true)]) != nil
        }
        for version in [[2, 1, 101], [2, 1, 358], [2, 2, 0], [2, 10, 0], [3, 0, 0], [10, 0, 0]] { XCTAssertTrue(isKnown("claude", version), "\(version)") }
        for version in [[2, 1, 100], [2, 1, 86], [2, 1, 59], [2, 1, 9], [2, 0, 358], [1, 9, 999], nil] { XCTAssertFalse(isKnown("claude", version), "\(version ?? [])") }
        for version in [[0, 143, 0], [0, 180, 0], [1, 0, 0]] { XCTAssertTrue(isKnown("codex", version), "\(version)") }
        for version in [[0, 142, 9], [0, 58, 0], [0, 9, 0], nil] { XCTAssertFalse(isKnown("codex", version), "\(version ?? [])") }
        XCTAssertFalse(isKnown("node codex", [0, 180, 0]), "the first ones ran in Node, and those from npm are started by it: nothing tells them apart")
        XCTAssertFalse(isKnown("node claude", [2, 1, 358]))
    }

    /// Fails without: each of the forms in `chat(atPath:)`, and the parts of the path each of them asks for.
    func testTheVersionStandsInThePath() {
        func found(_ path: String) -> String? { TerminalProgram.chat(atPath: path).map { "\($0.name) \($0.version.map(String.init).joined(separator: "."))" } }
        let claude = "/Users/me/.local/share/claude/versions/", codex = "/Users/me/.codex/packages/standalone/releases/"
        XCTAssertEqual(found("/opt/homebrew/Caskroom/claude-code/2.1.86/claude"), "claude 2.1.86")
        XCTAssertEqual(found("/opt/homebrew/Caskroom/claude-code@latest/2.1.358/claude"), "claude 2.1.358")
        XCTAssertEqual(found(claude + "2.1.101"), "claude 2.1.101", "the process is called 2.1.101 as well")
        XCTAssertEqual(found(claude + "bundles/2.1.358@2e91923ba1d1.41956567/claude.app/Contents/MacOS/claude"), "claude 2.1.358")
        XCTAssertEqual(found("/opt/homebrew/Caskroom/codex/0.143.0/codex-aarch64-apple-darwin"), "codex 0.143.0")
        XCTAssertEqual(found(codex + "0.180.0-aarch64-apple-darwin/bin/codex"), "codex 0.180.0")
        XCTAssertEqual(found(codex + "0.180.0-x86_64-apple-darwin/bin/codex"), "codex 0.180.0")

        for path in [
            "", "/", "/claude", "/opt/homebrew/bin/claude", "/Users/me/2.1.358/claude", "/Users/me/claude/2.1.358", "/Users/me/versions/2.1.358",
            claude + "latest", claude + "2.1", claude + "2.1.101-beta.1", claude + "2.1.358.1", claude + "2..358", claude + "2.1.-5", claude + "2.1.358/claude",
            claude + "bundles/2.1.358@2e91923ba1d1.41956567/claude.app/Contents/MacOS/other", claude + "bundles/2.1.358@2e91923ba1d1.41956567",
            "/opt/homebrew/Caskroom/claude-code/2.1.358/other", "/opt/homebrew/Caskroom/other/2.1.358/claude",
            "/opt/homebrew/lib/node_modules/@openai/codex-darwin-arm64/vendor/aarch64-apple-darwin/bin/codex",
            "/opt/homebrew/Caskroom/codex/0.143.0/other", codex + "0.180.0/bin/codex", codex + "0.180.0-alpha.3-aarch64-apple-darwin/bin/codex",
            codex + "0.180.0-aarch64-apple-darwin/bin/other",
        ] { XCTAssertNil(found(path), path) }
    }

    /// A shell that was started with a script reads keys as the script says.
    ///
    /// Fails without: each of the options here, and false for everything else.
    func testAShellIsTypedInWhenItWasStartedWithoutAScript() {
        func isTypedIn(_ line: String) -> Bool {
            let arguments = line.split(separator: " ").map(String.init)
            return TerminalProgram.isTypedIn(arguments[0].split(separator: "/").last!.replacingOccurrences(of: "-", with: ""), startedWith: arguments)
        }
        for line in [
            "-zsh", "zsh", "/bin/zsh -i", "zsh -l", "zsh -il", "zsh --login -i", "-zsh -f", "-bash", "bash --login", "bash --norc --noprofile", "-bash --posix",
            "bash --init-file /x/integration.sh", "bash --rcfile /x/integration.sh -i", "fish", "-fish", "fish --interactive --no-config", "fish -l -C source",
            "fish --init-command source",
        ] { XCTAssertTrue(isTypedIn(line), line) }
        for line in [
            "bash keys.sh", "/bin/bash /x/keys.sh", "bash -c read", "bash -c", "zsh -lc -i", "zsh -c vared", "zsh -lc vared", "zsh -ic vared", "bash -i keys.sh", "bash --norc keys.sh",
            "bash --rcfile /x/integration.sh keys.sh", "bash --rcfile", "fish keys.fish", "fish -c read", "zsh -C keys", "zsh --rcfile keys.sh", "zsh -s", "zsh -",
            "zsh -o nozle", "zsh +Z", "bash --noediting", "bash -- keys.sh",
        ] { XCTAssertFalse(isTypedIn(line), line) }
        XCTAssertFalse(TerminalProgram.isTypedIn("zsh", startedWith: []))
    }

    /// The tab in front is the one whose line was read since the last word.
    ///
    /// Fails without: `readSince`, `before = now`, `found = nil` in `look`, and the list of terminals that take pieces.
    func testTheLineThatWasReadSinceTheLastWordCounts() {
        var read: [dev_t: Int] = [1: 10, 2: 20, 3: 30], asked: [dev_t] = []
        let jobs: [dev_t: Job] = [1: Job(name: "zsh", isAlone: true, isTypedIn: true), 2: Job(name: "ssh", isAlone: true), 3: Job(name: "node gemini", isAlone: true)]
        var program = TerminalProgram(whenRead: { read }, job: { asked.append($0); return jobs[$0] })
        let terminal = "com.apple.Terminal", oneByOne = KeyPace.oneByOne(inPieces: true)
        XCTAssertEqual(program.pace(), .oneByOne(inPieces: false), "never looked")
        program.look(in: terminal)
        XCTAssertEqual(program.pace(), oneByOne, "the first word: nobody knows who read it")
        XCTAssertEqual(asked, [])

        read[1] = 11
        program.look(in: terminal)
        XCTAssertEqual(program.pace(), .together(beforeReturn: 0.06))
        XCTAssertEqual(program.pace(), .together(beforeReturn: 0.06))
        XCTAssertEqual(asked, [1], "once for each look, and only the line that was read")
        // The other tab: the Space of the word before was read in the first one after the look at it
        read[1] = 12; read[2] = 21
        program.look(in: terminal)
        XCTAssertEqual(program.pace(), oneByOne)
        read[2] = 22
        program.look(in: terminal)
        XCTAssertEqual(program.pace(), oneByOne)
        read[3] = 31
        program.look(in: terminal)
        XCTAssertEqual(program.pace(), .together(beforeReturn: 0.24))
        // A new tab, a closed one, and a key nobody has read yet
        read[3] = nil; read[4] = 1
        program.look(in: terminal)
        XCTAssertEqual(program.pace(), oneByOne)
        program.look(in: terminal)
        XCTAssertEqual(program.pace(), oneByOne)
        program.look(in: "org.tabby")
        XCTAssertEqual(program.pace(), .oneByOne(inPieces: false), "nobody has seen what this one makes of several letters in one key")
    }

    /// After a click, a switch to another app or a shortcut another tab may be in front, with a program in it that has no line on this Mac.
    /// The Space of the last word was read in the tab before, after the last look.
    ///
    /// Fails without: each of the three lines of `forget`.
    func testTheFirstWordAfterAClickGoesTheSlowWay() {
        var read: [dev_t: Int] = [1: 10]
        var program = TerminalProgram(whenRead: { read }, job: { _ in Job(name: "zsh", isAlone: true, isTypedIn: true) })
        func word() -> KeyPace { program.look(in: "com.apple.Terminal"); defer { read[1]! += 1 }; return program.pace() }
        let together = KeyPace.together(beforeReturn: 0.06), oneByOne = KeyPace.oneByOne(inPieces: true)
        XCTAssertEqual([word(), word(), word()], [oneByOne, together, together])
        program.forget()
        XCTAssertEqual(program.pace(), oneByOne, "a suggestion that is accepted now")
        XCTAssertEqual([word(), word()], [oneByOne, together])
        program.look(in: "com.apple.Terminal")
        program.forget()
        XCTAssertEqual(program.pace(), oneByOne)
    }

    /// What macOS says about a real shell on a real line: that it has read a key, its name, and that it is not alone with a program in it.
    ///
    /// Fails without: `whenRead`, `job`, and the group in front (`e_tpgid`).
    func testARealShellIsFound() throws {
        let line = try Line()
        defer { line.close() }
        let shell = Job(name: "zsh", isAlone: true, isTypedIn: true)
        try line.wait(for: shell)

        var before = TerminalProgram.whenRead()[line.device]
        XCTAssertNotNil(before)
        usleep(200_000)
        before = TerminalProgram.whenRead()[line.device]
        usleep(100_000)
        XCTAssertEqual(TerminalProgram.whenRead()[line.device], before, "nothing was typed")
        line.type("x")
        try line.wait("the key to be read") { TerminalProgram.whenRead()[line.device] != before }

        line.type("\u{15}sleep 30\r")
        try line.wait(for: Job(name: "sleep", isAlone: true))
        line.type("\u{3}")
        try line.wait(for: shell)
        line.type("zsh -fc 'sleep 30; true'\r")
        try line.wait(for: Job(name: "zsh", isAlone: false))
        line.type("\u{3}")
        try line.wait(for: shell)
        line.type("bash -c 'read -rsn1 a; true'\r")
        try line.wait(for: Job(name: "bash", isAlone: true))
        line.type("q")
        try line.wait(for: shell)
        XCTAssertNil(TerminalProgram.job(on: -2), "no such line")
    }

    /// The same about small programs that are called and put in folders as the chats are.
    ///
    /// Fails without: the path of the file in `job`, and in `arguments` the empty places that a title leaves.
    func testARealProgramIsFoundByItsPathAndItsArguments() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("wr-" + UUID().uuidString).resolvingSymlinksInPath()
        defer { try? FileManager.default.removeItem(at: folder) }
        let versions = folder.appendingPathComponent("claude/versions"), bin = folder.appendingPathComponent("bin"), source = folder.appendingPathComponent("waits.c")
        for new in [versions, bin] { try FileManager.default.createDirectory(at: new, withIntermediateDirectories: true) }
        // Started as "node title ...", it gives itself a title as Node does: over the arguments, and zeros behind it
        try """
        #include <string.h>
        #include <unistd.h>
        int main(int count, char **given) {
            if (count > 1 && !strcmp(given[1], "title")) {
                char *end = given[count - 1] + strlen(given[count - 1]);
                memset(given[0], 0, end - given[0]);
                strcpy(given[0], "node");
            }
            char key;
            return (int)read(0, &key, 1) - 1;
        }
        """.write(to: source, atomically: true, encoding: .utf8)
        let compiler = Process(), file = versions.appendingPathComponent("2.1.101")
        compiler.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        compiler.arguments = ["clang", "-o", file.path, source.path]
        try compiler.run()
        compiler.waitUntilExit()
        XCTAssertEqual(compiler.terminationStatus, 0)
        for name in ["claude", "node"] { try FileManager.default.copyItem(at: file, to: bin.appendingPathComponent(name)) }

        let line = try Line()
        defer { line.close() }
        for (command, job) in [
            ("claude/versions/2.1.101", Job(name: "claude", version: [2, 1, 101], isAlone: true)),
            ("bin/claude", Job(name: "claude", isAlone: true)),
            ("bin/node --no-warnings /x/gemini --yolo", Job(name: "node gemini", isAlone: true)),
            ("bin/node --interactive", Job(name: nil, isAlone: true)),
            ("bin/node title /x/my-chat", Job(name: nil, isAlone: true)),
        ] {
            line.type("cd \(folder.path); ./\(command)\r")
            try line.wait(for: job)
            line.type("\u{3}")
            try line.wait(for: Job(name: "zsh", isAlone: true, isTypedIn: true))
        }
    }

    /// A line with a shell in it, without any window.
    private final class Line {
        private let process = Process(), keys = Pipe(), screen = Pipe(), shown = Shown()
        private(set) var device: dev_t = 0

        init() throws {
            process.executableURL = URL(fileURLWithPath: "/usr/bin/script")
            process.arguments = ["-q", "/dev/null", "/bin/zsh", "-f"]
            process.environment = ["TERM": "xterm", "PATH": "/usr/bin:/bin"]
            (process.standardInput, process.standardOutput, process.standardError) = (keys, screen, screen)
            try process.run()
            screen.fileHandleForReading.readabilityHandler = { [shown] in shown.add($0.availableData) }
            type("echo line=$(tty)=\r")
            try wait("the name of the line") { self.shown.text.contains("line=/dev/ttys") }
            let name = try XCTUnwrap(shown.text.components(separatedBy: "line=/dev/").last?.components(separatedBy: "=").first)
            var about = stat()
            XCTAssertEqual(stat("/dev/" + name, &about), 0)
            device = about.st_rdev
        }

        func type(_ text: String) { keys.fileHandleForWriting.write(Data(text.utf8)) }

        func wait(for job: Job, file: StaticString = #filePath, line: UInt = #line) throws {
            try wait("\(job), found \(TerminalProgram.job(on: device) as Any)", file: file, line: line) { TerminalProgram.job(on: self.device) == job }
        }

        func wait(_ what: @autoclosure () -> String, file: StaticString = #filePath, line: UInt = #line, until isTrue: () -> Bool) throws {
            let end = Date().addingTimeInterval(20)
            while !isTrue() {
                if Date() > end { XCTFail("waited for \(what()): \(shown.text)", file: file, line: line); throw CancellationError() }
                usleep(10_000)
            }
        }

        func close() {
            screen.fileHandleForReading.readabilityHandler = nil
            try? keys.fileHandleForWriting.close()
            process.terminate()
            process.waitUntilExit()
        }
    }

    private final class Shown: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()
        func add(_ more: Data) { lock.withLock { data += more } }
        var text: String { lock.withLock { String(decoding: data, as: UTF8.self) } }
    }

    /// Fails without: `script(in:)` and what it leaves out.
    func testTheScriptOfANodeProgram() {
        func script(_ line: String) -> String? { TerminalProgram.script(in: line.split(separator: " ").map(String.init)) }
        XCTAssertEqual(script("node /opt/bin/gemini"), "gemini")
        XCTAssertEqual(script("/opt/bin/node --no-warnings=DEP0040 /opt/bin/gemini --yolo"), "gemini")
        XCTAssertNil(script("node --interactive"))
        XCTAssertNil(script("my-chat /opt/bin/gemini"), "a title, and nobody knows where it ends")
        XCTAssertNil(script("node PWD=/src/gemini"), "no script: a piece of the surroundings")
        XCTAssertNil(TerminalProgram.script(in: []))
    }

    /// The arguments of a program come in one piece with its surroundings, where keys and passwords may stand. Only as many pieces are taken
    /// as there are arguments, and an empty one is not skipped.
    ///
    /// Fails without: the count, nil for an empty argument, and the exact place where the first one begins.
    func testOnlyTheArgumentsAreTaken() {
        // The path fills whole pieces of 8 bytes, with at least one zero
        func bytes(_ count: Int32, _ path: String, _ parts: String...) -> [UInt8] {
            let start = Array(path.utf8) + Array(repeating: 0, count: 8 - path.utf8.count % 8)
            return withUnsafeBytes(of: count) { Array($0) } + start + parts.flatMap { Array($0.utf8) + [0] }
        }
        for path in ["/opt/bin/node", "/opt/bin/nod", "/opt/bin/node+++", "/opt/bin/node++"] {
            XCTAssertEqual(TerminalProgram.arguments(in: bytes(2, path, "node", "/opt/bin/codex", "SECRET=1")), ["node", "/opt/bin/codex"], path)
            XCTAssertEqual(TerminalProgram.arguments(in: bytes(1, path, "node", "SECRET=1")), ["node"], path)
            XCTAssertNil(TerminalProgram.arguments(in: bytes(2, path, "my-chat", "", "", "PWD=/src/gemini")), "a title")
            XCTAssertNil(TerminalProgram.arguments(in: bytes(2, path, "", "", "", "A=b", "PWD=/src/gemini")), "an empty title")
            XCTAssertNil(TerminalProgram.arguments(in: bytes(3, path, "node", "/opt/bin/codex")), "cut off")
        }
        XCTAssertNil(TerminalProgram.arguments(in: bytes(0, "/opt/bin/node", "SECRET=1")))
        XCTAssertNil(TerminalProgram.arguments(in: bytes(-1, "/opt/bin/node", "node")))
        XCTAssertNil(TerminalProgram.arguments(in: Array(bytes(1, "/opt/bin/node", "node").dropLast())), "no end")
        XCTAssertNil(TerminalProgram.arguments(in: bytes(1, "/opt/bin/node")))
        XCTAssertNil(TerminalProgram.arguments(in: withUnsafeBytes(of: Int32(1)) { Array($0) } + Array("/opt/bin/node\0node\0A=b\0".utf8)), "another place for the first one")
        XCTAssertNil(TerminalProgram.arguments(in: [1, 0]))
    }

    /// The app's own part, which a test cannot load (see `OverlayCallsTests`).
    ///
    /// Fails without: each of these lines in the app's code.
    func testTheAppLooksBeforeItCorrects() throws {
        let app = try RepositoryFiles.code(of: "Sources/WriteRight/EventTapController.swift")
        let look = try XCTUnwrap(app.range(of: "if mayAct && buffer.isTerminalApp { replacer.terminal.look(in: buffer.appBundleId) }"))
        let first = try XCTUnwrap(app.range(of: "if keyCode == 36 || keyCode == 76 {"))
        XCTAssertLessThan(look.lowerBound, first.lowerBound)
        // Another tab may be in front after each of these
        for (start, end) in [
            ("private func handleAppSwitch(", "private func handleScrollEvent("), ("func mouseWentDown(", "func decide("),
            ("if buffer.appBundleId != activeBundleId {", "let keyCode ="),
            ("if hasCmd || hasCtrl {\n            if hasCmd || keyCode == 48 { replacer", "if buffer.isTerminalApp {"),
        ] { XCTAssertTrue(try XCTUnwrap(RepositoryFiles.part(of: app, from: start, to: end), start).contains("replacer.terminal.forget()"), start) }
        let replacer = try RepositoryFiles.code(of: "Sources/WriteRight/TextReplacer.swift")
        for line in [
            "func keyPace(inTerminal: Bool) -> KeyPace {\n        inTerminal ? terminal.pace() :",
            "func pace(inTerminal: Bool) -> TimeInterval { keyPace(inTerminal: inTerminal).betweenKeys }",
            "CorrectionKeys.timed(keys, at: keyPace(inTerminal: inTerminal), beforeReturn: beforeReturn)",
            "pauseAfter: $0.pauseAfter,", "returnAfter: $0.returnAfter\n",
            "OwnKey(KeyTap.OwnKey(down: down, up: up), pauseAfter: pauseAfter, returnAfter: returnAfter)",
            "OwnKey(key, pauseAfter: last.pauseAfter, returnAfter: last.returnAfter)",
            "!context.isTerminalApp || deleting.count <= Self.mostBackspacesInATerminal", "mostBackspacesInATerminal = 75",
        ] { XCTAssertTrue(replacer.contains(line), line) }
    }
}
