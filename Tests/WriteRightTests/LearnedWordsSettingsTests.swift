import XCTest
@testable import WriteRightCore

/// Where learned words are kept: in the personal dictionary, with a marker next to it.
final class LearnedWordsSettingsTests: XCTestCase {
    private let day = Date(timeIntervalSinceReferenceDate: 820_000_000)

    /// Fails without: `AppSettings.learnWord` (the word goes into the dictionary and gets its
    /// marker) and the loading of "wr.learnedWords" in `AppSettings.init`.
    func testALearnedWordIsStoredWithTheDayAndTheWay() throws {
        let defaults = try TestDefaults.make(self)
        let settings = AppSettings(defaults: defaults)
        XCTAssertTrue(settings.learnedWords.isEmpty)

        XCTAssertTrue(settings.learnWord("Bnext", source: .putBack, at: day))
        XCTAssertTrue(settings.personalDictionary.contains("bnext"), "kept in lower case, like every dictionary word")
        XCTAssertEqual(settings.learnedWords["bnext"], LearnedWord(learnedAt: day, source: .putBack))
        // The words that came with the app are still there.
        XCTAssertTrue(settings.personalDictionary.isSuperset(of: AppSettings.defaultPersonalDictionary))

        let reopened = AppSettings(defaults: defaults)
        XCTAssertTrue(reopened.personalDictionary.contains("bnext"))
        XCTAssertEqual(reopened.learnedWords, ["bnext": LearnedWord(learnedAt: day, source: .putBack)])

        // In the settings it is plain to read: the word, the day and the way.
        let stored = try XCTUnwrap(defaults.object(forKey: "wr.learnedWords") as? [String: [String: Any]])
        XCTAssertEqual(Array(stored.keys), ["bnext"])
        XCTAssertEqual(stored["bnext"]?["at"] as? Date, day)
        XCTAssertEqual(stored["bnext"]?["how"] as? String, "putBack")

        // The real settings store is a property list. Written as one and read back (in memory,
        // no file), the learned word is still there.
        XCTAssertTrue(PropertyListSerialization.propertyList(stored, isValidFor: .binary))
        let written = try PropertyListSerialization.data(fromPropertyList: stored, format: .binary, options: 0)
        let readBack = try PropertyListSerialization.propertyList(from: written, options: [], format: nil)
        let fresh = MemoryDefaults()
        fresh.set(["bnext"], forKey: "wr.personalDictionary")
        fresh.set(readBack, forKey: "wr.learnedWords")
        XCTAssertEqual(
            AppSettings(defaults: fresh).learnedWords,
            ["bnext": LearnedWord(learnedAt: day, source: .putBack)]
        )
    }

    /// A rejection that is not enough to learn a word waits for the next one, also across a
    /// restart. What is kept for it: the word, a count and the time. Nothing of the text around it.
    ///
    /// Fails without: `AppSettings.pendingRejections`.
    func testARejectionThatWaitsIsStoredAsTheWordACountAndTheTime() throws {
        let defaults = try TestDefaults.make(self)
        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.pendingRejections, [:])
        XCTAssertNil(defaults.object(forKey: "wr.pendingRejections"))

        settings.pendingRejections = [
            "bnext": RejectionMemory.Pending(points: 1, weakPoints: 1, since: day),
            "teh": RejectionMemory.Pending(points: 2, since: day),
        ]
        let stored = try XCTUnwrap(defaults.object(forKey: "wr.pendingRejections") as? [String: [String: Any]])
        XCTAssertEqual(stored.keys.sorted(), ["bnext", "teh"])
        XCTAssertEqual(stored["bnext"]?.keys.sorted(), ["points", "since", "weak"])
        XCTAssertTrue(PropertyListSerialization.propertyList(stored, isValidFor: .binary))

        let reopened = AppSettings(defaults: defaults)
        XCTAssertEqual(reopened.pendingRejections, [
            "bnext": RejectionMemory.Pending(points: 1, weakPoints: 1, since: day),
            "teh": RejectionMemory.Pending(points: 2, since: day),
        ])
        // It is no word of the dictionary yet.
        XCTAssertFalse(reopened.personalDictionary.contains("bnext"))
        XCTAssertTrue(reopened.learnedWords.isEmpty)

        // Nothing waiting: nothing stored.
        reopened.pendingRejections = [:]
        XCTAssertNil(defaults.object(forKey: "wr.pendingRejections"))

        // What cannot be a count is ignored.
        defaults.set(
            [
                "bnext": ["points": 1, "since": day],
                "nothing": ["points": 0, "since": day],
                "noday": ["points": 1],
                "text": "we move to bnext",
            ] as [String: Any],
            forKey: "wr.pendingRejections"
        )
        XCTAssertEqual(
            AppSettings(defaults: defaults).pendingRejections,
            ["bnext": RejectionMemory.Pending(points: 1, weakPoints: 0, since: day)]
        )
    }

    /// Both times are stored to the second: the learned words are listed with the latest first, and
    /// the week of a waiting rejection runs from its moment. The documents have to say that, not
    /// only that the day is kept.
    ///
    /// Fails without: "day and time" in README, SECURITY.md and CHANGELOG.
    func testTheDocumentsSayThatTheTimeIsStoredToo() throws {
        let defaults = MemoryDefaults()
        let settings = AppSettings(defaults: defaults)
        let moment = day.addingTimeInterval(4_321)
        settings.learnWord("bnext", source: .putBack, at: moment)
        settings.pendingRejections = ["peece": RejectionMemory.Pending(points: 1, since: moment)]
        let learned = try XCTUnwrap(defaults.object(forKey: "wr.learnedWords") as? [String: [String: Any]])
        let waiting = try XCTUnwrap(defaults.object(forKey: "wr.pendingRejections") as? [String: [String: Any]])
        XCTAssertEqual(learned["bnext"]?["at"] as? Date, moment)
        XCTAssertEqual(waiting["peece"]?["since"] as? Date, moment)

        for document in ["README.md", "SECURITY.md", "CHANGELOG.md"] {
            let text = try RepositoryFiles.text(of: document)
            XCTAssertTrue(text.contains("with the day, the time and the way it was learned"), document)
            XCTAssertTrue(text.contains("with a count and the day and time"), document)
            XCTAssertFalse(text.contains("a count and the day of the first rejection"), document)
        }
    }

    /// The counts handed back at a start stay bounded, whatever the settings hold.
    ///
    /// Fails without: the limit in `RejectionMemory.init(pending:)`.
    func testTheCountsHandedBackAtAStartAreBounded() {
        var many: [String: RejectionMemory.Pending] = [:]
        for index in 0..<200 {
            many["word\(index)"] = RejectionMemory.Pending(
                points: 1, weakPoints: 5, since: day.addingTimeInterval(TimeInterval(index))
            )
        }
        many["none"] = RejectionMemory.Pending(points: 0, since: day)
        let memory = RejectionMemory(pending: many)
        XCTAssertEqual(memory.countedWordCount, RejectionMemory.countedWordsCapacity)
        XCTAssertNotNil(memory.pending["word199"], "the newest are kept")
        XCTAssertNil(memory.pending["word0"])
        XCTAssertNil(memory.pending["none"])
        XCTAssertEqual(memory.pending["word199"]?.weakPoints, 1, "never more weak than counted")
    }

    /// Fails without: the guard in `learnWord` that leaves a word alone that is in the dictionary
    /// already. A word added by hand must not turn into a learned one.
    func testAWordAddedByHandIsNotMarkedAsLearned() throws {
        let settings = AppSettings(defaults: try TestDefaults.make(self))
        settings.addPersonalWord("Orbix")
        XCTAssertNil(settings.learnedWords["orbix"])
        XCTAssertFalse(settings.learnWord("orbix", source: .putBack, at: day), "nothing to learn")
        XCTAssertNil(settings.learnedWords["orbix"])
        XCTAssertFalse(settings.learnWord("  ", source: .putBack, at: day))
        // A word of the built-in list is not a learned one either.
        XCTAssertFalse(settings.learnWord("gemma", source: .dismissed, at: day))
        XCTAssertTrue(settings.learnedWords.isEmpty)
    }

    /// Fails without: the pruning in the `didSet` of `personalDictionary`. Removing a word in the
    /// Dictionary tab calls `removePersonalWord`, and that must un-learn it.
    func testRemovingAWordUnlearnsIt() throws {
        let defaults = try TestDefaults.make(self)
        let settings = AppSettings(defaults: defaults)
        settings.learnWord("bnext", source: .putBack, at: day)
        settings.learnWord("orbix", source: .dismissed, at: day)

        settings.removePersonalWord("BNEXT")
        XCTAssertFalse(settings.personalDictionary.contains("bnext"))
        XCTAssertEqual(Array(settings.learnedWords.keys), ["orbix"])

        let reopened = AppSettings(defaults: defaults)
        XCTAssertFalse(reopened.personalDictionary.contains("bnext"))
        XCTAssertEqual(Array(reopened.learnedWords.keys), ["orbix"])
        XCTAssertEqual(reopened.learnedWords["orbix"]?.source, .dismissed)

        // Whichever way a word leaves the dictionary, its marker goes with it.
        settings.personalDictionary = ["plain"]
        XCTAssertTrue(settings.learnedWords.isEmpty)
        XCTAssertTrue(AppSettings(defaults: defaults).learnedWords.isEmpty)
    }

    /// Fails without: `unlearnWord` looking at the marker first. It is what takes a lesson back,
    /// and it must never remove a word the person added.
    func testUnlearningLeavesWordsAddedByHandAlone() throws {
        let settings = AppSettings(defaults: try TestDefaults.make(self))
        settings.addPersonalWord("orbix")
        settings.learnWord("bnext", source: .putBack, at: day)

        XCTAssertFalse(settings.unlearnWord("orbix"))
        XCTAssertTrue(settings.personalDictionary.contains("orbix"))
        XCTAssertTrue(settings.unlearnWord("bnext"))
        XCTAssertFalse(settings.personalDictionary.contains("bnext"))
        XCTAssertTrue(settings.learnedWords.isEmpty)
        XCTAssertFalse(settings.unlearnWord("bnext"), "already gone")
    }

    /// Fails without: the filter in `AppSettings.init` and the careful reading in
    /// `learnedWords(fromStored:)`. Settings are a file anybody can edit.
    func testAMarkerWithoutItsWordOrWithoutADayIsIgnored() throws {
        let defaults = try TestDefaults.make(self)
        defaults.set(["bnext", "orbix"], forKey: "wr.personalDictionary")
        defaults.set(
            [
                "bnext": ["at": day, "how": "putBack"],
                "gone": ["at": day, "how": "putBack"],     // not in the dictionary
                "orbix": ["how": "dismissed"],             // no day
                "broken": "not a record"
            ] as [String: Any],
            forKey: "wr.learnedWords"
        )
        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.learnedWords, ["bnext": LearnedWord(learnedAt: day, source: .putBack)])
        XCTAssertEqual(settings.personalDictionary, ["bnext", "orbix"])
    }

    /// Fails without: `LearnedWordsList`, the texts of the "Learned" list in the Dictionary tab.
    func testTheDictionaryTabSaysHowAWordWasLearned() throws {
        XCTAssertEqual(LearnedWord.Source.putBack.explanation, "Learned when you undid a correction")
        XCTAssertEqual(LearnedWord.Source.dismissed.explanation, "Learned when you dismissed its suggestion")

        let english = Locale(identifier: "en_US")
        let utc = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let noon = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-03-09T12:00:00Z"))
        XCTAssertEqual(
            LearnedWordsList.note(for: LearnedWord(learnedAt: noon, source: .putBack), locale: english, timeZone: utc),
            "Learned when you undid a correction · Mar 9, 2026"
        )
        // The one line that says how to teach a word.
        XCTAssertTrue(LearnedWordsList.howToTeach.hasPrefix("Press Delete right after WriteRight changes a word, then keep typing"))
        XCTAssertFalse(LearnedWordsList.howToTeach.contains("\n"))
    }
}
