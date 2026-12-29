import Foundation
import Synchronization
import Testing
@testable import Deriba

@Suite("The monitor")
@MainActor
struct MonitorTests {
    @Test("A diagnosis that fails does not leave the previous one behind")
    func failedDiagnosis() async throws {
        let statusWithAlert = try await DemoRetroRunner().output(of: .status).changingDocument { status in
            var targets = try #require(status["targets"] as? [[String: Any]])
            targets[0]["active_alerts"] = [["alert_name": "bigloss", "raised_at_unix_seconds": 0]]
            status["targets"] = targets
        }
        let problem = "Line 5 of the configuration: unknown keyword `hosts`."
        let diagnosisFails = Mutex(false)
        let monitor = Monitor(retro: Retro(runner: RunnerWithAnswers { command in
            switch command.arguments.first {
            case "status":
                return statusWithAlert
            case "diagnose" where diagnosisFails.withLock { fails in fails }:
                throw RetroFailure(sentence: problem)
            default:
                return nil
            }
        }))
        await monitor.read()
        let targets = monitor.targets
        #expect(!targets.isEmpty)
        #expect(monitor.severity != .unknown)
        #expect(monitor.attention(at: .wifi) == .placeOfProblem)

        diagnosisFails.withLock { fails in fails = true }
        await monitor.read()
        #expect(monitor.diagnosis == nil)
        #expect(monitor.severity == .unknown)
        #expect(monitor.summary == problem)
        // The recorder continues with the configuration that it has already loaded. Therefore, the app still
        // reports that it records, and the marks of its alerts remain visible.
        #expect(monitor.isRecording)
        for place in Place.allCases {
            #expect(monitor.attention(at: place) == (place == .targets ? .noticeable : .none))
        }
        // The pages still show the graphs of their targets.
        #expect(monitor.targets == targets)

        diagnosisFails.withLock { fails in fails = false }
        await monitor.read()
        #expect(monitor.severity != .unknown)
        #expect(monitor.diagnosisProblem == nil)
    }

    @Test("A location that the app does not know has the sentence and the severity of deriba")
    func unknownLocation() async throws {
        let sentence = "The problem is the satellite of your ISP."
        let diagnosis = try await DemoRetroRunner().output(of: .diagnose).changingDocument { document in
            document["location"] = "satellite"
            document["summary"] = sentence
            document["severity"] = "down"
        }
        let monitor = Monitor(retro: Retro(runner: RunnerWithAnswers { command in
            command.arguments.first == "diagnose" ? diagnosis : nil
        }))
        await monitor.read()
        #expect(monitor.summary == sentence)
        #expect(monitor.severity == .down)
        #expect(monitor.diagnosisProblem == nil)
        #expect(Place.allCases.allSatisfy { place in monitor.attention(at: place) != .placeOfProblem })
    }

    @Test("The views learn of each new minute, and of an event or another location at once")
    func newMeasurements() async throws {
        let minute = 1_797_780_000
        let measuredUntil = Mutex(minute)
        let location = Mutex("ok")
        let reportCount = Mutex(0)
        let status = try await DemoRetroRunner().output(of: .status)
        let diagnosis = try await DemoRetroRunner().output(of: .diagnose)
        let retro = Retro(runner: RunnerWithAnswers { command in
            switch command.arguments.first {
            case "status":
                return try status.changingDocument { document in
                    document["measured_until_unix_seconds"] = measuredUntil.withLock { seconds in seconds }
                }
            case "diagnose":
                return try diagnosis.changingDocument { document in
                    document["location"] = location.withLock { word in word }
                }
            case "report":
                reportCount.withLock { count in count += 1 }
                return nil
            default:
                return nil
            }
        })
        let monitor = Monitor(retro: retro)
        await monitor.read()
        let generation = monitor.generation
        #expect(monitor.measuredUntil == Date(timeIntervalSince1970: Double(minute)))

        // The views share one document of a time window until the next minute.
        _ = try await retro.report(.standard)
        await monitor.read()
        _ = try await retro.report(.standard)
        #expect(reportCount.withLock { count in count } == 1)

        measuredUntil.withLock { seconds in seconds += 60 }
        await monitor.read()
        #expect(monitor.measuredUntil == Date(timeIntervalSince1970: Double(minute + 60)))
        #expect(monitor.generation == generation)
        _ = try await retro.report(.standard)
        #expect(reportCount.withLock { count in count } == 2)

        location.withLock { word in word = "provider" }
        await monitor.read()
        await monitor.read()
        #expect(monitor.generation == generation + 1)
        await monitor.read(storedDataChanged: true)
        #expect(monitor.generation == generation + 2)
    }

    @Test("While the recorder is stopped, the views load their documents again with each reading")
    func stoppedRecorder() async throws {
        let reportCount = Mutex(0)
        let retro = Retro(runner: RunnerWithAnswers { command in
            switch command.arguments.first {
            case "status":
                throw RetroFailure(sentence: "The recorder is not running.")
            case "report":
                reportCount.withLock { count in count += 1 }
                return nil
            default:
                return nil
            }
        })
        let monitor = Monitor(retro: retro)
        await monitor.read()
        let generation = monitor.generation
        _ = try await retro.report(.standard)
        await monitor.read()
        #expect(monitor.generation == generation + 1)
        // The last hour now ends later than in the previous document.
        _ = try await retro.report(.standard)
        #expect(reportCount.withLock { count in count } == 2)
    }

    /// The second status fails, and this failure arrives after the third status.
    private final class RunnerWithLateStatus: RetroRunning {
        let count = Mutex(0)
        private let demonstration = DemoRetroRunner()
        private let late: AsyncStream<Never>
        let release: AsyncStream<Never>.Continuation

        init() {
            (late, release) = AsyncStream.makeStream()
        }

        func output(of command: RetroCommand) async throws -> Data {
            let isSecond = command == .status && count.withLock { count in
                count += 1
                return count == 2
            }
            if isSecond {
                for await _ in late {}
                throw RetroFailure(sentence: "The recorder is not running.")
            }
            return try await demonstration.output(of: command)
        }

        func lines(of command: RetroCommand) -> AsyncThrowingStream<Data, any Error> {
            demonstration.lines(of: command)
        }
    }

    @Test("A reading that ends after a later one changes nothing, and the views still learn of its event", .stopsHang)
    func lateReading() async throws {
        let runner = RunnerWithLateStatus()
        let monitor = Monitor(retro: Retro(runner: runner))
        await monitor.read()
        let generation = monitor.generation
        let late = Task { await monitor.read(storedDataChanged: true) }
        while runner.count.withLock(\.self) < 2 {
            try await Task.sleep(for: .milliseconds(1))
        }
        await monitor.read()
        #expect(monitor.generation == generation + 1)
        runner.release.finish()
        await late.value
        #expect(monitor.isRecording)
        #expect(monitor.statusProblem == nil)
        #expect(monitor.generation == generation + 1)
    }

    @Test("A recorder that replaces its worker is running but does not measure")
    func workerProblem() async throws {
        let problem = "the worker exited unexpectedly with status 137 (the recorder log may contain its output)"
        let status = try await DemoRetroRunner().output(of: .status).changingDocument { document in
            document["worker_problem"] = problem
        }
        let monitor = Monitor(retro: Retro(runner: RunnerWithAnswers { command in
            command.arguments.first == "status" ? status : nil
        }))
        await monitor.read()
        #expect(monitor.isRecording)
        #expect(monitor.progress == "Not measuring at the moment")
    }

    @Test("The views also load their documents again when events are missing", .stopsHang)
    func missingEvents() async throws {
        let monitor = Monitor(retro: Retro(runner: RunnerWithAnswers(followedLines: [Data(#"{"events_are_missing":true}"#.utf8)]) { _ in nil }))
        monitor.start()
        // The first reading of the monitor finds a new location. The line about the missing events causes the
        // second reading.
        while monitor.generation < 2 || monitor.configurationCount == 0 {
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    @Test("A command that follows the pings receives each new configuration of the recorder", .stopsHang, arguments: [
        ("daemon_started", true), ("configuration_reloaded", true), ("network_changed", false),
    ])
    func configurationCount(eventKind: String, isConfiguration: Bool) async throws {
        let line = try JSONSerialization.data(withJSONObject: [
            "event_number": 1, "occurred_at_unix_seconds": 1_797_780_000, "occurred_at_iso8601": "2026-12-20T15:20:00Z",
            "event_kind": eventKind, "description": "Something happened.",
        ])
        let monitor = Monitor(retro: Retro(runner: RunnerWithAnswers(followedLines: [line]) { _ in nil }))
        monitor.start()
        // The event causes the second reading.
        while monitor.generation < 2 || isConfiguration && monitor.configurationCount == 0 {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(monitor.configurationCount == (isConfiguration ? 1 : 0))
    }

    @Test("Each severity has a symbol of its own in the menu bar")
    func symbols() {
        let severities: [Severity] = [.ok, .degraded, .down, .unknown]
        #expect(Set(severities.map(\.menuBarSymbolName)).count == severities.count)
    }
}
