import Foundation
import SwiftUI
import Testing
@testable import Deriba

/// Tests how the Route graph interprets a route. Packet loss at one hop indicates a problem if the later hops
/// or the target also lose pings (wiki/configuration.md). Therefore, the graph emphasizes the values that
/// continue to the end of the route.
@Suite("The reading of a route")
struct RouteReadingTests {
    private func statistics(_ median: Double?, loss: Double?) -> PingStatistics {
        PingStatistics(
            sent: 100, lost: 0, notSent: 0, measuredSeconds: 500, lossPercent: loss, medianMilliseconds: median,
            jitterMilliseconds: nil, fastestMilliseconds: nil, slowestMilliseconds: nil
        )
    }

    private func hop(
        _ number: Int, _ median: Double?, continuing continuingMedian: Double, loss: Double? = 0, continuingLoss: Double = 0
    ) -> Hop {
        Hop(
            hopNumber: number, addresses: median == nil ? [] : ["192.0.2.\(number)"], statistics: statistics(median, loss: loss),
            continuingMedianMilliseconds: continuingMedian, continuingLossPercent: continuingLoss
        )
    }

    private func reading(of hops: [Hop], lossStartsAt lossStart: Int? = nil, target: PingStatistics) -> RouteReading {
        RouteReading(HopsDocument(
            destinationHopNumber: hops.count + 1, hops: hops, lossStartsAtHopNumber: lossStart, routeEntries: [], routeSince: nil,
            target: TargetSummary(targetIdentifier: "Internet.A", host: "192.0.2.9", measuredSince: nil, statistics: target, problem: "")
        ))
    }

    private func isClose(_ value: Double?, _ expected: Double) -> Bool {
        guard let value else {
            return false
        }
        return abs(value - expected) < 0.000_1
    }

    @Test("The tallest riser is the hop that adds the most latency that continues")
    func largestStep() throws {
        let reading = reading(of: [
            hop(1, 2.43, continuing: 2.43),
            hop(2, 7.67, continuing: 7.67),
            hop(3, nil, continuing: 12.8, loss: nil, continuingLoss: 2),
            hop(4, 12.8, continuing: 12.8, loss: 2, continuingLoss: 2),
        ], lossStartsAt: 4, target: statistics(13.8, loss: 2))
        let largest = try #require(reading.largestStep)
        #expect(largest.hopNumber == 2)
        #expect(isClose(largest.addedMilliseconds, 5.24))
        // A hop without a reply does not count as a step.
        #expect(reading.steps[2].continuingMilliseconds == nil)
        #expect(reading.steps[2].addedMilliseconds == nil)
        #expect(isClose(reading.steps[3].addedMilliseconds, 12.8 - 7.67))
        #expect(isClose(reading.steps.last?.addedMilliseconds, 1))
        #expect(reading.steps.last?.name == "the target")
        #expect(reading.firstStepWithContinuingLoss?.hopNumber == 4)
    }

    @Test("A router that answers its own pings slowly adds no latency to the route")
    func slowRepliesOfOneRouter() {
        let reading = reading(of: [
            hop(1, 3, continuing: 3),
            hop(2, 80, continuing: 9, loss: 30),
            hop(3, 9, continuing: 9),
        ], target: statistics(10, loss: 0))
        let second = reading.steps[1]
        // Of the 80 ms, 9 ms continue to the end of the route. The remaining 71 ms affect only the replies of
        // this router.
        #expect(isClose(second.continuingMilliseconds, 9))
        #expect(isClose(second.addedMilliseconds, 6))
        #expect(isClose(second.ownExcessMilliseconds, 71))
        #expect(isClose(second.continuingLossPercent, 0))
        #expect(reading.largestStep?.hopNumber == 2)
        #expect(reading.firstStepWithContinuingLoss == nil)
    }

    @Test("Packet loss begins at the hop that deriba names, or at the target when only the target loses pings")
    func continuingLoss() {
        let hops = [hop(1, 3, continuing: 3), hop(2, 8, continuing: 8, loss: 12, continuingLoss: 10)]
        let lossy = reading(of: hops, lossStartsAt: 2, target: statistics(10, loss: 10))
        #expect(lossy.firstStepWithContinuingLoss?.hopNumber == 2)
        #expect(isClose(lossy.firstStepWithContinuingLoss?.continuingLossPercent, 10))

        let goodHops = [hop(1, 3, continuing: 3), hop(2, 8, continuing: 8)]
        let lossyTarget = reading(of: goodHops, target: statistics(10, loss: 4))
        #expect(lossyTarget.firstStepWithContinuingLoss?.isTarget == true)
        // The app would display this packet loss as 0.0%.
        #expect(reading(of: goodHops, target: statistics(10, loss: 0.04)).firstStepWithContinuingLoss == nil)
    }

    /// The first two routers of a route whose target loses pings. The first router has no measurements in the
    /// time window.
    private func routeWithForgottenRouter(destinationHopNumber: Int?) -> HopsDocument {
        let forgotten = Hop(
            hopNumber: 1, addresses: ["192.0.2.1"], statistics: statistics(nil, loss: nil),
            continuingMedianMilliseconds: nil, continuingLossPercent: nil
        )
        return HopsDocument(
            destinationHopNumber: destinationHopNumber, hops: [forgotten, hop(2, 8, continuing: 8)], lossStartsAtHopNumber: nil,
            routeEntries: [], routeSince: nil,
            target: TargetSummary(
                targetIdentifier: "Internet.A", host: "192.0.2.9", measuredSince: nil, statistics: statistics(10, loss: 4), problem: ""
            )
        )
    }

    @Test("The place of a loss is unknown while a router that has answered before has no measurements", arguments: [3, nil])
    @MainActor
    func unknownLossStart(destinationHopNumber: Int?) {
        let document = routeWithForgottenRouter(destinationHopNumber: destinationHopNumber)
        #expect(document.hasUnknownLossStart)
        #expect(RouteReading(document).firstStepWithContinuingLoss == nil)
        let caption = RouteGraph(targetIdentifier: "Internet.A", selection: .constant(nil)).caption(of: document)
        #expect(caption.contains("The target lost \(Format.percent(4)) of the pings."), "\(caption)")
        #expect(caption.contains("Deriba could not locate the beginning of the packet loss"), "\(caption)")
    }

    @Test("The numbers of the demonstration begin with the change of its route")
    func routeSince() async throws {
        let retro = Retro(runner: DemoRetroRunner())
        let day = try await retro.hops(targetIdentifier: "Internet.Cloudflare", .last(.oneDay))
        let changed = try #require(day.routeEntries.first?.observedAt)
        #expect(day.routeSince == changed)
        // After the change of the route, almost 13 hours of the day remain.
        #expect(day.target.statistics.measuredSeconds < 13.2 * 3_600)
        #expect(try await retro.hops(targetIdentifier: "Internet.Cloudflare", .last(.threeHours)).routeSince == nil)
    }

    @Test("The scale of a live graph goes up with a block, and down when all blocks are low and the host answers")
    func liveCeiling() {
        func ceiling(host: Double?, router: Double = 2, after last: Double?) -> Double {
            reading(
                of: [hop(1, router, continuing: min(router, host ?? router))], target: statistics(host, loss: host == nil ? 100 : 0)
            ).liveCeiling(after: last)
        }
        #expect(ceiling(host: 12, after: nil) == 15)
        #expect(ceiling(host: 15.1, after: 15) == 20)
        #expect(ceiling(host: 10.1, after: 20) == 20)
        #expect(ceiling(host: 9.9, after: 20) == 10)
        // The slow replies of the router do not affect the host. However, they appear as a box on the block
        // of the router, which must fit on the scale.
        #expect(ceiling(host: 12, router: 18, after: 15) == 20)
        // Only the router responds.
        #expect(ceiling(host: nil, after: 15) == 15)
        #expect(ceiling(host: nil, router: 16, after: 15) == 20)
    }

    @Test("The graph says why it does not have anything to draw, and draws each route with a measurement")
    @MainActor
    func emptyReason() {
        let unmeasured = PingStatistics(
            sent: 0, lost: 0, notSent: 0, measuredSeconds: 0, lossPercent: nil, medianMilliseconds: nil,
            jitterMilliseconds: nil, fastestMilliseconds: nil, slowestMilliseconds: nil
        )
        func reason(destinationHopNumber: Int?, hops: [PingStatistics], target: PingStatistics) -> String? {
            RouteGraph(targetIdentifier: "Internet.A", selection: .constant(nil)).emptyReason(of: HopsDocument(
                destinationHopNumber: destinationHopNumber,
                hops: hops.enumerated().map { index, statistics in
                    Hop(
                        hopNumber: index + 1, addresses: ["192.0.2.\(index + 1)"], statistics: statistics,
                        continuingMedianMilliseconds: nil, continuingLossPercent: nil
                    )
                },
                lossStartsAtHopNumber: nil, routeEntries: [], routeSince: nil,
                target: TargetSummary(targetIdentifier: "Internet.A", host: "192.0.2.9", measuredSince: nil, statistics: target, problem: "")
            ))
        }
        let measured = statistics(3, loss: 0), silent = statistics(nil, loss: 100)
        let notMeasured = "The recorder did not measure the routers along the path to this target in this time window."
        #expect(reason(destinationHopNumber: nil, hops: [], target: unmeasured) == notMeasured)
        // For a time window without measurements, deriba returns the routers without statistics.
        #expect(reason(destinationHopNumber: 3, hops: [unmeasured, unmeasured], target: unmeasured) == notMeasured)
        #expect(reason(destinationHopNumber: 1, hops: [], target: measured)
            == "This Mac reaches the target directly, without any routers along the path.")
        #expect(reason(destinationHopNumber: 3, hops: [unmeasured, measured], target: unmeasured) == nil)
        #expect(reason(destinationHopNumber: 3, hops: [unmeasured, unmeasured], target: measured) == nil)
        #expect(reason(destinationHopNumber: nil, hops: [silent], target: silent) == nil)
    }

    @Test("A route without answers has no steps to name")
    func noAnswers() {
        let silent = Hop(
            hopNumber: 1, addresses: [], statistics: statistics(nil, loss: nil),
            continuingMedianMilliseconds: nil, continuingLossPercent: nil
        )
        let reading = reading(of: [silent], target: statistics(nil, loss: nil))
        #expect(reading.steps.map(\.hopNumber) == [1, 2])
        #expect(reading.largestStep == nil)
        #expect(reading.firstStepWithContinuingLoss == nil)
    }

    /// The route of the demonstration after its target has stopped responding. Deriba cannot determine the
    /// hop number of such a target.
    private func routeToSilentTarget() async throws -> HopsDocument {
        let command = RetroCommand.hops(targetIdentifier: "Internet.Cloudflare", .standard)
        let output = try await DemoRetroRunner().output(of: command).changingDocument { document in
            document["destination_hop_number"] = NSNull()
            var target = try #require(document["target"] as? [String: Any])
            target["median_milliseconds"] = NSNull()
            target["loss_percent"] = 100
            document["target"] = target
        }
        return try RetroJSON.decode(HopsDocument.self, from: output, of: command)
    }

    @Test("A target that does not answer ends the route with its packet loss")
    @MainActor
    func silentTarget() async throws {
        let document = try await routeToSilentTarget()
        #expect(document.hops.map(\.hopNumber) == [1, 2, 3, 4])
        let last = try #require(RouteReading(document).steps.last)
        #expect(last.isTarget)
        #expect(last.hopNumber == 5)
        #expect(last.continuingMilliseconds == nil)
        #expect(isClose(last.continuingLossPercent, 100))
        let caption = RouteGraph(targetIdentifier: "Internet.Cloudflare", selection: .constant(nil)).caption(of: document)
        #expect(caption.contains("The target lost \(Format.percent(100)) of the pings."), "\(caption)")
        let row = try #require(RouteRow.rows(of: document).last)
        #expect(row.isTarget)
        #expect(row.statistics?.lossPercent == 100)
        #expect([1, 4, row.id].map(document.numberText) == ["1", "4", "?"])
    }
}
