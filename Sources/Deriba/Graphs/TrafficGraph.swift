import SwiftUI

/// The total traffic of this Mac over the time window, with the rates of the current second at the end.
struct TrafficGraph: Graph {
    static let spec = GraphSpec(
        name: "Traffic",
        height: 200,
        usesTimeWindow: true
    )

    /// The rates of the current second. The page updates them while it is visible.
    let live: LiveLink
    /// The rate from which a minute counts as busy.
    var busyLimit = BusyLimit.standard

    // A new limit reloads the document but does not start the entrance animation (`subject`).
    var id: String { "\(Self.spec.name) above \(busyLimit.rawValue)" }
    var subject: String { Self.spec.name }
    var title: String { "Traffic of This Mac" }

    struct Traffic: Sendable {
        let link: LinkDocument
        /// A minute is busy if the rate in one direction reaches this value.
        let busyAboveBitsPerSecond: Double
    }

    func load(from retro: Retro, window: TimeWindow) async throws -> Traffic {
        Traffic(link: try await retro.link(window), busyAboveBitsPerSecond: busyLimit.bitsPerSecond)
    }

    private func measuredRows(of document: Traffic) -> [LinkRow] {
        (document.link.history?.rows ?? []).filter { row in
            row.receivedBitsPerSecond != nil || row.sentBitsPerSecond != nil
        }
    }

    func emptyReason(of document: Traffic) -> String? {
        guard measuredRows(of: document).isEmpty else {
            return nil
        }
        if !document.link.historyProblem.isEmpty {
            return document.link.historyProblem
        }
        return "The recorder did not measure the traffic of this Mac in this time window."
    }

    func caption(of document: Traffic) -> String {
        let rows = measuredRows(of: document)
        let mostReceived = rows.compactMap(\.receivedBitsPerSecond).max()
        let mostSent = rows.compactMap(\.sentBitsPerSecond).max()
        let busyAbove = document.busyAboveBitsPerSecond
        let busyCount = rows.count { row in
            max(row.receivedBitsPerSecond ?? 0, row.sentBitsPerSecond ?? 0) >= busyAbove
        }
        return "This Mac received up to \(Format.bitsPerSecond(mostReceived)) and sent up to \(Format.bitsPerSecond(mostSent)). "
            + "In \(busyCount) of the \(Format.count(rows.count, "measurement", "measurements")), it received or sent at least \(Format.bitsPerSecond(busyAbove)), the limit for busy minutes."
    }
}

// MARK: The drawing

extension TrafficGraph {
    func drawing(of document: Traffic, context: GraphContext) -> some View {
        TrafficDrawing(
            document: document,
            live: live,
            chartTitle: "\(title) graph",
            caption: caption(of: document),
            context: context
        )
    }
}

/// The received and the sent data as two rows of columns with one scale. In 3D, the sent data is on a lower
/// step in front of the received data, so that neither covers the other. In 2D, the columns of the sent data
/// extend downwards.
///
/// The part of a column up to the busy rate has a muted color, and the part above it has the full color.
struct TrafficDrawing: View {
    let document: TrafficGraph.Traffic
    let live: LiveLink
    let chartTitle: String
    let caption: String
    let context: GraphContext

    /// The row of columns for one direction.
    private struct Lane {
        let name: String
        let ink: Ink
        let depth: ClosedRange<CGFloat>
        /// The y-coordinate of the rate 0.
        let floorY: CGFloat
        /// The columns extend downwards.
        var hangs = false
        let value: (LinkRow) -> Double?

        /// The y-coordinate at a distance from the floor.
        func y(_ distance: CGFloat) -> CGFloat {
            hangs ? floorY + distance : floorY - distance
        }

        /// The top and the bottom of the part of a column between two
        /// distances from the floor.
        func extent(from start: CGFloat, to end: CGFloat) -> (top: CGFloat, bottom: CGFloat) {
            (min(y(start), y(end)), max(y(start), y(end)))
        }
    }

    /// The lanes and the scale that they share.
    private struct Plan {
        let lanes: [Lane]
        let pointsPerBit: CGFloat
        /// The numbers of the ruler.
        let notches: [(y: CGFloat, text: String)]
    }

    private static let stageDepth: CGFloat = 12
    private static let stepDepth: CGFloat = 14
    /// How far the step is below the stage.
    private static let stepHeight: CGFloat = 30

    var body: some View {
        if let history = document.link.history {
            let columns = LinkColumn.columns(of: history)
            TimePlot(
                context: context,
                span: history.start...history.end,
                stops: columns.map(\.period),
                stopsTitle: "Measurements",
                margins: PlotMargins(
                    leading: Ruler.gutter(forNumbersLike: "000 Mbit/s"),
                    trailing: PlotMargins.tagGutter(title: "000.0 Mbit/s", detail: "received", depth: context.depth(Self.stageDepth)),
                    depth: Self.stageDepth,
                    foot: context.style.isFlat ? 4 : Self.stepHeight + 6,
                    step: PlotMargins.Step(depth: Self.stepDepth, drop: context.style.isFlat ? 0 : Self.stepHeight, isTall: true)
                ),
                chart: chart(of: columns, span: history.start...history.end),
                reading: { index in reading(of: columns[index]) },
                live: LiveMarks(
                    link: live,
                    newestEnd: columns.last?.period.upperBound ?? history.end,
                    rest: 0,
                    values: { now in (now.receivedBitsPerSecond ?? 0, now.sentBitsPerSecond ?? 0) },
                    draw: { graphics, frame, state in drawNewest(of: columns, state: state, in: &graphics, frame: frame) },
                    description: { now in
                        guard let received = now.receivedBitsPerSecond, let sent = now.sentBitsPerSecond else {
                            return nil
                        }
                        return "Received \(Format.bitsPerSecond(received)), sent \(Format.bitsPerSecond(sent))"
                    }
                ),
                marks: { graphics, frame in draw(columns, in: &graphics, frame: frame) }
            )
        }
    }

    /// The scale ends at the tallest stored columns. It ignores the rates of the current second, because it
    /// would otherwise change each second. A taller block for the current second is clipped (`field`).
    private func plan(of columns: [LinkColumn], frame: PlotFrame) -> Plan {
        let mostReceived = most(of: columns.compactMap(\.row.receivedBitsPerSecond))
        let mostSent = most(of: columns.compactMap(\.row.sentBitsPerSecond))
        let height = frame.floorY - frame.ceilingY
        func lanes(floorY: CGFloat, sentFloorY: CGFloat, hangs: Bool) -> [Lane] {
            [
                Lane(
                    name: "received", ink: context.inks.pine, depth: 0...Self.stageDepth,
                    floorY: floorY, value: \.receivedBitsPerSecond
                ),
                Lane(
                    name: "sent", ink: context.inks.sapphire, depth: (1 - Self.stepDepth)...(-1),
                    floorY: sentFloorY, hangs: hangs, value: \.sentBitsPerSecond
                ),
            ]
        }
        guard context.style.isFlat else {
            let ceiling = Nice.ceiling(max(mostReceived, mostSent * height / (height + Self.stepHeight), 1_000))
            return Plan(
                lanes: lanes(floorY: frame.floorY, sentFloorY: frame.floorY + Self.stepHeight, hangs: false),
                pointsPerBit: height / ceiling,
                notches: [(frame.floorY, "0"), (frame.ceilingY, Format.bitsPerSecondBesideAxis(ceiling))]
            )
        }
        // Both directions share one zero line. Each gets at least a third of the height.
        let received = Nice.ceiling(max(mostReceived, 1_000)), sent = Nice.ceiling(max(mostSent, 1_000))
        let partOfSent = min(max(sent / (received + sent), 1 / 3), 2 / 3)
        let floorY = (frame.floorY - height * partOfSent).rounded()
        let pointsPerBit = min((floorY - frame.ceilingY) / received, (frame.floorY - floorY) / sent)
        // Omits a number that would overlap the zero.
        let ends: [(y: CGFloat, text: String)] = [(floorY - received * pointsPerBit, received), (floorY + sent * pointsPerBit, sent)]
            .filter { end in abs(end.0 - floorY) >= 14 }
            .map { end in (y: end.0, text: Format.bitsPerSecondBesideAxis(end.1)) }
        return Plan(lanes: lanes(floorY: floorY, sentFloorY: floorY, hangs: true), pointsPerBit: pointsPerBit, notches: [(floorY, "0")] + ends)
    }

    /// The upper end of the scale for the rates of a lane. In a tile, the highest 3 percent of the rates are
    /// clipped, so that they do not flatten the others. If a rate exceeded the busy limit, the scale still
    /// includes the limit.
    private func most(of rates: [Double]) -> Double {
        guard context.style.isTile, !rates.isEmpty else {
            return rates.max() ?? 0
        }
        let sorted = rates.sorted()
        let usual = sorted[Int(Double(sorted.count - 1) * 0.97)]
        let limit = document.busyAboveBitsPerSecond
        guard let highest = sorted.last, highest > limit else {
            return usual
        }
        return max(usual, min(highest, limit * .goldenRatio))
    }

    /// The graphics context for the columns, clipped to the stage. The block for the current second can
    /// exceed the scale, and so can the highest rates in a tile.
    private func field(of graphics: GraphicsContext, frame: PlotFrame) -> GraphicsContext {
        var field = graphics
        let foot: CGFloat = context.style.isFlat ? 2 : 40
        field.clip(to: Path(CGRect(x: 0, y: frame.area.minY - 2, width: frame.area.maxX + 400, height: frame.area.height + foot)))
        return field
    }

    private func draw(_ columns: [LinkColumn], in graphics: inout GraphicsContext, frame: PlotFrame) {
        let inks = context.inks
        let stage = context.stage
        let plan = plan(of: columns, frame: frame)
        let pointsPerBit = plan.pointsPerBit
        let busyHeight = document.busyAboveBitsPerSecond * pointsPerBit
        let newest = columns.indices.last
        let floorEnd = frame.area.maxX + (context.style.isTile ? 0 : LiveBlock.room)
        let field = field(of: graphics, frame: frame)

        for (index, lane) in plan.lanes.enumerated() {
            graphics.floor(
                from: frame.area.minX, to: floorEnd, y: lane.floorY, depth: index == 0 ? 0...frame.depth : -Self.stepDepth...0,
                thickness: index == 0 && !context.style.isFlat ? Self.stepHeight : 2, inks: inks, stage: stage
            )
            // Each column consists of the part up to the busy rate and the part above it.
            let usual = frame.runs(of: columns, period: \.period, clock: context.clock, newest: newest) { column, grown in
                lane.value(column.row).map { value in
                    lane.extent(from: 0, to: min(value * pointsPerBit, busyHeight) * grown)
                }
            }
            field.slab(usual, depth: lane.depth, ink: context.quiet(lane.ink), stage: stage, edgeWidth: context.slabEdgeWidth)
            let busy = frame.runs(of: columns, period: \.period, clock: context.clock, newest: newest) { column, grown in
                guard let value = lane.value(column.row), value * pointsPerBit > busyHeight else {
                    return nil
                }
                return lane.extent(from: busyHeight * grown, to: value * pointsPerBit * grown)
            }
            field.slab(busy, depth: lane.depth, ink: lane.ink, stage: stage, edgeWidth: context.slabEdgeWidth)
        }
        guard !context.style.isTile else {
            return
        }
        var notches = plan.notches
        let floorY = plan.lanes[0].floorY
        if busyHeight < floorY - frame.ceilingY {
            let y = floorY - busyHeight
            if notches.allSatisfy({ notch in abs(notch.y - y) >= 14 }) {
                notches.append((y, "busy"))
            }
        }
        graphics.ruler(notches, endingAt: frame.rulerX, from: frame.ceilingY, to: frame.floorY, inks: inks, stage: stage)
    }

    /// Draws a block with the rate of the current second to the right of each lane, and a tag with the newest
    /// rate. The tag is connected to the block, or to the newest column if there is no block.
    private func drawNewest(of columns: [LinkColumn], state: LiveMarks.State, in graphics: inout GraphicsContext, frame: PlotFrame) {
        let stage = context.stage
        let plan = plan(of: columns, frame: frame)
        let pointsPerBit = plan.pointsPerBit
        let lanes = plan.lanes
        let block = state.settled.map { settled in [settled.first, settled.second] }
        if let block, context.clock.hasEntered(part: 1) {
            let field = field(of: graphics, frame: frame)
            for (lane, value) in zip(lanes, block) {
                let extent = lane.extent(from: 0, to: value * pointsPerBit)
                field.block(
                    LiveBlock.front(in: frame, top: extent.top, bottom: extent.bottom),
                    depth: lane.depth, ink: lane.ink, stage: stage, edgeWidth: context.inks.edgeWidth
                )
            }
        }
        guard context.clock.entranceHasEnded, let newest = columns.last else {
            return
        }
        let values = [
            state.now?.receivedBitsPerSecond ?? newest.row.receivedBitsPerSecond,
            state.now?.sentBitsPerSecond ?? newest.row.sentBitsPerSecond,
        ]
        // Without a block, the tags follow the newest column, which rises when its sample arrives.
        let arrival = context.clock.arrival
        var heights: [Double] = [
            (newest.row.receivedBitsPerSecond ?? 0) * arrival,
            (newest.row.sentBitsPerSecond ?? 0) * arrival,
        ]
        var end = frame.columns(of: newest.period)?.end ?? frame.area.maxX
        if let block {
            heights = block
            end = frame.area.maxX + LiveBlock.gap + LiveBlock.width
        }
        var tags: [(tag: Tag, knot: CGPoint)] = []
        for (index, lane) in lanes.enumerated() {
            guard let value = values[index] else {
                continue
            }
            let height = CGFloat(heights[index] * pointsPerBit)
            let lid = CGPoint(x: end - 1, y: min(max(lane.y(height), frame.area.minY), frame.area.maxY))
            tags.append((
                Tag(title: Format.bitsPerSecond(value), detail: lane.name, ink: lane.ink),
                stage.point(lid, atDepth: (lane.depth.lowerBound + lane.depth.upperBound) / 2)
            ))
        }
        graphics.tagColumn(tags, x: frame.tagsX, room: frame.tagsRoom, inks: context.inks)
    }

    private func reading(of column: LinkColumn) -> GraphReading {
        var reading = GraphReading(title: Format.dayAndTime(column.period.upperBound))
        let inks = context.inks
        if let received = column.row.receivedBitsPerSecond {
            reading.add("Received", Format.bitsPerSecond(received), swatch: inks.pine.body)
        }
        if let sent = column.row.sentBitsPerSecond {
            reading.add("Sent", Format.bitsPerSecond(sent), swatch: inks.sapphire.body)
        }
        if reading.rows.isEmpty {
            reading.notes.append("The traffic was not measured in this period.")
        }
        let limit = document.busyAboveBitsPerSecond
        if max(column.row.receivedBitsPerSecond ?? 0, column.row.sentBitsPerSecond ?? 0) >= limit {
            reading.notes.append("This period counts as busy, because this Mac received or sent at least \(Format.bitsPerSecond(limit)).")
        }
        return reading
    }

    private func chart(of columns: [LinkColumn], span: ClosedRange<Date>) -> TimeChart {
        func series(_ name: String, _ value: (LinkRow) -> Double?) -> TimeChart.Series {
            TimeChart.Series(name: name, points: columns.compactMap { column in
                value(column.row).map { value in TimeChart.Point(moment: column.period.upperBound, value: value) }
            })
        }
        return TimeChart(
            title: chartTitle,
            summary: caption,
            valueTitle: "Data rate",
            span: span,
            series: [series("Received", \.receivedBitsPerSecond), series("Sent", \.sentBitsPerSecond)],
            valueText: { value in Format.bitsPerSecond(value) }
        )
    }
}
