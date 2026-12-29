import AppKit
import SwiftUI
import Testing
@testable import Deriba

@Suite("The captions of the graphs")
@MainActor
struct CaptionTests {
    /// A document with one target for each of these effects of received traffic. It has no findings, as if no
    /// effect was known to be harmful.
    private func load(receivingEffects: [LoadEffect]) -> LoadDocument {
        LoadDocument(
            busyAboveBitsPerSecond: 5_000_000, findings: [],
            targets: receivingEffects.enumerated().map { index, effect in
                LoadedTarget(
                    targetIdentifier: "Internet.Target\(index)",
                    idle: LoadGroup(minutes: 1_250, medianMilliseconds: 12, lossPercent: 0),
                    receiving: LoadGroup(minutes: effect == .unknown ? 2 : 100, medianMilliseconds: 13, lossPercent: 0),
                    sending: LoadGroup(minutes: 0, medianMilliseconds: nil, lossPercent: nil),
                    receivingEffect: effect, sendingEffect: .unknown
                )
            }
        )
    }

    @Test("Under Load reports a missing effect only for the targets that Deriba has compared")
    func comparedTargets() {
        let nothingCompared = LoadGraph().caption(of: load(receivingEffects: [.unknown, .unknown]))
        #expect(nothingCompared.hasPrefix("Deriba could not compare the round-trip times, because "), "\(nothingCompared)")
        let oneCompared = LoadGraph().caption(of: load(receivingEffects: [.noEffect, .unknown]))
        #expect(oneCompared.hasPrefix("The traffic of this Mac did not affect the round-trip times or the packet loss of 1 target."), "\(oneCompared)")
    }

    @Test("Traffic counts the busy measurements without the analysis of `deriba load`")
    func busyMeasurements() async throws {
        let retro = Retro(runner: RunnerWithAnswers { command in
            guard command.arguments.first != "load" else {
                throw RetroFailure(sentence: "The analysis failed.")
            }
            return nil
        })
        let graph = TrafficGraph(live: LiveLink(), busyLimit: .megabits10)
        let caption = graph.caption(of: try await graph.load(from: retro, window: .standard))
        #expect(caption.hasSuffix(" it received or sent at least \(Format.bitsPerSecond(10_000_000)), the limit for busy minutes."), "\(caption)")
    }

    @Test("Path leaves out the signal of the latest connection when this Mac is not connected to a network")
    func pathWithoutNetwork() async throws {
        let document = try await DiagnoseDocument.withoutNetwork()
        let caption = PathGraph(diagnosis: document).caption(of: document)
        #expect(caption.hasPrefix("The router "), "\(caption)")
    }

    @Test("Outages counts a time without a network by itself, and not as an outage of the connection")
    func timeWithoutNetwork() async throws {
        let document = try await OutagesDocument.withTimeWithoutNetwork()
        #expect(document.incidents.map(\.kind) == [.outage, .packetLoss, .notConnected])
        let caption = OutagesGraph(selection: .constant(nil)).caption(of: document)
        let parts = Format.list(["1 outage", "1 period of packet loss", "1 period without a network connection"])
        #expect(caption.contains(" of measurements, the recorder detected \(parts)."), "\(caption)")
        #expect(caption.contains("Your internet connection was interrupted for \(Format.duration(seconds: 1_500)) in total."), "\(caption)")
        let incident = try #require(document.incidents.last)
        #expect(incident.kind.title == "Not Connected")
        #expect(incident.location.title == "Link to Router")
        #expect(incident.outages.isEmpty)
        // `outages` contains the exact times.
        let outage = try #require(document.incidents.first)
        #expect(outage.outages.map(\.start) == [outage.start])
        #expect(outage.downSeconds == 1_500)
    }

    @Test("The pointer selects the incident whose mark is under it, also for two short outages in a row", arguments: [900.0, 300])
    func stopsOfShortOutages(width: Double) async throws {
        let template = try #require(try await OutagesDocument.withTimeWithoutNetwork().incidents.first)
        let start = Date(timeIntervalSince1970: 1_797_780_000)
        let incidents = [600.0, 605].map { minutes in
            Incident(
                start: start.addingTimeInterval(minutes * 60), end: start.addingTimeInterval((minutes + 1) * 60), durationSeconds: 60,
                kind: .outage, outages: [], downSeconds: 60, lossPercent: 100, isOngoing: false, location: template.location,
                summary: "", explanation: [], marks: [], targets: []
            )
        }
        let frame = PlotFrame(size: CGSize(width: width, height: 100), margins: PlotMargins(), span: start...start.addingTimeInterval(86_400))
        let stops = OutagesDrawing.stops(of: incidents, in: frame)
        #expect(stops.count == 2 && stops[0].upperBound <= stops[1].lowerBound)
        #expect(stops[0].contains(incidents[0].start.addingTimeInterval(30)))
        // The mark of the second outage is at least 5 points wide and begins after the first one.
        let second = frame.x(stops[1].lowerBound)...frame.x(stops[1].upperBound)
        #expect(second.upperBound - second.lowerBound >= 5)
        #expect(second.lowerBound >= frame.x(incidents[0].end))
    }

    @Test("A selected incident stays selected when a new document gives it another start")
    func selectionInANewDocument() async throws {
        let template = try #require(try await OutagesDocument.withTimeWithoutNetwork().incidents.first)
        let start = Date(timeIntervalSince1970: 1_797_780_000)
        func incident(_ kind: IncidentKind, minutes: ClosedRange<Double>) -> Incident {
            Incident(
                start: start.addingTimeInterval(minutes.lowerBound * 60), end: start.addingTimeInterval(minutes.upperBound * 60),
                durationSeconds: (minutes.upperBound - minutes.lowerBound) * 60, kind: kind, outages: [], downSeconds: 0,
                lossPercent: nil, isOngoing: false, location: template.location, summary: "", explanation: [], marks: [], targets: []
            )
        }
        func document(_ incidents: [Incident]) -> OutagesDocument {
            OutagesDocument(
                downSeconds: 0, incidents: incidents, measuredSeconds: 86_400, onlyHoursUntil: nil,
                windowStart: start, windowEnd: start.addingTimeInterval(86_400)
            )
        }
        let selected = incident(.packetLoss, minutes: 10...30)
        let shortened = incident(.packetLoss, minutes: 12...30)
        let later = incident(.packetLoss, minutes: 40...50)
        #expect(document([shortened, later]).incident(matching: selected) == shortened)
        #expect(document([incident(.packetLoss, minutes: 5...12), selected]).incident(matching: selected) == selected)
        #expect(document([incident(.outage, minutes: 12...30), later]).incident(matching: selected) == nil)
    }

    @Test("Outages shows the sentence of Deriba for a place that the app does not know")
    func unknownPlace() async throws {
        let sentence = "The problem is the satellite of your ISP."
        let output = try await DemoRetroRunner().output(of: .outages(.standard)).changingDocument { document in
            let incidents = try #require(document["incidents"] as? [[String: Any]])
            document["incidents"] = incidents.map { incident in
                incident.adding(["location": "satellite", "summary": sentence])
            }
        }
        let document = try RetroJSON.decode(OutagesDocument.self, from: output, of: .outages(.standard))
        let incident = try #require(document.incidents.first)
        #expect(incident.placeOfProblem == sentence)
        let playhead = Playhead()
        playhead.moment = incident.start
        let view = NSHostingView(rootView: OutagesDrawing(
            document: document, selection: .constant(nil), context: .atRest(playhead: playhead)
        ).environment(\.accessibilityEnabled, true))
        view.frame = CGRect(x: 0, y: 0, width: 852, height: OutagesGraph.spec.height)
        view.layoutSubtreeIfNeeded()
        let reading = try #require(words(in: view).last)
        #expect(reading.contains(sentence) && !reading.contains("Location of problem"), "\(reading)")
    }
}
