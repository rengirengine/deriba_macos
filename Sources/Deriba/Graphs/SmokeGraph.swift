import SwiftUI

/// The round-trip times and the packet loss of one series over time. A series is a target, or one hop on the
/// route to a target.
struct SmokeGraph: Graph {
    static let spec = GraphSpec(
        name: "Smoke",
        height: 220,
        usesTimeWindow: true,
        hasEvents: true
    )

    let targetIdentifier: String
    var hopNumber: Int?
    let title: String
    let detail: String?

    init(target: DiagnosedTarget) {
        targetIdentifier = target.targetIdentifier
        title = target.name.name
        detail = target.host
    }

    init(hop: Hop, ofTarget targetIdentifier: String) {
        self.targetIdentifier = targetIdentifier
        hopNumber = hop.hopNumber
        title = "Router at Hop \(hop.hopNumber)"
        detail = hop.answered ? hop.addressesAndDomain : nil
    }

    var nameInSentence: String {
        hopNumber.map { number in "the router at hop \(number)" } ?? title
    }

    var id: String { "Smoke \(targetIdentifier) \(hopNumber.map(String.init) ?? "")" }

    var exportedSeries: ExportedSeries? {
        ExportedSeries(targetIdentifier: targetIdentifier, hopNumber: hopNumber)
    }

    /// The rows of a series and the statistics that Deriba computes for the whole time window.
    struct Smoke: Sendable {
        let series: SeriesDocument
        /// Nil if the statistics could not be loaded. The graph is still shown.
        let statistics: PingStatistics?
    }

    func load(from retro: Retro, window: TimeWindow) async throws -> Smoke {
        async let series = retro.series(targetIdentifier: targetIdentifier, hopNumber: hopNumber, window)
        async let statistics = summary(from: retro, window: window)
        return try await Smoke(series: series, statistics: statistics)
    }

    /// One command returns the statistics of all targets, and another one those of all hops of a target.
    /// `Retro` runs each command once for all graphs of a page.
    private func summary(from retro: Retro, window: TimeWindow) async -> PingStatistics? {
        if let hopNumber {
            let document = try? await retro.hops(targetIdentifier: targetIdentifier, window)
            return document?.hops.first { hop in hop.hopNumber == hopNumber }?.statistics
        }
        return try? await retro.report(window).summary(ofTarget: targetIdentifier)?.statistics
    }

    func emptyReason(of document: Smoke) -> String? {
        document.series.measuredRows.isEmpty ? "The recorder did not measure \(nameInSentence) in this time window." : nil
    }

    func caption(of document: Smoke) -> String {
        guard let statistics = document.statistics else {
            return "Deriba could not calculate the statistics for this time window."
        }
        let coverage = "The measurements cover \(Format.duration(seconds: statistics.measuredSeconds))."
        return (Self.sentences(about: statistics) + [coverage]).joined(separator: " ")
    }

    static func sentences(about statistics: PingStatistics) -> [String] {
        var sentences: [String] = []
        if let median = statistics.medianMilliseconds, let fastest = statistics.fastestMilliseconds, let slowest = statistics.slowestMilliseconds {
            let jitter = statistics.jitterMilliseconds.map { jitter in " and a jitter of \(Format.milliseconds(jitter)) between consecutive pings" }
            sentences.append("""
            The round-trip times were between \(Format.milliseconds(fastest)) and \(Format.milliseconds(slowest)), \
            with a median of \(Format.milliseconds(median))\(jitter ?? "").
            """)
        }
        if let loss = statistics.lossPercent {
            sentences.append("The packet loss was \(Format.percent(loss)).")
        }
        return sentences
    }
}

// MARK: The drawing

extension SmokeGraph {
    func drawing(of document: Smoke, context: GraphContext) -> some View {
        SmokeDrawing(
            series: document.series,
            chartTitle: "\(title), \(Self.spec.name) graph",
            caption: caption(of: document),
            context: context
        )
    }
}

struct SmokeColumn {
    let period: ClosedRange<Date>
    /// The part of the time axis, from 0 to 1, that the measurements of the row cover.
    let partOfAxis: Double
    /// Includes the lost pings.
    let pingCount: Int
    let median: Double?
    /// The time within which 9 of 10 pings received a reply. Nil if more than 10 percent of the pings were
    /// lost.
    let nineOfTen: Double?
    let fastest: Double?
    let slowest: Double?
    /// Nil for a row without measurements.
    let lossPercent: Double?

    static func columns(of series: SeriesDocument) -> [SmokeColumn] {
        series.rows.map { row in
            SmokeColumn(
                period: series.period(of: row),
                partOfAxis: row.statistics.measuredSeconds / series.end.timeIntervalSince(series.start),
                pingCount: row.statistics.pingCount,
                median: row.statistics.medianMilliseconds,
                nineOfTen: nineOfTen(of: row),
                fastest: row.statistics.fastestMilliseconds,
                slowest: row.statistics.slowestMilliseconds,
                lossPercent: row.statistics.lossPercent
            )
        }
    }

    /// The distribution contains only the pings that received a reply. With packet loss, 90 percent of all
    /// pings are therefore a larger part of the distribution.
    private static func nineOfTen(of row: SeriesRow) -> Double? {
        let distribution = row.distributionMilliseconds
        guard let lossPercent = row.statistics.lossPercent, lossPercent <= 10, !distribution.isEmpty else {
            return nil
        }
        let count = Double(distribution.count) * 0.9 / (1 - lossPercent / 100)
        // The subtraction compensates for floating-point errors, which can make a whole number slightly too
        // large.
        return distribution[Int((count - 0.000_001).rounded(.up)) - 1]
    }

    /// The upper end of the scale. Outliers may exceed it and are cut off, so that they do not compress the
    /// other values. In a tile, which has little height and no value axis, more values may exceed it.
    static func ceiling(of columns: [SmokeColumn], inTile isTile: Bool = false) -> Double {
        let slowest = columns.compactMap(\.slowest).sorted()
        let medians = columns.compactMap(\.median).sorted()
        guard let tallestMedian = medians.last else {
            return 1
        }
        guard !isTile else {
            let usualMedian = medians[Int(Double(medians.count - 1) * 0.95)]
            return Nice.ceiling(max(slowest.isEmpty ? 0 : slowest[Int(Double(slowest.count - 1) * 0.8)], usualMedian * 1.6))
        }
        let usualSlowest = slowest.isEmpty ? tallestMedian : slowest[Int(Double(slowest.count - 1) * 0.98)]
        return Nice.ceiling(max(usualSlowest, tallestMedian * 1.1))
    }
}

/// Draws a series as 3D columns in three rows: the median at the front, the time within which 9 of 10 pings
/// received a reply behind it, and the slowest ping at the back. Values increase from front to back, so every
/// row remains visible. The lost pings are bars on the step in front of the floor.
///
/// A live graph with few pings per column shows only the fastest and the slowest ping, or a single row if
/// there is one ping per column.
///
/// Columns that exceed the scale are cut off at the top of the stage. In a live graph, they end below the top
/// instead. They then have a complete top face, on which the bead of the newest column is drawn.
struct SmokeDrawing: View {
    let series: SeriesDocument
    let chartTitle: String
    let caption: String
    let context: GraphContext
    /// The upper end of the scale of a live graph (`SmokeColumn.liveCeiling`), or nil before the first reply.
    var liveCeiling: Double?
    /// The usual number of pings per column of a live graph (`SmokeColumn.livePingCount`), or nil for a
    /// stored series.
    var livePingCount: Int?

    /// One row of 3D columns, for example the medians.
    private struct Terrace {
        /// The name before the value in the playhead label.
        let name: String
        /// The name below the value in the label of the newest value.
        let label: String
        let ink: Ink
        let depth: ClosedRange<CGFloat>
        /// When the row enters during the animation, from 0 for the first row to 1 for the last one.
        let order: Double
        /// A tile has space for the numbers of two rows and for the packet loss.
        var isInTile = true
        let value: (SmokeColumn) -> Double?

        var middleDepth: CGFloat { (depth.lowerBound + depth.upperBound) / 2 }
    }

    /// The height of the bar for a column that lost all of its pings.
    private var lostHeight: CGFloat { context.style.isTile ? 8 : 16 }
    /// The step in front of the floor, on which the bars for lost pings are drawn.
    private static let stepDepth: CGFloat = 8
    /// The distance of the step below the floor.
    private var stepDrop: CGFloat { lostHeight + 2 }
    private static let beadRadius: CGFloat = 4.5

    private var terraces: [Terrace] {
        let inks = context.inks
        if let livePingCount, livePingCount < 2 {
            return [Terrace(name: "Median", label: "median", ink: inks.lagoon, depth: 0...24, order: 0, value: \.median)]
        }
        if let livePingCount, livePingCount < 10 {
            return [
                Terrace(name: "Fastest", label: "fastest", ink: inks.lagoon, depth: 0...12, order: 0, value: \.fastest),
                Terrace(name: "Slowest", label: "slowest", ink: inks.peach, depth: 12...24, order: 1, value: \.slowest),
            ]
        }
        return [
            Terrace(name: "Median", label: "median", ink: inks.lagoon, depth: 0...8, order: 0, value: \.median),
            Terrace(name: "90% within", label: "90% were faster", ink: inks.brass, depth: 8...16, order: 0.5, isInTile: false, value: \.nineOfTen),
            Terrace(name: "Slowest", label: "slowest", ink: inks.peach, depth: 16...24, order: 1, value: \.slowest),
        ]
    }

    /// With Reduce Motion, the labels of a live graph keep their height and the bead is hidden. Otherwise,
    /// they would move with every ping.
    private var keepsTagsInPlace: Bool {
        context.isLive && context.reducesMotion
    }

    /// The fixed y-coordinate of the labels, or nil if they follow their columns.
    private func heightOfTags(in frame: PlotFrame) -> CGFloat? {
        keepsTagsInPlace ? (frame.ceilingY + frame.floorY) / 2 : nil
    }

    /// Whether a column of a live graph contains a single ping. All of its values are then equal, so the
    /// playhead label shows one row and the newest column has one label.
    private func hasOnePing(_ column: SmokeColumn) -> Bool {
        context.isLive && column.pingCount == 1
    }

    var body: some View {
        let columns = SmokeColumn.columns(of: series)
        let ceiling = context.isLive ? liveCeiling : SmokeColumn.ceiling(of: columns, inTile: context.style.isTile)
        let pins = series.marks.map { mark in PlotPin(mark) }
        TimePlot(
            context: context,
            span: series.start...series.end,
            stops: columns.map(\.period),
            stopsTitle: context.isLive ? "Pings" : "Measurements",
            pins: pins,
            margins: PlotMargins(
                leading: Ruler.gutter(forNumbersLike: "0000 ms"),
                trailing: PlotMargins.tagGutter(title: "000.0 ms", detail: "90% were faster", depth: context.depth(24)),
                foot: lostHeight + (context.style.isTile ? 3 : 8),
                step: PlotMargins.Step(depth: Self.stepDepth, drop: stepDrop)
            ),
            chart: chart(of: columns),
            reading: { index in reading(of: columns[index], pins: pins) },
            marks: { graphics, frame in
                draw(columns, ceiling: ceiling, in: &graphics, frame: frame)
            }
        )
    }

    private func draw(_ columns: [SmokeColumn], ceiling: Double?, in graphics: inout GraphicsContext, frame: PlotFrame) {
        let inks = context.inks
        let stage = context.stage
        let scale = ValueScale(
            lower: 0, upper: ceiling ?? 1, top: frame.ceilingY, bottom: frame.floorY,
            highestLid: context.isLive ? frame.highestLidY : nil
        )
        let stepY = frame.floorY + stepDrop
        // The labels of a live graph describe the latest column even if all of its pings were lost.
        let newest = columns.lastIndex { column in column.median != nil || (context.isLive && column.lossPercent != nil) }

        graphics.floor(
            from: frame.area.minX, to: frame.area.maxX, y: frame.floorY,
            depth: 0...frame.depth, thickness: stepY - frame.floorY, inks: inks, stage: stage
        )
        var field = graphics
        if !context.isLive {
            // Cuts off the columns that exceed the scale.
            field.clip(to: Path(CGRect(x: 0, y: frame.area.minY - 2, width: frame.area.maxX + 400, height: frame.area.height + 40)))
        }
        for terrace in terraces.reversed() {
            let runs = frame.runs(
                of: columns, period: \.period, clock: context.clock, newest: newest, order: terrace.order
            ) { column, grown in
                terrace.value(column).map { value in
                    (top: scale.bottom - (scale.bottom - scale.y(value)) * grown, bottom: scale.bottom)
                }
            }
            field.slab(
                runs, depth: terrace.depth, ink: terrace.ink, stage: stage, edgeWidth: context.slabEdgeWidth, closesLowSteps: context.isLive
            )
        }
        graphics.floor(
            from: frame.area.minX, to: frame.area.maxX, y: stepY,
            depth: -context.depth(Self.stepDepth)...0, thickness: 2, inks: inks, stage: stage
        )
        let lost = frame.runs(of: columns, period: \.period, clock: context.clock, newest: newest) { column, grown in
            guard let loss = column.lossPercent, loss > 0 else {
                return nil
            }
            return (top: stepY - max(lostHeight * loss / 100, 2) * grown, bottom: stepY)
        }
        graphics.slab(
            lost, depth: (1 - Self.stepDepth)...(-1), ink: inks.coral, stage: stage, edgeWidth: context.slabEdgeWidth,
            closesLowSteps: context.isLive
        )
        // `TimePlot` shows the numbers of a tile outside the plot.
        guard !context.style.isTile else {
            return
        }
        if let newest {
            drawNewest(columns[newest], in: &graphics, frame: frame, scale: scale, stage: stage)
            drawNewestLoss(columns[newest], in: &graphics, frame: frame, stepY: stepY, stage: stage)
        }
        graphics.ruler(
            ceiling.map { ceiling in
                [
                    (scale.y(0), "0"),
                    (scale.y(ceiling / 2), Format.axis(ceiling / 2)),
                    (scale.y(ceiling), Format.axis(ceiling) + " ms"),
                ]
            } ?? [],
            endingAt: frame.rulerX, from: frame.ceilingY, to: frame.floorY, inks: inks, stage: stage
        )
        // This label is closer to the stage than the numbers of the value axis. Otherwise, it would look like
        // a value below the "0".
        graphics.label("lost", at: CGPoint(x: frame.area.minX - 7, y: stepY - 2), anchor: .trailing, color: inks.coral.line)
    }

    /// Draws a label at the right end of each row with its newest value and its name. These labels replace a
    /// legend. While the recorder is measuring, a bead marks the newest value of the front row.
    private func drawNewest(
        _ column: SmokeColumn,
        in graphics: inout GraphicsContext,
        frame: PlotFrame,
        scale: ValueScale,
        stage: Stage
    ) {
        let front = terraces[0]
        guard let usual = front.value(column), let sides = frame.columns(of: column.period),
              context.clock.hasEntered(part: 1), graphics.shows(sides.start - 8 ... .infinity) else {
            return
        }
        let inks = context.inks
        let arrival = context.clock.arrival
        if context.isRecording, !keepsTagsInPlace {
            let lid = stage.shift(atDepth: front.middleDepth)
            let radius = Self.beadRadius * arrival
            // The bead rises together with its column (`PlotFrame.runs`).
            let grown = context.clock.entrance(ofPart: 0.7 * frame.part(of: column.period.upperBound)) * arrival
            let center = CGPoint(
                x: (sides.start + sides.end) / 2 + lid.width,
                y: max(scale.bottom - (scale.bottom - scale.y(usual)) * grown, frame.area.minY) + lid.height - radius + 1
            )
            graphics.bead(at: center, radius: radius, ink: inks.lagoon, inks: inks)
        }
        guard context.clock.entranceHasEnded else {
            return
        }
        // The connecting line of a label starts at the right end of the top face. The column rises when new
        // measurements arrive, and this point moves with it.
        let hasOnePing = hasOnePing(column)
        let tags = (hasOnePing ? [front] : terraces).compactMap { terrace -> (tag: Tag, knot: CGPoint)? in
            guard let value = terrace.value(column) else {
                return nil
            }
            let lid = CGPoint(x: sides.end - 1, y: scale.bottom - (scale.bottom - scale.y(value)) * arrival)
            var knot = stage.point(lid, atDepth: terrace.middleDepth)
            if !context.isLive {
                // A column that exceeds the scale is cut off at the top of the stage. The connecting line
                // then starts at the cut, below the event icons. The cuts of rows further to the front are
                // lower, so the starting points do not overlap.
                knot.y = max(knot.y, frame.area.minY - 2 + (frame.depth - context.depth(terrace.depth.upperBound)) * 0.75)
            }
            let tag = Tag(title: Format.milliseconds(value), detail: hasOnePing ? "last ping" : terrace.label, ink: terrace.ink)
            return (tag, knot)
        }
        graphics.tagColumn(tags, x: frame.tagsX, height: heightOfTags(in: frame), room: frame.tagsRoom, inks: inks)
    }

    /// Draws the label of a newest column that lost all of its pings. Its connecting line starts at the bar
    /// for the lost pings.
    private func drawNewestLoss(
        _ column: SmokeColumn, in graphics: inout GraphicsContext, frame: PlotFrame, stepY: CGFloat, stage: Stage
    ) {
        guard column.median == nil, let loss = column.lossPercent, let sides = frame.columns(of: column.period),
              context.clock.entranceHasEnded else {
            return
        }
        let tag = hasOnePing(column)
            ? Tag(title: "Lost", detail: "last ping", ink: context.inks.coral)
            : Tag(title: Format.percent(loss), detail: "lost", ink: context.inks.coral)
        let knot = stage.point(CGPoint(x: sides.end - 1, y: stepY - lostHeight), atDepth: -Self.stepDepth / 2)
        graphics.tagColumn([(tag, knot)], x: frame.tagsX, height: heightOfTags(in: frame), room: frame.tagsRoom, inks: context.inks)
    }

    private func reading(of column: SmokeColumn, pins: [PlotPin]) -> GraphReading {
        var reading = GraphReading(title: context.title(of: column.period.upperBound))
        if hasOnePing(column) {
            let ink = column.median == nil ? context.inks.coral : context.inks.lagoon
            reading.add("Ping", column.median.map { median in Format.milliseconds(median) } ?? "Lost", swatch: ink.body)
        } else {
            for terrace in terraces where terrace.isInTile || !context.style.isTile {
                if let value = terrace.value(column) {
                    reading.add(terrace.name, Format.milliseconds(value), swatch: terrace.ink.body)
                } else if context.style.isTile, column.lossPercent != nil {
                    // The placeholder keeps the packet loss in the same position in the tile.
                    reading.add(terrace.name, Format.unknown, swatch: terrace.ink.body)
                }
            }
            if let loss = column.lossPercent {
                reading.add("Lost", loss > 0 ? Format.percent(loss) : "None", swatch: loss > 0 ? context.inks.coral.body : nil)
            } else {
                reading.notes.append("The connection was not measured in this period.")
            }
        }
        reading.notes += PlotPin.descriptions(of: pins, during: column.period)
        return reading
    }

    private func chart(of columns: [SmokeColumn]) -> TimeChart {
        let points = columns.compactMap { column in
            column.median.map { median in TimeChart.Point(moment: column.period.upperBound, value: median) }
        }
        return TimeChart(
            title: chartTitle,
            summary: caption,
            valueTitle: "Median round-trip time",
            span: series.start...series.end,
            series: [TimeChart.Series(name: "Median", points: points)],
            valueText: { value in Format.milliseconds(value) },
            timeText: context.isLive ? Format.timeWithSeconds : Format.dayAndTime
        )
    }
}
