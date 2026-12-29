import SwiftUI

/// The tiles that the user can select for the dashboard.
///
/// To add a tile, append it in `tiles(for:)`. Every `Graph` can be a tile, because its drawing supports
/// `GraphStyle.tile`.
@MainActor
enum DashboardCatalog {
    /// Returns all tiles in the order of the dashboard: the graphs of the connection, the hosts and the
    /// routes.
    static func tiles(for app: AppModel, busyLimit: BusyLimit = .standard) -> [DashboardTile] {
        let monitor = app.monitor
        var tiles = [DashboardTile(
            id: "outages", title: "Outages", part: .connection, place: .outages, graph: OutagesGraph(selection: .constant(nil))
        )]
        // `isWifi` can also describe the latest connection. The tile therefore remains while Wi-Fi is
        // disconnected and shows how the outage began.
        if monitor.diagnosis?.link.isWifi == true {
            tiles.append(DashboardTile(
                id: "wifi", title: "Wi-Fi Signal", part: .connection, place: .wifi, graph: SignalGraph(live: LiveLink())
            ))
        }
        tiles.append(DashboardTile(
            id: "traffic", title: "Traffic of This Mac", part: .connection, place: .thisMac,
            graph: TrafficGraph(live: LiveLink(), busyLimit: busyLimit)
        ))
        tiles.append(DashboardTile(
            id: "load", title: "Connection Under Load", part: .connection, place: .thisMac, graph: LoadGraph(busyLimit: busyLimit)
        ))
        // The router comes first, because its graph shows whether a problem is in the local network. The
        // other local devices follow the internet hosts, because traffic to the internet does not pass
        // through them.
        let local = monitor.targets(at: .localNetwork)
        let hosts = local.filter { target in target.layer == .router } + monitor.targets(at: .internet)
            + local.filter { target in target.layer != .router } + monitor.targets(at: .thisMac)
        tiles += hosts.enumerated().map { index, target in
            DashboardTile(
                id: "smoke \(target.targetIdentifier)", title: target.name.name, part: .hosts, place: target.layer.place,
                isStarter: isStarter(hostAt: index, of: hosts.count),
                hasProblem: [.slow, .lossy, .down].contains(target.state), graph: SmokeGraph(target: target)
            )
        }
        tiles += monitor.targetsWithRoute.enumerated().map { index, target in
            let identifier = target.targetIdentifier
            return DashboardTile(
                id: "route \(identifier)", title: "Route to \(target.name.name)", part: .routes, place: .route, isStarter: index == 0,
                prepare: { navigation in navigation.routeTargetIdentifier = identifier },
                graph: RouteGraph(targetIdentifier: identifier, selection: .constant(nil))
            )
        }
        return tiles
    }

    /// Whether the dashboard shows a host by default. It shows the first six hosts. If there are exactly
    /// seven, it shows all of them, because the "Show All Targets" button would need as much height as the
    /// seventh row.
    static func isStarter(hostAt index: Int, of count: Int) -> Bool {
        index < 6 || count <= 7
    }
}

/// A small graph on the dashboard. A click on it opens the page with the full-size graph.
struct DashboardTile: Identifiable {
    /// The sections of the dashboard, from top to bottom.
    enum Part: String, CaseIterable, Identifiable {
        case connection = "Connection"
        case hosts = "Targets"
        case routes = "Routes"

        var id: String { rawValue }
    }

    /// `DashboardChoice` stores the choice of the user under this ID, so an existing ID must never change.
    let id: String
    let title: String
    let part: Part
    /// The page with the full-size graph.
    let place: Place
    /// The dashboard shows the tile until the user hides it.
    let isStarter: Bool
    /// The host is slow, loses packets or is down. The dashboard then shows its tile even if `isStarter` is
    /// false.
    let hasProblem: Bool
    /// Runs before the page opens, for example to select the target of the Route page.
    let prepare: @MainActor (Navigation) -> Void
    /// The ID of the graph. `DashboardTileView` compares it to decide whether to draw the tile again.
    let graphID: String
    let content: @MainActor (GraphStyle) -> AnyView

    @MainActor
    init(
        id: String, title: String, part: Part, place: Place, isStarter: Bool = true, hasProblem: Bool = false,
        prepare: @escaping @MainActor (Navigation) -> Void = { _ in }, graph: some Graph
    ) {
        self.id = id
        self.title = title
        self.part = part
        self.place = place
        self.isStarter = isStarter
        self.hasProblem = hasProblem
        self.prepare = prepare
        graphID = graph.id
        content = { style in AnyView(GraphTile(graph, style: style)) }
    }
}

/// The tiles that the user has shown or hidden, in the format of the stored preference. Without an entry, a
/// tile appears if it is a starter or if its host has a problem. Starters that a later version adds therefore
/// appear automatically.
struct DashboardChoice: RawRepresentable, Equatable, Sendable {
    private var shown: [String: Bool] = [:]

    init() {}

    init?(rawValue: String) {
        guard let shown = try? JSONDecoder().decode([String: Bool].self, from: Data(rawValue.utf8)) else {
            return nil
        }
        self.shown = shown
    }

    var rawValue: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(shown)).map { data in String(decoding: data, as: UTF8.self) } ?? "{}"
    }

    /// `withAllHosts` includes the hosts that are not shown by default, except those that the user has
    /// hidden.
    func shows(_ tile: DashboardTile, withAllHosts: Bool = false) -> Bool {
        shown[tile.id] ?? (tile.isStarter || tile.hasProblem || (withAllHosts && tile.part == .hosts))
    }

    /// Stores the choice only if it differs from the default. A second click on a tile therefore removes the
    /// entry.
    mutating func set(_ tile: DashboardTile, isShown: Bool, withAllHosts: Bool = false) {
        shown[tile.id] = nil
        if shows(tile, withAllHosts: withAllHosts) != isShown {
            shown[tile.id] = isShown
        }
    }
}

/// Small versions of the most important graphs of the other pages. They share the time window and the
/// playhead, so the marker is at the same time in all of them.
///
/// The hosts are rows above one shared time axis, so an outage is vertically aligned across all of them. The
/// other graphs form a grid.
struct Dashboard: View {
    @Environment(AppModel.self) private var app
    @AppStorage(Preferences.dashboardTiles.key) private var choice = Preferences.dashboardTiles.defaultValue
    @AppStorage(Preferences.busyLimit.key) private var busyLimit = Preferences.busyLimit.defaultValue
    @AppStorage(Preferences.showsAllHosts.key) private var showsAllHosts = Preferences.showsAllHosts.defaultValue
    @State private var choosesTiles = false

    var body: some View {
        let tiles = DashboardCatalog.tiles(for: app, busyLimit: busyLimit)
        let shown = Dictionary(grouping: tiles.filter { tile in choice.shows(tile, withAllHosts: true) }, by: \.part)
        VStack(alignment: .leading, spacing: 28) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    DashboardHeader()
                    Spacer(minLength: 12)
                    Button("Choose Graphs…") {
                        choosesTiles = true
                    }
                    .popover(isPresented: $choosesTiles, arrowEdge: .bottom) {
                        DashboardChooser(tiles: tiles, showsAllHosts: $showsAllHosts, choice: $choice)
                    }
                }
                if let connection = shown[.connection] {
                    grid(of: connection)
                }
            }
            if let hosts = shown[.hosts] {
                rows(of: hosts)
            }
            if let routes = shown[.routes] {
                VStack(alignment: .leading, spacing: 10) {
                    SectionHeader(title: DashboardTile.Part.routes.rawValue)
                    grid(of: routes)
                }
            }
        }
    }

    private func grid(of tiles: [DashboardTile]) -> some View {
        TileGrid {
            ForEach(tiles) { tile in
                DashboardTileView(tile: tile, style: .tile, hide: hide)
                    .equatable()
            }
        }
    }

    private func rows(of hosts: [DashboardTile]) -> some View {
        let usual = hosts.filter { host in choice.shows(host) }
        let shown = showsAllHosts ? hosts : usual
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                SectionHeader(
                    title: DashboardTile.Part.hosts.rawValue,
                    detail: shown.count < hosts.count ? "\(shown.count) of \(hosts.count) shown" : nil
                )
                Spacer(minLength: 12)
                if usual.count < hosts.count {
                    Button(showsAllHosts ? "Show Fewer Targets" : "Show All Targets") {
                        showsAllHosts.toggle()
                    }
                }
            }
            VStack(spacing: 4) {
                ForEach(shown) { host in
                    DashboardTileView(tile: host, style: .row(hasTimeAxis: host.id == shown.last?.id), hide: hide)
                        .equatable()
                }
            }
        }
    }

    private func hide(_ tile: DashboardTile) {
        choice.set(tile, isShown: false, withAllHosts: showsAllHosts)
    }
}

/// The popover in which the user selects the visible tiles.
private struct DashboardChooser: View {
    let tiles: [DashboardTile]
    @Binding var showsAllHosts: Bool
    @Binding var choice: DashboardChoice

    private func isShown(_ tile: DashboardTile) -> Bool {
        choice.shows(tile, withAllHosts: showsAllHosts)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(DashboardTile.Part.allCases) { part in
                        let tiles = tiles.filter { tile in tile.part == part }
                        if !tiles.isEmpty {
                            section(part, of: tiles)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: 420)
            .fixedSize(horizontal: false, vertical: true)
            Button("Restore Defaults") {
                choice = DashboardChoice()
            }
            .disabled(choice == DashboardChoice())
        }
        .padding(16)
        .frame(width: 260)
    }

    private func section(_ part: DashboardTile.Part, of tiles: [DashboardTile]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(part.rawValue)
                    .font(.headline)
                Spacer()
                if tiles.count > 1 {
                    let showsAll = tiles.allSatisfy(isShown)
                    Button(showsAll ? "Hide All" : "Show All") {
                        var changed = choice
                        for tile in tiles {
                            changed.set(tile, isShown: !showsAll, withAllHosts: true)
                        }
                        choice = changed
                        if part == .hosts, !showsAll {
                            showsAllHosts = true
                        }
                    }
                    .buttonStyle(.link)
                    .accessibilityLabel("\(showsAll ? "Hide" : "Show") all graphs in the section \(part.rawValue)")
                }
            }
            ForEach(tiles) { tile in
                Toggle(tile.title, isOn: Binding(
                    get: { isShown(tile) },
                    set: { isShown in choice.set(tile, isShown: isShown, withAllHosts: showsAllHosts) }
                ))
                .lineLimit(1)
                .truncationMode(.middle)
            }
        }
    }
}

/// The title of the dashboard and the time to which its numbers refer. Only this view reads the playhead.
/// Otherwise, each movement of the playhead would create all tiles again.
private struct DashboardHeader: View {
    @Environment(AppModel.self) private var app
    @Environment(Playhead.self) private var playhead

    var body: some View {
        SectionHeader(title: "Dashboard", detail: detail)
            .monospacedDigit()
    }

    private var detail: String {
        if let moment = playhead.readMoment {
            return Format.dayAndTime(moment)
        }
        // While the toolbar shows "Live", the tiles cover the last hour, so the title names this time window.
        return ["Latest measurements", app.windowOfStoredParts].compactMap(\.self).joined(separator: ", ")
    }
}

/// A tile or a row of the dashboard. A click anywhere on it opens the page of its graph.
///
/// `Equatable` prevents SwiftUI from drawing the graphs of all other tiles again when the user shows or hides
/// one.
private struct DashboardTileView: View, @MainActor Equatable {
    let tile: DashboardTile
    let style: GraphStyle
    let hide: (DashboardTile) -> Void
    @Environment(AppModel.self) private var app

    /// The height of the plot in points, without the time axis.
    private static let rowHeight: CGFloat = 64

    static func == (first: Self, second: Self) -> Bool {
        first.tile.id == second.tile.id && first.tile.title == second.tile.title && first.tile.graphID == second.tile.graphID
            && first.tile.place == second.tile.place && first.style == second.style
    }

    var body: some View {
        content
            .background(.background.secondary)
            .contentShape(Rectangle())
            .simultaneousGesture(TapGesture().onEnded(open))
            .help("Open the page \"\(tile.place.title)\"")
            .contextMenu {
                Button("Open Page \"\(tile.place.title)\"", action: open)
                Button("Hide This Graph", action: { hide(tile) })
            }
    }

    @ViewBuilder
    private var content: some View {
        if case .row(let hasTimeAxis) = style {
            graph
                .frame(height: Self.rowHeight + (hasTimeAxis ? PlotFrame.timeAxisHeight : 0))
                .overlay(alignment: .topLeading) {
                    title
                        .containerRelativeFrame(.horizontal, alignment: .leading) { width, _ in width / 3 }
                }
                .padding(.vertical, 8)
                .padding(.horizontal, 12)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                title
                graph
            }
            .padding(12)
        }
    }

    private var title: some View {
        HStack(spacing: 6) {
            Image(systemName: tile.place.symbolName)
                .frame(width: 18)
            Text(tile.title)
                .fontWeight(.semibold)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(tile.title), opens the page \"\(tile.place.title)\"")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, open)
    }

    private var graph: some View {
        tile.content(style)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // The Return key and VoiceOver open the page from the plot, too.
            .environment(\.opensTile, OpensTile(action: open))
    }

    private func open() {
        tile.prepare(app.navigation)
        app.navigation.show(tile.place)
    }
}

/// The action that opens the page of a tile. The plot inside the tile calls it for the Return key and for
/// VoiceOver.
struct OpensTile {
    let action: () -> Void
}

extension EnvironmentValues {
    @Entry var opensTile: OpensTile?
}

/// Loads the document of a graph and draws it as a tile or as a row.
struct GraphTile<Brick: Graph>: View {
    let graph: Brick
    let style: GraphStyle
    private let surroundings = GraphSurroundings()

    init(_ graph: Brick, style: GraphStyle = .tile) {
        self.graph = graph
        self.style = style
    }

    var body: some View {
        Loaded(id: graph.id, usesTimeWindow: Brick.spec.usesTimeWindow) { retro, window in
            try await graph.load(from: retro, window: window)
        } content: { state in
            LoadStateView(state: state, progressSize: .small) { document in
                // A row is drawn even without measurements, because the last row contains the time axis of
                // all rows.
                if case .tile = style, let reason = graph.emptyReason(of: document) {
                    Notice(symbolName: "clock", text: reason)
                } else {
                    graph.drawing(of: document, context: surroundings.context(at: .atRest, style: style))
                        .accessibilityElement(children: .contain)
                        .accessibilityLabel("\(graph.title), \(Brick.spec.name) graph")
                        .accessibilityValue(graph.caption(of: document))
                }
            }
        }
    }
}

/// Arranges tiles of equal size in columns. The width and the height of a tile have the golden ratio.
struct TileGrid: Layout {
    /// The minimum width of a tile. It allows two columns on the narrowest page.
    static let smallestWidth: CGFloat = 280
    /// The maximum width of a tile for which `columnCount` removes a column.
    static let largestWidth: CGFloat = 460
    static let spacing: CGFloat = 14

    /// Returns the number of columns that fit, or one less if this avoids a single tile in the last line. It
    /// removes the column only if all lines are then full and the tiles do not exceed `largestWidth`.
    static func columnCount(in width: CGFloat, tileCount: Int) -> Int {
        let fitting = max(Int((width + spacing) / (smallestWidth + spacing)), 1)
        let fewer = fitting - 1
        if fitting > 2, tileCount > fitting, tileCount % fitting == 1, tileCount % fewer == 0,
           tileWidth(in: width, columnCount: fewer) <= largestWidth {
            return fewer
        }
        return fitting
    }

    static func tileWidth(in width: CGFloat, columnCount: Int) -> CGFloat {
        max((width - spacing * CGFloat(columnCount - 1)) / CGFloat(columnCount), 0)
    }

    private func grid(in width: CGFloat, _ subviews: Subviews) -> (columnCount: Int, tile: CGSize) {
        let count = Self.columnCount(in: width, tileCount: subviews.count)
        let tileWidth = Self.tileWidth(in: width, columnCount: count)
        return (count, CGSize(width: tileWidth, height: (tileWidth / .goldenRatio).rounded()))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? Self.smallestWidth
        guard !subviews.isEmpty, width.isFinite else {
            return CGSize(width: width.isFinite ? width : Self.smallestWidth, height: 0)
        }
        let (count, tile) = grid(in: width, subviews)
        let rowCount = CGFloat((subviews.count + count - 1) / count)
        return CGSize(width: width, height: rowCount * tile.height + (rowCount - 1) * Self.spacing)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (count, size) = grid(in: bounds.width, subviews)
        for (index, subview) in subviews.enumerated() {
            subview.place(
                at: CGPoint(
                    x: bounds.minX + CGFloat(index % count) * (size.width + Self.spacing),
                    y: bounds.minY + CGFloat(index / count) * (size.height + Self.spacing)
                ),
                proposal: ProposedViewSize(size)
            )
        }
    }
}
