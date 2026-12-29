import SwiftUI

/// The 2D drawing of the Path graph: a card for this Mac, for the Wi-Fi and for each target, in columns from
/// left to right, connected by lines.
///
/// If the state of a place is not OK, its card has the color of the state and a figure for the state, such as
/// a tortoise for slow. The line to a place that is down has a gap with a cross. After each diagnosis, a bead
/// for each target moves along the lines.
struct FlatPathDrawing: View {
    let path: PathDrawing

    private typealias Token = PathDrawing.Token
    private var context: GraphContext { path.context }

    var body: some View {
        let tokens = path.tokens
        PiecePlot(
            pieces: { size in
                let layout = PathLayout(tokens, in: size)
                return tokens.map { token in
                    Piece(id: token.id, area: layout.card(of: token), reading: token.reading)
                }
            },
            activate: { id in
                if let token = tokens.first(where: { token in token.id == id }) {
                    context.navigation.show(token.place)
                }
            },
            // The chip of an upper card needs the space above the drawing. The page is empty there.
            headroom: .infinity,
            context: context,
            marks: { graphics, size, reached, act in
                draw(tokens, layout: PathLayout(tokens, in: size), reached: reached, act: act, in: &graphics)
            }
        )
    }

    // MARK: The marks

    private func draw(
        _ tokens: [Token],
        layout: PathLayout,
        reached: String?,
        act: (String) -> Double?,
        in graphics: inout GraphicsContext
    ) {
        let clock = context.clock
        // The cards appear in the order of a packet's path.
        func grown(_ token: Token) -> Double {
            min(clock.entrance(ofPart: 0.7 * Double(token.column) / Double(max(layout.columnCount - 1, 1))), 1)
        }
        if clock.entranceHasEnded {
            for token in tokens {
                drawLine(to: token, among: tokens, layout: layout, in: &graphics)
            }
            // The beads are drawn before the cards, which cover them.
            if let seconds = clock.arrivingSeconds {
                for token in tokens where token.isTarget {
                    drawBead(of: token, among: tokens, at: seconds, layout: layout, in: &graphics)
                }
            }
        }
        for token in tokens {
            drawCard(
                of: token, in: layout.card(of: token), hasFigure: layout.hasFigures, grown: grown(token),
                isReached: token.id == reached, act: act(token.id), in: &graphics
            )
        }
    }

    private func drawCard(
        of token: Token, in card: CGRect, hasFigure: Bool, grown: Double, isReached: Bool, act: Double?,
        in graphics: inout GraphicsContext
    ) {
        guard grown > 0 else {
            return
        }
        let inks = context.inks
        let plate = card.insetBy(dx: 0, dy: card.height * (1 - grown) / 2)
        // The card of a place that is OK has a neutral background. Other cards have the color of their state.
        // Black text is readable on all of these colors in light and dark mode.
        graphics.fill(Path(plate), with: .color(token.isOK ? inks.paper.body : token.ink.body))
        let edge = token.isOK ? (isReached ? inks.label : inks.paper.edge) : token.ink.deep
        let edgeWidth = inks.edgeWidth * (isReached ? 2 : 1)
        graphics.stroke(
            Path(plate.insetBy(dx: edgeWidth / 2, dy: edgeWidth / 2)), with: .color(edge), style: GraphicsContext.edge(edgeWidth)
        )
        guard grown == 1 else {
            return
        }
        let textColor = token.isOK ? inks.label : .black
        var start = card.minX + 9
        let end = card.maxX - 8
        let hasTwoLines = card.height >= PathLayout.twoLinesHeight
        if hasTwoLines, hasFigure {
            // Centers the figure vertically.
            let figure = token.emblem ?? token.figure
            let scale = min((card.height - 12) / figure.size.height, 1)
            graphics.figure(
                figure, on: CGPoint(x: start + 15, y: card.midY + figure.size.height * scale / 2), scale: scale,
                ink: token.isOK ? token.ink : token.ink.onItself, inks: inks, stage: Stage(pop: 0), act: act
            )
            start += 37
        }
        if hasTwoLines {
            graphics.label(
                token.name, at: CGPoint(x: start, y: card.midY - 8), anchor: .leading,
                color: textColor, weight: .semibold, width: end - start, isLarge: true
            )
            // A long state may use a part of the right margin.
            graphics.label(token.state, at: CGPoint(x: start, y: card.midY + 9), anchor: .leading, color: textColor, width: end + 4 - start)
        } else {
            let nameWidth = GraphText.width(of: token.name, weight: .semibold).rounded(.up)
            graphics.label(
                token.name, at: CGPoint(x: start, y: card.midY), anchor: .leading, color: textColor, weight: .semibold, width: end - start
            )
            // If the state does not fit beside the name, only the chip shows it.
            if start + nameWidth + 8 + GraphText.width(of: token.state) <= end {
                graphics.label(token.state, at: CGPoint(x: end, y: card.midY), anchor: .trailing, color: textColor)
            }
        }
    }

    // MARK: The lines

    private func drawLine(to token: Token, among tokens: [Token], layout: PathLayout, in graphics: inout GraphicsContext) {
        guard let way = layout.way(to: token) else {
            return
        }
        let inks = context.inks
        func line(_ points: [CGPoint], ink: Ink) {
            var path = Path()
            path.addLines(points)
            graphics.stroke(path, with: .color(ink.body), style: StrokeStyle(lineWidth: PathLayout.lineWidth, lineJoin: .miter))
        }
        /// Draws a horizontal line with a cross in its gap.
        func broken(from start: CGPoint, to end: CGPoint, ink: Ink) {
            let middle = CGPoint(x: (start.x + end.x) / 2, y: start.y)
            line([start, CGPoint(x: middle.x - 7, y: start.y)], ink: ink)
            line([CGPoint(x: middle.x + 7, y: start.y), end], ink: ink)
            var cross = Path()
            for side: CGFloat in [-1, 1] {
                cross.move(to: CGPoint(x: middle.x - 4, y: middle.y - 4 * side))
                cross.addLine(to: CGPoint(x: middle.x + 4, y: middle.y + 4 * side))
            }
            graphics.stroke(cross, with: .color(ink.line), style: GraphicsContext.edge(2.5))
        }
        let sharedIsBroken = path.sharedLineIsBroken(before: token.column, among: tokens)
        let shared = sharedIsBroken ? inks.ink(of: path.document.location) : inks.lagoon
        if token.row == 0 {
            if sharedIsBroken {
                broken(from: way.start, to: way.branch, ink: shared)
            } else {
                line([way.start, way.branch], ink: shared)
            }
        }
        line([way.branch, way.turn], ink: shared)
        // A gap in the shared line already explains why the places of the column are down.
        if token.isDown, !sharedIsBroken {
            broken(from: way.turn, to: way.end, ink: token.ink)
        } else {
            line([way.turn, way.end], ink: token.isOK ? shared : token.ink)
        }
    }

    /// Draws the bead of a target `seconds` after its diagnosis arrived. The bead moves from this Mac to the
    /// card of the target, or to the first gap on the way.
    private func drawBead(
        of token: Token, among tokens: [Token], at seconds: Double, layout: PathLayout, in graphics: inout GraphicsContext
    ) {
        var points: [CGPoint] = []
        for column in 1..<max(token.column + 1, 1) {
            let step = column == token.column ? token : tokens.first { other in other.column == column && other.row == 0 }
            guard let step, let way = layout.way(to: step) else {
                continue
            }
            if path.sharedLineIsBroken(before: column, among: tokens) {
                points += [way.start, CGPoint(x: (way.start.x + way.branch.x) / 2 - 7, y: way.start.y)]
                break
            }
            let end = step.isDown && step.id == token.id ? CGPoint(x: (way.turn.x + way.end.x) / 2 - 7, y: way.end.y) : way.end
            points += [way.start, way.branch, way.turn, end]
        }
        // The bead takes between 0.4 and 1.2 seconds, depending on the median round-trip time of the target.
        let part = seconds / (0.4 + 0.8 * min((token.milliseconds ?? 60) / 200, 1))
        guard part < 1, let place = PathLayout.point(on: points, atPart: part) else {
            return
        }
        graphics.bead(at: place, radius: 4, ink: token.ink, inks: context.inks)
    }
}
