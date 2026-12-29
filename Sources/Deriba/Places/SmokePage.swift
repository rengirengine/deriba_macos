import SwiftUI

/// A page with the Smoke graph of each target of a place. The graphs have the order of the configuration, so
/// each graph keeps its position.
struct SmokePage<Header: View>: View {
    let place: Place
    /// The title if the configuration has no target at the place.
    let emptyTitle: String
    let emptyDescription: String
    @ViewBuilder let header: Header
    @Environment(AppModel.self) private var app

    var body: some View {
        let targets = app.monitor.targets(at: place)
        if targets.isEmpty {
            PageWithoutTargets {
                ContentUnavailableView(emptyTitle, systemImage: place.symbolName, description: Text(emptyDescription))
            }
        } else {
            PlacePage {
                header
                ForEach(targets) { target in
                    SmokeSlot(SmokeGraph(target: target))
                }
            }
        }
    }
}

extension SmokePage where Header == EmptyView {
    init(place: Place, emptyTitle: String, emptyDescription: String) {
        self.init(place: place, emptyTitle: emptyTitle, emptyDescription: emptyDescription) {
            EmptyView()
        }
    }
}

/// Replaces the graphs of a page while the targets are loading, if Deriba cannot list them, or if none of
/// them belongs to the page.
struct PageWithoutTargets<Explanation: View>: View {
    /// Shown if none of the targets belongs to the page.
    @ViewBuilder let explanation: Explanation
    @Environment(AppModel.self) private var app

    var body: some View {
        LoadStateView(state: state) { _ in
            explanation
        }
    }

    /// The diagnosis contains the list of the targets.
    private var state: LoadState<DiagnoseDocument> {
        if let problem = app.monitor.diagnosisProblem {
            return .failed(problem)
        }
        return app.monitor.diagnosis.map(LoadState.loaded) ?? .loading
    }
}

struct LocalNetworkPlace: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        SmokePage(
            place: .localNetwork,
            emptyTitle: "Your Local Network Is Not Measured",
            emptyDescription: app.configuration.canEdit
                ? "To determine whether a problem is in your local network, add your router or another device of this network to the targets in the settings."
                : "To determine whether a problem is in your local network, add your router or another device of this network to the configuration file and reload the file."
        )
    }
}

struct InternetPlace: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        SmokePage(
            place: .internet,
            emptyTitle: "Your Internet Connection Is Not Measured",
            emptyDescription: app.configuration.canEdit
                ? "Add a server on the internet to the targets in the settings. The recorder then measures the round-trip times to this server and counts the lost pings."
                : "Add a server on the internet to the configuration file and reload the file. The recorder then measures the round-trip times to this server and counts the lost pings."
        ) {
            VersionsOfIP()
        }
    }
}

/// Compares IPv4 with IPv6 if the configuration contains targets for each of them. A difference indicates a
/// problem with one of the two versions.
private struct VersionsOfIP: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Loaded(id: "versions of IP") { retro, window in
            try await retro.report(window).ipVersions
        } content: { state in
            if let versions = state.value, versions.count > 1 {
                PageSection("IPv4 and IPv6", detail: app.windowOfStoredParts) {
                    Facts(versions.map { version in
                        Fact("IPv\(version.ipVersion)", description(of: version))
                    })
                }
            }
        }
    }

    private func description(of version: IPVersionSummary) -> String {
        let targets = Format.count(version.targetCount, "target", "targets")
        guard version.targetsWithData > 0 else {
            return "\(targets), not measured in this time window"
        }
        let median = Format.milliseconds(version.medianMillisecondsAverage)
        let loss = Format.percent(version.lossPercentAverage)
        return "\(targets), median round-trip time \(median), packet loss \(loss)"
    }
}
