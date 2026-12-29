import SwiftUI

/// The routers on the route to a target, drawn as a staircase of blocks. The height of a block is the
/// latency.
struct RouteGraph: Graph {
    static let spec = GraphSpec(
        name: "Route",
        height: 240,
        usesTimeWindow: true
    )

    let targetIdentifier: String
    /// The selected hop, which the graph shares with the table of the page.
    @Binding var selection: Hop.ID?

    var id: String { "Route \(targetIdentifier)" }
    var title: String { "Route to \(TargetName(identifier: targetIdentifier).name)" }

    func load(from retro: Retro, window: TimeWindow) async throws -> HopsDocument {
        try await retro.hops(targetIdentifier: targetIdentifier, window)
    }

    func emptyReason(of document: HopsDocument) -> String? {
        if document.hops.isEmpty, document.destinationHopNumber == 1 {
            return "This Mac reaches the target directly, without any routers along the path."
        }
        // For a time window without measurements, deriba returns the known routers without statistics.
        let statistics = document.hops.map(\.statistics) + [document.target.statistics]
        if document.hops.isEmpty || statistics.allSatisfy({ statistics in statistics.pingCount == 0 }) {
            return "The recorder did not measure the routers along the path to this target in this time window."
        }
        return nil
    }

    func caption(of document: HopsDocument) -> String {
        let reading = RouteReading(document)
        let answering = document.hops.count(where: \.answered)
        var sentences: [String] = []
        switch (answering, document.hops.count) {
        case (1, 1): sentences.append("The only router along the path responded.")
        case let (some, all) where some == all: sentences.append("All \(all) routers along the path responded.")
        case let (some, all): sentences.append("\(some) of the \(Format.count(all, "router", "routers")) along the path responded.")
        }
        let namesLossOfTarget = document.destinationHopNumber == nil || document.hasUnknownLossStart
        if namesLossOfTarget {
            let loss = document.target.statistics.lossPercent
            sentences.append(loss.map { loss in "The target lost \(Format.percent(loss)) of the pings." } ?? "The target did not respond.")
        }
        if let largest = reading.largestStep, let added = largest.addedMilliseconds,
           let whole = reading.steps.last(where: { step in step.continuingMilliseconds != nil })?.continuingMilliseconds {
            sentences.append("The largest part of the round-trip time is added at \(largest.name) (\(Format.milliseconds(added)) of \(Format.milliseconds(whole))).")
        }
        if let first = reading.firstStepWithContinuingLoss {
            let loss = Format.percent(first.continuingLossPercent)
            if !first.isTarget {
                sentences.append("The packet loss of \(loss) begins at \(first.name) and continues to the target.")
            } else if !namesLossOfTarget {
                sentences.append("The packet loss of \(loss) begins at the target.")
            }
        } else if document.hasUnknownLossStart {
            sentences.append("Deriba could not locate the beginning of the packet loss, because the recorder did not measure one of the routers at this time.")
        } else {
            sentences.append("The recorder did not detect any packet loss that continues to the target.")
        }
        let changes = document.routeEntries.count { entry in entry.kind == .routeChanged }
        if changes > 0 {
            sentences.append("The route changed \(Format.times(changes)) in this time window.")
        }
        return sentences.joined(separator: " ")
    }
}

/// The values that the drawings of a route display.
///
/// Routers often respond to pings more slowly or less often than they forward packets. Latency or packet loss
/// at a hop therefore affects the route only if it continues at the later hops or at the target.
struct RouteReading: Sendable, Equatable {
    struct Step: Sendable, Equatable, Identifiable {
        /// Equals `HopsDocument.targetPosition` for the target.
        let hopNumber: Int
        let isTarget: Bool
        /// The latency at this hop that continues to the end of the route, or nil if the hop did not respond.
        var continuingMilliseconds: Double?
        /// The part of `continuingMilliseconds` that this hop adds.
        var addedMilliseconds: Double?
        /// The additional latency of the hop's own replies, which does not continue.
        var ownExcessMilliseconds: Double?
        /// The packet loss at this hop that continues to the end of the route.
        var continuingLossPercent: Double?

        var id: Int { hopNumber }
        var name: String { isTarget ? "the target" : "hop \(hopNumber)" }
    }

    let steps: [Step]
    /// The first step whose packet loss continues to the end of the route.
    let firstStepWithContinuingLoss: Step?

    /// The step that adds the most latency.
    var largestStep: Step? {
        steps
            .filter { step in (step.addedMilliseconds ?? 0) > 0 }
            .max { first, second in (first.addedMilliseconds ?? 0) < (second.addedMilliseconds ?? 0) }
    }

    /// The height of the tallest block, including `ownExcessMilliseconds`.
    var tallestMilliseconds: Double {
        steps.compactMap { step in
            step.continuingMilliseconds.map { level in level + (step.ownExcessMilliseconds ?? 0) }
        }.max() ?? 1
    }

    /// The upper end of the scale.
    var ceiling: Double {
        Nice.ceiling(max(tallestMilliseconds, 1))
    }

    init(_ document: HopsDocument) {
        var steps = document.hops.map { hop in
            var step = Step(hopNumber: hop.hopNumber, isTarget: false, continuingLossPercent: hop.continuingLossPercent)
            if let median = hop.statistics.medianMilliseconds, let level = hop.continuingMedianMilliseconds {
                step.continuingMilliseconds = level
                step.ownExcessMilliseconds = median - level
            }
            return step
        }
        // All latency and packet loss of the target counts as continuing, because the route ends there.
        let target = document.target.statistics
        steps.append(Step(
            hopNumber: document.targetPosition, isTarget: true,
            continuingMilliseconds: target.medianMilliseconds, continuingLossPercent: target.lossPercent
        ))
        // The level of the previous step that responded, from which `addedMilliseconds` is calculated.
        var levelBefore = 0.0
        for index in steps.indices {
            if let level = steps[index].continuingMilliseconds {
                steps[index].addedMilliseconds = level - levelBefore
                levelBefore = level
            }
        }
        self.steps = steps
        // `lossStartsAtHopNumber` is nil if the hop number of the target is unknown.
        let losesPingsAtTarget = target.losesPings && !document.hasUnknownLossStart
        let firstHopNumber = document.lossStartsAtHopNumber ?? (losesPingsAtTarget ? document.targetPosition : nil)
        firstStepWithContinuingLoss = steps.first { step in step.hopNumber == firstHopNumber }
    }
}

// MARK: The drawing

extension RouteGraph {
    func drawing(of document: HopsDocument, context: GraphContext) -> some View {
        RouteDrawing(document: document, selection: $selection, context: context)
    }
}

/// Selects the 3D or the 2D drawing of a route, and contains the texts and colors that both share.
struct RouteDrawing: View {
    let document: HopsDocument
    @Binding var selection: Hop.ID?
    let context: GraphContext
    /// The upper end of the scale of a live graph (`RouteReading.liveCeiling`). It is nil in the graph of a
    /// time window.
    var liveCeiling: Double?

    var body: some View {
        if context.style.isFlat {
            FlatRouteDrawing(route: self)
        } else {
            SolidRouteDrawing(route: self)
        }
    }

    /// Peach from the first hop whose packet loss continues, and lagoon before it.
    func ink(of step: RouteReading.Step, in reading: RouteReading) -> Ink {
        let firstWithLoss = reading.firstStepWithContinuingLoss?.hopNumber
        return firstWithLoss.map { first in step.hopNumber >= first } == true ? context.inks.peach : context.inks.lagoon
    }

    /// Selects the hops whose numbers are displayed, each centered below its block.
    ///
    /// If the widest number and `gap` fit into `pitch`, all hops have a number. Otherwise, the numbers of
    /// `favored` are placed first, in their order. The multiples of k follow, where the widest number and the
    /// gap fit into k times `pitch`. Numbers that would be closer than `gap` to one of the placed numbers are
    /// omitted.
    static func numberedHops(
        _ hopNumbers: [Int], middles: [CGFloat], widths: [CGFloat]? = nil, pitch: CGFloat, favored: [Int]
    ) -> Set<Int> {
        let gap: CGFloat = 4
        let widths = widths ?? numberWidths(of: hopNumbers)
        let widest = widths.max() ?? 0
        guard pitch < widest + gap else {
            return Set(hopNumbers)
        }
        let every = Int(((widest + gap) / pitch).rounded(.up))
        var numbered: Set<Int> = []
        var spans: [ClosedRange<CGFloat>] = []
        for number in favored + hopNumbers.filter({ number in number.isMultiple(of: every) }) {
            guard !numbered.contains(number), let index = hopNumbers.firstIndex(of: number) else {
                continue
            }
            let span = (middles[index] - widths[index] / 2)...(middles[index] + widths[index] / 2)
            let isClear = spans.allSatisfy { other in
                span.lowerBound >= other.upperBound + gap || span.upperBound <= other.lowerBound - gap
            }
            if isClear {
                numbered.insert(number)
                spans.append(span)
            }
        }
        return numbered
    }

    /// The widths of the hop numbers in the font of `GraphicsContext.label`.
    static func numberWidths(of hopNumbers: [Int]) -> [CGFloat] {
        hopNumbers.map { number in GraphText.width(of: String(number), weight: .semibold) }
    }

    /// The tags at the end of the route, with the latency and the packet loss there. If only the first router
    /// responded, the tag of the largest step already contains this latency, so it is not repeated.
    func endTags(of reading: RouteReading) -> [Tag] {
        guard let last = reading.steps.last(where: { step in step.continuingMilliseconds != nil }),
              let level = last.continuingMilliseconds else {
            return []
        }
        var tags: [Tag] = []
        let latency = Format.milliseconds(level)
        if last.isTarget || last != reading.largestStep || latency != Format.milliseconds(last.addedMilliseconds) {
            tags.append(Tag(
                title: latency,
                detail: last.isTarget ? "at the target" : "at hop \(last.hopNumber)",
                ink: ink(of: last, in: reading)
            ))
        }
        if let first = reading.firstStepWithContinuingLoss {
            tags.append(Tag(
                title: "\(Format.percent(first.continuingLossPercent)) lost",
                detail: first.isTarget ? "at the target" : "from \(first.name)",
                ink: context.inks.peach
            ))
        }
        return tags
    }

    func reading(of step: RouteReading.Step) -> GraphReading {
        let number = document.numberText(ofHop: step.hopNumber)
        var reading = GraphReading(title: "\(step.isTarget ? "Target" : "Router") at Hop \(number)")
        let statistics: PingStatistics?
        if step.isTarget {
            reading.add("Host", document.target.host)
            statistics = document.target.statistics
        } else {
            let hop = document.hops.first { hop in hop.hopNumber == step.hopNumber }
            guard let hop, hop.answered else {
                reading.notes.append("The router at this hop did not respond.")
                return reading
            }
            reading.add("IP address", hop.addresses.joined(separator: ", "))
            if let domain = hop.domain {
                reading.add("Domain", domain)
            }
            statistics = hop.statistics
        }
        let inks = context.inks
        let isLossy = (step.continuingLossPercent ?? 0) >= PingStatistics.smallestLossPercent
        reading.add("Median", Format.milliseconds(statistics?.medianMilliseconds))
        if let added = step.addedMilliseconds {
            reading.add("Added at this hop", Format.milliseconds(added), swatch: (isLossy ? inks.peach : inks.lagoon).body)
        }
        if let excess = step.ownExcessMilliseconds, excess >= 0.05 {
            reading.add("Extra time of its own replies", "+" + Format.milliseconds(excess), swatch: (context.style.isFlat ? inks.slate : inks.slate.quiet).body)
        }
        reading.add("Packet loss", Format.percent(statistics?.lossPercent))
        if isLossy {
            reading.add("Continues to target", Format.percent(step.continuingLossPercent), swatch: inks.peach.body)
        }
        return reading
    }
}
