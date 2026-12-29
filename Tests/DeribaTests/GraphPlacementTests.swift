import CoreGraphics
import SwiftUI
import Testing
@testable import Deriba

/// The positions of the event figures and of the chips. Nothing may leave its area, figures may overlap only
/// if the space is insufficient, and a chip must not cover the data that it describes.
@Suite("The places of the events and of the chips")
struct GraphPlacementTests {
    // MARK: The figures of the events

    /// The horizontal extents of figures, relative to the end of their connecting lines. Some of them are
    /// asymmetric, such as that of a tilted pin.
    private let reaches: [ClosedRange<CGFloat>] = [-7.5...7.5, -1.5...14, -8.5...6.5, -5...9, -6...6]

    @Test("A figure with room floats over the middle of its period")
    func figureAlone() {
        let xs = PlotPin.figureXs(asked: [50, 150], reaches: [-7...7, -1.5...14], room: 0...300)
        #expect(xs == [50, 150])
    }

    @Test("Figures that would overlap float side by side around their moments")
    func figuresSideBySide() {
        let reaches = Array(reaches.prefix(3))
        let xs = PlotPin.figureXs(asked: [100, 101, 102], reaches: reaches, room: 0...300, gap: 4)
        for index in 1..<xs.count {
            // The distance between the right end of a figure and the left end of the next one.
            let gap = (xs[index] + reaches[index].lowerBound) - (xs[index - 1] + reaches[index - 1].upperBound)
            #expect(gap >= 4 - 0.001)
        }
        // The figures are centered around their times.
        #expect(xs[0] < 100)
        #expect(xs[2] > 102)
    }

    @Test("Figures at the end of the window stay over the stage, not over the tags")
    func figuresAtTheEnd() {
        let room: ClosedRange<CGFloat> = 40...260
        let xs = PlotPin.figureXs(asked: [255, 256, 257, 258, 259], reaches: reaches, room: room)
        for (x, reach) in zip(xs, reaches) {
            #expect(x + reach.lowerBound >= room.lowerBound - 0.001)
            #expect(x + reach.upperBound <= room.upperBound + 0.001)
        }
    }

    @Test("Too many figures for the room overlap evenly and stay in the room")
    func figuresSqueezed() {
        let room: ClosedRange<CGFloat> = 0...60
        let reaches = [ClosedRange<CGFloat>](repeating: -7...7, count: 8)
        let xs = PlotPin.figureXs(asked: [CGFloat](repeating: 30, count: 8), reaches: reaches, room: room)
        #expect(abs((xs[0] - 7) - room.lowerBound) < 0.001)
        #expect(abs((xs[7] + 7) - room.upperBound) < 0.001)
        let steps = zip(xs, xs.dropFirst()).map { first, second in second - first }
        #expect(steps.allSatisfy { step in abs(step - steps[0]) < 0.001 && step > 0 })
    }

    /// Groups events at these horizontal positions. Each figure is 16 points wide.
    private func groups(at places: [CGFloat], figures: [Figure] = []) -> [PlotPinGroup] {
        let members = places.enumerated().map { index, x in
            let figure = index < figures.count ? figures[index] : Figure.moon
            let pin = PlotPin(moment: Date(timeIntervalSince1970: Double(x)), figure: figure, description: "Event \(index)")
            return PlotPinGroup.Member(pin: pin, start: x, end: x)
        }
        return PlotPinGroup.groups(of: members) { _ in 16 }
    }

    @Test("Events with room keep their own figures, and so do two events beside each other")
    func eventsWithRoom() {
        #expect(groups(at: []).isEmpty)
        let groups = groups(at: [0, 100, 105, 300])
        #expect(groups.map(\.middle) == [0, 100, 105, 300])
        #expect(groups.allSatisfy { group in group.text == nil })
    }

    @Test("More than two events in each other's place share one figure with their number")
    func crowdedEvents() {
        let groups = groups(at: [0, 100, 105, 110, 300])
        #expect(groups.map(\.members.count) == [1, 3, 1])
        #expect(groups[1].text == "×3")
        #expect(groups[1].start == 100)
        #expect(groups[1].end == 110)
        #expect(groups[1].middle == 105)
    }

    @Test("A crowded time window has several groups, so each says where its events are")
    func crowdedWindow() {
        let groups = groups(at: (0..<200).map { index in CGFloat(index) * 3 })
        #expect(groups.flatMap(\.members).count == 200)
        #expect(groups.count > 5)
        for group in groups {
            #expect(group.end - group.start <= PlotPinGroup.largestWidth)
        }
    }

    @Test("A group shows its most frequent figure, but a note first")
    func figureOfAGroup() {
        let mixed = groups(at: [1, 2, 3, 4], figures: [.globe, .moon, .moon, .globe, .moon])
        #expect(mixed.map(\.figure) == [.globe])
        #expect(mixed.map(\.text) == ["+3"])
        let withNote = groups(at: [1, 2, 3, 4], figures: [.moon, .moon, .pushpin, .moon])
        #expect(withNote.map(\.figure) == [.pushpin])
    }

    @Test("A chip describes a few events and counts the others")
    func descriptionsOfManyEvents() {
        let pins = groups(at: (0..<10).map { index in CGFloat(index) }).flatMap(\.members).map(\.pin)
        let all = Date(timeIntervalSince1970: 0)...Date(timeIntervalSince1970: 10)
        #expect(PlotPin.descriptions(of: pins, during: all) == ["Event 0", "Event 1", "Event 2", "7 more events occurred at this time."])
        #expect(PlotPin.descriptions(of: Array(pins.prefix(4)), during: all).count == 4)
    }

    @Test("The chip of the first graph of a page stays below the strip in which the page fades out")
    func chipBelowTheFade() {
        let placement = PieceChipPlacement(piece: CGRect(x: 300, y: 20, width: 40, height: 200))
        let origin = placement.origin(ofChipOfSize: CGSize(width: 180, height: 150), in: CGSize(width: 800, height: 240))
        // The padding of the page, the title and the space below it take 46 points. The strip takes 12
        // points.
        #expect(origin.y >= -(46 - 12))
    }

    @Test("The reach of every figure of an event holds what it draws", arguments: [false, true])
    @MainActor
    func reachesHoldTheFigures(increasesContrast: Bool) throws {
        let inks = Inks(scheme: .light, increasesContrast: increasesContrast)
        let kinds: [MarkKind] = [
            .asleep, .daemonNotRunning, .daemonStarted, .networkChanged, .vpnConnected, .vpnDisconnected,
            .wifiRoamed, .repair, .loadTest, .note, .other,
        ]
        for kind in kinds {
            let figure = kind.figure
            let drawn = try #require(try FigureInk.bounds(of: figure, inks: inks))
            let reach = figure.eventReach(edge: inks.edgeWidth)
            // The tolerance of one point is for the smoothed edges of a line.
            #expect(drawn.minX >= reach.lowerBound - 1, "\(kind): \(drawn.minX) left of \(reach.lowerBound)")
            #expect(drawn.maxX <= reach.upperBound + 1, "\(kind): \(drawn.maxX) right of \(reach.upperBound)")
            // The extent must not be much wider than the figure, because neighboring figures would be too far
            // apart.
            #expect(drawn.minX <= reach.lowerBound + 1.5, "\(kind): reach is too wide on the left")
            #expect(drawn.maxX >= reach.upperBound - 1.5, "\(kind): reach is too wide on the right")
        }
    }

    @Test("A string leaves its knot straight up and reaches its figure from below")
    func stringBends() {
        let knot = CGPoint(x: 100, y: 200), base = CGPoint(x: 130, y: 20)
        let path = PlotPin.string(from: knot, to: base)
        var points: [CGPoint] = []
        path.forEach { element in
            switch element {
            case .move(let point), .line(let point): points.append(point)
            case .curve(let point, let control1, let control2): points += [control1, control2, point]
            default: break
            }
        }
        #expect(points.first == knot)
        #expect(points.last == base)
        // The line leaves the knot, its start on the time axis, vertically and reaches the figure vertically
        // from below.
        #expect(points[1].x == knot.x)
        #expect(points[2].x == knot.x)
        #expect(points[3].x == base.x)
        #expect(points[3].y > base.y)
    }

    // MARK: The chips

    private let drawing = CGSize(width: 600, height: 300)
    private let chip = CGSize(width: 180, height: 90)

    private func bladeChip(atX x: CGFloat, tagsX: CGFloat = 500) -> ChipPlacement {
        let blade = CGRect(x: x, y: 20, width: 15, height: 240)
        return ChipPlacement(
            places: [
                ChipPlacement.Place(point: CGPoint(x: blade.maxX + 8, y: 26), anchor: .topLeading),
                ChipPlacement.Place(point: CGPoint(x: x - 8, y: 26), anchor: .topTrailing),
            ],
            subject: blade,
            avoid: [ChipPlacement.Area(rect: CGRect(x: tagsX, y: 0, width: 1_000, height: 1_000), weight: 1)]
        )
    }

    @Test("The chip of the blade stands behind the blade while it fits before the tags")
    func chipBehindBlade() {
        let origin = bladeChip(atX: 100).origin(ofChipOfSize: chip, in: drawing)
        #expect(origin == CGPoint(x: 123, y: 26))
    }

    @Test("Near the tags, the chip of the blade stands before the blade")
    func chipBeforeBlade() {
        let origin = bladeChip(atX: 400).origin(ofChipOfSize: chip, in: drawing)
        #expect(origin == CGPoint(x: 400 - 8 - 180, y: 26))
    }

    @Test("In a narrow drawing, the chip covers the tags and not the blade")
    func chipInNarrowDrawing() {
        // To the left of the blade, the chip does not fit. To the right, it fits only above the tags.
        let narrow = CGSize(width: 400, height: 300)
        let x: CGFloat = 150
        let origin = bladeChip(atX: x, tagsX: 300).origin(ofChipOfSize: chip, in: narrow)
        let rect = CGRect(origin: origin, size: chip)
        #expect(origin == CGPoint(x: 173, y: 26))
        #expect(rect.maxX <= narrow.width)
        #expect(!rect.intersects(CGRect(x: x, y: 20, width: 15, height: 240)))
    }

    @Test("A chip stays inside its drawing")
    func chipInside() {
        let tall = CGSize(width: 180, height: 400)
        for x in stride(from: CGFloat(0), through: 590, by: 10) {
            let origin = bladeChip(atX: x).origin(ofChipOfSize: tall, in: drawing)
            #expect(origin.x >= 0 && origin.x + tall.width <= drawing.width)
            #expect(origin.y >= 0)
        }
    }

    @Test("The chip of a piece stands in the middle over it")
    func chipOverPiece() {
        let placement = PieceChipPlacement(piece: CGRect(x: 200, y: 150, width: 60, height: 80))
        #expect(placement.origin(ofChipOfSize: chip, in: drawing) == CGPoint(x: 140, y: 52))
    }

    @Test("Each chip of a stair of pieces is over its own piece and below no other one")
    func chipsOverStair() {
        // The shapes represent the routers of a route. Each one is slightly taller than the previous one. The
        // tag with the largest increase is above the second one.
        let pieces = (0..<10).map { index in
            CGRect(x: 60 + 45 * CGFloat(index), y: 170 - 10 * CGFloat(index), width: 40, height: 70 + 10 * CGFloat(index))
        }
        let tag = ChipPlacement.Area(rect: CGRect(x: 90, y: 0, width: 70, height: 35), weight: 1)
        for (index, piece) in pieces.enumerated() {
            let others = pieces.indices.filter { other in other != index }.map { other in ChipPlacement.Area(rect: pieces[other], weight: 0.25) }
            let origin = PieceChipPlacement(piece: piece, avoid: others + [tag]).origin(ofChipOfSize: chip, in: drawing)
            let rect = CGRect(origin: origin, size: chip)
            #expect(rect.minX <= piece.midX && piece.midX <= rect.maxX, "piece \(index)")
            #expect(rect.maxY <= piece.minY, "piece \(index)")
            #expect(rect.minX >= 0 && rect.maxX <= drawing.width, "piece \(index)")
        }
    }

    @Test("The chip of a piece moves off a tag to a side, and stays over the piece")
    func chipLeavesTag() {
        let piece = CGRect(x: 200, y: 150, width: 60, height: 80)
        let tag = ChipPlacement.Area(rect: CGRect(x: 120, y: 60, width: 90, height: 40), weight: 1)
        let origin = PieceChipPlacement(piece: piece, avoid: [tag]).origin(ofChipOfSize: chip, in: drawing)
        #expect(origin == CGPoint(x: 210 + PieceChipPlacement.sideGap, y: 52))
    }

    @Test("Where the drawing is too low, the chip of a piece stands over the title")
    func chipOverTitle() {
        let piece = CGRect(x: 200, y: 60, width: 60, height: 180)
        let origin = PieceChipPlacement(piece: piece).origin(ofChipOfSize: chip, in: drawing)
        #expect(origin == CGPoint(x: 140, y: -PieceChipPlacement.titleHeight))
        // By default, only the title is above the graph, as for the first graph of a page.
        let tall = CGSize(width: 180, height: 200)
        #expect(PieceChipPlacement(piece: piece).origin(ofChipOfSize: tall, in: drawing).y == -PieceChipPlacement.titleHeight)
        #expect(PieceChipPlacement(piece: piece, headroom: .infinity).origin(ofChipOfSize: tall, in: drawing).y == -148)
    }
}

/// Determines the area that the figure of an event covers, in points relative to the end of its connecting
/// line.
@MainActor
enum FigureInk {
    static func bounds(of figure: Figure, inks: Inks) throws -> CGRect? {
        let scale: CGFloat = 8
        let side: CGFloat = 80
        let base = CGPoint(x: side / 2, y: side - 20)
        let view = Canvas { graphics, _ in
            let stage = Stage(pop: 1)
            graphics.figure(
                figure, on: stage.point(base, atDepth: -figure.middleDepth), ink: inks.slate, inks: inks, stage: stage
            )
        }
        .frame(width: side, height: side)
        let pixels = try Pixels(of: view.image(scale: scale))
        var minX = Int.max, maxX = Int.min, minY = Int.max, maxY = Int.min
        for y in 0..<pixels.height {
            for x in 0..<pixels.width where pixels.hasInk(x: x, y: y) {
                minX = min(minX, x)
                maxX = max(maxX, x)
                minY = min(minY, y)
                maxY = max(maxY, y)
            }
        }
        guard minX <= maxX else {
            return nil
        }
        return CGRect(
            x: CGFloat(minX) / scale - base.x, y: CGFloat(minY) / scale - base.y,
            width: CGFloat(maxX - minX + 1) / scale, height: CGFloat(maxY - minY + 1) / scale
        )
    }
}
