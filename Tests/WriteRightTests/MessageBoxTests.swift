import XCTest
@testable import WriteRightCore

/// The box of a message in an app that was made for the iPad, as Messages is one: letters and Backspaces are put into the text one
/// after the other, and Return sends what is there when it arrives.
@MainActor
final class MessageBoxTests: XCTestCase {
    private typealias Delivery = KeyDelivery<String, CorrectionKey>
    private static let layout: [Character: LayoutKey] = Dictionary(
        uniqueKeysWithValues: "abcdefghijklmnopqrstuvwxyz' .".enumerated().map { ($1, LayoutKey(keyCode: UInt16($0), shift: false)) }
    )

    /// Such a box, with a clock of its own.
    private final class Box: BoxToTypeIn {
        /// Read from a real box of this kind: 0.008 to 0.013 for each.
        var perKey: TimeInterval = 0.011
        /// From when until when its app is busy with something else, and whether it says what is in the box meanwhile.
        var busy: Range<TimeInterval> = 0..<0
        var answersWhileBusy = true
        /// What the system makes of the text when a change has come in.
        var system: (String) -> String = { $0 }
        /// How many changes are typed before another app comes to the front.
        var changesInFront = Int.max

        private(set) var now: TimeInterval = 1
        private(set) var content: NSMutableString
        private(set) var selected: NSRange
        private(set) var sent: [String] = []
        private(set) var typedElsewhere = ""
        private var coming: [(key: CorrectionKey, at: TimeInterval)] = []
        private var changes = 0

        init(_ text: String, caret: Int? = nil) {
            content = NSMutableString(string: text)
            selected = NSRange(location: caret ?? text.utf16.count, length: 0)
        }

        func take(_ key: CorrectionKey) {
            var at = max(now, coming.last?.at ?? 0) + perKey
            if busy.contains(at) { at = busy.upperBound + perKey }
            coming.append((key, at))
        }

        private func work() {
            while let next = coming.first, next.at <= now {
                coming.removeFirst()
                if next.key.isBackspace, selected.length == 0 {
                    guard selected.location > 0 else { continue }
                    selected = NSRange(location: selected.location - 1, length: 1)
                }
                let new = next.key.text ?? ""
                content.replaceCharacters(in: selected, with: new)
                selected = NSRange(location: selected.location + new.utf16.count, length: 0)
                if coming.isEmpty { content = NSMutableString(string: system(content as String)) }
            }
        }

        private func answer<T>(_ value: () -> T) -> T? {
            if busy.contains(now), !answersWhileBusy {
                // The question waits, and is given up after a while
                let end = min(now + 0.35, busy.upperBound), isGivenUp = end < busy.upperBound
                now = end
                if isGivenUp { return nil }
            }
            work()
            return value()
        }

        var text: String? { answer { content as String } }
        var textBeforeCaret: String? { answer { content.substring(to: selected.location) } }

        func passes(_ seconds: TimeInterval = 0.004) {
            now += seconds
            work()
        }

        func pause() async { passes() }

        func returnKey() {
            work()
            sent.append(content as String)
            (content, selected) = ("", NSRange(location: 0, length: 0))
        }

        var isInFront: Bool { changes < changesInFront }

        func select(_ part: NSRange) -> Bool {
            answer { selected = part } != nil
        }

        func type(_ text: String) -> Bool {
            guard isInFront else {
                typedElsewhere += text
                return true
            }
            changes += 1
            for key in text.isEmpty ? [.backspace] : CorrectionKeys.typing(text, layout: layout) { take(key) }
            return true
        }

        /// The person types on, and everything comes in.
        func typesOn(_ text: String) -> String {
            for key in CorrectionKeys.typing(text, layout: layout) { take(key) }
            passes(3)
            return content as String
        }
    }

    // MARK: Return

    /// Return, as `EventTapController.returnInIPadApp` has it wait: for the letters that are on their way, then for those of its own fix.
    /// - Parameters:
    ///   - box: as it is when Return comes.
    ///   - typed: what was typed, or what it was turned into by `delivery`'s keys.
    private func pressReturn(in box: Box, _ delivery: inout Delivery, typed: String, fix: (word: String, meant: String)? = nil) -> (messages: [String], left: String, after: TimeInterval) {
        let began = box.now
        var number = 0
        func carryOut(_ steps: [Delivery.Step]) {
            for step in steps {
                switch step {
                case .send(let key): box.take(key)
                case .pass: box.returnKey()
                case .ask(_, let asked): number = asked
                case .report: break
                }
            }
        }
        func wait(for letters: LettersOnTheirWay) {
            var letters = letters
            while !letters.haveArrived(box.textBeforeCaret, at: box.now) {
                XCTAssertTrue(delivery.holdOn(for: 1, at: box.now), "Return has gone on by itself")
                box.passes()
                carryOut(delivery.steps(at: box.now))
            }
        }
        carryOut(delivery.arrive("return", .returnKey, at: box.now))
        XCTAssertTrue(delivery.answer(number, with: .replaceAndHold([], 1), at: box.now))
        wait(for: LettersOnTheirWay(untilItEndsWith: typed, behind: delivery.ownKeysSent, at: box.now))
        if let fix {
            let keys = CorrectionKeys.replacing(fix.word, with: fix.meant, layout: Self.layout)
            XCTAssertLessThanOrEqual(keys.count, LettersOnTheirWay.mostKeysBeforeReturn)
            let letters = LettersOnTheirWay(from: typed, until: String(typed.dropLast(fix.word.count)) + fix.meant, keys: keys.count, at: box.now)
            XCTAssertTrue(delivery.holdOn(for: 1, at: box.now) && delivery.insert(keys.map { .init($0) }, pace: 0, at: box.now))
            carryOut(delivery.steps(at: box.now))
            wait(for: letters)
        }
        delivery.release()
        carryOut(delivery.steps(at: box.now))
        let after = box.now - began
        box.passes(3)
        return (box.sent, box.content as String, after)
    }

    private func sent(_ typed: String, _ word: String, _ meant: String, in box: Box) -> (messages: [String], left: String, after: TimeInterval) {
        var delivery = Delivery(patience: 0.5)
        return pressReturn(in: box, &delivery, typed: typed, fix: (word, meant))
    }

    /// Fails without: `.held` in `KeyDelivery.steps(at:)`, and in `KeyDelivery.insert`.
    func testTheWholeMessageIsSentWithTheFixInIt() {
        for (typed, word, meant, whole) in [
            ("on my way hoem", "hoem", "home", "on my way home"),
            ("see you tomorow", "tomorow", "tomorrow", "see you tomorrow"),
            ("can you call me i will be tehre", "tehre", "there", "can you call me i will be there"),
            // (what is certain in the sentence, and the last word with it)
            ("so the key it over tehre", "it over tehre", "is over there", "so the key is over there"),
        ] {
            let box = Box(typed), keys = CorrectionKeys.replacing(word, with: meant, layout: Self.layout).count
            let (messages, left, after) = sent(typed, word, meant, in: box)
            XCTAssertEqual(messages, [whole])
            XCTAssertEqual(left, "", "nothing of it lands in the next message")
            XCTAssertLessThan(after, Double(keys) * box.perKey + 0.03, "no longer than its keys take")
        }
    }

    /// What happened before: this is why Return waits.
    func testReturnRightBehindTheKeysCutsTheMessage() {
        let box = Box("on my way hoem")
        for key in CorrectionKeys.replacing("hoem", with: "home", layout: Self.layout) { box.take(key) }
        box.returnKey()
        box.passes(1)
        XCTAssertNotEqual(box.sent, ["on my way home"])
        XCTAssertNotEqual(box.content, "")
    }

    /// Fails without: the number of keys in `LettersOnTheirWay.longestWait`.
    func testALongFixIsWaitedForAsWell() {
        let typed = "i have to wrok tomorrow morning"
        for perKey in [0.008, 0.013, 0.025, 0.04] {
            let box = Box(typed)
            box.perKey = perKey
            let (messages, left, _) = sent(typed, "wrok tomorrow morning", "work tomorrow morning", in: box)
            XCTAssertEqual(messages, ["i have to work tomorrow morning"], "\(perKey)")
            XCTAssertEqual(left, "")
        }
    }

    /// Fails without: the infinite `atFirst` in `LettersOnTheirWay` (the text has not moved yet), and `longestStep` (an app that does not
    /// answer does not stand still). And without: `longestGap` of 0.3 seconds, it was 0.15 (one letter that comes late).
    func testAnAppThatIsBusyIsWaitedFor() {
        for answers in [true, false] {
            for (from, seconds) in [(0.0, 0.16), (0.0, 0.2), (0.0, 0.5), (0.0, 0.9), (0.025, 0.14), (0.025, 0.25), (0.025, 0.3), (0.025, 0.5)] where answers == false || from == 0 || seconds < 0.3 {
                let box = Box("on my way hoem")
                (box.busy, box.answersWhileBusy) = ((1 + from)..<(1 + from + seconds), answers)
                let (messages, left, after) = sent("on my way hoem", "hoem", "home", in: box)
                XCTAssertEqual(messages, ["on my way home"], "busy from \(from) for \(seconds), answers \(answers)")
                XCTAssertEqual(left, "")
                XCTAssertLessThan(after, from + seconds + 0.1)
            }
        }
    }

    /// The word further back was mended at the last Space, with everything behind it typed again, and Return follows at once. The end of
    /// the text is as it has to be before the first Backspace has come in.
    ///
    /// Fails without: the number of own keys in what `LettersOnTheirWay(untilItEndsWith:)` compares, and `standsStillAtFirst`.
    func testReturnRightBehindALongFixAtTheSpace() {
        for busy in [0, 0.2, 0.5] {
            for answers in [true, false] {
                let box = Box("i have to wrok tomorrow morning")
                (box.busy, box.answersWhileBusy) = (1..<(1 + busy), answers)
                var delivery = Delivery(patience: 0.5)
                _ = delivery.arrive("space", .question, at: box.now)
                let keys = CorrectionKeys.replacing("wrok tomorrow morning", with: "work tomorrow morning", layout: Self.layout)
                XCTAssertTrue(delivery.answer(1, with: .replace(keys.map { .init($0) }, pace: 0, thenEvent: false), at: box.now))
                for case .send(let key) in delivery.steps(at: box.now) { box.take(key) }
                XCTAssertEqual(delivery.ownKeysSent?.count, keys.count)
                box.passes(0.001)
                // (an app that answers, and has still not begun to take a key after 0.3 seconds: that is not known from any)
                if answers, busy > 0.3 { continue }
                let (messages, left, _) = pressReturn(in: box, &delivery, typed: "i have to work tomorrow morning")
                XCTAssertEqual(messages, ["i have to work tomorrow morning"], "busy for \(busy), answers \(answers)")
                XCTAssertEqual(left, "")
            }
        }
    }

    /// The system has put a word of its own in, and the text never becomes what it was meant to be. Return goes all the same, and soon.
    func testReturnGoesWhereTheSystemHasItsOwnWord() {
        let box = Box("the dog is okay")
        var delivery = Delivery(patience: 0.5)
        let (messages, _, after) = pressReturn(in: box, &delivery, typed: "the dog is okya")
        XCTAssertEqual(messages, ["the dog is okay"])
        XCTAssertLessThan(after, 0.1)
    }

    // MARK: Suggestions

    /// - Returns: what came of it, the text with "|" for the cursor, and the text when the person has typed on.
    private func accept(_ typed: String, _ meant: String, in box: Box, caret: Int? = nil, thenType more: String = " and") async throws -> (TextChange.Outcome, String, String) {
        let changes = try XCTUnwrap(TextChange.changes(from: typed, to: meant))
        let outcome = await TextChange.type(changes, into: box, holding: typed, caret: caret ?? typed.utf16.count)
        XCTAssertEqual(box.selected.length, 0, "nothing stays selected, or the next letter would take it away")
        let shown = NSMutableString(string: box.content as String)
        shown.insert("|", at: box.selected.location)
        return (outcome, shown as String, box.typesOn(more))
    }

    /// Fails without: the changes in `TextChange.caret`. From the old and the new text the cursor came out in front of the letters that were added.
    func testTheCursorStandsBehindWhatCameInAtIt() async throws {
        for (typed, meant, on) in [
            ("i need two apple", "i need two apples", "i need two apples and"),
            ("yesterday we walk", "yesterday we walked", "yesterday we walked and"),
            ("i love you to", "i love you too", "i love you too and"),
            ("we was at the beach", "we were at the beach", "we were at the beach and"),
            ("she have a car and we was late", "she has a car and we were late", "she has a car and we were late and"),
            ("i saw him him", "i saw him", "i saw him and"),
        ] {
            let (outcome, shown, typedOn) = try await accept(typed, meant, in: Box(typed))
            XCTAssertEqual(outcome, .done)
            XCTAssertEqual(shown, meant + "|")
            XCTAssertEqual(typedOn, on)
        }
    }

    func testTheCursorStaysBehindTheSameLetterElsewhere() {
        func place(_ typed: String, _ meant: String) throws -> String {
            let caret = (typed as NSString).range(of: "|").location, old = typed.replacingOccurrences(of: "|", with: "")
            let text = NSMutableString(string: meant)
            text.insert("|", at: TextChange.caret(caret, after: try XCTUnwrap(TextChange.changes(from: old, to: meant))))
            return text as String
        }
        XCTAssertEqual(try place("she have a car |and we was late", "she has a car and we were late"), "she has a car |and we were late")
        XCTAssertEqual(try place("|she have a car", "she has a car"), "|she has a car")
        XCTAssertEqual(try place("we wa|s late", "we were late"), "we were| late", "in the word that goes: behind the new one")
        XCTAssertEqual(try place("two apple| and a pear", "two apples and a pear"), "two apples| and a pear")
        XCTAssertEqual(try place("🎉 she dont| come", "🎉 she doesn't come"), "🎉 she doesn't| come")
    }

    /// Fix Now with the sentence selected: the end of what was selected is given for the cursor.
    func testTheCursorStandsBehindASentenceThatWasSelected() async throws {
        let typed = "hey robin she dont want to come", box = Box(typed)
        _ = box.select(NSRange(location: 0, length: typed.utf16.count))
        let (outcome, shown, _) = try await accept(typed, "hey robin she doesn't want to come", in: box)
        XCTAssertEqual(outcome, .done)
        XCTAssertEqual(shown, "hey robin she doesn't want to come|")
    }

    /// Fails without: the infinite `atFirst` in `LettersOnTheirWay`, the patience of `TextChange.type` with a box that does not answer.
    func testABusyAppIsNoFailure() async throws {
        for answers in [true, false] {
            for busy in [0.18, 0.5, 0.8] {
                let typed = "she have a car and we was late", box = Box(typed)
                (box.busy, box.answersWhileBusy) = (1..<(1 + busy), answers)
                let (outcome, _, typedOn) = try await accept(typed, "she has a car and we were late", in: box)
                XCTAssertEqual(outcome, .done, "busy for \(busy), answers \(answers)")
                XCTAssertEqual(typedOn, "she has a car and we were late and")
            }
        }
    }

    /// Fails without: `.partly`, and the cursor that is put back whatever comes of it.
    func testAPartOfItIsSaidToBeAPart() async throws {
        let typed = "she have a car and we was late", meant = "she has a car and we were late"
        // The system puts a word of its own in
        let box = Box(typed)
        box.system = { $0.replacingOccurrences(of: "were", with: "where") }
        let (outcome, shown, typedOn) = try await accept(typed, meant, in: box)
        XCTAssertEqual(outcome, .partly)
        XCTAssertEqual(shown, "she have a car and we where late|")
        XCTAssertEqual(typedOn, "she have a car and we where late and")
        // Nothing could be selected
        let dead = Box(typed)
        (dead.busy, dead.answersWhileBusy) = (1..<9, false)
        let (none, _, _) = try await accept(typed, meant, in: dead)
        XCTAssertEqual(none, .untouched)
    }

    /// Fails without: the two looks at `isInFront`.
    func testNothingIsTypedIntoAnAppThatCameToTheFront() async throws {
        let typed = "she have a car and we was late", box = Box(typed)
        box.changesInFront = 1
        let (outcome, shown, _) = try await accept(typed, "she has a car and we were late", in: box)
        XCTAssertEqual(outcome, .partly)
        XCTAssertEqual(box.typedElsewhere, "")
        XCTAssertEqual(shown, "she have a car and we were late|")
    }

    // MARK: The app

    /// Fails without: each of these places in the app.
    func testTheAppDoesSo() throws {
        let app = try RepositoryFiles.code(of: "Sources/WriteRight/EventTapController.swift")
        func part(_ from: String, _ to: String) throws -> String { try XCTUnwrap(RepositoryFiles.part(of: app, from: from, to: to)) }
        let key = try part("if keyCode == 36 || keyCode == 76 {", "if keyCode == 48 {")
        let waits = try XCTUnwrap(key.range(of: "return KeyDecision(answer: .replaceAndHold([], KeyTap.longestHoldAtReturn))")), others = try XCTUnwrap(key.range(of: "fixBeforeReturn(in: activeBundleId)"))
        XCTAssertLessThan(waits.lowerBound, others.lowerBound)
        XCTAssertTrue(key.contains("returnIsWaiting = true\n                    Task { @MainActor in\n                        await returnInIPadApp(activeBundleId)\n                        returnIsWaiting = false\n                        keyTap?.release()"))
        XCTAssertTrue(app.contains("let holdOn = { keyTap.holdOn(for: KeyTap.longestHoldAtReturn) }"), "one look at an app that stands still takes longer than a second")
        XCTAssertTrue(app.contains("guard byItself.hasAFix(limits), buffer.text == asked, !returnIsWaiting, let keyTap else { return }"), "the same for a fix of the sentence that goes in by itself")
        XCTAssertTrue(app.contains("learner.forgetRecent(butNotWhatWasPutBack: true) // (it has noted a fix that is not made)"), "a word that was put back stays, also when Return could not make another fix")
        XCTAssertTrue(app.contains("keyTap?.setReturnOvertakes(AccessibilityContext.isMadeForIPad(front))"))
        XCTAssertTrue(app.contains("guard !self.returnIsWaiting else { return self.floatingPill.hideAll() }"), "a fix that was asked for before would let Return go in the middle of another")
        let steps = [
            "ReturnInIPadApps.letters(typed: buffer.text, behind: keyTap.ownKeysSent)", "await ReturnInIPadApps.arrival(of: letters, holdOn: holdOn)",
            "keyTap.holdOn(for: KeyTap.patience), let (fix, noteIt) = fixBeforeReturn(in: bundleId)", "keys.count <= LettersOnTheirWay.mostKeysBeforeReturn", "frontmostApplication?.bundleIdentifier == bundleId",
            "replacer.send(keys", "await ReturnInIPadApps.arrival(of: letters, holdOn: holdOn)", "lineEnded()",
        ]
        var rest = try part("private func returnInIPadApp(", "private func lineEnded() {")[...]
        for step in steps { rest = rest[try XCTUnwrap(rest.range(of: step), step).upperBound...] }

        let replacer = try RepositoryFiles.code(of: "Sources/WriteRight/TextReplacer.swift")
        XCTAssertTrue(replacer.contains("isMadeForIPad(NSWorkspace.shared.frontmostApplication) ? .appForIPad : .app"))
        let first = try XCTUnwrap(replacer.range(of: "return await TextChange.type(")), other = try XCTUnwrap(replacer.range(of: "kAXSelectedTextAttribute"))
        XCTAssertLessThan(first.lowerBound, other.lowerBound, "every other way replaces the whole sentence, with the mention in it")
        XCTAssertTrue(replacer.contains("caret: AccessibilityContext.caretLocation(in: element) ?? NSMaxRange(sentence)"))
        XCTAssertTrue(replacer.contains("guard !suggestion.original.contains(TextChange.placeholder) else { return false }"))
        XCTAssertTrue(app.contains("guard TextChange.changes(from: result.original, to: result.corrected) != nil else {"))
        XCTAssertEqual(app.components(separatedBy: "await contextToTypeInto()").count + app.components(separatedBy: "await self.contextToTypeInto()").count, 4)
        XCTAssertEqual(app.components(separatedBy: "aysItIsCopied(outcome, near: context").count, 3)
        let box = try RepositoryFiles.code(of: "Sources/WriteRight/SuggestionInIPadApps.swift")
        XCTAssertTrue(box.contains("NSWorkspace.shared.frontmostApplication?.processIdentifier == app"))
        XCTAssertTrue(box.contains("holdOn() && send(text)"), "letters of the person may have gone on since")

        let fields = try RepositoryFiles.code(of: "Sources/WriteRight/AccessibilityContext.swift")
        XCTAssertTrue(fields.contains("fullValue = readElementText(element).map { withoutProposal($0, caret: caretLoc, in: element) }"))
    }
}
