import SwiftUI

/// The Wi-Fi signal and the noise over the time window.
struct SignalGraph: Graph {
    static let spec = GraphSpec(
        name: "Signal",
        height: 200,
        usesTimeWindow: true,
        hasEvents: true
    )

    /// The current sample of the link. It changes every second while the page is visible.
    let live: LiveLink

    var title: String { "Wi-Fi Signal" }

    /// The samples of the link, and the events at which the Wi-Fi changed.
    struct Signal: Sendable {
        let link: LinkDocument
        /// The moves to another access point or channel, oldest first.
        let changes: [Event]
    }

    func load(from retro: Retro, window: TimeWindow) async throws -> Signal {
        async let link = retro.link(window)
        async let events = retro.events(window)
        let changes = ((try? await events) ?? []).filter { event in
            event.eventKind == .wifiRoamed || event.eventKind == .wifiChannelChanged
        }
        return Signal(link: try await link, changes: changes)
    }

    private func measuredRows(of document: Signal) -> [LinkRow] {
        (document.link.history?.rows ?? []).filter { row in row.signalDbm != nil }
    }

    func emptyReason(of document: Signal) -> String? {
        guard measuredRows(of: document).isEmpty else {
            return nil
        }
        if !document.link.historyProblem.isEmpty {
            return document.link.historyProblem
        }
        return "The recorder did not measure the Wi-Fi signal in this time window."
    }

    func caption(of document: Signal) -> String {
        let rows = measuredRows(of: document)
        let signals = rows.compactMap(\.signalDbm)
        guard let weakest = signals.min(), let strongest = signals.max() else {
            return ""
        }
        var sentences = ["The strength of the Wi-Fi signal was between \(Format.decibelMilliwatts(weakest)) and \(Format.decibelMilliwatts(strongest))."]
        let weakCount = rows.count { row in row.signalStrength == .weak }
        let measurements = "of the \(Format.count(rows.count, "measurement", "measurements"))"
        sentences.append(weakCount > 0
            ? "Deriba rated the signal as weak in \(weakCount) \(measurements)."
            : "Deriba did not rate the signal as weak in any \(measurements).")
        if !document.changes.isEmpty {
            sentences.append("The access point or the Wi-Fi channel changed \(Format.times(document.changes.count)).")
        }
        return sentences.joined(separator: " ")
    }
}

// MARK: The drawing

extension SignalGraph {
    func drawing(of document: Signal, context: GraphContext) -> some View {
        SignalDrawing(
            document: document,
            live: live,
            chartTitle: "\(title) graph",
            caption: caption(of: document),
            context: context
        )
    }
}

/// The Wi-Fi signal, drawn as a slab above the noise. The height of the slab is the distance between the
/// signal and the noise. Brass marks a weak signal, as it marks problems with the Wi-Fi in every graph.
struct SignalDrawing: View {
    let document: SignalGraph.Signal
    let live: LiveLink
    let chartTitle: String
    let caption: String
    let context: GraphContext

    /// The scale in dBm. It includes nearly every Wi-Fi signal, and stronger signals are drawn at its upper
    /// end.
    private static let scaleDbm = -100.0...(-40.0)
    private static let depth: ClosedRange<CGFloat> = 0...14
    /// The depth of the floor in front of the slabs, on which the front of the vertical marker is drawn.
    private static let ledge: CGFloat = 5

    var body: some View {
        if let history = document.link.history {
            let columns = LinkColumn.columns(of: history)
            let pins = document.changes.map { change in
                PlotPin(moment: change.occurredAt, figure: .waves, description: change.description)
            }
            TimePlot(
                context: context,
                span: history.start...history.end,
                stops: columns.map(\.period),
                stopsTitle: "Measurements",
                pins: pins,
                margins: PlotMargins(
                    leading: Ruler.gutter(forNumbersLike: "-40 dBm"),
                    trailing: PlotMargins.tagGutter(title: "-100 dBm", detail: "strong signal", depth: context.depth(Self.depth.upperBound)),
                    depth: Self.depth.upperBound,
                    foot: context.style.isTile ? 3 : 6,
                    step: PlotMargins.Step(depth: Self.ledge, drop: 0)
                ),
                chart: chart(of: columns, span: history.start...history.end),
                reading: { index in reading(of: columns[index], pins: pins) },
                live: LiveMarks(
                    link: live,
                    newestEnd: columns.last { column in column.row.signalDbm != nil }?.period.upperBound ?? history.end,
                    rest: Self.scaleDbm.lowerBound,
                    values: { now in now.signalDbm.map { signal in (signal, signal) } },
                    draw: { graphics, frame, state in drawNewest(of: columns, state: state, in: &graphics, frame: frame) },
                    description: { now in now.signalDbm.map { signal in "Signal \(Format.decibelMilliwatts(signal))" } }
                ),
                marks: { graphics, frame in draw(columns, in: &graphics, frame: frame) }
            )
        }
    }

    private func ink(of strength: SignalStrength?) -> Ink {
        // A normal signal covers a large area, so its color is faded.
        strength == .weak ? context.inks.brass : context.quiet(context.inks.sapphire)
    }

    /// The y-coordinate of a value. Values outside the scale are drawn at its ends.
    private func y(_ dbm: Double, in frame: PlotFrame) -> CGFloat {
        ValueScale(lower: Self.scaleDbm.lowerBound, upper: Self.scaleDbm.upperBound, top: frame.ceilingY, bottom: frame.floorY)
            .y(min(max(dbm, Self.scaleDbm.lowerBound), Self.scaleDbm.upperBound))
    }

    private func draw(_ columns: [LinkColumn], in graphics: inout GraphicsContext, frame: PlotFrame) {
        let inks = context.inks
        let stage = context.stage
        let bottom = frame.floorY
        let newest = columns.lastIndex { column in column.row.signalDbm != nil }
        graphics.floor(
            from: frame.area.minX, to: frame.area.maxX + (context.style.isTile ? 0 : LiveBlock.room), y: frame.floorY,
            depth: -Self.ledge...frame.depth, thickness: 4, inks: inks, stage: stage
        )
        let noise = frame.runs(of: columns, period: \.period, clock: context.clock, newest: newest) { column, grown in
            column.row.noiseDbm.map { noise in (top: bottom - (bottom - y(noise, in: frame)) * grown, bottom: bottom) }
        }
        graphics.slab(noise, depth: Self.depth, ink: context.quiet(inks.slate), stage: stage, edgeWidth: context.slabEdgeWidth)
        // The solids of both inks are drawn together from left to right, because each solid covers the ones
        // to its left.
        var solids: [(run: [SlabColumn], ink: Ink)] = []
        for (isWeak, ink) in [(false, context.quiet(inks.sapphire)), (true, inks.brass)] {
            let runs = frame.runs(of: columns, period: \.period, clock: context.clock, newest: newest) { column, grown in
                guard let signal = column.row.signalDbm, (column.row.signalStrength == .weak) == isWeak else {
                    return nil
                }
                let foot = y(column.row.noiseDbm ?? Self.scaleDbm.lowerBound, in: frame)
                return (
                    top: bottom - (bottom - y(signal, in: frame)) * grown,
                    bottom: bottom - (bottom - foot) * grown
                )
            }
            solids += runs.filter { run in !run.isEmpty }.map { run in (run, ink) }
        }
        for solid in solids.sorted(by: { first, second in first.run[0].start < second.run[0].start }) {
            graphics.slab([solid.run], depth: Self.depth, ink: solid.ink, stage: stage, edgeWidth: context.slabEdgeWidth)
        }
        guard !context.style.isTile else {
            return
        }
        graphics.ruler(
            [(y(-40, in: frame), "-40 dBm"), (y(-60, in: frame), "-60"), (y(-80, in: frame), "-80"), (y(-100, in: frame), "-100")],
            endingAt: frame.rulerX, from: frame.ceilingY, to: frame.floorY, inks: inks, stage: stage
        )
    }

    /// Draws the current sample as a block to the right of the slabs, with the tags of the signal and of the
    /// noise. Without a current sample, the tags are connected to the newest column.
    private func drawNewest(of columns: [LinkColumn], state: LiveMarks.State, in graphics: inout GraphicsContext, frame: PlotFrame) {
        let inks = context.inks
        let stage = context.stage
        let bottom = frame.floorY
        guard let newest = columns.last(where: { column in column.row.signalDbm != nil }), let newestSignal = newest.row.signalDbm,
              context.clock.entranceHasEnded else {
            return
        }
        let block = state.settled?.first
        let newestNoise = newest.row.noiseDbm
        let signal = state.now?.signalDbm ?? newestSignal
        let strength = state.now?.signalStrength ?? newest.row.signalStrength
        let foot = y(newestNoise ?? Self.scaleDbm.lowerBound, in: frame)
        // The right side of the block, or of the newest column.
        var end = frame.columns(of: newest.period)?.end ?? frame.area.maxX
        if let block {
            let noiseFront = LiveBlock.front(in: frame, top: foot, bottom: bottom)
            graphics.block(noiseFront, depth: Self.depth, ink: context.quiet(inks.slate), stage: stage, edgeWidth: inks.edgeWidth)
            graphics.block(
                LiveBlock.front(in: frame, top: y(block, in: frame), bottom: foot),
                depth: Self.depth, ink: ink(of: strength), stage: stage, edgeWidth: inks.edgeWidth
            )
            end = noiseFront.maxX
        }

        // The tag of the signal is connected to the lid of the slab, and the tag of the noise to the flank of
        // the noise. Without a block, the newest column rises when its sample arrives, and the knots move
        // with it.
        let arrival = block == nil ? context.clock.arrival : 1
        func risen(_ y: CGFloat) -> CGFloat {
            bottom - (bottom - y) * arrival
        }
        let middle = (Self.depth.lowerBound + Self.depth.upperBound) / 2
        let name = switch strength {
        case .strong: "strong signal"
        case .moderate, nil: "signal"
        case .weak: "weak signal"
        }
        var tags = [(
            tag: Tag(title: Format.decibelMilliwatts(signal), detail: name, ink: ink(of: strength)),
            knot: stage.point(CGPoint(x: end - 1, y: risen(y(block ?? newestSignal, in: frame))), atDepth: middle)
        )]
        if let newestNoise {
            tags.append((
                Tag(title: Format.decibelMilliwatts(newestNoise), detail: "noise", ink: inks.slate),
                stage.point(CGPoint(x: end, y: risen((foot + bottom) / 2)), atDepth: middle)
            ))
        }
        graphics.tagColumn(tags, x: frame.tagsX, room: frame.tagsRoom, inks: inks)
    }

    private func reading(of column: LinkColumn, pins: [PlotPin]) -> GraphReading {
        var reading = GraphReading(title: Format.dayAndTime(column.period.upperBound))
        if let signal = column.row.signalDbm {
            reading.add("Signal", Format.decibelMilliwatts(signal), swatch: ink(of: column.row.signalStrength).body)
        } else {
            reading.notes.append("The Wi-Fi signal was not measured in this period.")
        }
        if let noise = column.row.noiseDbm {
            reading.add("Noise", Format.decibelMilliwatts(noise), swatch: context.inks.slate.body)
        }
        if let distance = column.row.signalToNoiseDecibels {
            reading.add("Above the noise", distance.formatted(.number.precision(.fractionLength(0))) + " dB")
        }
        if let rate = column.row.transmitRateMegabitsPerSecond {
            reading.add("Transmission rate", Format.megabitsPerSecond(rate))
        }
        reading.notes += PlotPin.descriptions(of: pins, during: column.period)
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
            valueTitle: "Signal in dBm",
            span: span,
            series: [series("Signal", \.signalDbm), series("Noise", \.noiseDbm)],
            valueText: { value in Format.decibelMilliwatts(value) }
        )
    }
}
