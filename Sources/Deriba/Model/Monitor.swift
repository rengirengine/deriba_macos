import Foundation
import Observation

/// The current state of the connection.
///
/// The monitor reads `deriba status --json` and `deriba diagnose --json` after each recorded minute. It also
/// keeps one `deriba events --follow --json` process running, whose events trigger an additional reading.
@MainActor
@Observable
final class Monitor {
    /// The status of the recorder, or nil while it is stopped.
    private(set) var status: StatusDocument?
    private(set) var statusProblem: String?
    /// Nil if the latest diagnosis failed.
    private(set) var diagnosis: DiagnoseDocument?
    private(set) var diagnosisProblem: String?
    /// The targets in the order of the configuration. The diagnosis lists them even while the recorder is
    /// stopped. If a later diagnosis fails, the previous targets remain, so the pages keep their graphs.
    private(set) var targets: [DiagnosedTarget] = []

    /// The end of the latest recorded minute. Nil while the recorder is stopped and before its first minute.
    private(set) var measuredUntil: Date?
    /// Increases with each event of the recorder and with each new location, for example at the start of an
    /// outage. The views then reload their documents without waiting for the next minute. While the recorder is
    /// stopped, it increases with each reading.
    private(set) var generation = 0
    /// Increases when the recorder loads its configuration, at its start or after a change. Commands that
    /// follow the pings of the recorder must then restart, because they read the configuration at their
    /// start.
    private(set) var configurationCount = 0

    /// The value that `configurationCount` receives after the next reading.
    @ObservationIgnored private var reportedConfigurationCount = 0
    /// The number of the reading that started last.
    @ObservationIgnored private var latestReading = 0
    /// The number of the reading whose results are shown.
    @ObservationIgnored private var shownReading = 0
    /// True if the measurements or events have changed since `generation` last increased.
    @ObservationIgnored private var hasNewData = false
    @ObservationIgnored private let retro: Retro
    @ObservationIgnored private var following: Task<Void, Never>?
    @ObservationIgnored private var delayedReading: Task<Void, Never>?

    init(retro: Retro) {
        self.retro = retro
    }

    // MARK: Following the recorder

    func start() {
        guard following == nil else {
            return
        }
        following = Task {
            await self.read()
            async let minutes: Void = self.followMinutes()
            async let events: Void = self.followEvents()
            _ = await (minutes, events)
        }
    }

    /// Set `storedDataChanged` to true if the measurements or events have changed since the previous reading.
    func read(storedDataChanged: Bool = false) async {
        latestReading += 1
        let number = latestReading
        hasNewData = hasNewData || storedDataChanged
        let retro = self.retro
        async let statusAttempt = attempt { try await retro.status() }
        async let diagnosisAttempt = attempt { try await retro.diagnose() }
        let (statusResult, diagnosisResult) = await (statusAttempt, diagnosisAttempt)
        // Ignore a reading that ends after a more recent one.
        if Task.isCancelled || number < shownReading {
            return
        }
        shownReading = number
        switch statusResult {
        case .success(let document):
            status = document
            statusProblem = nil
        case .failure(let error):
            status = nil
            statusProblem = error.sentenceForUser
        }
        let earlierLocation = diagnosis?.location
        switch diagnosisResult {
        case .success(let document):
            diagnosis = document
            diagnosisProblem = nil
            targets = document.targets
        case .failure(let error):
            // Do not show an outdated diagnosis.
            diagnosis = nil
            diagnosisProblem = error.sentenceForUser
        }
        // While the recorder is stopped, `measuredUntil` does not change. The views must reload nevertheless,
        // because a time window such as the last hour ends at the current time.
        let isNew = hasNewData || diagnosis?.location != earlierLocation || status == nil
        hasNewData = false
        if isNew || status?.measuredUntil != measuredUntil {
            // Discard the cached documents before the two values change, because the views reload immediately
            // after the change.
            let until = status?.measuredUntil
            if !isNew, let earlier = measuredUntil, let until {
                await retro.measurementsWereStored(from: earlier, until: until)
            } else {
                await retro.measurementsWereStored()
            }
            measuredUntil = until
            if isNew {
                generation += 1
            }
        }
    }

    private func followMinutes() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(secondsUntilNextReading()))
            if Task.isCancelled {
                return
            }
            await read()
        }
    }

    /// The recorder stores a minute a few seconds after its end. The next reading follows shortly after that,
    /// or in 10 seconds if the minute is late.
    private func secondsUntilNextReading() -> TimeInterval {
        guard let status else {
            // `followEvents` reports the start of the recorder. This reading is a fallback in case that
            // command could not start.
            return 60
        }
        guard let measuredUntil = status.measuredUntil else {
            return 10
        }
        return min(max(measuredUntil.addingTimeInterval(65).timeIntervalSinceNow, 10), 60)
    }

    private func followEvents() async {
        while !Task.isCancelled {
            do {
                for try await line in retro.followEvents() {
                    switch line {
                    case .event(let event):
                        if event.eventKind == .daemonStarted || event.eventKind == .configurationReloaded {
                            reportedConfigurationCount += 1
                        }
                    case .eventsAreMissing:
                        // The missing events could include a change of the configuration.
                        reportedConfigurationCount += 1
                    }
                    readSoon()
                }
            } catch {
                // The loop restarts the command after a pause.
            }
            try? await Task.sleep(for: .seconds(10))
        }
    }

    /// Combines events that occur in quick succession into one reading.
    private func readSoon() {
        delayedReading?.cancel()
        delayedReading = Task {
            try? await Task.sleep(for: .milliseconds(400))
            if Task.isCancelled {
                return
            }
            await self.read(storedDataChanged: true)
            if !Task.isCancelled {
                configurationCount = reportedConfigurationCount
            }
        }
    }

    private nonisolated func attempt<Value: Sendable>(
        _ work: @Sendable () async throws -> Value
    ) async -> Result<Value, any Error> {
        do {
            return .success(try await work())
        } catch {
            return .failure(error)
        }
    }

    // MARK: What the views read

    var isRecording: Bool { status != nil }

    var severity: Severity { diagnosis?.severity ?? .unknown }

    /// The sentence about the connection, such as "The problem is in your Wi-Fi connection.", or the first sentence of the
    /// error message if the diagnosis failed.
    var summary: String {
        diagnosis?.summary
            ?? diagnosisProblem.flatMap { problem in Advice.sentences(of: problem).first }
            ?? "Deriba has not measured your internet connection yet."
    }

    /// The progress of the recording, such as "Measured until 14:05", or nil while the recorder is stopped.
    /// The recorder can run without measuring while it replaces a worker process that has failed.
    var progress: String? {
        guard let status else {
            return nil
        }
        if status.workerProblem != nil {
            return "Not measuring at the moment"
        }
        return status.measuredUntil.map { moment in "Measured until \(Format.time(moment))" } ?? "Measuring the first minute"
    }

    /// The targets on the page `place`, with the router first.
    func targets(at place: Place) -> [DiagnosedTarget] {
        targets
            .filter { target in target.layer.place == place }
            .sorted { first, second in first.layer == .router && second.layer != .router }
    }

    /// The targets whose probe also measures the routers on the way. While the recorder is stopped, the name
    /// of the probe decides. In most configurations, this name is the type of the probe.
    var targetsWithRoute: [DiagnosedTarget] {
        targets.filter { target in
            if let status = status(ofTarget: target.targetIdentifier) {
                return status.routeIntervalSeconds != nil
            }
            return target.probeName.hasPrefix("Traceroute")
        }
    }

    func status(ofTarget targetIdentifier: String) -> TargetStatus? {
        status?.targets.first { target in target.targetIdentifier == targetIdentifier }
    }

    var hasActiveAlert: Bool {
        status?.targets.contains { target in !target.activeAlerts.isEmpty } ?? false
    }

    /// Determines the symbol beside a place in the sidebar.
    enum Attention: Sendable {
        case none
        /// A target responds badly, the Wi-Fi signal is weak or an alert is active.
        case noticeable
        /// The diagnosis identifies this place as the location of the problem.
        case placeOfProblem
    }

    func attention(at place: Place) -> Attention {
        if let diagnosis, diagnosis.location.place == place {
            return .placeOfProblem
        }
        switch place {
        case .localNetwork, .internet:
            // Do not use `targets`, because their states can be outdated.
            let answersBadly = diagnosis?.targets.contains { target in
                target.layer.place == place && target.state.rank > TargetState.unknown.rank
            }
            return answersBadly == true ? .noticeable : .none
        case .wifi:
            return diagnosis?.link.signalStrength == .weak ? .noticeable : .none
        case .targets:
            return hasActiveAlert ? .noticeable : .none
        case .overview, .outages, .events, .thisMac, .route:
            return .none
        }
    }
}
