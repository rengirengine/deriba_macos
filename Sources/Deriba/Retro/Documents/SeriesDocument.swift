import Foundation

/// The document of `deriba export TARGET --format json`: the rows of a target, or of one hop with `--hop`.
struct SeriesDocument: Decodable, Sendable, Equatable {
    let start: Date
    let end: Date
    let marks: [Mark]
    /// The time that each row covers. It increases with the length of the window.
    let resolutionSeconds: Double
    /// Oldest first.
    let rows: [SeriesRow]

    var measuredRows: [SeriesRow] {
        rows.filter { row in row.statistics.lossPercent != nil }
    }

    func period(of row: SeriesRow) -> ClosedRange<Date> {
        (row.start ?? row.end.addingTimeInterval(-resolutionSeconds))...row.end
    }
}

/// The pings of the period that ends at `end`.
struct SeriesRow: Decodable, Sendable, Hashable {
    /// Set only for the columns of a live graph (`LiveSeries.columns`), which can be longer than
    /// `resolutionSeconds`. Nil for a row from deriba.
    var start: Date?
    let end: Date
    let statistics: PingStatistics
    /// 20 values that divide the sorted round-trip times into equal parts. A row of `deriba live` with fewer
    /// than 20 replies contains the round-trip times themselves. Empty without a reply.
    let distributionMilliseconds: [Double]
}

extension SeriesRow {
    private enum CodingKeys: CodingKey {
        case end, distributionMilliseconds
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        end = try container.decode(Date.self, forKey: .end)
        distributionMilliseconds = try container.decode([Double].self, forKey: .distributionMilliseconds)
        // The statistics are fields of the row, not a nested object.
        statistics = try PingStatistics(from: decoder)
    }
}
