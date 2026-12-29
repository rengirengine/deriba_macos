import SwiftUI

/// The app of Deriba, which finds and repairs network problems of this Mac.
///
/// The measurements come from the recorder, a background program that does not depend on the app.
@main
struct DeribaApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var app: AppModel
    @AppStorage private var showsMenuBarItem: Bool

    init() {
        let app = AppModel()
        app.monitor.start()
        app.repairer.start()
        app.license.start()
        Task {
            await app.monitor.read()
            await app.recorder.restartAfterUpdate()
        }
        _app = State(initialValue: app)
        let preference = Preferences.showsMenuBarItem
        _showsMenuBarItem = AppStorage(wrappedValue: preference.defaultValue, preference.key, store: app.defaults)
        delegate.defaults = app.defaults
    }

    var body: some Scene {
        Window("Deriba", id: WindowIdentifier.main) {
            // Do not set a minimum size for the window. Each page sets one for its content
            // (`smallestPageSize`), and the window adds the width of its other columns.
            MainWindow()
                .environment(app)
                .defaultAppStorage(app.defaults)
        }
        .defaultSize(width: 1_120, height: 740)
        .commands {
            AppCommands(app: app)
        }

        // The Window menu and the Targets page open it.
        Window("Ping", id: WindowIdentifier.ping) {
            PingWindow()
                .environment(app)
                .defaultAppStorage(app.defaults)
        }
        .defaultSize(width: 900, height: 760)
        .defaultLaunchBehavior(.suppressed)

        Window("Deriba Help", id: WindowIdentifier.help) {
            HelpWindow(isFromAppStore: app.license.isFromAppStore)
        }
        .defaultSize(width: 820, height: 600)
        .defaultLaunchBehavior(.suppressed)
        .commandsRemoved()

        MenuBarExtra(isInserted: $showsMenuBarItem) {
            StatusMenu()
                .environment(app)
        } label: {
            StatusItemLabel(app: app)
        }

        Settings {
            SettingsView()
                .environment(app)
                .defaultAppStorage(app.defaults)
        }
    }
}
