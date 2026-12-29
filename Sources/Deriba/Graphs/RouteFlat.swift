import SwiftUI

/// Draws the route as flat bars, one for each hop from the router to the target.
///
/// The height of a bar is the latency at its hop that continues to the end of the route (`RouteReading`). The
/// upper part in the full color is the latency that this hop adds, and the darker part below it is the
/// latency of the previous hops. From the first hop whose packet loss continues, the bars are peach. A
/// narrower gray bar on top is the additional latency of the router's own replies, which does not continue. A
/// question mark is a hop or a target that did not respond.
struct FlatRouteDrawing: View {
    let route: RouteDrawing

    private var document: HopsDocument { route.document }
    private var selection: Hop.ID? { route.selection }
    private var context: GraphContext { route.context }

    /// The positions of the bars for one size of the drawing.
    private struct Layout {
        /// The distance between the last bar and the labels for the end of the route.
        static let tagsDistance: CGFloat = 26
        /// The space above the tallest bar for a label with a connecting line.
        static let headroom: CGFloat = 56

        let leading: CGFloat
        let floorY: CGFloat
        let scale: ValueScale
        let pitch: CGFloat
        /// The left and right side of each bar.
        let sides: [(start: CGFloat, end: CGFloat)]

        init(_ steps: [RouteReading.Step], in size: CGSize, ceiling: Double, tagsWidth: CGFloat, isTile: Bool) {
            floorY = size.height - 24
            scale = ValueScale(lower: 0, upper: ceiling, top: isTile ? 2 : Self.headroom, bottom: floorY)
            leading = isTile ? 1 : Ruler.gutter(forNumbersLike: Format.axis(ceiling) + " ms")
            let trailing = isTile ? 1 : Self.tagsDistance + tagsWidth + 2
            let pitch = max(size.width - leading - trailing, 1) / CGFloat(max(steps.count, 1))
            let width = min(max(pitch * 0.76, 6), 72)
            let leading = leading
            sides = steps.indices.map { index in
                let start = leading + pitch * CGFloat(index) + (pitch - width) / 2
                return (start, start + width)
            }
            self.pitch = pitch
        }

        var rulerX: CGFloat { leading - Ruler.stageDistance }

        /// The y-coordinate of the top of a bar, including the bar for the router's own replies. Nil if the
        /// hop did not respond.
        func topY(of step: RouteReading.Step) -> CGFloat? {
            step.continuingMilliseconds.map { level in scale.y(level + max(step.ownExcessMilliseconds ?? 0, 0)) }
        }
    }

    var body: some View {
        let reading = RouteReading(document)
        let ceiling = route.liveCeiling ?? reading.ceiling
        let endTags = route.endTags(of: reading)
        // The labels of a live graph change every second. Reserving the width of the widest one keeps the
        // bars in place.
        let widestLiveTag = context.isLive ? Tag.width(title: "\(Format.percent(100)) lost", detail: "from the target") : 0
        let tagsWidth = max(endTags.map(\.size.width).max() ?? 0, widestLiveTag)
        // Measured here, because `draw` runs in every frame of an animation.
        let numberWidths = RouteDrawing.numberWidths(of: reading.steps.map(\.hopNumber))
        PiecePlot(
            pieces: { size in
                let layout = layout(of: reading, in: size, ceiling: ceiling, tagsWidth: tagsWidth)
                let tags = tags(of: reading, endTags: endTags, layout: layout, width: size.width)
                return zip(reading.steps, layout.sides).map { step, sides in
                    // The area includes the hop number below the bar.
                    let top = (layout.topY(of: step) ?? layout.floorY - 24) - 4
                    return Piece(
                        id: step.hopNumber,
                        area: CGRect(x: sides.start - 3, y: top, width: sides.end - sides.start + 6, height: layout.floorY + 22 - top),
                        reading: route.reading(of: step),
                        isSelected: step.hopNumber == selection,
                        labels: tags.filter { tag in tag.hopNumber == step.hopNumber }.map(\.placed.area)
                    )
                }
            },
            activate: { hopNumber in route.selection = hopNumber },
            restReading: restReading(of: reading),
            context: context,
            marks: { graphics, size, reached, _ in
                draw(
                    reading, endTags: endTags, numberWidths: numberWidths,
                    layout: layout(of: reading, in: size, ceiling: ceiling, tagsWidth: tagsWidth), width: size.width,
                    reached: reached, in: &graphics
                )
            }
        )
    }

    private func layout(of reading: RouteReading, in size: CGSize, ceiling: Double, tagsWidth: CGFloat) -> Layout {
        Layout(reading.steps, in: size, ceiling: ceiling, tagsWidth: tagsWidth, isTile: context.style.isTile)
    }

    /// A summary of the whole route, which a tile shows while the pointer is not on a bar.
    private func restReading(of reading: RouteReading) -> GraphReading {
        var whole = GraphReading(title: "Route")
        if let last = reading.steps.last(where: { step in step.continuingMilliseconds != nil }) {
            whole.add(last.isTarget ? "To the target" : "To hop \(last.hopNumber)", Format.milliseconds(last.continuingMilliseconds))
        }
        if let largest = reading.largestStep {
            whole.add(largest.isTarget ? "Added at the target" : "Added at hop \(largest.hopNumber)", "+" + Format.milliseconds(largest.addedMilliseconds), swatch: route.ink(of: largest, in: reading).body)
        }
        let loss = document.target.statistics.lossPercent
        whole.add("Lost", loss.map { loss in loss > 0 ? Format.percent(loss) : "None" } ?? Format.unknown)
        return whole
    }

    private func draw(
        _ reading: RouteReading,
        endTags: [Tag],
        numberWidths: [CGFloat],
        layout: Layout,
        width: CGFloat,
        reached: Hop.ID?,
        in graphics: inout GraphicsContext
    ) {
        let inks = context.inks
        let flat = Stage(pop: 0)
        let steps = reading.steps
        guard let firstSides = layout.sides.first, let lastSides = layout.sides.last else {
            return
        }
        graphics.floor(
            from: firstSides.start - 4, to: lastSides.end + 4, y: layout.floorY, depth: 0...0, thickness: 2, inks: inks, stage: flat
        )
        if !context.style.isTile {
            let upper = layout.scale.upper
            graphics.ruler(
                [
                    (layout.scale.y(0), "0"),
                    (layout.scale.y(upper / 2), Format.axis(upper / 2)),
                    (layout.scale.y(upper), Format.axis(upper) + " ms"),
                ],
                endingAt: layout.rulerX, from: layout.scale.top, to: layout.floorY, inks: inks, stage: flat
            )
            graphics.rulerWord("hop", atY: layout.floorY + 14, endingAt: layout.rulerX, color: inks.label)
        }
        // The hop numbers are below the floor. If they do not all fit, the first hop, the target, the hop
        // under the pointer, the selected hop and the hop that adds the most latency have priority.
        let numbered = RouteDrawing.numberedHops(
            steps.map(\.hopNumber),
            middles: layout.sides.map { sides in (sides.start + sides.end) / 2 },
            widths: numberWidths,
            pitch: layout.pitch,
            favored: [steps.first?.hopNumber, steps.last?.hopNumber, reached, selection, reading.largestStep?.hopNumber]
                .compactMap { hopNumber in hopNumber }
        )

        var levelBefore = layout.floorY
        for (index, step) in steps.enumerated() {
            // The bars rise in the order of the route (`Clay`).
            let grown = context.clock.entrance(ofPart: 0.7 * Double(index) / Double(max(steps.count - 1, 1)))
            let sides = layout.sides[index]
            let middle = (sides.start + sides.end) / 2
            let isMarked = step.hopNumber == reached || step.hopNumber == selection
            func bar(from bottom: CGFloat, to top: CGFloat, inset: CGFloat = 0, ink: Ink) {
                graphics.block(
                    CGRect(x: sides.start + inset, y: top, width: sides.end - sides.start - 2 * inset, height: bottom - top),
                    depth: 0...0, ink: ink, stage: flat, edgeWidth: inks.edgeWidth * (isMarked ? 2 : 1)
                )
            }
            if grown > 0, let level = step.continuingMilliseconds {
                let ink = route.ink(of: step, in: reading)
                func risen(_ y: CGFloat) -> CGFloat {
                    layout.floorY - (layout.floorY - y) * grown
                }
                let top = risen(layout.scale.y(level))
                let before = min(risen(levelBefore), layout.floorY)
                // The lower part is the latency of the previous hops, and the upper part is the latency that
                // this hop adds.
                if before < layout.floorY - 0.5 {
                    bar(from: layout.floorY, to: max(before, top), ink: ink.deepened)
                }
                if top < before - 0.5 {
                    bar(from: before, to: top, ink: ink)
                }
                let excessTop = risen(layout.topY(of: step) ?? layout.scale.y(level))
                if top - excessTop >= 2 {
                    bar(from: top, to: excessTop, inset: (sides.end - sides.start) / 5, ink: inks.slate)
                }
                levelBefore = layout.scale.y(level)
            } else if grown > 0 {
                graphics.label(
                    "?", at: CGPoint(x: middle, y: layout.floorY - 11), anchor: .center, color: inks.slate.line, weight: .bold, isLarge: true
                )
            }
            if numbered.contains(step.hopNumber) {
                graphics.label(
                    document.numberText(ofHop: step.hopNumber),
                    at: CGPoint(x: middle, y: layout.floorY + 7),
                    anchor: .top,
                    color: inks.label,
                    weight: .semibold
                )
            }
        }
        if context.clock.entranceHasEnded {
            for tag in tags(of: reading, endTags: endTags, layout: layout, width: width) {
                graphics.tag(tag.placed, inks: inks)
            }
        }
    }

    /// The positions of the labels, each with the number of its hop.
    ///
    /// The label of the hop that adds the most latency is above the bar of this hop. A route with one hop
    /// does not have this label. The labels for the end of the route are to the right of the last hop that
    /// responded. If question marks follow this hop, the labels are above them.
    private func tags(
        of reading: RouteReading, endTags: [Tag], layout: Layout, width: CGFloat
    ) -> [(hopNumber: Int, placed: PlacedTag)] {
        guard !context.style.isTile else {
            return []
        }
        var placed: [(hopNumber: Int, placed: PlacedTag)] = []
        if let index = reading.steps.lastIndex(where: { step in step.continuingMilliseconds != nil }),
           let level = reading.steps[index].continuingMilliseconds {
            let top = layout.scale.y(level)
            let height = layout.floorY - top
            let knots = [top + min(height / 3, 8), top + height * 2 / 3].map { y in CGPoint(x: layout.sides[index].end, y: y) }
            let column = TagColumn.places(
                of: zip(endTags, knots).map { tag, knot in (tag, knot) },
                x: layout.sides[index].end + Layout.tagsDistance,
                room: 2...(index + 1 < layout.sides.count ? layout.floorY - 24 : layout.floorY + 20)
            )
            placed += column.map { tag in (reading.steps[index].hopNumber, tag) }
        }
        if let largest = reading.largestStep, let added = largest.addedMilliseconds, let top = layout.topY(of: largest),
           let index = reading.steps.firstIndex(of: largest), reading.steps.count > 1 {
            let tag = Tag(title: "+" + Format.milliseconds(added), detail: "added here", ink: route.ink(of: largest, in: reading))
            let size = tag.size
            let knot = CGPoint(x: (layout.sides[index].start + layout.sides[index].end) / 2, y: top)
            var area = CGRect(origin: CGPoint(x: min(max(knot.x - size.width / 2, 2), width - size.width - 2), y: 0), size: size)
            // The label must also be above the adjacent bars if it is wider than its own bar.
            let below = zip(reading.steps, layout.sides)
                .filter { _, sides in sides.end > area.minX - 4 && sides.start < area.maxX + 4 }
                .compactMap { step, _ in layout.topY(of: step) }
            area.origin.y = max((below.min() ?? top) - 12 - size.height, 3)
            // Move the label to the left if it overlaps a label for the end of the route.
            if let end = placed.map(\.placed.area).filter({ other in other.insetBy(dx: -4, dy: -4).intersects(area) }).map(\.minX).min() {
                area.origin.x = max(min(area.minX, end - 6 - size.width), 2)
            }
            placed.append((largest.hopNumber, PlacedTag(tag: tag, origin: area.origin, side: .bottom, knot: knot)))
        }
        return placed
    }
}
