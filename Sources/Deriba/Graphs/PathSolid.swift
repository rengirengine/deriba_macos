import SwiftUI

/// The 3D drawing of the Path graph: figures for this Mac, the Wi-Fi, the router, the devices of the local
/// network and the targets on the internet. Each figure is on a flat block, the coaster, and a cable leads
/// from this Mac to each coaster.
///
/// The color of a figure shows the state of its place. If the state is not OK, a second figure floats above
/// the first, such as a tortoise for slow. The figure of a place that is down is flattened, and its cable has
/// a gap. After each diagnosis, a bead for each target moves along the cables.
struct SolidPathDrawing: View {
    let path: PathDrawing

    typealias Token = PathDrawing.Token
    private var document: DiagnoseDocument { path.document }
    private var context: GraphContext { path.context }

    /// The path along the cables from this Mac to a token, as points with an x-coordinate and a depth.
    private struct Way {
        var points: [(x: CGFloat, depth: CGFloat)]
        /// The distance from the start to the gap of the cable, or nil without a gap.
        var gapDistance: CGFloat?

        var length: CGFloat {
            zip(points, points.dropFirst()).reduce(0) { sum, pair in
                sum + abs(pair.1.x - pair.0.x) + abs(pair.1.depth - pair.0.depth)
            }
        }

        /// The point at a distance from the start.
        func point(at distance: CGFloat) -> (x: CGFloat, depth: CGFloat) {
            var left = max(distance, 0)
            for (start, end) in zip(points, points.dropFirst()) {
                let part = abs(end.x - start.x) + abs(end.depth - start.depth)
                if left <= part, part > 0 {
                    let share = left / part
                    return (start.x + (end.x - start.x) * share, start.depth + (end.depth - start.depth) * share)
                }
                left -= part
            }
            return points.last ?? (0, 0)
        }
    }

    var body: some View {
        let tokens = path.tokens
        PiecePlot(
            pieces: { size in
                let layout = Layout.of(tokens, in: size)
                let stage = Stage()
                let tags = tags(of: tokens, layout: layout, size: size, stage: stage)
                return tokens.map { token in
                    let depth = layout.depth(ofRow: token.row)
                    let near = stage.shift(atDepth: depth.lowerBound)
                    let far = stage.shift(atDepth: depth.upperBound)
                    let coaster = layout.coaster(of: token)
                    // The height of the figures above the coaster.
                    let figures = token.emblem == nil
                        ? (token.isDown ? 0.3 : 1) * token.figure.size.height * layout.figureScale + 6
                        : layout.emblemHeights[token.column] + layout.emblemGap + 20 * layout.emblemScale / Layout.largestEmblemScale
                    let top = coaster.minY + (near.height + far.height) / 2 - figures
                    return Piece(
                        id: token.id,
                        area: CGRect(
                            x: coaster.minX + near.width - 3, y: top,
                            width: coaster.width + far.width - near.width + 6, height: layout.floorY + near.height + 3 - top
                        ),
                        reading: token.reading,
                        labels: tags.filter { tag in tag.id == token.id }.map(\.placed.area)
                    )
                }
            },
            activate: { id in
                if let token = tokens.first(where: { token in token.id == id }) {
                    context.navigation.show(token.place)
                }
            },
            context: context,
            marks: { graphics, size, reached, act in
                draw(tokens, layout: Layout.of(tokens, in: size), size: size, reached: reached, act: act, in: &graphics)
            }
        )
    }

    // MARK: The marks

    private func draw(
        _ tokens: [Token],
        layout: Layout,
        size: CGSize,
        reached: String?,
        act: (String) -> Double?,
        in graphics: inout GraphicsContext
    ) {
        let inks = context.inks
        let stage = Stage(pop: context.clock.entrance(ofPart: 0))
        let lastColumn = layout.columnX.count - 1
        graphics.floor(
            from: layout.columnX[0] - 12, to: layout.columnX[lastColumn] + layout.coasterSize.width + 12, y: layout.floorY,
            depth: -8...(layout.depth + 8), thickness: 4, inks: inks, stage: stage
        )
        // The figures appear in the order of a packet's path.
        func part(of token: Token) -> Double {
            0.7 * Double(token.column) / Double(max(lastColumn, 1)) + 0.03 * Double(token.row)
        }
        // From back to front and from left to right, so that the solids in front cover those behind them.
        let inOrder = tokens.sorted { first, second in
            first.row != second.row ? first.row > second.row : first.column < second.column
        }
        // The cables of places that are not OK are drawn first, so that the shared cable covers their ends
        // where they branch off. The other cables (`isQuiet`) have the same color and merge at their
        // junctions. The edges of all of them are therefore drawn before their bodies.
        let cables = inOrder
            .filter { token in context.clock.hasEntered(part: part(of: token)) }
            .flatMap { token in cables(to: token, among: tokens, layout: layout, stage: stage) }
        for cable in cables where !cable.isQuiet {
            graphics.wire(cable.path, width: Layout.cableWidth, ink: cable.ink, edgeWidth: inks.edgeWidth)
        }
        for cable in cables where cable.isQuiet {
            graphics.stroke(cable.path, with: .color(cable.ink.deep), style: GraphicsContext.edge(Layout.cableWidth + 2 * inks.edgeWidth))
        }
        for cable in cables where cable.isQuiet {
            graphics.stroke(cable.path, with: .color(cable.ink.body), style: GraphicsContext.edge(Layout.cableWidth))
        }
        for token in inOrder {
            let grown = context.clock.entrance(ofPart: part(of: token))
            guard grown > 0 else {
                continue
            }
            let depth = layout.depth(ofRow: token.row)
            let coaster = layout.coaster(of: token, grown: grown)
            graphics.block(
                coaster, depth: depth, ink: token.ink.quiet, stage: stage,
                edgeWidth: inks.edgeWidth * (token.id == reached ? 2 : 1)
            )
            let act = act(token.id)
            let scale = layout.figureScale
            let middle = depth.lowerBound + layout.coasterDepth / 2
            // The figure of a place that is down is flattened.
            var standing = grown * (token.isDown ? 0.3 : 1)
            var actOfFigure = act
            if token.figure == .globe, !token.isDown {
                // Other figures briefly exceed their height when they appear. A globe turns instead.
                standing = min(standing, 1)
                actOfFigure = act ?? context.clock.turnOfGlobe(ofPart: part(of: token))
            }
            graphics.figure(
                token.figure,
                on: stage.point(CGPoint(x: coaster.midX, y: coaster.minY), atDepth: middle - token.figure.middleDepth * scale),
                scale: scale, ink: token.ink, inks: inks, stage: stage, grown: standing, act: actOfFigure
            )
            // The figure of the state appears when the figure of the place has almost reached its full
            // height. During an act, it moves up and down, except for the tortoise, which moves its shell.
            if let emblem = token.emblem, grown >= 0.9 {
                let bob = emblem == .tortoise ? 0 : 2.5 * CGFloat(Clay.swing(at: act))
                let top = layout.emblemHeights[token.column] * grown
                graphics.figure(
                    emblem,
                    on: stage.point(
                        CGPoint(x: coaster.midX, y: coaster.minY - top - layout.emblemGap - bob),
                        atDepth: middle - emblem.middleDepth * layout.emblemScale
                    ),
                    scale: layout.emblemScale, ink: token.ink, inks: inks, stage: stage, act: act
                )
            }
        }
        if context.clock.entranceHasEnded {
            for tag in tags(of: tokens, layout: layout, size: size, stage: stage) {
                graphics.tag(tag.placed, inks: inks)
            }
        }
        if let seconds = context.clock.arrivingSeconds {
            for token in tokens where token.isTarget {
                drawBead(of: token, among: tokens, at: seconds, layout: layout, stage: stage, in: &graphics)
            }
        }
    }

    /// In a column with several rows, the shared cable splits into one cable for each row.
    private func isBranched(_ column: Int, among tokens: [Token]) -> Bool {
        column > 0 && tokens.contains { token in token.column == column && token.row > 0 }
    }

    /// The gap in the cable that all places of a column share, in the middle of its visible part. It is nil
    /// if this cable is not broken (`PathDrawing.sharedLineIsBroken`).
    private func sharedGap(before column: Int, among tokens: [Token], layout: Layout) -> ClosedRange<CGFloat>? {
        guard path.sharedLineIsBroken(before: column, among: tokens) else {
            return nil
        }
        let end = isBranched(column, among: tokens)
            ? layout.branchX(ofColumn: column)
            : layout.shownCableEnd(ofRow: 0, column: column)
        return Layout.gap(from: layout.shownCableStart(ofColumn: column), to: end)
    }

    /// The gap in the cable that belongs to a token alone, or nil if the token is not down.
    ///
    /// In the front row, the gap is in the middle of the visible part of the cable. The cable of a back row
    /// passes behind the figure in front of it, and the gap is directly before that figure. The distance does
    /// not depend on the size of the window, so `Layout.emblemGap` can keep the figures of the states above
    /// the gap.
    private func ownGap(of token: Token, among tokens: [Token], layout: Layout) -> ClosedRange<CGFloat>? {
        guard token.isDown, token.column > 0 else {
            return nil
        }
        guard token.row == 0 else {
            let end = layout.shownCableEnd(ofRow: token.row, column: token.column)
            return Layout.gap(from: end - Layout.rowCableRoom, to: end)
        }
        let start = isBranched(token.column, among: tokens)
            ? layout.branchX(ofColumn: token.column)
            : layout.shownCableStart(ofColumn: token.column)
        return Layout.gap(from: start, to: layout.shownCableEnd(ofRow: 0, column: token.column))
    }

    /// The path from this Mac to a token: along the front row to the branch of its column, back to its row,
    /// and then to its coaster.
    private func way(to token: Token, among tokens: [Token], layout: Layout) -> Way {
        let front = layout.middleDepth(ofRow: 0)
        let start = layout.columnX[0] + layout.coasterSize.width
        let end = layout.columnX[token.column]
        guard token.column > 0 else {
            // A target on this Mac is behind the coaster of the Mac.
            let middle = layout.columnX[0] + layout.coasterSize.width / 2
            return Way(points: [(middle, layout.coasterDepth), (middle, layout.depth(ofRow: token.row).lowerBound)])
        }
        let shared = (1...token.column).compactMap { column in sharedGap(before: column, among: tokens, layout: layout) }.first
        let own = ownGap(of: token, among: tokens, layout: layout)
        guard isBranched(token.column, among: tokens) else {
            return Way(points: [(start, front), (end, front)], gapDistance: (shared ?? own).map { gap in gap.lowerBound - start })
        }
        let branch = layout.branchX(ofColumn: token.column)
        let row = layout.middleDepth(ofRow: token.row)
        var way = Way(points: [(start, front), (branch, front), (branch, row), (end, row)])
        if let shared {
            way.gapDistance = shared.lowerBound - start
        } else if let own {
            way.gapDistance = branch - start + row - front + own.lowerBound - branch
        }
        return way
    }

    /// The cables that lead to a token. The last one belongs to the token alone. It has the color of the
    /// token's state and, for a token that is down, a gap. The cables that several tokens share, and those of
    /// tokens that are OK, have a pale color (`isQuiet`). However, a shared cable with a gap has the color that
    /// `inks.ink(of:)` returns for the location of the problem.
    private func cables(to token: Token, among tokens: [Token], layout: Layout, stage: Stage) -> [(path: Path, ink: Ink, isQuiet: Bool)] {
        let inks = context.inks
        var cables: [(path: Path, ink: Ink, isQuiet: Bool)] = []
        /// Half the width of a cable is above its center line, so this offset places the cable on the floor.
        func point(_ x: CGFloat, _ depth: CGFloat) -> CGPoint {
            stage.point(CGPoint(x: x, y: layout.floorY - Layout.cableWidth / 2), atDepth: depth)
        }
        /// Adds a cable from left to right that leaves out `gap`. Without `ink`, the cable has the pale
        /// color.
        func cable(from start: CGFloat, to end: CGFloat, depth: CGFloat, ink: Ink?, gap: ClosedRange<CGFloat>? = nil) {
            var parts = [(start, end)]
            if let gap {
                parts = [(start, min(gap.lowerBound, end)), (max(gap.upperBound, start), end)]
            }
            for (start, end) in parts where end > start {
                var path = Path()
                path.move(to: point(start, depth))
                path.addLine(to: point(end, depth))
                cables.append((path, ink ?? inks.lagoon.quiet, ink == nil))
            }
        }
        /// Adds a cable from front to back.
        func cable(atX x: CGFloat, depth: ClosedRange<CGFloat>) {
            var path = Path()
            path.move(to: point(x, depth.lowerBound))
            path.addLine(to: point(x, depth.upperBound))
            cables.append((path, inks.lagoon.quiet, true))
        }
        let ownInk = token.isOK ? nil : token.ink
        guard token.column > 0 else {
            // The coasters hide the ends of the cable, or all of it if the rows are close together.
            if token.row > 0 {
                cable(
                    atX: layout.columnX[0] + layout.coasterSize.width / 2,
                    depth: layout.middleDepth(ofRow: token.row - 1)...layout.middleDepth(ofRow: token.row)
                )
            }
            return cables
        }
        let end = layout.columnX[token.column]
        let front = layout.middleDepth(ofRow: 0)
        let before = tokens.last { other in other.row == 0 && other.column < token.column }
        let start = layout.columnX[before?.column ?? 0] + layout.coasterSize.width
        let shared = sharedGap(before: token.column, among: tokens, layout: layout)
        let own = ownGap(of: token, among: tokens, layout: layout)
        guard isBranched(token.column, among: tokens) else {
            cable(from: start, to: end, depth: front, ink: shared == nil ? ownInk : inks.ink(of: document.location), gap: shared ?? own)
            return cables
        }
        let branch = layout.branchX(ofColumn: token.column)
        if token.row == 0 {
            // The cables that the tokens of the column share.
            let lastRow = tokens.filter { other in other.column == token.column }.map(\.row).max() ?? 0
            cable(atX: branch, depth: front...layout.middleDepth(ofRow: lastRow))
            cable(from: start, to: branch, depth: front, ink: shared == nil ? nil : inks.ink(of: document.location), gap: shared)
        }
        // The cable starts one point to the right of the branch, so that the shared cable covers its round
        // end.
        cable(from: branch + 1, to: end, depth: layout.middleDepth(ofRow: token.row), ink: ownInk, gap: own)
        return cables
    }

    /// The tags with the names and states of the places, each with the identifier of its token.
    ///
    /// The last column has a tag for each row, to its right. A tag that is too wide is left out, because the
    /// chip shows the same values. In the other columns, only the place in the front row has a tag, below the
    /// floor.
    func tags(of tokens: [Token], layout: Layout, size: CGSize, stage: Stage) -> [(id: String, placed: PlacedTag)] {
        let lastColumn = layout.columnX.count - 1
        var tags: [(id: String, placed: PlacedTag)] = []

        let last = tokens
            .filter { token in token.column == lastColumn && lastColumn > 0 }
            .map { token in (token, Tag(title: token.name, detail: layout.isRoomy ? token.state : nil, ink: token.ink, isInline: true)) }
            .filter { _, tag in tag.size.width <= layout.tagsWidth }
        let column = TagColumn.places(
            of: last.map { token, tag in
                let coaster = layout.coaster(of: token)
                return (tag, stage.point(CGPoint(x: coaster.maxX, y: coaster.midY), atDepth: layout.middleDepth(ofRow: token.row)))
            },
            x: layout.tagsX,
            room: 2...(size.height - 2)
        )
        // `TagColumn` sorts the tags from top to bottom, so the last row comes first.
        tags += zip(last.map { token, _ in token }.sorted { first, second in first.row > second.row }, column).map { token, placed in (token.id, placed) }

        let front = tokens.filter { token in token.row == 0 && (token.column < lastColumn || lastColumn == 0) }
        // The tags include the states only if every tag still fits below its coaster.
        let frontTags = front.map { token in Tag(title: token.name, detail: layout.hasFrontStates ? token.state : nil, ink: token.ink) }
        let starts = Layout.frontStarts(
            widths: frontTags.map(\.size.width),
            middles: front.map { token in layout.coaster(of: token).midX },
            in: 2...max(lastColumn > 0 ? layout.tagsX - 6 : size.width - 2, 2)
        )
        for (index, token) in front.enumerated() {
            let coaster = layout.coaster(of: token)
            // The connecting line starts in the middle of the coaster. If neighboring tags push a tag aside,
            // the start moves towards the tag to keep the line vertical (`Tag.hole`), but it remains on the
            // coaster.
            let start = starts[index].rounded()
            let x = min(max(coaster.midX, start + Layout.knotInset), start + frontTags[index].size.width - Layout.knotInset)
            tags.append((token.id, PlacedTag(
                tag: frontTags[index],
                origin: CGPoint(x: starts[index], y: layout.floorY + 17),
                side: .top,
                knot: CGPoint(x: min(max(x, coaster.minX + Layout.knotRoom), coaster.maxX - Layout.knotRoom), y: coaster.midY)
            )))
        }
        return tags
    }

    /// Draws the bead of a target `seconds` after its diagnosis arrived. The bead moves from this Mac along
    /// the cables to its coaster. At a gap, it falls off the cable.
    private func drawBead(
        of token: Token,
        among tokens: [Token],
        at seconds: Double,
        layout: Layout,
        stage: Stage,
        in graphics: inout GraphicsContext
    ) {
        let inks = context.inks
        let way = way(to: token, among: tokens, layout: layout)
        let length = way.length
        guard length > 0 else {
            return
        }
        // The bead takes between 0.4 and 1.2 seconds, depending on the median round-trip time of the target.
        let travelSeconds = 0.4 + 0.8 * min((token.milliseconds ?? 60) / 200, 1)
        let radius: CGFloat = 3.5
        // The bead disappears where it touches its coaster.
        let end = way.gapDistance ?? length - radius
        func place(at distance: CGFloat) -> CGPoint {
            let point = way.point(at: distance)
            let shift = stage.shift(atDepth: point.depth)
            return CGPoint(x: point.x + shift.width, y: layout.floorY + shift.height - Layout.cableWidth - radius)
        }
        let distance = length * seconds / travelSeconds
        guard distance < end else {
            // At a gap, the bead falls for a quarter of a second.
            let fallen = (seconds - travelSeconds * end / length) / 0.25
            if way.gapDistance != nil, fallen < 1 {
                var center = place(at: end)
                center.y += 27 * fallen * fallen
                graphics.bead(at: center, radius: radius, ink: token.ink, inks: inks)
            }
            return
        }
        // The bead is hidden while it passes a coaster of the front row.
        let start = layout.columnX[0] + layout.coasterSize.width
        for other in tokens where other.row == 0 && other.column > 0 && other.column < token.column {
            let inside = (layout.columnX[other.column] - radius - start)...(layout.columnX[other.column] + layout.coasterSize.width - start)
            if inside.contains(distance) {
                return
            }
        }
        graphics.bead(at: place(at: distance), radius: radius, ink: token.ink, inks: inks)
    }
}
