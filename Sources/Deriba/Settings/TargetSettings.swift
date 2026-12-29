import SwiftUI

/// The targets that the recorder measures. The app writes the configuration from this list, and deriba checks
/// it before it applies.
struct TargetSettings: View {
    @Environment(AppModel.self) private var app
    @State private var addsTarget = false

    var body: some View {
        let configuration = app.configuration
        Form {
            if app.source == .missing {
                ProblemLabel(RetroInstallation.sentenceAboutMissingProgram())
            } else if configuration.canEdit {
                Section {
                    LabeledContent {
                        Text("Always measured")
                    } label: {
                        Text("Router")
                        Text("With the measurements of the router, Deriba can determine whether a problem is in your local network or at your internet provider.")
                    }
                    ForEach(configuration.plan.targets) { target in
                        TargetRow(target: target)
                    }
                } header: {
                    Text("Targets")
                } footer: {
                    HStack(alignment: .firstTextBaseline) {
                        Text("The recorder sends pings every second, tests DNS servers and TCP connections every 10 seconds, and loads web pages once a minute. On battery power and in Low Power Mode, all intervals except the one for web pages are five times as long.")
                        Spacer()
                        Button("Add Target…") {
                            addsTarget = true
                        }
                    }
                }
                .disabled(configuration.isApplying)
            } else {
                Section {
                    Text("The recorder measures the targets in the configuration file of your command-line installation. If you want to add or remove targets, edit this file.")
                    ForEach(app.monitor.targets) { target in
                        LabeledContent(target.name.name, value: target.host)
                    }
                    ConfigurationFileRow()
                } header: {
                    Text("Targets")
                } footer: {
                    HStack {
                        Spacer()
                        ManageInAppButton()
                    }
                }
            }
            if app.source != .missing, let problem = configuration.problem {
                Section {
                    ProblemLabel(problem)
                }
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $addsTarget) {
            AddTargetSheet()
        }
    }
}

/// Replaces a configuration file that the user has written, so the user can manage the targets and the alerts
/// in the app. The app asks for confirmation first.
struct ManageInAppButton: View {
    @Environment(AppModel.self) private var app
    @State private var asks = false

    var body: some View {
        let configuration = app.configuration
        if let copy = configuration.placeOfCopy {
            Button("Manage the Targets in the App…") {
                asks = true
            }
            .disabled(configuration.isApplying)
            .confirmationDialog("Replace Your Configuration File?", isPresented: $asks) {
                Button("Copy and Replace the File") {
                    Task {
                        await configuration.takeOver()
                        await app.monitor.read(storedDataChanged: true)
                    }
                }
            } message: {
                Text("""
                Deriba will measure \(Format.list(["your router"] + configuration.plan.targets.map(\.name))). You can change these targets and the alerts in the \
                settings of the app, while all other settings of your file no longer apply. A copy of your file remains in the same folder \
                under the name \(copy.lastPathComponent).
                """)
            }
        }
    }
}

/// The location of the configuration file that the user manages, and a button that loads the edited file into
/// the recorder.
struct ConfigurationFileRow: View {
    @Environment(AppModel.self) private var app
    @State private var file: FileLocation?
    @State private var answer: String?
    @State private var isReloading = false

    var body: some View {
        LabeledContent {
            HStack {
                ShowInFinderButton(location: file)
                Button("Reload File", action: reload)
                    .disabled(isReloading || !app.monitor.isRecording)
                    .help(app.monitor.isRecording
                        ? "Load the edited configuration file into the recorder"
                        : "The recorder loads the file as soon as you start the recording")
            }
        } label: {
            Text("Configuration File")
            SentenceText(SentenceText.complete(answer ?? "After you edit this file, click Reload File so that the recorder uses your changes."), font: .subheadline)
        }
        .task {
            file = try? await app.retro.fileLocations().first { location in location.kind == .configuration }
        }
    }

    private func reload() {
        isReloading = true
        Task {
            defer { isReloading = false }
            do {
                answer = try await app.retro.reload().text
                await app.monitor.read(storedDataChanged: true)
            } catch {
                answer = error.sentenceForUser
            }
        }
    }
}

private struct TargetRow: View {
    let target: PlannedTarget
    @Environment(AppModel.self) private var app

    var body: some View {
        LabeledContent {
            HStack(spacing: 12) {
                if target.method == .ping {
                    Toggle("Record Route", isOn: recordsRoute)
                        .toggleStyle(.checkbox)
                        .help("Also record the IP addresses of all responding routers along the path to this target, the round-trip times to these routers and changes to the route")
                }
                Button("Remove \(target.name)", systemImage: "minus.circle") {
                    let identifier = target.id
                    app.changePlan { plan in
                        plan.targets.removeAll { target in target.id == identifier }
                    }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Stop measuring \(target.name) without deleting its earlier measurements")
            }
        } label: {
            Text(target.name)
            Text("\(target.host) (\(target.methodTitle))")
        }
    }

    private var recordsRoute: Binding<Bool> {
        let app = self.app
        let identifier = target.id
        return Binding(
            get: { app.configuration.plan.targets.first { target in target.id == identifier }?.recordsRoute ?? false },
            set: { value in
                app.changePlan { plan in
                    if let index = plan.targets.firstIndex(where: { target in target.id == identifier }) {
                        plan.targets[index].recordsRoute = value
                    }
                }
            }
        )
    }
}

private struct AddTargetSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var target = PlannedTarget(name: "", host: "")
    @State private var problem: String?
    @State private var isAdding = false

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $target.name, prompt: Text("Example"))
                TextField("Host", text: $target.host, prompt: Text("example.com or 192.0.2.1"))
                MethodFields(target: $target)
            } header: {
                Text("New Target")
            } footer: {
                Text(explanation)
            }
            if let problem {
                Section {
                    ProblemLabel(problem)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 440, height: 370)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") {
                    if problem != nil {
                        app.configuration.dismissProblem()
                    }
                    dismiss()
                }
                .disabled(isAdding)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Add", action: add)
                    .disabled(target.name.isEmpty || target.host.isEmpty || isAdding)
            }
        }
        // Closing the sheet would not cancel the change.
        .interactiveDismissDisabled(isAdding)
    }

    private var explanation: String {
        let target = target.withHostOfAddress ?? target
        let host = target.host
        return switch target.method {
        case .ping: "The recorder pings the host every second and measures the time until the reply arrives. If you turn on Record Route, it also records the IP addresses of all responding routers along the path to the host, the round-trip times to these routers and changes to the route."
        case .webPage: "The recorder loads \(target.urlFormat.replacing("%host%", with: host.isEmpty ? "host" : host)) and measures the time until the web page has arrived."
        case .tcpConnection: "The recorder opens a TCP connection to port \(target.port) of \(host.isEmpty ? "the host" : host) and measures the time until the connection is established. You can also use this method for hosts that do not respond to pings."
        case .dnsQuery: "The recorder sends a query for \(target.lookup.isEmpty ? "a host name" : target.lookup) to the DNS server\(host.isEmpty ? "" : " \(host)") and measures the time until the response arrives."
        }
    }

    /// If deriba rejects the new configuration, the sheet remains open and shows the problem.
    private func add() {
        guard var newTarget = target.withHostOfAddress else {
            show("Deriba could not find the name of the host in this address. Enter only the host name, such as example.com, without https://.")
            return
        }
        if newTarget.method != .ping {
            newTarget.recordsRoute = false
            newTarget.usesIPv6 = false
        }
        isAdding = true
        Task {
            defer { isAdding = false }
            let configuration = app.configuration
            await configuration.change { plan in
                plan.targets.append(newTarget)
            }
            if let problem = configuration.problem {
                show(problem)
            } else {
                dismiss()
                await app.readChangedPlan()
            }
        }
    }

    private func show(_ problem: String) {
        self.problem = problem
        VoiceOver.speak(problem)
    }
}
