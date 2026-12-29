import SwiftUI

/// The Smoke graph of incoming pings (`LiveRows`) for a host or a router.
///
/// When a new column arrives, the whole drawing moves to the left by one column. Unlike in the graphs of
/// stored measurements, the new column does not rise and the event figures do not move.
///
/// While the pointer is on the graph, the vertical marker remains under it, and the chip describes the column
/// that has moved there (`Playhead.partOfLiveAxis`).
struct LiveSmokeGraph: View {
    /// The name of the host or of the router.
    let title: String
    let series: SeriesDocument
    /// Whether more pings will follow.
    let isMeasuring: Bool

    /// The previous result of `SmokeColumn.liveCeiling`.
    @State private var lastCeiling: Double?
    /// The previous result of `SmokeColumn.livePingCount`.
    @State private var lastPingCount: Int?

    var body: some View {
        let columns = SmokeColumn.columns(of: series)
        let ceiling = SmokeColumn.liveCeiling(of: columns, after: lastCeiling)
        let pingCount = SmokeColumn.livePingCount(of: columns, after: lastPingCount)
        LiveSlot(
            title: title, spec: SmokeGraph.spec, isMeasuring: isMeasuring,
            content: Pings(series: series, ceiling: ceiling, pingCount: pingCount)
        ) { content, context in
            SmokeDrawing(
                series: content.series, chartTitle: "\(title), \(SmokeGraph.spec.name) graph", caption: "",
                context: context, liveCeiling: content.ceiling, livePingCount: content.pingCount
            )
        }
        .equatable()
        .onChange(of: ceiling, initial: true) {
            lastCeiling = ceiling
        }
        .onChange(of: pingCount, initial: true) {
            lastPingCount = pingCount
        }
    }

    /// The content that `LiveSlot` compares.
    private struct Pings: Equatable {
        let series: SeriesDocument
        let ceiling: Double?
        let pingCount: Int?
    }
}

extension SmokeColumn {
    /// The upper end of the scale of a live graph, or nil until the first reply arrives. `last` is the
    /// previous value.
    ///
    /// A few slow pings would compress all other columns, so some columns can exceed the scale. The value
    /// increases if more than two columns exceed it, or more than 2 percent in a graph with many columns. It
    /// decreases if all columns except the slowest one use at most half of the height. The two limits differ,
    /// so that occasional slow pings do not change the scale again and again.
    ///
    /// A new value includes all columns except the slowest one, or the slowest 2 percent. Another column can
    /// exceed it if it is more than twice as slow as the next one. If the axis has space for at most five
    /// columns, the scale includes all of them.
    static func liveCeiling(of columns: [SmokeColumn], after last: Double?) -> Double? {
        let slowest = columns.compactMap(\.slowest).sorted(by: >)
        guard !slowest.isEmpty else {
            return last
        }
        let hasRoomForFew = columns.contains { column in (1 / column.partOfAxis).rounded() <= 5 }
        let partBeyond = Int((Double(slowest.count - 1) * 0.02).rounded(.up))
        /// The slowest value after the `count` slowest columns are excluded.
        func usualSlowest(without count: Int) -> Double {
            slowest[hasRoomForFew ? 0 : min(count, slowest.count - 1)]
        }
        let usual = usualSlowest(without: max(2, partBeyond))
        if let last, usual <= last, usualSlowest(without: 1) > last / 2 {
            return last
        }
        return Nice.ceiling(min(usualSlowest(without: max(1, partBeyond)), 2 * usual) * 1.1)
    }

    /// The usual number of pings in a column of a live graph, or nil without columns. It determines which
    /// terraces the graph displays. `last` is the previous value.
    ///
    /// The number varies between columns if checks take longer than their interval. The previous value
    /// remains while it is between the lower and the upper quartile, so a few columns do not change the whole
    /// drawing.
    static func livePingCount(of columns: [SmokeColumn], after last: Int?) -> Int? {
        let counts = columns.map(\.pingCount).sorted()
        guard !counts.isEmpty else {
            return last
        }
        if let last, last >= counts[counts.count / 4], last <= counts[counts.count * 3 / 4] {
            return last
        }
        return counts[counts.count / 2]
    }
}

/// The Route graph of incoming pings, with the routers on the route to a host (`LiveHost.route`).
struct LiveRouteGraph: View {
    /// The name of the host.
    let title: String
    let route: HopsDocument
    /// Whether more pings will follow.
    let isMeasuring: Bool
    @Binding var selection: Hop.ID?

    /// The route at the time when the pointer entered the graph. The graph displays it until the pointer
    /// leaves.
    @State private var held: HopsDocument?
    /// The previous result of `RouteReading.liveCeiling`.
    @State private var lastCeiling: Double?

    var body: some View {
        let shown = held ?? route
        let ceiling = RouteReading(shown).liveCeiling(after: lastCeiling)
        LiveSlot(
            title: title, spec: RouteGraph.spec, isMeasuring: isMeasuring,
            content: Steps(route: shown, ceiling: ceiling, selection: selection)
        ) { content, context in
            RouteDrawing(document: content.route, selection: $selection, context: context, liveCeiling: content.ceiling)
        }
        .equatable()
        .onChange(of: ceiling, initial: true) {
            lastCeiling = ceiling
        }
        .onHover { isOver in
            held = isOver ? route : nil
        }
    }

    /// The content that `LiveSlot` compares.
    private struct Steps: Equatable {
        let route: HopsDocument
        let ceiling: Double
        let selection: Hop.ID?
    }
}

extension RouteReading {
    /// The upper end of the scale of a live graph. `last` is the previous value.
    ///
    /// The value increases if a block would exceed it. It decreases if all blocks use at most half of the
    /// height and the host responds. During an outage, often only the first routers respond, and a smaller
    /// scale would enlarge their blocks although their latency has not changed.
    func liveCeiling(after last: Double?) -> Double {
        let hostAnswers = steps.last?.continuingMilliseconds != nil
        if let last, tallestMilliseconds <= last, tallestMilliseconds > last / 2 || !hostAnswers {
            return last
        }
        return ceiling
    }
}

/// Supplies a live drawing with its height, its context and its entrance animation, as `GraphSlot` does for a
/// stored document.
///
/// The slot has no accessibility value, because VoiceOver would announce a text that changes every second.
/// The tables of the Ping window and the captions of the main window contain the numbers.
///
/// Pings arrive every second, even while the Route graph does not change because the pointer is on it. The
/// slot is `Equatable`, so SwiftUI evaluates the drawing only if the content has changed.
private struct LiveSlot<Content: Equatable, Drawing: View>: View, @MainActor Equatable {
    let title: String
    let spec: GraphSpec
    let isMeasuring: Bool
    let content: Content
    @ViewBuilder let drawing: (Content, GraphContext) -> Drawing

    private let surroundings = GraphSurroundings()
    @State private var clocks = SlotClocks()

    static func == (first: Self, second: Self) -> Bool {
        first.title == second.title && first.isMeasuring == second.isMeasuring && first.content == second.content
    }

    var body: some View {
        // The number of the document is constant. New pings therefore do not start an animation.
        let subject = SlotClocks.Subject(name: title, window: .standard)
        Clockwork(clocks.drawn(forDocument: 1, subject: subject)) { clock in
            drawing(content, surroundings.context(at: clock, isRecording: isMeasuring, isLive: true))
        }
        .frame(maxWidth: .infinity)
        .frame(height: spec.height(for: surroundings.chosenStyle))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(title), \(spec.name) graph")
        .onAppear {
            withAnimation(surroundings.reducesMotion ? nil : .linear(duration: Clay.entranceSeconds)) {
                clocks.start(forDocument: 1, subject: subject)
            }
        }
    }
}
