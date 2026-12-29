import SwiftUI

/// The settings window. Each change applies immediately.
///
/// To add a group of settings, add a case to `Navigation.SettingsPane` and its view to `form(of:)`.
///
/// The tabs are in the content of the window and not in its toolbar. In a toolbar, macOS 27.0 draws a square
/// of glass around the selected item and a gray band behind the toolbar while the form scrolls.
struct SettingsView: View {
    private typealias Pane = Navigation.SettingsPane

    @Environment(AppModel.self) private var app
    /// The panes that the user has opened. They remain in the view hierarchy. Otherwise, entered text and
    /// test results would disappear when the user selects another tab. A new window begins with the pane that was
    /// selected last, so `body` always adds the selected one.
    @State private var openedPanes: Set<Pane> = [.general]

    private var pane: Pane { app.navigation.settingsPane }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(Pane.allCases) { pane in
                    tab(of: pane)
                }
            }
            .padding(.bottom, 4)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Settings")
            ZStack {
                ForEach(Pane.allCases.filter(openedPanes.union([pane]).contains)) { pane in
                    form(of: pane)
                        .opacity(pane == self.pane ? 1 : 0)
                        .disabled(pane != self.pane)
                        .accessibilityHidden(pane != self.pane)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 540, height: 500)
        .navigationTitle(pane.rawValue)
        .hidesToolbarBand()
    }

    @ViewBuilder
    private func form(of pane: Pane) -> some View {
        switch pane {
        case .general: GeneralSettings()
        case .targets: TargetSettings()
        case .notifications: NotificationSettings()
        case .advanced: AdvancedSettings()
        }
    }

    private func symbolName(of pane: Pane) -> String {
        switch pane {
        case .general: "gearshape"
        case .targets: Place.targets.symbolName
        case .notifications: "bell"
        case .advanced: "gearshape.2"
        }
    }

    private func tab(of pane: Pane) -> some View {
        Button {
            openedPanes.insert(pane)
            app.navigation.settingsPane = pane
        } label: {
            VStack(spacing: 3) {
                Image(systemName: symbolName(of: pane))
                    .font(.system(size: 20))
                    .frame(height: 24)
                Text(pane.rawValue)
                    .font(.subheadline)
            }
            .foregroundStyle(pane == self.pane ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(pane == self.pane ? .isSelected : [])
    }
}

private struct GeneralSettings: View {
    @Environment(AppModel.self) private var app
    @AppStorage(Preferences.showsMenuBarItem.key) private var showsMenuBarItem = Preferences.showsMenuBarItem.defaultValue

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $showsMenuBarItem) {
                    Text("Show Deriba in the menu bar")
                    Text("You can then see the state of your internet connection and start a repair while the window of Deriba is closed.")
                }
                if app.recorder.hasOptions {
                    StartsAtLoginToggle()
                }
            } footer: {
                Text(app.recorder.hasOptions
                    ? "The recording continues after you close the window, hide the menu bar item or quit Deriba." : Recorder.sentenceAboutAgent)
            }
            // These settings require the deriba program. If it is missing, the section below says so.
            if app.source != .missing {
                LicenseAndConnections()
            }
            Section("Recorder") {
                LabeledContent("Measurements", value: source)
                if let status = app.monitor.status {
                    LabeledContent("Recording Since", value: Format.dayAndTime(status.startedAt))
                    LabeledContent("Configuration File") {
                        Text(status.configurationPath)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                            .help(status.configurationPath)
                    }
                } else {
                    LabeledContent("State", value: "The recording is stopped")
                }
            }
        }
        .formStyle(.grouped)
    }

    private var source: String {
        switch app.source {
        case .bundle: "From the recorder in this app"
        case .commandLine: "From the command-line installation of deriba"
        case .demonstration: "Invented for this demonstration"
        case .missing: "The app could not find the program deriba"
        }
    }
}

/// The license, and the connections to a language model and to a company.
struct LicenseAndConnections: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        LicenseSettings()
        LanguageModelSettings()
        // The App Store app does not support connections to a company.
        if !app.license.isFromAppStore {
            CompanySettings()
        }
    }
}

/// Turning this on installs a login service. launchd then starts the recorder immediately and at each login.
private struct StartsAtLoginToggle: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let recorder = app.recorder
        Toggle(isOn: Binding(
            get: { recorder.startsAtLogin ?? false },
            set: { startsAtLogin in
                Task {
                    await recorder.setStartsAtLogin(startsAtLogin)
                }
            }
        )) {
            Text("Start recording at login")
            Text(caption)
        }
        .disabled(recorder.startsAtLogin == nil || recorder.isBusy)
        .task {
            await recorder.readLoginService()
        }
        if let problem = recorder.problemOfLoginService {
            ProblemLabel(problem)
        }
    }

    private var caption: String {
        let purpose = "The recorder, a background program, then measures your internet connection from the moment you log in."
        let startsNow = app.recorder.startsAtLogin == false && !app.monitor.isRecording
        return startsNow ? purpose + " The recording also starts immediately when you turn on this setting." : purpose
    }
}

struct NotificationSettings: View {
    /// The alerts are loaded again when one of these values changes.
    private struct SourceOfRules: Hashable {
        let canEdit: Bool
        let planned: [PlannedAlertRule]
        /// Increases when the recorder loads a configuration.
        let configurationCount: Int
    }

    @Environment(AppModel.self) private var app
    @State private var testResult: String?
    @State private var isTesting = false
    /// The alerts in the configuration file, or nil if they could not be read.
    @State private var rules: [AlertRule]?

    var body: some View {
        let configuration = app.configuration
        Form {
            if app.source == .missing {
                ProblemLabel(RetroInstallation.sentenceAboutMissingProgram())
            } else {
                if configuration.canEdit {
                    Section {
                        Toggle("Packet loss", isOn: binding(\.notifiesAboutPacketLoss))
                        Toggle("High latency", isOn: binding(\.notifiesAboutLatency))
                        LabeledContent("Round-trip time limit") {
                            NumberField(title: "Round-trip time limit", value: latencyLimit, range: 10...5_000, step: 10, unit: "ms", width: 64)
                        }
                        .disabled(!configuration.plan.notifiesAboutLatency)
                    } header: {
                        Text("Notify About")
                    } footer: {
                        Text("""
                        Deriba sends a notification about packet loss when a target loses at least 10% of its pings in three consecutive minutes, or in three minutes with at most one other minute between two of them. For DNS queries and TCP connections, the limit is 20%.

                        High latency means that the median round-trip time to a target was above your limit for five consecutive minutes. The limit does not apply to web pages.
                        """)
                    }
                    .disabled(configuration.isApplying)
                    AlertRuleSettings()
                } else {
                    // The user manages this configuration file, so `configuration.plan` does not describe its
                    // alerts.
                    ConfiguredAlertRules(rules: rules)
                }
                if let problem = configuration.problem {
                    Section {
                        ProblemLabel(problem)
                    }
                }
                Section {
                    LabeledContent {
                        // A click tests all alerts, and the menu tests a single one.
                        Menu("Send Test Notification") {
                            ForEach(rules ?? []) { rule in
                                Button("Only \(rule.alertName)") {
                                    sendTest(ofAlert: rule.alertName)
                                }
                            }
                        } primaryAction: {
                            sendTest()
                        }
                        .fixedSize()
                        .disabled(isTesting || !app.monitor.isRecording || rules?.isEmpty == true)
                    } label: {
                        Text("Test")
                        SentenceText(SentenceText.complete(testResult ?? descriptionOfTest), font: .subheadline)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .task(id: SourceOfRules(
            canEdit: configuration.canEdit, planned: configuration.plan.alertRules, configurationCount: app.monitor.configurationCount
        )) {
            rules = try? await app.retro.alertRules()
        }
    }

    private var descriptionOfTest: String {
        if rules?.isEmpty == true {
            return "Add an alert to the configuration file before you send a test notification."
        }
        return app.monitor.isRecording
            ? "You receive one notification for each alert. To test only one of them, select it in the menu of the button."
            : "Start the recording before you test the notifications, because the recorder sends them."
    }

    private func binding(_ keyPath: any WritableKeyPath<MeasurementPlan, Bool> & Sendable) -> Binding<Bool> {
        let app = self.app
        return Binding(
            get: { app.configuration.plan[keyPath: keyPath] },
            set: { value in
                app.changePlan { plan in
                    plan[keyPath: keyPath] = value
                }
            }
        )
    }

    private var latencyLimit: Binding<Int> {
        let app = self.app
        return Binding(
            get: { app.configuration.plan.latencyLimitMilliseconds },
            set: { value in
                app.changePlan { plan in
                    plan.latencyLimitMilliseconds = value
                }
            }
        )
    }

    private func sendTest(ofAlert name: String? = nil) {
        isTesting = true
        Task {
            defer { isTesting = false }
            let result: String
            do {
                result = try await app.retro.sendTestAlert(named: name).sentences(ofAlert: name).joined(separator: " ")
            } catch {
                result = error.sentenceForUser
            }
            testResult = result
            VoiceOver.speak(result)
        }
    }
}
