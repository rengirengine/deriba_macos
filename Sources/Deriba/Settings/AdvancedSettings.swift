import AppKit
import SwiftUI

/// The metrics of the recorder and the files that it writes.
struct AdvancedSettings: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Form {
            // The App Store app starts the recorder with fixed options from the bundle.
            if app.recorder.hasOptions {
                MetricsSettings()
            }
            RecorderFiles()
        }
        .formStyle(.grouped)
    }
}

/// The metrics that the recorder provides over HTTP. The user can edit the address only while the switch is
/// off. Turning the switch on applies the address.
private struct MetricsSettings: View {
    private static let usualAddress = "127.0.0.1:9375"

    @Environment(AppModel.self) private var app
    @State private var address = usualAddress

    var body: some View {
        let recorder = app.recorder
        Section {
            Toggle(isOn: Binding(
                get: { recorder.metricsAddress != nil },
                set: { servesMetrics in setAddress(servesMetrics ? address : nil) }
            )) {
                Text("Provide metrics for Prometheus")
                Text("Prometheus and other monitoring programs can then read the results of the latest minute for all targets at the address below.")
            }
            if let metricsAddress = recorder.metricsAddress {
                LabeledContent("Address") {
                    Text(metricsAddress)
                        .textSelection(.enabled)
                }
                .help("Turn off the metrics before you change the address")
            } else {
                TextField("Address", text: $address, prompt: Text(Self.usualAddress))
            }
            if let problem = recorder.problemOfMetrics {
                ProblemLabel(problem)
            }
        } footer: {
            Text("Deriba restarts the recorder as soon as you change this setting.")
        }
        .disabled(recorder.isBusy)
        .task {
            // If a login service is installed, its options contain the address as well.
            await recorder.readLoginService()
        }
        .onChange(of: recorder.metricsAddress, initial: true) { _, metricsAddress in
            address = metricsAddress ?? address
        }
    }

    private func setAddress(_ address: String?) {
        let address = address.map { address in address.trimmingCharacters(in: .whitespaces) }
        Task {
            await app.recorder.setMetricsAddress(address?.isEmpty == true ? Self.usualAddress : address)
        }
    }
}

/// The files of the recorder. The configuration file is in `TargetSettings` instead.
private struct RecorderFiles: View {
    @Environment(AppModel.self) private var app
    @State private var locations: [FileLocation] = []
    @State private var problem: String?

    var body: some View {
        Section("Recorder Files") {
            ForEach(locations) { location in
                LabeledContent {
                    ShowInFinderButton(location: location)
                } label: {
                    Text(location.kind.title)
                    Text(location.path)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help("\(location.path), \(location.chosenBecause)")
                }
            }
            if let problem {
                ProblemLabel(problem)
            }
        }
        .task(id: app.monitor.isRecording) {
            do {
                locations = try await app.retro.fileLocations().filter { location in
                    location.kind != .configuration && location.kind != .other
                }
                problem = nil
            } catch {
                problem = error.sentenceForUser
            }
        }
    }
}

struct ShowInFinderButton: View {
    let location: FileLocation?

    var body: some View {
        Button("Show in Finder") {
            if let location {
                NSWorkspace.shared.activateFileViewerSelecting([location.url])
            }
        }
        .disabled(location?.exists != true)
        .help(location?.exists == false ? "This file does not exist yet" : "Show \(location?.path ?? "the file") in the Finder")
    }
}

extension FileLocation.Kind {
    var title: String {
        switch self {
        case .configuration: "Configuration"
        case .measurements: "Measurements"
        case .eventLog: "Event Log"
        case .daemonLog: "Recorder Log"
        case .other: "Other File"
        }
    }
}
