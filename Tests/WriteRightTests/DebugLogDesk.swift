import XCTest
@testable import WriteRightCore

/// A debug log in a home folder of its own, with the lines it wrote.
final class DebugLogBox {
    let home: URL
    let defaults: UserDefaults
    let file: DebugLogFile
    private(set) var log: DebugLog
    var now = Date(timeIntervalSinceReferenceDate: 820_000_000)
    var app = (name: "Notes", id: "com.example.notes")
    var isLeftAlone = false
    /// How often anything was asked that only a line needs.
    private(set) var questions = 0

    /// - Parameter isSeen: what is typed stands on screen. Without it nobody has looked yet.
    init(_ test: XCTestCase, isOn: Bool = true, isSeen: Bool = true, largest: Int = 5_000_000, makesHome: Bool = true, disk: FullDisk? = nil) throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("writeright-debug-\(UUID().uuidString)")
        if makesHome { try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true) }
        defaults = try TestDefaults.make(test)
        var file = DebugLogFile(home: home.path, folderName: "WriteRight", largest: largest)
        if let disk { file.put = { disk.write($0, $1, $2) } }
        self.file = file
        log = DebugLog(defaults: defaults, file: file)
        let home = self.home
        test.addTeardownBlock { try? FileManager.default.removeItem(at: home) }
        startAnew()
        if isOn { log.switchOn() }
        if isSeen { log.fieldShows("what is typed here") }
    }

    /// WriteRight is started again.
    func startAnew() {
        log = DebugLog(defaults: defaults, file: file, now: { [unowned self] in now })
        log.place = { [unowned self] in
            questions += 1
            return DebugApp(name: app.name, id: app.id, isLeftAlone: isLeftAlone)
        }
        log.about = { [unowned self] in
            questions += 1
            return DebugLog.about(version: "1.3.9", model: "the small model", modelState: "Ready", permission: true, settings: AppSettings(defaults: defaults))
        }
    }

    /// All that is on disk, and of it only the lines of these kinds.
    var text: String {
        log.flush()
        return [file.older, file.file].compactMap { try? String(contentsOf: $0, encoding: .utf8) }.joined()
    }

    func lines(_ kinds: String...) throws -> [[String: Any]] {
        try text.split(separator: "\n").map { try XCTUnwrap(JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any], "no JSON: \($0)") }
            .filter { kinds.isEmpty || kinds.contains($0["kind"] as? String ?? "") }
    }

    /// The lines of these kinds with only these fields of each, as "value, value". A field that is missing is a dash.
    func told(_ kinds: String..., fields: [String]) throws -> [String] {
        try lines().filter { kinds.contains($0["kind"] as? String ?? "") }.map { line in fields.map { line[$0].map { "\($0)" } ?? "-" }.joined(separator: ", ") }
    }
}

/// A disk that has room for so many more bytes, and takes half a line when a whole one does not fit.
final class FullDisk: @unchecked Sendable {
    private let lock = NSLock(), stuck = NSLock()
    private var room = Int.max

    func has(roomFor bytes: Int) { lock.withLock { room = bytes } }

    /// Nothing that is written comes back until this is over.
    func isStuck(while work: () -> Void) { stuck.withLock(work) }

    func write(_ file: Int32, _ bytes: UnsafeRawPointer, _ count: Int) -> Int {
        stuck.withLock {}
        return lock.withLock {
            guard room > 0 else {
                errno = ENOSPC
                return -1
            }
            let written = Darwin.write(file, bytes, min(count, room))
            room -= written
            return written
        }
    }
}

extension DebugLog {
    /// The reasons of `Typist`, which has its own words for them.
    func left(_ reason: String) {
        switch reason {
        case "not on screen": left(.notOnScreen)
        case "field not readable": left(.fieldNotReadable)
        case "editedLine": left(.editedLine)
        default: left(.commandLine)
        }
    }
}

/// Somebody types into a field while the debug log is on: the test typist for the words, and the check of the sentence with a model that says
/// what a test wrote down. Nothing of the app is in it but the calls that `DebugLogCallsTests` holds the app to.
@MainActor
final class DebugLogDesk {
    let box: DebugLogBox
    let typist: Typist
    let hands = HandClock()
    lazy var check = SentenceCheck(clock: hands.clock)
    /// What the model writes for a sentence, and how sure it is of a word. Any other sentence comes back as it was sent.
    var replies: [String: String] = [:]
    var doubts: [String: Double] = [:]
    var modelTakes: TimeInterval = 0.06
    /// The model writes on until nobody waits for it any more.
    var isCutOff = false
    /// It says how sure it is of each word.
    var saysHowSure = true
    /// The look at the field ends here.
    var endsAt: DebugCheck.Step?
    private(set) var shown: [String] = []
    /// The check of a text runs on other threads, which know nothing of the clock here.
    private var isAnswering = false, modelIsAsked = false

    init(_ test: XCTestCase, app: String = "com.example.notes", isOn: Bool = true) throws {
        box = try DebugLogBox(test, isOn: isOn, isSeen: false)
        typist = Typist(settings: AppSettings(defaults: box.defaults), app: app)
        typist.debug = box.log
        box.app.id = app
    }

    func wait(_ seconds: TimeInterval) async {
        for _ in 0..<Int((seconds / 0.02).rounded()) {
            typist.wait(0.02)
            box.now += 0.02
            await hands.pass(0.02)
            while isAnswering, !modelIsAsked { try? await Task.sleep(nanoseconds: 300_000) }
        }
    }

    /// The pause in which the sentence is checked.
    func pause() async {
        begin()
        await wait(1)
    }

    /// Every key gives up the check before it and begins the next, as in the app.
    func type(_ text: String) async {
        for key in text {
            check.giveUp()
            key == "\n" ? typist.pressReturn() : typist.type(String(key))
            if key != "\n" { begin() }
            await wait(0.12)
        }
    }

    /// `EventTapController.inspectFocusedField`, and its look at the field without what only an app can ask.
    func begin() {
        let typed = typist.buffer.text
        box.log.checksNeed(permission: true, isEnabled: true, suggestions: true, model: true)
        check.debug = box.log.check(typed: typed)
        check.begin(
            .after(typed: String(typist.field.last ?? " "), quietTime: 0.38),
            read: { [self] _ -> SentenceCheck.Look<Void> in
                for step in [DebugCheck.Step.app, .switches, .secureField, .commandLine, .typedSince, .onScreen, .dismissed] {
                    DebugCheck.looks(at: step)
                    if step == endsAt { return .leaveAlone }
                }
                var draft = typed
                if typist.buffer.isTerminalApp {
                    DebugCheck.looks(at: .commandLine)
                    guard !typist.buffer.isShellCommandLine(guardEnabled: true) else { return .leaveAlone }
                    DebugCheck.looks(at: .onScreen)
                    let onScreen = typist.terminalShowsItsText ? typist.screen(typist.field) : nil
                    box.log.terminalShows(onScreen, typed: typed)
                    guard onScreen.map({ KeystrokeBuffer.isTypedTextEchoed(typed, inVisibleTail: $0) }) ?? !typist.buffer.mayPromptForSecret else { return .leaveAlone }
                } else {
                    if typist.fieldCanBeRead { draft = typist.shows(typist.field) }
                    box.log.fieldShows(typist.fieldCanBeRead ? draft : nil)
                }
                let sentence = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                return sentence.count < 4 ? .tooShort : .sentence(sentence, ())
            },
            ask: { [self] sentence in try await answer(to: sentence) },
            show: { [self] (result: GrammarCheckResult, _: Void) in
                shown.append(result.corrected)
                box.log.signs(underlines: 1, badge: .init(frame: .zero, place: .above, isClear: true))
                box.log.onScreen(true, card: false, message: nil)
            },
            showNothing: {}
        )
    }

    func answer(to sentence: String) async throws -> GrammarCheckResult? {
        isAnswering = true
        defer { isAnswering = false }
        return try await GrammarProofreader.suggestion(
            for: sentence, engine: .measuredModel(.compactReader), personalDictionary: [], typoFixer: { $0 },
            ask: { [self] sent, _ in
                modelIsAsked = true
                defer { modelIsAsked = false }
                await hands.sleep(until: hands.now + modelTakes)
                if Task.isCancelled { throw CancellationError() }
                let reply = replies[sent] ?? sent
                let pieces = ([.init(text: reply, logprob: 0)] + [.init(text: "", logprob: 0)]) as [ReplyConfidence.Piece]
                return .init(content: reply, finishReason: isCutOff ? "length" : "stop", latencyMs: 63, pieces: !saysHowSure ? nil : doubts.isEmpty ? pieces : SureModel.pieces(of: reply, doubts))
            }
        )
    }
}
