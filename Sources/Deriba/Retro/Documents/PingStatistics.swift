import Foundation

/// The statistics of the pings in a period. DNS queries, TCP connections and requests to websites also count
/// as pings.
///
/// In the JSON documents, these fields belong directly to the element that they describe, such as a row, a
/// hop or a target. The types of these elements pass their own decoder to `PingStatistics`.
struct PingStatistics: Decodable, Sendable, Hashable {
    /// The pings that left the computer.
    let sent: Int
    /// The pings in `sent` without a reply.
    let lost: Int
    /// The pings that could not leave the computer. They are not part of `sent` and `lost`, but `lossPercent`
    /// counts them as lost.
    let notSent: Int
    /// The time that the pings cover.
    let measuredSeconds: Double
    /// The percentage of this time in which pings were lost, or nil without measurements.
    let lossPercent: Double?
    let medianMilliseconds: Double?
    /// The mean difference between two consecutive round-trip times.
    let jitterMilliseconds: Double?
    let fastestMilliseconds: Double?
    let slowestMilliseconds: Double?

    var pingCount: Int {
        sent + notSent
    }

    /// The app would show a lower loss as 0.0%. Deriba uses the same limit.
    static let smallestLossPercent = 0.05

    var losesPings: Bool {
        (lossPercent ?? 0) >= Self.smallestLossPercent
    }
}
