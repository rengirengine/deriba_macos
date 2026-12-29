import Foundation

/// The output of `deriba live`: the pings to the hosts and to the routers on the way. The command either
/// sends the pings itself or follows the pings of the recorder.
///
/// Rows that are older than the longest time axis are removed. Memory use therefore does not grow with the
/// duration.
struct LiveRows: Sendable {
    /// The length of the time axis in seconds.
    enum AxisLength: Double, CaseIterable, Identifiable, Sendable {
        case oneMinute = 60
        case fiveMinutes = 300
        case tenMinutes = 600
        case thirtyMinutes = 1_800

        var id: Double { rawValue }
        var seconds: Double { rawValue }
    }

    let started: Date
    let notes: [String]
    /// In the order in which the user entered them.
    private(set) var hosts: [LiveHost]
    /// The events that the graphs mark.
    private(set) var marks: [Mark] = []
    private(set) var updated: Date
    /// The time grid of the hosts. The routers have their own.
    private let steps: LiveSteps
    private let followsRecorder: Bool
    /// The time after the end of a step by which the row of a normal ping has arrived.
    private let delaySeconds: Double
    /// The time of the first update. Earlier pings were sent before the command started.
    private var firstUpdated: Date?

    /// `followsRecorder` is true if the recorder sends the pings.
    init(_ start: LiveStart, followsRecorder: Bool = false) {
        // All graphs share the time grid of the host with the shortest rows. A row ends when its last ping is
        // due, which requires the offset of the origin. The length of a step is limited to 5 seconds.
        // Otherwise, the time axis would not move for up to a minute, the longest pause between two pings of
        // the recorder.
        let shortest = start.targets.min { first, second in first.resolutionSeconds < second.resolutionSeconds }
        let steps = LiveSteps(
            origin: start.started.addingTimeInterval(shortest.map { target in target.resolutionSeconds - target.intervalSeconds } ?? 0),
            seconds: min(shortest?.resolutionSeconds ?? 1, 5)
        )
        // Pings that `deriba live` sends itself lie on the grid. The pings of the recorder deviate by up to
        // half a step, and deriba reads them from the log of the recorder, so their rows arrive later.
        self.followsRecorder = followsRecorder
        delaySeconds = followsRecorder ? steps.seconds / 2 + 0.5 : 0.25
        started = start.started
        notes = start.notes
        hosts = start.targets.map { target in
            LiveHost(
                id: target.targetIdentifier,
                series: LiveSeries(steps: steps, isCheck: target.isCheck),
                // A row of a router contains one ping, so its origin has no offset.
                stepsOfRouters: LiveSteps(origin: start.started, seconds: target.routeResolutionSeconds ?? target.resolutionSeconds)
            )
        }
        updated = start.started
        self.steps = steps
    }

    /// Reads the output of `deriba live` until the command ends, and reports the rows after each line.
    @MainActor
    static func read(
        _ lines: AsyncThrowingStream<LiveLine, any Error>, followsRecorder: Bool = false, report: (LiveRows) -> Void
    ) async throws {
        var rows: LiveRows?
        for try await line in lines {
            switch line {
            case .start(let start): rows = LiveRows(start, followsRecorder: followsRecorder)
            case .update(let update): rows?.add(update)
            case .event(let event): rows?.add(event)
            case .other: break
            }
            if let rows {
                report(rows)
            }
        }
    }

    var hasUpdate: Bool { firstUpdated != nil }

    /// True if the host has a ping that was sent after the command started. The notes describe the situation
    /// at the start of the command, so they no longer apply to such a host.
    func hasNewPings(_ host: LiveHost) -> Bool {
        guard let firstUpdated, let last = host.series.rows.last else {
            return false
        }
        return last.end > firstUpdated
    }

    mutating func add(_ update: LiveUpdate) {
        updated = update.moment
        firstUpdated = firstUpdated ?? update.moment
        for target in update.targets {
            if let index = hosts.firstIndex(where: { host in host.id == target.targetIdentifier }) {
                hosts[index].add(target, until: update.moment)
            }
        }
        // Keep an additional minute. The column of a check begins with the check and lasts until the next
        // one, which follows within a minute. An older check can therefore extend into the axis.
        let oldest = axis(lasting: .thirtyMinutes).lowerBound.addingTimeInterval(-60)
        removeAll { end in end <= oldest }
    }

    mutating func add(_ event: LiveEvent) {
        if event.eventKind == .clockSetBack {
            // The clock shows these times again, so their rows and marks must be removed.
            removeAll { end in end > event.moment }
            firstUpdated = firstUpdated.map { moment in min(moment, event.moment) }
        }
        let kind: MarkKind = switch event.eventKind {
        case .computerWoke: .asleep
        case .retroContinued: .daemonNotRunning
        case .networkChanged: .networkChanged
        case .clockSetBack, .other: .other
        }
        marks.append(Mark(description: event.message, start: event.start, end: event.moment, kind: kind))
    }

    /// Removes the rows and marks whose end meets the condition.
    private mutating func removeAll(where isRemoved: (_ end: Date) -> Bool) {
        marks.removeAll { mark in isRemoved(mark.end) }
        for index in hosts.indices {
            hosts[index].removeRows(where: isRemoved)
        }
    }

    /// The time axis of all graphs. It ends at the end of a column, so the graphs move only when a new column
    /// begins.
    ///
    /// The axis follows the time and not the rows. It moves at a constant pace while pings are slow or lost,
    /// and leaves a gap for a ping that has not ended.
    ///
    /// With Reduce Motion, the axis advances by at least ten seconds at once, and new columns fill the empty
    /// space at its end.
    func axis(lasting length: AxisLength, reducesMotion: Bool = false) -> ClosedRange<Date> {
        let countPerColumn = steps.countPerColumn(axis: length)
        let columnCount = reducesMotion ? Int((10 / (Double(countPerColumn) * steps.seconds)).rounded(.up)) : 1
        let end = steps.end(of: steps.lastStep(ofGroupWith: newestStep, count: countPerColumn * columnCount))
        return end.addingTimeInterval(-length.seconds)...end
    }

    /// The latest step whose row has arrived if its ping took a normal time.
    ///
    /// The notes report that the recorder is not running or does not measure the hosts. Without new pings,
    /// the graphs then stop at the last ping.
    private var newestStep: Int {
        let lastEnd = hosts.compactMap { host in host.series.rows.last?.end }.max()
        if followsRecorder, !notes.isEmpty, !hosts.contains(where: hasNewPings), let lastEnd {
            return Int(steps.position(of: lastEnd).rounded())
        }
        return Int(steps.position(of: updated.addingTimeInterval(-delaySeconds)).rounded(.down))
    }

    /// The rows of a host or router, combined into the columns of the Smoke graph.
    func document(of series: LiveSeries, lasting length: AxisLength, reducesMotion: Bool = false) -> SeriesDocument {
        let axis = axis(lasting: length, reducesMotion: reducesMotion)
        let columnSeconds = Double(series.steps.countPerColumn(axis: length)) * series.steps.seconds
        var columns = series.columns(axis: length, from: axis.lowerBound, events: marks, until: steps.end(of: newestStep)).filter { column in
            // Keep the oldest column until its end leaves the axis, with a tolerance of 1 ms for rounding
            // errors. Show the newest column of a router as soon as half of it is within the axis.
            column.end.timeIntervalSince(axis.lowerBound) > 0.001
                && column.end.addingTimeInterval(-columnSeconds / 2) <= axis.upperBound
        }
        // On a long axis, the newest column begins with a single ping, which would be the fastest and the
        // slowest value at once. Omit the column until its second ping arrives. The beginning and the end of
        // an outage are shown immediately.
        if let newest = columns.last?.statistics, let before = columns.dropLast().last?.statistics,
           newest.pingCount == 1, before.pingCount > 1, (newest.medianMilliseconds == nil) == (before.medianMilliseconds == nil) {
            columns.removeLast()
        }
        return SeriesDocument(
            start: axis.lowerBound,
            end: axis.upperBound,
            marks: marks,
            resolutionSeconds: columnSeconds,
            rows: columns
        )
    }
}

/// A measured host and the routers on the way to it.
struct LiveHost: Sendable, Identifiable {
    /// The host as the user entered it, or the identifier of a target.
    let id: String
    private(set) var address: String?
    /// Nil before the first update.
    private(set) var summary: LiveSummary?
    private(set) var series: LiveSeries
    private(set) var routers: [LiveRouter] = []
    private var message: String?
    private let stepsOfRouters: LiveSteps

    init(id: String, series: LiveSeries, stepsOfRouters: LiveSteps) {
        self.id = id
        self.series = series
        self.stepsOfRouters = stepsOfRouters
    }

    /// The reason why the host is not responding, or nil if it responds. deriba does not report a message for
    /// a ping that was lost without an error.
    var problem: String? {
        series.isSilent ? message ?? "The host is not responding." : nil
    }

    mutating func add(_ target: LiveTarget, until moment: Date) {
        address = target.address
        message = target.message
        summary = target.summary
        series.add(target.rows, until: moment)
        routers = target.hops.map { hop in
            var router = routers.first { router in router.id == hop.hopNumber }
                ?? LiveRouter(id: hop.hopNumber, summary: hop.summary, series: LiveSeries(steps: stepsOfRouters, isCheck: false))
            router.address = hop.address
            router.summary = hop.summary
            router.series.add(hop.rows, until: moment)
            return router
        }
    }

    mutating func removeRows(where isRemoved: (_ end: Date) -> Bool) {
        series.removeRows(where: isRemoved)
        for index in routers.indices {
            routers[index].series.removeRows(where: isRemoved)
        }
    }
}

/// A router on the way to a host.
struct LiveRouter: Sendable, Identifiable {
    /// The hop number.
    let id: Int
    /// Nil if the router has not responded.
    fileprivate(set) var address: String?
    fileprivate(set) var summary: LiveSummary
    fileprivate(set) var series: LiveSeries
}

/// The rows of a host or of a router, oldest first.
struct LiveSeries: Sendable {
    struct Row: Sendable {
        /// The step of the time grid at which the row ends.
        let step: Int
        let end: Date
        let statistics: PingStatistics
        /// The round-trip times of the pings that received a reply. If deriba discarded all pings of a row,
        /// for example after a network change, the row has neither replies nor lost pings.
        let repliesMilliseconds: [Double]
    }

    let steps: LiveSteps
    /// True if the probe performs checks instead of pings (`LiveStart.Target.isCheck`).
    private let isCheck: Bool
    private(set) var rows: [Row] = []

    init(steps: LiveSteps, isCheck: Bool) {
        self.steps = steps
        self.isCheck = isCheck
    }

    /// True if the latest rows do not contain a reply. Single pings can be lost at any time, so three rows
    /// are necessary. One row is sufficient for checks, because they have a long timeout and deriba reports
    /// the reason of the first failure.
    var isSilent: Bool {
        let latest = rows.lazy.filter { row in row.statistics.lossPercent != nil }.suffix(isCheck ? 1 : 3)
        return !latest.isEmpty && latest.allSatisfy(\.repliesMilliseconds.isEmpty)
    }

    /// Inserts the rows in chronological order. The row of a lost ping can arrive after the next row. Rows
    /// that end more than a second after `moment` were recorded before the clock was set back, so they are
    /// ignored.
    mutating func add(_ newRows: [SeriesRow], until moment: Date) {
        for newRow in newRows where newRow.end < moment.addingTimeInterval(1) {
            let row = Row(
                step: step(ofRowWithEnd: newRow.end),
                end: newRow.end,
                statistics: newRow.statistics,
                repliesMilliseconds: newRow.distributionMilliseconds
            )
            let index = rows.lastIndex { row in row.end < newRow.end }.map { index in index + 1 } ?? 0
            rows.insert(row, at: index)
        }
    }

    mutating func removeRows(where isRemoved: (_ end: Date) -> Bool) {
        rows.removeAll { [steps] row in isRemoved(steps.end(of: row.step)) }
    }

    /// The step at which a row ends.
    ///
    /// Rows end some milliseconds early or late, and sleep of the Mac shifts all later rows by a fraction of
    /// a step. They can then end halfway between two steps, where rounding would skip or repeat steps. The
    /// step is therefore counted from the previous row. The nearest step is used only if the difference
    /// reaches 0.75 steps.
    private func step(ofRowWithEnd end: Date) -> Int {
        let position = steps.position(of: end)
        if let last = rows.last {
            let step = last.step + Int((position - steps.position(of: last.end)).rounded())
            if abs(position - Double(step)) < 0.75 {
                return step
            }
        }
        return Int(position.rounded())
    }

    /// The number of steps that a row covers. The recorder pings less often while the Mac saves energy, and
    /// its rows are then longer than a step.
    private func stepCount(of row: Row) -> Int {
        // The subtraction compensates for rounding errors of the division.
        max(1, Int((row.statistics.measuredSeconds / steps.seconds - 0.001).rounded(.up)))
    }

    /// The columns of a graph, oldest first. `start` is the beginning of the time axis. Columns long before
    /// it are omitted. This function runs every second for all graphs, so it must be fast.
    ///
    /// A column covers the time of its rows, so missing pings leave a gap.
    ///
    /// Checks are different. A pause of up to a minute follows a check, and a slow check delays the next one.
    /// The column of a check therefore begins with the check and lasts until the next column. If an event
    /// occurred in between or if no column follows, it covers the time of the check, but ends at `present` at
    /// the latest.
    func columns(axis length: LiveRows.AxisLength, from start: Date, events: [Mark], until present: Date) -> [SeriesRow] {
        let count = steps.countPerColumn(axis: length)
        let presentStep = Int(steps.position(of: present).rounded())
        // The column of an old check can extend into the axis. Hosts have few checks, so all of them are
        // used.
        let shown = isCheck ? rows[...] : rows.drop { row in row.end < start.addingTimeInterval(-60) }
        // `start` and `end` are steps of the time grid.
        var columns = Dictionary(grouping: shown) { row in steps.lastStep(ofGroupWith: row.step, count: count) }
            .sorted { first, second in first.key < second.key }
            .map { lastStep, rows in
                if isCheck {
                    let last = rows[rows.count - 1]
                    return (start: lastStep - count, end: max(lastStep, min(last.step - 1 + stepCount(of: last), presentStep)), rows: rows)
                }
                return (start: min(lastStep - count, rows[0].step - stepCount(of: rows[0])), end: lastStep, rows: rows)
            }
        for (index, nextIndex) in zip(columns.indices, columns.indices.dropFirst()) {
            let last = columns[index].rows[columns[index].rows.count - 1], next = columns[nextIndex].rows[0]
            let isInterrupted = events.contains { event in event.end > last.end && event.end <= next.end }
            if isCheck {
                let nextStart = columns[nextIndex].start
                columns[index].end = isInterrupted ? min(columns[index].end, nextStart) : nextStart
            }
            columns[nextIndex].start = max(columns[nextIndex].start, columns[index].end)
        }
        return columns.compactMap { column in
            SeriesRow(joining: column.rows, start: steps.end(of: column.start), end: steps.end(of: column.end))
        }
    }
}

/// A time grid with steps of equal length. All rows end at a step, so that adjacent columns of a graph touch.
struct LiveSteps: Sendable {
    /// The end of step 0.
    let origin: Date
    /// The length of a step, which is the duration of most rows.
    let seconds: Double

    /// The position of a time on the grid in steps, such as 2.5.
    func position(of moment: Date) -> Double {
        moment.timeIntervalSince(origin) / seconds
    }

    func end(of step: Int) -> Date {
        origin.addingTimeInterval(Double(step) * seconds)
    }

    /// The number of steps in a column of a graph. The smallest graph has space for about 300 columns, so the
    /// columns of a long axis cover several steps.
    func countPerColumn(axis length: LiveRows.AxisLength) -> Int {
        max(1, Int((length.seconds / seconds / 300).rounded(.up)))
    }

    /// The last step of the group that contains `step`. A group, such as a column, has `count` steps.
    func lastStep(ofGroupWith step: Int, count: Int) -> Int {
        (Int((Double(step) / Double(count)).rounded(.down)) + 1) * count - 1
    }
}

private extension SeriesRow {
    /// Joins several rows into one. Returns nil if they contain no measurement. As in deriba, the median of
    /// an even number of replies is the upper one of the two middle values, and the packet loss is weighted
    /// by time.
    init?(joining rows: [LiveSeries.Row], start: Date, end: Date) {
        let measuredSeconds = rows.map(\.statistics.measuredSeconds).reduce(0, +)
        guard measuredSeconds > 0 else {
            return nil
        }
        let lostSeconds = rows.map { row in (row.statistics.lossPercent ?? 0) / 100 * row.statistics.measuredSeconds }.reduce(0, +)
        let replies = rows.flatMap(\.repliesMilliseconds).sorted()
        self.init(
            start: start,
            end: end,
            statistics: PingStatistics(
                sent: rows.map(\.statistics.sent).reduce(0, +),
                lost: rows.map(\.statistics.lost).reduce(0, +),
                notSent: rows.map(\.statistics.notSent).reduce(0, +),
                measuredSeconds: measuredSeconds,
                lossPercent: lostSeconds / measuredSeconds * 100,
                medianMilliseconds: replies.isEmpty ? nil : replies[replies.count / 2],
                jitterMilliseconds: nil,
                fastestMilliseconds: replies.first,
                slowestMilliseconds: replies.last
            ),
            distributionMilliseconds: replies
        )
    }
}
