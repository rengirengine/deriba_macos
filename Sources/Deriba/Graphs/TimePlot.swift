import SwiftUI

/// The common layout of all graphs with a time axis: the axis, the event icons, the playhead marker, keyboard
/// control and VoiceOver. The graph draws its data in `marks`.
///
/// The playhead is the time that the user points at, and all graphs of a page share it. A stop is a period
/// with a reading, such as one row of the data. The arrow keys move the playhead from stop to stop, and the
/// pointer moves it freely. VoiceOver reads the stops as the values of an adjustable element.
struct TimePlot: View {
    let context: GraphContext
    let span: ClosedRange<Date>
    /// Sorted from oldest to newest, because `stopIndex(at:)` uses a binary search.
    let stops: [ClosedRange<Date>]
    /// The VoiceOver label of the stops, such as "Incidents".
    let stopsTitle: String
    var pins: [PlotPin] = []
    var margins = PlotMargins()
    /// The areas of the labels that the graph draws above its 3D shapes. The playhead label avoids them where
    /// possible. It always takes the labels of the newest values into account, so they are not included here.
    var tagAreas: ((PlotFrame) -> [CGRect])?
    /// The series for the VoiceOver audio graph.
    var chart: TimeChart?
    /// Returns the reading of the stop at an index.
    let reading: (Int) -> GraphReading?
    /// The text of the playhead label between two stops if no event occurred at that time. If it is nil, the
    /// label is hidden between stops.
    var gapNote: String? = "The connection was not measured in this period."
    /// The action for the Return key and for a click on a stop. If it is nil, both show the time window
    /// around the playhead (`Navigation.showMoment`).
    var activate: ((Int) -> Void)?
    /// Shown in a tile while the pointer is outside all tiles. If it is nil, the tile shows the reading of
    /// the newest stop.
    var restReading: GraphReading?
    /// The marks that change every second, drawn in a separate layer.
    var live: LiveMarks?
    /// Called with the size of the plot, for graphs whose stops depend on it.
    var onResize: ((CGSize) -> Void)?
    /// Draws the data of the graph. `Slice` calls it again for the region around the playhead marker, with a
    /// frame whose `cut` is set.
    let marks: (inout GraphicsContext, PlotFrame) -> Void

    @Environment(\.displayScale) private var displayScale
    @Environment(\.opensTile) private var opensTile
    @State private var pointer = PlotPointer()

    var body: some View {
        switch context.style {
        case .solid, .flat:
            plot
        case .tile:
            VStack(alignment: .leading, spacing: 0) {
                PlayheadReadout(plot: self, pointer: pointer)
                plot
            }
        case .row:
            GoldenColumns {
                PlayheadReadout(plot: self, pointer: pointer)
                    .padding(.top, TileReadout.titleHeight)
                plot
            }
        }
    }

    private var plot: some View {
        GeometryReader { geometry in
            let frame = PlotFrame(size: geometry.size, margins: margins.fitting(context.style), span: span, livePixel: context.isLive ? 1 / displayScale : nil)
            ZStack(alignment: .topLeading) {
                Opened(frame: frame, playhead: context.style.isFlat ? nil : context.playhead, content: Canvas { graphics, _ in
                    if context.style != .row(hasTimeAxis: false) {
                        drawTimeAxis(in: &graphics, frame: frame)
                    }
                    if !context.style.isTile {
                        drawPins(in: &graphics, frame: frame)
                    }
                    marks(&graphics, frame)
                })
                if let live, !context.style.isTile {
                    LiveLayer(marks: live, context: context) { state in
                        Canvas { graphics, _ in live.draw(&graphics, frame, state) }
                    }
                    LatestSampleForVoiceOver(marks: live, context: context)
                }
                if context.style.isFlat {
                    PlayheadLine(frame: frame, context: context, tagAreas: tagAreas?(frame) ?? []) { moment in
                        reading(at: moment)
                    }
                } else {
                    Slice(frame: frame, context: context, tagAreas: tagAreas?(frame) ?? [], live: live) { moment in
                        reading(at: moment)
                    } marks: { graphics, opened in
                        drawPins(in: &graphics, frame: opened)
                        marks(&graphics, opened)
                    }
                }
                StopsForVoiceOver(plot: self)
            }
            .preference(key: DrawnEventFigures.self, value: context.style.isTile ? [] : EventLegend.order(pinGroups(in: frame).map(\.figure)))
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                if case .active(let location) = phase {
                    follow(location, in: frame)
                } else {
                    pointer.isInside = false
                    context.playhead.leave()
                }
            }
            .pointerStyle(showsMoments ? .zoomIn : nil)
            // `Dashboard` handles a click on a tile.
            .gesture(TapGesture().onEnded {
                activateStopAtPlayhead()
            }, including: context.style.isTile ? .subviews : .all)
            // `onContinuousHover` sends no events while the mouse button is pressed. This gesture moves the
            // playhead during a drag.
            .simultaneousGesture(DragGesture(minimumDistance: 1).onChanged { drag in
                follow(drag.location, in: frame)
            })
            .onChange(of: geometry.size, initial: true) {
                onResize?(geometry.size)
            }
            .onChange(of: span) {
                if context.isLive {
                    context.playhead.pass(frame.moment(of: context.playhead))
                }
            }
        }
        // As with a macOS slider, the Tab key focuses the graph if Keyboard Navigation is turned on. A click
        // does not focus it.
        .focusable(interactions: .activate)
        .onMoveCommand { direction in
            switch direction {
            case .left: step(by: -1)
            case .right: step(by: 1)
            default: break
            }
        }
        .onKeyPress(.return) {
            activateStopAtPlayhead() ? .handled : .ignored
        }
        .onExitCommand {
            context.playhead.moment = nil
        }
    }

    /// Moves the playhead to the pointer, or removes it if the pointer is outside the plot area. In a live
    /// graph, the playhead stays at the pointer while the columns move to the left.
    private func follow(_ pointer: CGPoint, in frame: PlotFrame) {
        let isInside = (frame.area.minX...frame.area.maxX).contains(pointer.x) && (0...frame.size.height).contains(pointer.y)
        if self.pointer.isInside != isInside {
            self.pointer.isInside = isInside
        }
        if isInside {
            context.playhead.stand(
                at: frame.moment(atX: pointer.x),
                partOfLiveAxis: context.isLive ? (pointer.x - frame.area.minX) / frame.area.width : nil
            )
        } else {
            context.playhead.leave()
        }
    }

    // MARK: The stops

    /// Returns nil if the moment is between two stops.
    func stopIndex(at moment: Date) -> Int? {
        var low = 0
        var high = stops.count
        while low < high {
            let middle = (low + high) / 2
            if stops[middle].upperBound < moment {
                low = middle + 1
            } else {
                high = middle
            }
        }
        guard low < stops.count, stops[low].lowerBound <= moment else {
            return nil
        }
        return low
    }

    /// The content of the playhead label: the reading of the stop, or the events that occurred between two
    /// stops.
    func reading(at moment: Date) -> GraphReading? {
        if let index = stopIndex(at: moment) {
            return reading(index)
        }
        guard let gapNote else {
            return nil
        }
        let events = PlotPin.descriptions(of: pins, during: moment...moment)
        return GraphReading(title: context.title(of: moment), notes: events.isEmpty ? [gapNote] : events)
    }

    /// Moves the playhead to the next or previous stop. Without a playhead, it starts at the newest stop. A
    /// step past the newest stop of a live graph removes the playhead.
    ///
    /// In a live graph, a playhead that was set with the keyboard moves to the left together with its stop.
    func step(by delta: Int) {
        guard let last = stops.indices.last else {
            return
        }
        var target = last
        if let moment = context.playhead.moment {
            if let index = stopIndex(at: moment) {
                if context.isLive && index + delta > last {
                    context.playhead.moment = nil
                    return
                }
                target = min(max(index + delta, 0), last)
            } else if delta > 0 {
                target = stops.firstIndex { stop in stop.lowerBound > moment } ?? last
            } else {
                target = stops.lastIndex { stop in stop.upperBound < moment } ?? 0
            }
        }
        let stop = stops[target]
        context.playhead.moment = stop.lowerBound.addingTimeInterval(stop.upperBound.timeIntervalSince(stop.lowerBound) / 2)
    }

    @discardableResult
    func activateStopAtPlayhead() -> Bool {
        if let opensTile {
            opensTile.action()
            return true
        }
        guard let moment = context.playhead.moment else {
            return false
        }
        if showsMoments {
            context.navigation.showMoment(moment)
            return true
        }
        guard let activate, let index = stopIndex(at: moment) else {
            return false
        }
        activate(index)
        return true
    }

    /// Whether a click shows the time window around the playhead (`Navigation.showMoment`).
    private var showsMoments: Bool {
        activate == nil && opensTile == nil && !context.isLive && !context.style.isTile && context.navigation.canShowMoment
    }

    // MARK: Time axis and events

    private func drawTimeAxis(in graphics: inout GraphicsContext, frame: PlotFrame) {
        let color = context.inks.label
        for tick in TimeTicks.ticks(in: frame) {
            graphics.notch(
                from: CGPoint(x: tick.x, y: frame.area.maxY + 2),
                to: CGPoint(x: tick.x, y: frame.area.maxY + 5),
                color: color
            )
            graphics.label(tick.text, at: CGPoint(x: tick.labelX, y: frame.area.maxY + 7), anchor: .top, color: color)
        }
    }

    /// Combines events whose icons would overlap (`PlotPinGroup`).
    private func pinGroups(in frame: PlotFrame) -> [PlotPinGroup] {
        let shift = context.stage.shift(atDepth: frame.depth).width
        let members = pins
            .filter { pin in pin.period.overlaps(span) }
            .map { pin in
                PlotPinGroup.Member(
                    pin: pin,
                    start: frame.x(max(pin.period.lowerBound, span.lowerBound)) + shift,
                    end: frame.x(min(pin.period.upperBound, span.upperBound)) + shift
                )
            }
            .sorted { first, second in first.middle < second.middle }
        return PlotPinGroup.groups(of: members) { figure in
            let reach = figure.eventReach(edge: context.inks.edgeWidth)
            return reach.upperBound - reach.lowerBound
        }
    }

    /// Draws an icon above the stage for each event or group of events. A connecting line leads from the icon
    /// to the time of the event at the back edge of the floor. Events with a duration have two lines, to
    /// their start and to their end. Call this before `marks`, so that the 3D shapes cover the lines.
    ///
    /// During the entrance animation, the icons rise from the floor. When new measurements arrive, they swing
    /// sideways (`Clay`).
    private func drawPins(in graphics: inout GraphicsContext, frame: PlotFrame) {
        let inks = context.inks
        let stage = context.stage
        let floorY = frame.floorY + stage.shift(atDepth: frame.depth).height
        let sway = 2 * CGFloat(Clay.swing(at: context.clock.arrivingSeconds))
        let groups = pinGroups(in: frame)
        let textWidths = groups.map { group in
            group.text.map { text in PlotPinGroup.textDistance + GraphText.width(of: text, weight: .semibold) } ?? 0
        }
        // The upper limit of `room` keeps the icons clear of the newest column, where the connecting lines of
        // the newest-value labels begin. Subtracting half of the text width centers the icon and its number
        // above the events.
        let xs = PlotPin.figureXs(
            asked: zip(groups, textWidths).map { group, textWidth in group.middle - textWidth / 2 },
            reaches: zip(groups, textWidths).map { group, textWidth in
                let reach = group.figure.eventReach(edge: inks.edgeWidth)
                return reach.lowerBound...(reach.upperBound + textWidth)
            },
            room: frame.area.minX...(frame.area.maxX - 4)
        )
        for (index, (group, x)) in zip(groups, xs).enumerated() {
            let figure = group.figure
            let risen = context.clock.entrance(ofPart: 0.7 * frame.part(of: group.members[0].pin.period.lowerBound))
            // Every icon extends less than 20 points to each side of its connecting line.
            guard risen > 0, graphics.shows(min(group.start, x) - 20...max(group.end, x + textWidths[index]) + 20) else {
                continue
            }
            let base = CGPoint(x: x + sway, y: floorY + (frame.area.minY - PlotFrame.pinsDistance - floorY) * risen)
            for foot in group.end - group.start >= 2 ? [group.start, group.end] : [(group.start + group.end) / 2] {
                graphics.stroke(
                    PlotPin.string(from: CGPoint(x: foot, y: floorY), to: base),
                    with: .color(inks.slate.line), style: GraphicsContext.edge(inks.edgeWidth)
                )
            }
            // The connecting line ends at the middle of the icon's depth.
            graphics.figure(
                figure, on: stage.point(base, atDepth: -figure.middleDepth), ink: inks.slate, inks: inks, stage: stage
            )
            if let text = group.text {
                let end = figure.eventReach(edge: inks.edgeWidth).upperBound
                graphics.label(
                    text, at: CGPoint(x: base.x + end + PlotPinGroup.textDistance, y: base.y - PlotPinGroup.textHeight),
                    anchor: .leading, color: inks.slate.line, weight: .semibold
                )
            }
        }
    }
}

/// An observable object, so that only `PlayheadReadout` is updated when the pointer enters or leaves the
/// plot. The marks are not drawn again.
@MainActor
@Observable
private final class PlotPointer {
    var isInside = false
}

/// The numbers of a tile. This separate view reads the playhead, so the marks are not drawn again when the
/// playhead moves.
///
/// The tile under the pointer updates while the pointer moves. The other tiles update when the pointer rests
/// (`Playhead.restingMoment`).
private struct PlayheadReadout: View {
    let plot: TimePlot
    let pointer: PlotPointer

    var body: some View {
        let playhead = plot.context.playhead
        TileReadout(reading: (pointer.isInside ? playhead.readMoment : playhead.restingMoment).map(at) ?? atRest)
    }

    private func at(_ moment: Date) -> GraphReading? {
        plot.reading(at: moment) ?? GraphReading(title: "", notes: ["Deriba did not detect an outage or packet loss at this time."])
    }

    private var atRest: GraphReading? {
        plot.restReading ?? plot.stops.indices.last.flatMap(plot.reading)
    }
}

/// Exposes the stops to VoiceOver as one adjustable element, without drawing anything. This separate view
/// reads the playhead, so the marks are not drawn again when the playhead moves.
private struct StopsForVoiceOver: View {
    let plot: TimePlot
    /// The sentence of the stop that the playhead reached last. VoiceOver announces every change of the
    /// value. In a live graph, it therefore keeps this sentence while the newest column still changes.
    @State private var reached: (moment: Date, sentence: String)?

    var body: some View {
        Color.clear
            .accessibilityElement()
            .accessibilityLabel(plot.stopsTitle)
            .accessibilityValue(value)
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: plot.step(by: 1)
                case .decrement: plot.step(by: -1)
                @unknown default: break
                }
            }
            .accessibilityAction {
                plot.activateStopAtPlayhead()
            }
            .timeChart(plot.chart)
            .onChange(of: plot.context.playhead.moment, initial: true) { _, moment in
                reached = moment.flatMap { moment in sentence(at: moment).map { sentence in (moment, sentence) } }
            }
    }

    private func sentence(at moment: Date) -> String? {
        plot.stopIndex(at: moment).flatMap(plot.reading)?.sentence
    }

    private var value: String {
        // While a live graph is recording, its columns move past the pointer and the reading changes every
        // second. VoiceOver would announce each change.
        let context = plot.context
        let isPassed = context.isLive && context.isRecording && context.playhead.partOfLiveAxis != nil
        if !isPassed, let moment = context.playhead.moment, let sentence = sentence(at: moment) {
            return context.isLive && reached?.moment == moment ? reached?.sentence ?? sentence : sentence
        }
        // The number of stops in a live graph changes every second, and VoiceOver would announce each change.
        return plot.context.isLive ? "None is selected." : "\(plot.stops.count) in this time window. None is selected."
    }
}

/// The space around the plot area of a time graph, and the dimensions of its 3D stage, in points.
struct PlotMargins {
    /// The width for the value axis (`Ruler.gutter`).
    var leading: CGFloat = 62
    /// The width for the labels of the newest values (`tagGutter`). The back of the stage extends into it.
    var trailing: CGFloat = 116
    var depth: CGFloat = 24
    /// The height for the event icons above the area.
    var pinLane = PlotFrame.pinLaneHeight
    /// The height for the labels of the time axis below the area.
    var timeAxisHeight = PlotFrame.timeAxisHeight
    /// The height for shapes below the floor, such as the front of `step`.
    var foot: CGFloat = 4
    /// The step in front of the floor. The playhead marker extends over it.
    var step = Step(depth: 0, drop: 0)
    /// The height of the playhead marker above the floor, or nil for a marker that reaches the top of the
    /// stage. The Outages graph limits the height, because its labels are above its 3D shapes and the marker
    /// must not cross them.
    var bladeRise: CGFloat?

    /// A strip in front of the floor on which a graph draws further 3D shapes, such as the packet loss of the
    /// Smoke graph.
    struct Step {
        /// How far the step extends in front of the stage.
        let depth: CGFloat
        /// The distance of the step below the floor.
        let drop: CGFloat
        /// Whether the shapes on the step are as tall as those on the floor. The gap for the playhead marker
        /// is then wider, because these shapes would otherwise cover the marker.
        var isTall = false
    }
}

extension PlotMargins {
    /// The margins for a graph style. A tile has no value axis, labels or event icons, so its plot uses the
    /// full width.
    func fitting(_ style: GraphStyle) -> PlotMargins {
        guard style.isFlat else {
            return self
        }
        var margins = self
        margins.depth = 0
        margins.step = Step(depth: 0, drop: step.drop)
        if style.isTile {
            margins.leading = 1
            margins.trailing = 1
            margins.pinLane = 2
            margins.timeAxisHeight = style == .row(hasTimeAxis: false) ? 2 : PlotFrame.timeAxisHeight
        }
        return margins
    }

    /// The trailing margin for labels as wide as a label with the given texts.
    static func tagGutter(title: String, detail: String, depth: CGFloat) -> CGFloat {
        depth * Stage.lean.width + LiveBlock.room + PlotFrame.stringLength + Tag.width(title: title, detail: detail) + 2
    }
}

/// One column of the Signal and Traffic graphs.
struct LinkColumn {
    let period: ClosedRange<Date>
    let row: LinkRow

    static func columns(of history: LinkHistory) -> [LinkColumn] {
        history.rows.map { row in
            LinkColumn(period: row.end.addingTimeInterval(-history.resolutionSeconds)...row.end, row: row)
        }
    }
}

/// The marks for the current second at the right end of a time graph: one or two blocks with their labels.
///
/// They change every second with an animation. A separate layer avoids drawing the finished columns again in
/// each frame of this animation.
struct LiveMarks {
    /// The state in one frame of the animation.
    struct State {
        /// The latest sample, or nil while the recorder is not measuring.
        let now: LinkSample?
        /// The animated values of the blocks, or nil without blocks. With Reduce Motion, the sample is shown
        /// only as a number, because a block that changes every second would be an animation.
        let settled: (first: Double, second: Double)?
    }

    let link: LiveLink
    /// The end of the newest column. The marks begin there.
    let newestEnd: Date
    /// The value at which the animation of a new block starts.
    let rest: Double
    /// The values of the two blocks. A graph with one block returns the same value twice.
    let values: (LinkSample) -> (first: Double, second: Double)?
    let draw: (inout GraphicsContext, PlotFrame, State) -> Void
    /// The VoiceOver text of a sample.
    let description: (LinkSample) -> String?

    /// Whether the marks can be visible in this part of the drawing.
    func reach(into window: CGRect, of frame: PlotFrame) -> Bool {
        window.maxX > frame.x(newestEnd) - 4
    }
}

/// The VoiceOver element for the latest sample, because VoiceOver cannot read the content of a canvas.
private struct LatestSampleForVoiceOver: View {
    let marks: LiveMarks
    let context: GraphContext

    var body: some View {
        if context.isRecording, let description = marks.link.latest.flatMap(marks.description) {
            Color.clear
                .allowsHitTesting(false)
                .accessibilityElement()
                .accessibilityLabel("Now")
                .accessibilityValue(description)
                // Prevents VoiceOver from announcing every change.
                .accessibilityAddTraits(.updatesFrequently)
        }
    }
}

/// Passes the latest sample and the animated values of the blocks to its content.
struct LiveLayer<Content: View>: View {
    let marks: LiveMarks
    let context: GraphContext
    @ViewBuilder let content: (LiveMarks.State) -> Content

    var body: some View {
        let now = context.isRecording ? marks.link.latest : nil
        let blocks = context.reducesMotion ? nil : now.flatMap(marks.values)
        Settling(first: blocks?.first ?? marks.rest, second: blocks?.second ?? marks.rest) { first, second in
            content(LiveMarks.State(now: now, settled: blocks == nil ? nil : (first, second)))
        }
        .animation(context.clay, value: blocks.map { blocks in [blocks.first, blocks.second] })
    }
}

/// The block for the current second, to the right of the newest column. `deriba link --follow` reports its
/// value every second, and each change is animated (`Clay`).
enum LiveBlock {
    static let gap: CGFloat = 4
    static let width: CGFloat = 8
    /// The width that the block needs to the right of the area.
    static let room = gap + width + 2

    static func front(in frame: PlotFrame, top: CGFloat, bottom: CGFloat) -> CGRect {
        CGRect(x: frame.area.maxX + gap, y: min(top, bottom - 1), width: width, height: max(bottom - top, 1))
    }
}

extension MarkKind {
    /// The icon of the event above a time graph.
    var figure: Figure {
        switch self {
        case .asleep: .moon
        case .daemonNotRunning: .pause
        case .daemonStarted: .play
        case .networkChanged: .world
        case .vpnConnected: .lock(isOpen: false)
        case .vpnDisconnected: .lock(isOpen: true)
        case .wifiRoamed, .wifiChannelChanged: .waves
        case .repair: .wrench
        case .loadTest: .gauge
        case .note: .pushpin
        case .other: .dot
        }
    }
}

extension Figure {
    /// The name of the event in the legend (`EventLegend`), or nil for a figure that is not an event icon.
    var eventWord: String? {
        switch self {
        case .moon: "Asleep"
        case .pause: "Recording stopped"
        case .play: "Recording started"
        case .world: "Network changed"
        case .lock(let isOpen): isOpen ? "VPN disconnected" : "VPN connected"
        case .waves: "Wi-Fi changed"
        case .wrench: "Repair by Deriba"
        case .gauge: "Load test"
        case .pushpin: "Note"
        case .dot: "Other event"
        default: nil
        }
    }

    /// The left and right end of an event icon relative to its connecting line, in points at scale 1.
    /// The range includes the visible side of the icon and its outline. The line ends at the middle of the
    /// icon's depth.
    func eventReach(edge: CGFloat) -> ClosedRange<CGFloat> {
        let front: ClosedRange<CGFloat>
        let depth: CGFloat
        switch self {
        case .moon: (front, depth) = (-7...4.9, 3)
        case .pause: (front, depth) = (-5...5, 4)
        case .play: (front, depth) = (-4.5...6, 4)
        case .lock(let isOpen): (front, depth) = (isOpen ? -8...8.5 : -5.5...5.5, 4)
        case .gauge: (front, depth) = (-7.5...7.5, 4)
        case .pushpin: (front, depth) = (-1...10.7, 3.5)
        case .dot: (front, depth) = (-4.5...4.5, 0)
        case .waves: (front, depth) = (-7.5...7.5, 3)
        case .world: (front, depth) = (-6.5...6.5, 0)
        default: (front, depth) = ((-size.width / 2)...(size.width / 2), middleDepth * 2)
        }
        let lean = Stage.lean.width
        let left = front.lowerBound - lean * middleDepth - edge / 2
        let right = front.upperBound + lean * (depth - middleDepth) + edge / 2
        return left...right
    }
}
