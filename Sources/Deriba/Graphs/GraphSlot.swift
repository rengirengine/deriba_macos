import SwiftUI

/// Shows a graph on a page with its title, drawing and caption.
///
/// The slot loads the document and shows a sentence if there is nothing to draw. It provides the height and
/// the context of the drawing, and it runs the animations for the entrance and for new measurements (`Clay`).
/// VoiceOver reads the caption as the value of the graph.
struct GraphSlot<Brick: Graph>: View {
    /// The maximum width of a caption.
    static var lineWidth: CGFloat { 680 }

    let graph: Brick
    /// Whether a live graph will replace this one when its first pings arrive (`LivePageSlot`). Until then,
    /// the slot does not load again, although selecting Live changes the time window.
    let waitsForPings: Bool

    @Environment(AppModel.self) private var app
    private let surroundings = GraphSurroundings()
    @State private var clocks = SlotClocks()
    /// The number of loaded documents, which identifies the current document for the animations.
    @State private var loadCount = 0
    /// The time at which the current document was loaded, for the picture of the graph.
    @State private var loadTime = Date.distantPast
    /// The event icons that the graph shows at its current width.
    @State private var eventFigures: [Figure] = []

    init(_ graph: Brick, waitsForPings: Bool = false) {
        self.graph = graph
        self.waitsForPings = waitsForPings
    }

    var body: some View {
        Loaded(id: graph.id, usesTimeWindow: Brick.spec.usesTimeWindow, isPaused: waitsForPings) { retro, window in
            let document = try await graph.load(from: retro, window: window)
            loadCount += 1
            loadTime = .now
            return document
        } content: { state in
            VStack(alignment: .leading, spacing: 10) {
                GraphHeader(
                    title: graph.title, detail: detail, figures: Brick.spec.hasEvents ? eventFigures : nil,
                    exportedSeries: graph.exportedSeries, picture: picture(of: state)
                )
                drawing(for: state)
                    .frame(maxWidth: .infinity)
                    .frame(height: Brick.spec.height(for: surroundings.chosenStyle))
                    .onPreferenceChange(DrawnEventFigures.self) { figures in eventFigures = figures }
                if let caption = caption(for: state) {
                    // Do not add `fixedSize`, because a slot can be outside a scroll view, as on the Outages
                    // page (see `smallestPageSize`). The maximum width limits a line to about 100 characters.
                    Text(caption)
                        .font(.callout)
                        .textSelection(.enabled)
                        .frame(maxWidth: Self.lineWidth, alignment: .leading)
                        .accessibilityHidden(true)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .onChange(of: loadCount) {
            startClock()
        }
    }

    /// While Live is selected, graphs of stored data name their time window, because the toolbar does not
    /// show it.
    private var detail: String? {
        let window = Brick.spec.usesTimeWindow && !waitsForPings ? app.windowOfStoredParts : nil
        let details = [graph.detail, window].compactMap(\.self)
        return details.isEmpty ? nil : details.joined(separator: ", ")
    }

    /// While the document loads, the caption reserves two lines, so that the content below does not move.
    private func caption(for state: LoadState<Brick.Document>) -> String? {
        switch state {
        case .loading: " \n "
        case .loaded(let document): graph.emptyReason(of: document) == nil ? graph.caption(of: document) : nil
        case .failed: nil
        }
    }

    private func drawing(for state: LoadState<Brick.Document>) -> some View {
        LoadStateView(state: state, progressSize: .small) { document in
            if let reason = graph.emptyReason(of: document) {
                Notice(symbolName: "clock", text: reason)
            } else {
                // The drawing has its own accessibility elements, such as the stops of a time axis. This
                // container adds the title and the caption.
                Clockwork(clocks.drawn(forDocument: loadCount, subject: subject)) { clock in
                    graph.drawing(of: document, context: surroundings.context(at: clock))
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("\(graph.title), \(Brick.spec.name) graph")
                .accessibilityValue(graph.caption(of: document))
            }
        }
    }

    /// The graph as shown on the page, but without animations and playhead marker.
    private func picture(of state: LoadState<Brick.Document>) -> GraphPicture? {
        guard case .loaded(let document) = state, graph.emptyReason(of: document) == nil else {
            return nil
        }
        let context = surroundings.contextOfPicture()
        let time = GraphPicture.time(of: Brick.spec.usesTimeWindow ? app.navigation.timeWindow : nil, loadedAt: loadTime)
        return GraphPicture(
            key: GraphPicture.Key(
                title: graph.title, detail: graph.detail, time: time, documentNumber: loadCount,
                style: context.style, isDark: surroundings.isDark, increasesContrast: surroundings.increasesContrast
            ),
            height: Brick.spec.height(for: context.style),
            hasEvents: Brick.spec.hasEvents,
            caption: graph.caption(of: document),
            context: context
        ) { [graph] context in
            graph.drawing(of: document, context: context)
        }
    }

    private var subject: SlotClocks.Subject {
        SlotClocks.Subject(name: graph.subject, window: app.navigation.timeWindow)
    }

    /// Starts the entrance animation for the first document of a subject, and the animation for new
    /// measurements for later ones. With Reduce Motion, nothing is animated.
    private func startClock() {
        let subject = subject
        var transaction = Transaction(animation: .linear(duration: clocks.seconds(for: subject)))
        if surroundings.reducesMotion {
            transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
        }
        withTransaction(transaction) {
            clocks.start(forDocument: loadCount, subject: subject)
        }
    }
}

/// The title of a graph and the legend of its events. It also makes the graph available for export in the
/// toolbar (`ExportMenu`).
struct GraphHeader: View {
    let title: String
    let detail: String?
    var problem: String?
    /// The event icons in the graph, or nil for a graph that never shows events.
    var figures: [Figure]?
    let exportedSeries: ExportedSeries?
    /// Nil for a live graph and for a graph that has nothing to draw.
    var picture: GraphPicture?

    private let surroundings = GraphSurroundings()

    var body: some View {
        TitleAndLegend {
            SectionHeader(title: title, detail: detail, problem: problem)
            if let figures {
                EventLegend(figures: figures, context: surroundings.context(at: .atRest))
            }
        }
        .preference(
            key: ExportOffer.Key.self,
            value: exportedSeries == nil && picture == nil ? [] : [ExportOffer(title: title, picture: picture, series: exportedSeries)]
        )
    }
}
