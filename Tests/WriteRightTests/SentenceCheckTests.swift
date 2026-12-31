import XCTest
@testable import WriteRightCore

/// A clock that stands still until the test moves it on.
@MainActor
final class HandClock {
    private(set) var now: TimeInterval = 100
    private var sleepers: [Int: (until: TimeInterval, wake: CheckedContinuation<Void, Never>)] = [:]
    private var lastNumber = 0

    var clock: SentenceCheck.Clock {
        SentenceCheck.Clock(now: { self.now }, sleep: { await self.sleep(until: $0) })
    }

    func sleep(until: TimeInterval) async {
        guard until > now, !Task.isCancelled else { return }
        lastNumber += 1
        let number = lastNumber
        await withTaskCancellationHandler {
            await withCheckedContinuation { sleepers[number] = (until, $0) }
        } onCancel: {
            Task { @MainActor in self.sleepers.removeValue(forKey: number)?.wake.resume() }
        }
    }

    /// Moves on step by step, so that whatever is due on the way happens at its own time.
    func pass(_ seconds: TimeInterval) async {
        let end = now + seconds
        await settle()
        while let next = sleepers.values.map(\.until).min(), next <= end + 1e-9 {
            now = max(now, next)
            for (number, sleeper) in sleepers where sleeper.until <= now + 1e-9 {
                sleepers[number] = nil
                sleeper.wake.resume()
            }
            await settle()
        }
        now = end
        await settle()
    }

    /// Lets everything run that can run without the clock.
    private func settle() async {
        for _ in 0..<40 { await Task.yield() }
    }
}

/// `SentenceCheck` asks ahead and shows in a pause. A text field, a model that takes its time and a
/// screen stand in for the app; the pace is the app's own.
@MainActor
final class SentenceCheckTests: XCTestCase {
    /// What the app does with a check, without the app.
    @MainActor
    final class Desk {
        let time = HandClock()
        lazy var check = SentenceCheck(clock: time.clock)
        let access = WordJudgeAccess()

        var field = ""
        var look: ((String) -> SentenceCheck.Look<String>)?
        /// How long the model takes, and what it says to a sentence.
        var modelTime: TimeInterval = 0.06
        var suggestion: (String) -> String? = { "better: " + $0 }
        var failures = 0
        /// A server that goes on with a request nobody waits for.
        var lingers: TimeInterval = 0

        private(set) var asked: [String] = []
        private(set) var askedAt: [TimeInterval] = []
        private(set) var givenUp = 0
        private(set) var running = 0
        private(set) var mostRunning = 0
        /// What is on screen, and each time something came up.
        private(set) var shown: String?
        private(set) var shows: [(at: TimeInterval, text: String)] = []
        private(set) var clears = 0
        private(set) var looks = 0

        /// A key puts a character into the field, takes the signs away and starts the next check.
        func type(_ text: String, every gap: TimeInterval = 0.12) async {
            for character in text {
                shown = nil
                check.giveUp()
                access.giveUpTypingCheck()
                field.append(character)
                begin(.after(typed: String(character)))
                await time.pass(gap)
            }
        }

        func begin(_ pace: CheckPace) {
            check.begin(
                pace,
                read: { [self] _ in
                    looks += 1
                    if let look { return look(field) }
                    let sentence = field.trimmingCharacters(in: .whitespaces)
                    return sentence.count < 4 ? .tooShort : .sentence(sentence, sentence)
                },
                ask: { [self] sentence in try await ask(sentence) },
                show: { [self] offer, sentence in
                    XCTAssertEqual(sentence, field.trimmingCharacters(in: .whitespaces), "shown for a text that is gone")
                    shown = offer
                    shows.append((time.now, offer))
                },
                showNothing: { [self] in
                    shown = nil
                    clears += 1
                }
            )
        }

        private func ask(_ sentence: String) async throws -> String? {
            asked.append(sentence)
            askedAt.append(time.now)
            running += 1
            mostRunning = max(mostRunning, running)
            defer { running -= 1 }
            await access.whileProofreading(isTypingCheck: true) { await time.sleep(until: time.now + modelTime) }
            if Task.isCancelled {
                givenUp += 1
                if lingers > 0 {
                    let clock = time, until = time.now + lingers
                    await Task { @MainActor in await clock.sleep(until: until) }.value
                }
                throw CancellationError()
            }
            if failures > 0 {
                failures -= 1
                throw URLError(.networkConnectionLost)
            }
            return suggestion(sentence)
        }
    }

    /// Fails without: `pace.show` counted from the last key.
    func testNothingComesUpWhileSomebodyTypesOn() async {
        let desk = Desk()
        await desk.type("the boxes is still in the hall and nobody moves them", every: 0.17)
        XCTAssertEqual(desk.shows.map(\.text), [])
        XCTAssertEqual(desk.clears, 0)
        XCTAssertEqual(desk.asked, [], "at this pace the next word begins before it is time to ask")
        // Slower: now and then a question goes out ahead, and still nothing is seen.
        await desk.type(" and they stand in the way", every: 0.30)
        XCTAssertGreaterThan(desk.asked.count, 0)
        XCTAssertEqual(desk.shows.map(\.text), [])
    }

    /// Fails without: asking ahead of the time to show.
    func testAPauseShowsTheAnswerAfterTheShortTime() async throws {
        let desk = Desk()
        await desk.type("the boxes is", every: 0.12)
        let start = desk.time.now
        await desk.type(" ", every: CheckPace.afterWord.show - 0.001)
        XCTAssertEqual(desk.asked, ["the boxes is"])
        XCTAssertEqual(try XCTUnwrap(desk.askedAt.first), start + CheckPace.afterWord.ask, accuracy: 0.001)
        XCTAssertNil(desk.shown, "the answer is there, and it is not time yet")
        await desk.time.pass(0.002)
        XCTAssertEqual(desk.shown, "better: the boxes is")
        XCTAssertEqual(try XCTUnwrap(desk.shows.first).at, start + CheckPace.afterWord.show, accuracy: 0.001)

        // Once is enough, however long the pause.
        await desk.time.pass(30)
        XCTAssertEqual(desk.asked.count, 1)
        XCTAssertEqual(desk.shows.count, 1)

        // Nobody waits long at the end of a sentence.
        let end = desk.time.now
        await desk.type(".", every: 2)
        XCTAssertEqual(try XCTUnwrap(desk.shows.last).at, end + CheckPace.afterClosingMark.show, accuracy: 0.001)
    }

    /// Fails without: showing as soon as the answer comes when it comes late.
    func testASlowModelIsShownAsSoonAsItAnswers() async throws {
        let desk = Desk()
        desk.modelTime = 0.9
        let start = desk.time.now
        await desk.type("we was late ", every: 0)
        await desk.time.pass(3)
        XCTAssertEqual(desk.asked, ["we was late"])
        XCTAssertEqual(try XCTUnwrap(desk.shows.first).at, start + CheckPace.afterWord.ask + 0.9, accuracy: 0.001)
    }

    /// The text changes without a key: dictation, or an app that is slow to take a key in.
    ///
    /// Fails without: the second look at the field, right before anything is shown.
    func testAnAnswerForAnOlderTextIsNeverShown() async {
        let desk = Desk()
        await desk.type("we was late ", every: 0)
        await desk.time.pass(0.3)
        XCTAssertEqual(desk.asked, ["we was late"])
        desk.field = "we was late again"
        await desk.time.pass(1)
        XCTAssertEqual(desk.asked, ["we was late", "we was late again"])
        XCTAssertEqual(desk.shows.map(\.text), ["better: we was late again"])

        // One that changes all the time is not asked about for ever, and nothing old is shown.
        let restless = Desk()
        restless.look = { _ in .sentence("text \(restless.looks)", "") }
        restless.begin(.afterWord)
        await restless.time.pass(20)
        XCTAssertEqual(restless.shows.count, 0)
        XCTAssertEqual(restless.asked.count, SentenceCheck.mostRounds + 1)
    }

    /// Fails without: `giveUp` cancelling the request, and `isCancelled` being looked at after it.
    func testAKeyGivesTheRunningRequestUp() async {
        let desk = Desk()
        desk.modelTime = 0.5
        await desk.type("we was late ", every: 0)
        await desk.time.pass(0.3)
        XCTAssertEqual(desk.running, 1)
        await desk.type("a", every: 0.01)
        XCTAssertEqual(desk.running, 0)
        XCTAssertEqual(desk.givenUp, 1)
        await desk.time.pass(0.2)
        XCTAssertEqual(desk.shows.count, 0)

        // The same for whatever ends the check without starting another one: Return, a click.
        await desk.time.pass(0.2)
        XCTAssertEqual(desk.running, 1)
        desk.check.giveUp()
        await desk.time.pass(5)
        XCTAssertEqual(desk.running, 0)
        XCTAssertEqual(desk.shows.count, 0)
        XCTAssertEqual(desk.clears, 0)
    }

    /// Fails without: waiting for the end of the earlier request.
    func testThereIsNeverMoreThanOneRequest() async {
        let desk = Desk()
        desk.modelTime = 0.4
        desk.lingers = 0.5
        for word in ["we ", "was ", "late ", "for ", "the ", "bus "] {
            await desk.type(word, every: 0.02)
            await desk.time.pass(0.25)
        }
        await desk.time.pass(3)
        XCTAssertEqual(desk.mostRunning, 1)
        XCTAssertEqual(desk.shows.map(\.text), ["better: we was late for the bus"])
    }

    /// The key that finishes a word gives the sentence check up before the fixer asks about the word.
    ///
    /// Fails without: `giveUpTypingCheck`, or counting a check that was given up.
    func testTheTypoFixerGoesFirst() async {
        let desk = Desk()
        desk.modelTime = 0.5
        let server = (port: 18999, apiKey: "key-of-this-start")
        await desk.type("we was late ", every: 0)
        await desk.time.pass(0.3)
        XCTAssertEqual(desk.running, 1)
        XCTAssertNil(desk.access.endpoint(suggestionsOn: true, server: server), "busy with the sentence")

        desk.check.giveUp()
        desk.access.giveUpTypingCheck()
        // At once, and not only when the check has noticed: the key is still being handled.
        XCTAssertNotNil(desk.access.endpoint(suggestionsOn: true, server: server))
        await desk.time.pass(1)
        XCTAssertEqual(desk.access.proofreadsInFlight, 0)

        // A check somebody asked for is not given up by a key.
        let during = await desk.access.whileProofreading { () -> LlamaNextWordScorer.Endpoint? in
            desk.access.giveUpTypingCheck()
            return desk.access.endpoint(suggestionsOn: true, server: server)
        }
        XCTAssertNil(during)
    }

    /// Paused, a password field, an app that is left alone: the look at the field says so, and then
    /// nobody is asked and nothing is shown. It is looked at both times.
    ///
    /// Fails without: `.leaveAlone` ending the check.
    func testWhereNothingMayBeReadNobodyIsAsked() async {
        let desk = Desk()
        desk.look = { _ in .leaveAlone }
        await desk.type("my password is swordfish ", every: 0.05)
        await desk.time.pass(5)
        XCTAssertEqual(desk.looks, 2)
        XCTAssertEqual(desk.asked, [])
        XCTAssertEqual(desk.shows.count, 0)
        XCTAssertEqual(desk.clears, 0)

        // Paused after the question went out: the answer is not shown.
        let paused = Desk()
        await paused.type("we was late ", every: 0)
        await paused.time.pass(0.3)
        paused.look = { _ in .leaveAlone }
        await paused.time.pass(5)
        XCTAssertEqual(paused.asked.count, 1)
        XCTAssertEqual(paused.shows.count, 0)
    }

    /// Fails without: `showNothing` only when it is time to show.
    func testNothingToOfferTakesTheOldSignsAwayInThePauseAndNotBefore() async {
        let desk = Desk()
        desk.suggestion = { _ in nil }
        await desk.type("we were late ", every: 0)
        await desk.time.pass(CheckPace.afterWord.show - 0.01)
        XCTAssertEqual(desk.asked.count, 1)
        XCTAssertEqual(desk.clears, 0)
        await desk.time.pass(0.02)
        XCTAssertEqual(desk.clears, 1)

        let short = Desk()
        await short.type("we ", every: 0)
        await short.time.pass(5)
        XCTAssertEqual(short.asked, [])
        XCTAssertEqual(short.clears, 1)
    }

    /// Fails without: asking again when the question ahead of time failed.
    func testAFailureAheadOfTimeIsMadeUpFor() async {
        let desk = Desk()
        desk.failures = 1
        await desk.type("we was late ", every: 0)
        await desk.time.pass(2)
        XCTAssertEqual(desk.asked.count, 2)
        XCTAssertEqual(desk.shows.count, 1)

        let broken = Desk()
        broken.failures = 99
        await broken.type("we was late ", every: 0)
        await broken.time.pass(20)
        XCTAssertEqual(broken.asked.count, 2, "and then it is left alone")
        XCTAssertEqual(broken.shows.count, 0)
        XCTAssertEqual(broken.clears, 0)
    }

    /// The part of this the app does itself, which a test cannot load (see `OverlayCallsTests`).
    ///
    /// Fails without: each of these calls in `EventTapController.swift`.
    func testTheAppGivesUpFirstAndReadsNothingItMayNot() throws {
        let code = try RepositoryFiles.code(of: "Sources/WriteRight/EventTapController.swift")
        let key = try XCTUnwrap(RepositoryFiles.part(of: code, from: "func decide(on event", to: "liveCorrection(afterDelimiter: typed"))
        XCTAssertTrue(key.contains("""
                    if effect == .changesText {
                        giveUpCheck()
                    }
            """), "the fixer would find the model busy with the sentence before")
        let givenUp = try XCTUnwrap(RepositoryFiles.part(of: code, from: "func giveUpCheck()", to: "}"))
        XCTAssertTrue(givenUp.contains("sentenceCheck.giveUp()"))
        XCTAssertTrue(givenUp.contains("judgeAccess.giveUpTypingCheck()"))

        let start = try XCTUnwrap(RepositoryFiles.part(of: code, from: "func inspectFocusedField(", to: "sentenceCheck.begin("))
        XCTAssertTrue(start.contains("guard isAccessibilityGranted, settings.isEnabled, settings.floatingGrammarPill, llamaManager.state.isReady else { return }"))
        let look = try XCTUnwrap(RepositoryFiles.part(of: code, from: "func lookAtField(", to: "context.fullValue"))
        XCTAssertTrue(look.contains("!settings.isAppIgnored(front) else { return .leaveAlone }"))
        XCTAssertTrue(look.contains("guard isAccessibilityGranted, settings.isEnabled, settings.floatingGrammarPill else { return .leaveAlone }"))
        XCTAssertTrue(look.contains("guard !context.isSecureField else { return .leaveAlone }"))

        // For a password field the reading itself stops before the text.
        let reading = try RepositoryFiles.code(of: "Sources/WriteRight/AccessibilityContext.swift")
        let capture = try XCTUnwrap(RepositoryFiles.part(of: reading, from: "func captureFocusedContext(", to: "fullValue = readElementText(element)"))
        let secure = try XCTUnwrap(capture.range(of: "isSecure = true"))
        let guarded = try XCTUnwrap(capture.range(of: "if !isSecure {"))
        XCTAssertLessThan(secure.lowerBound, guarded.lowerBound)
        XCTAssertTrue(capture.contains("if IsSecureEventInputEnabled() {"))
    }
}
