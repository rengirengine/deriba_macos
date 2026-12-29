import SwiftUI

struct MainWindow: View {
    @Environment(AppModel.self) private var app
    @State private var holdsInspector = false
    @State private var reportWidth = ProviderReportSheet.width
    @State private var isOpen = true

    var body: some View {
        @Bindable var navigation = app.navigation
        NavigationSplitView {
            // `PageSize.windowWithInspector` assumes this maximum width.
            Sidebar()
                .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 220)
        } detail: {
            PlaceView(place: navigation.place)
                .navigationTitle(navigation.place.title)
                .navigationSubtitle(subtitle)
                .toolbar {
                    WindowToolbar()
                }
                .exportsGraphs()
                .hidesToolbarBand()
        }
        // The state changes only when the width crosses the limit. A resize therefore does not update the
        // window during each layout pass.
        .onGeometryChange(for: Bool.self) { proxy in
            proxy.size.width >= PageSize.windowWithInspector
        } action: { holds in
            holdsInspector = holds
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            ProviderReportSheet.width(inWindowOfWidth: proxy.size.width)
        } action: { width in
            reportWidth = width
        }
        .environment(\.windowHoldsInspector, holdsInspector)
        .windowIsOpen($isOpen)
        // `deriba live` runs only for the live graphs of the current page and only while the window is open.
        .task(id: isOpen ? app.liveRequest : nil) {
            await app.liveTargets.follow(isOpen ? app.liveRequest.targetIdentifiers : [], with: app.retro)
        }
        .task(id: isOpen ? app.linkRequest : nil) {
            if isOpen, app.linkRequest != nil {
                await app.retro.readLinkAhead()
            }
        }
        .sheet(item: $navigation.sheet) { sheet in
            SheetContent(sheet: sheet, reportWidth: reportWidth)
        }
        .onOpenURL { link in
            Task { await app.open(link) }
        }
        // The setup sheet shows the problem itself.
        .alert(app.recorder.titleOfProblem, isPresented: Binding(
            get: { app.recorder.problem != nil && navigation.sheet != .setup },
            set: { isPresented in
                if !isPresented {
                    app.recorder.dismissProblem()
                }
            }
        )) {
            Button("OK") {}
            Button(AdvisedAction.checkSetup.title) {
                app.perform(.checkSetup)
            }
        } message: {
            Text(SentenceText.attributed(app.recorder.problem ?? ""))
        }
    }

    private var subtitle: String {
        // A longer text does not fit beside the time window picker.
        if app.source == .demonstration {
            return "Demonstration"
        }
        if app.pageIsLive {
            return "Live"
        }
        return app.navigation.timeWindow.shortTitle
    }
}

/// The content of the sheet. For a locked function, it is the offer of the full version.
struct SheetContent: View {
    let sheet: Navigation.Sheet
    var reportWidth = ProviderReportSheet.width
    @Environment(AppModel.self) private var app

    var body: some View {
        switch sheet {
        case .note: NoteSheet()
        case .providerReport where !app.license.allows(.report): FullVersionSheet(function: .report)
        case .providerReport: ProviderReportSheet(sheetWidth: reportWidth)
        case .setup: SetupSheet()
        case .fullVersion(let function): FullVersionSheet(function: function)
        }
    }
}

/// The toolbar items that all pages share.
private struct WindowToolbar: ToolbarContent {
    @Environment(AppModel.self) private var app

    var body: some ToolbarContent {
        @Bindable var navigation = app.navigation
        if let choice = navigation.choiceBeforeMoment {
            ToolbarItem(placement: .navigation) {
                Button("Back", systemImage: "chevron.left") {
                    navigation.leaveMoment()
                }
                .help("Return to \(choice.phrase)")
            }
        }
        ToolbarItem(placement: .principal) {
            TimeWindowPicker(choosesPeriod: $navigation.choosesPeriod, offersLive: true)
        }
        if navigation.place.hasSolidGraphs {
            ToolbarItem(placement: .primaryAction) {
                GraphStylePicker()
            }
        }
        ToolbarItem(placement: .primaryAction) {
            Button("Add Note", systemImage: "square.and.pencil") {
                app.navigation.sheet = .note
            }
            .disabled(!app.monitor.isRecording)
            .help(app.monitor.isRecording
                ? "Mark the current time with a note, such as \"restarted the router\""
                : "Start the recording to add notes")
        }
    }
}

/// The picker of the time window that applies to all pages. It also appears in the sheet with the report for
/// the provider.
struct TimeWindowPicker: View {
    /// The popover for a custom period is open.
    @Binding var choosesPeriod: Bool
    /// Whether the picker includes "Live".
    var offersLive = false
    @Environment(AppModel.self) private var app
    /// A span that the user clicked although it requires the full version. It is set for a moment only,
    /// because the picker returns to the current span only if its selection changes.
    @State private var refusedSpan: TimeWindow.Span?

    private enum Segment: Hashable {
        case live
        case last(TimeWindow.Span)
    }

    var body: some View {
        @Bindable var navigation = app.navigation
        HStack(spacing: 6) {
            spans
            // The button appears pressed while the time window is a custom period.
            Toggle("Custom Period", systemImage: "calendar", isOn: Binding(
                get: { app.navigation.timeWindow.span == nil },
                set: { _ in choosesPeriod = true }
            ))
            .toggleStyle(.button)
            .labelStyle(.iconOnly)
            .help(app.navigation.timeWindow.span == nil
                ? "Change the period of the graphs and tables (now \(app.navigation.timeWindow.title))"
                : "Choose the start and the end of the period for the graphs and tables")
            .popover(isPresented: $choosesPeriod, arrowEdge: .bottom) {
                PeriodPicker(window: app.navigation.timeWindow)
            }
            if offersLive && app.pageIsLive {
                // Neither more segments nor a separate toolbar item would fit in the toolbar of the narrowest
                // page. This is a `Menu`, because the toolbar does not show the value of a `Picker` with the
                // menu style (macOS 27.0).
                Menu(AxisLengthPicker.shortTitle(of: navigation.liveAxisLength)) {
                    AxisLengthPicker(length: $navigation.liveAxisLength)
                        .pickerStyle(.inline)
                        .labelsHidden()
                }
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .fixedSize()
                .accessibilityLabel("Time Axis")
                .accessibilityValue(Format.duration(seconds: navigation.liveAxisLength.seconds))
                .help("Choose the length of the time axis of the live graphs")
            }
        }
    }

    private var spans: some View {
        Picker("Time Window", selection: segment) {
            if offersLive {
                Text("Live")
                    .help("Show individual pings as they arrive, and the other measurements of the last hour")
                    .tag(Segment?.some(.live))
            }
            ForEach(TimeWindow.Span.allCases) { span in
                // The short label ensures that the picker fits in a narrow window. VoiceOver reads the help
                // text of the segment after it. Do not add a help text to the whole picker, because it would
                // replace those of the segments.
                Text(span.rawValue)
                    .help(app.navigation.hasHistory || !TimeWindow.last(span).isLongerThanLastDay()
                        ? "Show \(TimeWindow.last(span).phrase) in the graphs and tables"
                        : LockedFunction.history.sentence)
                    .tag(Segment?.some(.last(span)))
            }
        }
        .pickerStyle(.segmented)
        .fixedSize()
        .task(id: refusedSpan) {
            refusedSpan = nil
        }
    }

    /// The picker has no selection while the time window is a custom period.
    private var segment: Binding<Segment?> {
        Binding(
            get: {
                refusedSpan.map(Segment.last)
                    ?? (offersLive && app.navigation.isLive ? .live : app.navigation.timeWindow.span.map(Segment.last))
            },
            set: { segment in
                switch segment {
                case .live: app.navigation.showLive()
                case .last(let span):
                    app.navigation.show(.last(span))
                    refusedSpan = app.navigation.timeWindow.span == span ? nil : span
                case nil: break
                }
            }
        )
    }
}
