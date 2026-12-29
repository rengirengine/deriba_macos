import Foundation

/// The document of `deriba hops TARGET --json`: the statistics of each hop on the route to a target, and the
/// changes of the route.
struct HopsDocument: Decodable, Sendable, Equatable {
    /// Nil if the target has never responded. The route then ends at the last router that has responded.
    let destinationHopNumber: Int?
    let hops: [Hop]
    /// The first hop with at least half of the packet loss of the target, or the target itself if there is no
    /// such router. Nil if the target does not lose pings, if its hop number is unknown, or if
    /// `hasUnknownLossStart` is true.
    let lossStartsAtHopNumber: Int?
    /// The changes of the route in the window, oldest first.
    let routeEntries: [RouteEntry]
    /// The latest change of the route in the window, or nil without a change. The statistics begin at this
    /// time, because the previous route had other routers.
    let routeSince: Date?
    let target: TargetSummary

    /// The hop number of the target. If it is unknown, the target follows the last router.
    var targetPosition: Int { destinationHopNumber ?? (hops.last?.hopNumber ?? 0) + 1 }

    /// True if the target loses pings, but a router that has responded before does not have measurements in
    /// the window. The loss may begin at this router.
    var hasUnknownLossStart: Bool {
        target.statistics.losesPings && lossStartsAtHopNumber == nil
            && hops.contains { hop in hop.answered && hop.statistics.lossPercent == nil }
    }

    /// The hop number as `deriba hops` prints it, or "?" for a target whose hop number is unknown.
    func numberText(ofHop hopNumber: Int) -> String {
        destinationHopNumber == nil && hopNumber == targetPosition ? "?" : String(hopNumber)
    }
}

/// One position on the route to a target, with the routers that responded there.
struct Hop: Decodable, Sendable, Identifiable, Hashable {
    let hopNumber: Int
    /// Several addresses mean that several routers share the traffic. Empty if no router responded.
    let addresses: [String]
    /// The DNS names of the addresses. Many routers do not have one.
    var names: [String] = []
    /// The domain of the first name, which often identifies the provider of the router.
    var domain: String?
    let statistics: PingStatistics
    /// The lowest median of this hop, all later hops and the target. Routers can respond slowly to pings
    /// although they forward other packets quickly, so a high median matters only if it continues to the
    /// target. Nil if the hop does not have measurements.
    let continuingMedianMilliseconds: Double?
    /// The lowest packet loss of this hop, all later hops and the target.
    let continuingLossPercent: Double?

    var id: Int { hopNumber }
    var answered: Bool { !addresses.isEmpty }

    /// The addresses and the domain, which the graph of this hop shows with its title.
    var addressesAndDomain: String {
        (addresses + [domain].compactMap(\.self)).joined(separator: ", ")
    }
}

extension Hop {
    private enum CodingKeys: CodingKey {
        case hopNumber, addresses, names, domain, continuingMedianMilliseconds, continuingLossPercent
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        hopNumber = try container.decode(Int.self, forKey: .hopNumber)
        addresses = try container.decode([String].self, forKey: .addresses)
        names = try container.decodeIfPresent([String].self, forKey: .names) ?? []
        domain = try container.decodeIfPresent(String.self, forKey: .domain)
        continuingMedianMilliseconds = try container.decodeIfPresent(Double.self, forKey: .continuingMedianMilliseconds)
        continuingLossPercent = try container.decodeIfPresent(Double.self, forKey: .continuingLossPercent)
        // The statistics are fields of the hop, not a nested object.
        statistics = try PingStatistics(from: decoder)
    }
}

struct RouteEntry: Decodable, Sendable, Identifiable, Hashable {
    let observedAt: Date
    let kind: RouteEntryKind
    /// One sentence per difference, for example "the router at hop 2 changed from 198.51.100.7 to
    /// 198.51.100.1".
    let descriptions: [String]

    var id: Date { observedAt }
}

enum RouteEntryKind: String, RetroValue {
    /// The first known route.
    case firstRecord = "first_record"
    /// The route has other routers or another number of hops.
    case routeChanged = "route_changed"
    /// A hop responded for the first time or from an additional address.
    case addressesAdded = "addresses_added"
    /// The routers are the same, but the number of routers that do not respond has changed.
    case lengthChanged = "length_changed"
    case other

    static let unrecognized = RouteEntryKind.other
}
