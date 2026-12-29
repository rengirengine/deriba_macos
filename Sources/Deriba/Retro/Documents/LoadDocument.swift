import Foundation

/// The document of `deriba load --json`. It compares the measurements of each target during traffic with
/// those of an idle connection.
struct LoadDocument: Decodable, Sendable {
    /// A minute is busy if the connection transferred at least this rate in one direction.
    let busyAboveBitsPerSecond: Double
    let findings: [String]
    let targets: [LoadedTarget]
}

struct LoadedTarget: Decodable, Sendable, Identifiable, Hashable {
    let targetIdentifier: String
    let idle: LoadGroup
    let receiving: LoadGroup
    let sending: LoadGroup
    let receivingEffect: LoadEffect
    let sendingEffect: LoadEffect

    var id: String { targetIdentifier }
    var name: TargetName { TargetName(identifier: targetIdentifier) }
}

/// The measurements of a target during all minutes with the same kind of traffic.
struct LoadGroup: Decodable, Sendable, Hashable {
    let minutes: Int
    let medianMilliseconds: Double?
    let lossPercent: Double?
}

/// The difference between busy and idle minutes, or between the round-trip times during and before a load
/// test. It is unknown with fewer than three minutes in a group, or if a load test did not measure the times.
enum LoadEffect: String, RetroValue {
    case noEffect = "none"
    case slower
    case moreLoss = "more_loss"
    case slowerAndMoreLoss = "slower_and_more_loss"
    case unknown

    static let unrecognized = LoadEffect.unknown
}

/// The document of `deriba load --measure --json`.
struct LoadTestDocument: Decodable, Sendable {
    let baseRoundTripTimeMilliseconds: Double?
    let effect: LoadEffect
    let endedAt: Date
    let findings: [String]
    /// One minute divided by `responsivenessRoundTripsPerMinute`, which the macOS program networkQuality
    /// measures.
    let loadedRoundTripTimeMilliseconds: Double?
    let receivedBitsPerSecond: Double?
    let sentBitsPerSecond: Double?
    let responsivenessRoundTripsPerMinute: Double?
    /// False if the recorder did not store the test as an event. `recordProblem` contains the reason.
    let recorded: Bool
    let recordProblem: String
}
