import Foundation

/// The last few answers to questions about a text, so that nothing is asked twice: the person moves
/// the cursor, turns the wheel, clicks back into the field, and the sentence is still the same.
///
/// The answers hold what somebody wrote. So they are few, they are in memory only, and they are
/// dropped with the conditions they were given under: another model, another start of it, another
/// personal dictionary.
public struct AnswerMemory<Conditions: Equatable, Question: Hashable, Answer> {
    public let capacity: Int
    private var conditions: Conditions?
    /// The oldest first.
    private var answers: [(question: Question, answer: Answer)] = []

    public init(capacity: Int) {
        self.capacity = capacity
    }

    public var count: Int { answers.count }

    /// The answer that was given to `question` under the same conditions.
    public mutating func answer(to question: Question, under now: Conditions) -> Answer? {
        guard conditions == now else {
            forget()
            return nil
        }
        return answers.last { $0.question == question }?.answer
    }

    /// - Parameter asked: the conditions when the question was asked. When they have changed since,
    ///   for the memory another question has set them, and this answer is one of the old ones.
    public mutating func remember(_ answer: Answer, to question: Question, under asked: Conditions) {
        if conditions == nil { conditions = asked }
        guard conditions == asked else { return }
        answers.removeAll { $0.question == question }
        answers.append((question, answer))
        if answers.count > capacity {
            answers.removeFirst(answers.count - capacity)
        }
    }

    public mutating func forget() {
        conditions = nil
        answers.removeAll()
    }
}

/// The answers to the last few texts that were checked: what each of them holds under, and which of
/// them are kept at all.
@MainActor
public final class SentenceAnswers {
    /// An answer holds for one model, one start of it, and the same words to be left alone.
    public struct Conditions: Equatable {
        public let engine: GrammarProofreader.Engine
        /// Another one after every start of the server.
        public let serverKey: String
        public let personalDictionary: Set<String>
        /// The words whose fix the person took back, until WriteRight is quit.
        public let ignoredWords: Set<String>

        public init(
            engine: GrammarProofreader.Engine,
            serverKey: String,
            personalDictionary: Set<String>,
            ignoredWords: Set<String>
        ) {
            self.engine = engine
            self.serverKey = serverKey
            self.personalDictionary = personalDictionary
            self.ignoredWords = ignoredWords
        }
    }

    public static let capacity = 8
    private var memory = AnswerMemory<Conditions, String, GrammarCheckResult?>(capacity: capacity)

    public init() {}

    public var count: Int { memory.count }

    /// The answer to `text`: the one that is known, or the one `find` comes back with.
    /// - Parameters:
    ///   - mayKeep: asked when the answer has come: whether checking is still on, and these are still
    ///     the conditions. While the model worked, either may have changed.
    ///   - find: looks for a new answer, and says whether the next one may be better because the model
    ///     could not be asked about a word. Such an answer is used and not kept: kept, it would come
    ///     back for this text after the model is free again, even when somebody asks for a check.
    public func answer(
        to text: String,
        under conditions: Conditions,
        mayKeep: () -> Bool,
        find: () async throws -> (answer: GrammarCheckResult?, mayGetBetter: Bool)
    ) async throws -> GrammarCheckResult? {
        if let known = memory.answer(to: text, under: conditions) {
            DebugCheck.current?.knowsTheAnswer()
            return known
        }
        let found = try await find()
        if !found.mayGetBetter, !Task.isCancelled, mayKeep() {
            memory.remember(found.answer, to: text, under: conditions)
        }
        return found.answer
    }

    /// The answer that is known, which may be that there is nothing to suggest; nil when there is none.
    public func known(_ text: String, under conditions: Conditions) -> GrammarCheckResult?? {
        memory.answer(to: text, under: conditions)
    }

    public func forget() {
        memory.forget()
    }
}

/// Remembers what a judge said about a word in a sentence.
///
/// The instant typo fixer goes over a whole sentence each time that is checked, and puts the same
/// question again about every doubtful word in it, on the thread that also handles the keys. The
/// sentence in front of such a word is the same each time, and so is the answer.
public final class RememberingWordJudge: WordChoiceJudge {
    private struct Question: Hashable {
        let candidates: [String]
        let textBefore: String
        let typed: String?
    }

    private let judge: WordChoiceJudge
    private let server: () -> LlamaNextWordScorer.Endpoint?
    private var memory = AnswerMemory<LlamaNextWordScorer.Endpoint, Question, WordChoiceVerdict>(capacity: 40)

    /// - Parameter server: whom the judge would ask now. The key is another one after every start, so
    ///   answers of another model are never used; and with nobody to ask nothing is answered.
    public init(_ judge: WordChoiceJudge, server: @escaping () -> LlamaNextWordScorer.Endpoint?) {
        self.judge = judge
        self.server = server
    }

    public func choose(among candidates: [String], after textBefore: String, insteadOf typed: String?) -> WordChoiceVerdict {
        answer(to: Question(candidates: candidates, textBefore: textBefore, typed: typed)) {
            judge.choose(among: candidates, after: textBefore, insteadOf: typed)
        }
    }

    /// (There are always two candidates or more in the other question.)
    public func confirm(_ word: String, after textBefore: String, insteadOf typed: String) -> WordChoiceVerdict {
        answer(to: Question(candidates: [word], textBefore: textBefore, typed: typed)) {
            judge.confirm(word, after: textBefore, insteadOf: typed)
        }
    }

    private func answer(to question: Question, _ ask: () -> WordChoiceVerdict) -> WordChoiceVerdict {
        guard let server = server() else { return ask() }
        if let known = memory.answer(to: question, under: server) { return known }
        let verdict = ask()
        switch verdict {
        case .sure, .likely, .notSure: memory.remember(verdict, to: question, under: server)
        case .gaveUp, .unavailable: break // no answer, and the next time there may be one
        }
        return verdict
    }

    public func forget() {
        memory.forget()
    }
}
