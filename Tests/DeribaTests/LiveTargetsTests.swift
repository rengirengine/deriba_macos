import AppKit
import SwiftUI
import Synchronization
import Testing
@testable import Deriba

/// Tests the live graphs of the main window, from the deriba process to the page.
///
/// The main actor also draws the pictures of other tests, which can take a minute. Therefore, these tests
/// have a longer time limit.
@Suite("The live pages of the main window", .stopsHang)
@MainActor
struct LiveTargetsTests {
    /// Waits until the condition is true. The time limit of the test ends the wait if this never happens.
    private func wait(until condition: () throws -> Bool) async throws {
        while try !condition() {
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    private func demonstration() async -> AppModel {
        let app = AppModel(arguments: ["--demo"], installation: nil, defaults: MemoryDefaults())
        await app.monitor.read()
        return app
    }

    // MARK: The selection of Live

    @Test("The app never starts with the choice Live, and the last hour is the time window while it is chosen")
    func choice() {
        let navigation = Navigation()
        #expect(!navigation.isLive)
        #expect(navigation.timeWindow == .standard)
        navigation.show(.last(.sevenDays))
        navigation.showLive()
        #expect(navigation.isLive)
        #expect(navigation.timeWindow == .last(.oneHour))
        navigation.show(.last(.oneDay))
        #expect(!navigation.isLive)
        #expect(navigation.timeWindow == .last(.oneDay))
    }

    @Test("Live is a choice for the pages with a Smoke or a Route graph of a target")
    func pages() async {
        let app = await demonstration()
        for place in Place.allCases {
            app.navigation.show(place)
            #expect(!app.pageIsLive)
        }
        app.navigation.showLive()
        for place in Place.allCases {
            app.navigation.show(place)
            // The demonstration has no targets on this Mac.
            #expect(app.pageIsLive == [.localNetwork, .internet, .route].contains(place), "\(place)")
        }
        app.navigation.show(.route)
        #expect(app.liveRequest.targetIdentifiers == [app.monitor.targetsWithRoute[0].targetIdentifier])
        app.navigation.show(.internet)
        #expect(app.liveRequest.targetIdentifiers == app.monitor.targets(at: .internet).map(\.targetIdentifier))
    }

    // MARK: The pings

    /// The output of `deriba live` for a target of the demonstration.
    private func lines(updates: Range<Int>, notes: [String] = [], now: Date = .now) throws -> [Data] {
        let live = DemoLive(
            targets: [try #require(DemoStory(now: now).target(named: "Internet.Cloudflare"))], lastSeconds: 60, now: now, stopped: nil
        )
        return try ([live.startLine.adding(["notes": notes])] + updates.flatMap(live.lines(ofUpdate:))).map { line in
            try JSONSerialization.data(withJSONObject: line)
        }
    }

    @Test("The pings stay until those of the next command are there, and they go with the last target")
    func nextCommand() async throws {
        let targets = LiveTargets()
        let first = Task { [first = try lines(updates: 0..<1)] in
            await targets.follow(["Internet.Cloudflare"], with: Retro(runner: RunnerWithLines(lines: first)))
        }
        try await wait { targets.rows != nil }
        let count = try #require(targets.rows?.hosts.first).series.rows.count
        #expect(count > 50)
        first.cancel()
        await first.value
        #expect(targets.rows != nil)

        // The second command has printed only its start line.
        let second = Task { [start = try lines(updates: 0..<0)] in
            await targets.follow(["Internet.Cloudflare"], with: Retro(runner: RunnerWithLines(lines: start)))
        }
        try await Task.sleep(for: .milliseconds(50))
        #expect(targets.rows?.hosts.first?.series.rows.count == count)
        second.cancel()
        await second.value
        await targets.follow([], with: Retro(runner: MissingRetroRunner()))
        #expect(targets.rows == nil)
        #expect(targets.problem == nil)
    }

    @Test("The page follows the pings after the clock was set back by an hour")
    func clockSetBack() async throws {
        let targets = LiveTargets()
        let now = Date.now, earlier = now.addingTimeInterval(-3_600)
        let event = try JSONSerialization.data(withJSONObject: [
            "kind": "event", "unix_seconds": earlier.timeIntervalSince1970, "start_unix_seconds": earlier.timeIntervalSince1970,
            "event_kind": "clock_set_back", "message": "The clock was set back.",
        ])
        let lines = try lines(updates: 0..<1, now: now) + [event] + lines(updates: 1..<3, now: earlier).dropFirst()
        let following = Task { await targets.follow(["Internet.Cloudflare"], with: Retro(runner: RunnerWithLines(lines: lines))) }
        defer { following.cancel() }
        try await wait {
            targets.rows.map { rows in rows.updated < now.addingTimeInterval(-3_000) && rows.hasNewPings(rows.hosts[0]) } == true
        }
        // The rows and the marks from before the event have later times, so the app has removed them.
        let rows = try #require(targets.rows)
        #expect(rows.hosts[0].series.rows.allSatisfy { row in row.end <= rows.updated.addingTimeInterval(1) })
        #expect(rows.marks.allSatisfy { mark in mark.end <= rows.updated })
    }

    /// The first command prints the lines and fails. All later commands print the lines and continue to run.
    private final class RunnerThatFailsOnce: RetroRunning {
        let lines: [Data]
        private let commandCount = Mutex(0)

        init(lines: [Data]) {
            self.lines = lines
        }

        func output(of command: RetroCommand) async throws -> Data {
            Data()
        }

        func lines(of command: RetroCommand) -> AsyncThrowingStream<Data, any Error> {
            let number = commandCount.withLock { count in
                count += 1
                return count
            }
            let failure = RetroFailure(sentence: "The log is not readable.")
            return RunnerWithLines(lines: lines, failure: number == 1 ? failure : nil).lines(of: command)
        }
    }

    @Test("A command that fails leaves its reason beside the pings, and another one begins after a pause")
    func failure() async throws {
        let targets = LiveTargets()
        let following = Task { [lines = try lines(updates: 0..<1)] in
            await targets.follow(["Internet.Cloudflare"], with: Retro(runner: RunnerThatFailsOnce(lines: lines)))
        }
        try await wait { targets.problem != nil }
        #expect(targets.problem == "The log is not readable.")
        #expect(targets.rows != nil)
        try await wait { targets.problem == nil }
        #expect(targets.rows != nil)
        following.cancel()
        await following.value

        let unreadable = Retro(runner: RunnerWithLines(lines: [Data(#"{"kind":"start"}"#.utf8)]))
        let failing = Task { await targets.follow(["Internet.Cloudflare"], with: unreadable) }
        try await wait { targets.problem != nil }
        failing.cancel()
        await failing.value
        await targets.follow([], with: unreadable)
        #expect(targets.problem == nil)
    }

    @Test("When the command for the traffic ends, its last value goes away, and another command begins after a pause")
    func endOfLink() async throws {
        var lines = DemoRetroRunner().lines(of: .followLink).makeAsyncIterator()
        let sample = try #require(try await lines.next())
        let link = LiveLink()
        let earlier = Task { await link.follow(with: Retro(runner: RunnerWithLines(lines: [sample]))) }
        try await wait { link.latest != nil }
        earlier.cancel()
        await earlier.value
        let following = Task { await link.follow(with: Retro(runner: RunnerThatFailsOnce(lines: [sample]))) }
        try await wait { link.latest == nil }
        try await wait { link.latest != nil }
        following.cancel()
        await following.value
    }

    @Test("The graphs say why no pings arrive while the recording is stopped, and they go on when it starts again")
    func stoppedRecording() async throws {
        let app = await demonstration()
        let window = window(of: app)
        defer { window.close() }
        app.navigation.show(.localNetwork)
        app.navigation.showLive()
        func gateway() -> LiveHost? { app.liveTargets.rows?.hosts.first }
        try await wait { gateway().map { host in app.liveTargets.rows?.hasNewPings(host) } == true }
        #expect(app.liveTargets.rows?.notes == [])
        await app.recorder.stop()
        try await wait { app.liveTargets.rows?.notes.isEmpty == false }
        func saysWhy() throws -> Bool {
            window.layoutIfNeeded()
            // The list of a page that scrolls also contains the first caption, so the last one is relevant.
            return words(in: try #require(window.contentView)).last { word in word.contains("The round-trip times were between") }?
                .hasPrefix("The recorder is not running.") == true
        }
        try await wait { try saysWhy() }
        await app.recorder.start()
        try await wait { gateway().map { host in app.liveTargets.rows?.hasNewPings(host) } == true }
        #expect(app.liveTargets.rows?.notes == [])
        try await wait { try !saysWhy() }
    }

    // MARK: The page

    /// The main window. It never appears on the screen.
    private func window(of app: AppModel) -> NSWindow {
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: PageSize.smallestWidth + 220, height: 740),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: true
        )
        window.isReleasedWhenClosed = false
        let view = NSHostingView(rootView: MainWindow().environment(app).environment(\.accessibilityEnabled, true))
        view.sceneBridgingOptions = [.title, .toolbars]
        window.contentView = view
        window.layoutIfNeeded()
        return window
    }

    private func host(_ part: some View, app: AppModel, playhead: Playhead = Playhead()) -> NSHostingView<AnyView> {
        let view = NSHostingView(rootView: AnyView(EmptyView()))
        show(part, in: view, app: app, playhead: playhead)
        return view
    }

    private func show(_ part: some View, in view: NSHostingView<AnyView>, app: AppModel, playhead: Playhead) {
        view.rootView = AnyView(part.frame(width: 852)
            .environment(app).environment(playhead).environment(\.accessibilityEnabled, true))
        view.frame.size = view.fittingSize
        view.layoutSubtreeIfNeeded()
    }

    /// The texts of a part of a page, without the surrounding scroll view.
    private func readings(of part: some View, app: AppModel, playhead: Playhead = Playhead()) -> [String] {
        words(in: host(part, app: app, playhead: playhead))
    }

    /// Passes the lines to the page as the output of a command and waits until the last line has arrived.
    private func read(_ lines: [Data], failure: RetroFailure? = nil, app: AppModel) async throws {
        let targetIdentifiers = ["Internet.Cloudflare"]
        let following = Task { await app.liveTargets.follow(targetIdentifiers, with: Retro(runner: RunnerWithLines(lines: lines, failure: failure))) }
        if failure != nil {
            try await wait { app.liveTargets.problem != nil }
        } else {
            let last = try #require(try JSONSerialization.jsonObject(with: lines[lines.count - 1]) as? [String: Any])
            let moment = try #require(last["unix_seconds"] as? Double)
            try await wait { app.liveTargets.rows.map { rows in abs(rows.updated.timeIntervalSince1970 - moment) < 0.001 } == true }
        }
        following.cancel()
        await following.value
    }

    /// An app that shows these pings of a target on the Internet page.
    private func livePage(_ lines: [Data]) async throws -> (app: AppModel, slot: SmokeSlot, target: DiagnosedTarget) {
        let app = await demonstration()
        app.navigation.show(.internet)
        app.navigation.showLive()
        try await read(lines, app: app)
        let target = try #require(app.monitor.targets(at: .internet).first { target in target.targetIdentifier == "Internet.Cloudflare" })
        return (app, SmokeSlot(SmokeGraph(target: target)), target)
    }

    @Test("A live graph has its title, the numbers of Deriba and their time, and the other parts name the last hour")
    func parts() async throws {
        let (app, smoke, target) = try await livePage(lines(updates: 0..<1))
        let rows = try #require(app.liveTargets.rows)
        let end = "The statistics include all pings since \(Format.time(rows.started))."
        func start(ofCaptionWith summary: LiveSummary?) throws -> String {
            let summary = try #require(summary)
            return "The round-trip times were between \(Format.milliseconds(summary.fastestMilliseconds)) and "
                + "\(Format.milliseconds(summary.slowestMilliseconds)), with a median of \(Format.milliseconds(summary.medianMilliseconds))"
        }
        let smokeWords = readings(of: smoke, app: app)
        let caption = try start(ofCaptionWith: rows.hosts[0].summary)
        #expect(smokeWords.contains { word in word.hasPrefix(caption) && word.hasSuffix(end) })
        #expect(smokeWords.contains("\(target.name.name), Smoke graph"))
        let route = RouteSlot(RouteGraph(targetIdentifier: target.targetIdentifier, selection: .constant(nil)))
        let routeWords = readings(of: route, app: app)
        #expect(routeWords.contains { word in word.hasPrefix("3 of the 4 routers along the path responded.") && word.hasSuffix(end) })
        let hop = try #require(rows.hosts[0].route.hops.first)
        let hopWords = readings(of: SmokeSlot(SmokeGraph(hop: hop, ofTarget: target.targetIdentifier)), app: app)
        let captionOfHop = try start(ofCaptionWith: rows.hosts[0].routers[0].summary)
        #expect(captionOfHop != caption)
        #expect(hopWords.contains { word in word.hasPrefix(captionOfHop) && word.hasSuffix(end) })

        #expect(readings(of: GraphSlot(TrafficGraph(live: LiveLink())), app: app).contains("Last hour"))
        app.navigation.show(.last(.oneHour))
        #expect(!readings(of: GraphSlot(TrafficGraph(live: LiveLink())), app: app).contains("Last hour"))
    }

    @Test("The graph of another hop or of another time axis has pings of its own, also while the blade stands in it")
    func otherSeries() async throws {
        let (app, _, target) = try await livePage(lines(updates: 0..<1))
        let host = try #require(app.liveTargets.rows?.hosts.first)
        let hops = host.route.hops.filter(\.answered)
        let playhead = Playhead()
        playhead.moment = host.series.rows.last?.end.addingTimeInterval(-20)
        func slot(_ hop: Hop) -> SmokeSlot { SmokeSlot(SmokeGraph(hop: hop, ofTarget: target.targetIdentifier)) }
        let view = self.host(slot(hops[0]), app: app, playhead: playhead)
        let first = words(in: view)
        show(slot(hops[1]), in: view, app: app, playhead: playhead)
        let second = words(in: view)
        #expect(second == readings(of: slot(hops[1]), app: app, playhead: playhead))
        app.navigation.liveAxisLength = .thirtyMinutes
        view.layoutSubtreeIfNeeded()
        let long = words(in: view)
        #expect(long == readings(of: slot(hops[1]), app: app, playhead: playhead))
        // The chip contains the round-trip time of the ping.
        #expect(Set([first, second, long].map { words in words.filter { word in word.contains(": ") } }).count == 3)
    }

    /// The start line and the first update of the demonstration. `change` modifies each target of the update.
    private func lines(_ change: ([String: Any]) -> [String: Any]) throws -> [Data] {
        try lines(updates: 0..<1).enumerated().map { index, line in
            try index == 0 ? line : line.changingDocument { update in
                update["targets"] = try #require(update["targets"] as? [[String: Any]]).map(change)
            }
        }
    }

    @Test("A page says why a host does not answer, why pings do not arrive, and that a host was not pinged")
    func reasons() async throws {
        let failure = RetroFailure(sentence: "The log is not readable. Run `deriba config init` to create a configuration.")
        func isDrawn(_ words: [String]) -> Bool {
            words.contains { word in word.hasSuffix(", Smoke graph") }
        }
        let silent = try lines { target in
            let rows = (target["rows"] as? [[String: Any]] ?? []).map { row in
                row.adding(["lost": 1, "loss_percent": 100, "median_milliseconds": NSNull(), "distribution_milliseconds": [Double]()])
            }
            return target.adding(["rows": rows, "message": "No route to host."])
        }
        let (app, smoke, target) = try await livePage(silent)
        let view = host(smoke, app: app)
        #expect(words(in: view).contains("No route to host."))
        let height = view.fittingSize.height
        try await read([], failure: failure, app: app)
        view.layoutSubtreeIfNeeded()
        let interrupted = words(in: view)
        #expect(isDrawn(interrupted))
        #expect(!interrupted.contains("No route to host."))
        // The reason appears beside the title, so the height of the graph does not change.
        #expect(interrupted.contains("The log is not readable."))
        #expect(view.fittingSize.height == height)

        try await read(lines { target in target.adding(["rows": [Any](), "hops": [Any]()]) }, app: app)
        let withoutPings = readings(of: smoke, app: app)
        #expect(!isDrawn(withoutPings))
        #expect(withoutPings.contains("The recorder did not ping \(target.name.name) in the last 30 minutes."))
        let route = RouteSlot(RouteGraph(targetIdentifier: target.targetIdentifier, selection: .constant(nil)))
        #expect(readings(of: route, app: app).contains("The recorder did not find any routers along the path to this target in the last 30 minutes."))

        await app.liveTargets.follow([], with: app.retro)
        try await read([], failure: failure, app: app)
        #expect(readings(of: smoke, app: app).contains("The log is not readable."))
    }

    @Test("The graph of a page has the bead while pings arrive, and the columns stand still for some seconds with Reduce Motion")
    func movement() async throws {
        // The edges of the columns have rounding errors that depend on the time. Therefore, this test uses a
        // fixed time.
        let now = Date(timeIntervalSince1970: 1_797_780_060.204)
        let (app, smoke, _) = try await livePage(lines(updates: 0..<1, now: now))
        /// The drawing without its title and its caption. The entrance animation requires that the view
        /// belongs to a window, but this window never appears on the screen.
        func picture(reducesMotion: Bool, columns: Range<CGFloat>) async throws -> Pixels {
            let view = NSHostingView(rootView: smoke.frame(width: 852, height: 320, alignment: .top)
                .environment(app).environment(Playhead()).environment(\._accessibilityReduceMotion, reducesMotion))
            let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 852, height: 320), styleMask: .borderless, backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            window.contentView = view
            defer { window.close() }
            func pixels(columns: Range<CGFloat>) throws -> Pixels {
                window.layoutIfNeeded()
                let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
                view.cacheDisplay(in: view.bounds, to: bitmap)
                let scale = CGFloat(bitmap.pixelsWide) / 852
                let part = CGRect(x: columns.lowerBound * scale, y: 40 * scale, width: (columns.upperBound - columns.lowerBound) * scale, height: 190 * scale)
                return try Pixels(of: #require(bitmap.cgImage?.cropping(to: part)))
            }
            // The tag appears after the entrance animation.
            func hasTag() throws -> Bool {
                let end = try pixels(columns: 772..<773)
                return (0..<end.height).contains { y in end.hasInk(x: 0, y: y) }
            }
            while try !hasTag() {
                try await Task.sleep(for: .milliseconds(50))
            }
            return try pixels(columns: columns)
        }
        let arriving = try await picture(reducesMotion: false, columns: 0..<852)
        try await read([], failure: RetroFailure(sentence: "The log is not readable."), app: app)
        #expect(try await !picture(reducesMotion: false, columns: 0..<852).isEqual(to: arriving))

        // The axis moves with the second update. With Reduce Motion, it then does not move for ten seconds.
        try await read(lines(updates: 0..<2, now: now), app: app)
        let older = try await picture(reducesMotion: true, columns: 100..<400)
        try await read(lines(updates: 0..<9, now: now), app: app)
        #expect(try await picture(reducesMotion: true, columns: 100..<400).isEqual(to: older))
    }

    private struct PlayheadReader: View {
        let report: (Playhead) -> Void
        @Environment(Playhead.self) private var playhead

        var body: some View {
            Color.clear.onAppear {
                report(playhead)
            }
        }
    }

    @Test("The blade leaves the page when another time axis is chosen")
    func bladeOfOtherAxis() async throws {
        let app = await demonstration()
        var playhead: Playhead?
        let view = host(PlacePage { PlayheadReader { ofPage in playhead = ofPage } }, app: app)
        #expect(playhead != nil)
        playhead?.moment = .now
        app.navigation.liveAxisLength = .tenMinutes
        view.layoutSubtreeIfNeeded()
        #expect(playhead?.moment == nil)
    }

    @Test("The graph of the time window stays until the pings have arrived")
    func waitingGraph() async throws {
        let app = await demonstration()
        let target = try #require(app.monitor.targets(at: .internet).first { target in target.targetIdentifier == "Internet.Cloudflare" })
        app.navigation.show(.internet)
        app.navigation.show(.last(.oneDay))
        let view = host(SmokeSlot(SmokeGraph(target: target)), app: app)
        let window = NSWindow(contentRect: view.bounds, styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = view
        defer { window.close() }
        func currentWords() -> [String] {
            window.layoutIfNeeded()
            return words(in: view)
        }
        // The columns of the time window represent measurements, and the columns of the live graph represent
        // pings.
        try await wait { currentWords().contains("Measurements") }
        let earlier = currentWords()
        app.navigation.showLive()
        for _ in 0..<20 {
            #expect(currentWords() == earlier)
            try await Task.sleep(for: .milliseconds(20))
        }
        try await read(lines(updates: 0..<1), app: app)
        #expect(currentWords().contains("Pings"))
        app.navigation.show(.last(.oneDay))
        try await wait { currentWords().contains("Measurements") }
    }

    @Test("The graphs of a page keep their places when Live is chosen and left", arguments: [Place.internet, .route])
    func places(place: Place) async throws {
        let app = await demonstration()
        app.navigation.show(place)
        // While Live is selected, the parts without pings also use this time window.
        app.navigation.show(.last(.oneHour))
        let window = window(of: app)
        defer { window.close() }
        func scrollViews(in view: NSView) -> [NSScrollView] {
            [view as? NSScrollView].compactMap(\.self) + view.subviews.flatMap(scrollViews)
        }
        /// All heights that the page has during this time.
        func heights(during milliseconds: Int) async throws -> Set<CGFloat> {
            var heights: Set<CGFloat> = []
            for _ in 0..<milliseconds / 10 {
                window.layoutIfNeeded()
                let page = scrollViews(in: try #require(window.contentView)).compactMap(\.documentView?.frame.height).max()
                heights.insert(try #require(page))
                try await Task.sleep(for: .milliseconds(10))
            }
            return heights
        }
        _ = try await heights(during: 1_500)
        let height = try await heights(during: 10)
        app.navigation.showLive()
        while app.liveTargets.rows == nil {
            #expect(try await heights(during: 10) == height)
        }
        #expect(try await heights(during: 300) == height)
        app.navigation.show(.last(.oneHour))
        #expect(try await heights(during: 1_000) == height)
    }

    @Test("The toolbar of the smallest page has room for the choice of the time axis")
    func toolbar() async throws {
        let app = await demonstration()
        let window = window(of: app)
        defer { window.close() }
        /// The widths of the toolbar items that are not in the overflow menu (»).
        func visibleControls() -> [CGFloat] {
            window.layoutIfNeeded()
            return window.toolbar?.items.filter(\.isVisible).compactMap { item in item.view?.frame.width } ?? []
        }
        app.navigation.show(.localNetwork)
        // The items are the sidebar, the time window, the appearance of the graphs, the export of the graph
        // and the note.
        try await wait { visibleControls().count == 5 }
        let width = visibleControls()[1]
        app.navigation.showLive()
        try await wait { visibleControls().count == 5 && visibleControls()[1] > width }
        // The window becomes wider after its toolbar has changed.
        try await wait { window.frame.width >= PageSize.smallestLiveWidth + 220 }
    }

    // MARK: The process

    /// Runs a test with the main window of an app that uses a script in place of Deriba.
    ///
    /// The script prints documents of the demonstration. For `deriba live` and `deriba link --follow`, it
    /// appends its process identifier to a file and runs until the app ends it. Afterwards, `deriba events
    /// --follow` reports that the recorder has loaded its configuration again. The app receives this event
    /// only if its monitor has started.
    private func withMainWindow(
        failures: Bool = false, _ test: @MainActor (AppModel, NSWindow, _ processes: () throws -> [Int32]) async throws -> Void
    ) async throws {
        try await withApp(script: """
            cd "$XDG_STATE_HOME"
            case "$*" in
            live* | "link --follow"*)
                cat live
                echo $$ >> processes
                \(failures ? "echo 'deriba: the log is not readable' >&2; exit 1" : "exec sleep 600")
                ;;
            events*--follow*)
                until [ -s processes ]; do sleep 0.1; done
                cat loaded_configuration
                ;;
            *) cat "$1" ;;
            esac
            """) { app, folder in
            for (name, command) in [("status", RetroCommand.status), ("diagnose", .diagnose)] {
                try await DemoRetroRunner().output(of: command).write(to: folder.appending(path: name))
            }
            let event = try JSONSerialization.data(withJSONObject: [
                "event_number": 1, "occurred_at_unix_seconds": 1_797_780_000, "occurred_at_iso8601": "2026-12-20T15:20:00Z",
                "event_kind": "configuration_reloaded", "description": "Something happened.",
            ])
            for (name, lines) in [("live", try lines(updates: 0..<1)), ("loaded_configuration", [event])] {
                try Data(lines.flatMap { line in line + Data("\n".utf8) }).write(to: folder.appending(path: name))
            }
            await app.monitor.read()
            let window = window(of: app)
            defer { window.close() }
            try await test(app, window) {
                let text = try? String(contentsOf: folder.appending(path: "processes"), encoding: .utf8)
                return try (text ?? "").split(separator: "\n").map { line in try #require(Int32(line)) }
            }
        }
    }

    private func isRunning(_ process: Int32) -> Bool {
        kill(process, 0) == 0
    }

    @Test("One process of Deriba runs while a page with live graphs is visible, and it ends with the page, the choice and the window")
    func process() async throws {
        try await withMainWindow { app, window, processes in
            let endings: [(name: String, change: () -> Void, back: () -> Void)] = [
                ("the page", { app.navigation.show(.events) }, { app.navigation.show(.internet) }),
                ("the choice", { app.navigation.show(.last(.oneDay)) }, { app.navigation.showLive() }),
                ("the Dock", { NotificationCenter.default.post(name: NSWindow.didMiniaturizeNotification, object: window) },
                 { NotificationCenter.default.post(name: NSWindow.didDeminiaturizeNotification, object: window) }),
                ("the window", { window.close() }, {}),
            ]
            app.navigation.show(.internet)
            try await Task.sleep(for: .milliseconds(100))
            #expect(try processes().isEmpty)
            app.navigation.showLive()
            for (index, ending) in endings.enumerated() {
                try await wait { try processes().count == index + 1 && app.liveTargets.rows != nil }
                let process = try processes()[index]
                #expect(isRunning(process), "\(ending.name)")
                // The length of the time axis affects only the app, so it does not start another process.
                app.navigation.liveAxisLength = LiveRows.AxisLength.allCases[index]
                ending.change()
                try await wait { !isRunning(process) }
                try await wait { app.liveTargets.rows == nil }
                ending.back()
            }
            try await Task.sleep(for: .milliseconds(200))
            #expect(try processes().count == endings.count)
        }
    }

    @Test("deriba follows the link only while the window of its page is open", arguments: [Place.thisMac, .wifi])
    func processOfLink(place: Place) async throws {
        try await withMainWindow { app, window, processes in
            app.navigation.show(place)
            try await wait { try processes().count == 1 }
            NotificationCenter.default.post(name: NSWindow.didMiniaturizeNotification, object: window)
            try await wait { !isRunning(try processes()[0]) }
            NotificationCenter.default.post(name: NSWindow.didDeminiaturizeNotification, object: window)
            try await wait { try processes().count == 2 }
            #expect(isRunning(try processes()[1]))
            window.close()
            try await wait { !isRunning(try processes()[1]) }
        }
    }

    @Test("Another page with live graphs has a process of its own in place of the earlier one")
    func otherPage() async throws {
        try await withMainWindow { app, _, processes in
            app.navigation.show(.internet)
            app.navigation.showLive()
            try await wait { try processes().count == 1 }
            app.navigation.show(.route)
            try await wait { try processes().count == 2 && !isRunning(try processes()[0]) }
            #expect(isRunning(try processes()[1]))
        }
    }

    @Test("A process with the same targets follows when the recorder has loaded its configuration")
    func loadedConfiguration() async throws {
        try await withMainWindow { app, window, processes in
            app.navigation.show(.internet)
            app.navigation.showLive()
            try await wait { window.subtitle == "Live" }
            app.monitor.start()
            let request = app.liveRequest
            try await wait { try processes().count > 1 && !isRunning(try processes()[0]) }
            #expect(app.liveRequest.targetIdentifiers == request.targetIdentifiers)
            #expect(app.liveRequest.isRecording == request.isRecording)
        }
    }

    @Test("The page says why deriba ended, and the next page or choice tries again")
    func failedProcess() async throws {
        try await withMainWindow(failures: true) { app, _, processes in
            app.navigation.show(.internet)
            app.navigation.showLive()
            try await wait { app.liveTargets.problem != nil }
            #expect(app.liveTargets.problem == "The log is not readable")
            var count = try processes().count
            app.navigation.show(.route)
            try await wait { try processes().count > count && app.liveTargets.problem != nil }
            app.navigation.show(.last(.oneHour))
            try await wait { app.liveTargets.problem == nil }
            count = try processes().count
            app.navigation.showLive()
            try await wait { try processes().count > count }
        }
    }
}
