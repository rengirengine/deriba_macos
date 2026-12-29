import SwiftUI

/// The Targets page: the diagnosis of the time window, a table that compares all targets, and the details of
/// the selected target that no graph shows, such as its alerts and its settings.
struct TargetsPlace: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        PlacePage {
            Loaded(id: "targets") { retro, window in
                async let diagnosis = retro.diagnose(window)
                async let report = retro.report(window)
                return try await TargetComparison(diagnosis: diagnosis, report: report)
            } content: { state in
                LoadStateView(state: state) { comparison in
                    PageStack {
                        SummaryHeader(comparison.diagnosis) {}
                        TargetTable(rows: comparison.rows)
                        if let row = comparison.row(ofTarget: app.navigation.targetIdentifier) {
                            TargetDetails(row: row)
                                .id(row.id)
                        }
                    }
                }
            }
        }
        .toolbar {
            ToolbarItem {
                PingButton()
            }
        }
    }
}

/// The state of each target from the diagnosis, combined with its numbers from the report. The captions of
/// the Smoke graphs use the same report.
private struct TargetComparison: Sendable {
    let diagnosis: DiagnoseDocument
    let rows: [Row]

    struct Row: Identifiable, Sendable {
        let target: DiagnosedTarget
        let summary: TargetSummary?
        /// The position in the configuration. It determines the order of rows with the same value.
        let position: Int

        var id: String { target.targetIdentifier }
        var name: String { target.name.name }
        var rank: Int { target.state.rank }
        var median: Double? { summary?.statistics.medianMilliseconds }
        var usual: Double? { target.usualMedianMilliseconds }
        var jitter: Double? { summary?.statistics.jitterMilliseconds }
        var loss: Double? { summary?.statistics.lossPercent }
    }

    init(diagnosis: DiagnoseDocument, report: ReportDocument) {
        self.diagnosis = diagnosis
        rows = diagnosis.targets.enumerated().map { position, target in
            Row(target: target, summary: report.summary(ofTarget: target.targetIdentifier), position: position)
        }
    }

    func row(ofTarget targetIdentifier: String?) -> Row? {
        rows.first { row in row.id == targetIdentifier }
    }
}

private struct TargetTable: View {
    let rows: [TargetComparison.Row]
    @Environment(AppModel.self) private var app
    /// The target with the worst state is the first row, as in `deriba report`.
    @State private var sortOrder = [KeyPathComparator(\TargetComparison.Row.rank, order: .reverse)]

    var body: some View {
        @Bindable var navigation = app.navigation
        // The table does not scroll, so its six columns must fit on the narrowest page. A new table starts
        // with the ideal widths. The first click on a column with numbers sorts the highest one to the top,
        // unless the rows already have this order (`SortOrder`).
        Table(rows(in: sortOrder), selection: $navigation.targetIdentifier, sortOrder: $sortOrder.changingRows(rows(in: sortOrder))) {
            TableColumn("Target", value: \.name) { row in
                HStack(spacing: 4) {
                    Text(row.name)
                    if hasActiveAlert(row) {
                        Image(systemName: EventCategory.alerts.symbolName)
                            .imageScale(.small)
                            .accessibilityLabel("An alert is active")
                    }
                }
                .help(row.id)
            }
            .width(min: 70, ideal: 116)
            TableColumn("State", sortUsing: KeyPathComparator(\.rank, order: .reverse)) { row in
                StateLabel(row.target.state)
            }
            .width(min: 124, ideal: 124, max: 140)
            TableColumn("Median", sortUsing: KeyPathComparator(\.median, order: .reverse)) { row in
                MillisecondsText(row.median)
                    .help("The median round-trip time, within which half of the replies arrived")
            }
            .width(min: 50, ideal: 50, max: 90)
            TableColumn("Usual", sortUsing: KeyPathComparator(\.usual, order: .reverse)) { row in
                MillisecondsText(row.usual)
                    .help("The median round-trip time of the previous 7 days")
            }
            .width(min: 50, ideal: 50, max: 90)
            TableColumn("Jitter", sortUsing: KeyPathComparator(\.jitter, order: .reverse)) { row in
                MillisecondsText(row.jitter)
                    .help("The average difference between two consecutive round-trip times")
            }
            .width(min: 50, ideal: 50, max: 90)
            TableColumn("Loss", sortUsing: KeyPathComparator(\.loss, order: .reverse)) { row in
                Text(Format.percent(row.loss))
                    .monospacedDigit()
                    .help("The share of the pings that were lost")
            }
            .width(min: 52, ideal: 52, max: 90)
        }
        .showsWholeTable(rowCount: rows.count)
    }

    private func rows(in order: [KeyPathComparator<TargetComparison.Row>]) -> [TargetComparison.Row] {
        rows.sorted(using: order + [KeyPathComparator(\.position)])
    }

    private func hasActiveAlert(_ row: TargetComparison.Row) -> Bool {
        app.monitor.status(ofTarget: row.id)?.activeAlerts.isEmpty == false
    }
}

private struct TargetDetails: View {
    let row: TargetComparison.Row
    @Environment(AppModel.self) private var app
    @State private var showsConfiguration = false

    var body: some View {
        let target = row.target
        let status = app.monitor.status(ofTarget: target.targetIdentifier)
        PageSection(row.name) {
            Facts([
                Fact("Host", target.host),
                Fact("Measured With", method(status)),
                Fact("Measured Since", row.summary?.measuredSince.map(Format.dayAndTime)),
                Fact("Latest Minute", status?.lastMinute.map(Self.description)),
                Fact("Active Alerts", (status?.activeAlerts).map(Self.activeAlerts)),
            ])
            ForEach(problems(status), id: \.self) { problem in
                ProblemLabel(problem)
            }
            HStack {
                Button("Open Page \"\(target.layer.place.title)\"") {
                    app.navigation.show(target.layer.place)
                }
                if app.monitor.targetsWithRoute.contains(where: { withRoute in withRoute.id == target.id }) {
                    Button(AdvisedAction.showRoute(targetIdentifier: target.targetIdentifier).title) {
                        app.perform(.showRoute(targetIdentifier: target.targetIdentifier))
                    }
                }
            }
            DisclosureGroup("Settings of This Target", isExpanded: $showsConfiguration) {
                if showsConfiguration {
                    ConfigurationOfTarget(targetIdentifier: target.targetIdentifier)
                }
            }
        }
    }

    /// Such as "ICMP, every second". The interval is available only while the recorder is running.
    private func method(_ status: TargetStatus?) -> String {
        guard let status else {
            return row.target.probeName
        }
        return "\(status.probeType), every \(Format.interval(seconds: status.intervalSeconds))"
    }

    private static func description(of minute: LastMinute) -> String {
        "Median round-trip time \(Format.milliseconds(minute.medianMilliseconds)), packet loss \(Format.percent(minute.lossPercent))"
    }

    private static func activeAlerts(_ alerts: [ActiveAlert]) -> String {
        Format.list(alerts.map { alert in
            alert.alertName + (alert.raisedAt.map { raisedAt in " since \(Format.dayAndTimeInSentence(raisedAt))" } ?? "")
        })
    }

    private func problems(_ status: TargetStatus?) -> [String] {
        var problems: [String] = []
        for problem in [row.target.problem, row.summary?.problem, status?.lastMinute?.message] {
            if let problem, !problem.isEmpty, !problems.contains(problem) {
                problems.append(problem)
            }
        }
        return problems
    }
}

/// The settings that apply to a target and the origin of each of them.
private struct ConfigurationOfTarget: View {
    let targetIdentifier: String

    var body: some View {
        Loaded(id: "settings of \(targetIdentifier)", usesTimeWindow: false) { retro, _ in
            try await retro.settings(ofTarget: targetIdentifier)
        } content: { state in
            switch state {
            case .loading:
                ProgressView()
                    .controlSize(.small)
            case .failed(let sentence):
                ProblemLabel(sentence)
            case .loaded(let settings):
                SettingsTable(sections: settings.sections)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
    }
}

private struct SettingsTable: View {
    let sections: [EffectiveSettings.Section]

    var body: some View {
        SettingsColumns {
            ForEach(sections) { section in
                Text(section.title)
                    .fontWeight(.semibold)
                    .cell(.title)
                // The storage section has several rows with the name "stored data", so the name cannot be the
                // ID.
                ForEach(Array(section.rows.enumerated()), id: \.offset) { _, row in
                    Text(row.name)
                        .cell(.name)
                    // Values without an origin, such as file paths, also use the width of the origin column.
                    Text(row.value)
                        .cell(row.origin.isEmpty ? .wideValue : .value)
                    if !row.origin.isEmpty {
                        Text(row.origin)
                            .help(row.detailedOrigin)
                            .cell(.origin)
                    }
                    if !row.note.isEmpty {
                        Text(row.note)
                            .cell(.note)
                    }
                }
            }
        }
        .textSelection(.enabled)
    }
}

private extension View {
    func cell(_ cell: SettingsColumns.Cell) -> some View {
        layoutValue(key: SettingsColumns.Cell.self, value: cell)
    }
}

/// Arranges the texts of the settings in three columns.
///
/// This layout replaces a `Grid`. With texts that span two columns, the `Grid` left gaps between the rows or
/// cut off the last ones (macOS 27.0).
private struct SettingsColumns: Layout {
    enum Cell: LayoutValueKey {
        /// The title of a section, which spans all columns.
        case title
        case name
        case value
        /// A value that spans the columns of the values and the origins.
        case wideValue
        case origin
        /// A sentence below a value, with the width of `wideValue`.
        case note

        static let defaultValue = Cell.title

        var beginsRow: Bool { self == .title || self == .name || self == .note }
    }

    private static let columnSpacing: CGFloat = 16
    private static let rowSpacing: CGFloat = 6
    private static let sectionSpacing: CGFloat = 16

    private struct Placement {
        let origin: CGPoint
        let columnWidth: CGFloat
        let size: CGSize
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let placements = placements(of: subviews, width: width)
        let end = placements.map { placement in placement.origin.x + placement.size.width }.max() ?? 0
        let bottom = placements.map { placement in placement.origin.y + placement.size.height }.max() ?? 0
        // The size must have the full proposed width. Otherwise, `placeSubviews` would calculate other column
        // widths.
        return CGSize(width: width.isFinite ? width : end, height: bottom)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, placement) in zip(subviews, placements(of: subviews, width: bounds.width)) {
            subview.place(
                at: CGPoint(x: bounds.minX + placement.origin.x, y: bounds.minY + placement.origin.y),
                proposal: ProposedViewSize(width: placement.columnWidth, height: nil)
            )
        }
    }

    private func placements(of subviews: Subviews, width: CGFloat) -> [Placement] {
        func widest(_ cell: Cell) -> CGFloat {
            subviews.reduce(0) { widest, subview in
                subview[Cell.self] == cell ? max(widest, subview.sizeThatFits(.unspecified).width) : widest
            }
        }
        let valueStart = widest(.name) + Self.columnSpacing
        let room = max(width - valueStart, 0)
        // The column of the values leaves enough width for the longest origin, but it can always use half of
        // the available width.
        let valueWidth = min(widest(.value), max(room - Self.columnSpacing - widest(.origin), room / 2))
        let originStart = valueStart + valueWidth + Self.columnSpacing

        var top: CGFloat = 0
        var bottom: CGFloat = 0
        return subviews.map { subview in
            let cell = subview[Cell.self]
            if cell.beginsRow, bottom > 0 {
                top = bottom + (cell == .title ? Self.sectionSpacing : Self.rowSpacing)
            }
            let (start, end): (CGFloat, CGFloat) = switch cell {
            case .title: (0, width)
            case .name: (0, valueStart - Self.columnSpacing)
            case .value: (valueStart, valueStart + valueWidth)
            case .wideValue, .note: (valueStart, width)
            case .origin: (originStart, width)
            }
            let columnWidth = max(end - start, 0)
            let size = subview.sizeThatFits(ProposedViewSize(width: columnWidth, height: nil))
            bottom = max(bottom, top + size.height)
            return Placement(origin: CGPoint(x: start, y: top), columnWidth: columnWidth, size: size)
        }
    }
}

/// Opens the Ping window with the host and the method of the selected target.
private struct PingButton: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let target = app.monitor.targets.first { target in target.id == app.navigation.targetIdentifier }
        Button("Ping…", systemImage: "dot.radiowaves.left.and.right") {
            Task {
                if let target {
                    await app.pinger.prepare(for: target)
                }
                openWindow(id: WindowIdentifier.ping)
            }
        }
        .help("Measure \(target?.name.name ?? "any host") now in a separate window")
    }
}
