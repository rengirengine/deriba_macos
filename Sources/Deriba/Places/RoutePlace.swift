import SwiftUI

/// The Route page: the routers on the way to one target as a graph and as a table, which share one selection.
/// The Smoke graph of the selected router appears below them.
struct RoutePlace: View {
    @Environment(AppModel.self) private var app
    @State private var selection: Hop.ID?

    var body: some View {
        let targets = app.monitor.targetsWithRoute
        if let target = app.routeTarget {
            PlacePage {
                if targets.count > 1 {
                    targetPicker(targets, selected: target)
                }
                RouteSlot(RouteGraph(targetIdentifier: target.targetIdentifier, selection: $selection))
                Loaded(id: "route \(target.targetIdentifier)") { retro, window in
                    try await retro.hops(targetIdentifier: target.targetIdentifier, window)
                } content: { state in
                    if let document = state.value, !document.hops.isEmpty {
                        PageStack {
                            details(of: document, target: target)
                        }
                    }
                }
            }
        } else {
            PageWithoutTargets {
                ContentUnavailableView {
                    Label("The Routes to Your Targets Are Not Recorded", systemImage: Place.route.symbolName)
                } description: {
                    Text(app.configuration.canEdit
                        ? "To find the router at which a problem begins, turn on Record Route for a target in the settings. The recorder then also measures the round-trip times and the packet loss of the routers along the path to this target."
                        : "To find the router at which a problem begins, add a target with the Traceroute probe to the configuration file. The recorder then also measures the round-trip times and the packet loss of the routers along the path to this target.")
                } actions: {
                    if app.configuration.canEdit {
                        SettingsLink {
                            Text("Open Settings…")
                        }
                    }
                }
            }
        }
    }

    private func targetPicker(_ targets: [DiagnosedTarget], selected: DiagnosedTarget) -> some View {
        Picker("Route to", selection: Binding(
            get: { selected.targetIdentifier },
            set: { identifier in
                app.navigation.routeTargetIdentifier = identifier
                selection = nil
            }
        )) {
            ForEach(targets) { target in
                Text(target.name.name).tag(target.targetIdentifier)
            }
        }
        .fixedSize()
    }

    @ViewBuilder
    private func details(of document: HopsDocument, target: DiagnosedTarget) -> some View {
        let rows = RouteRow.rows(of: document)
        PageSection("Routers", detail: app.windowOfStoredParts) {
            RouterTable(document: document, rows: rows, selection: $selection)
            if let routeSince = document.routeSince {
                Text("Deriba calculated these values only from the measurements after the latest change to the route (\(Format.dayAndTimeInSentence(routeSince))).")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        if let row = rows.first(where: { row in row.id == selection }) {
            if row.isTarget {
                // The Smoke graph of a target is on the page of its place.
                Button("Show \(target.name.name) on Page \"\(target.layer.place.title)\"") {
                    app.navigation.show(target.layer.place)
                }
            } else if let hop = document.hops.first(where: { hop in hop.hopNumber == row.id }), hop.answered {
                SmokeSlot(SmokeGraph(hop: hop, ofTarget: target.targetIdentifier))
            }
        }
        // Behind a VPN, the number of routers that do not respond changes almost every minute, so the list
        // omits these entries.
        let entries = document.routeEntries.filter { entry in entry.kind != .lengthChanged }
        if !entries.isEmpty {
            PageSection("Changes to the Route", detail: app.windowOfStoredParts) {
                ForEach(entries.reversed()) { entry in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(Format.dayAndTime(entry.observedAt)): \(entry.kind.title)")
                            .font(.callout)
                        ForEach(entry.descriptions, id: \.self) { description in
                            Text(SentenceText.complete(description))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .textSelection(.enabled)
                }
            }
        }
    }
}

private struct RouterTable: View {
    let document: HopsDocument
    let rows: [RouteRow]
    @Binding var selection: Hop.ID?
    @State private var sortOrder = [KeyPathComparator(\RouteRow.id)]

    var body: some View {
        // The table does not scroll, so its six columns must fit on the narrowest page. The first click on a
        // column with numbers sorts the highest one to the top.
        Table(rows(in: sortOrder), selection: $selection, sortOrder: $sortOrder.changingRows(rows(in: sortOrder))) {
            TableColumn("Hop", value: \.id) { row in
                Text(document.numberText(ofHop: row.id))
                    .monospacedDigit()
            }
            .width(min: 46, ideal: 46, max: 60)
            TableColumn("Address", value: \.address) { row in
                Text(row.address)
                    .help(([row.address] + row.names).joined(separator: "\n"))
            }
            .width(min: 70)
            TableColumn("Median", sortUsing: KeyPathComparator(\.median, order: .reverse)) { row in
                MillisecondsText(row.median)
            }
            .width(min: 64, ideal: 64, max: 90)
            TableColumn("Jitter", sortUsing: KeyPathComparator(\.jitter, order: .reverse)) { row in
                MillisecondsText(row.jitter)
            }
            .width(min: 56, ideal: 64, max: 90)
            TableColumn("Slowest", sortUsing: KeyPathComparator(\.slowest, order: .reverse)) { row in
                MillisecondsText(row.slowest)
                    .help("The longest round-trip time")
            }
            .width(min: 66, ideal: 70, max: 100)
            TableColumn("Loss", sortUsing: KeyPathComparator(\.loss, order: .reverse)) { row in
                Text(Format.percent(row.loss))
                    .monospacedDigit()
                    .help("Packet loss")
            }
            .width(min: 52, ideal: 60, max: 90)
        }
        .showsWholeTable(rowCount: rows.count)
    }

    /// Rows with the same value keep the order of the route.
    private func rows(in order: [KeyPathComparator<RouteRow>]) -> [RouteRow] {
        rows.sorted(using: order + [KeyPathComparator(\.id)])
    }
}

/// A router of the route, or the target at its end.
struct RouteRow: Identifiable {
    /// The hop number, or `HopsDocument.targetPosition` for the target.
    let id: Int
    let address: String
    /// The DNS names of the router for the help tag.
    var names: [String] = []
    let isTarget: Bool
    let statistics: PingStatistics?

    var median: Double? { statistics?.medianMilliseconds }
    var jitter: Double? { statistics?.jitterMilliseconds }
    var slowest: Double? { statistics?.slowestMilliseconds }
    var loss: Double? { statistics?.lossPercent }

    static func rows(of document: HopsDocument) -> [RouteRow] {
        var rows = document.hops.map { hop in
            RouteRow(
                id: hop.hopNumber,
                address: hop.answered ? hop.addresses.joined(separator: ", ") : "Did not respond",
                names: hop.names,
                isTarget: false,
                statistics: hop.answered ? hop.statistics : nil
            )
        }
        rows.append(RouteRow(
            id: document.targetPosition,
            address: "\(document.target.host) (target)",
            isTarget: true,
            statistics: document.target.statistics
        ))
        return rows
    }
}
