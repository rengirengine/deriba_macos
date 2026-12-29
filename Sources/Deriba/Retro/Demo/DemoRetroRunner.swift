import Foundation

/// Answers the commands of Deriba with one day of invented measurements. The app uses this runner with the
/// argument `--demo`, and the tests use it as well.
///
/// The documents have the format of wiki/json.md, and their times are relative to the current time. The day
/// contains examples of the events that the graphs draw: sleep, an outage of the internet provider, packet
/// loss over Wi-Fi, an upload that slows one target, a change of the network, a note, a load test, and slow
/// Wi-Fi in the latest minutes.
final class DemoRetroRunner: RetroRunning, @unchecked Sendable {
    private let lock = NSLock()
    /// The time at which the recorder was stopped, or nil while it is running.
    private var stopped: Date?
    private var notesOfSession: [(occurredAt: Date, text: String)] = []
    private var metricsAddress: String?
    private var startsAtLogin = false
    private var card = DemoCard()
    private var service = LanguageModelDocument.Service.nothing
    private var monthlyLimitDollars = 5
    private var isCompanyConnected = false
    private var isLicensed = false
    /// Returns the current time. The tests that draw pictures of the graphs pass a fixed time.
    private let now: @Sendable () -> Date

    init(now: @escaping @Sendable () -> Date = { .now }) {
        self.now = now
    }

    func output(of command: RetroCommand) async throws -> Data {
        let arguments = command.arguments
        let story = DemoStory(now: now())
        switch arguments.first {
        case "--json":
            return json(lock.withLock { card.card })
        case "answer":
            lock.withLock { card.isAnswered = true }
            return Data()
        case "ask":
            try await Task.sleep(for: .seconds(1))
            return json(lock.withLock { card.answer(to: arguments.last ?? "") })
        case "llm":
            return lock.withLock {
                switch arguments[1] {
                case "connect": service = command.input?.hasPrefix("sk-ant-") == true ? .claude : .chatgpt
                case "disconnect": service = .nothing
                case "limit": monthlyLimitDollars = Int(arguments[2]) ?? monthlyLimitDollars
                default: break
                }
                let models = [LanguageModelDocument.Service.claude: "claude-opus-5-6", .chatgpt: "gpt-6.2-sol"]
                return json([
                    "service": service.rawValue, "company_service": isCompanyConnected ? "claude" : "",
                    "model": models[service] ?? "", "monthly_limit_dollars": monthlyLimitDollars,
                    "spent_dollars": service == .nothing ? 0 : 0.128,
                ])
            }
        case "connect", "disconnect":
            return lock.withLock {
                if arguments.last != "--json" {
                    isCompanyConnected = arguments[0] == "connect"
                }
                return json([
                    "company": isCompanyConnected ? "Example" : "",
                    "last_contact_unix_seconds": isCompanyConnected ? Int(now().timeIntervalSince1970) - 20 : NSNull(),
                ])
            }
        case "license":
            return try lock.withLock {
                if arguments[1] == "add" {
                    guard command.input?.hasPrefix("DRB1.") == true else {
                        throw failure("The license key is not valid. Copy the whole key, which begins with DRB1, from the e-mail")
                    }
                    isLicensed = true
                }
                return json([
                    "state": isLicensed ? "licensed" : "trial", "email": isLicensed ? "anna@example.com" : "", "locked": [] as [String],
                    "trial_ends_unix_seconds": Int(now().timeIntervalSince1970) + 10 * 86_400,
                ])
            }
        case "status":
            guard lock.withLock({ stopped == nil }) else {
                throw failure(SentenceText.complete(DemoStory.recorderIsNotRunning))
            }
            return json(story.status(metricsAddress: lock.withLock { metricsAddress }))
        case "diagnose":
            let hasWindow = arguments.contains("--last") || arguments.contains("--since")
            return json(hasWindow ? story.diagnosis(in: story.window(of: arguments)) : story.diagnosis())
        case "events":
            return json(["events": story.events(in: story.window(of: arguments), notes: lock.withLock { notesOfSession })])
        case "outages":
            if arguments.contains("--report") {
                return Data(story.providerReport(in: story.window(of: arguments)).utf8)
            }
            return json(story.outages(in: story.window(of: arguments)))
        case "link":
            return json(story.link(in: story.window(of: arguments)))
        case "load":
            if arguments.contains("--measure") {
                try await Task.sleep(for: .seconds(3))
                return json(story.loadTest(endedAt: now()))
            }
            let limit = value(after: "--busy-above", in: arguments).flatMap(BusyLimit.init) ?? .standard
            return json(story.load(in: story.window(of: arguments), busyAbove: limit))
        case "report":
            return json(story.report(in: story.window(of: arguments)))
        case "hops":
            guard let target = story.target(named: arguments[1]) else {
                throw failure(story.sentence(aboutUnknownTarget: arguments[1]))
            }
            guard target.measuresHops else {
                throw failure("The probe \(target.probeName) of \(target.identifier) does not measure the routers along the path to the target. "
                    + "To measure the routers, set `probe = Traceroute` in the section of this target (see `deriba probes Traceroute`)")
            }
            return json(story.hops(of: target, in: story.window(of: arguments)))
        case "export":
            guard let target = story.target(named: arguments[1]) else {
                throw failure(story.sentence(aboutUnknownTarget: arguments[1]))
            }
            let hopNumber = value(after: "--hop", in: arguments).flatMap(Int.init)
            let series = story.series(of: target, hopNumber: hopNumber, in: story.window(of: arguments))
            switch value(after: "--format", in: arguments) {
            case "csv":
                return Data(story.commaSeparatedValues(of: series).utf8)
            case "svg":
                return Data("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"800\" height=\"300\"><text x=\"20\" y=\"40\">\(target.identifier)</text></svg>\n".utf8)
            default:
                return json(series)
            }
        case "note":
            let text = arguments.drop { argument in argument != "--" }.dropFirst().joined(separator: " ")
            let occurredAt = now()
            lock.withLock { notesOfSession.append((occurredAt, text)) }
            return json(DemoStory.event(at: occurredAt, kind: "note", description: text))
        case "start":
            try await Task.sleep(for: .milliseconds(600))
            lock.withLock {
                stopped = nil
                metricsAddress = value(after: "--metrics-address", in: arguments)
            }
            return Data()
        case "stop":
            try await Task.sleep(for: .milliseconds(600))
            lock.withLock { stopped = now() }
            return Data()
        case "reload":
            return json(story.reloadAnswer())
        case "service":
            return json(try await service(command))
        case "doctor":
            try await Task.sleep(for: .milliseconds(900))
            let (isRecording, startsAtLogin) = lock.withLock { (stopped == nil, self.startsAtLogin) }
            return json(story.setupReport(isRecording: isRecording, startsAtLogin: startsAtLogin))
        case "config":
            return json(try configuration(command, story: story))
        case "alerts":
            return json(try await alerts(command, story: story))
        default:
            return Data()
        }
    }

    private func service(_ command: RetroCommand) async throws -> [String: Any] {
        let arguments = command.arguments
        if let address = value(after: "--metrics-address", in: arguments), address.wholeMatch(of: /[0-9.]+:\d+/) == nil {
            throw failure("Invalid address \"\(address)\". Use an IP address and port, such as 127.0.0.1:9375")
        }
        if arguments.contains("--dry-run") {
            return [
                "commands_after": [] as [[String]],
                "commands_before": [["launchctl", "bootout", "gui/501/org.deriba"]],
                "service_file_content": NSNull(),
                "service_file_exists": lock.withLock { startsAtLogin },
                "service_file_path": "~/Library/LaunchAgents/org.deriba.plist",
                "service_manager": "launchd",
            ]
        }
        try await Task.sleep(for: .milliseconds(600))
        lock.withLock {
            startsAtLogin = arguments.contains("install")
            stopped = startsAtLogin ? nil : now()
            metricsAddress = value(after: "--metrics-address", in: arguments)
        }
        return [:]
    }

    private func configuration(_ command: RetroCommand, story: DemoStory) throws -> [String: Any] {
        let arguments = command.arguments
        switch arguments.dropFirst().first {
        case "paths":
            return story.fileLocations()
        case "explain":
            guard let target = story.target(named: arguments[2]) else {
                throw failure(story.sentence(aboutUnknownTarget: arguments[2]))
            }
            return ["targets": [story.settings(of: target)]]
        default:
            // `deriba config check` and `deriba config init` always succeed.
            return [:]
        }
    }

    private func alerts(_ command: RetroCommand, story: DemoStory) async throws -> [String: Any] {
        let arguments = command.arguments
        let type = value(after: "--type", in: arguments).flatMap(AlertType.init) ?? .loss
        do {
            switch arguments.dropFirst().first {
            case "list":
                return ["alerts": story.alertRules()]
            case "explain":
                let text = arguments.last ?? ""
                let explanation = try DemoPattern(text, type: type).explanation
                return ["alert_name": NSNull(), "alert_type": type.rawValue, "pattern": text, "pattern_explanation": explanation]
            case "test":
                let text = value(after: "--pattern", in: arguments) ?? ""
                let pattern = try DemoPattern(text, type: type)
                var history: [Double?] = []
                for entry in (value(after: "--history", in: arguments) ?? "").split(separator: ",").map(DemoPattern.trimmed) {
                    guard entry == "U" || Double(entry) != nil else {
                        throw DemoPattern.Problem(sentence: "History value \"\(entry)\" is neither a number nor U")
                    }
                    history.append(Double(entry))
                }
                let isWhole = arguments.contains("--complete-since-start")
                return [
                    "alert_type": type.rawValue,
                    "complete_since_start": isWhole,
                    "history": history.map { value in story.number(value) },
                    "pattern": text,
                    "pattern_explanation": pattern.explanation,
                    "pattern_matches": pattern.matches(history, isWhole: isWhole),
                ]
            default:
                try await Task.sleep(for: .milliseconds(500))
                let alertNames = arguments.contains("--") ? [arguments.last ?? ""] : DemoStory.alertPatterns.map(\.name)
                return ["deliveries": alertNames.map(story.testDelivery(ofAlert:))]
            }
        } catch let problem as DemoPattern.Problem {
            throw failure(problem.sentence)
        }
    }

    func lines(of command: RetroCommand) -> AsyncThrowingStream<Data, any Error> {
        AsyncThrowingStream { continuation in
            let ticking = Task {
                switch command.arguments.first {
                case "fix":
                    for (seconds, document) in DemoCard().cardsOfRepair(endedAt: self.now()) {
                        try? await Task.sleep(for: .seconds(seconds))
                        continuation.yield(self.json(document))
                    }
                    self.lock.withLock { self.card = DemoCard(repaired: self.now()) }
                    continuation.finish()
                case "undo":
                    try? await Task.sleep(for: .seconds(1))
                    self.lock.withLock { self.card = DemoCard() }
                    continuation.yield(self.json(DemoCard().card))
                    continuation.finish()
                case "link":
                    while !Task.isCancelled {
                        let moment = self.now()
                        let story = DemoStory(now: moment)
                        continuation.yield(self.json(story.linkSample(at: moment)))
                        try? await Task.sleep(for: .seconds(1))
                    }
                case "live":
                    do {
                        let live = try self.live(command)
                        await self.follow(live) { line in continuation.yield(self.json(line)) }
                    } catch {
                        continuation.finish(throwing: error)
                    }
                default:
                    // The stream of `deriba events --follow` stays open without new events.
                    break
                }
            }
            continuation.onTermination = { _ in
                ticking.cancel()
            }
        }
    }

    private func live(_ command: RetroCommand) throws -> DemoLive {
        let arguments = command.arguments, now = now(), story = DemoStory(now: now)
        let names = zip(arguments, arguments.dropFirst()).filter { option, _ in option == "--target" }.map { _, name in name }
        if names.isEmpty {
            return DemoLive(
                started: now,
                hosts: Array(arguments.drop { argument in argument != "--" }.dropFirst()),
                probeType: value(after: "--probe", in: arguments) ?? "ICMP",
                intervalSeconds: value(after: "--interval", in: arguments).flatMap(Double.init) ?? 1
            )
        }
        let window = story.window(of: arguments)
        return DemoLive(
            targets: try names.map { name in
                guard let target = story.target(named: name) else {
                    throw failure(story.sentence(aboutUnknownTarget: name))
                }
                return target
            },
            lastSeconds: window.upperBound.timeIntervalSince(window.lowerBound),
            now: now,
            stopped: lock.withLock { stopped }
        )
    }

    /// Prints the lines of `deriba live` until the task is canceled.
    private func follow(_ live: DemoLive, print: ([String: Any]) -> Void) async {
        print(live.startLine)
        let start = ContinuousClock.now
        let secondsBefore = now().timeIntervalSince(live.started)
        for index in 0... {
            try? await Task.sleep(until: start + .seconds(live.seconds(ofUpdate: index) - secondsBefore), clock: .continuous)
            if Task.isCancelled {
                return
            }
            live.lines(ofUpdate: index).forEach(print)
        }
    }

    private func json(_ object: [String: Any]) -> Data {
        // This cannot fail, because the objects contain only types that JSONSerialization accepts.
        (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data("{}".utf8)
    }

    private func failure(_ sentence: String) -> RetroFailure {
        RetroFailure(sentence: sentence)
    }

    private func value(after option: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: option), index + 1 < arguments.count else {
            return nil
        }
        return arguments[index + 1]
    }
}

extension String {
    /// A replacement for `hashValue`, which changes with each launch of the program. The invented numbers
    /// must stay the same.
    var hashValueStable: Int {
        utf8.reduce(5381) { hash, byte in (hash &* 33) ^ Int(byte) }
    }
}
