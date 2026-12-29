import Foundation

/// The interface between the app and Deriba. Each function runs one command and returns its document. The
/// rest of the app does not use command lines, processes or JSON directly.
final class Retro: Sendable {
    private let runner: any RetroRunning
    private let storedDocuments = StoredDocuments()

    init(runner: any RetroRunning) {
        self.runner = runner
    }

    // MARK: The current state

    /// Fails while the recorder is not running.
    func status() async throws -> StatusDocument {
        try await document(of: .status, isStored: false)
    }

    /// The location of a problem in the latest minutes.
    func diagnose() async throws -> DiagnoseDocument {
        try await document(of: .diagnose, isStored: false)
    }

    /// The current problem and the repair that Deriba offers.
    func card() async throws -> CardDocument {
        try await document(of: .card, isStored: false)
    }

    /// The new events. The stream also reports when events are missing.
    func followEvents() -> AsyncThrowingStream<EventLine, any Error> {
        decodedLines(of: .followEvents, leavesOutUnreadableLines: true)
    }

    /// One sample of the traffic per second.
    func followLink() -> AsyncThrowingStream<LinkSample, any Error> {
        decodedLines(of: .followLink, leavesOutUnreadableLines: true)
    }

    /// Pings the hosts until the caller stops reading, without the configuration and the recorder. A line
    /// that the app cannot read ends the stream with an error. Otherwise, the window would remain empty
    /// without an explanation.
    func live(
        hosts: [String],
        probeType: String,
        settings: [String],
        intervalSeconds: Double
    ) -> AsyncThrowingStream<LiveLine, any Error> {
        decodedLines(
            of: .live(hosts: hosts, probeType: probeType, settings: settings, intervalSeconds: intervalSeconds),
            leavesOutUnreadableLines: false
        )
    }

    /// Reads the pings of the recorder to these targets until the caller stops reading. A line that the app
    /// cannot read ends the stream with an error.
    func live(targetIdentifiers: [String]) -> AsyncThrowingStream<LiveLine, any Error> {
        decodedLines(of: .live(targetIdentifiers: targetIdentifiers), leavesOutUnreadableLines: false)
    }

    // MARK: The measurements of a time window

    // The recorder stores measurements once per minute, so these documents are cached until a call of
    // `measurementsWereStored`. If several graphs need the same document, the command runs only once.

    /// The location of a problem in a window. Deriba compares each target with the 7 days before the window.
    func diagnose(_ window: TimeWindow) async throws -> DiagnoseDocument {
        try await document(of: .diagnose(window), isStored: true)
    }

    func events(_ window: TimeWindow) async throws -> [Event] {
        let document: EventsDocument = try await document(of: .events(window), isStored: true)
        return document.events.filter { event in window.contains(event.occurredAt) }
    }

    func outages(_ window: TimeWindow) async throws -> OutagesDocument {
        try await document(of: .outages(window), isStored: true)
    }

    /// The report for the internet provider as plain text.
    func outagesReport(_ window: TimeWindow) async throws -> String {
        String(decoding: try await runner.output(of: .outagesReport(window)), as: UTF8.self)
    }

    func link(_ window: TimeWindow) async throws -> LinkDocument {
        try await document(of: .link(window), isStored: true)
    }

    /// Loads the link document of all standard windows into the cache. `deriba link` always takes a second
    /// because it also measures the current traffic, so the user would otherwise wait after each choice of a
    /// window.
    func readLinkAhead() async {
        await withTaskGroup { group in
            for span in TimeWindow.Span.allCases {
                group.addTask {
                    _ = try? await self.link(.last(span))
                }
            }
        }
    }

    func load(_ window: TimeWindow, busyAbove limit: BusyLimit = .standard) async throws -> LoadDocument {
        try await document(of: .load(window, busyAbove: limit), isStored: true)
    }

    func report(_ window: TimeWindow) async throws -> ReportDocument {
        try await document(of: .report(window), isStored: true)
    }

    func hops(targetIdentifier: String, _ window: TimeWindow) async throws -> HopsDocument {
        try await document(of: .hops(targetIdentifier: targetIdentifier, window), isStored: true)
    }

    /// The rows of a target, or of one hop on the route to it.
    func series(targetIdentifier: String, hopNumber: Int? = nil, _ window: TimeWindow) async throws -> SeriesDocument {
        let command = RetroCommand.export(targetIdentifier: targetIdentifier, hopNumber: hopNumber, window)
        return try await document(of: command, isStored: true)
    }

    /// The contents of an export file. The app writes the file itself, because the App Sandbox prevents
    /// deriba from writing to the location that the user selects.
    func export(
        targetIdentifier: String,
        hopNumber: Int?,
        _ window: TimeWindow,
        format: ExportFormat
    ) async throws -> Data {
        let command = RetroCommand.export(targetIdentifier: targetIdentifier, hopNumber: hopNumber, window, format: format)
        return try await runner.output(of: command)
    }

    /// Clears the cache, for example after the recorder has recorded an event.
    func measurementsWereStored() async {
        await storedDocuments.removeAll(except: [])
    }

    /// Clears the cache after the recorder has stored more minutes. The link documents of windows without a
    /// new row (`TimeWindow.endOfNewestRow`) remain, because `deriba link` is slow.
    func measurementsWereStored(from earlier: Date, until measuredUntil: Date) async {
        let unchanged = TimeWindow.Span.allCases.map(TimeWindow.last).filter { window in
            window.endOfNewestRow(measuredUntil: earlier) == window.endOfNewestRow(measuredUntil: measuredUntil)
        }
        await storedDocuments.removeAll(except: Set(unchanged.map(RetroCommand.link)))
    }

    // MARK: Actions

    /// Measures the connection under load. The test takes about 20 seconds and uses the full capacity of the
    /// connection.
    func measureLoad() async throws -> LoadTestDocument {
        try await document(of: .measureLoad, isStored: false)
    }

    /// Runs a repair. The stream contains the card after each step.
    func fix(_ repair: String) -> AsyncThrowingStream<CardDocument, any Error> {
        decodedLines(of: .fix(repair), leavesOutUnreadableLines: false)
    }

    /// Undoes a repair. The stream contains the card after each step.
    func undo(recordIdentifier: String) -> AsyncThrowingStream<CardDocument, any Error> {
        decodedLines(of: .undo(recordIdentifier: recordIdentifier), leavesOutUnreadableLines: false)
    }

    func answer(_ question: String, isYes: Bool) async throws {
        _ = try await runner.output(of: .answer(question, isYes: isYes))
    }

    /// Sends a question or an instruction of the user, and returns the response as a card. If `isUnlicensed` is
    /// true, deriba only follows instructions.
    func ask(_ text: String, isUnlicensed: Bool) async throws -> CardDocument {
        try await document(of: .ask(text, isUnlicensed: isUnlicensed), isStored: false)
    }

    /// The connected LLM and its costs.
    func languageModel() async throws -> LanguageModelDocument {
        try await document(of: .languageModel, isStored: false)
    }

    /// Checks the API key and stores it in a file that only the user can read.
    func connectLanguageModel(key: String) async throws {
        _ = try await runner.output(of: .connectLanguageModel(key: key))
    }

    func disconnectLanguageModel() async throws {
        _ = try await runner.output(of: .disconnectLanguageModel)
    }

    /// Sets the maximum cost of the answers per month.
    func limitLanguageModel(dollars: Int) async throws {
        _ = try await runner.output(of: .limitLanguageModel(dollars: dollars))
    }

    func company() async throws -> CompanyDocument {
        try await document(of: .company, isStored: false)
    }

    func connectCompany(link: String) async throws {
        _ = try await runner.output(of: .connectCompany(link: link))
    }

    func disconnectCompany() async throws {
        _ = try await runner.output(of: .disconnectCompany)
    }

    func license() async throws -> LicenseDocument {
        try await document(of: .license, isStored: false)
    }

    /// Checks the license key offline and stores it.
    func addLicense(key: String) async throws {
        _ = try await runner.output(of: .addLicense(key: key))
    }

    /// Adds a note to the event log. The recorder must be running.
    func note(_ text: String) async throws -> Event {
        try await document(of: .note(text), isStored: false)
    }

    /// `metricsAddress` is the address at which the recorder provides metrics for Prometheus, such as
    /// 127.0.0.1:9375.
    func start(metricsAddress: String? = nil) async throws {
        _ = try await runner.output(of: .start(metricsAddress: metricsAddress))
    }

    func stop() async throws {
        _ = try await runner.output(of: .stop)
    }

    /// Returns what the recorder measures after it has loaded the configuration. If the configuration has a
    /// problem, this function throws, and the recorder keeps the previous configuration.
    @discardableResult
    func reload() async throws -> ReloadDocument {
        try await document(of: .reload, isStored: false)
    }

    // MARK: The configuration and the installation

    /// Throws a `RetroFailure` with the problems of the file.
    func checkConfiguration(at file: URL) async throws {
        _ = try await runner.output(of: .checkConfiguration(at: file))
    }

    /// Creates the default configuration file. Fails if the file exists.
    func createConfiguration() async throws {
        _ = try await runner.output(of: .createConfiguration)
    }

    func fileLocations() async throws -> [FileLocation] {
        let document: FileLocationsDocument = try await document(of: .fileLocations, isStored: false)
        return document.paths
    }

    func settings(ofTarget targetIdentifier: String) async throws -> EffectiveSettings {
        let command = RetroCommand.explainSettings(targetIdentifier: targetIdentifier)
        let document: EffectiveSettingsDocument = try await document(of: command, isStored: false)
        // The command names a single target, so the list has one element.
        guard let settings = document.targets.first else {
            throw RetroFailure(sentence: "The output of `\(command)` does not contain the settings of the target.")
        }
        return settings
    }

    /// Runs `deriba doctor`. Some of its checks take several seconds.
    func checkSetup() async throws -> SetupReport {
        try await document(of: .checkSetup, isStored: false)
    }

    /// Throws the reason if the recorder cannot use this address, for example because the port is missing.
    func checkMetricsAddress(_ address: String) async throws {
        _ = try await runner.output(of: .checkMetricsAddress(address))
    }

    /// launchd starts the recorder immediately and at each login.
    func installLoginService(metricsAddress: String?) async throws {
        _ = try await runner.output(of: .installLoginService(metricsAddress: metricsAddress))
    }

    /// This also stops the recorder that launchd has started.
    func removeLoginService() async throws {
        _ = try await runner.output(of: .removeLoginService)
    }

    func isLoginServiceInstalled() async throws -> Bool {
        let document: LoginServiceDocument = try await document(of: .previewLoginService, isStored: false)
        return document.serviceFileExists
    }

    // MARK: The alerts

    func alertRules() async throws -> [AlertRule] {
        let document: AlertsDocument = try await document(of: .alertRules, isStored: false)
        return document.alerts
    }

    /// Explains a pattern in plain language. Throws the reason if the pattern is invalid.
    func explanation(ofPattern pattern: String, type: AlertType) async throws -> String {
        let meaning: PatternMeaning = try await document(of: .explainPattern(pattern, type: type), isStored: false)
        return meaning.patternExplanation
    }

    func test(
        pattern: String,
        type: AlertType,
        history: String,
        isWholeHistory: Bool = false
    ) async throws -> PatternTest {
        try await document(
            of: .testPattern(pattern, type: type, history: history, isWholeHistory: isWholeHistory),
            isStored: false
        )
    }

    /// Sends a test message for all alerts, or for the alert with this name. The report includes the failed
    /// deliveries.
    func sendTestAlert(named name: String? = nil) async throws -> AlertTestReport {
        try await document(of: .sendTestAlert(named: name), isStored: false)
    }

    // MARK: Internals

    private func document<Document: Decodable & Sendable>(
        of command: RetroCommand,
        isStored: Bool
    ) async throws -> Document {
        let data: Data
        if isStored {
            data = try await storedDocuments.output(of: command, from: runner)
        } else {
            data = try await runner.output(of: command)
        }
        return try RetroJSON.decode(Document.self, from: data, of: command)
    }

    private func decodedLines<Line: Decodable & Sendable>(
        of command: RetroCommand,
        leavesOutUnreadableLines: Bool
    ) -> AsyncThrowingStream<Line, any Error> {
        let lines = runner.lines(of: command)
        return AsyncThrowingStream { continuation in
            let reading = Task {
                do {
                    for try await line in lines {
                        do {
                            continuation.yield(try RetroJSON.decode(Line.self, from: line, of: command))
                        } catch where leavesOutUnreadableLines {
                            continue
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                reading.cancel()
            }
        }
    }
}

/// Caches the output of commands that read stored measurements.
private actor StoredDocuments {
    private var outputs: [RetroCommand: Task<Data, any Error>] = [:]
    /// The number of callers that wait for each running command.
    private var callerCounts: [Task<Data, any Error>: Int] = [:]
    private let largestCount = 128

    func output(of command: RetroCommand, from runner: any RetroRunning) async throws -> Data {
        if outputs[command] == nil, outputs.count >= largestCount {
            outputs.removeAll()
        }
        let running = outputs[command] ?? Task {
            try await runner.output(of: command)
        }
        outputs[command] = running
        callerCounts[running, default: 0] += 1
        return try await withTaskCancellationHandler {
            defer { callerCounts[running] = nil }
            do {
                return try await running.value
            } catch {
                // The next request runs a failed command again.
                if outputs[command] == running {
                    outputs[command] = nil
                }
                throw error
            }
        } onCancel: {
            Task {
                await self.leave(running, of: command)
            }
        }
    }

    /// Ends a command when no caller waits for it anymore. Otherwise, it would occupy one of the few places
    /// for simultaneous commands (`ProcessRun.commands`).
    private func leave(_ running: Task<Data, any Error>, of command: RetroCommand) {
        guard let count = callerCounts[running] else {
            return
        }
        callerCounts[running] = count - 1
        if count == 1 {
            running.cancel()
            if outputs[command] == running {
                outputs[command] = nil
            }
        }
    }

    func removeAll(except kept: Set<RetroCommand>) {
        outputs = outputs.filter { command, _ in kept.contains(command) }
    }
}
