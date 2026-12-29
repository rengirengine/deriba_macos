import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// The settings of the app. The demonstration uses other settings than the user (see `AppModel.defaults`).
    var defaults: UserDefaults = .standard

    func applicationDidFinishLaunching(_ notification: Notification) {
        ColumnTitles.ignorePressesWithoutOrder()
        // A build with `swift run` has no app bundle. macOS shows its window and its menus only with the
        // activation policy `regular`.
        if Bundle.main.bundleIdentifier == nil {
            NSApplication.shared.setActivationPolicy(.regular)
            NSApplication.shared.activate()
            NSApplication.shared.applicationIconImage = AboutPanel.logoWithoutBundle
        }
    }

    /// Ends the deriba commands that are still running. The recorder continues.
    func applicationWillTerminate(_ notification: Notification) {
        ProcessRetroRunner.endRunningCommands()
    }

    /// The app remains open without a window while its menu bar item is visible. The recorder does not depend
    /// on the app.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        let preference = Preferences.showsMenuBarItem
        let showsMenuBarItem = defaults.object(forKey: preference.key) as? Bool ?? preference.defaultValue
        return !showsMenuBarItem
    }
}
