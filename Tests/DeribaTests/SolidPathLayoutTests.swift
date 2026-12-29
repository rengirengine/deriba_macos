import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import Deriba

/// Tests the layout of the Path graph in 3D at different widths. The visible parts of the cables must have
/// room for their gaps, the rows must not touch each other, and the table with its tags must stay inside the
/// drawing.
///
/// A coaster is the flat block below each figure.
@MainActor
@Suite("The layout of the Path graph in 3D")
struct SolidPathLayoutTests {
    /// The widths of the drawing on pages of 460, 620, 900 and 1300 points.
    private let widths: [CGFloat] = [412, 572, 852, 1252]
    private let longNames = ["Cloudflare-Resolver", "Google-Public-DNS", "Quad9-Secure", "Apple-Store-Front", "Wikipedia-Commons", "OpenDNS-Home"]

    /// The diagnosis of the demonstration with `count` targets on the internet in `states`, `locals` devices
    /// on the local network in `localState` and `ownCount` targets on this Mac. This Mac uses Wi-Fi or a
    /// cable.
    private func document(
        internet count: Int,
        locals: Int,
        onThisMac ownCount: Int = 0,
        isWifi: Bool,
        states: [TargetState] = [.slow, .ok, .lossy, .down, .slow, .ok],
        localState: TargetState = .ok,
        names: [String]? = nil,
        routerIdentifier: String? = nil
    ) async throws -> DiagnoseDocument {
        let base = try await Retro(runner: DemoRetroRunner()).diagnose()
        let router = base.targets.filter { target in target.layer == .router }.map { target in
            DiagnosedTarget(
                targetIdentifier: routerIdentifier ?? target.targetIdentifier, probeName: target.probeName, host: target.host,
                layer: target.layer, state: target.state,
                medianMilliseconds: target.medianMilliseconds, lossPercent: target.lossPercent,
                usualMedianMilliseconds: target.usualMedianMilliseconds, problem: target.problem
            )
        }
        let internet = base.targets.filter { target in target.layer == .internet }
        let model = try #require(internet.first)
        let targets = (0..<count).map { index in
            let source = index < internet.count ? internet[index] : model
            return DiagnosedTarget(
                targetIdentifier: names.map { names in "Internet.\(names[index])" }
                    ?? (index < internet.count ? source.targetIdentifier : "Internet.Extra\(index)"),
                probeName: source.probeName, host: source.host, layer: .internet, state: states[index],
                medianMilliseconds: states[index] == .down ? nil : source.medianMilliseconds,
                lossPercent: source.lossPercent,
                usualMedianMilliseconds: source.usualMedianMilliseconds,
                problem: source.problem
            )
        }
        let devices = (0..<locals).map { index in
            DiagnosedTarget(
                targetIdentifier: "Local.Printer\(index)", probeName: model.probeName, host: "192.168.1.\(20 + index)",
                layer: .localNetwork, state: localState,
                medianMilliseconds: localState == .down ? nil : 4, lossPercent: 0,
                usualMedianMilliseconds: 4, problem: ""
            )
        }
        let own = (0..<ownCount).map { index in
            DiagnosedTarget(
                targetIdentifier: "Local.ThisMac\(index)", probeName: model.probeName, host: "127.0.0.\(1 + index)",
                layer: .thisComputer, state: .ok,
                medianMilliseconds: 0.1, lossPercent: 0,
                usualMedianMilliseconds: 0.1, problem: ""
            )
        }
        let link = DiagnosedLink(
            isConnected: true, interfaceName: base.link.interfaceName, isWifi: isWifi,
            noiseDbm: base.link.noiseDbm, receivedBitsPerSecond: base.link.receivedBitsPerSecond,
            sentBitsPerSecond: base.link.sentBitsPerSecond, signalDbm: isWifi ? base.link.signalDbm : nil,
            signalStrength: isWifi ? base.link.signalStrength : nil
        )
        return DiagnoseDocument(
            advice: base.advice, explanation: base.explanation, link: link,
            observations: base.observations, severity: base.severity, summary: base.summary,
            targets: own + router + devices + targets, location: .provider, windowStart: base.windowStart, windowEnd: base.windowEnd
        )
    }

    /// The tokens of the drawing. Each token represents one place of the diagnosis.
    private func tokens(of document: DiagnoseDocument) -> [PathDrawing.Token] {
        drawing(of: document).path.tokens
    }

    /// The drawing of a diagnosis without animations.
    private func drawing(of document: DiagnoseDocument) -> SolidPathDrawing {
        SolidPathDrawing(path: PathDrawing(document: document, context: .atRest()))
    }

    /// The boundaries of the figure of a place and of the figure of its state. The x-coordinate is that of
    /// the drawing, and the y-coordinate is the height above the coasters.
    private func boxes(of token: PathDrawing.Token, in layout: SolidPathDrawing.Layout) -> [CGRect] {
        let middle = layout.middleDepth(ofRow: token.row)
        let x = layout.columnX[token.column] + layout.coasterSize.width / 2 + Stage.lean.width * middle
        func box(_ figure: Figure, scale: CGFloat, height: CGFloat) -> CGRect {
            let reach = (figure.size.width / 2 + Stage.lean.width * figure.middleDepth) * scale
            let base = height - Stage.lean.height * (middle - figure.middleDepth * scale)
            return CGRect(x: x - reach, y: base, width: reach * 2, height: figure.size.height * scale)
        }
        let figure = box(token.figure, scale: layout.figureScale, height: 0)
        let lift = layout.emblemHeights[token.column] + layout.emblemGap
        return [figure] + (token.emblem.map { emblem in [box(emblem, scale: layout.emblemScale, height: lift)] } ?? [])
    }

    /// Whether a rectangle overlaps the coaster of a token, including the front and the side of the coaster.
    private func overlaps(_ box: CGRect, coasterOf token: PathDrawing.Token, in layout: SolidPathDrawing.Layout) -> Bool {
        let depths = layout.depth(ofRow: token.row)
        let x = layout.columnX[token.column]
        let width = layout.coasterSize.width
        let height = layout.coasterSize.height
        func point(_ x: CGFloat, _ depth: CGFloat, _ up: CGFloat) -> CGPoint {
            CGPoint(x: x + Stage.lean.width * depth, y: up - Stage.lean.height * depth)
        }
        let outline = [
            point(x, depths.lowerBound, -height), point(x + width, depths.lowerBound, -height),
            point(x + width, depths.upperBound, -height), point(x + width, depths.upperBound, 0),
            point(x, depths.upperBound, 0), point(x, depths.lowerBound, 0),
        ]
        let corners = [
            CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.minY),
            CGPoint(x: box.maxX, y: box.maxY), CGPoint(x: box.minX, y: box.maxY),
        ]
        // Two convex shapes overlap if no side of either shape separates them.
        let sides = zip(outline, outline.dropFirst() + outline.prefix(1)).map { start, end in
            CGPoint(x: start.y - end.y, y: end.x - start.x)
        }
        return ([CGPoint(x: 1, y: 0), CGPoint(x: 0, y: 1)] + sides).allSatisfy { axis in
            let ours = outline.map { point in point.x * axis.x + point.y * axis.y }
            let theirs = corners.map { point in point.x * axis.x + point.y * axis.y }
            return ours.max()! > theirs.min()! && theirs.max()! > ours.min()!
        }
    }

    @Test("The place of the problem is this Mac when it is not connected to a network")
    func withoutNetwork() async throws {
        let tokens = tokens(of: try await .withoutNetwork())
        let mac = try #require(tokens.first)
        #expect(mac.name == "This Mac")
        #expect(mac.state == "Not Connected")
        #expect(mac.emblem == .warning)
        #expect(!mac.isOK)
        #expect(mac.reading.notes == ["This computer is not connected to a network."])
        // The document still contains the Wi-Fi signal of the latest connection.
        #expect(!tokens.contains { token in token.place == .wifi })
        #expect(tokens.dropFirst().allSatisfy { token in token.isDown })
    }

    @Test("The cables between the coasters have room for their gaps", arguments: 1...6)
    func columns(count: Int) async throws {
        for locals in [0, 2] {
            for isWifi in [true, false] {
                let tokens = tokens(of: try await document(internet: count, locals: locals, isWifi: isWifi))
                for width in widths {
                    let layout = SolidPathDrawing.Layout(tokens, in: CGSize(width: width, height: PathGraph.spec.height))
                    for column in 1..<layout.columnX.count {
                        let places = tokens.filter { token in token.column == column }
                        let start = layout.cableStart(ofColumn: column)
                        let end = layout.columnX[column]
                        if places.contains(where: { token in token.row > 0 }) {
                            // The cable needs room for a gap before the branch of the column and for the gap
                            // of each row after the branch.
                            let branch = layout.branchX(ofColumn: column)
                            let shared: CGFloat = places.contains { token in token.place == .internet } ? 24 : 16
                            #expect(branch - start >= shared - 0.001, "\(count) targets, \(locals) devices, \(width) points")
                            let hidden = layout.hiddenCables[column].max() ?? 0
                            #expect(end - branch >= 20 + hidden - 0.001, "\(count) targets, \(locals) devices, \(width) points")
                        } else {
                            #expect(end - start >= (places.contains(where: \.isTarget) ? 24 : 16) - 0.001)
                            // The coasters hide a few points at both ends of the cable. The gap is in the
                            // middle of the visible part, with cable on both sides.
                            if places.contains(where: \.isTarget) {
                                let shown = layout.shownCableEnd(ofRow: 0, column: column) - layout.shownCableStart(ofColumn: column)
                                #expect(shown >= 10 + 2 * 3.5, "\(count) targets, \(locals) devices, \(width) points")
                            }
                        }
                    }
                }
            }
        }
    }

    @Test("The cable of a back row has its gap where it shows", arguments: 2...6)
    func backRows(count: Int) async throws {
        // Places that are down, behind places with a figure for their state.
        let document = try await document(
            internet: count, locals: 2, isWifi: true, states: [.slow, .down, .down, .lossy, .down, .down], localState: .down
        )
        let tokens = tokens(of: document)
        for width in widths {
            let layout = SolidPathDrawing.Layout(tokens, in: CGSize(width: width, height: PathGraph.spec.height))
            for token in tokens where token.column > 0 && token.row > 0 {
                let label = "\(token.name), \(count) targets, \(width) points"
                // The visible part of the cable extends from the branch to the figure in the row in front of
                // it. This part must have room for the gap and for 5 points of cable on each side.
                let shown = layout.shownCableEnd(ofRow: token.row, column: token.column)
                #expect(shown - layout.branchX(ofColumn: token.column) >= 20 - 0.001, "\(label)")
                let inFront = try #require(tokens.first { other in other.column == token.column && other.row == token.row - 1 })
                let figureStart = layout.columnX[token.column] + layout.coasterSize.width / 2
                    - inFront.figure.size.width * layout.figureScale / 2 - Stage.lean.width * layout.rowPitch
                #expect(shown <= figureStart + 0.001, "\(label)")
                // No figure of a state in the rows in front may cover the gap or the cable around it,
                // including the edges of the cable.
                guard token.isDown else {
                    continue
                }
                let middle = layout.middleDepth(ofRow: token.row)
                let cable = CGRect(
                    x: shown - 20 + Stage.lean.width * middle, y: -layout.coasterSize.height - Stage.lean.height * middle - 1,
                    width: 20, height: SolidPathDrawing.Layout.cableWidth + 2
                )
                for other in tokens where other.column == token.column && other.row < token.row {
                    for emblem in boxes(of: other, in: layout).dropFirst() {
                        #expect(!emblem.intersects(cable), "\(label), under the state of \(other.name)")
                    }
                }
            }
        }
    }

    @Test("A figure of a state does not reach the figure of the row behind it", arguments: 1...6)
    func rows(count: Int) async throws {
        let tokens = tokens(of: try await document(internet: count, locals: 2, isWifi: true))
        for width in widths {
            let layout = SolidPathDrawing.Layout(tokens, in: CGSize(width: width, height: PathGraph.spec.height))
            // The tortoise is the widest figure of a state. The globe is the figure in the row behind it.
            let reach = Figure.tortoise.size.width * layout.emblemScale / 2 + Figure.globe.size.width * layout.figureScale / 2
            #expect(Stage.lean.width * layout.rowPitch >= reach + 3 - 0.001, "\(count) targets, \(width) points")
            #expect(layout.emblemGap == 6)
            #expect(SolidPathDrawing.Layout.figureScales.contains(layout.figureScale))
        }
    }

    @Test("The back rows of a column lean over the next columns without reaching their figures", arguments: 1...6)
    func leaning(count: Int) async throws {
        for isWifi in [true, false] {
            let tokens = tokens(of: try await document(internet: count, locals: 2, isWifi: isWifi))
            for width in widths {
                let layout = SolidPathDrawing.Layout(tokens, in: CGSize(width: width, height: PathGraph.spec.height))
                for back in tokens where back.row > 0 {
                    for front in tokens where front.column > back.column && front.row <= back.row {
                        let label = "\(back.name) and \(front.name), \(count) targets, \(width) points"
                        for right in boxes(of: front, in: layout) {
                            #expect(!overlaps(right, coasterOf: back, in: layout), "\(label)")
                            for left in boxes(of: back, in: layout) {
                                #expect(!left.intersects(right), "\(label)")
                            }
                        }
                    }
                }
            }
        }
    }

    @Test("A wider window has figures as large or larger, and keeps its tags", arguments: 1...6)
    func growing(count: Int) async throws {
        for names in [nil, Array(longNames.prefix(count))] {
            for locals in [0, 2] {
                let tokens = tokens(of: try await document(internet: count, locals: locals, isWifi: true, names: names))
                let lastColumn = tokens.map(\.column).max() ?? 0
                var previous: (scale: CGFloat, tags: Int)?
                for width in stride(from: CGFloat(412), through: 1252, by: 4) {
                    let layout = SolidPathDrawing.Layout(tokens, in: CGSize(width: width, height: PathGraph.spec.height))
                    let tags = tokens.filter { token in
                        token.column == lastColumn && Tag.width(
                            title: token.name, detail: layout.isRoomy ? token.state : nil, isInline: true
                        ) <= layout.tagsWidth
                    }.count
                    if let previous {
                        let label = "\(count) targets, \(locals) devices, \(names == nil ? "short" : "long") names, \(width) points"
                        #expect(layout.figureScale >= previous.scale, "\(label)")
                        #expect(tags >= previous.tags, "\(label)")
                    }
                    previous = (layout.figureScale, tags)
                }
            }
        }
    }

    @Test("A window one point wider moves the columns by one point at most, but where the figures grow", arguments: [2, 4, 6])
    func steps(count: Int) async throws {
        for names in [nil, Array(longNames.prefix(count))] {
            for locals in [0, 2] {
                let tokens = tokens(of: try await document(internet: count, locals: locals, isWifi: true, names: names))
                var previous: SolidPathDrawing.Layout?
                for width in stride(from: CGFloat(412), through: 1252, by: 1) {
                    let layout = SolidPathDrawing.Layout(tokens, in: CGSize(width: width, height: PathGraph.spec.height))
                    // The columns may move farther if the figures become larger, or if the tags to the right
                    // of the table begin to show the states.
                    if let previous, previous.figureScale == layout.figureScale, previous.isRoomy == layout.isRoomy {
                        let label = "\(count) targets, \(locals) devices, \(names == nil ? "short" : "long") names, \(width) points"
                        let moves = zip(previous.columnX, layout.columnX).map { before, after in abs(after - before) }
                        #expect(moves.allSatisfy { move in move <= 1.001 }, "\(label): \(moves)")
                        #expect(abs(layout.tagsX - previous.tagsX) <= 1.001, "\(label)")
                    }
                    previous = layout
                }
            }
        }
    }

    @Test("A tag behind the last column is left out only where it has no room", arguments: 1...6)
    func leftOut(count: Int) async throws {
        for locals in [0, 2] {
            for names in [nil, Array(longNames.prefix(count))] {
                let tokens = tokens(of: try await document(internet: count, locals: locals, isWifi: true, names: names))
                let last = tokens.filter { token in token.column == tokens.map(\.column).max() }
                for width in stride(from: CGFloat(412), through: 572, by: 8) {
                    let layout = SolidPathDrawing.Layout(tokens, in: CGSize(width: width, height: PathGraph.spec.height))
                    for token in last {
                        let tag = Tag.width(title: token.name, detail: layout.isRoomy ? token.state : nil, isInline: true)
                        // Each visible tag fits into the drawing. A tag may be left out only if it does not
                        // fit, although the columns then have their smallest distances.
                        let fits = layout.tagsX + tag + 2 <= width + 0.001
                        #expect(fits == (tag <= layout.tagsWidth), "\(token.name), \(count) targets, \(locals) devices, \(width) points")
                    }
                }
            }
        }
    }

    @Test("The tags under the table keep their states in a wider window", arguments: 1...6)
    func states(count: Int) async throws {
        for names in [nil, Array(longNames.prefix(count))] {
            for locals in [0, 2] {
                let drawing = drawing(of: try await document(internet: count, locals: locals, isWifi: true, names: names))
                let tokens = drawing.path.tokens
                var previous: Bool?
                for width in stride(from: CGFloat(412), through: 1252, by: 1) {
                    let size = CGSize(width: width, height: PathGraph.spec.height)
                    let layout = SolidPathDrawing.Layout(tokens, in: size)
                    let label = "\(count) targets, \(locals) devices, \(names == nil ? "short" : "long") names, \(width) points"
                    if let previous {
                        #expect(layout.hasFrontStates || !previous, "\(label)")
                    }
                    previous = layout.hasFrontStates
                    // The tags below the table contain the states only if the layout has room for them.
                    if width.truncatingRemainder(dividingBy: 40) == 12 {
                        let tags = drawing.tags(of: tokens, layout: layout, size: size, stage: Stage())
                        for (_, placed) in tags where placed.side == .top {
                            #expect((placed.tag.detail != nil) == layout.hasFrontStates, "\(label)")
                        }
                    }
                }
            }
        }
    }

    @Test("A place without a name has a tag that hangs straight from its coaster")
    func unnamed() async throws {
        let drawing = drawing(of: try await document(internet: 4, locals: 2, isWifi: true, routerIdentifier: ""))
        let tokens = drawing.path.tokens
        for width in stride(from: CGFloat(412), through: 1252, by: 8) {
            let size = CGSize(width: width, height: PathGraph.spec.height)
            let layout = SolidPathDrawing.Layout(tokens, in: size)
            for (_, placed) in drawing.tags(of: tokens, layout: layout, size: size, stage: Stage()) where placed.side == .top {
                let plate = CGRect(origin: CGPoint(x: placed.origin.x.rounded(), y: placed.origin.y), size: placed.tag.size)
                let hole = placed.tag.hole(of: plate, on: .top, towards: placed.knot)
                #expect(abs(hole.x - placed.knot.x) <= 0.001, "\(placed.tag.title), \(width) points")
            }
        }
    }

    @Test("The tags behind the last column stand beside the floor of the table", arguments: 1...6)
    func floor(count: Int) async throws {
        for locals in [0, 3] {
            for isWifi in [true, false] {
                for names in [nil, Array(longNames.prefix(count))] {
                    let drawing = drawing(of: try await document(internet: count, locals: locals, isWifi: isWifi, names: names))
                    let tokens = drawing.path.tokens
                    for width in stride(from: CGFloat(412), through: 1252, by: 8) {
                        let size = CGSize(width: width, height: PathGraph.spec.height)
                        let layout = SolidPathDrawing.Layout(tokens, in: size)
                        // The floor of the table extends 12 points beyond the last coasters and 8 points
                        // behind the last row, and its side is 4 points thick. In the drawing, its back is
                        // higher and farther to the right than its front.
                        let end = layout.columnX[layout.columnX.count - 1] + layout.coasterSize.width + 12
                        let back = layout.floorY + Stage.lean.height * (layout.depth + 8)
                        for (id, placed) in drawing.tags(of: tokens, layout: layout, size: size, stage: Stage()) where placed.side == .leading {
                            let area = placed.area
                            guard area.maxY > back else {
                                continue
                            }
                            let depth = min(max((layout.floorY + 4 - max(area.minY, back)) / -Stage.lean.height, -8), layout.depth + 8)
                            #expect(area.minX >= end + Stage.lean.width * depth - 0.001, "\(id), \(count) targets, \(locals) devices, \(width) points")
                        }
                    }
                }
            }
        }
    }

    @Test("The strings of the tags under the table hang straight from their coasters", arguments: 1...6)
    func strings(count: Int) async throws {
        for locals in [0, 2] {
            for isWifi in [true, false] {
                for names in [nil, Array(longNames.prefix(count))] {
                    let drawing = drawing(of: try await document(internet: count, locals: locals, isWifi: isWifi, names: names))
                    let tokens = drawing.path.tokens
                    for width in stride(from: CGFloat(412), through: 1252, by: 8) {
                        let size = CGSize(width: width, height: PathGraph.spec.height)
                        let layout = SolidPathDrawing.Layout(tokens, in: size)
                        let tags = drawing.tags(of: tokens, layout: layout, size: size, stage: Stage())
                        for (id, placed) in tags where placed.side == .top {
                            let label = "\(id), \(count) targets, \(locals) devices, \(width) points"
                            let token = try #require(tokens.first { token in token.id == id })
                            let coaster = layout.coaster(of: token)
                            // The connecting line starts at the front of the coaster. It is vertical only if
                            // its start is also above the tag, at least 8 points away from both ends of the
                            // tag.
                            #expect(placed.knot.x >= coaster.minX + 3 - 0.001 && placed.knot.x <= coaster.maxX - 3 + 0.001, "\(label)")
                            let start = placed.origin.x.rounded()
                            #expect(placed.knot.x >= start + 8 - 0.001 && placed.knot.x <= start + placed.tag.size.width - 8 + 0.001, "\(label)")
                        }
                    }
                }
            }
        }
    }

    @Test("The table and the tags behind the last column stay in the drawing", arguments: 1...6)
    func tags(count: Int) async throws {
        for locals in [0, 3] {
            for names in [nil, Array(longNames.prefix(count))] {
                let tokens = tokens(of: try await document(internet: count, locals: locals, isWifi: true, names: names))
                for width in widths {
                    let layout = SolidPathDrawing.Layout(tokens, in: CGSize(width: width, height: PathGraph.spec.height))
                    let label = "\(count) targets, \(locals) devices, \(width) points"
                    let lastColumn = layout.columnX.count - 1
                    // The floor extends 12 points beyond the last coasters and 8 points behind the last row.
                    let back = layout.columnX[lastColumn] + layout.coasterSize.width + 12 + Stage.lean.width * (layout.depth + 8)
                    #expect(back <= width, "\(label)")
                    // The graph leaves out tags that do not fit. All other tags must stay inside the drawing.
                    if layout.tagsWidth > 0 {
                        #expect(layout.tagsX + layout.tagsWidth <= width, "\(label)")
                    }
                }
            }
        }
    }

    @Test("Targets on this Mac are drawn however close the rows of the table stand", arguments: [1, 6, 17, 18, 40])
    func targetsOnThisMac(count: Int) async throws {
        let document = try await document(
            internet: count, locals: 0, onThisMac: 2, isWifi: true, states: [TargetState](repeating: .ok, count: count)
        )
        for width in widths {
            let size = CGSize(width: width, height: PathGraph.spec.height)
            _ = try drawing(of: document).frame(width: size.width, height: size.height).image(scale: 1)
        }
    }
}
