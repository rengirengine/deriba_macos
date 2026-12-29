import SwiftUI

/// The This Mac page: the traffic of this Mac, the response of the targets under load, and a load test that
/// produces such traffic on request.
struct ThisMacPlace: View {
    @Environment(AppModel.self) private var app
    @State private var live = LiveLink()
    @State private var asksToTest = false
    /// Both graphs mark traffic at or above this data rate as busy.
    @AppStorage(Preferences.busyLimit.key) private var busyLimit = Preferences.busyLimit.defaultValue

    var body: some View {
        PlacePage {
            GraphSlot(TrafficGraph(live: live, busyLimit: busyLimit))
            VStack(alignment: .leading, spacing: 14) {
                GraphSlot(LoadGraph(test: app.loadTester.result, isTesting: app.loadTester.isTesting, busyLimit: busyLimit))
                loadTest
            }
            // Targets on this Mac itself, such as its loopback address.
            ForEach(app.monitor.targets(at: .thisMac)) { target in
                SmokeSlot(SmokeGraph(target: target))
            }
            Connection()
        }
        .taskInOpenWindow {
            await live.follow(with: app.retro)
        }
        .confirmationDialog("Test the Connection Under Load?", isPresented: $asksToTest) {
            Button("Start Test") {
                app.loadTester.start()
            }
        } message: {
            Text("For about 20 seconds, Deriba sends and receives data at the full speed of your internet connection. If your internet plan has a data limit, the transferred data counts toward this limit.")
        }
    }

    @ViewBuilder
    private var loadTest: some View {
        HStack(spacing: 10) {
            if app.loadTester.isTesting {
                ProgressView()
                    .controlSize(.small)
                Text("Testing the connection under load…")
                Button("Cancel") {
                    app.loadTester.cancel()
                }
            } else {
                Button("Test Connection Under Load…") {
                    asksToTest = true
                }
            }
            Spacer()
            Picker("Limit for Busy Minutes", selection: $busyLimit) {
                ForEach(BusyLimit.allCases) { limit in
                    Text(Format.bitsPerSecondBesideAxis(limit.bitsPerSecond)).tag(limit)
                }
            }
            .fixedSize()
            .help("Minutes count as busy if this Mac received or sent data at this rate or faster")
        }
        if let problem = app.loadTester.problem {
            ProblemLabel(problem)
        }
        if let test = app.loadTester.result {
            Facts([
                Fact("Time of the Test", Format.dayAndTime(test.endedAt)),
                Fact("Download", test.receivedBitsPerSecond.map(Format.bitsPerSecond)),
                Fact("Upload", test.sentBitsPerSecond.map(Format.bitsPerSecond)),
                Fact("Idle Round-Trip Time", test.baseRoundTripTimeMilliseconds.map(Format.milliseconds)),
                Fact("Round-Trip Time Under Load", test.loadedRoundTripTimeMilliseconds.map(Format.milliseconds)),
                Fact("Responsiveness", test.responsivenessRoundTripsPerMinute.map { value in
                    "\(Format.number(value)) round trips per minute"
                }),
            ])
            if !test.recorded, !test.recordProblem.isEmpty {
                SentenceText(SentenceText.complete(test.recordProblem))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// The current interface and network.
private struct Connection: View {
    var body: some View {
        Loaded(id: "connection", usesTimeWindow: false) { retro, window in
            try await retro.link(window)
        } content: { state in
            if let link = state.value {
                PageSection("Current Connection") {
                    Facts([
                        Fact("Network Interface", link.interfaceName),
                        Fact("Network", link.network),
                        Fact("VPN Tunnel", link.tunnelInterfaceNames.isEmpty ? nil : Format.list(link.tunnelInterfaceNames)),
                    ])
                }
            }
        }
    }
}
