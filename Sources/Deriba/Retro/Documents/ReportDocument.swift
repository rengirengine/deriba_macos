import Foundation

/// The document of `deriba report --json`. The list of targets begins with the worst one.
struct ReportDocument: Decodable, Sendable {
    /// One element for each IP version that at least one target uses exclusively.
    let ipVersions: [IPVersionSummary]
    let targets: [TargetSummary]

    func summary(ofTarget targetIdentifier: String) -> TargetSummary? {
        targets.first { target in target.targetIdentifier == targetIdentifier }
    }
}

struct TargetSummary: Decodable, Sendable, Identifiable, Hashable {
    let targetIdentifier: String
    let host: String
    /// The start of the measurements if the target was added or changed within the window, otherwise nil.
    let measuredSince: Date?
    let statistics: PingStatistics
    let problem: String

    var id: String { targetIdentifier }
}

extension TargetSummary {
    private enum CodingKeys: CodingKey {
        case targetIdentifier, host, measuredSince, problem
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        targetIdentifier = try container.decode(String.self, forKey: .targetIdentifier)
        host = try container.decode(String.self, forKey: .host)
        measuredSince = try container.decodeIfPresent(Date.self, forKey: .measuredSince)
        problem = try container.decode(String.self, forKey: .problem)
        // The statistics are fields of the target, not a nested object.
        statistics = try PingStatistics(from: decoder)
    }
}

struct IPVersionSummary: Decodable, Sendable, Identifiable, Hashable {
    let ipVersion: Int
    let targetCount: Int
    let targetsWithData: Int
    /// Both averages include only targets with data.
    let medianMillisecondsAverage: Double?
    let lossPercentAverage: Double?

    var id: Int { ipVersion }
}
