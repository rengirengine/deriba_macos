import Foundation
import Testing
@testable import Deriba

/// The demonstration replaces the deriba program, so the app can show its pages without it. Each of its
/// documents must decode into the type of the command.
@Suite("The documents of the demonstration")
struct DemoDocumentsTests {
    private let retro = Retro(runner: DemoRetroRunner())

    @Test("Each command answers for each time window", arguments: TimeWindow.Span.allCases)
    func documentsDecode(span: TimeWindow.Span) async throws {
        let window = TimeWindow.last(span)
        _ = try await retro.events(window)
        _ = try await retro.outages(window)
        _ = try await retro.link(window)
        _ = try await retro.load(window)
        let load = try await retro.load(window, busyAbove: .megabits10)
        #expect(load.busyAboveBitsPerSecond == BusyLimit.megabits10.bitsPerSecond)
        let diagnosis = try await retro.diagnose(window)
        #expect(!diagnosis.summary.isEmpty)
        #expect(diagnosis.windowEnd.timeIntervalSince(diagnosis.windowStart) == span.seconds)
        let report = try await retro.report(window)
        #expect(!report.targets.isEmpty)
        for target in report.targets {
            let series = try await retro.series(targetIdentifier: target.targetIdentifier, window)
            #expect(!series.rows.isEmpty)
        }
        #expect(!(try await retro.outagesReport(window)).isEmpty)
    }

    @Test("The measured time of a window is its length without the sleep of the computer", arguments: [
        (TimeWindow.Span.oneHour, 3_600.0), (.threeHours, 10_800), (.oneDay, 77_400), (.sevenDays, 595_800),
    ])
    func measuredTime(span: TimeWindow.Span, seconds: Double) async throws {
        let window = TimeWindow.last(span)
        #expect(try await retro.outages(window).measuredSeconds == seconds)
        let targets = try await retro.report(window).targets
        #expect(targets.allSatisfy { target in target.statistics.measuredSeconds == seconds })
    }

    @Test("No minute is busy above the rate of the traffic")
    @MainActor
    func busyLimits() async throws {
        let all = try await retro.load(.standard, busyAbove: .megabits1)
        #expect(all.targets.allSatisfy { target in target.receiving.minutes > 0 && target.sending.minutes > 0 })
        #expect(!all.findings.isEmpty)
        // The upload of `DemoStory` has a rate of 8 Mbit/s, and its downloads remain below 5 Mbit/s.
        let uploads = try await retro.load(.standard, busyAbove: .megabits5)
        #expect(uploads.targets.allSatisfy { target in target.receiving.minutes == 0 && target.sending.minutes > 0 })
        let none = try await retro.load(.standard, busyAbove: .megabits10)
        #expect(none.targets.allSatisfy { target in target.receiving.minutes == 0 && target.sending.minutes == 0 })
        #expect(none.findings.isEmpty)
        #expect(LoadGraph(test: nil, isTesting: false, busyLimit: .megabits10).emptyReason(of: none) != nil)
    }

    @Test("The diagnosis of a period finds what happened in it")
    func diagnosisOfPeriod() async throws {
        let story = DemoStory(now: .now)
        let outage = TimeWindow.between(story.outage.lowerBound, story.outage.upperBound)
        #expect(try await retro.diagnose(outage).location == .provider)
        let night = TimeWindow.between(story.asleep.lowerBound, story.asleep.upperBound)
        #expect(try await retro.diagnose(night).location == .notMeasured)
        #expect(try await retro.diagnose(.standard).location == .ok)
    }

    @Test("The installation, the configuration and the alerts")
    func installation() async throws {
        let report = try await retro.checkSetup()
        #expect(report.sections.count == 7)
        #expect(report.problemCount == 0)
        #expect(Set(try await retro.fileLocations().map(\.kind)) == Set(FileLocation.Kind.allCases))
        #expect(try await retro.alertRules().map(\.alertName) == ["packetloss", "latency"])
        #expect(try await retro.sendTestAlert().deliveries.count == 2)
        #expect(try await retro.sendTestAlert(named: "latency").sentences(ofAlert: "latency")
            == ["The recorder sent 1 of 1 test message.", "Check whether the notifications appeared."])
        #expect(try await retro.reload().measuredTargetCount == retro.status().targets.count)
        for target in try await retro.diagnose().targets {
            let settings = try await retro.settings(ofTarget: target.targetIdentifier)
            #expect(settings.value(of: "host") == target.host)
            #expect(settings.sections.map(\.title) == ["Target \(target.targetIdentifier)", "Probe \(target.probeName)", "Storage"])
        }
    }

    @Test("Live pings to hosts that answer, that are silent and that do not exist", .stopsHang)
    func live() async throws {
        let lines = retro.live(
            hosts: ["1.1.1.1", "192.0.2.1", "name.invalid"], probeType: "Traceroute", settings: [], intervalSeconds: 0.1
        )
        var rows: LiveRows?
        for try await line in lines {
            switch line {
            case .start(let start): rows = LiveRows(start)
            case .update(let update): rows?.add(update)
            case .event, .other: Issue.record("The first seconds have another line")
            }
            if let hosts = rows?.hosts, hosts.allSatisfy({ host in !host.series.rows.isEmpty }) {
                break
            }
        }
        let hosts = try #require(rows).hosts
        #expect(hosts.map(\.series.isSilent) == [false, true, true])
        #expect(hosts.map(\.routers.count) == [4, 4, 0])
        #expect(hosts.map(\.problem) == [nil, "The host is not responding.", "cannot find the IP address of \"name.invalid\": lookup name.invalid: no such host"])
    }

    @Test("The pings of the recorder come with those of the last 30 minutes, and they end when the recording stops", .stopsHang)
    func livePingsOfTargets() async throws {
        let retro = Retro(runner: DemoRetroRunner())
        let targets = try await retro.diagnose().targets.map(\.targetIdentifier)
        /// The rows after the stored pings and this number of live updates.
        func rows(updateCount: Int) async throws -> LiveRows {
            var rows: LiveRows?
            for try await line in retro.live(targetIdentifiers: targets) {
                switch line {
                case .start(let start): rows = LiveRows(start, followsRecorder: true)
                case .update(let update): rows?.add(update)
                case .event(let event): rows?.add(event)
                case .other: Issue.record("The app does not know a line of the demonstration")
                }
                if case .update(let update) = line, let rows, update.moment.timeIntervalSince(rows.started) > 31 * 60 + Double(updateCount) - 1.5 {
                    return rows
                }
            }
            throw RetroFailure(sentence: "The lines ended.")
        }
        let recorded = try await rows(updateCount: 3)
        #expect(recorded.notes.isEmpty)
        #expect(recorded.hosts.map(\.id) == targets)
        #expect(!recorded.marks.isEmpty)
        for host in recorded.hosts {
            let document = recorded.document(of: host.series, lasting: .thirtyMinutes)
            #expect(try #require(document.rows.first).end <= document.start.addingTimeInterval(60))
            #expect(host.summary?.waiting == 0)
        }
        #expect(recorded.hosts.contains { host in recorded.hasNewPings(host) })

        try await retro.stop()
        let stopped = try await rows(updateCount: 3)
        #expect(stopped.notes.count == 1)
        #expect(!stopped.hosts.contains { host in stopped.hasNewPings(host) })
        await #expect(throws: RetroFailure.self) {
            for try await _ in retro.live(targetIdentifiers: ["Internet.Nowhere"]) {}
        }
    }

    @Test("The login service and the address of the metrics")
    func loginService() async throws {
        let retro = Retro(runner: DemoRetroRunner())
        #expect(try await !retro.isLoginServiceInstalled())
        try await retro.installLoginService(metricsAddress: "127.0.0.1:9375")
        #expect(try await retro.isLoginServiceInstalled())
        #expect(try await retro.status().metricsAddress == "127.0.0.1:9375")
        try await retro.removeLoginService()
        #expect(try await !retro.isLoginServiceInstalled())
        try await retro.start(metricsAddress: nil)
        #expect(try await retro.status().metricsAddress == nil)
    }

    @Test("The state of this moment")
    func now() async throws {
        let status = try await retro.status()
        let diagnosis = try await retro.diagnose()
        #expect(diagnosis.location == .wifi)
        #expect(diagnosis.location.place == .wifi)
        #expect(diagnosis.severity == .degraded)
        #expect(diagnosis.targets.count == status.targets.count)
        #expect(status.targets.filter { target in target.routeIntervalSeconds != nil }.map(\.targetIdentifier) == ["Internet.Cloudflare"])
        #expect(status.targets.allSatisfy { target in target.lastMinute?.medianMilliseconds != nil })
    }

    @Test("The route lists the routers before the target, as Deriba does")
    func route() async throws {
        let diagnosis = try await retro.diagnose()
        let target = try #require(diagnosis.targets.first { target in target.probeName == "Traceroute" })
        let document = try await retro.hops(targetIdentifier: target.targetIdentifier, .standard)
        #expect(document.hops.map(\.hopNumber) == [1, 2, 3, 4])
        #expect(document.destinationHopNumber == 5)
        #expect(document.hops.filter { hop in hop.answered }.count == 3)
        let hop = try #require(document.hops.first { hop in hop.answered })
        let series = try await retro.series(targetIdentifier: target.targetIdentifier, hopNumber: hop.hopNumber, .standard)
        #expect(!series.measuredRows.isEmpty)
    }

    @Test("The exports are text of their format")
    func exports() async throws {
        let diagnosis = try await retro.diagnose()
        let target = try #require(diagnosis.targets.first)
        for format in ExportFormat.allCases {
            let data = try await retro.export(targetIdentifier: target.targetIdentifier, hopNumber: nil, .standard, format: format)
            #expect(!data.isEmpty, "\(format)")
        }
    }

    @Test("A note appears in the event log, and the recording stops and starts")
    func actions() async throws {
        let retro = Retro(runner: DemoRetroRunner())
        let note = try await retro.note("Restarted the router")
        #expect(note.eventKind == .note)
        await retro.measurementsWereStored()
        let events = try await retro.events(.last(.oneHour))
        #expect(events.contains { event in event.description == "Restarted the router" })

        try await retro.stop()
        await #expect(throws: RetroFailure.self) {
            try await retro.status()
        }
        try await retro.start()
        _ = try await retro.status()
        let test = try await retro.measureLoad()
        #expect(test.endedAt > Date(timeIntervalSince1970: 0))
    }
}
