import SwiftUI

/// The Ping window: measures any hosts immediately and shows the pings as they arrive. A measurement requires
/// neither the configuration nor the recorder, and Deriba does not store it.
struct PingWindow: View {
    @Environment(AppModel.self) private var app
    @FocusState private var isHostFocused: Bool
    @State private var windowBox = WindowBox()

    var body: some View {
        @Bindable var pinger = app.pinger
        VStack(spacing: 0) {
            PingForm(isHostFocused: $isHostFocused)
                // Gives the field and the menus the same width.
                .buttonSizing(.flexible)
                .frame(width: 440)
                .padding(20)
                .frame(maxWidth: .infinity)
            Divider()
            results
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        // The table of the routers has eight columns and needs this width.
        .frame(minWidth: 630)
        .toolbar {
            ToolbarItem(placement: .principal) {
                AxisLengthPicker(length: $pinger.axisLength)
                    .pickerStyle(.segmented)
            }
        }
        .onAppear {
            isHostFocused = true
        }
        .hidesToolbarBand()
        .background(WindowReader(box: windowBox))
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { notification in
            if notification.object as? NSWindow === windowBox.window {
                app.pinger.stop()
            }
        }
    }

    @ViewBuilder
    private var results: some View {
        let pinger = app.pinger
        if pinger.rows != nil || pinger.problem != nil {
            PlacePage {
                if let problem = pinger.problem {
                    ProblemLabel(problem)
                }
                if let rows = pinger.rows {
                    MeasurementView(rows: rows)
                }
            }
        } else if !pinger.isMeasuring {
            ContentUnavailableView(
                "Measure Any Host",
                systemImage: "dot.radiowaves.left.and.right",
                description: Text("Enter the name or the IP address of a host and click Start. Deriba displays the round-trip times and the lost pings but does not store them.")
            )
        }
    }
}

private struct PingForm: View {
    @FocusState.Binding var isHostFocused: Bool
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var pinger = app.pinger
        Form {
            TextField("Host", text: $pinger.target.host, prompt: Text("example.com or 192.0.2.1"))
                .focused($isHostFocused)
                .help("Enter the names or the IP addresses of the hosts, separated by spaces or commas")
            MethodFields(target: $pinger.target, routeTitle: "Measure Route")
            Picker("Send a Ping", selection: $pinger.interval) {
                ForEach(Pinger.Interval.allCases) { interval in
                    Text("every \(interval.title)").tag(interval)
                }
            }
            LabeledContent("") {
                if pinger.isMeasuring {
                    Button("Stop") {
                        pinger.stop()
                    }
                    .keyboardShortcut(".")
                } else {
                    Button("Start") {
                        pinger.start()
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!pinger.canStart)
                }
            }
            .buttonSizing(.fitted)
        }
    }
}

/// The results of a measurement: a table of all hosts, and the graphs of each host.
struct MeasurementView: View {
    let rows: LiveRows
    @Environment(AppModel.self) private var app
    @Environment(Playhead.self) private var playhead

    var body: some View {
        PageStack {
            PageSection(headline) {
                HostTable(hosts: rows.hosts)
                ForEach(rows.notes, id: \.self) { note in
                    Text(SentenceText.complete(note))
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            ForEach(rows.hosts) { host in
                HostView(host: host, rows: rows)
            }
        }
        // The marked time may be outside the new time axis.
        .onChange(of: app.pinger.axisLength) {
            playhead.moment = nil
        }
    }

    /// The period of the measurement. It has seconds if the start and the end are in the same minute. It
    /// omits "Today", because the result of a stopped measurement can remain visible until the next day.
    private var headline: String {
        let (start, end) = (Format.time(rows.started), Format.time(rows.updated))
        if app.pinger.isMeasuring {
            return "Measured Since \(start)"
        }
        return start == end
            ? "Measured From \(Format.timeWithSeconds(rows.started)) to \(Format.timeWithSeconds(rows.updated))"
            : "Measured From \(start) to \(end)"
    }
}

/// The graph of a host. For a measurement with the route, the graph and the table of its routers follow, and
/// then the graph of the selected router.
private struct HostView: View {
    let host: LiveHost
    let rows: LiveRows
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @State private var selection: LiveRouter.ID?

    var body: some View {
        PageStack {
            PageSection(host.id, detail: host.address == host.id ? nil : host.address, problem: host.problem) {
                smokeGraph(of: host.series, title: host.id)
            }
            if !host.routers.isEmpty {
                PageSection("Route to \(host.id)") {
                    LiveRouteGraph(
                        title: host.id, route: host.route, isMeasuring: app.pinger.isMeasuring, selection: $selection
                    )
                    RouterTable(routers: host.routers, selection: $selection)
                }
            }
            if let router = host.routers.first(where: { router in router.id == selection }), let address = router.address {
                PageSection("Router at Hop \(router.id)", detail: address) {
                    smokeGraph(of: router.series, title: "Router at Hop \(router.id)")
                }
            }
        }
    }

    /// The ID contains the length of the time axis, so SwiftUI creates a new graph when the length changes.
    private func smokeGraph(of series: LiveSeries, title: String) -> some View {
        let axisLength = app.pinger.axisLength
        let document = rows.document(of: series, lasting: axisLength, reducesMotion: reducesMotion)
        return LiveSmokeGraph(title: title, series: document, isMeasuring: app.pinger.isMeasuring)
            .id("\(title) \(axisLength.seconds)")
    }
}

private struct HostTable: View {
    let hosts: [LiveHost]

    var body: some View {
        Table(hosts) {
            TableColumn("Host") { host in
                Text(host.id)
                    .truncationMode(.middle)
                    .help(host.address ?? host.id)
            }
            .width(min: 80, ideal: 118)
            summaryColumns { host in host.summary }
        }
        .showsWholeTable(rowCount: hosts.count)
    }
}

/// The routers on the way to a host. The host itself is in `HostTable`.
private struct RouterTable: View {
    let routers: [LiveRouter]
    @Binding var selection: LiveRouter.ID?

    var body: some View {
        Table(routers, selection: $selection) {
            TableColumn("Hop") { router in
                Text(String(router.id))
                    .monospacedDigit()
            }
            .width(26)
            TableColumn("Address") { router in
                Text(router.address ?? "Did not respond")
                    .help(router.address ?? "")
            }
            .width(min: 70, ideal: 100)
            summaryColumns { router in router.summary }
        }
        .showsWholeTable(rowCount: routers.count)
    }
}

/// The columns that `HostTable` and `RouterTable` share. Their numbers cover all pings since the start of the
/// measurement.
@MainActor
@TableColumnBuilder<Row, Never>
private func summaryColumns<Row: Identifiable>(
    _ summary: @escaping (Row) -> LiveSummary?
) -> some TableColumnContent<Row, Never> {
    TableColumn("Last") { row in
        // `lastMilliseconds` is also nil before the first ping has ended. `lossPercent` is then nil, too.
        if let summary = summary(row), summary.lastMilliseconds == nil, summary.lossPercent != nil {
            Text("Lost")
        } else {
            MillisecondsText(summary(row)?.lastMilliseconds)
        }
    }
    .width(min: 50, ideal: 50, max: 90)
    TableColumn("Median") { row in
        MillisecondsText(summary(row)?.medianMilliseconds)
    }
    .width(min: 50, ideal: 50, max: 90)
    TableColumn("Fastest") { row in
        MillisecondsText(summary(row)?.fastestMilliseconds)
    }
    .width(min: 50, ideal: 50, max: 90)
    TableColumn("Slowest") { row in
        MillisecondsText(summary(row)?.slowestMilliseconds)
    }
    .width(min: 50, ideal: 50, max: 90)
    TableColumn("Jitter") { row in
        MillisecondsText(summary(row)?.jitterMilliseconds)
            .help("The average difference between two consecutive round-trip times")
    }
    .width(min: 50, ideal: 50, max: 90)
    TableColumn("Loss") { row in
        Text(Format.percent(summary(row)?.lossPercent))
            .monospacedDigit()
            .help(summary(row).map { summary in
                "\(summary.lost + summary.notSent) of \(Format.count(summary.sent + summary.notSent - summary.waiting, "ping", "pings")) were lost"
            } ?? "")
    }
    .width(min: 52, ideal: 52, max: 90)
}
