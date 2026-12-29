import Foundation

/// The document of `deriba status --json`, which the recorder returns for GET /v1/status (wiki/api.md).
struct StatusDocument: Decodable, Sendable {
    let daemonVersion: String
    let startedAt: Date
    let configurationPath: String
    /// The address at which the recorder provides metrics for Prometheus, or nil if it does not provide them.
    let metricsAddress: String?
    /// The end of the latest minute with stored measurements. Nil during the first minute after the recorder
    /// starts.
    let measuredUntil: Date?
    let targets: [TargetStatus]
    /// The reason why the recorder is not measuring, or nil while it is measuring.
    let workerProblem: String?
}

struct TargetStatus: Decodable, Sendable, Identifiable {
    let targetIdentifier: String
    /// For example ICMP or Traceroute.
    let probeType: String
    /// The time between two pings to the target. It can be longer while a laptop runs on battery power.
    let intervalSeconds: Double
    /// The time between two pings to the same router, or nil if the route is not measured.
    let routeIntervalSeconds: Double?
    /// Nil until the recorder has measured the target for a minute.
    let lastMinute: LastMinute?
    let activeAlerts: [ActiveAlert]

    var id: String { targetIdentifier }
}

struct LastMinute: Decodable, Sendable {
    let medianMilliseconds: Double?
    let lossPercent: Double?
    /// The latest error message of the pings.
    let message: String?
}

struct ActiveAlert: Decodable, Sendable, Hashable {
    let alertName: String
    let raisedAt: Date?
}
