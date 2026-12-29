import AppKit

enum AboutPanel {
    /// The version of a build with `swift run`, which has no app bundle. It must match MARKETING_VERSION in
    /// AppStore/Deriba.xcconfig.
    static let versionWithoutBundle = "1.0"

    /// The panel shows the version of the recorder in parentheses, because it can differ from the version of
    /// the app.
    @MainActor
    static func show(recorderVersion: String?) {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        var options: [NSApplication.AboutPanelOptionKey: Any] = [
            .applicationName: "Deriba",
            .applicationVersion: version ?? versionWithoutBundle,
            .version: recorderVersion ?? "",
        ]
        if Bundle.main.bundleIdentifier == nil {
            options[.applicationIcon] = logoWithoutBundle
        }
        NSApplication.shared.orderFrontStandardAboutPanel(options: options)
        NSApplication.shared.activate()
    }

    /// The logo for a build without an app bundle, for which macOS does not find an icon. The image was
    /// exported from AppStore/AppIcon.icon with Icon Composer.
    @MainActor
    static var logoWithoutBundle: NSImage? {
        Bundle(url: Bundle.main.bundleURL.appending(path: "Deriba_Deriba.bundle"))?
            .image(forResource: "AppIcon")
    }
}
