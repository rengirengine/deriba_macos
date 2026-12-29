import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import Deriba

@Suite("The dashboard of the overview")
@MainActor
struct DashboardTests {
    private func demonstration() async -> AppModel {
        let app = AppModel(arguments: [AppModel.demonstrationArgument], installation: nil, defaults: MemoryDefaults())
        await app.monitor.read()
        return app
    }

    @Test("All graphs of the connection and all hosts are shown at first, the most important ones first")
    func tiles() async {
        let app = await demonstration()
        let tiles = DashboardCatalog.tiles(for: app)
        #expect(Set(tiles.map(\.id)).count == tiles.count)
        #expect(tiles.filter { tile in tile.part == .connection }.map(\.title)
            == ["Outages", "Wi-Fi Signal", "Traffic of This Mac", "Connection Under Load"])
        let hosts = tiles.filter { tile in tile.part == .hosts }
        #expect(hosts.count == app.monitor.targets.count)
        #expect(hosts.first?.place == .localNetwork)
        #expect(tiles.allSatisfy { tile in tile.isStarter || tile.part == .routes })
        #expect(tiles.filter { tile in tile.part == .routes && tile.isStarter }.count == 1)
    }

    @Test("Of many hosts, the first ones have a row, and so does each host with a problem")
    func manyHosts() {
        func hosts(_ count: Int, problemAt problem: Int? = nil) -> [DashboardTile] {
            (0..<count).map { index in
                DashboardTile(
                    id: "\(index)", title: "", part: .hosts, place: .internet,
                    isStarter: DashboardCatalog.isStarter(hostAt: index, of: count), hasProblem: index == problem,
                    graph: OutagesGraph(selection: .constant(nil))
                )
            }
        }
        var choice = DashboardChoice()
        func shown(_ hosts: [DashboardTile], withAll: Bool = false) -> [String] {
            hosts.filter { host in choice.shows(host, withAllHosts: withAll) }.map(\.id)
        }
        #expect(shown(hosts(7)).count == 7)
        let many = hosts(20)
        #expect(shown(many) == ["0", "1", "2", "3", "4", "5"])
        #expect(shown(hosts(20, problemAt: 15)).last == "15")
        #expect(shown(many, withAll: true).count == 20)
        // A host that the user shows gets a row. A host that the user hides remains hidden, even if the
        // dashboard shows all hosts or the host has a problem.
        choice.set(many[12], isShown: true)
        choice.set(many[15], isShown: false, withAllHosts: true)
        #expect(shown(many) == ["0", "1", "2", "3", "4", "5", "12"])
        #expect(shown(hosts(20, problemAt: 15), withAll: true).count == 19)
        // Reversing both choices restores the defaults.
        choice.set(many[12], isShown: false)
        choice.set(many[15], isShown: true, withAllHosts: true)
        #expect(choice == DashboardChoice())
    }

    @Test("The choice of the person is kept")
    func choice() async throws {
        let tiles = DashboardCatalog.tiles(for: await demonstration())
        let firstStarter = tiles.first(where: \.isStarter)
        let starter = try #require(firstStarter)
        let other = DashboardTile(
            id: "other", title: "", part: .routes, place: .route, isStarter: false, graph: OutagesGraph(selection: .constant(nil))
        )
        var choice = DashboardChoice()
        #expect(choice.shows(starter) && !choice.shows(other))
        choice.set(starter, isShown: false)
        choice.set(other, isShown: true)
        let stored = try #require(DashboardChoice(rawValue: choice.rawValue))
        #expect(!stored.shows(starter) && stored.shows(other))
        choice.set(starter, isShown: true)
        choice.set(other, isShown: false)
        #expect(choice.shows(starter) && !choice.shows(other))
        #expect(DashboardChoice(rawValue: "not a choice") == nil)
    }

    @Test("The smallest page has two columns, and no tile stands alone below full lines")
    func columns() {
        #expect(TileGrid.columnCount(in: PageSize.smallestWidth - 48, tileCount: 4) == 2)
        #expect(TileGrid.columnCount(in: 100, tileCount: 4) == 1)
        #expect(TileGrid.columnCount(in: 909, tileCount: 3) == 3)
        #expect(TileGrid.columnCount(in: 909, tileCount: 4) == 2)
        #expect(TileGrid.columnCount(in: 909, tileCount: 5) == 3)
        #expect(TileGrid.columnCount(in: 1_170, tileCount: 4) == 4)
        // With two columns, the tiles would exceed their maximum width.
        #expect(TileGrid.columnCount(in: 1_100, tileCount: 4) == 3)
    }

    @Test("The numbers of a tile stay in their columns, and one without room is left out")
    func numbers() {
        func starts(_ widths: [CGFloat], in width: CGFloat = 290) -> [CGFloat] {
            ReadoutColumns.starts(ofWidths: widths, in: width, count: 3, gap: 10)
        }
        #expect(starts([40, 50, 60]) == [0, 100, 200])
        #expect(starts([80, 30, 90]) == [0, 100, 200])
        // A wide number moves the next one to the right.
        #expect(starts([120, 50, 60]) == [0, 130, 200])
        // The numbers leave their default positions before one of them is omitted.
        #expect(starts([40, 50, 95]) == [0, 50, 110])
        #expect(starts([150, 90, 90]) == [0, 160])
    }

    @Test("The numbers of the other tiles wait until the pointer rests")
    func calmNumbers() async throws {
        let playhead = Playhead()
        let start = Date(timeIntervalSince1970: 0)
        playhead.stand(at: start)
        #expect(playhead.readMoment == start)
        for step in 1...10 {
            playhead.stand(at: start.addingTimeInterval(Double(step)))
            // The numbers of the tile under the pointer do not change with each movement.
            #expect(playhead.readMoment == start && playhead.restingMoment == nil)
        }
        let end = start.addingTimeInterval(10)
        while playhead.restingMoment != end {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(playhead.readMoment == end)
        // The numbers remain while the pointer moves to the next tile.
        playhead.leave()
        #expect(playhead.restingMoment == end)
        while playhead.moment != nil {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(playhead.readMoment == nil && playhead.restingMoment == nil)
    }

    @Test("A pointer that leaves while it moves does not change the numbers of the other tiles")
    func leavingPointer() async throws {
        let playhead = Playhead()
        playhead.stand(at: Date(timeIntervalSince1970: 0))
        playhead.stand(at: Date(timeIntervalSince1970: 1))
        playhead.leave()
        while playhead.moment != nil {
            #expect(playhead.restingMoment == nil)
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(playhead.readMoment == nil && playhead.restingMoment == nil)
    }

    @Test("The ruler of the Under Load graph has a number at its top and at its bottom")
    func loadNotches() {
        func texts(_ largest: Double, unit: CGFloat) -> [String] {
            LoadDrawing.notches(upTo: largest, unit: unit, floorY: 200).sorted { first, second in first.y < second.y }.map(\.text)
        }
        #expect(texts(2, unit: 50) == ["2×", "idle", "0"])
        #expect(texts(7.5, unit: 16) == ["7×", "4×", "2×", "idle", "0"])
        #expect(texts(4.4, unit: 8) == ["4×", "idle"])
    }

    @Test("The header of a graph has one height, with and without events, and the legend does not wrap where it has room")
    func headerHeight() async {
        let app = await demonstration()
        func height(_ figures: [Figure], in width: CGFloat) -> CGFloat {
            let header = GraphHeader(title: "Cloudflare", detail: "1.1.1.1", figures: figures, exportedSeries: nil)
                .environment(app)
            return NSHostingController(rootView: header).sizeThatFits(in: CGSize(width: width, height: 400)).height
        }
        for width in stride(from: CGFloat(632), through: 1_240, by: 19) {
            let heights = [[], [.pushpin, .pause], [.moon, .pause, .world], [.pushpin, .moon, .world, .waves, .gauge]].map { figures in
                height(figures, in: width)
            }
            #expect(Set(heights).count == 1, "\(width): \(heights)")
        }
    }

    @Test("The legend names each kind of event once, and only the kinds that occur")
    func legend() {
        let entries = EventLegend.entries(for: [.moon, .lock(isOpen: true), .moon, .pushpin])
        #expect(entries.map(\.word) == ["Note", "Asleep", "VPN disconnected"])
        #expect(EventLegend.entries(for: []).isEmpty)
    }
}
