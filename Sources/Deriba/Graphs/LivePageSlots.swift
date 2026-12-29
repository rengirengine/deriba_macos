import SwiftUI

/// The Smoke graph of a page. It shows the stored series of the time window, or the current pings while Live
/// is selected.
struct SmokeSlot: View {
    let graph: SmokeGraph
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    init(_ graph: SmokeGraph) {
        self.graph = graph
    }

    var body: some View {
        LivePageSlot(graph: graph, targetIdentifier: graph.targetIdentifier) { state in
            let axisLength = app.navigation.liveAxisLength
            if let series = series(of: state.host), !series.rows.isEmpty {
                LiveSmokeGraph(
                    title: graph.title,
                    series: state.rows.document(of: series, lasting: axisLength, reducesMotion: reducesMotion),
                    isMeasuring: state.arrives
                )
                // A new identity starts the entrance animation when the time axis or the hop changes.
                .id("\(graph.id) \(axisLength.seconds)")
            } else {
                Notice(symbolName: "clock", text: "The recorder did not ping \(graph.nameInSentence) in the last 30 minutes.")
            }
        } sentences: { state in
            SmokeGraph.sentences(about: PingStatistics(summary(of: state.host), isSilent: false))
        }
    }

    private func router(of host: LiveHost) -> LiveRouter? {
        host.routers.first { router in router.id == graph.hopNumber }
    }

    private func series(of host: LiveHost) -> LiveSeries? {
        graph.hopNumber == nil ? host.series : router(of: host)?.series
    }

    private func summary(of host: LiveHost) -> LiveSummary? {
        graph.hopNumber == nil ? host.summary : router(of: host)?.summary
    }
}

/// The Route graph of a page, for the time window or for the current pings.
struct RouteSlot: View {
    let graph: RouteGraph

    init(_ graph: RouteGraph) {
        self.graph = graph
    }

    var body: some View {
        LivePageSlot(graph: graph, targetIdentifier: graph.targetIdentifier) { state in
            if state.host.routers.isEmpty {
                Notice(symbolName: "clock", text: "The recorder did not find any routers along the path to this target in the last 30 minutes.")
            } else {
                LiveRouteGraph(
                    title: graph.title, route: state.host.route, isMeasuring: state.arrives, selection: graph.$selection
                )
            }
        } sentences: { state in
            state.host.routers.isEmpty ? [] : [graph.caption(of: state.host.route)]
        }
    }
}

/// The live data of one target.
private struct LiveTargetState {
    let rows: LiveRows
    let host: LiveHost
    /// The reason why `deriba live` ended, without commands for a terminal. `LiveTargets` restarts it
    /// automatically.
    let failure: String?
    /// The reason why the recorder does not send pings to the target.
    let note: String?

    /// Whether new pings for the target are arriving.
    var arrives: Bool { failure == nil && note == nil }
}

/// Shows the graph of the time window with `GraphSlot`, or a live graph while Live is selected. The graph of
/// the time window remains until the first pings arrive.
///
/// The caption of a live graph contains the statistics since the start of `deriba live`. It is a separate
/// accessibility element, because VoiceOver would announce every change if it were the value of the graph.
private struct LivePageSlot<Brick: Graph, Content: View>: View {
    let graph: Brick
    let targetIdentifier: String
    @ViewBuilder let content: (LiveTargetState) -> Content
    /// The sentences of the caption about the statistics.
    let sentences: (LiveTargetState) -> [String]

    @Environment(AppModel.self) private var app
    private let surroundings = GraphSurroundings()
    /// The event icons that the graph shows at its current width.
    @State private var eventFigures: [Figure] = []

    var body: some View {
        if app.navigation.isLive, let state {
            liveGraph(state)
        } else {
            GraphSlot(graph, waitsForPings: app.navigation.isLive)
        }
    }

    private func liveGraph(_ state: LoadState<LiveTargetState>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            GraphHeader(
                title: graph.title,
                detail: graph.detail,
                problem: state.value.flatMap { state in state.arrives ? state.host.problem : state.failure },
                figures: Brick.spec.hasEvents ? eventFigures : nil,
                exportedSeries: graph.exportedSeries
            )
            LoadStateView(state: state, progressSize: .small, content: content)
                .frame(maxWidth: .infinity)
                .frame(height: Brick.spec.height(for: surroundings.chosenStyle))
                .onPreferenceChange(DrawnEventFigures.self) { figures in eventFigures = figures }
            if let caption = state.value.map(caption) {
                SentenceText(caption, font: .callout)
                    .textSelection(.enabled)
                    .frame(maxWidth: GraphSlot<Brick>.lineWidth, alignment: .leading)
                    // SwiftUI exposes a selectable text to VoiceOver twice, and one of the two elements keeps
                    // the first caption (macOS 27.0).
                    .accessibilityRepresentation {
                        Text(caption)
                    }
            }
        }
        .accessibilityElement(children: .contain)
    }

    /// Nil until the first pings have arrived or `deriba live` has failed.
    private var state: LoadState<LiveTargetState>? {
        let failure = app.liveTargets.problem
        guard let rows = app.liveTargets.rows, let host = rows.hosts.first(where: { host in host.id == targetIdentifier }) else {
            return failure.map(LoadState.failed)
        }
        return .loaded(LiveTargetState(
            rows: rows,
            host: host,
            failure: failure.map { failure in Advice([failure]).sentences.joined(separator: " ") },
            note: rows.hasNewPings(host) ? nil : rows.notes.first
        ))
    }

    private func caption(of state: LiveTargetState) -> String {
        let numbers = sentences(state)
        let start = numbers.isEmpty ? [] : ["The statistics include all pings since \(Format.time(state.rows.started))."]
        // `Advice` removes commands for which the app has a button.
        let reasons = Advice([state.note].compactMap(\.self)).sentences.map(SentenceText.complete)
        return (reasons + numbers + start).joined(separator: " ")
    }
}
