import SwiftUI

/// The values at one moment of a graph, or those of one piece (`Piece`). A chip shows them, and VoiceOver
/// reads them as a sentence.
struct GraphReading: Equatable, Sendable {
    struct Row: Equatable, Sendable {
        let name: String
        let value: String
        /// The color of the mark to which the row refers, shown as a small square before the name.
        var swatch: Color?
    }

    /// The time, or the name of the piece.
    let title: String
    var rows: [Row] = []
    /// Sentences below the rows, such as the events at that time.
    var notes: [String] = []

    mutating func add(_ name: String, _ value: String, swatch: Color? = nil) {
        rows.append(Row(name: name, value: value, swatch: swatch))
    }

    /// The rows and the notes in one line, for VoiceOver.
    var detail: String {
        (rows.map { row in "\(row.name) \(row.value)" } + notes).joined(separator: ", ")
    }

    var sentence: String {
        detail.isEmpty ? title : "\(title): \(detail)"
    }
}

/// The vertical marker at the playhead, drawn as a sheet of glass, with a chip that shows the values at that
/// moment.
///
/// The solids have a gap behind the glass (`Blade.cut`). No solid covers the marker, and the cut faces show
/// the height of each solid at that moment.
///
/// The graph is not redrawn when the pointer moves. `Opened` hides the area around the marker, and `Slice`
/// redraws that area with the gap. With Reduce Transparency, the marker is opaque.
struct Slice: View {
    let frame: PlotFrame
    let context: GraphContext
    /// The tags over the stage, which the chip avoids (`TimePlot.tagAreas`).
    var tagAreas: [CGRect] = []
    /// The marks that change each second (`TimePlot.live`).
    var live: LiveMarks?
    /// The values at a moment, or nil where the graph has none.
    let reading: (Date) -> GraphReading?
    /// Draws the graph in a frame with or without the gap (`PlotFrame.opened(by:)`).
    let marks: (inout GraphicsContext, PlotFrame) -> Void

    /// The opacity of the solids that are drawn again over the glass. They keep the graph sharp, because the
    /// glass blurs what is behind it.
    private static let clearness = 0.7

    var body: some View {
        if let moment = frame.moment(of: context.playhead), let blade = frame.blade(at: moment) {
            let opened = frame.opened(by: blade)
            ZStack(alignment: .topLeading) {
                solids(around: blade) { drawSolids in
                    Canvas { graphics, _ in
                        graphics.clip(to: Path(blade.window))
                        drawSolids(&graphics, opened)
                    }
                }
                if !context.reducesTransparency {
                    Color.clear
                        .glassEffect(.clear, in: blade)
                }
                // Draws the solids again over the glass, and then the edges of the glass.
                solids(around: blade) { drawSolids in
                    Canvas { graphics, _ in
                        let inks = context.inks
                        let face = blade.path(in: .zero)
                        if context.reducesTransparency {
                            graphics.fill(face, with: .color(inks.floor.lid))
                        }
                        var through = graphics
                        through.clip(to: face)
                        through.opacity = context.reducesTransparency ? 1 : Self.clearness
                        through.drawLayer { layer in drawSolids(&layer, opened) }
                        graphics.fill(blade.sides, with: context.reducesTransparency ? .color(inks.pane.light) : .linearGradient(
                            Gradient(colors: [inks.pane.light.opacity(0.5), inks.pane.light.opacity(0.12)]),
                            startPoint: CGPoint(x: blade.bounds.midX, y: blade.bounds.minY),
                            endPoint: CGPoint(x: blade.bounds.midX, y: blade.bounds.maxY)
                        ))
                        graphics.stroke(blade.outline, with: .color(inks.pane.edge), style: GraphicsContext.edge(inks.edgeWidth))
                    }
                }
                BladeChip(blade: blade, frame: frame, tagAreas: tagAreas, reading: reading(moment))
            }
            .fades(
                context.playhead.isLeaving ? 0 : 1,
                with: context.playhead.isLeaving ? .easeInOut(duration: Clay.fadeSeconds) : .easeOut(duration: 0.6 * Clay.returnSeconds)
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private typealias DrawSolids = (inout GraphicsContext, PlotFrame) -> Void

    /// Provides a canvas with the function that draws the graph around the marker. The canvas includes the
    /// marks that change each second only where the marker touches them. Elsewhere, it is not redrawn each
    /// second.
    @ViewBuilder
    private func solids(around blade: Blade, @ViewBuilder canvas: @escaping (@escaping DrawSolids) -> some View) -> some View {
        if let live, live.reach(into: blade.window, of: frame) {
            LiveLayer(marks: live, context: context) { state in
                canvas { graphics, frame in
                    marks(&graphics, frame)
                    live.draw(&graphics, frame, state)
                }
            }
        } else {
            canvas(marks)
        }
    }
}

/// The vertical marker of a flat graph: a line with the same chip as in `Slice`. In a tile, the values appear
/// above the plot (`TileReadout`), so the line has no chip.
struct PlayheadLine: View {
    let frame: PlotFrame
    let context: GraphContext
    let tagAreas: [CGRect]
    let reading: (Date) -> GraphReading?

    var body: some View {
        if let moment = frame.moment(of: context.playhead), let blade = frame.blade(at: moment) {
            let isLeaving = context.playhead.isLeaving
            ZStack(alignment: .topLeading) {
                // In a tile, the line spans the whole plot. It therefore has the same height in all tiles.
                let ends = context.style.isTile
                    ? frame.area.minY...frame.area.maxY : blade.top...(blade.floorY + blade.step.drop)
                Path(CGRect(x: blade.x - 0.75, y: ends.lowerBound, width: 1.5, height: ends.upperBound - ends.lowerBound))
                    .fill(context.inks.label)
                if !context.style.isTile {
                    BladeChip(blade: blade, frame: frame, tagAreas: tagAreas, reading: reading(moment))
                }
            }
            .fades(isLeaving ? 0 : 1, with: .easeOut(duration: isLeaving ? Clay.fadeSeconds : 0.6 * Clay.returnSeconds))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// The chip beside the vertical marker, at the top of the stage and below the figures of the events
/// (`PlotFrame.chipTop`).
///
/// The chip appears to the right of the marker if it does not cover the tags of the newest values there,
/// otherwise to the left. If it fits on neither side, it covers the numbers of the ruler rather than the tags
/// (`ChipPlacement`).
///
/// Before it changes sides, the chip keeps its position for `Clay.lingerSeconds`, even if it covers the
/// marker. Quick movements of the pointer therefore do not make it jump. It also disappears with this delay
/// (`Reach`), so that it does not flicker where the graph has short gaps.
private struct BladeChip: View {
    let blade: Blade
    let frame: PlotFrame
    let tagAreas: [CGRect]
    let reading: GraphReading?

    /// `piece` is true while the chip is visible.
    @State private var presence = Reach<Bool>()
    @State private var spot: ChipPlacement.Spot?
    /// The x-coordinate that the chip keeps during the delay.
    @State private var stayedAt: CGFloat?
    /// The latest values, which the chip shows until it disappears.
    @State private var last: GraphReading?

    /// The estimated size for `placement`. The choice of the side depends on the width, so a constant height
    /// suffices.
    private var size: CGSize {
        CGSize(width: (reading ?? last).map(ReadingChip.width) ?? ReadingChip.largestWidth, height: 90)
    }

    var body: some View {
        let wanted = placement.stand(ofChipOfSize: size, in: frame.size, after: spot)
        let mustJump = spot != nil && wanted.spot != spot
        let stays = mustJump || reading == nil
        let x = stays ? stayedAt ?? min(max(wanted.origin.x, 0), frame.size.width) : wanted.origin.x
        ZStack(alignment: .topLeading) {
            if presence.piece == true, let reading = reading ?? last {
                let corner = CGPoint(x: x, y: frame.chipTop)
                ChipPlacement(
                    places: [ChipPlacement.Place(point: corner, anchor: .topLeading)],
                    subject: CGRect(origin: corner, size: .zero)
                ) {
                    ReadingChip(reading: reading)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onChange(of: reading, initial: true) {
            if let reading {
                last = reading
            }
            presence.point(at: reading == nil ? nil : true)
        }
        .onChange(of: Position(x: x, stays: stays), initial: true) { _, position in
            if !position.stays {
                stayedAt = position.x
            }
        }
        .task(id: presence.lingers) {
            guard presence.lingers else {
                return
            }
            try? await Task.sleep(for: .seconds(Clay.lingerSeconds))
            if !Task.isCancelled {
                presence.leave()
            }
        }
        .task(id: wanted.spot) {
            if mustJump, presence.piece == true {
                try? await Task.sleep(for: .seconds(Clay.lingerSeconds))
            }
            if !Task.isCancelled {
                spot = wanted.spot
            }
        }
    }

    private struct Position: Equatable {
        let x: CGFloat
        let stays: Bool
    }

    private var placement: ChipPlacement {
        ChipPlacement(
            places: [
                ChipPlacement.Place(point: CGPoint(x: blade.bounds.maxX + 8, y: frame.chipTop), anchor: .topLeading),
                ChipPlacement.Place(point: CGPoint(x: blade.bounds.minX - 8, y: frame.chipTop), anchor: .topTrailing),
            ],
            subject: blade.bounds.insetBy(dx: -2, dy: 0),
            avoid: [
                // The tags of the newest values.
                ChipPlacement.Area(
                    rect: CGRect(x: frame.tagsX - 6, y: 0, width: .greatestFiniteMagnitude, height: .greatestFiniteMagnitude),
                    weight: 1
                ),
                // The numbers of the ruler. With the lower weight, a chip that fits on neither side covers
                // them rather than a tag.
                ChipPlacement.Area(
                    rect: CGRect(x: 0, y: 0, width: max(frame.area.minX - 2, 0), height: .greatestFiniteMagnitude),
                    weight: 0.25
                ),
            ] + tagAreas.map { area in ChipPlacement.Area(rect: area.insetBy(dx: -4, dy: -2), weight: 1) }
        )
    }
}

/// The graph with a hole at the vertical marker, where `Slice` draws the graph again. Only this view reads
/// the playhead, so the graph itself is not redrawn when the marker moves.
///
/// While the marker fades out, the graph fades in at the hole. The hole closes faster than the marker
/// disappears and opens more slowly than the marker returns, so that the background never shows through.
struct Opened<Content: View>: View {
    let frame: PlotFrame
    /// Nil for a flat graph, which has no `Slice`.
    let playhead: Playhead?
    let content: Content

    var body: some View {
        if let playhead {
            masked(at: playhead)
        } else {
            content
        }
    }

    private func masked(at playhead: Playhead) -> some View {
        let window = frame.blade(at: frame.moment(of: playhead))?.window
        return content.mask {
            ZStack {
                Around(hole: window)
                    .fill(style: FillStyle(eoFill: true, antialiased: false))
                if let window {
                    Path(window)
                        .fill(style: FillStyle(antialiased: false))
                        .fades(
                            playhead.isLeaving ? 1 : 0,
                            with: playhead.isLeaving ? .easeOut(duration: 0.6 * Clay.fadeSeconds) : .easeIn(duration: Clay.returnSeconds)
                        )
                }
            }
        }
    }

    /// The whole rectangle with `hole` as a second subpath, for the even-odd fill rule.
    private struct Around: Shape {
        let hole: CGRect?

        func path(in rect: CGRect) -> Path {
            var path = Path(rect)
            if let hole {
                path.addRect(hole.intersection(rect))
            }
            return path
        }
    }
}

private extension View {
    /// Animates the opacity alone. Other changes, such as the position of the marker, apply immediately.
    func fades(_ opacity: Double, with animation: Animation) -> some View {
        self.animation(animation) { view in
            view.opacity(opacity)
        }
    }
}

/// The vertical marker of `Slice`: an upright pane of glass through the whole depth of the stage, in the same
/// oblique projection as the solids.
///
/// Three sides are visible: the large face and the narrow front and top. The pane also covers the step in
/// front of the stage (`PlotMargins.Step`), so its front edge is in front of all solids.
struct Blade: Shape {
    static let thickness: CGFloat = 2

    /// The x-coordinate of the moment, at the front of the stage.
    let x: CGFloat
    /// The y-coordinate of the top of the pane at the front of the stage.
    let top: CGFloat
    /// The y-coordinate of the floor at the front of the stage.
    let floorY: CGFloat
    let depth: CGFloat
    let step: PlotMargins.Step

    /// The x-coordinates between which the solids are cut away: from the moment of the marker to the point
    /// from which a solid no longer covers the glass.
    var cut: ClosedRange<CGFloat> {
        let covered = depth + (step.isTall ? step.depth : 0)
        return x...(x + covered * Stage.lean.width + 2 * Self.thickness)
    }

    var bounds: CGRect {
        let front = point(-step.depth, floorY + step.drop), back = point(depth, top)
        return CGRect(x: front.x - Self.thickness, y: back.y, width: back.x - front.x + Self.thickness, height: front.y - back.y)
    }

    /// The area that the gap changes, in whole points: the marker, and the faces of the cut solids up to the
    /// back of the stage.
    var window: CGRect {
        CGRect(
            x: bounds.minX - 1, y: bounds.minY - 1,
            width: cut.upperBound + depth * Stage.lean.width - bounds.minX + 3, height: bounds.height + 3
        ).integral
    }

    /// Projects a point of the marker at a depth of the stage. `y` refers to the front of the stage.
    private func point(_ depth: CGFloat, _ y: CGFloat) -> CGPoint {
        Stage().point(CGPoint(x: x, y: y), atDepth: depth)
    }

    /// The corners of the face, clockwise. The first is the top of the front edge, and the last is its
    /// bottom.
    private var corners: [CGPoint] {
        let edge = step.drop > 0 ? [point(0, floorY), point(0, floorY + step.drop)] : []
        return [point(-step.depth, top), point(depth, top), point(depth, floorY)] + edge + [point(-step.depth, floorY + step.drop)]
    }

    /// The corresponding corner on the opposite side of the pane.
    private func behind(_ corner: CGPoint) -> CGPoint {
        CGPoint(x: corner.x - Self.thickness, y: corner.y)
    }

    private static func closed(_ corners: [CGPoint]) -> Path {
        var path = Path()
        path.addLines(corners)
        path.closeSubpath()
        return path
    }

    /// The face. `rect` is ignored, because the coordinates already refer to the drawing.
    func path(in rect: CGRect) -> Path {
        Self.closed(corners)
    }

    /// The narrow front and top.
    var sides: Path {
        let (front, back, foot) = (corners[0], corners[1], corners[corners.count - 1])
        return Self.closed([back, front, foot, behind(foot), behind(front), behind(back)])
    }

    /// The outline of the face, the front and the top together.
    var outline: Path {
        Self.closed([behind(corners[0]), behind(corners[1])] + corners.dropFirst() + [behind(corners[corners.count - 1])])
    }
}

/// A small panel of glass with a `GraphReading`, beside the vertical marker or at a piece.
///
/// The chip is as wide as its widest row, up to `largestWidth`. The width changes in steps of `widthStep`, so
/// that the chip does not resize with each digit while the pointer moves. A value without room beside its
/// name appears below it, and long titles and notes wrap.
struct ReadingChip: View {
    static let largestWidth: CGFloat = 204
    private static let widthStep: CGFloat = 6
    private static let padding: CGFloat = 10
    /// The minimum distance between a name and its value.
    private static let gap: CGFloat = 10
    private static let swatch = (size: CGFloat(8), distance: CGFloat(8))
    private static var largestTextWidth: CGFloat { largestWidth - 2 * padding }

    let reading: GraphReading

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(reading.title)
                .fontWeight(.semibold)
            if !reading.rows.isEmpty {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(reading.rows, id: \.name) { row in
                        if Self.width(of: row, in: reading) <= Self.largestTextWidth {
                            HStack(alignment: .firstTextBaseline, spacing: 0) {
                                // Without `fixedSize`, the stack offers the name half of the row and
                                // truncates it.
                                name(of: row)
                                    .fixedSize()
                                Spacer(minLength: Self.gap)
                                value(of: row)
                                    .fixedSize()
                            }
                        } else {
                            name(of: row)
                            value(of: row)
                                .padding(.leading, Self.swatchWidth(of: reading))
                        }
                    }
                }
            }
            ForEach(reading.notes, id: \.self) { note in
                Text(note)
            }
        }
        .font(.callout)
        .frame(width: Self.width(of: reading) - 2 * Self.padding, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, Self.padding)
        .padding(.vertical, 7)
        .glassEffect(.regular, in: .rect(cornerRadius: 8))
    }

    /// The width of the chip before layout, because the placement of the chip depends on it.
    static func width(of reading: GraphReading) -> CGFloat {
        let texts = [width(of: reading.title, weight: .semibold)]
            + reading.rows.map { row in width(of: row, in: reading) }
            + reading.notes.map { note in width(of: note) }
        let widest = (texts.max() ?? 0) + 2 * padding
        return min((widest / widthStep).rounded(.up) * widthStep, largestWidth)
    }

    /// The width of a row with the value beside the name.
    private static func width(of row: GraphReading.Row, in reading: GraphReading) -> CGFloat {
        swatchWidth(of: reading) + width(of: row.name) + gap + width(of: row.value)
    }

    private static func width(of text: String, weight: NSFont.Weight = .regular) -> CGFloat {
        // SwiftUI can need slightly more width than AppKit measures.
        GraphText.width(of: text, style: .callout, weight: weight).rounded(.up) + 1
    }

    /// If one row has a swatch, the names of all rows are indented by its width.
    private static func swatchWidth(of reading: GraphReading) -> CGFloat {
        reading.rows.contains { row in row.swatch != nil } ? swatch.size + swatch.distance : 0
    }

    private func name(of row: GraphReading.Row) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Self.swatch.distance) {
            if Self.swatchWidth(of: reading) > 0 {
                Rectangle()
                    .fill(row.swatch ?? .clear)
                    .frame(width: Self.swatch.size, height: Self.swatch.size)
                    .alignmentGuide(.firstTextBaseline) { dimensions in dimensions.height }
            }
            Text(row.name)
        }
    }

    private func value(of row: GraphReading.Row) -> some View {
        Text(row.value)
            .monospacedDigit()
    }
}
