import Foundation

extension LiveHost {
    /// The route as the Route graph draws it, with the statistics of all pings since the start. A router or
    /// host that has stopped responding has no latency, so the graph never shows an outdated value.
    ///
    /// `deriba live` reports each router separately. The continuing values are therefore computed here as in
    /// `deriba hops`. They are the minimum of the values of a router, of all later routers and of the host.
    var route: HopsDocument {
        let host = PingStatistics(summary, isSilent: series.isSilent)
        var continuingMedian = host.medianMilliseconds
        var continuingLoss = host.lossPercent
        var hops: [Hop] = []
        for router in routers.reversed() {
            let isSilent = router.series.isSilent
            let statistics = PingStatistics(router.summary, isSilent: isSilent)
            continuingMedian = [statistics.medianMilliseconds, continuingMedian].compactMap(\.self).min()
            continuingLoss = [statistics.lossPercent, continuingLoss].compactMap(\.self).min()
            hops.append(Hop(
                hopNumber: router.id,
                addresses: isSilent ? [] : [router.address].compactMap(\.self),
                statistics: statistics,
                continuingMedianMilliseconds: continuingMedian,
                continuingLossPercent: continuingLoss
            ))
        }
        hops.reverse()
        let destinationHopNumber = series.isSilent ? nil : (routers.last?.id ?? 0) + 1
        return HopsDocument(
            destinationHopNumber: destinationHopNumber,
            hops: hops,
            lossStartsAtHopNumber: host.losesPings
                ? hops.first { hop in hop.hasLargePart(ofLossOf: host) }?.hopNumber ?? destinationHopNumber
                : nil,
            routeEntries: [],
            routeSince: nil,
            target: TargetSummary(targetIdentifier: id, host: address ?? id, measuredSince: nil, statistics: host, problem: "")
        )
    }
}

private extension Hop {
    /// True if at least half of the host's packet loss already occurs at this hop. Routers that do not
    /// respond although later hops do are excluded, because they do not show whether packets were lost there.
    func hasLargePart(ofLossOf host: PingStatistics) -> Bool {
        guard statistics.lossPercent != nil, let continuingLossPercent, let lossPercent = host.lossPercent else {
            return false
        }
        let isSilentAlone = statistics.medianMilliseconds == nil && continuingMedianMilliseconds != nil
        return !isSilentAlone && continuingLossPercent >= lossPercent / 2
    }
}

extension PingStatistics {
    /// The statistics of all pings since the start. The packet loss of a silent host or router is 100%.
    init(_ summary: LiveSummary?, isSilent: Bool) {
        self.init(
            sent: summary?.sent ?? 0,
            lost: summary?.lost ?? 0,
            notSent: summary?.notSent ?? 0,
            // `deriba live` does not report this time.
            measuredSeconds: 0,
            lossPercent: isSilent ? 100 : summary?.lossPercent,
            medianMilliseconds: isSilent ? nil : summary?.medianMilliseconds,
            jitterMilliseconds: isSilent ? nil : summary?.jitterMilliseconds,
            fastestMilliseconds: isSilent ? nil : summary?.fastestMilliseconds,
            slowestMilliseconds: isSilent ? nil : summary?.slowestMilliseconds
        )
    }
}
