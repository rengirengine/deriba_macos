import AppKit
import SwiftUI
import Testing
@testable import Deriba

@MainActor
@Suite("The graphs of a measurement that runs")
struct LiveGraphTests {
    private func measurement(probeType: String = "ICMP", intervalSeconds: Double = 1) -> DemoLive {
        DemoLive(
            started: Date(timeIntervalSince1970: 1_797_780_060.204), hosts: ["1.1.1.1"], probeType: probeType, intervalSeconds: intervalSeconds
        )
    }

    private var live: DemoLive { measurement() }

    // MARK: The movement

    @Test(
        "With each new column, the others move to the left by whole pixels and do not change",
        arguments: [552, 701, 852] as [CGFloat], [LiveRows.AxisLength.oneMinute, .tenMinutes]
    )
    func movement(width: CGFloat, length: LiveRows.AxisLength) throws {
        var second = 130
        var rows = try LiveRows(of: live, updates: second)
        func picture() throws -> Pixels {
            try Pixels(of: SmokeDrawing(rows, lasting: length)
                .frame(width: width, height: SmokeGraph.spec.height).image(scale: 2, isOpaque: true))
        }
        // The comparison omits both ends of the axis, where columns and labels appear and disappear.
        let middle = 260..<Int(2 * (width - 190))
        var earlier = try picture()
        for _ in 0..<4 {
            let next = second + Int(rows.document(of: rows.hosts[0].series, lasting: length).resolutionSeconds)
            try rows.add(second..<next, of: live)
            let later = try picture()
            #expect((1...30).contains { shift in later.isEqual(to: earlier, movedLeftBy: shift, in: middle) }, "second \(next)")
            #expect(!later.isEqual(to: earlier, movedLeftBy: 0, in: middle), "second \(next)")
            (earlier, second) = (later, next)
        }
    }

    /// A router receives a ping every five seconds. Its oldest column therefore needs five updates to leave
    /// the graph.
    @Test(
        "The oldest column leaves the stage step by step, and the edges of the others do not change with it",
        arguments: [LiveRows.AxisLength.oneMinute, .fiveMinutes], [false, true]
    )
    func oldestColumn(length: LiveRows.AxisLength, increasesContrast: Bool) throws {
        let live = measurement(probeType: "Traceroute")
        let size = CGSize(width: 852, height: SmokeGraph.spec.height)
        var second = 420
        var rows = try LiveRows(of: live, updates: second)
        func picture() throws -> Pixels {
            try Pixels(of: SmokeDrawing(rows, router: 0, lasting: length, increasesContrast: increasesContrast)
                .frame(width: size.width, height: size.height).image(scale: 2, isOpaque: true))
        }
        // The compared area contains neither the slanted left end of the graph nor the newest column, the
        // event figures and the time axis.
        let columns = Int(2 * (Ruler.gutter(forNumbersLike: "0000 ms") + 24 * Stage.lean.width + 8))..<Int(2 * (size.width - 240))
        let height = Int(2 * PlotFrame.pinLaneHeight)..<Int(2 * (size.height - PlotFrame.timeAxisHeight))
        var earlier = try picture()
        for _ in 0..<6 {
            try rows.add(second..<second + 1, of: live)
            second += 1
            let later = try picture()
            #expect((1...30).contains { shift in later.isEqual(to: earlier, movedLeftBy: shift, in: columns, rows: height) }, "second \(second)")
            earlier = later
        }
    }

    @Test("With Reduce Motion, the tags stay in place while their numbers change, and the bead is not drawn", arguments: [1, 0.1])
    func reducedMotion(intervalSeconds: Double) throws {
        let live = measurement(intervalSeconds: intervalSeconds)
        let size = CGSize(width: 852, height: SmokeGraph.spec.height)
        let edgeOfTags = size.width - Tag.width(title: "000.0 ms", detail: "90% were faster") - 2
        var rows = try LiveRows(of: live, updates: 20)
        /// A narrow strip at the left edges of the tags, where their connecting lines end.
        func edgesOfTags(reducesMotion: Bool) throws -> Pixels {
            let image = try SmokeDrawing(rows, lasting: .oneMinute, reducesMotion: reducesMotion)
                .frame(width: size.width, height: size.height).image(scale: 2)
            return try Pixels(of: #require(image.cropping(to: CGRect(x: 2 * edgeOfTags, y: 0, width: 2, height: 2 * size.height))))
        }
        let edges = try edgesOfTags(reducesMotion: true), movingEdges = try edgesOfTags(reducesMotion: false)
        #expect((0..<edges.height).contains { y in edges.isOpaque(x: 0, y: y) })
        var hasMoved = false
        for second in 20..<41 {
            try rows.add(second..<second + 1, of: live)
            #expect(try edgesOfTags(reducesMotion: true).isEqual(to: edges), "second \(second)")
            hasMoved = try hasMoved || !edgesOfTags(reducesMotion: false).isEqual(to: movingEdges)
        }
        #expect(hasMoved)

        func picture(reducesMotion: Bool, isMeasuring: Bool) throws -> Pixels {
            let context = GraphContext(
                isRecording: isMeasuring, playhead: playhead, navigation: Navigation(), inks: Inks(scheme: .light, increasesContrast: false),
                clock: .atRest, reducesMotion: reducesMotion, reducesTransparency: true, isLive: true
            )
            let drawing = SmokeDrawing(
                series: rows.document(of: rows.hosts[0].series, lasting: .oneMinute), chartTitle: "", caption: "", context: context,
                liveCeiling: 20, livePingCount: 1
            )
            return try Pixels(of: drawing.frame(width: size.width, height: size.height).image(scale: 2))
        }
        #expect(try picture(reducesMotion: true, isMeasuring: true).isEqual(to: picture(reducesMotion: true, isMeasuring: false)))
        #expect(try !picture(reducesMotion: false, isMeasuring: true).isEqual(to: picture(reducesMotion: false, isMeasuring: false)))

        /// The vertical center between the highest and the lowest edge of the tags.
        func middle(of edges: Pixels) throws -> Int {
            let rows = (0..<edges.height).filter { y in edges.isOpaque(x: 0, y: y) }
            return try (#require(rows.first) + #require(rows.last)) / 2
        }
        // The pings of these seconds are lost.
        for second in 41..<46 {
            try rows.add(second..<second + 1, of: live)
            #expect(try abs(middle(of: edgesOfTags(reducesMotion: true)) - middle(of: edges)) <= 1, "second \(second)")
        }
        #expect(rows.hosts[0].series.isSilent)
    }

    // MARK: The scale

    /// A column whose pings took `milliseconds`, or whose pings were lost if it is nil. The column represents
    /// `seconds` seconds of an axis of one minute.
    private func column(_ milliseconds: Double?, pingCount: Int = 1, seconds: Int = 1) -> SmokeColumn {
        SmokeColumn(
            period: .now...(.now), partOfAxis: Double(seconds) / 60, pingCount: pingCount, median: milliseconds, nineOfTen: milliseconds,
            fastest: milliseconds, slowest: milliseconds, lossPercent: milliseconds == nil ? 100 : 0
        )
    }

    /// The successive upper limits of the scale while these columns arrive in a graph with an axis of one
    /// minute.
    private func ceilings(of columns: [SmokeColumn], seconds: Int) -> [Double] {
        var ceilings: [Double] = []
        for index in columns.indices {
            let visible = Array(columns[max(index - 60 / seconds + 1, 0)...index])
            if let ceiling = SmokeColumn.liveCeiling(of: visible, after: ceilings.last), ceiling != ceilings.last {
                ceilings.append(ceiling)
            }
        }
        return ceilings
    }

    @Test("The scale ignores a single slow ping, which does not flatten the others")
    func slowPing() {
        let usual = (0..<40).map { index in column(12 + Double(index % 5)) }
        #expect(SmokeColumn.liveCeiling(of: usual, after: nil) == 20)
        #expect(SmokeColumn.liveCeiling(of: usual + [column(800)], after: nil) == 20)
        // The scale must include the only ping. The second ping shows that the first one was exceptionally
        // slow.
        #expect(SmokeColumn.liveCeiling(of: [column(800)], after: nil) == 1_000)
        #expect(SmokeColumn.liveCeiling(of: [column(800), column(12)], after: 1_000) == 15)
    }

    @Test("A slow ping every now and then does not move the scale back and forth", arguments: [
        (seconds: 1, pause: 20), (1, 22), (1, 25), (1, 28), (1, 30), (1, 45), (5, 20), (5, 30), (5, 35), (5, 40), (5, 55), (10, 40), (10, 50),
    ])
    func repeatedSlowPings(seconds: Int, pause: Int) {
        // The slow pings stop after ten minutes.
        let columns = stride(from: 0, to: 720, by: seconds).map { second in
            column(second % pause == 10 && second < 600 ? 150 : 12 + Double(second % 3) / 2, seconds: seconds)
        }
        // With more than two slow pings on the time axis, the scale increases once. It decreases when they
        // have left the axis.
        #expect(ceilings(of: columns, seconds: seconds) == (pause < 30 ? [15, 200, 15] : [15]))
    }

    @Test("A new scale is above all columns but one, unless two pings were much slower than the others")
    func newScale() {
        func ceiling(_ milliseconds: [Double], after last: Double?) -> Double? {
            SmokeColumn.liveCeiling(of: milliseconds.map { milliseconds in column(milliseconds, seconds: 5) }, after: last)
        }
        let usual = [20.0, 21, 19, 20, 22, 20, 21, 20, 20]
        #expect(ceiling(usual + [31, 45], after: nil) == 40)
        #expect(ceiling(usual + [800, 750], after: nil) == 50)
        #expect(ceiling(usual + [800, 750], after: 30) == 30)
        // The third column is slightly above the scale.
        #expect(ceiling(usual + [800, 750, 31], after: 30) == 80)
    }

    @Test("Each check of a web page is within the scale, because the axis has room for a few of them", arguments: [12, 30, 60])
    func fewColumns(seconds: Int) {
        let columns = [220, 260, 180, 240, 1_800, 210, 250, 190, 230, 260, 220, 180].map { milliseconds in
            column(milliseconds, seconds: seconds)
        }
        #expect(ceilings(of: columns, seconds: seconds).max() == 2_000)
        var last: Double?
        for index in columns.indices {
            let visible = columns[max(index - 60 / seconds + 1, 0)...index]
            last = SmokeColumn.liveCeiling(of: Array(visible), after: last)
            #expect(visible.allSatisfy { column in column.slowest! <= last! })
        }
    }

    @Test("The scale stays while the columns fill more than the half of the stage")
    func steadyScale() {
        func ceiling(_ milliseconds: Double, after last: Double) -> Double? {
            SmokeColumn.liveCeiling(of: Array(repeating: column(milliseconds), count: 40), after: last)
        }
        #expect([19.9, 15, 10.1].map { milliseconds in ceiling(milliseconds, after: 20) } == [20, 20, 20])
        #expect(ceiling(20.1, after: 20) == 25)
        #expect(ceiling(10, after: 20) == 15)
        // Another ping with the same time must not change a new scale.
        for milliseconds in stride(from: 0.05, to: 300, by: 0.37) {
            let last = ceiling(milliseconds, after: 1_000_000)
            #expect(last.map { last in ceiling(milliseconds, after: last) } == last)
        }
    }

    @Test("The scale does not have an end before the first reply, and keeps its end while all pings are lost")
    func scaleWithoutReplies() {
        #expect(SmokeColumn.liveCeiling(of: [column(nil)], after: nil) == nil)
        #expect(SmokeColumn.liveCeiling(of: [column(nil)], after: 20) == 20)
    }

    /// During the entrance animation of the second clock, the columns are briefly taller than at rest.
    @Test(
        "A column beyond the scale is one solid with a whole lid at the top of the stage",
        arguments: [60, 300], [GraphClock.atRest, GraphClock(sinceEntrance: 0.2, sinceArrival: Clay.arrivalSeconds)]
    )
    func columnBeyondScale(columnCount: Int, clock: GraphClock) throws {
        // The scale ends at 15 ms. The column `tallest` is slightly higher, but it does not count as beyond
        // the scale.
        let beyond = columnCount / 2, tallest = beyond + 10
        let columns = (0..<columnCount).map { index in (1, index == beyond ? 150 : index == tallest ? 15.2 : 12) }
        let context = GraphContext(
            isRecording: true, playhead: playhead, navigation: Navigation(), inks: Inks(scheme: .light, increasesContrast: false),
            clock: clock, reducesMotion: false, reducesTransparency: true, isLive: true
        )
        let drawing = SmokeDrawing(series: series(columns), chartTitle: "", caption: "", context: context, liveCeiling: 15, livePingCount: 1)
        let size = CGSize(width: 852, height: SmokeGraph.spec.height), scale: CGFloat = 4
        let pixels = try Pixels(of: drawing.frame(width: size.width, height: size.height).image(scale: scale))
        let start = Ruler.gutter(forNumbersLike: "0000 ms")
        let end = size.width - PlotMargins.tagGutter(title: "000.0 ms", detail: "90% were faster", depth: 24)
        let front = context.inks.lagoon.body.resolve(in: EnvironmentValues())
        let edge = context.inks.lagoon.deep.resolve(in: EnvironmentValues())

        func middle(ofColumn index: Int) -> Int {
            Int(scale * (start + (end - start) * (CGFloat(index) + 0.5) / CGFloat(columnCount)))
        }
        /// The vertical ranges in which a column has the color of its front. A column that is a single solid
        /// has one range.
        func pieces(ofColumn index: Int) -> [Range<Int>] {
            Array((0..<pixels.height).indices { y in pixels.hasColor(front, x: middle(ofColumn: index), y: y) }.ranges)
        }
        for index in [5, tallest, beyond] {
            #expect(pieces(ofColumn: index).count == 1, "column \(index)")
        }
        // The outline must be closed: at each horizontal position, the topmost pixel has the color of an
        // edge.
        let openPlaces = (Int(scale * start)..<Int(scale * end)).filter { x in
            (0..<pixels.height).first { y in pixels.isOpaque(x: x, y: y) }.map { y in !pixels.hasColor(edge, x: x, y: y) } ?? true
        }
        #expect(openPlaces.isEmpty)
    }

    /// The numbers of the vertical axis after a graph has shown these documents one after the other.
    private func numbersOnRuler(of graphs: [some View], height: CGFloat) throws -> Pixels {
        let view = NSHostingView(rootView: graphs[0])
        view.frame = CGRect(x: 0, y: 0, width: 852, height: height)
        for graph in graphs {
            view.rootView = graph
            view.layoutSubtreeIfNeeded()
        }
        let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let ruler = CGRect(x: 0, y: 0, width: bitmap.pixelsWide / 20, height: bitmap.pixelsHigh)
        return try Pixels(of: #require(bitmap.cgImage?.cropping(to: ruler)))
    }

    @Test("The two graphs keep the scale that they had")
    func rememberedScale() throws {
        func smokeGraphs(_ milliseconds: Double...) throws -> Pixels {
            try numbersOnRuler(of: milliseconds.map { time in
                smokeGraph(of: series(Array(repeating: (1, time), count: 5)))
            }, height: SmokeGraph.spec.height)
        }
        #expect(try smokeGraphs(17, 12).isEqual(to: smokeGraphs(17)))
        #expect(try !smokeGraphs(12).isEqual(to: smokeGraphs(17)))

        let live = measurement(probeType: "Traceroute")
        func routeGraphs(afterUpdates updates: Int...) throws -> Pixels {
            try numbersOnRuler(of: updates.map { count in
                routeGraph(of: try LiveRows(of: live, updates: count))
            }, height: RouteGraph.spec.height)
        }
        // At the end of the outage, only the first router responds.
        #expect(try routeGraphs(afterUpdates: 30, 52).isEqual(to: routeGraphs(afterUpdates: 30)))
        #expect(try !routeGraphs(afterUpdates: 52).isEqual(to: routeGraphs(afterUpdates: 30)))
    }

    @Test("The blocks of the Route graph keep their places while the numbers on the tags change", arguments: [9.9, 100, nil])
    func steadyBlocks(lossPercent: Double?) throws {
        let live = measurement(probeType: "Traceroute")
        let route = try LiveRows(of: live, updates: 30).hosts[0].route
        func blocks(lossPercent: Double?) throws -> Pixels {
            let hops = route.hops.map { hop in
                Hop(
                    hopNumber: hop.hopNumber, addresses: hop.addresses, statistics: hop.statistics,
                    continuingMedianMilliseconds: hop.continuingMedianMilliseconds, continuingLossPercent: lossPercent
                )
            }
            let document = HopsDocument(
                destinationHopNumber: route.destinationHopNumber, hops: hops, lossStartsAtHopNumber: lossPercent == nil ? nil : 1,
                routeEntries: [], routeSince: nil, target: route.target
            )
            let drawing = RouteDrawing(document: document, selection: .constant(nil), context: .atRest(isLive: true), liveCeiling: 15)
            let size = CGSize(width: 852, height: RouteGraph.spec.height)
            let image = try drawing.frame(width: size.width, height: size.height).image(scale: 2)
            // The floor under the blocks shows their positions regardless of their colors.
            return try Pixels(of: #require(image.cropping(to: CGRect(x: 0, y: 2 * size.height - 40, width: 2 * size.width, height: 40))))
        }
        #expect(try blocks(lossPercent: lossPercent).isEqual(to: blocks(lossPercent: 10)))
    }

    @Test("The strings and the tags of a route do not cover the empty plates and their question marks", arguments: [
        1, 2, 3,
    ], [5, 12, 16])
    func outageOnRoute(answeringCount: Int, hopCount: Int) throws {
        func statistics(_ milliseconds: Double?) -> PingStatistics {
            PingStatistics(
                sent: 60, lost: milliseconds == nil ? 60 : 0, notSent: 0, measuredSeconds: 60, lossPercent: milliseconds == nil ? 100 : 0,
                medianMilliseconds: milliseconds, jitterMilliseconds: nil, fastestMilliseconds: milliseconds, slowestMilliseconds: milliseconds
            )
        }
        let hops = (1...hopCount).map { number in
            let milliseconds = number <= answeringCount ? 0.6 * Double(number) : nil
            return Hop(
                hopNumber: number, addresses: ["192.0.2.\(number)"], statistics: statistics(milliseconds),
                continuingMedianMilliseconds: milliseconds, continuingLossPercent: milliseconds == nil ? 100 : 0
            )
        }
        let document = HopsDocument(
            destinationHopNumber: nil, hops: hops, lossStartsAtHopNumber: answeringCount + 1, routeEntries: [], routeSince: nil,
            target: TargetSummary(targetIdentifier: "host", host: "192.0.2.99", measuredSince: nil, statistics: statistics(nil), problem: "")
        )
        let inks = Inks(scheme: .light, increasesContrast: false)
        let faces = [inks.slate, inks.slate.quiet].flatMap { ink in [ink.body, ink.lid] }
            .map { color in color.resolve(in: EnvironmentValues()) }
        for width in [552, 852] as [CGFloat] {
            func picture(sinceEntrance: Double) throws -> Pixels {
                let context = GraphContext(
                    isRecording: true, playhead: playhead, navigation: Navigation(), inks: inks,
                    clock: GraphClock(sinceEntrance: sinceEntrance, sinceArrival: Clay.arrivalSeconds), reducesMotion: false,
                    reducesTransparency: true, isLive: true
                )
                let drawing = RouteDrawing(document: document, selection: .constant(nil), context: context, liveCeiling: 15)
                return try Pixels(of: drawing.frame(width: width, height: RouteGraph.spec.height).image(scale: 1))
            }
            // The tags appear at the end of the entrance animation. Shortly before, the solids have almost
            // reached their final positions.
            let withTags = try picture(sinceEntrance: Clay.entranceSeconds)
            let withoutTags = try picture(sinceEntrance: Clay.entranceSeconds - 0.002)
            let covered = (0..<withTags.height).flatMap { y in (0..<withTags.width).map { x in (x, y) } }.filter { x, y in
                let start = (y * withTags.width + x) * 4
                return (start..<start + 3).contains { index in abs(Int(withTags.bytes[index]) - Int(withoutTags.bytes[index])) > 30 }
            }
            #expect(!covered.isEmpty)
            #expect(!covered.contains { x, y in faces.contains { color in withoutTags.hasColor(color, x: x, y: y) } }, "width \(width)")
        }
    }

    // MARK: The levels of a column (terraces)

    @Test("The usual number of pings in a column decides about the terraces, and a few columns do not change it")
    func usualPingCount() {
        func count(_ counts: [Int], after last: Int?) -> Int? {
            SmokeColumn.livePingCount(of: counts.map { count in column(12, pingCount: count) }, after: last)
        }
        #expect(count([], after: nil) == nil)
        #expect(count([], after: 8) == 8)
        let slowPages = (0..<60).map { index in 8 + index % 2 }
        #expect(count(slowPages, after: nil).map { count in count < 10 } == true)
        // One column has ten checks, and the later ones have fewer.
        #expect(count(slowPages + [10], after: 8) == 8)
        #expect(count(slowPages, after: 8) == 8)
        // If a page takes 1.5 intervals, the columns alternate between one and two checks.
        #expect(count([2, 1, 2, 1, 2], after: 1) == 1)
        #expect(count([1, 2, 1, 2, 1], after: 2) == 2)
        // The interval or the time axis has changed.
        #expect(count([10, 10, 10, 10, 1], after: 1) == 10)
        #expect(count([1, 1, 1, 1, 10], after: 10) == 1)
        // On a long axis, the newest column does not have all of its pings yet.
        #expect(count([6, 1], after: 6) == 6)
    }

    /// A series with one column per second. All pings of a column have the same round-trip time, or they were
    /// lost.
    private func series(_ columns: [(pingCount: Int, milliseconds: Double?)]) -> SeriesDocument {
        let rows = columns.enumerated().map { index, column in
            SeriesRow(
                end: live.started.addingTimeInterval(Double(index)),
                statistics: PingStatistics(
                    sent: column.pingCount, lost: column.milliseconds == nil ? column.pingCount : 0, notSent: 0, measuredSeconds: 1,
                    lossPercent: column.milliseconds == nil ? 100 : 0, medianMilliseconds: column.milliseconds, jitterMilliseconds: nil,
                    fastestMilliseconds: column.milliseconds, slowestMilliseconds: column.milliseconds
                ),
                distributionMilliseconds: column.milliseconds.map { time in Array(repeating: time, count: column.pingCount) } ?? []
            )
        }
        return SeriesDocument(
            start: live.started.addingTimeInterval(-1), end: live.started.addingTimeInterval(Double(rows.count - 1)),
            marks: [], resolutionSeconds: 1, rows: rows
        )
    }

    /// The text that VoiceOver reads for the column with the most pings after a live graph has shown these
    /// documents one after the other.
    private func reading(of documents: [[(pingCount: Int, milliseconds: Double?)]]) throws -> String {
        playhead.moment = nil
        let view = NSHostingView(rootView: smokeGraph(of: series(documents[0])))
        view.frame = CGRect(x: 0, y: 0, width: 852, height: 220)
        for document in documents {
            view.rootView = smokeGraph(of: series(document))
            view.layoutSubtreeIfNeeded()
        }
        let columns = documents[documents.count - 1]
        let index = try #require(columns.indices.max { first, second in columns[first].pingCount < columns[second].pingCount })
        playhead.moment = live.started.addingTimeInterval(Double(index) - 0.5)
        view.layoutSubtreeIfNeeded()
        return try #require(words(in: view).last)
    }

    @Test("A column with one ping says when it was sent and what became of it, and not how large the loss is")
    func onePing() throws {
        let time = Format.timeWithSeconds(live.started)
        #expect(try reading(of: [[(1, 12)]]) == "\(time): Ping \(Format.milliseconds(12))")
        #expect(try reading(of: [[(1, nil)]]) == "\(time): Ping Lost")
        #expect(try reading(of: [[(2, nil)]]) == "\(time): Lost \(Format.percent(100))")
    }

    /// The names of the levels in a live graph that has shown these documents one after the other. Each
    /// document contains the number of pings of each column.
    private func terraces(_ documents: [Int]...) throws -> [String] {
        let reading = try reading(of: documents.map { pingCounts in pingCounts.map { count in (count, 12) } })
        return ["Fastest", "Median", "90% within", "Slowest"].filter(reading.contains)
    }

    @Test("One ping is one solid, fewer than ten pings are two terraces, and more pings are three")
    func terraces() throws {
        #expect(try terraces([1, 1, 1, 2]) == ["Median"])
        #expect(try terraces([9, 8, 9]) == ["Fastest", "Slowest"])
        #expect(try terraces([10, 10, 10]) == ["Median", "90% within", "Slowest"])
        // One column has ten checks, and the others have eight or nine.
        #expect(try terraces([8, 9, 10, 8, 9]) == ["Fastest", "Slowest"])
        // The graph keeps the levels that it had.
        #expect(try terraces([1, 2, 1, 2, 1], [2, 1, 2, 1, 2]) == ["Median"])
        #expect(try terraces([2, 1, 2, 1, 2], [1, 2, 1, 2, 1]) == ["Fastest", "Slowest"])
    }

    @Test("The bead lies on the newest column while Deriba measures, and only then", .stopsHang)
    func bead() async throws {
        let view = NSHostingView(
            rootView: GraphOfPinger(series: series(Array(repeating: (1, 12), count: 5))).environment(app).environment(playhead)
        )
        // Animations run only in a view that belongs to a window. This window never appears on the screen.
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 852, height: SmokeGraph.spec.height), styleMask: .borderless, backing: .buffered, defer: true
        )
        window.isReleasedWhenClosed = false
        window.contentView = view
        func picture() throws -> Pixels {
            window.layoutIfNeeded()
            let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            return try Pixels(of: #require(bitmap.cgImage))
        }
        // The tag appears after the entrance animation.
        var still = try picture()
        while !(0..<still.height).contains(where: { y in still.hasInk(x: still.width - 80, y: y) }) {
            try await Task.sleep(for: .milliseconds(50))
            still = try picture()
        }
        app.pinger.target.host = "1.1.1.1"
        app.pinger.start()
        #expect(try !picture().isEqual(to: still))
        app.pinger.stop()
        while app.pinger.isMeasuring {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(try picture().isEqual(to: still))
    }

    // MARK: The pointer and VoiceOver

    private let app = AppModel(arguments: ["--demo"], installation: nil, defaults: MemoryDefaults())
    private let playhead = Playhead()

    private func smokeGraph(of series: SeriesDocument) -> some View {
        LiveSmokeGraph(title: "1.1.1.1", series: series, isMeasuring: true)
            .environment(app).environment(playhead).environment(\.accessibilityEnabled, true)
    }

    private func smokeGraph(of rows: LiveRows) -> some View {
        smokeGraph(of: rows.document(of: rows.hosts[0].series, lasting: .oneMinute))
    }

    private func routeGraph(of rows: LiveRows) -> some View {
        LiveRouteGraph(title: "1.1.1.1", route: rows.hosts[0].route, isMeasuring: true, selection: .constant(nil))
            .environment(app).environment(playhead).environment(\.accessibilityEnabled, true)
    }

    @Test("VoiceOver finds the same words at each second")
    func steadyWords() throws {
        var rows = try LiveRows(of: live, updates: 10)
        let view = NSHostingView(rootView: smokeGraph(of: rows))
        view.frame = CGRect(x: 0, y: 0, width: 852, height: 220)
        for second in 10..<13 {
            #expect(words(in: view) == ["1.1.1.1, Smoke graph", "Pings", "None is selected."])
            try rows.add(second..<second + 1, of: live)
            view.rootView = smokeGraph(of: rows)
            view.layoutSubtreeIfNeeded()
        }
    }

    @Test("The audio graph says the seconds of the pings")
    func audioGraph() throws {
        let view = NSHostingView(rootView: smokeGraph(of: series([(1, 12), (1, 13)])))
        view.frame = CGRect(x: 0, y: 0, width: 852, height: SmokeGraph.spec.height)
        view.layoutSubtreeIfNeeded()
        let chart: AXChartDescriptor? = accessibilityElements(in: view).lazy
            .compactMap { element in answer(to: "accessibilityChartDescriptor", of: element) }.first
        let axis = try #require(chart?.xAxis as? AXNumericDataAxisDescriptor)
        #expect(axis.valueDescriptionProvider(2) == Format.timeWithSeconds(live.started.addingTimeInterval(1)))
    }

    @Test("The columns move past the pointer, and the blade stays exactly under it")
    func bladeStaysUnderPointer() throws {
        var rows = try LiveRows(of: live, updates: 90)
        let view = NSHostingView(rootView: smokeGraph(of: rows))
        view.frame = CGRect(x: 0, y: 0, width: 852, height: 220)
        view.layoutSubtreeIfNeeded()
        func frame() -> PlotFrame {
            PlotFrame(size: view.frame.size, margins: PlotMargins(), span: rows.axis(lasting: .oneMinute), livePixel: 0.5)
        }
        let x: CGFloat = 400
        let part = (x - frame().area.minX) / frame().area.width
        let first = frame().moment(atX: x)
        playhead.stand(at: first, partOfLiveAxis: part)
        for second in 90..<100 {
            try rows.add(second..<second + 1, of: live)
            let moment = try #require(frame().moment(of: playhead))
            #expect(abs(frame().x(moment) - x) < 0.001)
            view.rootView = smokeGraph(of: rows)
            view.layoutSubtreeIfNeeded()
            // VoiceOver does not announce every column that passes the pointer.
            #expect(words(in: view).last == "None is selected.")
        }
        // The columns move by whole pixels, so the time is not exact.
        #expect(abs(try #require(playhead.moment).timeIntervalSince(first) - 10) < 0.1)
    }

    @Test("A glass that fades goes on fading when a column passes it")
    func fadingBladeIsPassed() {
        playhead.stand(at: live.started, partOfLiveAxis: 0.5)
        playhead.leave()
        playhead.pass(live.started.addingTimeInterval(1))
        #expect(playhead.isLeaving)
        #expect(playhead.moment == live.started.addingTimeInterval(1))
        // A blade that the keyboard has set does not depend on a position on the axis, so a column does not
        // pass it.
        playhead.moment = live.started
        playhead.pass(live.started.addingTimeInterval(1))
        #expect(playhead.moment == live.started)
    }

    @Test("VoiceOver does not repeat the column of its blade while the column changes")
    func changingColumn() {
        let view = NSHostingView(rootView: smokeGraph(of: series([(1, 12), (1, 13)])))
        view.frame = CGRect(x: 0, y: 0, width: 852, height: 220)
        playhead.moment = live.started.addingTimeInterval(0.5)
        view.layoutSubtreeIfNeeded()
        let reading = words(in: view)
        #expect(reading.last?.contains("Ping") == true)
        view.rootView = smokeGraph(of: series([(1, 12), (1, 14)]))
        view.layoutSubtreeIfNeeded()
        #expect(words(in: view) == reading)
        // The next blade reads the current value of the column.
        playhead.moment = nil
        view.layoutSubtreeIfNeeded()
        playhead.moment = live.started.addingTimeInterval(0.4)
        view.layoutSubtreeIfNeeded()
        #expect(words(in: view).last?.contains("Ping") == true)
        #expect(words(in: view) != reading)
    }

    @Test("A blade that the keyboard has set moves with its column, until the column leaves the axis")
    func bladeMovesWithColumn() throws {
        var rows = try LiveRows(of: live, updates: 90)
        let view = NSHostingView(rootView: smokeGraph(of: rows))
        view.frame = CGRect(x: 0, y: 0, width: 852, height: 220)
        playhead.moment = rows.axis(lasting: .oneMinute).lowerBound.addingTimeInterval(5.5)
        view.layoutSubtreeIfNeeded()
        let reading = words(in: view)
        #expect(reading.last?.contains("Ping") == true)
        try rows.add(90..<94, of: live)
        view.rootView = smokeGraph(of: rows)
        view.layoutSubtreeIfNeeded()
        #expect(words(in: view) == reading)
        try rows.add(94..<100, of: live)
        view.rootView = smokeGraph(of: rows)
        view.layoutSubtreeIfNeeded()
        #expect(words(in: view).last == "None is selected.")
    }

    @Test("The blade follows a pointer whose button is down, and it leaves with it")
    func bladeFollowsDrag() async throws {
        let rows = try LiveRows(of: live, updates: 90)
        // A nonactivating panel receives clicks without activating the test process.
        let panel = NSPanel(
            contentRect: CGRect(x: 0, y: 0, width: 852, height: 220), styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false
        )
        panel.isReleasedWhenClosed = false
        let view = NSHostingView(rootView: smokeGraph(of: rows))
        panel.contentView = view
        // SwiftUI recognizes gestures only in a visible window.
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        defer { panel.close() }
        view.layoutSubtreeIfNeeded()
        func send(_ type: NSEvent.EventType, x: CGFloat, y: CGFloat) async throws {
            panel.sendEvent(try #require(NSEvent.mouseEvent(
                with: type, location: CGPoint(x: x, y: y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            )))
            try await Task.sleep(for: .milliseconds(20))
        }
        try await send(.leftMouseDown, x: 300, y: 100)
        try await send(.leftMouseDragged, x: 310, y: 100)
        let first = try #require(playhead.moment)
        try await send(.leftMouseDragged, x: 400, y: 100)
        #expect(try #require(playhead.moment) > first)
        #expect(!playhead.isLeaving)
        // The pointer is above the graph, and the button is still down.
        try await send(.leftMouseDragged, x: 400, y: 260)
        #expect(playhead.isLeaving)
        try await send(.leftMouseUp, x: 400, y: 260)
        try await Task.sleep(for: .seconds(Clay.fadeSeconds + 0.2))
        #expect(playhead.moment == nil)
    }

    @Test("A step from the newest column leads to the present, without the blade")
    func stepToThePresent() {
        let plot = TimePlot(
            context: .atRest(playhead: playhead, isLive: true), span: live.started...live.started.addingTimeInterval(2),
            stops: [0, 1].map { second in live.started.addingTimeInterval(second)...live.started.addingTimeInterval(second + 1) },
            stopsTitle: "Pings", reading: { _ in nil }, marks: { _, _ in }
        )
        plot.step(by: -1)
        plot.step(by: -1)
        #expect(playhead.moment.flatMap(plot.stopIndex) == 0)
        plot.step(by: 1)
        #expect(playhead.moment.flatMap(plot.stopIndex) == 1)
        plot.step(by: 1)
        #expect(playhead.moment == nil)
    }

    @Test("The Route graph stands still while the pointer is on it, and then continues at the present")
    func routeGraphStandsStill() throws {
        let live = measurement(probeType: "Traceroute")
        var rows = try LiveRows(of: live, updates: 30)
        let view = NSHostingView(rootView: routeGraph(of: rows))
        // The window never appears on the screen. It must not be deferred, because a deferred window has no
        // number and SwiftUI would ignore its events.
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 852, height: RouteGraph.spec.height), styleMask: .borderless, backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        func pointer(_ type: NSEvent.EventType) throws -> NSEvent {
            let area = try #require(view.trackingAreas.last)
            return try #require(NSEvent.enterExitEvent(
                with: type, location: CGPoint(x: 400, y: 100), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, trackingNumber: unsafeBitCast(area, to: Int.self), userData: nil
            ))
        }
        let route = words(in: view)
        try view.mouseEntered(with: pointer(.mouseEntered))
        try rows.add(30..<45, of: live)
        view.rootView = routeGraph(of: rows)
        view.layoutSubtreeIfNeeded()
        #expect(words(in: view) == route)
        try view.mouseExited(with: pointer(.mouseExited))
        view.layoutSubtreeIfNeeded()
        #expect(words(in: view).contains("Router at Hop 1"))
        #expect(words(in: view) != route)
    }

    // MARK: The cost

    /// Each graph of a host needs a new picture every second.
    @Test("A picture takes a small part of a second, also with the pings of 30 minutes", arguments: [
        (LiveRows.AxisLength.fiveMinutes, 1), (.fiveMinutes, 0.1), (.thirtyMinutes, 1),
    ])
    func cost(length: LiveRows.AxisLength, intervalSeconds: Double) throws {
        let live = measurement(intervalSeconds: intervalSeconds)
        let rows = try LiveRows(of: live, updates: Int(length.seconds))
        let times = try (0..<15).map { _ in
            try ContinuousClock().measure {
                _ = try SmokeDrawing(rows, lasting: length).frame(width: 852, height: SmokeGraph.spec.height).image(scale: 2)
            }
        }.sorted()
        print("A graph of \(Int(length.seconds)) seconds with a ping every \(intervalSeconds) seconds takes \(times[7]).")
        #expect(times[7] < .milliseconds(250))
    }
}

private struct GraphOfPinger: View {
    let series: SeriesDocument
    @Environment(AppModel.self) private var app

    var body: some View {
        LiveSmokeGraph(title: "1.1.1.1", series: series, isMeasuring: app.pinger.isMeasuring)
    }
}
