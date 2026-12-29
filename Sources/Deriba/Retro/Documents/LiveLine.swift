import Foundation

/// A line of `deriba live --json`.
enum LiveLine: Decodable, Sendable {
    case start(LiveStart)
    case update(LiveUpdate)
    case event(LiveEvent)
    /// A line that the app does not use, such as the final line with the kind `end`.
    case other

    private enum CodingKeys: CodingKey {
        case kind
    }

    private enum Kind: String, RetroValue {
        case start, update, event, other

        static let unrecognized = Kind.other
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .kind) {
        case .start: self = .start(try LiveStart(from: decoder))
        case .update: self = .update(try LiveUpdate(from: decoder))
        case .event: self = .event(try LiveEvent(from: decoder))
        case .other: self = .other
        }
    }
}

/// The first line, which describes the measurement.
struct LiveStart: Decodable, Sendable {
    struct Target: Decodable, Sendable {
        let targetIdentifier: String
        let probeType: String
        let intervalSeconds: Double
        /// The time that each row of the host covers. It is a multiple of `intervalSeconds`.
        let resolutionSeconds: Double
        /// The time that each row of a router covers, or nil if the routers are not measured.
        let routeResolutionSeconds: Double?

        /// True if the probe loads a web page, opens a TCP connection or sends a DNS query. Deriba starts
        /// such a check only after the previous one has ended, so the time between two checks can exceed
        /// `intervalSeconds`.
        var isCheck: Bool {
            ["Curl", "TCPPing", "DNS"].contains(probeType)
        }
    }

    let started: Date
    let notes: [String]
    let targets: [Target]
}

/// The line that follows every second with the current results.
struct LiveUpdate: Decodable, Sendable {
    let moment: Date
    let targets: [LiveTarget]

    private enum CodingKeys: String, CodingKey {
        case moment = "unixSeconds"
        case targets
    }
}

struct LiveTarget: Decodable, Sendable {
    /// The host as in the command line, or the identifier of a target of the recorder.
    let targetIdentifier: String
    /// Nil while the address of the host is unknown.
    let address: String?
    /// The reason why the latest ping failed. Nil after a reply, and after a ping that was lost without an
    /// error.
    let message: String?
    /// The rows that were completed since the previous line.
    let rows: [SeriesRow]
    let summary: LiveSummary
    /// The routers on the route, or an empty list if the route is not measured. The number of routers changes
    /// with the route.
    let hops: [LiveHop]
}

struct LiveHop: Decodable, Sendable {
    let hopNumber: Int
    /// Nil if the router has not responded.
    let address: String?
    let rows: [SeriesRow]
    let summary: LiveSummary
}

/// The statistics of all pings to a host or a router since the start. The times are nil until the first
/// reply.
struct LiveSummary: Decodable, Sendable, Hashable {
    /// The pings that left the computer, including those in `waiting`.
    let sent: Int
    let lost: Int
    /// The pings that could not leave the computer.
    let notSent: Int
    /// The pings that can still receive a reply.
    let waiting: Int
    /// The percentage of lost and unsent pings among all pings except those in `waiting`.
    let lossPercent: Double?
    /// The round-trip time of the latest completed ping, or nil if this ping was lost.
    let lastMilliseconds: Double?
    let medianMilliseconds: Double?
    let fastestMilliseconds: Double?
    let slowestMilliseconds: Double?
    let jitterMilliseconds: Double?
}

/// An event that interrupted the pings.
struct LiveEvent: Decodable, Sendable {
    let moment: Date
    /// The start of a pause. Equal to `moment` for an event without a duration.
    let start: Date
    let eventKind: LiveEventKind
    /// One or more sentences for the user.
    let message: String

    private enum CodingKeys: String, CodingKey {
        case moment = "unixSeconds"
        case start, eventKind, message
    }
}

enum LiveEventKind: String, RetroValue {
    /// The computer was asleep from `start` to `moment`.
    case computerWoke = "computer_woke"
    /// Deriba was suspended from `start` to `moment` although the computer was awake.
    case retroContinued = "retro_continued"
    /// The clock was set back to `moment`.
    case clockSetBack = "clock_set_back"
    case networkChanged = "network_changed"
    case other

    static let unrecognized = LiveEventKind.other
}
