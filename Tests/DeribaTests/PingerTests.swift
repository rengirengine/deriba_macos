import AppKit
import SwiftUI
import Synchronization
import Testing
@testable import Deriba

/// Tests the measurements of the Ping window.
///
/// The main actor also draws the pictures of other tests, which can take a minute. Therefore, these tests
/// have a longer time limit.
@Suite("The pinger and its window", .stopsHang)
@MainActor
struct PingerTests {
    private let retro = Retro(runner: DemoRetroRunner())

    /// Waits until the condition is true. The time limit of the test ends the wait if this never happens.
    private func wait(until condition: () -> Bool) async throws {
        while !condition() {
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    @Test("The pinger measures each host of its list once")
    func hosts() {
        let pinger = Pinger(retro: retro)
        #expect(!pinger.canStart)
        pinger.target.host = " 1.1.1.1, example.org  1.1.1.1\n"
        #expect(pinger.hosts == ["1.1.1.1", "example.org"])
        #expect(pinger.canStart)
    }

    @Test("The result stays after Stop, and the next measurement begins without it")
    func measurement() async throws {
        let pinger = Pinger(retro: retro)
        pinger.target.host = "1.1.1.1"
        pinger.start()
        #expect(pinger.isMeasuring)
        #expect(!pinger.canStart)
        try await wait { pinger.rows?.hosts.first?.series.rows.isEmpty == false }
        pinger.stop()
        try await wait { !pinger.isMeasuring }
        let rows = try #require(pinger.rows)
        #expect(rows.hosts.map(\.id) == ["1.1.1.1"])
        #expect(pinger.problem == nil)
        pinger.start()
        #expect(pinger.rows == nil)
        try await wait { pinger.rows != nil }
        #expect(try #require(pinger.rows).started > rows.started)
        pinger.stop()
    }

    @Test("The window says why Deriba could not measure, keeps what it measured before, and forgets both with the next start")
    func failure() async throws {
        let live = DemoLive(started: .now, hosts: ["1.1.1.1"], probeType: "ICMP", intervalSeconds: 1)
        let lines = try ([live.startLine] + live.lines(ofUpdate: 0)).map { line in
            String(decoding: try JSONSerialization.data(withJSONObject: line), as: UTF8.self)
        }
        try await withApp(script: """
            cat "$XDG_STATE_HOME/lines"
            echo "deriba: the permission is missing" >&2
            exit 1
            """) { app, folder in
            try Data(lines.map { line in line + "\n" }.joined().utf8).write(to: folder.appending(path: "lines"))
            let window = window(of: app)
            let view = try #require(window.contentView)
            app.pinger.target.host = "1.1.1.1"
            app.pinger.start()
            try await wait { !app.pinger.isMeasuring }
            window.layoutIfNeeded()
            #expect(words(in: view).contains("The permission is missing."))
            // The packet loss in the table row of the host.
            #expect(words(in: view).contains(Format.percent(0)))
            app.pinger.start()
            window.layoutIfNeeded()
            #expect(!words(in: view).contains("The permission is missing."))
            #expect(!words(in: view).contains(Format.percent(0)))
        }
    }

    @Test("A measurement with a wrong setting does not begin, and the window says why until the next start or target")
    func wrongSetting() async throws {
        let target = try #require(try await retro.diagnose().targets.first)
        let pinger = Pinger(retro: retro)
        pinger.target.host = "192.0.2.1"
        pinger.target.method = .tcpConnection
        pinger.target.port = 70_000
        pinger.start()
        #expect(!pinger.isMeasuring)
        #expect(pinger.problem == "The port must be between 1 and 65535.")
        await pinger.prepare(for: target)
        #expect(pinger.problem == nil)
    }

    @Test("A line that the app cannot read ends the measurement with a sentence")
    func unreadableLine() async throws {
        let live = DemoLive(started: .now, hosts: ["1.1.1.1"], probeType: "ICMP", intervalSeconds: 1)
        let pinger = Pinger(retro: Retro(runner: RunnerWithLines(lines: [
            try JSONSerialization.data(withJSONObject: live.startLine.adding(["notes": NSNull()])),
        ])))
        pinger.target.host = "1.1.1.1"
        pinger.start()
        try await wait { !pinger.isMeasuring }
        #expect(pinger.rows == nil)
        #expect(pinger.problem?.hasSuffix("the field notes has an unexpected value.") == true)
    }

    @Test("The pinger takes the method of a target")
    func preparation() async throws {
        let pinger = Pinger(retro: retro)
        let targets = try await retro.diagnose().targets
        let page = try #require(targets.first { target in target.probeName == "Curl" })
        await pinger.prepare(for: page)
        #expect(pinger.target.method == .webPage)
        #expect(pinger.hosts == [page.host])
        let route = try #require(targets.first { target in target.probeName == "Traceroute" })
        await pinger.prepare(for: route)
        #expect(pinger.target.probeType == "Traceroute")
    }

    /// The demonstration with a page that has a URL of its own. It records the commands of the measurements.
    private final class RunnerWithURL: RetroRunning {
        static let url = "https://%host%/health?token=X"
        let commands = Mutex<[RetroCommand]>([])
        private let demonstration = DemoRetroRunner()

        func output(of command: RetroCommand) async throws -> Data {
            let output = try await demonstration.output(of: command)
            return Data(String(decoding: output, as: UTF8.self).replacing(#"https:\/\/%host%\/"#, with: Self.url).utf8)
        }

        func lines(of command: RetroCommand) -> AsyncThrowingStream<Data, any Error> {
            commands.withLock { commands in commands.append(command) }
            return AsyncThrowingStream { continuation in continuation.finish() }
        }
    }

    @Test("Only the host of a target is requested with the URL of this target")
    func urlOfTarget() async throws {
        let runner = RunnerWithURL()
        let pinger = Pinger(retro: Retro(runner: runner))
        let page = try #require(try await retro.diagnose().targets.first { target in target.probeName == "Curl" })
        await pinger.prepare(for: page)
        for (host, url) in [
            (page.host, RunnerWithURL.url), ("example.org", PlannedTarget.standardURLFormat),
            ("\(page.host) example.org", PlannedTarget.standardURLFormat), (page.host, RunnerWithURL.url),
        ] {
            pinger.target.host = host
            pinger.start()
            try await wait { !pinger.isMeasuring }
            let command = try #require(runner.commands.withLock { commands in commands.last })
            #expect(command.arguments.contains("urlformat=\(url)"), "\(command)")
        }
    }

    @Test("A target fills the form also during a measurement, which goes on")
    func preparationDuringMeasurement() async throws {
        let pinger = Pinger(retro: retro)
        let page = try #require(try await retro.diagnose().targets.first { target in target.probeName == "Curl" })
        pinger.target.host = "192.0.2.1"
        pinger.start()
        try await wait { pinger.rows != nil }
        await pinger.prepare(for: page)
        #expect(pinger.isMeasuring)
        #expect(pinger.rows?.hosts.map(\.id) == ["192.0.2.1"])
        // The next measurement uses the target.
        #expect(pinger.hosts == [page.host])
        #expect(pinger.target.method == .webPage)
        pinger.stop()
        try await wait { !pinger.isMeasuring }
        // After the measurement, the preparation for a target removes the result of another host.
        await pinger.prepare(for: page)
        #expect(pinger.rows == nil)
    }

    @Test("The settings of a target do not disturb a measurement that began before they arrived")
    func lateSettings() async throws {
        let pinger = Pinger(retro: retro)
        let target = try #require(try await retro.diagnose().targets.first)
        pinger.target.host = "192.0.2.1"
        let preparation = Task { await pinger.prepare(for: target) }
        // The preparation begins and waits for the settings from Deriba.
        await Task.yield()
        pinger.start()
        await preparation.value
        #expect(pinger.hosts == ["192.0.2.1"])
        pinger.stop()
    }

    /// The Ping window. It never appears on the screen.
    private func window(of app: AppModel) -> NSWindow {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 900, height: 760), styleMask: .titled, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: PingWindow().environment(app).environment(\.accessibilityEnabled, true))
        window.layoutIfNeeded()
        return window
    }

    /// The page of a measurement, without the surrounding scroll view.
    private func page(of rows: LiveRows, app: AppModel, playhead: Playhead = Playhead(), width: CGFloat = 852) -> NSView {
        let page = NSHostingView(rootView: MeasurementView(rows: rows).frame(width: width)
            .environment(app).environment(playhead).environment(\.accessibilityEnabled, true))
        page.frame.size = page.fittingSize
        page.layoutSubtreeIfNeeded()
        return page
    }

    @Test("The page shows the notes of Deriba, and its table says that the last ping was lost")
    func notes() throws {
        let app = AppModel(arguments: ["--demo"], installation: nil, defaults: MemoryDefaults())
        let live = DemoLive(started: .now, hosts: ["192.0.2.1"], probeType: "ICMP", intervalSeconds: 1)
        var rows = LiveRows(LiveStart(started: live.started, notes: ["the route needs another permission"], targets: [
            LiveStart.Target(targetIdentifier: "192.0.2.1", probeType: "ICMP", intervalSeconds: 1, resolutionSeconds: 1, routeResolutionSeconds: nil),
        ]))
        try rows.add(0..<5, of: live)
        let words = words(in: page(of: rows, app: app))
        #expect(words.contains("The route needs another permission."))
        #expect(words.contains("Lost"))
    }

    @Test("A selected router has a graph of its own")
    func selectedRouter() throws {
        let app = AppModel(arguments: ["--demo"], installation: nil, defaults: MemoryDefaults())
        let live = DemoLive(started: .now, hosts: ["1.1.1.1"], probeType: "Traceroute", intervalSeconds: 1)
        let page = try page(of: LiveRows(of: live, updates: 5), app: app)
        #expect(!words(in: page).contains("Router at Hop 2, Smoke graph"))
        try #require(tables(in: page).last).selectRowIndexes([1], byExtendingSelection: false)
        page.layoutSubtreeIfNeeded()
        #expect(words(in: page).contains("Router at Hop 2, Smoke graph"))
    }

    @Test("The blade leaves the graphs when their time axis changes")
    func changedAxis() throws {
        let app = AppModel(arguments: ["--demo"], installation: nil, defaults: MemoryDefaults())
        let live = DemoLive(started: .now, hosts: ["1.1.1.1"], probeType: "ICMP", intervalSeconds: 1)
        let playhead = Playhead()
        let page = try page(of: LiveRows(of: live, updates: 5), app: app, playhead: playhead)
        playhead.moment = live.started
        page.layoutSubtreeIfNeeded()
        #expect(playhead.moment != nil)
        app.pinger.axisLength = .fiveMinutes
        page.layoutSubtreeIfNeeded()
        #expect(playhead.moment == nil)
    }

    @Test("A new measurement begins with a new page")
    func newPage() async throws {
        let app = AppModel(arguments: ["--demo"], installation: nil, defaults: MemoryDefaults())
        app.pinger.target.host = "1.1.1.1"
        app.pinger.target.recordsRoute = true
        let view = NSHostingView(rootView: PingWindow().environment(app))
        view.frame = CGRect(x: 0, y: 0, width: 900, height: 760)
        func routerTable() async throws -> NSTableView {
            try await wait { app.pinger.rows?.hosts.first?.routers.isEmpty == false }
            view.layoutSubtreeIfNeeded()
            return try #require(tables(in: view).last)
        }
        app.pinger.start()
        let table = try await routerTable()
        table.selectRowIndexes([1], byExtendingSelection: false)
        view.layoutSubtreeIfNeeded()
        #expect(try await routerTable().selectedRow == 1)
        app.pinger.stop()
        try await wait { !app.pinger.isMeasuring }
        app.pinger.start()
        #expect(try await routerTable().selectedRow == -1)
        app.pinger.stop()
    }

    @Test("The title says when a measurement began and ended, with the seconds of a short one")
    func title() throws {
        let app = AppModel(arguments: ["--demo"], installation: nil, defaults: MemoryDefaults())
        // The measurement begins shortly after a full minute.
        let start = Date(timeIntervalSince1970: 1_797_780_060.204)
        let live = DemoLive(started: start, hosts: ["1.1.1.1"], probeType: "ICMP", intervalSeconds: 1)
        func title(afterUpdates updates: Int) throws -> String? {
            try words(in: page(of: LiveRows(of: live, updates: updates), app: app)).first
        }
        #expect(try title(afterUpdates: 30)
            == "Measured From \(Format.timeWithSeconds(start)) to \(Format.timeWithSeconds(start.addingTimeInterval(29.5)))")
        #expect(try title(afterUpdates: 90) == "Measured From \(Format.time(start)) to \(Format.time(start.addingTimeInterval(89.5)))")
        app.pinger.target.host = "1.1.1.1"
        app.pinger.start()
        defer { app.pinger.stop() }
        #expect(try title(afterUpdates: 30) == "Measured Since \(Format.time(start))")
    }

    /// The page is too narrow for the complete text of the long reason.
    @Test("A host that becomes silent says why beside its name, and the page does not move", arguments: [
        nil, "server [2001:db8::53]:53 did not answer: read udp [2001:db8::2:23]:61880->[2001:db8::53]:53: i/o timeout",
    ])
    func silentHost(message: String?) throws {
        let app = AppModel(arguments: ["--demo"], installation: nil, defaults: MemoryDefaults())
        let live = DemoLive(started: .now, hosts: ["dns.example.com"], probeType: "ICMP", intervalSeconds: 1)
        /// The page after this number of updates and one additional update that contains only the message.
        func page(afterUpdates updates: Int, message: String?) throws -> NSView {
            var rows = try LiveRows(of: live, updates: updates)
            rows.add(LiveUpdate(moment: rows.updated, targets: [LiveTarget(
                targetIdentifier: "dns.example.com", address: "2001:db8:21f:cb07:6820:80da:af6b:8b2c", message: message, rows: [],
                summary: try #require(rows.hosts[0].summary), hops: []
            )]))
            return self.page(of: rows, app: app, width: 582)
        }
        let answering = try page(afterUpdates: 30, message: nil)
        let silent = try page(afterUpdates: 48, message: message)
        let sentence = message.map { message in SentenceText.complete(message) } ?? "The host is not responding."
        #expect(!words(in: answering).contains(sentence))
        #expect(words(in: silent).contains(sentence))
        #expect(silent.frame.height == answering.frame.height)
    }

    private func tables(in view: NSView?) -> [NSTableView] {
        (view as? NSTableView).map { table in [table] } ?? view?.subviews.flatMap { child in tables(in: child) } ?? []
    }

    @Test("The tables of the hosts and of the routers show the whole of their last row")
    func lastRows() async throws {
        let app = AppModel(arguments: ["--demo"], installation: nil, defaults: MemoryDefaults())
        app.pinger.target.host = "1.1.1.1"
        app.pinger.target.recordsRoute = true
        app.pinger.start()
        defer { app.pinger.stop() }
        let window = window(of: app)
        try await wait {
            window.layoutIfNeeded()
            return tables(in: window.contentView).filter { table in table.numberOfRows > 0 }.count == 2
        }
        for table in tables(in: window.contentView) {
            let scrollView = try #require(table.enclosingScrollView)
            let lastRow = scrollView.convert(table.rect(ofRow: table.numberOfRows - 1), from: table)
            #expect(scrollView.bounds.contains(lastRow))
        }
    }

    /// The script writes its process identifier to a file and then replaces itself with the deriba program.
    @Test("The process of deriba ends with the window", .enabled(if: Neighbor.hasRetro))
    func closedWindow() async throws {
        try await withApp(script: """
            echo $$ > "$XDG_STATE_HOME/process"
            exec "\(Neighbor.retroProgram.path)" "$@"
            """) { app, folder in
            let window = window(of: app)
            app.pinger.target.host = "127.0.0.1"
            app.pinger.start()
            try await wait { app.pinger.rows?.hosts.first?.series.rows.isEmpty == false }
            let text = try String(contentsOf: folder.appending(path: "process"), encoding: .utf8)
            let process = try #require(Int32(text.trimmingCharacters(in: .whitespacesAndNewlines)))
            #expect(kill(process, 0) == 0)
            window.close()
            try await wait { !app.pinger.isMeasuring }
            try await wait { kill(process, 0) == -1 }
            #expect(app.pinger.rows != nil)
        }
    }
}
