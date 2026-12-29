import Foundation
import SwiftUI
import Synchronization
import Testing
@testable import Deriba

/// Tests the card of the Overview and the effects of its buttons.
@Suite("The repairer")
@MainActor
struct RepairerTests {
    /// Records the commands and returns the cards of a test.
    private final class RecordingRunner: RetroRunning {
        let commands = Mutex<[String]>([])
        let cards: [Data]
        /// The current card, or nil if deriba cannot create one.
        let present: Mutex<Data?>
        let failure: String?
        /// An action that runs during the first reading of the card.
        let duringFirstReading = Mutex<(@Sendable () async -> Void)?>(nil)

        init(present: DemoCard = DemoCard(), cards: [[String: Any]] = [], needsHelper: Bool = false, failure: String? = nil) throws {
            var document = present.card
            if needsHelper {
                document["action"] = ["label": "Restart the Wi-Fi", "needs_helper": true, "repair": "restart_wifi"]
            }
            self.present = Mutex(try JSONSerialization.data(withJSONObject: document))
            self.cards = try cards.map { card in try JSONSerialization.data(withJSONObject: card) }
            self.failure = failure
        }

        /// Replaces the current card with that of a working or a broken internet connection.
        func change(isBroken: Bool) throws {
            let works: [String: Any] = ["action": NSNull(), "headline": "Your internet connection is working.", "is_broken": false, "state": "quiet"]
            let document = isBroken ? DemoCard().card : DemoCard().card.adding(works)
            let data = try JSONSerialization.data(withJSONObject: document)
            present.withLock { present in present = data }
        }

        func output(of command: RetroCommand) async throws -> Data {
            commands.withLock { commands in commands.append(command.description) }
            if command.arguments.first == "start", let failure {
                throw RetroFailure(sentence: failure)
            }
            guard command == .card || command.arguments.first == "ask" else {
                return Data()
            }
            let card = present.withLock(\.self)
            if let action = duringFirstReading.withLock({ action in
                defer { action = nil }
                return action
            }) {
                await action()
            }
            guard let card else {
                throw RetroFailure(sentence: "Permission denied.")
            }
            return card
        }

        var countOfReadings: Int {
            commands.withLock { commands in commands.count { command in command == "deriba --json" } }
        }

        func lines(of command: RetroCommand) -> AsyncThrowingStream<Data, any Error> {
            commands.withLock { commands in commands.append(command.description) }
            return AsyncThrowingStream { continuation in
                cards.forEach { card in continuation.yield(card) }
                continuation.finish(throwing: failure.map { sentence in
                    RetroFailure(sentence: sentence)
                })
            }
        }
    }

    private func repairer(
        _ runner: any RetroRunning,
        monitor: Monitor? = nil,
        timeOfProblem: Duration = .seconds(3_600),
        secondsBetweenReadings: Int = 30,
        installHelper: @escaping @Sendable () async throws -> Bool = { true },
        speak: @escaping @MainActor (String) -> Void = { _ in }
    ) -> Repairer {
        let retro = Retro(runner: runner), monitor = monitor ?? Monitor(retro: retro)
        let configuration = ConfigurationStore(ownership: .demonstration, retro: retro, defaults: MemoryDefaults())
        let recorder = Recorder(
            retro: retro, monitor: monitor, configuration: configuration, defaults: MemoryDefaults()
        )
        return Repairer(
            retro: retro, monitor: monitor, recorder: recorder, timeOfProblem: timeOfProblem,
            secondsBetweenReadings: secondsBetweenReadings, installHelper: installHelper, speak: speak
        )
    }

    @Test("The button repairs what the card offers, and the card shows the result")
    func fix() async throws {
        let steps = DemoCard().cardsOfRepair(endedAt: .now).map(\.card)
        let runner = try RecordingRunner(cards: steps)
        let repairer = repairer(runner)
        await repairer.read()
        #expect(repairer.card?.state == .open)
        await repairer.fix()
        #expect(repairer.card?.state == .done)
        #expect(repairer.problem == nil)
        #expect(!repairer.isBusy)
        #expect(runner.commands.withLock(\.self) == ["deriba --json", "deriba fix change_name_server --json"])
    }

    private func wait(until condition: () -> Bool) async throws {
        while !condition() {
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    @Test("A problem that is newer than the card is repaired with the first click, also with the helper")
    func fixWithOldCard() async throws {
        let runner = try RecordingRunner(cards: [DemoCard(repaired: .now).card], needsHelper: true)
        let broken = runner.present.withLock(\.self)
        try runner.change(isBroken: false)
        let counter = Counter()
        let repairer = repairer(runner) {
            counter.increase()
            return true
        }
        await repairer.read()
        #expect(repairer.card?.action == nil)
        runner.present.withLock { present in present = broken }
        await repairer.fix()
        #expect(counter.value == 1)
        #expect(repairer.problem == nil)
        #expect(repairer.card?.state == .done)
        #expect(runner.commands.withLock(\.self) == ["deriba --json", "deriba --json", "deriba fix restart_wifi --json"])
    }

    @Test("The question about the recorder returns if the recorder does not start", arguments: [true, false])
    func recorderThatDoesNotStart(isYes: Bool) async throws {
        let runner = try RecordingRunner(failure: "The disk is full.")
        let question = ["about": CardDocument.Question.aboutRecorder, "text": "Start the recorder?"]
        let card = try JSONSerialization.data(withJSONObject: DemoCard().card.adding(["question": question]))
        runner.present.withLock { present in present = card }
        let repairer = repairer(runner)
        await repairer.read()
        let asked = try #require(repairer.question)
        await repairer.answer(asked, isYes: isYes)
        #expect(runner.commands.withLock { commands in commands.contains { command in command.hasPrefix("deriba start") } } == isYes)
        #expect((repairer.question == nil) == !isYes)
    }

    @Test("Without a problem, the button reads the card again and repairs nothing")
    func fixWithoutProblem() async throws {
        let runner = try RecordingRunner()
        try runner.change(isBroken: false)
        let repairer = repairer(runner)
        await repairer.fix()
        #expect(repairer.card?.headline == "Your internet connection is working.")
        #expect(repairer.problem == nil)
        #expect(!repairer.isBusy)
        #expect(runner.commands.withLock(\.self) == ["deriba --json"])
    }

    @Test("A card that deriba cannot make has a reason, also after a click")
    func missingCard() async throws {
        let runner = try RecordingRunner()
        let card = runner.present.withLock(\.self)
        runner.present.withLock { present in present = nil }
        let repairer = repairer(runner)
        await repairer.read()
        #expect(repairer.card == nil)
        #expect(repairer.problemOfCard == "Permission denied.")
        await repairer.fix()
        #expect(repairer.problem == "Permission denied.")
        runner.present.withLock { present in present = card }
        await repairer.read()
        #expect(repairer.card != nil)
        #expect(repairer.problemOfCard == nil)
    }

    @Test("The problem of a click stays with its card, and it goes away with the next one", .stopsHang)
    func problemOfEarlierCard() async throws {
        let runner = try RecordingRunner(failure: "This repair does not fit.")
        let monitor = Monitor(retro: Retro(runner: runner))
        let repairer = repairer(runner, monitor: monitor)
        repairer.start()
        try await wait { repairer.card?.isBroken == true }
        await repairer.fix()
        #expect(repairer.problem == "This repair does not fit.")
        // The next two readings find the same connection problem.
        for _ in 0..<2 {
            let count = runner.countOfReadings
            await monitor.read(storedDataChanged: true)
            try await wait { runner.countOfReadings > count }
        }
        #expect(repairer.problem == "This repair does not fit.")
        // The connection recovers without a repair.
        try runner.change(isBroken: false)
        await repairer.read()
        await monitor.read(storedDataChanged: true)
        try await wait { repairer.problem == nil }
        #expect(repairer.card?.headline == "Your internet connection is working.")
    }

    @Test("The problem of a click does not stay forever, also with the same card", .stopsHang)
    func problemGoesAway() async throws {
        let runner = try RecordingRunner(failure: "This repair does not fit.")
        let monitor = Monitor(retro: Retro(runner: runner))
        let repairer = repairer(runner, monitor: monitor, timeOfProblem: .zero)
        await repairer.fix()
        #expect(repairer.problem == "This repair does not fit.")
        repairer.start()
        try await wait { repairer.problem == nil }
        #expect(repairer.card?.isBroken == true)
    }

    @Test("A change during a reading of the card causes the next reading at once", .stopsHang)
    func changeDuringReading() async throws {
        let runner = try RecordingRunner()
        let broken = runner.present.withLock(\.self)
        try runner.change(isBroken: false)
        let monitor = Monitor(retro: Retro(runner: runner))
        runner.duringFirstReading.withLock { action in
            action = {
                runner.present.withLock { present in present = broken }
                await monitor.read(storedDataChanged: true)
            }
        }
        // Without the change, the next reading would take place after an hour.
        let repairer = repairer(runner, monitor: monitor, secondsBetweenReadings: 3_600)
        repairer.start()
        try await wait { repairer.card?.isBroken == true }
    }

    @Test("A reading that began before a repair does not replace the card after it")
    func readingFromBeforeRepair() async throws {
        let runner = try RecordingRunner(cards: [DemoCard(repaired: .now).card])
        let repairer = repairer(runner)
        runner.duringFirstReading.withLock { action in
            action = { await repairer.fix(CardDocument.Action(label: "Change the DNS server", needsHelper: false, repair: "change_name_server")) }
        }
        await repairer.read()
        #expect(repairer.card?.state == .done)
    }

    @Test("A repair that fails says why, and the card is read again")
    func failure() async throws {
        let runner = try RecordingRunner(failure: "This repair does not fit.")
        let repairer = repairer(runner)
        await repairer.fix()
        #expect(repairer.problem == "This repair does not fit.")
        #expect(repairer.card?.state == .open)
        #expect(!repairer.isBusy)
    }

    @Test("A repair that needs the helper installs it first, and does nothing without the password", arguments: [true, false])
    func helper(isAllowed: Bool) async throws {
        let runner = try RecordingRunner(cards: [DemoCard(repaired: .now).card], needsHelper: true)
        let counter = Counter()
        let repairer = repairer(runner) {
            counter.increase()
            return isAllowed
        }
        await repairer.read()
        await repairer.fix()
        #expect(counter.value == 1)
        #expect(repairer.problem == nil)
        #expect(repairer.card?.state == (isAllowed ? .done : .open))
        #expect(runner.commands.withLock { commands in commands.contains("deriba fix restart_wifi --json") } == isAllowed)
    }

    private final class Counter: Sendable {
        private let count = Mutex(0)
        var value: Int { count.withLock(\.self) }
        func increase() { count.withLock { count in count += 1 } }
    }

    @Test("Undo names the repair, and an answer is asked only once")
    func undoAndAnswer() async throws {
        let runner = try RecordingRunner(present: DemoCard(repaired: .now), cards: [DemoCard().card])
        let repairer = repairer(runner)
        await repairer.read()
        let question = try #require(repairer.question)
        await repairer.answer(question, isYes: true)
        #expect(repairer.question == nil)
        await repairer.undo(try #require(repairer.card?.undo))
        #expect(repairer.card?.state == .open)
        #expect(runner.commands.withLock(\.self) == [
            "deriba --json", "deriba answer change_name_server yes", "deriba --json",
            "deriba undo 20261227T080000-change_name_server --json",
        ])
    }

    @Test("The demonstration breaks, repairs and breaks again")
    func demonstration() async throws {
        let repairer = repairer(DemoRetroRunner())
        await repairer.read()
        #expect(repairer.card?.isBroken == true)
        await repairer.fix()
        #expect(repairer.card?.state == .done)
        await repairer.read()
        await repairer.undo(try #require(repairer.card?.undo))
        #expect(repairer.card?.isBroken == true)
    }

    @Test("An answer comes below the box, and its button does its own repair")
    func box() async throws {
        let runner = try RecordingRunner(cards: [DemoCard(repaired: .now).card])
        let repairer = repairer(runner)
        repairer.draft = "   "
        await repairer.ask()
        #expect(runner.commands.withLock(\.self) == [])
        repairer.draft = " -nothing opens "
        await repairer.ask()
        #expect(repairer.draft == "")
        #expect(runner.commands.withLock(\.self) == ["deriba ask --json -- -nothing opens", "deriba llm --json", "deriba --json"])
        let action = try #require(repairer.reply?.action)
        await repairer.fix(action)
        #expect(repairer.reply == nil)
        #expect(repairer.card?.state == .done)
    }

    @Test("VoiceOver speaks what a click or a question has changed on the page")
    func speech() async throws {
        var spoken: [String] = []
        let steps = DemoCard().cardsOfRepair(endedAt: .now).map(\.card)
        let repairer = repairer(try RecordingRunner(cards: steps), speak: { text in spoken.append(text) })
        await repairer.read()
        #expect(spoken == [])
        await repairer.fix()
        #expect(spoken == [
            "Deriba is changing the DNS server.",
            "The DNS server was not responding. Your Mac can reach websites again. Deriba will restore your previous DNS server as soon as it responds.",
        ])
        spoken = []
        repairer.draft = "Why was it slow?"
        await repairer.ask()
        #expect(spoken == ["Your Mac cannot reach websites because the DNS server is not responding."])
    }

    @Test("VoiceOver speaks the reason of a failure, and that there is nothing to repair")
    func speechWithoutRepair() async throws {
        var spoken: [String] = []
        let runner = try RecordingRunner(failure: "This repair does not fit.")
        let repairer = repairer(runner, speak: { text in spoken.append(text) })
        await repairer.fix()
        #expect(spoken == ["This repair does not fit."])
        try runner.change(isBroken: false)
        await repairer.read()
        await repairer.fix()
        #expect(spoken == ["This repair does not fit.", "Your internet connection is working."])
    }

    @Test("The key is not a part of the command line, and it determines the service", arguments: [("sk-ant-test", "Claude"), ("sk-proj-test", "ChatGPT")])
    func key(_ key: String, name: String) async throws {
        let command = RetroCommand.connectLanguageModel(key: key)
        #expect(command.input == key + "\n")
        #expect(!command.description.contains(key))
        let repairer = repairer(DemoRetroRunner())
        await repairer.readLanguageModel()
        #expect(repairer.languageModel?.isConnected == false)
        try await repairer.connectLanguageModel(key: key)
        #expect(repairer.languageModel?.isConnected == true && repairer.languageModel?.service.name == name)
        try await repairer.limitLanguageModel(dollars: 12)
        #expect(repairer.languageModel?.monthlyLimitDollars == 12)
        #expect(repairer.languageModel?.isConnected == true)
        try await repairer.disconnectLanguageModel()
        #expect(repairer.languageModel?.isConnected == false)
    }

    /// The key of the company takes precedence, also if the user has not added a key.
    @Test func languageModelOfTheCompany() async throws {
        let runner = DemoRetroRunner()
        let repairer = repairer(runner)
        await repairer.readLanguageModel()
        #expect(LanguageModelSettings.description(of: repairer.languageModel)
            .hasPrefix("Claude or ChatGPT can explain problems and answer your questions. Until you connect one of them, "))
        _ = try await runner.output(of: .connectCompany(link: "https://example.com/join/x"))
        await repairer.readLanguageModel()
        #expect(LanguageModelSettings.description(of: repairer.languageModel)
            .hasPrefix("Deriba asks Claude through the server of your company. If you add your own API key, "))
        try await repairer.connectLanguageModel(key: "sk-proj-1")
        let ofBoth = LanguageModelSettings.description(of: repairer.languageModel)
        #expect(ofBoth.hasPrefix("Deriba first asks Claude through the server of your company. "))
        #expect(ofBoth.hasSuffix(" The answers with this key have cost $0.13 of your limit of $5.00 this month."))
        _ = try await runner.output(of: .disconnectCompany)
        await repairer.readLanguageModel()
        #expect(LanguageModelSettings.description(of: repairer.languageModel)
            == "Deriba uses your API key to ask ChatGPT. The answers have cost $0.13 of your limit of $5.00 this month.")
    }

    @Test("Without an LLM, the answer names no command, and the question stays for another try", arguments: ["connect", "limit", "key", "settings"])
    func answerWithoutLanguageModel(kind: String) async throws {
        let runner = try RecordingRunner()
        let answer = DemoCard().card.adding(["tip": "Change it with: deriba llm limit 10", "tip_kind": kind])
        runner.present.withLock { present in present = try? JSONSerialization.data(withJSONObject: answer) }
        let repairer = repairer(runner)
        repairer.draft = "Why was it slow?"
        await repairer.ask()
        let reply = try #require(repairer.reply)
        #expect(reply.tipKind?.rawValue == kind)
        #expect(!reply.sentenceOfTip.isEmpty)
        // The App Store app does not make automatic repairs, so it cannot pause them.
        #expect(!reply.sentenceOfTip.contains("pause"))
        #expect(!reply.words.contains("deriba llm"))
        #expect(repairer.draft == "Why was it slow?")
    }

    @Test("A tip of another kind, or of an earlier deriba, stays as it is", arguments: ["", "of a later version", nil])
    func otherTip(kind: String?) async throws {
        let runner = try RecordingRunner()
        var answer = DemoCard().card.adding(["tip": "You can also write: continue"])
        answer["tip_kind"] = kind
        runner.present.withLock { present in present = try? JSONSerialization.data(withJSONObject: answer) }
        let repairer = repairer(runner)
        repairer.draft = "pause"
        await repairer.ask()
        #expect(repairer.reply?.sentenceOfTip == "You can also write: continue")
        #expect(repairer.draft == "")
    }

    @Test("A link cannot become an option of the command")
    func company() async throws {
        #expect(RetroCommand.connectCompany(link: "--json") == RetroCommand(["connect", "-"], input: "--json\n"))
        let retro = Retro(runner: DemoRetroRunner())
        #expect(try await !retro.company().isConnected)
        try await retro.connectCompany(link: "https://deriba.example/join/CODE")
        #expect(try await retro.company().company == "Example")
        try await retro.disconnectCompany()
        #expect(try await !retro.company().isConnected)
    }
}
