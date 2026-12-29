import SwiftUI

/// Draws the route as 3D columns, one for each hop from the router to the target.
///
/// The height of a column is the latency at its hop that continues to the end of the route (`RouteReading`).
/// The upper part in the full color is the latency that this hop adds, and the paler part below it is the
/// latency of the previous hops. From the first hop whose packet loss continues, the columns are peach. A
/// small gray box on a column is the additional latency of the router's own replies, which does not continue.
///
/// A router figure marks each hop that responds, and a globe marks the target. A hop or a target that did not
/// respond is a flat plate with a question mark.
struct SolidRouteDrawing: View {
    let route: RouteDrawing

    private var document: HopsDocument { route.document }
    private var selection: Hop.ID? { route.selection }
    private var context: GraphContext { route.context }

    private static let depth: CGFloat = 26
    /// How far the selected column moves to the front.
    private static let slide: CGFloat = 8
    /// How far a question mark moves up when it is animated.
    private static let bobHeight: CGFloat = 3

    /// The positions of the columns for one size of the drawing.
    private struct Layout {
        /// The distance between the last column with a latency and the labels for the end of the route.
        static let tagsDistance: CGFloat = 36
        static let plateHeight: CGFloat = 3

        let leading: CGFloat
        let floorY: CGFloat
        let scale: ValueScale
        let pitch: CGFloat
        /// The left and right side of the front of each column.
        let sides: [(start: CGFloat, end: CGFloat)]
        /// The scale of the figures on the columns.
        let figureScale: CGFloat

        init(_ steps: [RouteReading.Step], in size: CGSize, ceiling: Double, tagsWidth: CGFloat) {
            floorY = size.height - 24
            // The 96 points leave space above the tallest column for its figure and a label with a connecting
            // line.
            scale = ValueScale(lower: 0, upper: ceiling, top: 96, bottom: floorY)
            leading = Ruler.gutter(forNumbersLike: Format.axis(ceiling) + " ms") + 8
            let trailing = Self.tagsDistance + tagsWidth + 2
            let pitch = max(size.width - leading - trailing, 1) / CGFloat(max(steps.count, 1))
            let width = min(max(pitch * 0.6, 8), 56)
            let leading = leading
            sides = steps.indices.map { index in
                let start = leading + pitch * CGFloat(index) + (pitch - width) / 2 - 4
                return (start, start + width)
            }
            self.pitch = pitch
            figureScale = min(width / 34, 1.3)
        }

        /// Figures are omitted if the columns are too narrow.
        var hasFigures: Bool { figureScale >= 0.45 }
        /// The minimum keeps a question mark legible above a narrow plate.
        var questionScale: CGFloat { max(figureScale, 0.75) }
        /// The y-coordinate of the bottom of a question mark.
        var questionY: CGFloat { floorY - Self.plateHeight - 7 }
        var rulerX: CGFloat { leading - 16 }

        /// The y-coordinate of the top face below the figure: the top of the column, or of the box for the
        /// router's own replies. Nil if the hop did not respond.
        func lidY(of step: RouteReading.Step) -> CGFloat? {
            step.continuingMilliseconds.map { level in
                let excess = scale.y(level) - scale.y(level + (step.ownExcessMilliseconds ?? 0))
                return scale.y(level) - (excess >= 2 ? excess : 0)
            }
        }
    }

    var body: some View {
        let reading = RouteReading(document)
        let ceiling = route.liveCeiling ?? reading.ceiling
        let endTags = route.endTags(of: reading)
        // The labels of a live graph change every second. Reserving the width of the widest one keeps the
        // columns in place.
        let widestLiveTag = context.isLive ? Tag.width(title: "\(Format.percent(100)) lost", detail: "from the target") : 0
        let tagsWidth = max(endTags.map(\.size.width).max() ?? 0, widestLiveTag)
        // Measured here, because `draw` runs in every frame of an animation.
        let numberWidths = RouteDrawing.numberWidths(of: reading.steps.map(\.hopNumber))
        Jolt(selection, animates: !context.reducesMotion) { selected, shown in
            PiecePlot(
                pieces: { size in
                    let layout = Layout(reading.steps, in: size, ceiling: ceiling, tagsWidth: tagsWidth)
                    let tags = tags(of: reading, endTags: endTags, layout: layout, width: size.width, stage: Stage())
                    return reading.steps.enumerated().map { index, step in
                        let sides = layout.sides[index]
                        // The area includes the figure above the column and the hop number below it.
                        let top = (layout.lidY(of: step) ?? layout.floorY - 24) - (layout.hasFigures ? 40 * layout.figureScale : 8)
                        return Piece(
                            id: step.hopNumber,
                            area: CGRect(x: sides.start - 4, y: top, width: sides.end - sides.start + 22, height: layout.floorY + 22 - top),
                            reading: route.reading(of: step),
                            isSelected: step.hopNumber == selection,
                            labels: tags.filter { tag in tag.hopNumber == step.hopNumber }.map(\.placed.area)
                        )
                    }
                },
                activate: { hopNumber in route.selection = hopNumber },
                context: context,
                marks: { graphics, size, reached, act in
                    draw(
                        reading, endTags: endTags, numberWidths: numberWidths,
                        layout: Layout(reading.steps, in: size, ceiling: ceiling, tagsWidth: tagsWidth), width: size.width,
                        selected: selected, shown: shown, reached: reached, act: act, in: &graphics
                    )
                }
            )
        }
    }

    private func draw(
        _ reading: RouteReading,
        endTags: [Tag],
        numberWidths: [CGFloat],
        layout: Layout,
        width: CGFloat,
        selected: Hop.ID?,
        shown: Double,
        reached: Hop.ID?,
        act: (Hop.ID) -> Double?,
        in graphics: inout GraphicsContext
    ) {
        let inks = context.inks
        let stage = Stage(pop: context.clock.entrance(ofPart: 0))
        let steps = reading.steps
        guard let lastSides = layout.sides.last else {
            return
        }
        graphics.floor(
            from: layout.leading - 4, to: lastSides.end + 6, y: layout.floorY,
            depth: -Self.slide...(Self.depth + 2), thickness: 4, inks: inks, stage: stage
        )
        let upper = layout.scale.upper
        graphics.ruler(
            [
                (layout.scale.y(0), "0"),
                (layout.scale.y(upper / 2), Format.axis(upper / 2)),
                (layout.scale.y(upper), Format.axis(upper) + " ms"),
            ],
            endingAt: layout.rulerX, from: layout.scale.top, to: layout.floorY, inks: inks, stage: stage
        )
        // The hop numbers are below the floor. If they do not all fit, the first hop, the target, the hop
        // under the pointer, the selected hop and the hop that adds the most latency have priority.
        graphics.rulerWord("hop", atY: layout.floorY + 15, endingAt: layout.rulerX, color: inks.label)
        let numbered = RouteDrawing.numberedHops(
            steps.map(\.hopNumber),
            middles: layout.sides.map { sides in (sides.start + sides.end) / 2 },
            widths: numberWidths,
            pitch: layout.pitch,
            favored: [steps.first?.hopNumber, steps.last?.hopNumber, reached, selected, reading.largestStep?.hopNumber]
                .compactMap { hopNumber in hopNumber }
        )

        var levelBefore = layout.floorY
        for (index, step) in steps.enumerated() {
            // The columns rise in the order of the route (`Clay`).
            let part = 0.7 * Double(index) / Double(max(steps.count - 1, 1))
            let grown = context.clock.entrance(ofPart: part)
            let sides = layout.sides[index]
            let middle = (sides.start + sides.end) / 2
            let slide: CGFloat = step.hopNumber == selected ? Self.slide * shown : 0
            let depth: ClosedRange<CGFloat> = -slide...(Self.depth - slide)
            let edgeWidth = inks.edgeWidth * (step.hopNumber == reached || step.hopNumber == selected ? 2 : 1)
            // A figure is animated when new measurements arrive and while the pointer is over its column.
            let act = act(step.hopNumber)
            if grown > 0, let level = step.continuingMilliseconds {
                let ink = route.ink(of: step, in: reading)
                let top = layout.floorY - (layout.floorY - layout.scale.y(level)) * grown
                let before = min(layout.floorY - (layout.floorY - levelBefore) * grown, layout.floorY)
                // The lower part is the latency of the previous hops, and the upper part is the latency that
                // this hop adds.
                if before < layout.floorY - 0.5 {
                    graphics.block(
                        CGRect(x: sides.start, y: before, width: sides.end - sides.start, height: layout.floorY - before),
                        depth: depth, ink: ink.quiet, stage: stage, edgeWidth: edgeWidth
                    )
                }
                if top < before - 0.5 {
                    graphics.block(
                        CGRect(x: sides.start, y: top, width: sides.end - sides.start, height: before - top),
                        depth: depth, ink: ink, stage: stage, edgeWidth: edgeWidth
                    )
                }
                var lid = top
                let excess = (layout.scale.y(level) - layout.scale.y(level + (step.ownExcessMilliseconds ?? 0))) * grown
                if excess >= 2 {
                    graphics.block(
                        CGRect(x: sides.start + 3, y: top - excess, width: sides.end - sides.start - 6, height: excess),
                        depth: (depth.lowerBound + 3)...(depth.upperBound - 3),
                        ink: inks.slate.quiet, stage: stage, edgeWidth: inks.edgeWidth
                    )
                    lid = top - excess
                }
                if layout.hasFigures {
                    // Centers the figure on the top face.
                    let scale = layout.figureScale
                    let figure = step.isTarget ? Figure.globe : .router
                    let base = stage.point(
                        CGPoint(x: middle, y: lid),
                        atDepth: depth.lowerBound + Self.depth / 2 - figure.middleDepth * scale
                    )
                    // The globe turns while its column rises. Limiting `grown` to 1 omits the short overshoot
                    // at the end of the animation.
                    graphics.figure(
                        figure, on: base, scale: scale, ink: ink, inks: inks, stage: stage,
                        grown: step.isTarget ? min(grown, 1) : grown,
                        act: act ?? (step.isTarget ? context.clock.turnOfGlobe(ofPart: part) : nil)
                    )
                }
                levelBefore = layout.scale.y(level)
            } else if grown > 0 {
                graphics.block(
                    CGRect(x: sides.start, y: layout.floorY - Layout.plateHeight, width: sides.end - sides.start, height: Layout.plateHeight),
                    depth: depth, ink: inks.slate.quiet, stage: stage, edgeWidth: edgeWidth
                )
                if layout.hasFigures {
                    // The question mark moves up and down when it is animated.
                    let bob = Self.bobHeight * CGFloat(Clay.swing(at: act))
                    let base = stage.point(
                        CGPoint(x: middle, y: layout.questionY - bob),
                        atDepth: depth.lowerBound + Self.depth / 2
                    )
                    graphics.figure(
                        .question, on: base, scale: layout.questionScale,
                        ink: inks.slate, inks: inks, stage: stage, grown: grown
                    )
                }
            }
            if numbered.contains(step.hopNumber) {
                graphics.label(
                    document.numberText(ofHop: step.hopNumber),
                    at: CGPoint(x: middle, y: layout.floorY + 8),
                    anchor: .top,
                    color: inks.label,
                    weight: .semibold
                )
            }
        }
        if context.clock.entranceHasEnded {
            let slidOut = selected.map { hopNumber in (hopNumber: hopNumber, slide: Self.slide * CGFloat(shown)) }
            for tag in tags(of: reading, endTags: endTags, layout: layout, width: width, stage: stage, slidOut: slidOut) {
                graphics.tag(tag.placed, inks: inks)
            }
        }
    }

    /// The positions of the labels, each with the number of its hop.
    ///
    /// The label of the hop that adds the most latency is above the figure of this hop. A route with one hop
    /// does not have this label. The labels for the end of the route are to the right of the last hop that
    /// responded. If hops without a response follow, the labels are above the question marks, so that the
    /// connecting lines do not cross the plates.
    private func tags(
        of reading: RouteReading,
        endTags: [Tag],
        layout: Layout,
        width: CGFloat,
        stage: Stage,
        slidOut: (hopNumber: Hop.ID, slide: CGFloat)? = nil
    ) -> [(hopNumber: Int, placed: PlacedTag)] {
        var placed: [(hopNumber: Int, placed: PlacedTag)] = []
        func middleDepth(of step: RouteReading.Step) -> CGFloat {
            Self.depth / 2 - (slidOut?.hopNumber == step.hopNumber ? slidOut?.slide ?? 0 : 0)
        }
        if let largest = reading.largestStep, let added = largest.addedMilliseconds, let lid = layout.lidY(of: largest),
           let index = reading.steps.firstIndex(of: largest), reading.steps.count > 1 {
            let tag = Tag(title: "+" + Format.milliseconds(added), detail: "added here", ink: route.ink(of: largest, in: reading))
            let size = tag.size
            let sides = layout.sides[index]
            // The connecting line starts at the figure (`Figure.knot`), or at the top face of a column
            // without a figure.
            let scale = layout.hasFigures ? layout.figureScale : 0
            let figure = largest.isTarget ? Figure.globe : .router
            let base = stage.point(
                CGPoint(x: (sides.start + sides.end) / 2, y: lid), atDepth: middleDepth(of: largest) - figure.middleDepth * scale
            )
            let knot = stage.point(
                CGPoint(x: base.x + figure.knot.x * scale, y: base.y - figure.knot.height * scale), atDepth: figure.knot.depth * scale
            )
            // If the columns are too close together, the label is at the top of the drawing, above all
            // figures.
            let bottom = layout.pitch >= size.width + 12 ? min(knot.y, base.y - figure.size.height * scale) - 10 : 0
            placed.append((largest.hopNumber, PlacedTag(
                tag: tag,
                origin: CGPoint(x: min(max(knot.x - size.width / 2, 2), width - size.width - 2), y: max(bottom - size.height, 3)),
                side: .bottom,
                knot: knot
            )))
        }
        if let index = reading.steps.lastIndex(where: { step in step.continuingMilliseconds != nil }),
           let level = reading.steps[index].continuingMilliseconds {
            let last = reading.steps[index]
            let lid = layout.scale.y(level)
            let height = layout.floorY - lid
            let knots = [lid + min(height / 3, 8), lid + height * 2 / 3].map { y in
                stage.point(CGPoint(x: layout.sides[index].end, y: y), atDepth: middleDepth(of: last))
            }
            var bottom = layout.floorY + 20
            if index + 1 < layout.sides.count {
                let question = stage.point(CGPoint(x: 0, y: layout.questionY - Self.bobHeight), atDepth: Self.depth / 2)
                bottom = question.y - Figure.question.size.height * layout.questionScale - 4
            }
            let column = TagColumn.places(
                of: zip(endTags, knots).map { tag, knot in (tag, knot) },
                x: layout.sides[index].end + Layout.tagsDistance,
                room: 2...bottom
            )
            placed += column.map { tag in (last.hopNumber, tag) }
        }
        return placed
    }
}
