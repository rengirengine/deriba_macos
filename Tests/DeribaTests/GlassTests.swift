import AppKit
import Foundation
import SwiftUI
import Testing
@testable import Deriba

/// The glass elements of the graphs: the vertical marker at the playhead (blade), the label that describes
/// the marked data (chip), and the gap that the marker leaves in the 3D shapes (slot).
@MainActor
@Suite("The glass of the graphs")
struct GlassTests {
    // MARK: The pointer

    @Test("A piece answers as soon as the pointer is on it")
    func reachAtOnce() {
        var reach = Reach<String>()
        for id in ["a", "b", "a"] {
            reach.point(at: id)
            #expect(reach.piece == id)
            #expect(!reach.lingers)
        }
    }

    @Test("The chip of a piece stays in the gap to the next one, and goes when the pointer stays away")
    func reachInGap() {
        var reach = Reach<String>()
        reach.point(at: "a")
        reach.point(at: nil)
        #expect(reach.piece == "a")
        #expect(reach.lingers)
        reach.point(at: "b")
        #expect(reach.piece == "b")
        #expect(!reach.lingers)
        reach.point(at: nil)
        reach.leave()
        #expect(reach.piece == nil)
        #expect(!reach.lingers)
    }

    @Test("The keyboard reaches a piece and leaves the graph at once")
    func reachByKeyboard() {
        var reach = Reach<String>()
        reach.move(to: "a")
        #expect(reach.piece == "a")
        reach.move(to: nil)
        #expect(reach.piece == nil)
        #expect(!reach.lingers)
    }

    @Test("The glass fades at its moment when the pointer has left the stage")
    func playheadLeaves() async throws {
        let playhead = Playhead()
        let moment = Date(timeIntervalSinceReferenceDate: 0)
        playhead.moment = moment
        #expect(!playhead.isLeaving)
        playhead.leave()
        #expect(playhead.moment == moment)
        #expect(playhead.isLeaving)
        // If the pointer returns before the marker has faded out, the marker remains.
        playhead.moment = moment.addingTimeInterval(60)
        #expect(!playhead.isLeaving)
        try await Task.sleep(for: .seconds(Clay.fadeSeconds + 0.15))
        #expect(playhead.moment == moment.addingTimeInterval(60))
        // Otherwise, the marker disappears.
        playhead.leave()
        for _ in 0..<40 where playhead.moment != nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(playhead.moment == nil)
        #expect(!playhead.isLeaving)
    }

    // MARK: The chip

    @Test("A chip is as wide as its texts, up to a limit, and as wide as the graph expects")
    func chipWidth() {
        let short = GraphReading(title: "Now")
        var ping = GraphReading(title: "4:02:53")
        ping.add("Ping", "86.7 ms", swatch: .red)
        var usual = GraphReading(title: "Yesterday at 12:40")
        usual.add("Median", "3.00 ms", swatch: .red)
        usual.add("Continues to target", "100.0 %")
        var long = GraphReading(title: "Monday, 21 September at 11:40 to Tuesday, 22 September at 12:05")
        long.add("IP address", "2606:4700:4700:0000:0000:0000:0000:1111")
        long.notes = ["The network changed, and the Mac moved to another access point of the same network."]
        for reading in [short, ping, usual, long] {
            for proposal in [CGSize(width: 90, height: 60), CGSize(width: 2_000, height: 2_000)] {
                let size = NSHostingController(rootView: ReadingChip(reading: reading)).sizeThatFits(in: proposal)
                #expect(size.width == ReadingChip.width(of: reading), "\(reading.title)")
            }
        }
        let widths = [short, ping, usual, long].map(ReadingChip.width)
        #expect(widths == widths.sorted())
        #expect(widths[1] <= 132)
        #expect(widths[3] == ReadingChip.largestWidth)
        // Other digits do not change the width.
        var other = GraphReading(title: "4:02:54")
        other.add("Ping", "91.1 ms", swatch: .red)
        #expect(ReadingChip.width(of: other) == widths[1])
    }

    private let drawing = CGSize(width: 852, height: 300)
    private let chip = CGSize(width: ReadingChip.largestWidth, height: 90)

    /// The possible positions of the chip for a blade at `x`. The tags are at the right end of the graph.
    private func placement(ofBladeAt x: CGFloat) -> ChipPlacement {
        ChipPlacement(
            places: [
                ChipPlacement.Place(point: CGPoint(x: x + 23, y: 26), anchor: .topLeading),
                ChipPlacement.Place(point: CGPoint(x: x - 8, y: 26), anchor: .topTrailing),
            ],
            subject: CGRect(x: x, y: 20, width: 15, height: 240),
            avoid: [ChipPlacement.Area(rect: CGRect(x: 740, y: 0, width: 1_000, height: 1_000), weight: 1)]
        )
    }

    @Test("A chip changes its side once on the way across a graph, and stays there on the way back until it has to leave")
    func chipKeepsItsSide() {
        var spot: ChipPlacement.Spot?
        var sides: [Int] = []
        for x in Array(stride(from: CGFloat(60), through: 720, by: 1)) + stride(from: CGFloat(720), through: 60, by: -1) {
            spot = placement(ofBladeAt: x).stand(ofChipOfSize: chip, in: drawing, after: spot).spot
            if let place = spot?.place, sides.last != place {
                sides.append(place)
            }
        }
        #expect(sides == [0, 1, 0])
        // If the chip fits on both sides of the blade, it keeps its side.
        let middle = placement(ofBladeAt: 400)
        for side in [0, 1] {
            let kept = middle.stand(ofChipOfSize: chip, in: drawing, after: ChipPlacement.Spot(place: side))
            #expect(kept.spot?.place == side)
        }
    }

    // MARK: The slot of the blade

    private static func moment(_ seconds: Double) -> Date {
        Date(timeIntervalSinceReferenceDate: seconds)
    }

    private func plot(gapNote: String?) -> TimePlot {
        TimePlot(
            context: .atRest(),
            span: Self.moment(0)...Self.moment(400),
            // Nothing was measured between the two stops.
            stops: [Self.moment(0)...Self.moment(100), Self.moment(300)...Self.moment(400)],
            stopsTitle: "Measurements",
            reading: { index in GraphReading(title: "Stop \(index)") },
            gapNote: gapNote,
            marks: { _, _ in }
        )
    }

    @Test("Between two stops the chip says that nothing was measured, so it does not come and go with the stops")
    func readingInGap() {
        let plot = plot(gapNote: "No measurements.")
        #expect(plot.reading(at: Self.moment(50))?.title == "Stop 0")
        #expect(plot.reading(at: Self.moment(200))?.notes == ["No measurements."])
        // The Outages graph has no gap note. It shows a chip only at the incidents.
        #expect(self.plot(gapNote: nil).reading(at: Self.moment(200)) == nil)
    }

    @Test("The solids end at the blade and go on behind it")
    func slot() throws {
        let span = Self.moment(0)...Self.moment(1_000)
        let frame = PlotFrame(size: CGSize(width: 852, height: 260), margins: PlotMargins(), span: span)
        let blade = try #require(frame.blade(at: Self.moment(500)))
        let opened = frame.opened(by: blade)
        #expect(frame.blade(at: Self.moment(2_000)) == nil)
        #expect(blade.cut.lowerBound == frame.x(Self.moment(500)))

        // A shape with the width of the whole graph has one part on each side of the slot.
        let parts = opened.standing(from: frame.area.minX, to: frame.area.maxX)
        #expect(parts.map(\.end) == [blade.cut.lowerBound, frame.area.maxX])
        #expect(parts.map(\.start) == [frame.area.minX, blade.cut.upperBound])
        // Without the blade, or beside it, a shape has one part.
        #expect(frame.standing(from: 100, to: 700).count == 1)
        #expect(opened.standing(from: 100, to: 120).count == 1)

        // `runs` returns one run without the blade and two runs with it. The slot does not change the other
        // columns near it.
        let rows = Array(0..<100)
        func runs(_ frame: PlotFrame) -> [[SlabColumn]] {
            frame.runs(
                of: rows, period: { row in Self.moment(Double(row) * 10)...Self.moment(Double(row + 1) * 10) },
                clock: .atRest, newest: nil, extent: { row, _ in (top: 100 - CGFloat(row % 7), bottom: 200) }
            )
        }
        let whole = runs(frame), cut = runs(opened)
        #expect(whole.count == 1)
        #expect(cut.count == 2)
        #expect(cut.first?.last?.end == blade.cut.lowerBound)
        #expect(cut.last?.first?.start == blade.cut.upperBound)
        for column in cut.joined() where column.start != blade.cut.upperBound && column.end != blade.cut.lowerBound {
            #expect(whole[0].contains { same in same.start == column.start && same.end == column.end && same.top == column.top })
        }
        // Within `blade.window`, no column is missing. Farther away, `runs` omits most of them.
        let shown = blade.window
        for column in whole[0] where column.end < blade.cut.lowerBound && column.end > shown.minX {
            #expect(cut[0].contains { same in same.start == column.start })
        }
        #expect(cut.joined().count < whole[0].count / 2)
    }
}
