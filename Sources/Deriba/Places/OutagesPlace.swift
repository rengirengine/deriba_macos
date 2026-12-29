import SwiftUI

/// The Outages page: the incidents of the time window as a graph and as a table, which share one selection.
/// The inspector shows the details of the selected incident.
///
/// A selection opens the inspector only if the window is at least `PageSize.windowWithInspector` wide. In a
/// narrower window, the inspector would enlarge the window automatically, and the split view would have no
/// room for a hidden sidebar that the user shows again. There, the Inspector button enlarges the window
/// first. If the user closes the inspector, it remains closed for later selections.
struct OutagesPlace: View {
    @Environment(AppModel.self) private var app
    @State private var selection: Incident.ID?
    /// The selected incident in the latest document that contains it.
    @State private var lastSelected: Incident?
    @AppStorage(Preferences.showsIncidentInspector.key) private var showsInspector = Preferences.showsIncidentInspector.defaultValue
    @Environment(\.windowHoldsInspector) private var holdsInspector
    @State private var windowBox = WindowBox()
    /// The window is too narrow for the inspector. The toolbar then extends only over the page, which must be
    /// wide enough for all buttons.
    @State private var needsToolbarRoom = false

    var body: some View {
        Loaded(id: "outages") { retro, window in
            try await retro.outages(window)
        } content: { state in
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 10) {
                    GraphSlot(OutagesGraph(selection: $selection))
                    if let document = state.value, let note = noteAboutHours(of: document) {
                        Text(note)
                            .font(.callout)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 20)
                // The graph and its note keep their height. In a short window, only the table shrinks and
                // scrolls.
                .layoutPriority(1)
                IncidentTable(state: state, selection: $selection)
            }
            .onChange(of: selection) {
                lastSelected = selectedIncident(in: state)
            }
            .onChange(of: state.value?.incidents) {
                keepSelection(in: state)
            }
            .smallestPageSize(
                needsToolbarRoom ? PageSize.smallestOutagesWidth : PageSize.smallestWidthBesideInspector, besideInspector: true
            )
            .task(id: holdsInspector) {
                // Waits until the inspector has closed before the page requests more width. Both would not
                // fit at the same time, and the window would return to a larger width.
                if !holdsInspector {
                    try? await Task.sleep(for: .seconds(0.5))
                }
                if !Task.isCancelled {
                    needsToolbarRoom = !holdsInspector
                }
            }
            .inspector(isPresented: inspectorIsShown(in: state)) {
                // `PageSize.windowWithInspector` assumes this maximum width.
                IncidentInspector(incident: selectedIncident(in: state))
                    .inspectorColumnWidth(min: 240, ideal: 300, max: 300)
            }
            .background(WindowReader(box: windowBox))
            .toolbar {
                ToolbarItem {
                    Button("Inspector", systemImage: "sidebar.trailing") {
                        inspectorIsShown(in: state).wrappedValue.toggle()
                    }
                    .help("Show or hide the details of the selected incident")
                    .disabled(selectedIncident(in: state) == nil)
                }
            }
        }
        .toolbar {
            ToolbarItem {
                Button("Report for Provider…", systemImage: "doc.plaintext") {
                    app.navigation.sheet = .providerReport
                }
                .help("Create a report about outages for your internet provider")
            }
        }
    }

    /// The inspector is open while an incident of the time window is selected, unless the user closed it. It
    /// closes if a new time window does not contain the incident and opens again if a later one does.
    private func inspectorIsShown(in state: LoadState<OutagesDocument>) -> Binding<Bool> {
        Binding {
            showsInspector && selectedIncident(in: state) != nil && holdsInspector
        } set: { shows in
            guard selectedIncident(in: state) != nil else {
                return
            }
            if shows, !holdsInspector {
                growWindowForInspector()
            }
            showsInspector = shows
        }
    }

    /// Enlarges the window to the minimum width for the inspector and keeps it on the screen. Without this
    /// step, the split view would enlarge the window by more than necessary.
    private func growWindowForInspector() {
        guard let window = windowBox.window else {
            return
        }
        var frame = window.frame
        frame.size.width = max(frame.width, PageSize.windowWithInspector)
        if let screen = window.screen?.visibleFrame, frame.maxX > screen.maxX {
            frame.origin.x = max(screen.minX, screen.maxX - frame.width)
        }
        window.setFrame(frame, display: true, animate: true)
    }

    /// Selects the same incident in a new document, in which its identifier can be different.
    private func keepSelection(in state: LoadState<OutagesDocument>) {
        guard let lastSelected, let incident = state.value?.incident(matching: lastSelected) else {
            return
        }
        self.lastSelected = incident
        selection = incident.id
    }

    private func selectedIncident(in state: LoadState<OutagesDocument>) -> Incident? {
        state.value?.incidents.first { incident in incident.id == selection }
    }

    /// The recorder keeps hourly values longer than the values of single minutes.
    private func noteAboutHours(of document: OutagesDocument) -> String? {
        document.onlyHoursUntil.map { until in
            "Before \(Format.dayAndTimeInSentence(until)), the times of packet loss are accurate to one hour, because only the statistics per hour are still stored for this period. The times of the outages are exact."
        }
    }
}

private struct IncidentTable: View {
    let state: LoadState<OutagesDocument>
    @Binding var selection: Incident.ID?
    @Environment(AppModel.self) private var app

    var body: some View {
        // All rows of a column have the same format, which depends on the widest text.
        let widestStart = ColumnText.widest(incidents.map { incident in Format.dayAndTime(incident.start) })
        let widestDuration = ColumnText.widest(incidents.map { incident in Format.shortDuration(seconds: incident.durationSeconds) })
        let anyOngoing = incidents.contains { incident in incident.isOngoing }
        Table(incidents, selection: $selection) {
            // A new table starts with the ideal widths. Together with the gaps between the columns (83
            // points), they take 549 of the 600 points of the narrowest page
            // (`PageSize.smallestWidthBesideInspector`).
            TableColumn("Start") { incident in
                DayAndTimeText(moment: incident.start, widest: widestStart)
            }
            .width(min: 115, ideal: 130)
            TableColumn("Duration") { incident in
                // Uses narrow units if the abbreviated ones do not fit.
                ViewThatFits(in: .horizontal) {
                    ZStack(alignment: .leading) {
                        HStack(spacing: 4) {
                            Text(widestDuration)
                                .monospacedDigit()
                            if anyOngoing {
                                Image(systemName: "arrow.forward")
                            }
                        }
                        .hidden()
                        DurationCell(incident: incident, width: .abbreviated)
                    }
                    DurationCell(incident: incident, width: .narrow)
                }
                .help(incident.isOngoing
                    ? "This incident has lasted \(Format.duration(seconds: incident.durationSeconds)) and has not ended yet"
                    : Format.duration(seconds: incident.durationSeconds))
            }
            .width(min: 74, ideal: 90)
            TableColumn("Kind") { incident in
                IncidentKindCell(incident: incident)
            }
            .width(min: 104, ideal: 124)
            TableColumn("Location") { incident in
                Text(incident.placeOfProblem)
                    .help("Location of the problem: \(incident.placeOfProblem)")
            }
            .width(min: 96, ideal: 122)
        }
        .overlay {
            LoadStateView(state: state) { document in
                // If the time window has no measurements, the graph already shows a message.
                if document.incidents.isEmpty, document.measuredSeconds > 0 {
                    ContentUnavailableView(
                        "Your Connection Was Not Interrupted",
                        systemImage: "checkmark.circle",
                        description: Text(isWhollyMeasured(document)
                            ? "Deriba did not detect any outages or periods of packet loss in \(app.navigation.timeWindow.phrase)."
                            : "The recorder measured your connection only during a part of \(app.navigation.timeWindow.phrase) and did not detect any outages or periods of packet loss.")
                    )
                }
            }
        }
    }

    /// Whether the measurements cover the whole time window. The tolerance of 300 seconds accounts for the
    /// latest minutes, which the recorder has not stored yet.
    private func isWhollyMeasured(_ document: OutagesDocument) -> Bool {
        document.measuredSeconds >= document.windowEnd.timeIntervalSince(document.windowStart) - 300
    }

    /// The newest incident is the first row.
    private var incidents: [Incident] {
        state.value?.incidents.reversed() ?? []
    }
}

/// The duration of an incident, with an arrow while the incident continues.
private struct DurationCell: View {
    let incident: Incident
    let width: Duration.UnitsFormatStyle.UnitWidth

    var body: some View {
        HStack(spacing: 4) {
            Text(Format.shortDuration(seconds: incident.durationSeconds, width: width))
                .monospacedDigit()
                // VoiceOver reads the full units even if the column shows short ones.
                .accessibilityLabel(incident.isOngoing
                    ? "\(Format.duration(seconds: incident.durationSeconds)), not ended yet"
                    : Format.duration(seconds: incident.durationSeconds))
            if incident.isOngoing {
                Image(systemName: "arrow.forward")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
    }
}

/// The kind of an incident. For packet loss, it includes the percentage of lost pings if the column is wide
/// enough. The other kinds have no percentage, because no target on the internet responded.
private struct IncidentKindCell: View {
    let incident: Incident

    var body: some View {
        if let loss {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    StateLabel(incident.kind)
                    Text(loss)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                StateLabel(incident.kind)
            }
            .help("\(loss) of the pings were lost during this incident")
        } else {
            StateLabel(incident.kind)
        }
    }

    private var loss: String? {
        guard incident.kind == .packetLoss, let percent = incident.lossPercent else {
            return nil
        }
        return Format.percent(percent)
    }
}

private struct IncidentInspector: View {
    let incident: Incident?

    var body: some View {
        if let incident {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 4) {
                        StateLabel(incident.kind)
                            .font(.headline)
                        Text(Format.period(incident.start, incident.end))
                        Text(incident.isOngoing
                            ? "\(Format.duration(seconds: incident.durationSeconds)) so far"
                            : Format.duration(seconds: incident.durationSeconds))
                        if incident.kind == .packetLoss, let percent = incident.lossPercent {
                            Text("\(Format.percent(percent)) of the pings were lost")
                        }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        SentenceText(incident.summary, font: .body.weight(.semibold))
                        ForEach(incident.explanation, id: \.self) { sentence in
                            SentenceText(sentence)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    if !incident.outages.isEmpty {
                        PageSection("Interrupted for \(Format.duration(seconds: incident.downSeconds))") {
                            ForEach(incident.outages, id: \.self) { outage in
                                Text("\(Format.timeWithSeconds(outage.start)) to \(Format.timeWithSeconds(outage.end))")
                                    .monospacedDigit()
                                    .textSelection(.enabled)
                            }
                        }
                    }
                    if !incident.marks.isEmpty {
                        PageSection("Events During the Incident") {
                            ForEach(incident.marks, id: \.self) { mark in
                                Text(mark.description)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    if !incident.targets.isEmpty {
                        PageSection("Targets") {
                            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                                ForEach(incident.targets) { target in
                                    GridRow {
                                        Text(TargetName(identifier: target.targetIdentifier).name)
                                        StateLabel(target.state)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            ContentUnavailableView(
                "Select an Incident",
                systemImage: "bolt.horizontal",
                description: Text("The cause and the exact times of the incident then appear here.")
            )
        }
    }
}
