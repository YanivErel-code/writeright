import Darwin
import XCTest
@testable import WriteRightCore

/// The file of the debug log, and how long it is on and stays.
final class DebugLogTests: XCTestCase {
    private func mode(_ url: URL) throws -> Int {
        var about = stat()
        XCTAssertEqual(lstat(url.path, &about), 0, url.path)
        return Int(about.st_mode & 0o7777)
    }

    private func write(_ box: DebugLogBox, _ text: String = "hello") {
        box.log.fieldShows("what is typed here")
        box.log.byItself(text, text + "!")
        box.log.flush()
    }

    // MARK: Off

    /// Fails without: the look at the switch in front of everything a call does.
    func testOffNothingIsPutTogetherAndNothingIsMade() throws {
        let box = try DebugLogBox(self, isOn: false)
        let typist = Typist(settings: AppSettings(defaults: box.defaults))
        typist.debug = box.log
        typist.type("teh cat Xavi sat on teh mat ")
        typist.delete()
        typist.pressReturn()
        box.log.left(.secureInput)
        box.log.putBack("the", "teh")
        box.log.applied("teh cat", "the cat", .done)
        box.log.byItself("teh cat", "the cat")
        box.log.signs(underlines: 1, badge: nil)
        box.log.onScreen(true, card: true, message: "Fixed")
        box.log.checksNeed(permission: false, isEnabled: false, suggestions: false, model: false)
        box.log.timePasses()
        box.log.willQuit()
        XCTAssertNil(box.log.check(typed: "teh cat"))
        XCTAssertNil(typist.corrector.debugWord)
        box.log.flush()
        XCTAssertEqual(box.questions, 0)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: box.home.path), [])
        XCTAssertFalse(typist.fixes.isEmpty, "there was something to write")
    }

    func testItIsOffAtFirst() throws {
        XCTAssertFalse(DebugLog(defaults: try TestDefaults.make(self), file: DebugLogFile(home: "/nowhere", folderName: "WriteRight")).isOn)
        XCTAssertNil(DebugLogPeriod().says { _ in "" })
    }

    // MARK: Who can read it

    /// Fails without: the modes in `DebugLogFile`, for a folder and a file that are made and for those that are there already.
    func testNobodyElseCanOpenTheFolderAndTheFile() throws {
        let before = umask(0)
        defer { umask(before) }
        let box = try DebugLogBox(self)
        write(box)
        XCTAssertEqual(try mode(box.file.folder), 0o700)
        XCTAssertEqual(try mode(box.file.file), 0o600)
        chmod(box.file.folder.path, 0o755)
        chmod(box.file.file.path, 0o644)
        write(box)
        XCTAssertEqual(try mode(box.file.folder), 0o700)
        XCTAssertEqual(try mode(box.file.file), 0o600)
    }

    /// Fails without: `O_NOFOLLOW` for the folders and for the file.
    func testNothingIsWrittenThroughALink() throws {
        let manager = FileManager.default
        // Where the folder, or the one around it, is a link
        for name in ["Library", "Library/Logs", "Library/Logs/WriteRight"] {
            let box = try DebugLogBox(self, isOn: false), elsewhere = box.home.appendingPathComponent("elsewhere"), link = box.home.appendingPathComponent(name)
            try manager.createDirectory(at: elsewhere, withIntermediateDirectories: true)
            try manager.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
            try manager.createSymbolicLink(at: link, withDestinationURL: elsewhere)
            box.log.switchOn()
            write(box)
            XCTAssertEqual(try manager.subpathsOfDirectory(atPath: elsewhere.path), [], name)
        }
        // Where the file is one, or has another name somewhere else: it gives way to a file of its own
        for makesLink in [{ try manager.createSymbolicLink(at: $0, withDestinationURL: $1) }, { try manager.linkItem(at: $1, to: $0) }] as [(URL, URL) throws -> Void] {
            let box = try DebugLogBox(self, isOn: false), victim = box.home.appendingPathComponent("victim")
            try Data("mine".utf8).write(to: victim)
            try manager.createDirectory(at: box.file.folder, withIntermediateDirectories: true)
            try makesLink(box.file.file, victim)
            box.log.switchOn()
            write(box)
            XCTAssertEqual(try String(contentsOf: victim, encoding: .utf8), "mine")
            XCTAssertEqual(try box.lines("by itself").count, 1)
        }
    }

    /// Fails without: `leaveOutOfBackups`. (Temporary folders are left out by macOS itself, so the mark is looked for and not its effect.)
    func testItIsLeftOutOfTimeMachine() throws {
        let box = try DebugLogBox(self)
        write(box)
        XCTAssertGreaterThan(getxattr(box.file.folder.path, "com.apple.metadata:com_apple_backup_excludeItem", nil, 0, 0, 0), 0)
    }

    // MARK: How large it gets

    /// Fails without: the change to a new file when one is full.
    func testItDoesNotGrowForEver() throws {
        XCTAssertLessThanOrEqual(2 * DebugLogFile(home: "", folderName: "").largest, 10_000_000)
        let box = try DebugLogBox(self, largest: 4_000)
        for number in 0..<300 { box.log.byItself("line \(number)", "line \(number).") }
        let lines = try box.lines("by itself")
        for file in [box.file.file, box.file.older] { XCTAssertLessThanOrEqual(try Data(contentsOf: file).count, 4_000) }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: box.file.folder.path).sorted(), [DebugLogFile.olderName, DebugLogFile.name])
        XCTAssertEqual(lines.last?["from"] as? String, "line 299")
        XCTAssertGreaterThan(lines.count, 20)
        let numbers = lines.compactMap { ($0["from"] as? String)?.split(separator: " ").last.flatMap { Int($0) } }
        XCTAssertEqual(numbers, Array(numbers[0]...299), "no line is lost between the two files")
        XCTAssertEqual(try mode(box.file.older), 0o600)
    }

    /// Fails without: the limit for one text.
    func testALongTextIsCut() throws {
        let box = try DebugLogBox(self)
        box.log.byItself(String(repeating: "word ", count: 5_000), "x")
        XCTAssertEqual((try box.lines("by itself").first?["from"] as? String)?.count, DebugValue.longestText + 1)
    }

    /// Fails without: each of the characters that end a line or a text in JSON.
    func testEveryLineIsJSON() throws {
        let box = try DebugLogBox(self)
        for text in ["say \"hi\" \\ there", "two\nlines\r\n\tand a tab", "a\u{0}b\u{7}c\u{1B}[0m\u{7F}", "👩‍👩‍👧 שלום 𝄞", "a\u{2028}b\u{2029}c", ""] {
            box.log.byItself(text, "x")
            XCTAssertEqual(try box.lines("by itself").last?["from"] as? String, text)
        }
        XCTAssertEqual(try box.lines().count, box.text.filter { $0 == "\n" }.count)
        let time = try XCTUnwrap(box.lines().first?["time"] as? String)
        XCTAssertNotNil(time.range(of: #"^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}[+-]\d\d:\d\d$"#, options: .regularExpression), time)
    }

    // MARK: Trouble with the disk

    /// Fails without: the errors being caught, or the message in Settings.
    func testNoFolderAndNoRoomDisturbNobody() throws {
        let box = try DebugLogBox(self, makesHome: false)
        let typist = Typist(settings: AppSettings(defaults: box.defaults))
        typist.debug = box.log
        typist.type("teh cat ")
        XCTAssertEqual(typist.field, "The cat ")
        box.log.flush()
        RunLoop.main.run(until: Date() + 0.05)
        XCTAssertNotNil(box.log.problem)
        // The next line finds a folder
        try FileManager.default.createDirectory(at: box.home, withIntermediateDirectories: true)
        typist.type("teh ")
        XCTAssertEqual(try box.lines("fix").count, 1)
        RunLoop.main.run(until: Date() + 0.05)
        XCTAssertNil(box.log.problem)
        // Something else stands where the folder belongs
        let other = try DebugLogBox(self, isOn: false)
        try FileManager.default.createDirectory(at: other.home.appendingPathComponent("Library"), withIntermediateDirectories: true)
        try Data().write(to: other.home.appendingPathComponent("Library/Logs"))
        other.log.switchOn()
        write(other)
        RunLoop.main.run(until: Date() + 0.05)
        XCTAssertNotNil(other.log.problem)
    }

    /// A disk without room takes half a line, and then nothing. What is there stays readable.
    ///
    /// Fails without: `ftruncate`.
    func testADiskWithoutRoomLeavesNoHalfALine() throws {
        let disk = FullDisk(), box = try DebugLogBox(self, disk: disk)
        write(box)
        let size = try Data(contentsOf: box.file.file).count
        disk.has(roomFor: 40)
        write(box, "there is no room for this")
        XCTAssertEqual(try Data(contentsOf: box.file.file).count, size)
        RunLoop.main.run(until: Date() + 0.05)
        XCTAssertEqual(box.log.problem, "No space left on device")
        disk.has(roomFor: 1_000_000)
        write(box, "now there is")
        XCTAssertEqual(try box.told("by itself", fields: ["from"]), ["hello", "now there is"])
    }

    /// Fails without: the limit of `DebugLogWriter.later`.
    func testAStuckDiskDoesNotFillTheMemory() throws {
        let disk = FullDisk(), box = try DebugLogBox(self, disk: disk), tries = DebugLogWriter.mostInLine + 500
        box.log.flush()
        disk.isStuck { for _ in 0..<tries { box.log.byItself("a", "b") } }
        box.log.flush()
        write(box)
        let lines = try box.lines("by itself"), lost = lines.compactMap { $0["linesLeftOut"] as? Int }.reduce(0, +)
        XCTAssertEqual(lines.count, DebugLogWriter.mostInLine + 1)
        XCTAssertEqual(lost, 500)
    }

    // MARK: Seven days

    private let day: TimeInterval = 24 * 60 * 60

    /// Fails without: the end of the period, the deletion, and both being kept in the settings.
    func testItGoesOffByItselfAndItsFileFollows() throws {
        let box = try DebugLogBox(self)
        write(box)
        let start = box.now
        func date(_ date: Date) -> String { "day \(Int((date.timeIntervalSince(start) / day).rounded()))" }
        XCTAssertEqual(box.log.says(date), "On. It switches itself off on day 7.")
        box.now += 7 * day - 1
        box.startAnew()
        box.log.timePasses()
        XCTAssertTrue(box.log.isOn)
        box.now += 1
        box.log.timePasses()
        XCTAssertFalse(box.log.isOn)
        XCTAssertEqual(box.log.says(date), "It switched itself off after 7 days, on day 7. The file will be deleted on day 14.")
        XCTAssertEqual(try box.lines().last?["why"] as? String, "seven days are over")
        write(box, "after the end")
        XCTAssertFalse(box.text.contains("after the end"))

        box.now += 7 * day - 1
        box.startAnew()
        XCTAssertTrue(box.log.hasFile)
        XCTAssertEqual(box.log.says(date), "It switched itself off after 7 days, on day 7. The file will be deleted on day 14.")
        box.now += 1
        box.log.timePasses()
        box.log.flush()
        XCTAssertFalse(FileManager.default.fileExists(atPath: box.file.folder.path))
        XCTAssertNil(box.log.says(date))
    }

    /// The clock of the Mac was a month ahead when it was switched on, or off. That must not make it a month longer.
    ///
    /// Fails without: each of the two lines with `min` in `timePasses`.
    func testAClockThatWasAhead() throws {
        let box = try DebugLogBox(self, isOn: false)
        box.now += 30 * day
        box.log.switchOn()
        box.now -= 30 * day
        box.log.timePasses()
        box.now += 7 * day
        box.log.timePasses()
        XCTAssertFalse(box.log.isOn)

        box.now += 30 * day
        box.log.switchOn()
        box.log.switchOff()
        box.now -= 30 * day
        box.log.timePasses()
        box.now += 7 * day
        box.log.timePasses()
        box.log.flush()
        XCTAssertFalse(box.log.hasFile)
    }

    /// WriteRight was not running when the time came. Fails without: the look at the time when it is started.
    func testTheTimeCountsWhileWriteRightIsNotRunning() throws {
        let box = try DebugLogBox(self)
        write(box)
        box.log.willQuit()
        box.now += 8 * day
        box.startAnew()
        XCTAssertFalse(box.log.isOn)
        box.log.flush()
        XCTAssertTrue(box.log.hasFile)
        box.now += 7 * day
        box.startAnew()
        box.log.flush()
        XCTAssertFalse(box.log.hasFile)
    }

    /// Fails without: a new period each time it is switched on, and the file staying when it is switched off.
    func testSwitchingItOffKeepsTheFileAndSwitchingItOnBeginsAnew() throws {
        let box = try DebugLogBox(self)
        write(box, "the first time")
        box.now += 6 * day
        box.log.switchOff()
        XCTAssertFalse(box.log.isOn)
        XCTAssertTrue(box.text.contains("the first time"))
        XCTAssertFalse(try XCTUnwrap(box.log.says { _ in "" }).contains("itself"))
        box.now += 6 * day
        box.log.switchOn()
        box.now += 6 * day
        box.log.timePasses()
        XCTAssertTrue(box.log.isOn)
        XCTAssertTrue(box.text.contains("the first time"), "the file of an earlier time stays while it is on")
        XCTAssertEqual(try box.told("start", "end", fields: ["why"]), ["switched on", "switched off", "switched on"])
    }

    /// Fails without: the removal of both files, and a new beginning while the log is on.
    func testDeleteLog() throws {
        let box = try DebugLogBox(self, largest: 3_000)
        for number in 0..<60 { box.log.byItself("secret \(number)", "x") }
        box.log.flush()
        XCTAssertTrue(FileManager.default.fileExists(atPath: box.file.older.path))
        box.log.deleteFile()
        XCTAssertFalse(box.text.contains("secret"))
        XCTAssertEqual(try box.told("start", fields: ["why", "version"]), ["the log was deleted, 1.3.9"])
        box.log.switchOff()
        box.log.deleteFile()
        XCTAssertFalse(box.log.hasFile)
        XCTAssertNil(box.log.says { _ in "" })
    }

    /// The list of fixes says where they are. Fixes that are older than the log are not in its file, and those in it stay when it is switched off.
    ///
    /// Fails without: the look at the file, and with one at the switch in its place.
    func testWhatTheListOfFixesSays() throws {
        let box = try DebugLogBox(self, isOn: false)
        let onlyHere = "They are kept in memory until WriteRight quits, and none of them is on disk."
        let alsoThere = "They are kept in memory until WriteRight quits. Those made while the debug log was on are in its file as well, until that is deleted."
        XCTAssertEqual(box.log.whereFixesAre, onlyHere)
        box.log.switchOn()
        XCTAssertEqual(box.log.whereFixesAre, alsoThere)
        write(box)
        box.log.switchOff()
        XCTAssertEqual(box.log.whereFixesAre, alsoThere)
        box.log.deleteFile()
        XCTAssertEqual(box.log.whereFixesAre, onlyHere)
    }

    /// Fails without: the line when something in it has changed, and none when nothing has.
    func testTheFirstLineSaysWhatOneHasToKnow() throws {
        let box = try DebugLogBox(self)
        box.log.timePasses()
        box.log.timePasses()
        AppSettings(defaults: box.defaults).floatingGrammarPill = false
        box.log.timePasses()
        XCTAssertEqual(
            try box.told("start", fields: ["why", "version", "model", "fixesTypos", "checksSentences"]),
            ["switched on, 1.3.9, the small model, 1, 1", "something changed, 1.3.9, the small model, 1, 0"]
        )
        box.startAnew()
        box.log.timePasses()
        XCTAssertEqual(try box.lines().last?["why"] as? String, "WriteRight was started")
        XCTAssertFalse(box.text.contains(AppSettings.defaultPersonalDictionary.first ?? "-"), "the words of the dictionary are counted and not named")
    }
}
