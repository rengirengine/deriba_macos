import CoreGraphics
import Testing
@testable import Deriba

/// The rules for the graphs and the places. Add each new graph to `specs`.
@MainActor
@Suite("The graphs and their places")
struct GraphCatalogTests {
    private let specs: [GraphSpec] = [
        PathGraph.spec,
        OutagesGraph.spec,
        TrafficGraph.spec,
        LoadGraph.spec,
        SignalGraph.spec,
        SmokeGraph.spec,
        RouteGraph.spec,
    ]

    @Test("Each graph has its own name")
    func distinct() {
        #expect(Set(specs.map(\.name)).count == specs.count)
    }

    @Test("Path alone shows this moment, and its header says so")
    func timeWindow() async throws {
        #expect(specs.filter { spec in !spec.usesTimeWindow }.map(\.name) == ["Path"])
        #expect(PathGraph(diagnosis: try await Retro(runner: DemoRetroRunner()).diagnose()).detail == "Now")
    }

    @Test("No graph is too low to read, or higher than a small window")
    func heights() {
        for spec in specs {
            for style in [GraphStyle.solid, .flat] {
                #expect((100...320).contains(spec.height(for: style)), "\(spec.name)")
            }
        }
    }

    @Test("The location of the diagnosis leads to the page of its place")
    func locations() {
        #expect(ProblemLocation.load.place == .thisMac)
        #expect(ProblemLocation.notConnected.place == .thisMac)
        #expect(ProblemLocation.wifi.place == .wifi)
        #expect(ProblemLocation.localNetwork.place == .localNetwork)
        #expect(ProblemLocation.provider.place == .route)
        #expect(ProblemLocation.vpnOrProvider.place == .route)
        #expect(ProblemLocation.ipv4.place == .internet)
        #expect(ProblemLocation.ipv6.place == .internet)
        #expect(ProblemLocation.destination.place == .internet)
        #expect(ProblemLocation.nameResolution.place == .internet)
        #expect(ProblemLocation.ok.place == nil)
        #expect(ProblemLocation.unrecognized.place == nil)
    }

    @Test("The places have distinct titles and symbols, and the first nine have a keyboard shortcut")
    func places() {
        let places = Place.allCases
        #expect(Set(places.map(\.title)).count == places.count)
        #expect(Set(places.map(\.symbolName)).count == places.count)
        #expect(places.prefix(9).compactMap(\.shortcutDigit) == Array("123456789"))
        #expect(Place.Group.allCases.flatMap(\.places) == places)
    }
}
