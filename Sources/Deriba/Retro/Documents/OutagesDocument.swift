import Foundation

/// The document of `deriba outages --json`.
struct OutagesDocument: Decodable, Sendable {
    /// The time without a response from any target on the internet, although the computer was connected to a
    /// network.
    let downSeconds: Double
    let incidents: [Incident]
    /// The time during which the targets on the internet were measured.
    let measuredSeconds: Double
    /// Before this time, only hourly measurements are available, so periods of packet loss consist of whole
    /// hours. Nil if the window begins later.
    let onlyHoursUntil: Date?
    let windowStart: Date
    let windowEnd: Date

    var outageCount: Int {
        incidents.count { incident in incident.kind == .outage }
    }

    var packetLossCount: Int {
        incidents.count { incident in incident.kind == .packetLoss }
    }

    var notConnectedCount: Int {
        incidents.count { incident in incident.kind == .notConnected }
    }

    /// The incident that an earlier document described as `earlier`, or nil. The start of an incident, and so
    /// its identifier, can change: the window moves, and later measurements can extend an incident.
    func incident(matching earlier: Incident) -> Incident? {
        let sameStart = incidents.first { incident in incident.id == earlier.id }
        return sameStart ?? incidents.first { incident in
            incident.kind == earlier.kind && incident.start <= earlier.end && incident.end >= earlier.start
        }
    }
}

/// A period in which the internet connection was interrupted or lost packets, or in which the computer was
/// not connected to a network.
struct Incident: Decodable, Sendable, Identifiable, Hashable {
    let start: Date
    let end: Date
    let durationSeconds: Double
    let kind: IncidentKind
    /// The exact times at which none of the targets on the internet responded. Empty for the other kinds.
    let outages: [Outage]
    /// The total duration of `outages`.
    let downSeconds: Double
    /// The average packet loss of the targets on the internet.
    let lossPercent: Double?
    let isOngoing: Bool
    /// The location of the problem, which is never `ok` or `notMeasured`.
    let location: ProblemLocation
    let summary: String
    let explanation: [String]
    let marks: [Mark]
    let targets: [IncidentTarget]

    var id: Date { start }

    /// The time from the first lost ping to the first reply.
    struct Outage: Decodable, Sendable, Hashable {
        let start: Date
        let end: Date
    }
}

enum IncidentKind: String, RetroValue {
    case outage
    case packetLoss = "packet_loss"
    case notConnected = "not_connected"
    case other

    static let unrecognized = IncidentKind.other
}

struct IncidentTarget: Decodable, Sendable, Identifiable, Hashable {
    let targetIdentifier: String
    let state: TargetState

    var id: String { targetIdentifier }
}
