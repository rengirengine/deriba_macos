import Foundation
import Testing
@testable import Deriba

/// wiki/json.md defines the documents that the deriba program prints, and wiki/api.md defines the document
/// with the status. Each example must decode into the type that the app uses for the command, and the
/// demonstration must print the same fields.
@Suite("The examples of wiki/json.md", .enabled(if: Neighbor.hasDocumentation))
struct DocumentationExamplesTests {
    /// The code blocks below a heading, in their order.
    private func examples(in file: URL = Neighbor.documentationOfJSON, under heading: String) throws -> [Data] {
        let text = try String(contentsOf: file, encoding: .utf8)
        var examples: [Data] = []
        var currentHeading = ""
        var example: [Substring]?
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if let lines = example {
                if line.hasPrefix("```") {
                    if currentHeading == heading {
                        examples.append(Data(lines.joined(separator: "\n").utf8))
                    }
                    example = nil
                } else {
                    example = lines + [line]
                }
            } else if line.hasPrefix("```json") {
                example = []
            } else if line.hasPrefix("## ") {
                currentHeading = String(line.dropFirst(3))
            }
        }
        return examples
    }

    private func decode<Document: Decodable>(_ type: Document.Type, example index: Int, under heading: String) throws -> Document {
        let examples = try examples(under: heading)
        try #require(examples.count > index, "wiki/json.md has no example \(index + 1) under \(heading)")
        return try RetroJSON.decode(type, from: examples[index], of: .ofTest)
    }

    @Test func status() throws {
        let examples = try examples(in: Neighbor.documentationOfStatus, under: "GET /v1/status")
        let document = try RetroJSON.decode(StatusDocument.self, from: try #require(examples.first), of: .status)
        #expect(document.measuredUntil == Date(timeIntervalSince1970: 1_700_002_380))
        let target = try #require(document.targets.first)
        #expect(target.intervalSeconds == 1)
        #expect(target.routeIntervalSeconds == nil)
        #expect(target.lastMinute?.lossPercent == 5)
        #expect(target.activeAlerts.map(\.alertName) == ["packetloss"])
        #expect(document.workerProblem == nil)
    }

    @Test func events() throws {
        let document = try decode(EventsDocument.self, example: 0, under: "`deriba events`")
        #expect(document.events.first?.eventKind == .note)
        #expect(document.events.first?.eventNumber == 1_797_778_557_123)
        #expect(document.events.first?.description == "The technician replaced the modem.")
    }

    @Test func diagnose() throws {
        let document = try decode(DiagnoseDocument.self, example: 0, under: "`deriba diagnose`")
        #expect(!document.summary.isEmpty)
        #expect(document.severity == .degraded)
        #expect(document.location == .wifi)
        #expect(document.location.place == .wifi)
        #expect(document.targets.first?.targetIdentifier == "Local.Router")
        #expect(document.targets.first?.state == .slow)
        #expect(document.targets.first?.layer == .router)
        #expect(document.link.signalStrength == .weak)
        #expect(Advice(document.advice).actions.isEmpty)
    }

    @Test func outages() throws {
        let document = try decode(OutagesDocument.self, example: 0, under: "`deriba outages`")
        #expect(document.incidents.count == 1)
        let incident = try #require(document.incidents.first)
        #expect(incident.kind == .outage)
        #expect(incident.location == .provider)
        #expect(incident.end >= incident.start)
        // The times of the outage are exact and have fractions of a second.
        #expect(incident.outages == [Incident.Outage(start: incident.start, end: incident.end)])
        #expect(incident.start == Date(timeIntervalSince1970: 1_797_723_312.1))
        #expect(incident.downSeconds == 1_500.4)
        #expect(document.onlyHoursUntil == nil)
    }

    @Test func link() throws {
        let document = try decode(LinkDocument.self, example: 0, under: "`deriba link`")
        #expect(document.interfaceName == "en0")
        #expect(document.signalStrength == .strong)
        #expect(document.history?.rows.map(\.signalStrength) == [.strong])
        let sample = try decode(LinkSample.self, example: 1, under: "`deriba link`")
        #expect(sample.signalDbm == -52)
        #expect(sample.signalStrength == .strong)
    }

    @Test func load() throws {
        let document = try decode(LoadDocument.self, example: 0, under: "`deriba load`")
        #expect(document.targets.first?.sendingEffect == .slowerAndMoreLoss)
        #expect(document.targets.first?.idle.minutes == 96)
        let test = try decode(LoadTestDocument.self, example: 1, under: "`deriba load`")
        #expect(test.endedAt > Date(timeIntervalSince1970: 0))
        #expect(test.effect == .slower)
    }

    @Test func report() throws {
        let document = try decode(ReportDocument.self, example: 0, under: "`deriba report`")
        #expect(document.ipVersions.map(\.ipVersion) == [4, 6])
        #expect(document.summary(ofTarget: "Internet.Cloudflare")?.statistics.jitterMilliseconds == 0.9)
    }

    @Test func hops() throws {
        let document = try decode(HopsDocument.self, example: 0, under: "`deriba hops`")
        #expect(document.targetPosition == 3)
        #expect(document.hops.map(\.continuingMedianMilliseconds) == [2.1])
        #expect(document.hops.map(\.continuingLossPercent) == [0])
        // The first router has no packet loss, so the loss begins at the target, which is hop 3.
        #expect(document.lossStartsAtHopNumber == 3)
        #expect(document.routeSince == document.routeEntries.first?.observedAt)
        #expect(document.target.statistics.lossPercent == 0.1)
        #expect(document.routeEntries.map(\.kind) == [.routeChanged])
        #expect(document.hops[0].names == ["fritz.box"])
        #expect(document.hops[0].addressesAndDomain == "192.168.1.1, fritz.box")
    }

    @Test func export() throws {
        let document = try decode(SeriesDocument.self, example: 0, under: "`deriba export`")
        #expect(document.rows.map(\.distributionMilliseconds.count) == [20])
        #expect(document.measuredRows == document.rows)
    }

    @Test func live() throws {
        let heading = "`deriba live`"
        guard case .start(let start) = try decode(LiveLine.self, example: 0, under: heading),
              case .update(let update) = try decode(LiveLine.self, example: 1, under: heading),
              case .event(let event) = try decode(LiveLine.self, example: 2, under: heading) else {
            Issue.record("The lines are not a start, an update and an event")
            return
        }
        #expect(start.targets.map(\.targetIdentifier) == update.targets.map(\.targetIdentifier))
        #expect(start.targets.map(\.intervalSeconds) == [1])
        #expect(start.targets.map(\.resolutionSeconds) == [1])
        #expect(start.targets.map(\.routeResolutionSeconds) == [5])
        let target = try #require(update.targets.first)
        #expect(target.rows.map(\.distributionMilliseconds) == [[14]])
        #expect(target.rows.allSatisfy { row in row.end > start.started && row.end < update.moment })
        #expect(target.summary.sent == 5)
        #expect(target.summary.lossPercent == 20)
        #expect(target.hops.map(\.address) == ["192.168.1.1"])
        #expect(event.eventKind == .computerWoke)
    }

    @Test func configuration() throws {
        let settings = try decode(EffectiveSettingsDocument.self, example: 0, under: "`deriba config explain`")
        let target = try #require(settings.targets.first)
        #expect(target.targetIdentifier == "Internet.Cloudflare")
        #expect(target.settings.map(\.origin.kind) == [.setHere])
        #expect(target.probe?.settings.map(\.origin.kind) == [.setHere, .standard])
        #expect(target.storage?.keptData.count == 3)
        #expect(target.sections.map(\.title) == ["Target Internet.Cloudflare", "Probe ICMP", "Storage", "Alerts"])
        let files = try decode(FileLocationsDocument.self, example: 0, under: "`deriba config paths`")
        #expect(files.paths.map(\.kind) == [.configuration, .other])
    }

    @Test func alerts() throws {
        let heading = "`deriba alerts`"
        let list = try decode(AlertsDocument.self, example: 0, under: heading)
        #expect(list.alerts.map { alert in AlertType(rawValue: alert.alertType) } == [.loss])
        #expect(!(try decode(PatternMeaning.self, example: 1, under: heading)).patternExplanation.isEmpty)
        #expect(try decode(PatternTest.self, example: 2, under: heading).patternMatches)
        let report = try decode(AlertTestReport.self, example: 3, under: heading)
        #expect(report.deliveries.map(\.recipientKind) == [.desktopNotification])
    }

    @Test func installation() throws {
        #expect(!(try decode(LoginServiceDocument.self, example: 0, under: "`deriba service`")).serviceFileExists)
        let report = try decode(SetupReport.self, example: 0, under: "`deriba doctor`")
        #expect(report.sections.flatMap(\.checks).map(\.state) == [.problem, .ok, .absent])
        #expect(report.problemCount == 1)
    }

    @Test func marks() throws {
        let mark = try decode(Mark.self, example: 0, under: "Marks")
        #expect(mark.kind == .asleep)
        #expect(mark.end >= mark.start)
    }

    @Test func card() throws {
        let broken = try decode(CardDocument.self, example: 0, under: "The card")
        #expect(broken.state == .open)
        #expect(broken.action?.repair == "change_name_server")
        #expect(broken.severity == .down)
        let repaired = try decode(CardDocument.self, example: 1, under: "The card")
        #expect(repaired.state == .done)
        #expect(repaired.undo?.recordId.isEmpty == false)
        #expect(repaired.repairedToday.map(\.unixSeconds) == [Date(timeIntervalSince1970: 1_798_354_400)])
        #expect(repaired.severity == .ok)
    }

    @Test func languageModel() throws {
        let model = try decode(LanguageModelDocument.self, example: 0, under: "`deriba llm`")
        #expect(model.isConnected && model.service != .nothing && model.companyService == .nothing)
        #expect(model.monthlyLimitDollars == 5)
    }

    @Test func license() throws {
        let license = try decode(LicenseDocument.self, example: 0, under: "`deriba license`")
        #expect(license.state == .expired)
        #expect(license.trialEnds == Date(timeIntervalSince1970: 1_799_568_000))
        #expect(license.locked == [.history, .report, .automatic, .box])
    }

    @Test func company() throws {
        let company = try decode(CompanyDocument.self, example: 0, under: "`deriba connect`")
        #expect(company.isConnected)
        #expect(company.lastContact == Date(timeIntervalSince1970: 1_798_358_400))
    }

    // MARK: The demonstration

    /// Returns the paths of the fields that exist in only one of two documents. For lists, it compares only
    /// the first elements.
    private func differences(between example: Any, and document: Any, at path: String = "") -> [String] {
        if let example = example as? [String: Any], let document = document as? [String: Any] {
            let names = Set(example.keys).union(document.keys)
            return names.sorted().flatMap { name in
                guard let first = example[name], let second = document[name] else {
                    return ["\(path).\(name)"]
                }
                return differences(between: first, and: second, at: "\(path).\(name)")
            }
        }
        if let first = (example as? [Any])?.first, let second = (document as? [Any])?.first {
            return differences(between: first, and: second, at: path)
        }
        return []
    }

    @Test("The demonstration prints the fields of the examples")
    func demonstration() throws {
        let story = DemoStory(now: .now)
        let window = story.before(hours: 24)...story.now
        let target = try #require(story.target(named: "Internet.Cloudflare"))
        let live = DemoLive(started: story.now, hosts: ["1.1.1.1"], probeType: "Traceroute", intervalSeconds: 1)
        let documents: [(heading: String, example: Int, document: [String: Any])] = [
            ("The card", 0, DemoCard().card),
            ("The card", 1, DemoCard(repaired: story.now, isAnswered: true).card),
            ("`deriba diagnose`", 0, story.diagnosis()),
            ("`deriba diagnose`", 0, story.diagnosis(in: window)),
            ("`deriba outages`", 0, story.outages(in: window)),
            ("`deriba link`", 0, story.link(in: window)),
            ("`deriba link`", 1, story.linkSample(at: story.now)),
            ("`deriba load`", 0, story.load(in: window)),
            ("`deriba load`", 1, story.loadTest(endedAt: story.now)),
            ("`deriba report`", 0, story.report(in: window)),
            ("`deriba hops`", 0, story.hops(of: target, in: window)),
            ("`deriba export`", 0, story.series(of: target, hopNumber: nil, in: window)),
            ("`deriba live`", 0, live.startLine),
            ("`deriba live`", 1, try #require(live.lines(ofUpdate: 1).last)),
            ("`deriba live`", 2, try #require(live.lines(ofUpdate: 150).first)),
            ("`deriba config explain`", 0, ["targets": [story.settings(of: target)]]),
            ("`deriba alerts`", 0, ["alerts": story.alertRules()]),
        ]
        for (heading, index, document) in documents {
            let example = try JSONSerialization.jsonObject(with: examples(under: heading)[index])
            #expect(differences(between: example, and: document) == [], "\(heading), example \(index + 1)")
        }
        let status = try JSONSerialization.jsonObject(with: examples(in: Neighbor.documentationOfStatus, under: "GET /v1/status")[0])
        #expect(differences(between: status, and: story.status()) == [])
    }
}
