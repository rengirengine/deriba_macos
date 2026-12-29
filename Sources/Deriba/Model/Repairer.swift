import Foundation
import Observation

/// Reads the card and repairs the connection. The card describes the current state of the connection and can
/// offer a repair.
///
/// `deriba --json` returns the card, `deriba fix --json` makes a repair, and `deriba undo --json` undoes it.
/// The last two commands print an updated card after each step.
@MainActor
@Observable
final class Repairer {
    /// Nil before the first result and while deriba cannot create a card.
    private(set) var card: CardDocument?
    private(set) var problemOfCard: String?
    /// The error message of the latest action. It is removed when the headline of the card changes or after
    /// `timeOfProblem`. Otherwise, it would look like a current problem.
    private(set) var problem: String? {
        didSet { endOfProblem = .now + timeOfProblem }
    }
    @ObservationIgnored private var endOfProblem = ContinuousClock.now
    @ObservationIgnored private let timeOfProblem: Duration
    @ObservationIgnored private var headlineAtAction: String?
    /// Increases with each reading of the card and with each repair. `read` uses it to ignore outdated
    /// results.
    @ObservationIgnored private var latestCard = 0
    @ObservationIgnored private let secondsBetweenReadings: Int
    /// The seconds since the start of the repair, or nil if no repair is running.
    private(set) var secondsOfRepair: Int?
    /// The answer to the latest text in the box, until the user closes it. The box is the text field for
    /// questions and instructions.
    private(set) var reply: CardDocument?
    private(set) var isAsking = false
    /// The text in the box. It is kept while the user looks at another page.
    var draft = ""
    /// The settings of the LLM. Nil before the first reading and while deriba cannot read them.
    private(set) var languageModel: LanguageModelDocument?
    private(set) var problemOfLanguageModel: String?
    /// The questions that the user has answered since launch. deriba does not store a negative answer about
    /// the recorder, so it would repeat the question.
    private var answeredQuestions: Set<String> = []

    @ObservationIgnored private let retro: Retro
    @ObservationIgnored private let monitor: Monitor
    @ObservationIgnored private let recorder: Recorder
    /// Installs the helper. Returns false if the user cancels.
    @ObservationIgnored private let installHelper: @Sendable () async throws -> Bool
    /// Returns true if deriba must lock the questions (`License.isUnlicensedStoreApp`).
    @ObservationIgnored private let isUnlicensed: @MainActor () -> Bool
    @ObservationIgnored private let speak: @MainActor (String) -> Void
    @ObservationIgnored private var following: Task<Void, Never>?

    init(
        retro: Retro,
        monitor: Monitor,
        recorder: Recorder,
        timeOfProblem: Duration = .seconds(60),
        secondsBetweenReadings: Int = 30,
        isUnlicensed: @escaping @MainActor () -> Bool = { false },
        installHelper: @escaping @Sendable () async throws -> Bool = { true },
        speak: @escaping @MainActor (String) -> Void = VoiceOver.speak
    ) {
        self.timeOfProblem = timeOfProblem
        self.secondsBetweenReadings = secondsBetweenReadings
        self.retro = retro
        self.monitor = monitor
        self.recorder = recorder
        self.isUnlicensed = isUnlicensed
        self.installHelper = installHelper
        self.speak = speak
    }

    var isBusy: Bool { secondsOfRepair != nil }

    /// The question of the card, or nil if the user has already answered it.
    var question: CardDocument.Question? {
        card?.question.flatMap { question in answeredQuestions.contains(question.about) ? nil : question }
    }

    /// The text beside the menu bar icon during a repair.
    var progress: String? {
        secondsOfRepair.map { seconds in "Repairing… \(seconds) s" }
    }

    // MARK: Following the connection

    /// Reads the card when the monitor has new data, and every 30 seconds. During a problem, the interval is
    /// 10 seconds.
    func start() {
        guard following == nil else {
            return
        }
        following = Task {
            while !Task.isCancelled {
                // Store the number before the reading, so that a change during the reading causes another
                // one.
                let generation = monitor.generation, earlierProblem = problem
                await self.read()
                if earlierProblem != nil, card?.headline != headlineAtAction || endOfProblem < .now {
                    problem = nil
                }
                let pause = card?.isBroken == true ? 10 : secondsBetweenReadings
                for _ in 0..<pause where !Task.isCancelled && monitor.generation == generation {
                    try? await Task.sleep(for: .seconds(1))
                }
            }
        }
    }

    func read() async {
        guard !isBusy else {
            return
        }
        latestCard += 1
        let number = latestCard
        var present: CardDocument?, reason: String?
        do {
            present = try await retro.card()
        } catch {
            reason = error.sentenceForUser
        }
        if number == latestCard {
            card = present
            problemOfCard = reason
        }
    }

    // MARK: Repairing

    /// Makes the repair that the card offers, or `offered`, which comes from the reply in the box. Without an
    /// offer, the method reads the card again, because the problem can be newer than the card.
    func fix(_ offered: CardDocument.Action? = nil) async {
        await run {
            let action: CardDocument.Action
            if let known = offered ?? card?.action {
                action = known
            } else {
                let present = try await retro.card()
                card = present
                beginAction()
                guard let new = present.action else {
                    speak(present.words)
                    return nil
                }
                action = new
            }
            if action.needsHelper, try await !installHelper() {
                return nil
            }
            return retro.fix(action.repair)
        }
    }

    func undo(_ undo: CardDocument.Undo) async {
        await run { retro.undo(recordIdentifier: undo.recordId) }
    }

    /// Shows the cards of a repair until it ends, and counts the seconds.
    private func run(_ begin: @MainActor () async throws -> AsyncThrowingStream<CardDocument, any Error>?) async {
        guard !isBusy else {
            return
        }
        beginAction()
        latestCard += 1
        reply = nil
        secondsOfRepair = 0
        let counting = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                if !Task.isCancelled {
                    secondsOfRepair = secondsOfRepair.map { seconds in seconds + 1 }
                }
            }
        }
        do {
            if let steps = try await begin() {
                for try await step in steps {
                    if step.words != card?.words {
                        speak(step.words)
                    }
                    card = step
                }
            }
        } catch {
            problem = error.sentenceForUser
        }
        counting.cancel()
        secondsOfRepair = nil
        if problem != nil || card?.state == .working {
            await read()
            (problem ?? card?.words).map(speak)
        }
    }

    private func beginAction() {
        problem = nil
        headlineAtAction = card?.headline
    }

    // MARK: The box

    /// Answers a question or follows an instruction. The reply appears below the box and does not replace the
    /// card.
    func ask() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isAsking, !isBusy else {
            return
        }
        beginAction()
        isAsking = true
        defer { isAsking = false }
        do {
            let answer = try await retro.ask(text, isUnlicensed: isUnlicensed())
            reply = answer
            // Keep the question for another attempt if no LLM has answered it.
            if [nil, .nothing].contains(answer.tipKind) {
                draft = ""
            }
        } catch {
            reply = nil
            problem = error.sentenceForUser
        }
        await readLanguageModel()
        (problem ?? reply?.words).map(speak)
        // Instructions such as "undo" change the card.
        await read()
    }

    func closeReply() {
        reply = nil
    }

    func readLanguageModel() async {
        do {
            languageModel = try await retro.languageModel()
            problemOfLanguageModel = nil
        } catch {
            languageModel = nil
            problemOfLanguageModel = error.sentenceForUser
        }
    }

    /// Throws if the service rejects the key.
    func connectLanguageModel(key: String) async throws {
        try await retro.connectLanguageModel(key: key)
        await readLanguageModel()
        reply = nil
    }

    func disconnectLanguageModel() async throws {
        try await retro.disconnectLanguageModel()
        await readLanguageModel()
    }

    func limitLanguageModel(dollars: Int) async throws {
        try await retro.limitLanguageModel(dollars: dollars)
        await readLanguageModel()
        reply = nil
    }

    // MARK: Answering

    func answer(_ question: CardDocument.Question, isYes: Bool) async {
        answeredQuestions.insert(question.about)
        beginAction()
        reply = nil
        if question.about == CardDocument.Question.aboutRecorder {
            if isYes {
                await recorder.start()
                if !monitor.isRecording {
                    // Show the question again, because the recorder did not start.
                    answeredQuestions.remove(question.about)
                }
            }
        } else {
            do {
                try await retro.answer(question.about, isYes: isYes)
            } catch {
                // Show the question again, because deriba did not store the answer.
                answeredQuestions.remove(question.about)
                problem = error.sentenceForUser
                speak(error.sentenceForUser)
            }
        }
        await read()
    }
}
