import Foundation
import Testing
@testable import Deriba

@Suite("The rows of deriba live")
struct LiveRowsTests {
    private let started = Date(timeIntervalSince1970: 1_797_780_060.204)

    private func start(
        intervalSeconds: Double = 1, routeSeconds: Double? = nil, hosts: [String] = ["host"], probeType: String = "ICMP", notes: [String] = []
    ) -> LiveStart {
        LiveStart(started: started, notes: notes, targets: hosts.map { host in
            LiveStart.Target(
                targetIdentifier: host, probeType: probeType, intervalSeconds: intervalSeconds,
                resolutionSeconds: (1 / intervalSeconds).rounded(.up) * intervalSeconds, routeResolutionSeconds: routeSeconds
            )
        })
    }

    /// A row whose last ping was due `seconds` seconds after the start. A ping without a reply is nil.
    /// `measured` is the number of seconds that the pings represent.
    private func row(_ seconds: Double, _ pings: [Double?] = [12], notSent: Int = 0, measured: Double = 1) -> SeriesRow {
        let replies = pings.compactMap(\.self).sorted()
        let lost = pings.count - replies.count
        let count = pings.count + notSent
        return SeriesRow(
            end: started.addingTimeInterval(seconds),
            statistics: PingStatistics(
                sent: pings.count, lost: lost, notSent: notSent, measuredSeconds: count == 0 ? 0 : measured,
                lossPercent: count == 0 ? nil : Double(lost + notSent) / Double(count) * 100,
                medianMilliseconds: replies.isEmpty ? nil : replies[replies.count / 2], jitterMilliseconds: nil,
                fastestMilliseconds: replies.first, slowestMilliseconds: replies.last
            ),
            distributionMilliseconds: replies
        )
    }

    private let summary = LiveSummary(
        sent: 1, lost: 0, notSent: 0, waiting: 0, lossPercent: 0, lastMilliseconds: 12, medianMilliseconds: 12,
        fastestMilliseconds: 12, slowestMilliseconds: 12, jitterMilliseconds: nil
    )

    private func update(
        _ seconds: Double, _ rows: [SeriesRow], host: String = "host", address: String? = "192.0.2.1", message: String? = nil, hops: [LiveHop] = []
    ) -> LiveUpdate {
        LiveUpdate(moment: started.addingTimeInterval(seconds), targets: [
            LiveTarget(targetIdentifier: host, address: address, message: message, rows: rows, summary: summary, hops: hops),
        ])
    }

    private func event(_ seconds: Double, _ kind: LiveEventKind, start: Double? = nil) -> LiveEvent {
        LiveEvent(
            moment: started.addingTimeInterval(seconds),
            start: started.addingTimeInterval(start ?? seconds),
            eventKind: kind,
            message: "Something happened."
        )
    }

    /// The end of each column in seconds after the start.
    private func ends(of document: SeriesDocument) -> [Double] {
        document.rows.map { row in (row.end.timeIntervalSince(started) * 1_000).rounded() / 1_000 }
    }

    /// The start and the end of each column in seconds after the start.
    private func periods(of document: SeriesDocument) -> [[Double]] {
        document.rows.map { row in
            let period = document.period(of: row)
            return [period.lowerBound, period.upperBound].map { moment in (moment.timeIntervalSince(started) * 1_000).rounded() / 1_000 }
        }
    }

    /// The document of the first host after a measurement with these rows. Each row arrives half a second
    /// after its last ping was due.
    private func document(
        of rows: [SeriesRow], events: [LiveEvent] = [], start: LiveStart, lasting length: LiveRows.AxisLength = .oneMinute
    ) -> SeriesDocument {
        var live = LiveRows(start)
        for row in rows {
            let seconds = row.end.timeIntervalSince(started)
            for event in events where event.moment <= row.end && event.moment > live.updated {
                live.add(event)
            }
            live.add(update(seconds + 0.5, [row]))
        }
        return live.document(of: live.hosts[0].series, lasting: length)
    }

    @Test("A check that takes longer than the pause lasts until the next one begins", arguments: ["Curl", "TCPPing", "DNS"])
    func slowChecks(probeType: String) {
        let start = start(probeType: probeType)
        // Each page takes 1.2 seconds, which is longer than the interval of one second.
        let pages = document(of: (0..<40).map { index in row(Double(index) * 1.2) }, start: start)
        #expect(pages.rows.count == 40)
        #expect(zip(periods(of: pages), periods(of: pages).dropFirst()).allSatisfy { first, second in first[1] == second[0] })
        // Each column begins at most one second before or after its check.
        #expect(periods(of: pages).enumerated().allSatisfy { index, period in abs(period[0] + 1 - Double(index) * 1.2) < 1 })
        // The server does not respond, so each check ends after five seconds.
        let silence = document(of: [0, 5, 10, 15].map { seconds in row(seconds, [nil]) }, start: start)
        #expect(periods(of: silence) == [[-1, 4], [4, 9], [9, 14], [14, 15]])
        // The same rows in columns of two seconds.
        let longAxis = document(of: [0, 5, 10, 15].map { seconds in row(seconds, [nil]) }, start: start, lasting: .tenMinutes)
        #expect(zip(periods(of: longAxis), periods(of: longAxis).dropFirst()).allSatisfy { first, second in first[1] == second[0] })
    }

    @Test("A missing ping leaves its place empty, and so does an event between two checks")
    func missingPing() {
        let rows = [0, 1, 3, 4].map { seconds in row(seconds) }
        #expect(periods(of: document(of: rows, start: start())) == [[-1, 0], [0, 1], [2, 3], [3, 4]])
        let checks = document(of: rows, events: [event(2.5, .networkChanged)], start: start(probeType: "Curl"))
        #expect(periods(of: checks) == [[-1, 0], [0, 1], [2, 3], [3, 4]])
    }

    @Test("A row covers the time for which its pings stand")
    func longRows() {
        // On battery, the recorder sends a ping every five seconds. The ping of second 22 is missing.
        let rows = [row(0), row(1), row(2)] + [7, 12, 17, 27].map { seconds in row(seconds, measured: 5) } + [row(28)]
        #expect(periods(of: document(of: rows, start: start()))
            == [[-1, 0], [0, 1], [1, 2], [2, 7], [7, 12], [12, 17], [22, 27], [27, 28]])
        // A column of six seconds contains the pings that end in it.
        let long = document(of: rows, start: start(), lasting: .thirtyMinutes)
        #expect(periods(of: long) == [[-1, 5], [5, 11], [11, 17], [22, 29]])
        #expect(long.rows.map(\.statistics.sent) == [3, 1, 2, 2])
        // On battery, a lost ping represents five of the six seconds.
        let lost = document(of: [row(6), row(11, [nil], measured: 5)], start: start(), lasting: .thirtyMinutes)
        #expect(lost.rows.map { row in row.statistics.lossPercent?.rounded() } == [83])
        // The interval on battery is not always a multiple of the usual interval.
        let uneven = document(of: (0..<30).map { index in row(Double(index) * 4, measured: 4) }, start: start(intervalSeconds: 3), lasting: .fiveMinutes)
        #expect(uneven.rows.count == 30)
        #expect(zip(periods(of: uneven), periods(of: uneven).dropFirst()).allSatisfy { first, second in first[1] == second[0] })
    }

    @Test("A row that comes late stands before the rows that follow it in time")
    func lateRow() {
        var rows = LiveRows(start())
        rows.add(update(0.5, []))
        rows.add(update(1.5, [row(0.001), row(1.002)]))
        rows.add(update(3.5, [row(3.001)]))
        rows.add(update(4.5, [row(2.003, [nil]), row(4.002)]))
        let document = rows.document(of: rows.hosts[0].series, lasting: .oneMinute)
        #expect(ends(of: document) == [0, 1, 2, 3, 4])
        #expect(document.rows.map(\.statistics.lossPercent) == [0, 0, 100, 0, 0])
        // Three lost pings that arrive after a reply do not make the host silent, because the reply belongs
        // to the newest ping.
        rows.add(update(8.5, [row(8)]))
        rows.add(update(9.5, [row(5, [nil]), row(6, [nil]), row(7, [nil])]))
        #expect(rows.hosts[0].problem == nil)
    }

    @Test("The time axis moves by whole columns at the pace of the pings, and never waits for a late row", arguments: LiveRows.AxisLength.allCases)
    func axis(length: LiveRows.AxisLength) {
        var rows = LiveRows(start())
        let columnSeconds = length == .thirtyMinutes ? 6.0 : length == .tenMinutes ? 2 : 1
        #expect(rows.document(of: rows.hosts[0].series, lasting: length).resolutionSeconds == columnSeconds)
        for second in 0..<40 {
            // The last ten rows are late.
            rows.add(update(Double(second) + 0.5, second < 30 ? [row(Double(second) + 0.001 * Double(second % 7))] : []))
            let axis = rows.axis(lasting: length)
            #expect(axis.upperBound.timeIntervalSince(axis.lowerBound) == length.seconds)
            // The axis ends at the end of the column that contains this second.
            let end = ((Double(second) + 1) / columnSeconds).rounded(.up) * columnSeconds - 1
            #expect(abs(axis.upperBound.timeIntervalSince(started) - end) < 0.001)
        }
    }

    @Test("Each update moves the time axis by the time that has passed, also while pings are slow or lost", arguments: Pinger.Interval.allCases)
    func pace(interval: Pinger.Interval) throws {
        let live = DemoLive(started: started, hosts: ["1.1.1.1"], probeType: "ICMP", intervalSeconds: interval.rawValue)
        // In the demonstration, the ping of second 20 is slow, and an outage lasts from second 40 to second
        // 52.
        var rows = try LiveRows(of: live, updates: 0)
        let step = max(Int(interval.rawValue), 1)
        var ends: [Date] = []
        for second in 0..<60 {
            try rows.add(second..<second + 1, of: live)
            ends.append(rows.axis(lasting: .oneMinute).upperBound)
            if (10..<20).contains(second) {
                // The newest ping is at the end of the axis.
                let newest = try #require(rows.document(of: rows.hosts[0].series, lasting: .oneMinute).rows.last)
                #expect(newest.end == ends[second])
            }
        }
        let paces = zip(ends, ends.dropFirst(step)).map { first, second in second.timeIntervalSince(first) }
        #expect(paces.allSatisfy { pace in abs(pace - Double(step)) < 0.001 })
    }

    @Test(
        "With Reduce Motion, the time axis stands still for about ten seconds, and its columns are the same",
        arguments: Pinger.Interval.allCases, LiveRows.AxisLength.allCases
    )
    func axisWithReducedMotion(interval: Pinger.Interval, length: LiveRows.AxisLength) throws {
        let live = DemoLive(started: started, hosts: ["1.1.1.1"], probeType: "ICMP", intervalSeconds: interval.rawValue)
        var rows = try LiveRows(of: live, updates: 0)
        var ends: [Date] = []
        for second in 0..<90 {
            try rows.add(second..<second + 1, of: live)
            let series = rows.hosts[0].series
            let document = rows.document(of: series, lasting: length, reducesMotion: true)
            #expect(document.end.timeIntervalSince(document.start) == length.seconds)
            #expect(document.end >= rows.axis(lasting: length).upperBound)
            // The oldest columns disappear earlier. All other columns are the same.
            let usual = rows.document(of: series, lasting: length)
            #expect(document.rows == usual.rows.filter { row in row.end.timeIntervalSince(document.start) > 0.001 })
            if ends.last != document.end {
                ends.append(document.end)
            }
        }
        let pauses = zip(ends, ends.dropFirst()).map { first, second in second.timeIntervalSince(first) }
        #expect(pauses.count > 5)
        #expect(pauses.allSatisfy { pause in pause > 9.99 && pause < 12.01 })
    }

    @Test("The time axis does not depend on the moment at which a row comes")
    func steadyAxis() {
        var late = LiveRows(start())
        late.add(update(8.5, [row(7), row(8)]))
        let axis = late.axis(lasting: .oneMinute)
        late.add(update(8.6, [row(3, [nil])]))
        #expect(late.axis(lasting: .oneMinute) == axis)
        #expect(ends(of: late.document(of: late.hosts[0].series, lasting: .oneMinute)) == [3, 7, 8])
        // With an interval of half a second, a ping is due at each update. A fast host responds shortly
        // before or after the update.
        var fast = LiveRows(start(intervalSeconds: 0.5))
        var ends: [Date] = []
        for second in 0..<20 {
            let rows = second.isMultiple(of: 2) ? [row(Double(second) + 0.5)] : [row(Double(second) - 0.5), row(Double(second) + 0.5)]
            fast.add(update(Double(second) + 0.51, second % 4 < 2 ? rows : []))
            ends.append(fast.axis(lasting: .oneMinute).upperBound)
        }
        #expect(zip(ends, ends.dropFirst()).allSatisfy { first, second in abs(second.timeIntervalSince(first) - 1) < 0.001 })
    }

    @Test("The oldest column stays until its end leaves the time axis")
    func oldestColumn() {
        var rows = LiveRows(start(routeSeconds: 5))
        for second in 0..<90 {
            let pings = second.isMultiple(of: 5) ? [row(Double(second), measured: 5)] : []
            let hop = LiveHop(hopNumber: 1, address: "192.0.2.1", rows: pings, summary: summary)
            rows.add(update(Double(second) + 0.5, [row(Double(second))], hops: [hop]))
            let document = rows.document(of: rows.hosts[0].routers[0].series, lasting: .oneMinute)
            let axisStart = (document.start.timeIntervalSince(started) * 1_000).rounded() / 1_000
            let oldest = periods(of: document)[0]
            #expect(oldest[1] > axisStart)
            // There is no row before the start of the measurement.
            #expect(oldest[0] <= max(axisStart, -5))
        }
    }

    @Test("The pings from before the time axis do not change its columns", arguments: LiveRows.AxisLength.allCases, ["ICMP", "Curl"])
    func rowsBeforeAxis(length: LiveRows.AxisLength, probeType: String) {
        let seconds = Array(stride(from: 0.0, to: 2_000, by: 1)).filter { second in !(1_200..<1_960).contains(second) }
        var rows = LiveRows(start(probeType: probeType))
        rows.add(update(2_000, seconds.map { second in row(second) }))
        let document = rows.document(of: rows.hosts[0].series, lasting: length)
        let all = rows.hosts[0].series.columns(axis: length, from: .distantPast, events: [], until: document.end)
        #expect(document.rows == all.filter { column in column.end.timeIntervalSince(document.start) > 0.001 })
        #expect(!document.rows.isEmpty)
    }

    @Test("A column of a long axis has the pings of all its rows")
    func columns() throws {
        var rows = LiveRows(start())
        for second in 0..<12 {
            let row = second == 8 ? row(8, [], notSent: 1) : row(Double(second), [second == 7 ? nil : Double(second)])
            rows.add(update(Double(second) + 0.5, [row]))
        }
        let document = rows.document(of: rows.hosts[0].series, lasting: .thirtyMinutes)
        #expect(ends(of: document) == [5, 11])
        let last = try #require(document.rows.last)
        #expect(last.distributionMilliseconds == [6, 9, 10, 11])
        #expect(last.statistics.sent == 5)
        #expect(last.statistics.lost == 1)
        #expect(last.statistics.notSent == 1)
        // Like Deriba, the app uses the higher of the two middle values.
        #expect(last.statistics.medianMilliseconds == 10)
        #expect(last.statistics.fastestMilliseconds == 6)
        #expect(last.statistics.slowestMilliseconds == 11)
        // A ping that could not leave the computer also counts as lost.
        #expect(last.statistics.lossPercent.map { loss in abs(loss - 200 / 6) < 0.001 } == true)
    }

    @Test("A column with several pings comes with the second one, but the beginning and the end of an outage show at once")
    func newestColumn() {
        var rows = LiveRows(start())
        let counts = (0..<13).map { second in
            let isLost = (6..<10).contains(second)
            rows.add(update(Double(second) + 0.5, [row(Double(second), [isLost ? nil : 12])]))
            return rows.document(of: rows.hosts[0].series, lasting: .tenMinutes).rows.count
        }
        #expect(counts == [1, 1, 1, 2, 2, 3, 4, 4, 4, 5, 6, 6, 6])
    }

    @Test("A row without pings leaves a gap")
    func discardedPings() {
        var rows = LiveRows(start())
        rows.add(update(0.5, [row(0)]))
        rows.add(update(1.5, [row(1, [])]))
        rows.add(update(2.5, [row(2)]))
        #expect(ends(of: rows.document(of: rows.hosts[0].series, lasting: .oneMinute)) == [0, 2])
    }

    @Test("Each interval has columns that touch each other", arguments: [0.1, 0.5, 1, 2, 5], LiveRows.AxisLength.allCases)
    func intervals(interval: Double, length: LiveRows.AxisLength) {
        let start = start(intervalSeconds: interval), resolutionSeconds = start.targets[0].resolutionSeconds
        var rows = LiveRows(start)
        for index in 0..<400 {
            let end = Double(index + 1) * resolutionSeconds - interval
            rows.add(update(end + 0.5, [row(end + 0.001 * Double(index % 9))]))
        }
        let document = rows.document(of: rows.hosts[0].series, lasting: length)
        let steps = zip(document.rows, document.rows.dropFirst()).map { first, second in second.end.timeIntervalSince(first.end) }
        #expect(steps.allSatisfy { step in abs(step - document.resolutionSeconds) < 0.001 })
        let expected = min(length.seconds, 400 * resolutionSeconds) / document.resolutionSeconds
        #expect(abs(Double(document.rows.count) - expected) <= 1)
    }

    /// With `isBeforeStart`, the event arrives before all rows, as for events before the start of the
    /// command.
    @Test("A pause is an event over an empty stretch, and the rows after it keep one column each", arguments: [
        (LiveEventKind.computerWoke, MarkKind.asleep), (.retroContinued, .daemonNotRunning),
    ], [false, true])
    func pause(kinds: (event: LiveEventKind, mark: MarkKind), isBeforeStart: Bool) throws {
        let before = (0..<10).map { second in row(Double(second)) }
        // After the pause, the pings are due in the middle between two steps of the columns.
        let after = (30..<36).map { second in row(Double(second) + (second.isMultiple(of: 2) ? 0.499 : 0.501)) }
        var rows = LiveRows(start())
        if isBeforeStart {
            rows.add(event(29.6, kinds.event, start: 9.3))
            rows.add(update(35.9, before + after))
        } else {
            for (second, row) in before.enumerated() {
                rows.add(update(Double(second) + 0.5, [row]))
            }
            rows.add(event(29.6, kinds.event, start: 9.3))
            for (index, row) in after.enumerated() {
                rows.add(update(Double(30 + index) + 0.9, [row]))
            }
        }
        let document = rows.document(of: rows.hosts[0].series, lasting: .oneMinute)
        #expect(ends(of: document).prefix(10) == [0, 1, 2, 3, 4, 5, 6, 7, 8, 9])
        let endsAfterPause = ends(of: document).dropFirst(10)
        #expect(endsAfterPause.count == 6)
        #expect(zip(endsAfterPause, endsAfterPause.dropFirst()).allSatisfy { first, second in second - first == 1 })
        let mark = try #require(document.marks.first)
        #expect(mark.kind == kinds.mark)
        #expect(mark.start == started.addingTimeInterval(9.3))
        #expect(mark.end == started.addingTimeInterval(29.6))
    }

    @Test("A changed network is an event, and an event of an unknown kind is one too")
    func events() {
        var rows = LiveRows(start())
        rows.add(update(0.5, [row(0)]))
        rows.add(event(1, .networkChanged))
        rows.add(event(2, .other))
        rows.add(update(3.5, [row(3)]))
        let marks = rows.document(of: rows.hosts[0].series, lasting: .oneMinute).marks
        #expect(marks.map(\.kind) == [.networkChanged, .other])
        #expect(marks.map(\.description) == ["Something happened.", "Something happened."])
        #expect(marks.allSatisfy { mark in mark.start == mark.end })
    }

    @Test("A clock that was set back removes the rows of the times that it shows again")
    func clockSetBack() {
        var rows = LiveRows(start())
        for second in 0..<20 {
            rows.add(update(Double(second) + 0.5, [row(Double(second))]))
        }
        rows.add(event(10.2, .clockSetBack))
        // The last row from before the change arrives with the next update.
        rows.add(update(10.5, [row(20)]))
        for second in 11..<15 {
            rows.add(update(Double(second) + 0.5, [row(Double(second))]))
        }
        let document = rows.document(of: rows.hosts[0].series, lasting: .oneMinute)
        #expect(ends(of: document) == [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14])
        #expect(document.end == started.addingTimeInterval(14))
        #expect(document.marks.map(\.kind) == [.other])
    }

    @Test("The pings after the clock was set back by an hour are new ones")
    func clockSetBackByAnHour() {
        var rows = LiveRows(start(), followsRecorder: true)
        #expect(!rows.hasUpdate)
        rows.add(update(1_860, (1_800..<1_860).map { second in row(Double(second)) }))
        #expect(rows.hasUpdate)
        #expect(!rows.hasNewPings(rows.hosts[0]))
        rows.add(event(-1_740, .clockSetBack))
        rows.add(update(-1_730, (-1_740..<(-1_730)).map { second in row(Double(second)) }))
        #expect(rows.hasNewPings(rows.hosts[0]))
        #expect(ends(of: rows.document(of: rows.hosts[0].series, lasting: .oneMinute)) == (-1_740...(-1_731)).map(Double.init))
    }

    @Test("A host says why it does not answer, and only for as long as it does not")
    func problem() {
        var rows = LiveRows(start(hosts: ["host", "name.invalid"]))
        #expect(rows.hosts.map(\.problem) == [nil, nil])
        rows.add(update(0.5, [row(0, [nil])], host: "name.invalid", address: nil, message: "cannot resolve host"))
        #expect(rows.hosts.map(\.problem) == [nil, "cannot resolve host"])
        #expect(rows.hosts[1].address == nil)
        rows.add(update(3.5, [row(0), row(1), row(2, [nil]), row(3, [nil])]))
        #expect(rows.hosts[0].problem == nil)
        // The third row without a reply.
        rows.add(update(5.5, [row(4, [nil])]))
        #expect(rows.hosts[0].problem == "The host is not responding.")
        rows.add(update(6.5, [row(5)]))
        #expect(rows.hosts[0].problem == nil)
        // Deriba discards the pings that were sent during a change of the network. They do not show whether
        // the host responds.
        rows.add(update(9.5, [row(6, []), row(7, []), row(8, [])]))
        #expect(rows.hosts[0].problem == nil)
    }

    @Test("The first check that fails has a reason, and the reason stays until a check succeeds")
    func problemOfCheck() {
        var rows = LiveRows(start(probeType: "Curl"))
        rows.add(update(0.5, [row(0)]))
        rows.add(update(10.5, [row(1, [nil])], message: "context deadline exceeded"))
        #expect(rows.hosts[0].problem == "context deadline exceeded")
        rows.add(update(11.5, [row(11, [])], message: "context deadline exceeded"))
        #expect(rows.hosts[0].problem == "context deadline exceeded")
        rows.add(update(12.5, [row(12)]))
        #expect(rows.hosts[0].problem == nil)
        rows.add(update(13.5, [row(13, [])]))
        #expect(rows.hosts[0].problem == nil)
    }

    @Test("The routers follow the route, and a router that stays keeps its rows")
    func routers() {
        func hop(_ number: Int, _ address: String?, _ rows: [SeriesRow]) -> LiveHop {
            LiveHop(hopNumber: number, address: address, rows: rows, summary: summary)
        }
        var rows = LiveRows(start(routeSeconds: 5))
        rows.add(update(0.5, [row(0)], hops: [hop(1, "192.0.2.1", [row(0)]), hop(2, nil, [row(0.4, [nil])])]))
        rows.add(update(5.5, [row(5)], hops: [hop(1, "192.0.2.1", [row(5)]), hop(2, nil, []), hop(3, "192.0.2.3", [])]))
        #expect(rows.hosts[0].routers.map(\.id) == [1, 2, 3])
        #expect(rows.hosts[0].routers.map(\.series.rows.count) == [2, 1, 0])
        rows.add(update(6.5, [row(6)], hops: [hop(1, "192.0.2.9", [])]))
        #expect(rows.hosts[0].routers.map(\.address) == ["192.0.2.9"])
        // The rows of a router cover five seconds.
        let document = rows.document(of: rows.hosts[0].routers[0].series, lasting: .oneMinute)
        #expect(document.resolutionSeconds == 5)
        #expect(ends(of: document) == [0, 5])
    }

    @Test("The route has numbers from the routers that answer, and never an old one from a router or a host that is silent")
    func route() {
        func update(_ second: Double, isSilent: Bool) -> LiveUpdate {
            let ping = isSilent ? nil : 12.0
            return self.update(second + 0.5, [row(second, [ping])], hops: [
                LiveHop(hopNumber: 1, address: "192.0.2.1", rows: [row(second)], summary: summary),
                LiveHop(hopNumber: 2, address: "192.0.2.2", rows: [row(second, [ping])], summary: summary),
                LiveHop(hopNumber: 3, address: nil, rows: [row(second, [nil])], summary: summary),
            ])
        }
        var rows = LiveRows(start())
        for second in 0..<3 {
            rows.add(update(Double(second), isSilent: false))
        }
        #expect(rows.hosts[0].route.destinationHopNumber == 4)
        #expect(rows.hosts[0].route.hops.map(\.answered) == [true, true, false])
        #expect(rows.hosts[0].route.target.statistics.medianMilliseconds == 12)
        for second in 3..<6 {
            rows.add(update(Double(second), isSilent: true))
        }
        let route = rows.hosts[0].route
        #expect(route.destinationHopNumber == nil)
        #expect(route.hops.map(\.answered) == [true, false, false])
        #expect(route.hops.map(\.statistics.medianMilliseconds) == [12, nil, nil])
        #expect(route.hops.map(\.statistics.lossPercent) == [0, 100, 100])
        #expect(route.target.statistics.medianMilliseconds == nil)
    }

    @Test("The latency and the loss of a router continue only as far as the later routers and the host have them")
    func continuingValues() {
        func summary(_ median: Double, loss: Double) -> LiveSummary {
            LiveSummary(
                sent: 100, lost: 0, notSent: 0, waiting: 0, lossPercent: loss, lastMilliseconds: median, medianMilliseconds: median,
                fastestMilliseconds: median, slowestMilliseconds: median, jitterMilliseconds: nil
            )
        }
        let hops = [(3.0, 0.0), (80, 30), (9, 4), (11, 6)].enumerated().map { index, values in
            LiveHop(hopNumber: index + 1, address: "192.0.2.\(index + 1)", rows: [row(0)], summary: summary(values.0, loss: values.1))
        }
        var rows = LiveRows(start())
        rows.add(LiveUpdate(moment: started.addingTimeInterval(0.5), targets: [LiveTarget(
            targetIdentifier: "host", address: "192.0.2.9", message: nil, rows: [row(0)], summary: summary(10, loss: 5), hops: hops
        )]))
        let route = rows.hosts[0].route
        #expect(route.hops.map(\.hopNumber) == [1, 2, 3, 4])
        #expect(route.hops.map(\.continuingMedianMilliseconds) == [3, 9, 9, 10])
        #expect(route.hops.map(\.continuingLossPercent) == [0, 4, 4, 5])
        #expect(route.lossStartsAtHopNumber == 2)
    }

    @Test("A measurement of three hours keeps the rows and the events of 30 minutes")
    func length() {
        var rows = LiveRows(start(routeSeconds: 5))
        var counts: [[Int]] = []
        for second in 0..<3 * 3_600 {
            let hop = LiveHop(hopNumber: 1, address: "192.0.2.1", rows: second.isMultiple(of: 5) ? [row(Double(second))] : [], summary: summary)
            if second.isMultiple(of: 60) {
                rows.add(event(Double(second), .networkChanged))
            }
            rows.add(update(Double(second) + 0.5, [row(Double(second))], hops: [hop]))
            if second.isMultiple(of: 1_800) && second > 1_800 {
                let host = rows.hosts[0]
                counts.append([host.series.rows.count, host.routers[0].series.rows.count, rows.marks.count])
            }
        }
        // The time axis ends with a column of six rows, of which one has arrived. The app also keeps the
        // minute before the time axis.
        #expect(counts == Array(repeating: [1_855, 371, 31], count: 4))
    }

    // MARK: The pings of the recorder

    @Test(
        "The pings of the recorder and the command begin anywhere in a second, and the time axis still moves every second and ends with a ping",
        arguments: [0, 0.2, 0.4, 0.6, 0.8], [0, 0.3, 0.6]
    )
    func phaseOfRecorder(phase: Double, phaseOfCommand: Double) {
        /// The pings that the command reads in this period. It reads each ping 0.3 seconds after the recorder
        /// has sent it.
        func pings(after previous: Double, until now: Double) -> [SeriesRow] {
            (0..<200).map { second in Double(second) + phase }.filter { sent in sent + 0.3 > previous && sent + 0.3 <= now }.map { sent in row(sent) }
        }
        var rows = LiveRows(start(), followsRecorder: true)
        rows.add(update(100 + phaseOfCommand, pings(after: -1, until: 100 + phaseOfCommand)))
        var ends: [Double] = []
        for second in stride(from: 101 + phaseOfCommand, to: 130, by: 1) {
            rows.add(update(second, pings(after: second - 1, until: second)))
            let document = rows.document(of: rows.hosts[0].series, lasting: .oneMinute)
            #expect(document.rows.count == 60)
            #expect(document.rows.last?.end == document.end)
            #expect(zip(periods(of: document), periods(of: document).dropFirst()).allSatisfy { first, second in first[1] == second[0] })
            ends.append(document.end.timeIntervalSince(started))
        }
        #expect(zip(ends, ends.dropFirst()).allSatisfy { first, second in second - first == 1 })
    }

    @Test("A check of the recorder lasts until the present, and the time axis moves every five seconds between two checks")
    func checksOfRecorder() {
        var rows = LiveRows(start(intervalSeconds: 15, probeType: "Curl"), followsRecorder: true)
        rows.add(update(61, [0, 15, 30, 45, 60].map { seconds in row(seconds, measured: 15) }))
        func periodsAfterUpdate(at seconds: Double, _ newRows: [SeriesRow] = []) -> [[Double]] {
            rows.add(update(seconds, newRows))
            return periods(of: rows.document(of: rows.hosts[0].series, lasting: .oneMinute))
        }
        // Each column begins with the five-second step in which its check began.
        #expect(periodsAfterUpdate(at: 64) == [[-5, 10], [10, 25], [25, 40], [40, 55], [55, 60]])
        #expect(periodsAfterUpdate(at: 69) == [[-5, 10], [10, 25], [25, 40], [40, 55], [55, 65]])
        #expect(periodsAfterUpdate(at: 79, [row(75, measured: 15)]) == [[10, 25], [25, 40], [40, 55], [55, 70], [70, 75]])
        // The app assumes the usual duration of a check until the next check shows that it took longer.
        #expect(periodsAfterUpdate(at: 104) == [[40, 55], [55, 70], [70, 85]])
        #expect(periodsAfterUpdate(at: 109, [row(105, measured: 15)]) == [[40, 55], [55, 70], [70, 100], [100, 105]])
    }

    @Test("The graphs of a recorder that does not run stand still at its last ping, and they move again with the next one")
    func stoppedRecorder() {
        var rows = LiveRows(start(notes: ["the recorder is not running"]), followsRecorder: true)
        rows.add(update(100, (0...40).map { second in row(Double(second)) }))
        let still = rows.document(of: rows.hosts[0].series, lasting: .oneMinute)
        #expect(still.end == started.addingTimeInterval(40))
        #expect(still.rows.last?.end == still.end)
        for second in 101..<120 {
            rows.add(update(Double(second), []))
            let document = rows.document(of: rows.hosts[0].series, lasting: .oneMinute)
            #expect(document.start == still.start)
            #expect(periods(of: document) == periods(of: still))
            #expect(!rows.hasNewPings(rows.hosts[0]))
        }
        rows.add(update(120, [row(119)]))
        #expect(rows.hasNewPings(rows.hosts[0]))
        #expect(rows.axis(lasting: .oneMinute).upperBound == started.addingTimeInterval(119))
    }
}
