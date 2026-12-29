import AppKit
import SwiftUI
import Testing
@testable import Deriba

/// Compares the graphs with the pictures in the folder `Pictures` to detect unintended changes of their
/// appearance. With the environment variable DERIBA_RECORD_PICTURES, the test records new pictures instead.
///
/// The graphs show the demonstration at a fixed time, after all animations. The pictures do not contain the
/// chips, because `ImageRenderer` does not draw glass.
@MainActor
@Suite("The pictures of the graphs")
struct GraphPictureTests {
    @Test("The graphs look as they do in the recorded pictures")
    func pictures() async {
        // The labels depend on the time zone, the region and the language (the font has a different "i" for
        // Turkish). These settings apply to the whole process, in which other tests run at the same time.
        // Therefore, this test has its own process.
        await #expect(processExitsWith: .success) {
            setenv("TZ", "UTC", 1)
            UserDefaults.standard.setVolatileDomain(
                ["AppleLanguages": ["en-US"], "AppleLocale": "en_US", "AppleICUForce24HourTime": false],
                forName: UserDefaults.argumentDomain
            )
            do {
                try await GraphPictures().checkAll()
            } catch {
                // The report of the test would not include an error that leaves this closure.
                Issue.record(error)
            }
        }
    }

    @Test("The comparison finds a line that moves by a point, a new shade and a new digit")
    func comparison() throws {
        func pixels(x: CGFloat = 10, color: UInt32 = 0x33CCB8, label: String = "90% within") throws -> Pixels {
            let drawing = Canvas { graphics, _ in
                graphics.fill(Path(CGRect(x: 0, y: 0, width: 30, height: 20)), with: .color(Color(hex: color)))
                graphics.fill(Path(CGRect(x: x, y: 0, width: 1, height: 20)), with: .color(.black))
                graphics.draw(Text(label), at: CGPoint(x: 70, y: 10))
            }
            return try Pixels(of: drawing.frame(width: 100, height: 20).image(scale: 2))
        }
        let picture = try pixels()
        #expect(try !pixels(x: 11).differences(from: picture).isEmpty)
        #expect(try !pixels(color: 0x33C8B8).differences(from: picture).isEmpty)
        #expect(try !pixels(label: "8 of 10").differences(from: picture).isEmpty)
        // This small offset changes only the smoothing of the edges.
        #expect(try pixels(x: 10.02).differences(from: picture).isEmpty)
    }
}

@MainActor
private struct GraphPictures {
    private let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Pictures")
    private let folderOfDifferences = FileManager.default.temporaryDirectory
        .appending(path: "deriba-pictures-\(UUID().uuidString.prefix(8))")
    private let recordsPictures = ProcessInfo.processInfo.environment["DERIBA_RECORD_PICTURES"] != nil
    private let now: Date
    private let day: DemoStory
    private let retro: Retro

    init() throws {
        let now = try Date("2026-12-21T18:10:00Z", strategy: .iso8601)
        self.now = now
        day = DemoStory(now: now)
        retro = Retro(runner: DemoRetroRunner(now: { now }))
    }

    func checkAll() async throws {
        if recordsPictures {
            try? FileManager.default.removeItem(at: folder)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        try check(figures, size: CGSize(width: 890, height: 60), name: "figures")

        let diagnosis = try await retro.diagnose()
        try await check(PathGraph(diagnosis: diagnosis), name: "path")
        for (name, period) in [("path-in-an-outage", day.outage), ("path-with-packet-loss", day.upload)] {
            let earlierDiagnosis = try await retro.diagnose(.between(period.lowerBound, period.upperBound))
            try await check(PathGraph(diagnosis: earlierDiagnosis), name: name)
        }
        try await check(PathGraph(diagnosis: .withoutNetwork(now: now)), name: "path-without-a-network")
        try await check(PathGraph(diagnosis: .outageBehindManyDevices(now: now)), name: "path-behind-many-devices")

        try await check(OutagesGraph(selection: .constant(nil)), name: "outages", isTile: true)
        let incident = try #require(try await retro.outages(.standard).incidents.first)
        try await check(OutagesGraph(selection: .constant(incident.id)), name: "outages-with-a-selection")
        let outages = try await OutagesDocument.withTimeWithoutNetwork(now: now)
        try check({ scheme in
            OutagesDrawing(document: outages, selection: .constant(nil), context: .atRest(scheme: scheme))
        }, height: OutagesGraph.spec.height, name: "outages-without-a-network")

        let live = try await liveLink()
        try await check(TrafficGraph(live: LiveLink()), name: "traffic", isTile: true)
        try await check(TrafficGraph(live: live), name: "traffic-with-live-values")
        try await check(SignalGraph(live: LiveLink()), name: "signal", isTile: true)
        try await check(SignalGraph(live: live), name: "signal-with-a-live-value")

        try await check(LoadGraph(), name: "under-load", isTile: true)
        try await check(LoadGraph(test: retro.measureLoad()), name: "under-load-with-a-test")
        let load = try await LoadDocument.withLostPings(now: now)
        for (style, name) in [(GraphStyle.solid, "under-load-with-lost-pings"), (.flat, "under-load-with-lost-pings-flat")] {
            try check({ scheme in
                LoadDrawing(document: load, test: nil, context: .atRest(scheme: scheme, style: style))
            }, height: LoadGraph.spec.height, name: name)
        }

        let target = try #require(diagnosis.targets.first { target in target.probeName == "Traceroute" })
        try await check(SmokeGraph(target: target), name: "smoke", isTile: true)
        // The marker is in the middle of the upload, where it cuts the shapes of all series.
        let upload = day.upload.lowerBound.addingTimeInterval(600)
        try await check(SmokeGraph(target: target), name: "smoke-with-the-blade", playheadAt: upload, isTile: true)

        let identifier = target.targetIdentifier
        try await check(RouteGraph(targetIdentifier: identifier, selection: .constant(nil)), name: "route", isTile: true)
        try await check(RouteGraph(targetIdentifier: identifier, selection: .constant(4)), name: "route-with-a-selection")

        try checkLiveGraphs()
    }

    /// The graphs of a running measurement that began at `now`.
    private func checkLiveGraphs() throws {
        func live(_ host: String = "1.1.1.1", probeType: String = "ICMP", intervalSeconds: Double = 1) -> DemoLive {
            DemoLive(started: now, hosts: [host], probeType: probeType, intervalSeconds: intervalSeconds)
        }
        func check(_ rows: LiveRows, lasting length: LiveRows.AxisLength = .oneMinute, name: String) throws {
            try self.check({ scheme in SmokeDrawing(rows, lasting: length, scheme: scheme) }, height: SmokeGraph.spec.height, name: name)
        }
        try check(LiveRows(of: live(), updates: 4), name: "live-first-seconds")
        try check(LiveRows(of: live(), updates: 48), name: "live-in-an-outage")
        try check(LiveRows(of: live("192.0.2.1"), updates: 30), name: "live-silent-host")
        try check(LiveRows(of: live(intervalSeconds: 0.1), updates: 35), name: "live-ten-pings-a-second")
        try check(LiveRows(of: live(), updates: 300), lasting: .fiveMinutes, name: "live-five-minutes")
        try check(LiveRows(of: live(), updates: 1_800), lasting: .thirtyMinutes, name: "live-thirty-minutes")

        // The Mac wakes up after 144 seconds, and the network changes shortly afterwards. Deriba sends the
        // first ping almost one interval after the end of a sleep, so the updates continue with number 145.
        var rows = try LiveRows(of: live(), updates: 130)
        let fellAsleep = try #require(rows.hosts[0].series.rows.last).end.addingTimeInterval(0.5)
        rows.add(LiveEvent(moment: now.addingTimeInterval(144), start: fellAsleep, eventKind: .computerWoke, message: ""))
        try rows.add(145..<170, of: live())
        try check(rows, name: "live-after-a-sleep")

        let route = live(probeType: "Traceroute")
        // At the end of the outage, only the first router responds. `ceiling` is the scale that the graph had
        // before and must keep.
        for (name, updates, ceiling) in [
            ("live-route", 30, nil), ("live-route-in-an-outage", 48, nil), ("live-route-behind-the-first-router", 52, 15),
        ] as [(String, Int, Double?)] {
            let host = try LiveRows(of: route, updates: updates).hosts[0]
            for (style, name) in [(GraphStyle.solid, name), (.flat, "\(name)-flat")] {
                try self.check({ scheme in
                    RouteDrawing(
                        document: host.route, selection: .constant(nil),
                        context: .atRest(scheme: scheme, isLive: true, style: style), liveCeiling: ceiling
                    )
                }, height: RouteGraph.spec.height, name: name)
            }
        }
    }

    /// The link of the demonstration after its first live sample.
    private func liveLink() async throws -> LiveLink {
        let live = LiveLink()
        let following = Task {
            await live.follow(with: retro)
        }
        while live.latest == nil {
            try await Task.sleep(for: .milliseconds(20))
        }
        following.cancel()
        return live
    }

    /// All figures, because the graphs of the demonstration do not contain every state and every event.
    private func figures(scheme: ColorScheme) -> some View {
        let figures: [Figure] = [
            .computer, .mast(arcs: 1), .mast(arcs: 2), .mast(arcs: 3), .router, .device, .globe,
            .tortoise, .bricks, .cross, .warning, .question,
            .moon, .pause, .play, .lock(isOpen: false), .lock(isOpen: true), .gauge, .pushpin, .dot, .waves, .world, .wrench,
        ]
        let inks = Inks(scheme: scheme, increasesContrast: false)
        return Canvas { graphics, _ in
            for (index, figure) in figures.enumerated() {
                let base = CGPoint(x: 22 + 38 * CGFloat(index), y: 50)
                graphics.figure(figure, on: base, ink: inks.lagoon, inks: inks, stage: Stage(pop: 1))
            }
        }
    }

    /// Compares the 3D and the 2D version of a graph with their pictures. `isTile` adds the versions for the
    /// dashboard.
    private func check<Brick: Graph>(
        _ graph: Brick, name: String, playheadAt moment: Date? = nil, isTile: Bool = false
    ) async throws {
        let document = try await graph.load(from: retro, window: .standard)
        let playhead = Playhead()
        playhead.moment = moment
        func drawing(style: GraphStyle) -> (ColorScheme) -> Brick.Drawing {
            { scheme in graph.drawing(of: document, context: .atRest(scheme: scheme, playhead: playhead, style: style)) }
        }
        try check(drawing(style: .solid), height: Brick.spec.height(for: .solid), name: name)
        try check(drawing(style: .flat), height: Brick.spec.height(for: .flat), name: "\(name)-flat")
        if isTile {
            // The size of the graph in a tile in the smallest window, without the title of the tile.
            try check(drawing(style: .tile), size: CGSize(width: 285, height: 143), name: "\(name)-tile")
        }
        if isTile, Brick.self == SmokeGraph.self {
            try check(drawing(style: .row(hasTimeAxis: true)), size: CGSize(width: 608, height: 86), name: "\(name)-row")
        }
    }

    private func check<Drawing: View>(_ drawing: (ColorScheme) -> Drawing, height: CGFloat, name: String) throws {
        // The widths of a graph on the narrowest page and in a new window.
        for width: CGFloat in [552, 852] {
            try check(drawing, size: CGSize(width: width, height: height), name: "\(name)-\(Int(width))")
        }
    }

    private func check<Drawing: View>(_ drawing: (ColorScheme) -> Drawing, size: CGSize, name: String) throws {
        for scheme in [ColorScheme.light, .dark] {
            let image = try drawing(scheme)
                .frame(width: size.width, height: size.height)
                .background(scheme == .dark ? Color(hex: 0x1E1E1E) : .white)
                .environment(\.colorScheme, scheme)
                .image(scale: 2, isOpaque: true)
            let file = folder.appending(path: "\(name)-\(scheme).png")
            if recordsPictures {
                try write(image, to: file)
            } else {
                try compare(image, withPictureIn: file)
            }
        }
    }

    private func compare(_ image: CGImage, withPictureIn file: URL) throws {
        let picture = try #require(NSBitmapImageRep(data: Data(contentsOf: file))?.cgImage)
        let differences = try Pixels(of: image).differences(from: Pixels(of: picture))
        guard !differences.isEmpty else {
            return
        }
        let name = file.deletingPathExtension().lastPathComponent
        try FileManager.default.createDirectory(at: folderOfDifferences, withIntermediateDirectories: true)
        try write(image, to: folderOfDifferences.appending(path: "\(name).png"))
        try write(
            marking(differences, in: picture).image(scale: 1, isOpaque: true),
            to: folderOfDifferences.appending(path: "\(name)-difference.png")
        )
        Issue.record(
            "\(name) differs from its picture in \(differences.count) pixels. The new drawing and the differences are in \(folderOfDifferences.path)."
        )
    }

    private func write(_ image: CGImage, to file: URL) throws {
        let data = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try data.write(to: file)
    }

    /// The picture in pale colors with the given pixels in red.
    private func marking(_ pixels: [Int], in picture: CGImage) -> some View {
        Canvas { graphics, size in
            let area = CGRect(origin: .zero, size: size)
            graphics.draw(Image(decorative: picture, scale: 1), in: area)
            graphics.fill(Path(area), with: .color(.white.opacity(0.75)))
            let marks = Path { path in
                for pixel in pixels {
                    path.addRect(CGRect(x: pixel % picture.width, y: pixel / picture.width, width: 1, height: 1))
                }
            }
            graphics.fill(marks, with: .color(.red))
        }
        .frame(width: CGFloat(picture.width), height: CGFloat(picture.height))
    }
}

private extension Pixels {
    /// Returns the indices of the pixels that differ from a recorded picture.
    ///
    /// There are two tolerances for each channel: 2 of 255 for rounding errors, and a sixteenth of the
    /// contrast around the pixel, because versions of macOS smooth edges slightly differently. The test still
    /// detects an edge that moves by one point, because its pixels change by the whole contrast.
    func differences(from picture: Pixels) -> [Int] {
        guard width == picture.width, height == picture.height else {
            return Array(0..<picture.width * picture.height)
        }
        guard bytes != picture.bytes else {
            return []
        }
        return (0..<width * height).filter { pixel in
            (0..<4).contains { channel in
                let difference = abs(Int(bytes[pixel * 4 + channel]) - Int(picture.bytes[pixel * 4 + channel]))
                return difference > 2 && difference > picture.contrast(around: pixel, channel: channel) / 16
            }
        }
    }

    /// The difference between the highest and the lowest value of a channel in the 3 by 3 pixels around a
    /// pixel.
    private func contrast(around pixel: Int, channel: Int) -> Int {
        let (row, column) = pixel.quotientAndRemainder(dividingBy: width)
        var darkest = 255, lightest = 0
        for row in max(row - 1, 0)...min(row + 1, height - 1) {
            for column in max(column - 1, 0)...min(column + 1, width - 1) {
                let value = Int(bytes[(row * width + column) * 4 + channel])
                darkest = min(darkest, value)
                lightest = max(lightest, value)
            }
        }
        return lightest - darkest
    }
}
