import AppKit
import ServiceManagement

/// The login agent of the App Store app, which launchd starts on registration and at each login. macOS
/// registers agents only for signed apps, so tests use their own implementation.
@MainActor
protocol LoginAgent {
    /// The build number of the app that contains the agent.
    var build: String { get }
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() async throws
    /// Opens the settings in which the user can allow the agent.
    func openSystemSettings()
    /// Asks the user before the first registration. The App Store does not permit apps to start at login or
    /// to continue in the background without permission.
    func askForPermission() -> Bool
}

struct BundledLoginAgent: LoginAgent {
    /// The file in Contents/Library/LaunchAgents that defines the agent.
    let propertyListName: String

    private var service: SMAppService { .agent(plistName: propertyListName) }

    var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "" }

    var status: SMAppService.Status { service.status }

    func register() throws {
        try service.register()
    }

    func unregister() async throws {
        try await service.unregister()
    }

    func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    func askForPermission() -> Bool {
        let alert = NSAlert()
        alert.messageText = "Start Recording?"
        alert.informativeText = Recorder.sentenceAboutAgent
        alert.addButton(withTitle: "Start")
        alert.addButton(withTitle: "Cancel")
        // The user can start the recording from the menu bar while another app is active.
        NSApplication.shared.activate()
        return alert.runModal() == .alertFirstButtonReturn
    }
}
