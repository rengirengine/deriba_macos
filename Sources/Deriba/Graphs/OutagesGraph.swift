import SwiftUI

/// Shows the outages and the periods of packet loss in the time window.
struct OutagesGraph: Graph {
    static let spec = GraphSpec(
        name: "Outages",
        height: 132,
        usesTimeWindow: true
    )

    /// The incident that is selected on the page, shared with the table of incidents.
    @Binding var selection: Incident.ID?

    func load(from retro: Retro, window: TimeWindow) async throws -> OutagesDocument {
        try await retro.outages(window)
    }

    func emptyReason(of document: OutagesDocument) -> String? {
        document.measuredSeconds > 0 ? nil : "The recorder did not measure any targets on the internet in this time window."
    }

    func caption(of document: OutagesDocument) -> String {
        let measured = Format.duration(seconds: document.measuredSeconds)
        if document.incidents.isEmpty {
            return "The recorder measured your connection for \(measured) and did not detect any outages or periods of packet loss."
        }
        var parts: [String] = []
        if document.outageCount > 0 {
            parts.append(Format.count(document.outageCount, "outage", "outages"))
        }
        if document.packetLossCount > 0 {
            parts.append(Format.count(document.packetLossCount, "period of packet loss", "periods of packet loss"))
        }
        if document.notConnectedCount > 0 {
            parts.append(Format.count(document.notConnectedCount, "period without a network connection", "periods without a network connection"))
        }
        let otherCount = document.incidents.count - document.outageCount - document.packetLossCount - document.notConnectedCount
        if otherCount > 0 {
            parts.append(Format.count(otherCount, "other incident", "other incidents"))
        }
        var sentences = ["During \(measured) of measurements, the recorder detected \(Format.list(parts))."]
        if document.downSeconds > 0 {
            sentences.append("Your internet connection was interrupted for \(Format.duration(seconds: document.downSeconds)) in total.")
        }
        if document.incidents.contains(where: \.isOngoing) {
            sentences.append("The latest incident has not ended yet.")
        }
        return sentences.joined(separator: " ")
    }
}

// MARK: The drawing

extension OutagesGraph {
    func drawing(of document: OutagesDocument, context: GraphContext) -> some View {
        OutagesDrawing(document: document, selection: $selection, context: context)
    }
}

/// Draws the time window as a horizontal bar, called the beam. The bar is pale while the connection was
/// working. During an incident, its height depends on the kind of incident (`height(of:in:)`). Its color is
/// coral for an outage, peach for packet loss and brass for a period without a network or another incident.
/// The selected incident moves to the front in 3D and becomes taller in 2D.
struct OutagesDrawing: View {
    let document: OutagesDocument
    @Binding var selection: Incident.ID?
    let context: GraphContext
    @State private var plotSize = CGSize(width: 800, height: 100)

    /// A section of the beam: an incident, or the time between two incidents.
    private struct Part {
        let start: CGFloat
        let end: CGFloat
        let incident: Incident?
    }

    private static let beamHeight: CGFloat = 30
    private static let depth: CGFloat = 16
    /// How far the selected incident moves to the front.
    private static let slide: CGFloat = 8
    /// The minimum width of an incident, so that short incidents remain visible.
    private static let narrowestWidth: CGFloat = 5
    /// The distance beside an incident within which the pointer still selects it.
    private static let reach: CGFloat = 4
    /// The y-coordinate of the labels above the beam.
    private static let tagsY: CGFloat = 3

    var body: some View {
        let incidents = document.incidents.sorted { first, second in first.start < second.start }
        let span = document.windowStart...max(document.windowEnd, document.windowStart.addingTimeInterval(1))
        // `bladeRise` keeps the playhead marker below the labels.
        let margins = PlotMargins(
            leading: 12, trailing: 28, depth: Self.depth,
            step: PlotMargins.Step(depth: Self.slide, drop: 0),
            bladeRise: Self.beamHeight - context.depth(Self.depth) * Stage.lean.height + 8
        )
        Jolt(selection, animates: !context.reducesMotion) { selected, shown in
            TimePlot(
                context: context,
                span: span,
                stops: Self.stops(of: incidents, in: PlotFrame(size: plotSize, margins: margins.fitting(context.style), span: span)),
                stopsTitle: "Incidents",
                margins: margins,
                tagAreas: { frame in
                    placedTags(of: Self.parts(of: incidents, frame: frame), selected: selected, shown: shown, frame: frame, stage: context.finishedStage)
                        .map { placed in CGRect(origin: placed.origin, size: placed.tag.size) }
                },
                reading: { index in context.style.isTile ? tileReading(of: incidents[index]) : reading(of: incidents[index]) },
                gapNote: nil,
                activate: { index in selection = incidents[index].id },
                restReading: totals,
                onResize: { size in plotSize = size },
                marks: { graphics, frame in
                    draw(incidents, selected: selected, shown: shown, in: &graphics, frame: frame)
                }
            )
        }
    }

    /// The periods in which the pointer and the arrow keys select an incident. They correspond to the drawn
    /// sections, because a short incident is drawn wider than its period and can be shifted to the right by
    /// an earlier one.
    static func stops(of incidents: [Incident], in frame: PlotFrame) -> [ClosedRange<Date>] {
        let marks = parts(of: incidents, frame: frame).filter { part in part.incident != nil }
        return marks.indices.map { index in
            let mark = marks[index]
            let earlier = index > 0 ? (marks[index - 1].end + mark.start) / 2 : frame.area.minX
            let later = index + 1 < marks.count ? (mark.end + marks[index + 1].start) / 2 : frame.area.maxX
            let start = frame.moment(atX: max(mark.start - reach, earlier))
            return start...max(frame.moment(atX: min(mark.end + reach, later)), start)
        }
    }

    /// A summary of the time window for a tile, which has space for three numbers. The time without a network
    /// replaces the packet loss if none occurred, and otherwise the duration of the interruptions.
    private var totals: GraphReading {
        var totals = GraphReading(title: "Time window")
        totals.add("Outages", String(document.outageCount), swatch: context.inks.coral.body)
        let secondsWithoutNetwork = document.incidents.filter { incident in incident.kind == .notConnected }.map(\.durationSeconds).reduce(0, +)
        let hadPacketLoss = document.packetLossCount > 0
        if secondsWithoutNetwork == 0 || !hadPacketLoss {
            totals.add("Interruption", document.downSeconds > 0 ? Format.shortDuration(seconds: document.downSeconds) : "None")
        }
        if secondsWithoutNetwork > 0 {
            totals.add("No network", Format.shortDuration(seconds: secondsWithoutNetwork), swatch: context.inks.brass.body)
        }
        if secondsWithoutNetwork == 0 || hadPacketLoss {
            totals.add("Packet loss", String(document.packetLossCount), swatch: context.inks.peach.body)
        }
        return totals
    }

    private func ink(of incident: Incident) -> Ink {
        switch incident.kind {
        case .outage: context.inks.coral
        case .packetLoss: context.inks.peach
        case .notConnected, .other: context.inks.brass
        }
    }

    /// Such as "4 min", or "4 min so far" for an incident that has not ended.
    private func duration(of incident: Incident) -> String {
        Format.duration(seconds: incident.durationSeconds) + (incident.isOngoing ? " so far" : "")
    }

    /// In a tile, the height is the height of the plot divided by the golden ratio.
    private func beamHeight(in frame: PlotFrame) -> CGFloat {
        context.style.isTile ? ((frame.floorY - frame.area.minY) / .goldenRatio).rounded() : Self.beamHeight
    }

    /// The height of the beam during an incident. In 3D, outages and periods without a network almost reach
    /// the floor. In 2D, such a low section would be barely visible, so the most severe incidents are the
    /// tallest instead. The heights distinguish the kinds of incidents without relying on color.
    private func height(of incident: Incident, in frame: PlotFrame) -> CGFloat {
        let beamHeight = beamHeight(in: frame)
        guard !context.style.isFlat else {
            return switch incident.kind {
            case .outage: beamHeight
            case .packetLoss: beamHeight * 0.65
            case .notConnected, .other: beamHeight * 0.35
            }
        }
        return switch incident.kind {
        case .outage, .notConnected: 5
        case .packetLoss: beamHeight * (1 - 0.6 * min(max((incident.lossPercent ?? 50) / 100, 0.15), 1))
        case .other: beamHeight - 5
        }
    }

    /// The additional height of the selected incident in 2D, where it cannot move to the front.
    private func rise(of incident: Incident, selected: Incident.ID?, shown: Double, in frame: PlotFrame) -> CGFloat {
        context.style == .flat && incident.id == selected ? (Self.beamHeight + 7 - height(of: incident, in: frame)) * shown : 0
    }

    /// The sections of the beam from left to right.
    private static func parts(of incidents: [Incident], frame: PlotFrame) -> [Part] {
        var parts: [Part] = []
        var x = frame.area.minX
        for incident in incidents {
            var start = min(max(frame.x(incident.start), x), frame.area.maxX)
            var end = min(max(frame.x(incident.end), start), frame.area.maxX)
            if end - start < Self.narrowestWidth {
                let middle = min(max((start + end) / 2, x + Self.narrowestWidth / 2), frame.area.maxX - Self.narrowestWidth / 2)
                start = middle - Self.narrowestWidth / 2
                end = middle + Self.narrowestWidth / 2
            }
            if start > x + 0.5 {
                parts.append(Part(start: x, end: start, incident: nil))
            }
            parts.append(Part(start: max(start, x), end: end, incident: incident))
            x = end
        }
        if frame.area.maxX > x + 0.5 {
            parts.append(Part(start: x, end: frame.area.maxX, incident: nil))
        }
        return parts
    }

    private func draw(
        _ incidents: [Incident],
        selected: Incident.ID?,
        shown: Double,
        in graphics: inout GraphicsContext,
        frame: PlotFrame
    ) {
        let inks = context.inks
        let stage = context.stage
        let parts = Self.parts(of: incidents, frame: frame)
        graphics.floor(
            from: frame.area.minX, to: frame.area.maxX, y: frame.floorY,
            depth: -Self.slide...frame.depth, thickness: 4, inks: inks, stage: stage
        )
        for part in parts {
            // The sections rise in the order of time (`Clay`).
            let grown = context.clock.entrance(ofPart: 0.7 * (part.start - frame.area.minX) / frame.area.width)
            guard grown > 0, part.end > part.start else {
                continue
            }
            let height = (part.incident.map { incident in
                height(of: incident, in: frame) + rise(of: incident, selected: selected, shown: shown, in: frame)
            } ?? beamHeight(in: frame)) * grown
            let isSelected = part.incident != nil && part.incident?.id == selected
            let slide = isSelected ? Self.slide * shown : 0
            for side in frame.standing(from: part.start, to: part.end) {
                graphics.slab(
                    [[SlabColumn(
                        start: side.start, end: side.end, top: frame.floorY - height, bottom: frame.floorY,
                        narrowest: part.end - part.start
                    )]],
                    depth: -slide...(Self.depth - slide),
                    ink: part.incident.map(ink(of:)) ?? context.quiet(inks.lagoon),
                    stage: stage,
                    edgeWidth: context.slabEdgeWidth * (isSelected ? 2 : 1)
                )
            }
        }
        if context.clock.entranceHasEnded, !context.style.isTile {
            drawTags(of: parts, selected: selected, shown: shown, in: &graphics, frame: frame, stage: stage)
        }
    }

    /// Draws a label for each incident above the beam, with its duration and the location of the problem. A
    /// connecting line leads to the incident. If two labels would overlap, the later one is omitted, except
    /// for the label of the selected incident. The playhead label describes every incident.
    private func drawTags(
        of parts: [Part],
        selected: Incident.ID?,
        shown: Double,
        in graphics: inout GraphicsContext,
        frame: PlotFrame,
        stage: Stage
    ) {
        for placed in placedTags(of: parts, selected: selected, shown: shown, frame: frame, stage: stage) {
            graphics.tag(placed.tag, at: placed.origin, tied: .bottom, to: placed.knot, inks: context.inks)
        }
    }

    /// The labels above the beam. `knot` is the point on the incident at which the connecting line ends.
    private func placedTags(
        of parts: [Part],
        selected: Incident.ID?,
        shown: Double,
        frame: PlotFrame,
        stage: Stage
    ) -> [(tag: Tag, origin: CGPoint, knot: CGPoint)] {
        let end = frame.area.maxX + stage.shift(atDepth: Self.depth).width
        var placed: [(tag: Tag, origin: CGPoint, knot: CGPoint)] = []
        var taken: [ClosedRange<CGFloat>] = []
        let inOrder = parts.filter { part in part.incident?.id == selected } + parts.filter { part in part.incident?.id != selected }
        for part in inOrder {
            guard let incident = part.incident else {
                continue
            }
            let tag = Tag(title: duration(of: incident), detail: incident.placeOfProblem, ink: ink(of: incident))
            let width = tag.size.width
            let slide = incident.id == selected ? Self.slide * shown : 0
            let knot = stage.point(
                CGPoint(
                    x: (part.start + part.end) / 2,
                    y: frame.floorY - height(of: incident, in: frame) - rise(of: incident, selected: selected, shown: shown, in: frame)
                ),
                atDepth: Self.depth / 2 - slide
            )
            let x = max(min(knot.x - width / 2, end - width), frame.area.minX)
            let room = (x - 4)...(x + width + 4)
            guard !taken.contains(where: { other in other.overlaps(room) }) else {
                continue
            }
            taken.append(room)
            placed.append((tag: tag, origin: CGPoint(x: x, y: Self.tagsY), knot: knot))
        }
        return placed
    }

    /// Uses short texts, because a number has only a third of the width of a tile.
    private func tileReading(of incident: Incident) -> GraphReading {
        var reading = GraphReading(title: Format.period(incident.start, incident.end))
        reading.add(incident.kind.title, Format.shortDuration(seconds: incident.durationSeconds), swatch: ink(of: incident).body)
        if let loss = incident.lossPercent {
            reading.add("Packet loss", Format.percent(loss))
        }
        reading.add("Began", Format.time(incident.start))
        return reading
    }

    private func reading(of incident: Incident) -> GraphReading {
        var reading = GraphReading(title: Format.period(incident.start, incident.end))
        reading.add(incident.kind.title, duration(of: incident), swatch: ink(of: incident).body)
        if let place = incident.location.title {
            reading.add("Location of problem", place)
        } else {
            reading.notes.append(incident.summary)
        }
        if let loss = incident.lossPercent {
            reading.add("Packet loss", Format.percent(loss))
        }
        return reading
    }
}
