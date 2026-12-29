import SwiftUI

/// The menus of the app.
///
/// Items that depend on the state of the app are separate views that read the model in their body, so SwiftUI
/// updates them when the state changes. The app can be open without its main window. Items whose result
/// appears there therefore open it first.
struct AppCommands: Commands {
    let app: AppModel

    var body: some Commands {
        SidebarCommands()
        InspectorCommands()

        CommandGroup(replacing: .appInfo) {
            Button("About Deriba") {
                AboutPanel.show(recorderVersion: app.monitor.status?.daemonVersion)
            }
        }
        // The app has only one main window, so the command for a new item adds a note.
        CommandGroup(replacing: .newItem) {
            NoteCommand(app: app)
        }
        CommandGroup(before: .sidebar) {
            PlaceCommands(app: app)
        }
        CommandMenu("Recording") {
            RecordingCommands(app: app)
        }
        CommandGroup(replacing: .help) {
            HelpCommand()
            if let pages = WebsitePages.ofThisBuild(isFromAppStore: app.license.isFromAppStore) {
                Link("Support", destination: pages.support)
                Link("Privacy", destination: pages.privacy)
            }
        }
    }
}

private struct HelpCommand: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Deriba Help") {
            openWindow(id: WindowIdentifier.help)
        }
        .keyboardShortcut("?")
    }
}

private struct NoteCommand: View {
    let app: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Add Note…") {
            openWindow(id: WindowIdentifier.main)
            app.navigation.sheet = .note
        }
        .keyboardShortcut("n")
        .disabled(!app.monitor.isRecording)
    }
}

/// The items of the View menu: the pages with their keyboard shortcuts, the time window and the options of
/// the graphs.
private struct PlaceCommands: View {
    let app: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ForEach(Place.allCases) { place in
            Button(place.title) {
                openWindow(id: WindowIdentifier.main)
                app.navigation.show(place)
            }
            .keyboardShortcut(place.shortcutDigit.map { digit in KeyboardShortcut(KeyEquivalent(digit)) })
        }
        Divider()
        Menu("Time Window") {
            Toggle("Live", isOn: choice(app.navigation.isLive) {
                app.navigation.showLive()
            })
            ForEach(TimeWindow.Span.allCases) { span in
                Toggle(span.title.capitalized, isOn: choice(!app.navigation.isLive && app.navigation.timeWindow.span == span) {
                    app.navigation.show(.last(span))
                })
            }
            Divider()
            Toggle("Custom Period…", isOn: choice(app.navigation.timeWindow.span == nil) {
                app.navigation.choosesPeriod = true
            })
        }
        Button("Return to Previous Time Window") {
            app.navigation.leaveMoment()
        }
        .keyboardShortcut("[")
        .disabled(app.navigation.choiceBeforeMoment == nil)
        GraphStyleCommand()
            .defaultAppStorage(app.defaults)
        Menu("Time Axis of Live Graphs") {
            ForEach(LiveRows.AxisLength.allCases) { length in
                Toggle(Format.duration(seconds: length.seconds).capitalized, isOn: Binding(
                    get: { app.navigation.liveAxisLength == length },
                    set: { _ in app.navigation.liveAxisLength = length }
                ))
            }
        }
        .disabled(!app.pageIsLive)
        Divider()
    }

    private func choice(_ isPresent: Bool, choose: @escaping @MainActor () -> Void) -> Binding<Bool> {
        Binding(get: { isPresent }, set: { _ in
            openWindow(id: WindowIdentifier.main)
            choose()
        })
    }
}

/// Switches all graphs between 2D and 3D, as `GraphStylePicker` does. The dashboard is always 2D.
private struct GraphStyleCommand: View {
    @AppStorage(Preferences.showsFlatGraphs.key) private var showsFlatGraphs = Preferences.showsFlatGraphs.defaultValue

    var body: some View {
        Toggle("2D Graphs", isOn: $showsFlatGraphs)
            .keyboardShortcut("d")
    }
}

private struct RecordingCommands: View {
    let app: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button(app.monitor.isRecording ? "Stop Recording" : "Start Recording") {
            app.toggleRecording()
        }
        .keyboardShortcut("r")
        .disabled(app.recorder.isBusy)
        Divider()
        Button("Report for Provider…") {
            openWindow(id: WindowIdentifier.main)
            app.navigation.sheet = .providerReport
        }
        .keyboardShortcut("r", modifiers: [.command, .shift])
        Divider()
        Button(AdvisedAction.checkSetup.title) {
            openWindow(id: WindowIdentifier.main)
            app.perform(.checkSetup)
        }
    }
}
