import AppKit
import SwiftUI

/// The menu of the menu bar item, with the actions that do not require the main window.
struct StatusMenu: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text(app.repairer.card?.headline ?? app.monitor.summary)
        Text(app.monitor.progress ?? "The recording is stopped")
        Divider()
        Button("Repair Internet Connection") {
            fix()
        }
        .disabled(app.repairer.isBusy || app.source == .missing)
        Button("Open Deriba") {
            showWindow()
        }
        Button("Add Note…") {
            showWindow()
            app.navigation.sheet = .note
        }
        .disabled(!app.monitor.isRecording)
        Button(app.monitor.isRecording ? "Stop Recording" : "Start Recording") {
            changeRecording()
        }
        .disabled(app.recorder.isBusy)
        Divider()
        SettingsLink {
            Text("Settings…")
        }
        Divider()
        Button("Quit Deriba") {
            NSApplication.shared.terminate(nil)
        }
    }

    /// During the repair, the menu bar item shows the progress. The window opens only if the repair was not
    /// successful or if the user must make a decision.
    private func fix() {
        Task {
            await app.repairer.fix()
            if app.repairer.card?.state != .done || app.repairer.problem != nil {
                app.navigation.show(.overview)
                showWindow()
            }
        }
    }

    /// Opens the window if the recording did not start or stop, because only the window shows the reason.
    private func changeRecording() {
        Task {
            await app.changeRecording()
            if app.recorder.problem != nil {
                showWindow()
            }
        }
    }

    private func showWindow() {
        openWindow(id: WindowIdentifier.main)
        NSApplication.shared.activate()
    }
}

/// The menu bar item: a symbol for the state of the connection, or the progress of a repair.
struct StatusItemLabel: View {
    let app: AppModel

    var body: some View {
        if let progress = app.repairer.progress {
            Label(progress, systemImage: "wrench.adjustable")
                .labelStyle(.titleAndIcon)
        } else {
            // macOS ignores the accessibility label of the view. VoiceOver reads the description of the image
            // instead.
            Image(nsImage: NSImage(systemSymbolName: app.menuBarSymbolName, accessibilityDescription: "Deriba: \(app.menuBarState)") ?? NSImage())
        }
    }
}

extension AppModel {
    /// The card is newer than the diagnosis, whose measurements arrive once per minute.
    var menuBarSymbolName: String {
        if repairer.card?.isBroken == true {
            return Severity.down.menuBarSymbolName
        }
        return monitor.isRecording ? monitor.severity.menuBarSymbolName : "stop.circle"
    }

    /// The description of the symbol for VoiceOver.
    var menuBarState: String {
        if repairer.card?.isBroken == true {
            return Severity.down.title
        }
        return monitor.isRecording ? monitor.severity.title : "Recording Stopped"
    }
}
