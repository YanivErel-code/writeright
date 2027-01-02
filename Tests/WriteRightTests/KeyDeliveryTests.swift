import Carbon.HIToolbox
import XCTest
@testable import WriteRightCore

/// The order in which keys reach an app while a correction is typed into it.
final class KeyDeliveryTests: XCTestCase {
    /// An event of the person's keyboard, in a script.
    private struct Pressed: Equatable, CustomStringConvertible {
        var text: String
        var down = true
        var number = 0
        var description: String { (down ? "" : "let go ") + text + "#\(number)" }
    }

    private typealias Delivery = KeyDelivery<Pressed, CorrectionKey>

    private let us: [Character: LayoutKey] = Dictionary(
        uniqueKeysWithValues: "abcdefghijklmnopqrstuvwxyz' .".enumerated().map { ($1, LayoutKey(keyCode: UInt16($0), shift: false)) }
    )

    /// A listener, a main thread and an app with a text field, all scripted. Every key the person
    /// presses goes in at its time; a finished word is looked up in `corrections` and the answer
    /// comes `decisionTime` later, during which the main thread does nothing else.
    private final class Rig {
        var delivery = Delivery(patience: 0.5)
        var now: TimeInterval = 0
        let corrections: [String: String]
        let decisionTime: () -> TimeInterval
        let pace: TimeInterval
        let layout: [Character: LayoutKey]

        /// What the app received, with the time.
        private(set) var received: [(event: Pressed?, key: CorrectionKey?, at: TimeInterval)] = []
        /// The app's record of what was typed, kept on the main thread.
        var record = KeystrokeBuffer(appBundleId: "com.example.app")
        private(set) var asked = 0
        private(set) var refused = 0
        private var main: [(event: Pressed, question: Int?)] = []
        private var mainFreeAt: TimeInterval?

        init(corrections: [String: String], pace: TimeInterval = 0, layout: [Character: LayoutKey], decisionTime: @escaping () -> TimeInterval) {
            self.corrections = corrections
            self.pace = pace
            self.layout = layout
            self.decisionTime = decisionTime
        }

        static func kind(_ e: Pressed) -> Delivery.Kind {
            guard e.down else { return .other }
            return e.text == " " || e.text == "\u{8}" ? .question : .press
        }

        func run(_ script: [(at: TimeInterval, event: Pressed)], until end: TimeInterval = 100) {
            var script = script[...]
            while true {
                let candidates = [script.first?.at, delivery.secondsToNextStep(at: now).map { now + $0 }, mainFreeAt].compactMap { $0 }
                guard let next = candidates.min(), next <= end else { break }
                now = max(now, next)
                if let first = script.first, first.at <= now {
                    script.removeFirst()
                    perform(delivery.arrive(first.event, Self.kind(first.event), at: now))
                } else if let free = mainFreeAt, free <= now {
                    finishMainJob()
                } else {
                    perform(delivery.steps(at: now))
                }
            }
        }

        func perform(_ steps: [Delivery.Step]) {
            for step in steps {
                switch step {
                case .send(let key): received.append((nil, key, now))
                case .pass(let event): received.append((event, nil, now))
                case .report(let event): main.append((event, nil)); startMainJob()
                case .ask(let event, let number): asked += 1; main.append((event, number)); startMainJob()
                }
            }
        }

        private func startMainJob() {
            guard mainFreeAt == nil, let job = main.first else { return }
            mainFreeAt = now + (job.question == nil ? 0 : decisionTime())
        }

        private func finishMainJob() {
            let job = main.removeFirst()
            mainFreeAt = nil
            if let number = job.question {
                let word = record.trailingToken ?? ""
                if job.event.text == " ", let better = corrections[word] {
                    let keys = CorrectionKeys.replacing(word, with: better, layout: layout).map { Delivery.Own($0, pauseAfter: pace) }
                    if delivery.answer(number, with: .replace(keys, pace: pace, thenEvent: true), at: now) {
                        record.replaceTrailingWord(oldLength: word.count, with: better, delimiter: " ")
                    } else {
                        refused += 1
                        record.append(" ")
                    }
                } else {
                    note(job.event)
                    _ = delivery.answer(number, with: .pass, at: now)
                }
                perform(delivery.steps(at: now))
            } else {
                note(job.event)
            }
            startMainJob()
        }

        private func note(_ e: Pressed) {
            if e.text == "\u{8}" { record.handleBackspace() } else { record.append(e.text) }
        }

        /// What a program holds that applies every key press in the order it came.
        var field: String {
            received.reduce(into: "") { text, item in
                if let key = item.key {
                    if key.isBackspace { text = String(text.dropLast()) } else { text += key.text ?? "" }
                } else if let event = item.event, event.down {
                    if event.text == "\u{8}" { text = String(text.dropLast()) } else { text += event.text }
                }
            }
        }

        var persons: [Pressed] { received.compactMap(\.event) }
        /// The times of all key presses, the person's and WriteRight's own.
        var pressTimes: [TimeInterval] { received.filter { $0.event?.down ?? true }.map(\.at) }
    }

    /// Key-down and key-up for every letter, so and so far apart.
    private func script(_ text: String, gap: (Int) -> TimeInterval, held: TimeInterval = 0.06) -> [(at: TimeInterval, event: Pressed)] {
        var at: TimeInterval = 1
        var events: [(at: TimeInterval, event: Pressed)] = []
        for (n, c) in text.enumerated() {
            events.append((at, Pressed(text: String(c), down: true, number: n)))
            events.append((at + held, Pressed(text: String(c), down: false, number: n)))
            at += gap(n)
        }
        return events.enumerated().sorted { ($0.element.at, $0.offset) < ($1.element.at, $1.offset) }.map(\.element)
    }

    private let typos = ["tme": "time", "everthing": "everything", "anyhting": "anything", "im": "i'm"]

    // MARK: The next word is typed while the correction is on its way

    func testKeysPressedDuringTheDecisionArriveBehindTheCorrection() {
        // 20 ms between the keys, 60 ms for the decision: three keys come in between
        let rig = Rig(corrections: typos, layout: us) { 0.06 }
        rig.run(script("your tme making", gap: { _ in 0.02 }))
        XCTAssertEqual(rig.field, "your time making")
        XCTAssertEqual(rig.record.text, "your time making")
        let keys = rig.received.map { $0.key.map { $0.isBackspace ? "<" : "(\($0.text ?? ""))" } ?? ($0.event!.down ? $0.event!.text : "") }.joined()
        XCTAssertEqual(keys, "your tme<<(i)(m)(e) making", "only what differs is deleted, and the Space is the person's own")
    }

    func testWithoutACorrectionEveryKeyGoesOnAsItIs() {
        let rig = Rig(corrections: [:], layout: us) { 0.03 }
        let events = script("so it goes on ", gap: { _ in 0.05 })
        rig.run(events)
        XCTAssertEqual(rig.persons, events.map(\.event))
        XCTAssertTrue(rig.received.allSatisfy { $0.key == nil })
    }

    func testALetterWaitsForNobodyWhenNothingIsInFrontOfIt() {
        var delivery = Delivery(patience: 0.5)
        let a = Pressed(text: "a")
        let steps = delivery.arrive(a, .press, at: 1)
        XCTAssertEqual(steps.count, 2)
        guard case .report(a) = steps[0], case .pass(a) = steps[1] else { return XCTFail("\(steps)") }
        XCTAssertNil(delivery.secondsToNextStep(at: 1))
        XCTAssertTrue(delivery.isIdle(at: 1))
    }

    /// A thousand made-up typing runs, every one another rhythm, another speed of deciding, with and
    /// without pauses between the keys. Whatever the timing: the text is what it should be, the
    /// record agrees with it, and every event of the person came out once, unchanged, in order.
    func testNoTimingChangesTheText() {
        var random = Random(7)
        let words = ["take", "your", "tme", "making", "everthing", "at", "once", "anyhting", "im", "a"]
        for run in 0..<1000 {
            let text = (0..<6).map { _ in words[Int(random.next() * 10)] }.joined(separator: " ") + " "
            let wanted = text.split(separator: " ").map { typos[String($0)] ?? String($0) }.joined(separator: " ") + " "
            let pace = run % 2 == 0 ? 0 : 0.015
            let slowest = [0.005, 0.05, 0.2, 0.45][run % 4]
            let rig = Rig(corrections: typos, pace: pace, layout: us) { random.next() * slowest }
            let events = script(text, gap: { _ in 0.001 + random.next() * [0.02, 0.1, 0.2][run % 3] }, held: 0.03 + random.next() * 0.05)
            rig.run(events)
            guard rig.field == wanted, rig.record.text == wanted, rig.persons == events.map(\.event), rig.refused == 0 else {
                return XCTFail("run \(run): wanted \(wanted), field \(rig.field), record \(rig.record.text)")
            }
            XCTAssertNil(rig.delivery.secondsToNextStep(at: rig.now))
            if pace > 0 {
                // From the first correction on until the queue was empty, no two presses are closer than the pace.
                for (n, item) in rig.received.enumerated() where item.key != nil {
                    let before = rig.received[..<n].last { $0.event?.down ?? true }
                    let after = rig.received[(n + 1)...].first { $0.event?.down ?? true }
                    if let before { XCTAssertGreaterThanOrEqual(item.at - before.at, pace - 1e-9, "run \(run)") }
                    if let after { XCTAssertGreaterThanOrEqual(after.at - item.at, pace - 1e-9, "run \(run)") }
                }
            }
        }
    }

    // MARK: Pauses between keys

    func testInATerminalEveryKeyKeepsItsDistance() {
        let rig = Rig(corrections: typos, pace: 0.015, layout: us) { 0.004 }
        rig.run(script("tme at", gap: { _ in 0.01 }))
        XCTAssertEqual(rig.field, "time at")
        let times = rig.pressTimes
        // t m e | < < i m e | Space a t: from the first Backspace on 15 ms and never less
        for n in 3..<times.count { XCTAssertGreaterThanOrEqual(times[n] - times[n - 1], 0.015 - 1e-9, "key \(n)") }
        XCTAssertLessThan(times.last! - 1, 0.18, "the last key is not later than the keys in front of it make it")
    }

    func testAKeyRightBehindTheLastOneIsPacedAndLaterOnesAreNot() {
        var delivery = Delivery(patience: 0.5)
        let space = Pressed(text: " "), a = Pressed(text: "a"), b = Pressed(text: "b"), c = Pressed(text: "c")
        _ = delivery.arrive(space, .question, at: 1)
        XCTAssertTrue(delivery.answer(1, with: .replace([], pace: 0.015, thenEvent: true), at: 1))
        XCTAssertEqual(delivery.steps(at: 1).count, 1)
        XCTAssertFalse(delivery.isIdle(at: 1.003))
        XCTAssertTrue(delivery.arrive(a, .press, at: 1.003).isEmpty, "3 ms after the Space: it waits")
        XCTAssertEqual(delivery.secondsToNextStep(at: 1.003)!, 0.012, accuracy: 1e-9)
        XCTAssertEqual(delivery.steps(at: 1.015).count, 2)
        XCTAssertEqual(delivery.arrive(b, .press, at: 1.1).count, 2)
        XCTAssertEqual(delivery.arrive(c, .press, at: 1.101).count, 2, "typing goes at its own speed again")
    }

    /// With shorter pauses the text field of a common terminal toolkit counts two Backspaces as one.
    func testThePauseInTerminalsIsLongEnough() {
        XCTAssertGreaterThanOrEqual(CorrectionKeys.terminalPace, 0.02)
    }

    // MARK: How close the keys go out, and Return behind them

    private func timed(_ old: String, _ new: String, _ pace: KeyPace, beforeReturn: Bool = false) -> [String] {
        CorrectionKeys.timed(CorrectionKeys.replacing(old, with: new, layout: us), at: pace, beforeReturn: beforeReturn).map {
            "\($0.key.text ?? "<") \(Int(($0.pauseAfter * 1000).rounded())) \(Int(($0.returnAfter * 1000).rounded()))"
        }
    }

    /// Key, pause behind it, and how long no Return comes behind it.
    ///
    /// Fails without: `lettersTogether`, its `!beforeReturn`, `betweenKeys`, `returnAfter` in `timed`.
    func testAProgramThatIsKnownGetsTheKeysAtOnceAndAnyOtherOneByOne() {
        XCTAssertEqual(timed("recieve", "receive", .app), ["< 0 0", "< 0 0", "< 0 0", "< 0 0", "e 0 0", "i 0 0", "v 0 0", "e 0 0"])
        XCTAssertEqual(timed("calender", "calendar", .together(beforeReturn: 0.06)), ["< 0 60", "< 0 60", "a 0 60", "r 0 60"])
        XCTAssertEqual(timed("calender", "calendar", .together(beforeReturn: 0.24), beforeReturn: true), ["< 0 240", "< 0 240", "a 0 240", "r 0 240"])
        XCTAssertEqual(timed("calender", "calendar", .oneByOne(inPieces: true)), ["< 20 240", "< 20 240", "ar 20 240"])
        XCTAssertEqual(timed("calender", "calendar", .oneByOne(inPieces: false)), ["< 20 60", "< 20 60", "a 20 60", "r 20 60"])
        for inPieces in [true, false] {
            XCTAssertEqual(timed("calender", "calendar", .oneByOne(inPieces: inPieces), beforeReturn: true), ["< 20 60", "< 20 60", "a 20 60", "r 60 60"])
            XCTAssertEqual(timed("teh", "te", .oneByOne(inPieces: inPieces)), ["< 20 60"], "no letter at all")
        }
        XCTAssertEqual([KeyPace.app, .together(beforeReturn: 0.06), .oneByOne(inPieces: true), .oneByOne(inPieces: false)].map(\.betweenKeys), [0, 0, 0.02, 0.02])
    }

    /// A piece is no longer than macOS takes, no letter is cut in two, and it is no key of the keyboard: a program must not take it for one.
    ///
    /// Fails without: `longestPiece`.
    func testLettersInOnePieceAreAllThere() {
        let long = "the quick brown fox 👩‍👩‍👧 jumps over"
        let keys = CorrectionKeys.timed(CorrectionKeys.replacing("x", with: long, layout: us), at: .oneByOne(inPieces: true), beforeReturn: false).map(\.key)
        XCTAssertTrue(keys[0].isBackspace)
        XCTAssertEqual(keys.dropFirst().compactMap(\.text).joined(), long)
        XCTAssertLessThanOrEqual(keys.count, 5)
        for key in keys.dropFirst() {
            XCTAssertTrue(key.text!.utf16.count <= 12 && key.keyCode == 0 && !key.shift, "\(key)")
        }
    }

    /// Return is pressed right behind a word that is being mended, or behind a letter that waited for that.
    ///
    /// Fails without: `returnNotBefore` in `steps(at:)` and in `secondsToNextStep`, `returnAfter` for the keys behind the fix, and the
    /// question that is not asked any more (`givenUp`).
    func testReturnKeepsItsDistanceFromAWordThatWasMended() {
        for (pace, rest) in [(KeyPace.app, 0), (.together(beforeReturn: 0.06), 0.06), (.together(beforeReturn: 0.24), 0.24), (.oneByOne(inPieces: true), 0.24), (.oneByOne(inPieces: false), 0.06)] {
            for letterBetween in [false, true] {
                for busy in [false, true] {
                    var delivery = Delivery(patience: 0.5), now: TimeInterval = 1, out: [(key: String, at: TimeInterval)] = [], noted: [String] = [], asked = 0
                    func take(_ steps: [Delivery.Step]) {
                        for step in steps {
                            switch step {
                            case .send(let key): out.append((key.text ?? "<", now))
                            case .pass(let event): out.append((event.text, now))
                            case .report(let event): noted.append(event.text)
                            case .ask(let event, let number):
                                asked = number
                                if event.text == "return" { XCTAssertTrue(delivery.answer(number, with: .pass, at: now)); take(delivery.steps(at: now)) }
                            }
                        }
                    }
                    take(delivery.arrive(Pressed(text: " "), .question, at: now))
                    let keys = CorrectionKeys.timed(CorrectionKeys.replacing("calender", with: "calendar", layout: us), at: pace, beforeReturn: false)
                    let own = keys.map { Delivery.Own($0.key, pauseAfter: $0.pauseAfter, returnAfter: $0.returnAfter) }
                    XCTAssertTrue(delivery.answer(asked, with: .replace(own, pace: pace.betweenKeys, thenEvent: true), at: now))
                    if letterBetween { take(delivery.arrive(Pressed(text: "x"), .press, at: now)) }
                    if busy { // another question nobody answers, so that Return is not asked about
                        take(delivery.arrive(Pressed(text: "?"), .question, at: now))
                    }
                    take(delivery.arrive(Pressed(text: "return"), .returnKey, at: now))
                    take(delivery.arrive(Pressed(text: "b"), .press, at: now))
                    var turns = 0
                    while let next = delivery.secondsToNextStep(at: now), turns < 100 { now += next; take(delivery.steps(at: now)); turns += 1 }
                    XCTAssertLessThan(turns, 100, "the clock is set for a moment at which nothing can be done")

                    let text = out.map(\.key).joined(separator: " "), name = "\(pace), letter \(letterBetween), busy \(busy)"
                    XCTAssertTrue(text.hasSuffix((letterBetween ? "  x" : " ") + (busy ? " ?" : "") + " return b"), "\(name): \(text)")
                    guard let place = out.firstIndex(where: { $0.key == "return" }), place + 1 < out.count else { return XCTFail("Return is lost: \(name)") }
                    // (with no pause all of it is over before the "?" is pressed, half a second before it goes out)
                    let overBefore = busy && letterBetween && pace.betweenKeys == 0
                    if !overBefore { XCTAssertGreaterThanOrEqual(out[place].at - out[place - 1].at, rest - 1e-9, name) }
                    if !busy { XCTAssertEqual(out[place].at - out[place - 1].at, max(rest, pace.betweenKeys), accuracy: 1e-9, name) }
                    XCTAssertEqual(out[place + 1].at - out[place].at, 0.02, accuracy: 1e-9, name)
                    XCTAssertEqual(noted.filter { $0 == "return" }.count, busy ? 1 : 0, "told of once: \(name)")
                }
            }
        }
    }

    /// Somebody who types on and presses Return later does not wait for anything.
    ///
    /// Fails without: `returnAfter = 0` when nothing waits any more.
    func testReturnDoesNotWaitWhenTheFixIsLongOver() {
        var delivery = Delivery(patience: 0.5)
        _ = delivery.arrive(Pressed(text: " "), .question, at: 1)
        XCTAssertTrue(delivery.answer(1, with: .replace([.init(.backspace, returnAfter: 0.24)], pace: 0, thenEvent: true), at: 1))
        XCTAssertEqual(delivery.steps(at: 1).count, 2)
        XCTAssertEqual(delivery.arrive(Pressed(text: "a"), .press, at: 1.2).count, 2)
        _ = delivery.arrive(Pressed(text: "return"), .returnKey, at: 1.25)
        XCTAssertTrue(delivery.answer(2, with: .pass, at: 1.25))
        XCTAssertEqual(delivery.steps(at: 1.25).count, 1, "a letter typed by hand is no part of the fix")
        XCTAssertEqual(delivery.secondsToNextStep(at: 1.25), nil)
    }

    // MARK: A key is held down

    /// Backspace is held down behind a long corrected word in a terminal, with a key repeat faster
    /// than the pauses between the keys. When it is let go, no more of it may follow.
    func testAKeyHeldDownStopsWhenItIsLetGo() {
        for every in [0.015, 0.030] {
            var delivery = Delivery(patience: 0.5)
            _ = delivery.arrive(Pressed(text: " "), .question, at: 1)
            let keys = Array(repeating: Delivery.Own(.backspace, pauseAfter: 0.02), count: 14)
            XCTAssertTrue(delivery.answer(1, with: .replace(keys, pace: 0.02, thenEvent: true), at: 1))

            var now: TimeInterval = 1
            var passed = 0
            func take(_ steps: [Delivery.Step]) {
                for step in steps {
                    if case .pass(let event) = step, event.text == "\u{8}", event.down { passed += 1 }
                    if case .ask(_, let number) = step { // the answer comes at once
                        XCTAssertTrue(delivery.answer(number, with: .pass, at: now))
                        take(delivery.steps(at: now))
                    }
                }
            }
            func wait(until time: TimeInterval) {
                while let next = delivery.secondsToNextStep(at: now), now + next <= time {
                    now += next
                    take(delivery.steps(at: now))
                }
                now = time
            }

            wait(until: 1.06)
            take(delivery.arrive(Pressed(text: "\u{8}"), .question, at: now))
            for n in 0..<130 {
                wait(until: 1.285 + Double(n) * every)
                take(delivery.arrive(Pressed(text: "\u{8}"), .question, isRepeat: true, at: now))
            }
            let whenLetGo = passed
            take(delivery.arrive(Pressed(text: "\u{8}", down: false), .other, at: now))
            wait(until: now + 5)
            XCTAssertGreaterThan(whenLetGo, 60, "it goes on deleting while it is held")
            XCTAssertLessThanOrEqual(passed - whenLetGo, 1, "repeat every \(Int(every * 1000)) ms")
        }
    }

    func testAKeyHeldDownRepeatsWhenNothingWaits() {
        var delivery = Delivery(patience: 0.5)
        let x = Pressed(text: "x")
        XCTAssertEqual(delivery.arrive(x, .press, at: 1).count, 2)
        for n in 0..<50 { XCTAssertEqual(delivery.arrive(x, .press, isRepeat: true, at: 1.2 + Double(n) * 0.015).count, 2) }
    }

    // MARK: Nobody answers

    func testAKeyIsGivenBackAfterHalfASecondAndTheLateAnswerIsRefused() {
        let rig = Rig(corrections: typos, layout: us) { 3 } // the main thread is stuck for three seconds
        let events = script("tme making it so tme and", gap: { _ in 0.05 })
        rig.run(events)
        XCTAssertEqual(rig.persons, events.map(\.event), "nothing is lost, nothing changes place")
        XCTAssertEqual(rig.field, "tme making it so tme and")
        XCTAssertEqual(rig.refused, 1)
        XCTAssertEqual(rig.asked, 1, "while that answer is missing nothing else is asked, so nothing else waits")
        XCTAssertEqual(rig.record.text, rig.field, "and the record knows what is in the field")
        let late = zip(rig.received.filter { $0.event?.down == true }, events.filter(\.event.down)).map { $0.at - $1.at }.max()!
        XCTAssertLessThanOrEqual(late, 0.5 + 1e-9)
    }

    func testAfterTheLateAnswerQuestionsAreAskedAgain() {
        var times: [TimeInterval] = [2, 0.01, 0.01]
        let rig = Rig(corrections: typos, layout: us) { times.isEmpty ? 0.01 : times.removeFirst() }
        rig.run(script("tme ", gap: { _ in 0.05 }) + script("tme ", gap: { _ in 0.05 }).map { ($0.at + 3, $0.event) })
        XCTAssertEqual(rig.field, "tme time ")
        XCTAssertEqual(rig.record.text, "tme time ")
    }

    // MARK: Interruptions

    func testAClickSendsEverythingThatWaitsAtOnceAndInOrder() {
        var delivery = Delivery(patience: 0.5)
        _ = delivery.arrive(Pressed(text: " "), .question, at: 1)
        let keys = CorrectionKeys.replacing("tme", with: "time", layout: us).map { Delivery.Own($0, pauseAfter: 0.015) }
        XCTAssertTrue(delivery.answer(1, with: .replace(keys, pace: 0.015, thenEvent: true), at: 1.01))
        XCTAssertEqual(delivery.steps(at: 1.01).count, 1, "one Backspace is out")
        _ = delivery.arrive(Pressed(text: "a"), .press, at: 1.012)
        _ = delivery.arrive(Pressed(text: "a", down: false), .other, at: 1.013)
        let rest = delivery.flush(at: 1.014)
        let text = rest.compactMap { step -> String? in
            switch step {
            case .send(let key): return key.text ?? "<"
            case .pass(let event): return event.down ? event.text : "^"
            case .report, .ask: return nil
            }
        }
        XCTAssertEqual(text, ["<", "i", "m", "e", " ", "a", "^"])
        XCTAssertTrue(delivery.isIdle(at: 1.014))
        XCTAssertNil(delivery.secondsToNextStep(at: 1.014))
    }

    func testAnUnansweredKeyIsGivenBackByAClickAndItsAnswerRefused() {
        var delivery = Delivery(patience: 0.5)
        _ = delivery.arrive(Pressed(text: " "), .question, at: 1)
        _ = delivery.arrive(Pressed(text: "a"), .press, at: 1.01)
        XCTAssertEqual(delivery.flush(at: 1.02).count, 3) // Space; a noted and passed
        XCTAssertFalse(delivery.answer(1, with: .replace([.init(.backspace)], pace: 0, thenEvent: true), at: 1.03))
        XCTAssertTrue(delivery.steps(at: 1.03).isEmpty)
        guard case .ask(_, 2)? = delivery.arrive(Pressed(text: " "), .question, at: 1.1).last else { return XCTFail("not asked again") }
    }

    func testAnOldAnswerAfterAClickIsNotTakenForTheNextWord() {
        var delivery = Delivery(patience: 0.5)
        _ = delivery.arrive(Pressed(text: " ", number: 1), .question, at: 1)
        _ = delivery.flush(at: 1.01)
        _ = delivery.arrive(Pressed(text: " ", number: 2), .question, at: 1.02)
        XCTAssertFalse(delivery.answer(1, with: .replace([.init(.backspace)], pace: 0, thenEvent: true), at: 1.03))
        XCTAssertTrue(delivery.steps(at: 1.03).isEmpty)
        XCTAssertTrue(delivery.answer(2, with: .pass, at: 1.04))
        XCTAssertEqual(delivery.steps(at: 1.04).count, 1)
    }

    func testWhenAnotherAppComesForwardOnlyTheKeysOfThePersonGoOn() {
        var delivery = Delivery(patience: 0.5)
        _ = delivery.arrive(Pressed(text: " "), .question, at: 1)
        let keys = CorrectionKeys.replacing("tme", with: "time", layout: us).map { Delivery.Own($0, pauseAfter: 0.015) }
        _ = delivery.answer(1, with: .replace(keys, pace: 0.015, thenEvent: true), at: 1)
        _ = delivery.steps(at: 1)
        _ = delivery.arrive(Pressed(text: "a"), .press, at: 1.01)
        XCTAssertEqual(delivery.dropOwnKeys().map { $0.text ?? "<" }, ["<", "i", "m", "e"])
        var passed: [String] = []
        for t in stride(from: 1.02, to: 1.2, by: 0.005) {
            for step in delivery.steps(at: t) {
                if case .pass(let e) = step { passed.append(e.text) }
                if case .send(let key) = step { XCTFail("\(key) was dropped and is sent") }
            }
        }
        XCTAssertEqual(passed, [" ", "a"])
    }

    /// Thirty thousand made-up rows of keys, answers (some too late, some for old questions), holds,
    /// suggestions, clicks and switches of apps. Every event of the person comes out once and in
    /// order unless it was swallowed, and the keys of one correction stand together.
    func testNothingIsEverLostDoubledOrReordered() {
        typealias Queue = KeyDelivery<Int, String>
        var random = Random(3)
        for run in 0..<30_000 {
            var queue = Queue(patience: 0.5)
            let pace = run % 2 == 0 ? 0 : 0.02
            var now: TimeInterval = 1
            var pressed = 0
            var asked: [(event: Int, number: Int)] = []
            var swallowed: Set<Int> = []
            var out: [Int] = []
            var sent: [String] = []

            func take(_ steps: [Queue.Step]) {
                for step in steps {
                    switch step {
                    case .send(let key): sent.append(key)
                    case .pass(let event): out.append(event); sent.append("\(event)")
                    case .ask(let event, let number): asked.append((event, number))
                    case .report: break
                    }
                }
            }
            func answerOldestQuestion() {
                guard !asked.isEmpty else { return }
                let (event, number) = asked.removeFirst()
                let keys = (0..<Int(random.next() * 6)).map { Queue.Own("own\(number).\($0)", pauseAfter: pace) }
                let (answer, swallows): (Queue.Answer, Bool)
                switch random.next() {
                case ..<0.3: (answer, swallows) = (.pass, false)
                case ..<0.4: (answer, swallows) = (.swallow, true)
                case ..<0.5: (answer, swallows) = (.swallowAndHold(1), true)
                case ..<0.6: (answer, swallows) = (.replaceAndHold(keys, 0.3), false)
                case ..<0.9: (answer, swallows) = (.replace(keys, pace: pace, thenEvent: true), false)
                default: (answer, swallows) = (.replace(keys, pace: pace, thenEvent: false), true)
                }
                if queue.answer(number, with: answer, at: now), swallows { swallowed.insert(event) }
            }

            for _ in 0..<40 {
                now += random.next() * 0.06
                take(queue.steps(at: now))
                switch random.next() {
                case ..<0.6:
                    pressed += 1
                    let kind: Queue.Kind = [.press, .question, .other, .press][Int(random.next() * 4)]
                    take(queue.arrive(pressed, kind, at: now))
                case ..<0.8: answerOldestQuestion()
                case ..<0.85: queue.hold(for: 1, at: now)
                case ..<0.9: _ = queue.insert([.init("s1", pauseAfter: pace), .init("s2", pauseAfter: pace)], pace: pace, at: now)
                case ..<0.95: queue.release()
                case ..<0.98: take(queue.flush(at: now))
                default: _ = queue.dropOwnKeys()
                }
                take(queue.steps(at: now))
            }
            // From now on nobody answers and nothing arrives: all that waits comes out by itself.
            var rounds = 0
            while let wait = queue.secondsToNextStep(at: now) {
                now += wait
                take(queue.steps(at: now))
                rounds += 1
                guard rounds < 2000 else { return XCTFail("run \(run): something waits for ever") }
            }
            let wanted = Array(1..<(pressed + 1)).filter { !swallowed.contains($0) }
            guard out == wanted else { return XCTFail("run \(run): \(out) instead of \(wanted)") }
            for correction in Set(sent.filter { $0.hasPrefix("own") }.map { $0.prefix { $0 != "." } }) {
                let places = sent.indices.filter { sent[$0].hasPrefix(correction + ".") }
                guard places.last! - places.first! == places.count - 1 else {
                    return XCTFail("run \(run): a key inside a correction: \(sent)")
                }
            }
        }
    }

    // MARK: Taking a correction back

    func testBackspaceTakesACorrectionBackAndTheNextKeysFollow() {
        var delivery = Delivery(patience: 0.5)
        var field = "it is time "
        func apply(_ steps: [Delivery.Step]) {
            for step in steps {
                if case .send(let key) = step { if key.isBackspace { field.removeLast() } else { field += key.text! } }
                if case .pass(let e) = step, e.down { field += e.text }
            }
        }
        apply(delivery.arrive(Pressed(text: "\u{8}"), .question, at: 1))
        apply(delivery.arrive(Pressed(text: "o"), .press, at: 1.005))
        let keys = CorrectionKeys.replacing("time ", with: "tme ", layout: us)
        XCTAssertEqual(keys.map { $0.text ?? "<" }.joined(), "<<<<me ")
        XCTAssertTrue(delivery.answer(1, with: .replace(keys.map { .init($0) }, pace: 0, thenEvent: false), at: 1.01))
        apply(delivery.steps(at: 1.01))
        XCTAssertEqual(field, "it is tme o")
    }

    // MARK: Applying a suggestion

    func testKeysWaitWhileASuggestionIsApplied() {
        var delivery = Delivery(patience: 0.5)
        let accept = Pressed(text: "option-tab"), space = Pressed(text: " "), s = Pressed(text: "s")
        _ = delivery.arrive(accept, .question, at: 1)
        XCTAssertTrue(delivery.answer(1, with: .swallowAndHold(1), at: 1))
        XCTAssertTrue(delivery.steps(at: 1).isEmpty)
        XCTAssertTrue(delivery.arrive(space, .question, at: 1.02).isEmpty, "nobody is asked about held keys")
        XCTAssertTrue(delivery.arrive(s, .press, at: 1.03).isEmpty)
        XCTAssertTrue(delivery.insert([.init(.backspace), .init(.backspace)], pace: 0, at: 1.1))
        XCTAssertEqual(delivery.steps(at: 1.1).count, 2, "the keys of the suggestion go out, the others still wait")
        delivery.release()
        let steps = delivery.steps(at: 1.1)
        guard steps.count == 1, case .ask(space, 2) = steps[0] else { return XCTFail("\(steps)") }
    }

    func testHeldKeysAreGivenBackWhenTheSuggestionTakesTooLong() {
        var delivery = Delivery(patience: 0.5)
        delivery.hold(for: 1, at: 1)
        _ = delivery.arrive(Pressed(text: "a"), .press, at: 1.2)
        XCTAssertEqual(delivery.secondsToNextStep(at: 1.2)!, 0.8, accuracy: 1e-9)
        XCTAssertEqual(delivery.steps(at: 2).count, 2)
        XCTAssertFalse(delivery.insert([.init(.backspace)], pace: 0, at: 2), "too late: the text is not what these keys were made for")
        XCTAssertTrue(delivery.steps(at: 2).isEmpty)
    }

    func testASuggestionGoesBehindACorrectionThatIsStillBeingTyped() {
        var delivery = Delivery(patience: 0.5)
        _ = delivery.arrive(Pressed(text: " "), .question, at: 1)
        _ = delivery.answer(1, with: .replace([.init(.backspace, pauseAfter: 0.015), .init(.backspace, pauseAfter: 0.015)], pace: 0.015, thenEvent: true), at: 1)
        _ = delivery.steps(at: 1)
        _ = delivery.arrive(Pressed(text: "x"), .press, at: 1.001)
        delivery.hold(for: 1, at: 1.002)
        let own = CorrectionKey(keyCode: 0, text: "suggestion")
        XCTAssertTrue(delivery.insert([.init(own, pauseAfter: 0.015)], pace: 0.015, at: 1.003))
        delivery.release()
        var order: [String] = []
        for t in stride(from: 1.004, to: 1.2, by: 0.004) {
            for step in delivery.steps(at: t) {
                if case .send(let key) = step { order.append(key.text ?? "<") }
                if case .pass(let e) = step { order.append(e.text) }
            }
        }
        XCTAssertEqual(order, ["<", " ", "suggestion", "x"])
    }

    // MARK: Return that waits for the letters in front of it

    /// Return right behind the keys of a fix sent "on my way ho" in Messages, and the "me" of "home" landed in the next message.
    ///
    /// Fails without: `.held` in `steps(at:)`.
    func testReturnWaitsUntilTheFixIsInTheText() {
        var delivery = Delivery(patience: 0.5)
        let enter = Pressed(text: "return"), o = Pressed(text: "o"), k = Pressed(text: "k")
        _ = delivery.arrive(enter, .returnKey, at: 1)
        XCTAssertTrue(delivery.answer(1, with: .replaceAndHold(CorrectionKeys.replacing("hoem", with: "home", layout: us).map { .init($0) }, 0.3), at: 1.01))
        let fix = delivery.steps(at: 1.01)
        XCTAssertEqual(fix.count, 4, "two Backspaces and two letters go out at once, and Return does not")
        for step in fix { guard case .send = step else { return XCTFail("\(step)") } }
        XCTAssertTrue(delivery.arrive(o, .press, at: 1.03).isEmpty, "what is typed meanwhile belongs to the next message")
        delivery.release()
        var out: [Pressed] = []
        for time in [1.05, 1.1, 1.2] {
            for step in delivery.steps(at: time) { if case .pass(let event) = step { out.append(event) } }
        }
        for step in delivery.arrive(k, .press, at: 1.3) { if case .pass(let event) = step { out.append(event) } }
        XCTAssertEqual(out, [enter, o, k])
    }

    func testReturnGoesOnByItselfWhenNobodyLetsItGo() throws {
        var delivery = Delivery(patience: 0.5)
        _ = delivery.arrive(Pressed(text: "return"), .returnKey, at: 1)
        _ = delivery.answer(1, with: .replaceAndHold([.init(.backspace)], 0.3), at: 1)
        XCTAssertEqual(delivery.steps(at: 1).count, 1)
        XCTAssertEqual(try XCTUnwrap(delivery.secondsToNextStep(at: 1)), 0.3, accuracy: 1e-9)
        guard case .pass? = delivery.steps(at: 1.3).first else { return XCTFail("Return is lost") }
    }

    /// Return waits first, and its fix is found while it does.
    ///
    /// Fails without: `.held` in `insert`, `holdOn`.
    func testAFixGoesInFrontOfAReturnThatWaits() {
        var delivery = Delivery(patience: 0.5)
        let enter = Pressed(text: "return"), o = Pressed(text: "o")
        _ = delivery.arrive(enter, .returnKey, at: 1)
        XCTAssertTrue(delivery.answer(1, with: .replaceAndHold([], 0.3), at: 1))
        XCTAssertTrue(delivery.steps(at: 1).isEmpty)
        XCTAssertTrue(delivery.arrive(o, .press, at: 1.1).isEmpty)
        XCTAssertTrue(delivery.holdOn(for: 9, at: 1.2))
        XCTAssertTrue(delivery.holdOn(for: 0.3, at: 1.2), "a shorter wait is the one that counts")
        XCTAssertTrue(delivery.insert([.init(.backspace)], pace: 0, at: 1.4))
        XCTAssertEqual(delivery.steps(at: 1.4).count, 1)
        XCTAssertEqual(delivery.ownKeysSent?.count, 1)
        // Nobody says anything any more: Return goes, the next letter behind it, and nothing of WriteRight's own behind that
        var out = delivery.steps(at: 1.51)
        XCTAssertFalse(delivery.holdOn(for: 0.3, at: 1.52))
        XCTAssertFalse(delivery.insert([.init(.backspace)], pace: 0, at: 1.52))
        out += delivery.steps(at: 1.6)
        XCTAssertEqual(out.compactMap { if case .pass(let event) = $0 { return event } else { return nil } }, [enter, o])
    }

    /// The keys of its fix want a distance: a Return that is let go keeps it.
    ///
    /// Fails without: `returnNotBefore` for `.held`, in `steps(at:)` and in `secondsToNextStep`.
    func testAReturnThatIsLetGoKeepsItsDistance() throws {
        var delivery = Delivery(patience: 0.5)
        let enter = Pressed(text: "return")
        _ = delivery.arrive(enter, .returnKey, at: 1)
        XCTAssertTrue(delivery.answer(1, with: .replaceAndHold([.init(.backspace, returnAfter: 0.24)], 1), at: 1))
        XCTAssertEqual(delivery.steps(at: 1).count, 1)
        delivery.release()
        XCTAssertTrue(delivery.steps(at: 1.1).isEmpty)
        XCTAssertEqual(try XCTUnwrap(delivery.secondsToNextStep(at: 1.1)), 0.14, accuracy: 1e-9)
        guard case .pass(enter)? = delivery.steps(at: 1.25).first else { return XCTFail("Return is lost") }
    }

    /// Fails without: the count that begins again after a while.
    func testTheKeysOfOneFixAreCounted() {
        var delivery = Delivery(patience: 0.5)
        for (number, time) in [(1, 1.0), (2, 1.5)] {
            _ = delivery.arrive(Pressed(text: " "), .question, at: time)
            _ = delivery.answer(number, with: .replace([.init(.backspace, pauseAfter: 0.02), .init(.backspace)], pace: 0.02, thenEvent: true), at: time)
            for step in 0...4 { _ = delivery.steps(at: time + Double(step) * 0.02) }
            XCTAssertEqual(delivery.ownKeysSent?.count, 2)
            XCTAssertEqual(delivery.ownKeysSent?.at ?? 0, time + 0.02, accuracy: 0.001)
        }
    }

    /// The app stands still right behind a fix at the last Space, and so does WriteRight, which asks it for its text. Return, which nobody
    /// decides about meanwhile, would get in front of the last keys of the fix.
    ///
    /// Fails without: `giveUp`.
    func testReturnDoesNotGoByItselfWhileAFixIsOnItsWay() throws {
        for (overtakes, sentBefore, patience) in [(true, 0.1, 0.99), (false, 0.1, 0.5), (true, 3, 0.5)] {
            var delivery = Delivery(patience: 0.5)
            delivery.returnOvertakes = overtakes
            let sent = 10 - sentBefore
            _ = delivery.arrive(Pressed(text: " "), .question, at: sent)
            _ = delivery.answer(1, with: .replace([.init(.backspace), .init(.backspace), .init(.backspace)], pace: 0, thenEvent: false), at: sent)
            XCTAssertEqual(delivery.steps(at: sent).count, 3)
            _ = delivery.arrive(Pressed(text: "return"), .returnKey, at: 10)
            XCTAssertEqual(try XCTUnwrap(delivery.secondsToNextStep(at: 10)), patience, accuracy: 1e-9)
            XCTAssertTrue(delivery.steps(at: 10 + patience - 0.01).isEmpty)
            guard case .pass? = delivery.steps(at: 10 + patience + 0.01).first else { return XCTFail("Return is lost") }
        }
    }

    // MARK: Which keys a correction is made of

    func testOnlyWhatDiffersIsTypedAndEveryLetterIsAKey() throws {
        let layout = KeyboardLayoutKeyCodes.typingKeys(layout: try inputSource("com.apple.keylayout.US"))
        XCTAssertEqual(CorrectionKeys.replacing("tme", with: "time", layout: layout), [
            .backspace, .backspace,
            CorrectionKey(keyCode: 34, text: "i"), CorrectionKey(keyCode: 46, text: "m"), CorrectionKey(keyCode: 14, text: "e")
        ])
        XCTAssertEqual(CorrectionKeys.replacing("im", with: "I'm", layout: layout), [
            .backspace, .backspace,
            CorrectionKey(keyCode: 34, shift: true, text: "I"), CorrectionKey(keyCode: 39, text: "'"), CorrectionKey(keyCode: 46, text: "m")
        ])
        XCTAssertEqual(CorrectionKeys.replacing("th", with: "the", layout: layout), [CorrectionKey(keyCode: 14, text: "e")])
        XCTAssertEqual(layout["."], LayoutKey(keyCode: 47, shift: false), "not the one on the number pad")
        XCTAssertEqual(layout["?"], LayoutKey(keyCode: 44, shift: true))
        XCTAssertNil(layout["\r"])
        // No key types these: they go as text
        XCTAssertEqual(CorrectionKeys.typing("👍🏽é", layout: layout), [CorrectionKey(keyCode: 0, text: "👍🏽"), CorrectionKey(keyCode: 0, text: "é")])
    }

    func testTheKeysFollowTheKeyboardLayout() throws {
        let french = KeyboardLayoutKeyCodes.typingKeys(layout: try inputSource("com.apple.keylayout.French"))
        XCTAssertEqual(french["a"], LayoutKey(keyCode: 12, shift: false))
        XCTAssertEqual(french["1"], LayoutKey(keyCode: 18, shift: true))
        XCTAssertEqual(french["é"]?.shift, false)
        XCTAssertNil(french["^"], "a dead key types nothing by itself")
        let dvorak = KeyboardLayoutKeyCodes.typingKeys(layout: try inputSource("com.apple.keylayout.Dvorak"))
        XCTAssertEqual(dvorak["e"], LayoutKey(keyCode: 2, shift: false))
    }

    private func inputSource(_ id: String) throws -> TISInputSource {
        let filter = [kTISPropertyInputSourceID as String: id] as CFDictionary
        guard let list = TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource], let first = list.first else {
            throw XCTSkip("This Mac does not have the layout \(id)")
        }
        return first
    }

    /// The same numbers in every run.
    private struct Random {
        var state: UInt64
        init(_ seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 | 1 }
        mutating func next() -> Double {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return Double(state >> 11) / Double(1 << 53)
        }
    }
}
