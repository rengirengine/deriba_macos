import Foundation
import Testing
@testable import Deriba

/// Tests the times that the Smoke graph shows for each row: the median, the fastest and the slowest ping, and
/// the time within which nine of ten pings received a reply ("90% within"). The graph derives this last
/// time from the distribution of the row.
@Suite("The columns of the Smoke graph")
struct SmokeColumnTests {
    private func column(distribution: [Double], lossPercent: Double?) throws -> SmokeColumn {
        let row = SeriesRow(
            end: Date(timeIntervalSince1970: 1_797_780_000),
            statistics: PingStatistics(
                sent: 300, lost: 3, notSent: 0, measuredSeconds: 300, lossPercent: lossPercent,
                medianMilliseconds: distribution.isEmpty ? nil : distribution[distribution.count / 2],
                jitterMilliseconds: nil, fastestMilliseconds: distribution.first.map { fastest in fastest - 0.5 },
                slowestMilliseconds: distribution.last.map { slowest in slowest + 700 }
            ),
            distributionMilliseconds: distribution
        )
        let series = SeriesDocument(start: row.end, end: row.end, marks: [], resolutionSeconds: 300, rows: [row])
        return try #require(SmokeColumn.columns(of: series).first)
    }

    /// The time within which nine of ten pings received a reply. The round-trip times are 1, 2, 3 and more
    /// milliseconds, up to `answers`.
    private func nineOfTen(answers: Int, lossPercent: Double) throws -> Double? {
        try column(distribution: (1...answers).map(Double.init), lossPercent: lossPercent).nineOfTen
    }

    @Test("Without packet loss, nine tenths of the distribution came back within the time")
    func completeRow() throws {
        #expect(try nineOfTen(answers: 20, lossPercent: 0) == 18)
        let column = try column(distribution: (1...20).map(Double.init), lossPercent: 0)
        #expect(column.period.lowerBound == Date(timeIntervalSince1970: 1_797_779_700))
        #expect(column.period.upperBound == Date(timeIntervalSince1970: 1_797_780_000))
        #expect(column.median == 11)
        #expect(column.fastest == 0.5)
        #expect(column.slowest == 720)
    }

    @Test("The lost pings never came back, so the time moves to the slower pings and then disappears", arguments: [
        (0.3, 19.0), (1, 19), (5, 19), (9.9, 20), (10, 20), (10.1, nil), (40, nil),
    ] as [(Double, Double?)])
    func lostPings(lossPercent: Double, expected: Double?) throws {
        #expect(try nineOfTen(answers: 20, lossPercent: lossPercent) == expected)
    }

    @Test("A row of deriba live has fewer than 20 values, one for each answer")
    func fewValues() throws {
        #expect(try nineOfTen(answers: 10, lossPercent: 0) == 9)
        // Six of seven pings are less than 90 percent.
        #expect(try nineOfTen(answers: 7, lossPercent: 0) == 7)
        #expect(try nineOfTen(answers: 1, lossPercent: 0) == 1)
        // Nine of ten pings and 18 of 20 pings are exactly 90 percent.
        #expect(try nineOfTen(answers: 9, lossPercent: 10) == 9)
        #expect(try nineOfTen(answers: 19, lossPercent: 5) == 18)
        #expect(try nineOfTen(answers: 18, lossPercent: 10) == 18)
    }

    @Test("A tenth of the pings can be lost, whatever the number of the pings is")
    func largestLoss() throws {
        for tens in 1...6 {
            #expect(try nineOfTen(answers: 9 * tens, lossPercent: 10) == Double(9 * tens))
        }
    }

    @Test("A time without measurements is a gap, and a time without answers has its packet loss alone")
    func gap() throws {
        let gap = try column(distribution: [], lossPercent: nil)
        #expect(gap.lossPercent == nil)
        #expect([gap.median, gap.nineOfTen, gap.fastest, gap.slowest] == [nil, nil, nil, nil])
        let outage = try column(distribution: [], lossPercent: 100)
        #expect(outage.lossPercent == 100)
        #expect([outage.median, outage.nineOfTen, outage.fastest, outage.slowest] == [nil, nil, nil, nil])
    }
}
