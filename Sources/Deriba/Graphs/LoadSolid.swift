import SwiftUI

/// Draws the latency of each target as 3D columns in three rows: with an idle link at the front, while this
/// Mac received much data in the middle, and while it sent much data at the back.
///
/// The height of a column is its latency as a multiple of the idle latency of the target. All idle columns
/// are therefore equally tall, and a taller column behind them shows a higher latency under load. The coral
/// part at the top of a column is the packet loss.
///
/// A tortoise marks a column for which Deriba detected a higher latency. Falling packets mark a column for
/// which it detected only more packet loss.
struct SolidLoadDrawing: View {
    let load: LoadDrawing
    let groups: [Group]
    /// The animated part of the height of the load test group, from 0 to 1.
    let testGrown: Double

    fileprivate typealias Kind = LoadDrawing.Kind
    typealias Group = LoadDrawing.Group
    private var context: GraphContext { load.context }

    /// The positions of the columns for one size of the drawing.
    fileprivate struct Layout {
        static let rowPitch: CGFloat = 30
        static let blockDepth: CGFloat = 12
        static let plateHeight: CGFloat = 3
        /// The highest multiple on the value axis. A larger value exceeds the axis by at most one multiple.
        static let largestRatio = 8.0
        /// The depth of the back of the last row.
        static let rowsDepth = CGFloat(Kind.allCases.count - 1) * rowPitch + blockDepth
        /// How far the floor extends to the right of the last group.
        static let floorOverhang: CGFloat = 8
        /// The distance between the last column and the labels of the rows. It includes the overhang of the
        /// floor, the horizontal offset of the back edge of the floor and a gap of 14 points.
        static let tagsDistance = floorOverhang + Stage().shift(atDepth: rowsDepth + 4).width + 14
        /// The minimum distance in a narrow drawing, with a gap of 4 points. The groups move closer together
        /// only if this distance is not sufficient.
        static let closestTagsDistance = tagsDistance - 10
        /// The space before the first group.
        static let groupInset: CGFloat = 4

        let leading: CGFloat
        let floorY: CGFloat
        /// The highest multiple on the value axis of this drawing.
        let largest: Double
        /// The height of an idle column.
        let unit: CGFloat
        let blockWidth: CGFloat
        let pitch: CGFloat

        init(_ groups: [Group], in size: CGSize, tagsWidth: CGFloat) {
            floorY = size.height - 40
            leading = Ruler.gutter(forNumbersLike: "idle") + 10
            let ratios = groups.flatMap { group in Kind.allCases.compactMap(group.barRatio(of:)) }
            largest = min(max(ratios.max() ?? 1, 2), Self.largestRatio)
            // The 72 points leave space above the tallest column of the last row for its figure and two
            // labels.
            let rows = Stage().shift(atDepth: Self.rowsDepth)
            let tallest = min(max(ratios.max() ?? 1, 2), Self.largestRatio + 1)
            unit = max(floorY + rows.height - 72, 10) / tallest
            // The space to the right of the last group is for the floor, its back edge and the labels of the
            // rows.
            let fair = max(size.width - leading - tagsWidth - Self.floorOverhang - 8, 1) / CGFloat(max(groups.count, 1))
            blockWidth = min(max(fair - rows.width - 16, 8), 34)
            // The last group also needs space for the depth of its rows, and columns are at least 8 points
            // wide. If the labels of the rows would extend beyond the drawing, they first move closer to the
            // floor. Then the groups move closer together until the labels end 2 points before the right
            // side.
            let firstStart = leading + Self.groupInset
            let lastStart = size.width - 2 - tagsWidth - Self.closestTagsDistance - blockWidth
            pitch = groups.count > 1 ? min(fair, max((lastStart - firstStart) / CGFloat(groups.count - 1), 1)) : fair
        }

        func start(ofGroup index: Int) -> CGFloat {
            leading + pitch * CGFloat(index) + Self.groupInset
        }

        func height(ofRatio ratio: Double) -> CGFloat {
            max(min(ratio, Self.largestRatio + 1) * unit, 2)
        }

        var rulerX: CGFloat { leading - 18 }
        /// The scale of the figures on the columns.
        var figureScale: CGFloat { min(blockWidth / 26, 1) }
        /// Figures are omitted if the columns are too narrow.
        var hasFigures: Bool { figureScale >= 0.6 }
    }

    var body: some View {
        let rowTags = Kind.allCases.map { kind in Tag(title: kind.title.lowercased(), ink: load.ink(of: kind)) }
        let tagsWidth = rowTags.map(\.size.width).max() ?? 0
        return PiecePlot(
            pieces: { size in
                let layout = Layout(groups, in: size, tagsWidth: tagsWidth)
                let rows = Stage().shift(atDepth: Layout.rowsDepth)
                let tags = tags(of: groups, rowTags: rowTags, layout: layout, width: size.width, stage: Stage())
                return groups.enumerated().map { index, group in
                    let tallest = Kind.allCases.compactMap(group.barRatio(of:)).max() ?? 1
                    let top = max(layout.floorY + rows.height - layout.height(ofRatio: tallest) - 16, 0)
                    return Piece(
                        id: group.id,
                        area: CGRect(
                            x: layout.start(ofGroup: index) - 4, y: top,
                            width: layout.blockWidth + rows.width + 8, height: layout.floorY + 38 - top
                        ),
                        reading: load.reading(of: group),
                        labels: tags.filter { tag in tag.groupIndex == index }.map(\.placed.area)
                    )
                }
            },
            // The label with the reading can have two notes and may extend above the drawing. The Traffic
            // graph is above this one and leaves enough space.
            headroom: .infinity,
            context: context,
            marks: { graphics, size, reached, act in
                draw(
                    groups, rowTags: rowTags, layout: Layout(groups, in: size, tagsWidth: tagsWidth), width: size.width,
                    testGrown: testGrown, reached: reached, act: act, in: &graphics
                )
            }
        )
    }

    private func draw(
        _ groups: [Group],
        rowTags: [Tag],
        layout: Layout,
        width: CGFloat,
        testGrown: Double,
        reached: String?,
        act: (String) -> Double?,
        in graphics: inout GraphicsContext
    ) {
        let inks = context.inks
        let stage = Stage(pop: context.clock.entrance(ofPart: 0))
        graphics.floor(
            from: layout.leading - 6,
            to: layout.start(ofGroup: groups.count - 1) + layout.blockWidth + Layout.floorOverhang,
            y: layout.floorY,
            depth: -4...(Layout.rowsDepth + 4), thickness: 4, inks: inks, stage: stage
        )
        let notches = LoadDrawing.notches(upTo: layout.largest, unit: layout.unit, floorY: layout.floorY)
        graphics.ruler(
            notches, endingAt: layout.rulerX, from: notches.map(\.y).min() ?? 0, to: layout.floorY, inks: inks, stage: stage
        )
        // Draw the rows from the back to the front, so that the front rows cover the others.
        for kind in Kind.allCases.reversed() {
            for (index, group) in groups.enumerated() {
                // The groups rise from left to right, and the rows of a group from front to back (`Clay`).
                let part = 0.7 * Double(index) / Double(max(groups.count - 1, 1)) + 0.075 * Double(kind.rawValue)
                let grown = context.clock.entrance(ofPart: part) * (group.id == LoadDrawing.testID ? testGrown : 1)
                guard grown > 0 else {
                    continue
                }
                let start = layout.start(ofGroup: index)
                let edgeWidth = inks.edgeWidth * (group.id == reached ? 2 : 1)
                guard let ratio = group.barRatio(of: kind) else {
                    // This kind was not measured, so draw a flat plate.
                    graphics.block(
                        CGRect(x: start, y: layout.floorY - Layout.plateHeight, width: layout.blockWidth, height: Layout.plateHeight),
                        depth: kind.depth, ink: inks.slate.quiet, stage: stage, edgeWidth: edgeWidth
                    )
                    continue
                }
                let height = max(layout.height(ofRatio: ratio) * grown, 2)
                let loss = group.answers[kind.rawValue].lossPercent ?? 0
                let lost = loss >= PingStatistics.smallestLossPercent ? min(max(height * loss / 100, 3), height) : 0
                if height > lost {
                    graphics.block(
                        CGRect(x: start, y: layout.floorY - height + lost, width: layout.blockWidth, height: height - lost),
                        depth: kind.depth, ink: load.ink(of: kind), stage: stage, edgeWidth: edgeWidth
                    )
                }
                if lost > 0 {
                    graphics.block(
                        CGRect(x: start, y: layout.floorY - height, width: layout.blockWidth, height: lost),
                        depth: kind.depth, ink: inks.coral, stage: stage, edgeWidth: edgeWidth
                    )
                }
                if let effect = group.effect(of: kind), layout.hasFigures {
                    // The tortoise is on the top face, and the packets fall above it. The figure is animated
                    // when new measurements arrive and while the pointer is over its group.
                    let scale = layout.figureScale
                    let lift: CGFloat = effect.figure == .bricks ? 4 : 0
                    let base = stage.point(
                        CGPoint(x: start + layout.blockWidth / 2 + 2 * scale, y: layout.floorY - height - lift),
                        atDepth: kind.middleDepth - 2.5 * scale
                    )
                    graphics.figure(
                        effect.figure, on: base, scale: scale, ink: lost > 0 ? inks.coral : load.ink(of: kind), inks: inks, stage: stage,
                        grown: grown, act: act(group.id)
                    )
                }
            }
        }
        // The name and the idle latency of each group are below the floor. If a name is wider than its group,
        // the names alternate between two lines. The latencies are then shown only in the label with the
        // reading. Names are truncated only if they do not fit into two lines either.
        let room = layout.pitch - 6
        let namesFit = groups.allSatisfy { group in GraphText.width(of: group.name, weight: .semibold) <= room }
        let measures = groups.map { group in group.idleMilliseconds.map { idle in "idle \(Format.milliseconds(idle))" } }
        let measuresFit = namesFit && measures.allSatisfy { measure in GraphText.width(of: measure ?? "") <= room }
        // The largest x-coordinate for the end of the next name in each line. The names are placed from right
        // to left.
        var ends = [width - 2, width - 2]
        let nameWidths = groups.map { group in GraphText.width(of: group.name, weight: .semibold).rounded(.up) + 1 }
        let rowsFit = [0, 1].allSatisfy { row in
            nameWidths.indices.filter { index in index % 2 == row }.map { index in nameWidths[index] + 6 }.reduce(0, +) <= layout.start(ofGroup: groups.count - 1)
        }
        for (index, group) in groups.enumerated().reversed() {
            let middle = layout.start(ofGroup: index) + layout.blockWidth / 2
            let row = namesFit ? 0 : index % 2
            let nameWidth = rowsFit ? nameWidths[index] : min(nameWidths[index], 2 * layout.pitch - 6)
            let x = max(min(middle - nameWidth / 2, ends[row] - nameWidth), 0)
            graphics.label(
                group.name, at: CGPoint(x: x, y: layout.floorY + (row == 0 ? 9 : 23)), anchor: .topLeading,
                color: inks.label, weight: .semibold, width: min(nameWidth, ends[row] - x)
            )
            ends[row] = x - 6
            if measuresFit, let measure = measures[index] {
                graphics.label(measure, at: CGPoint(x: middle, y: layout.floorY + 23), anchor: .top, color: inks.lagoon.line)
            }
        }
        if context.clock.entranceHasEnded {
            // Draw later labels first. If a label is above an earlier one, its connecting line then passes
            // behind the earlier label and not across its text.
            for tag in tags(of: groups, rowTags: rowTags, layout: layout, width: width, stage: stage).reversed() {
                graphics.tag(tag.placed, inks: inks)
            }
        }
    }

    /// The positions of the labels, each with the index of its group.
    ///
    /// Each row has a label with its name to the right of the last group. A column for which Deriba detected
    /// a higher latency or more packet loss also has a label with the numbers above its group.
    private func tags(
        of groups: [Group],
        rowTags: [Tag],
        layout: Layout,
        width: CGFloat,
        stage: Stage
    ) -> [(groupIndex: Int, placed: PlacedTag)] {
        guard let last = groups.indices.last else {
            return []
        }
        // The connecting line of a row starts at the middle of the right face of its last column.
        let lastEnd = layout.start(ofGroup: last) + layout.blockWidth
        let knots = Kind.allCases.map { kind in
            let height = groups[last].barRatio(of: kind).map(layout.height(ofRatio:)) ?? Layout.plateHeight
            return stage.point(CGPoint(x: lastEnd, y: layout.floorY - height / 2), atDepth: kind.middleDepth)
        }
        // In a narrow drawing, the labels are closer to the floor (`Layout.closestTagsDistance`). If the
        // drawing is still too narrow, the labels cover the back of the floor and their connecting lines are
        // curved (`TagColumn`).
        let tagsWidth = rowTags.map(\.size.width).max() ?? 0
        let column = TagColumn.places(
            of: zip(rowTags, knots).map { tag, knot in (tag, knot) },
            x: min(lastEnd + Layout.tagsDistance, width - tagsWidth - 2),
            room: 2...(layout.floorY + 36)
        )
        var tags = column.map { placed in (groupIndex: last, placed: placed) }

        for (index, group) in groups.enumerated() {
            // The labels of a group are above its tallest column under load.
            let lids = [Kind.receiving, .sending].compactMap { kind in
                group.barRatio(of: kind).map { ratio in
                    layout.floorY - layout.height(ofRatio: ratio) + stage.shift(atDepth: kind.depth.upperBound).height
                }
            }
            let bottom = (lids.min() ?? layout.floorY) - (layout.hasFigures ? 14 * layout.figureScale : 0) - 8
            for kind in [Kind.receiving, .sending] {
                guard let effect = group.effect(of: kind), let ratio = group.barRatio(of: kind) else {
                    continue
                }
                let tag = Tag(title: effect.text, ink: load.ink(of: kind))
                let size = tag.size
                // The connecting line starts at the left end of the top face, next to the figure. The label
                // of the middle row extends to the left of its line, and the label of the last row to the
                // right.
                let knot = stage.point(
                    CGPoint(x: layout.start(ofGroup: index) + 3, y: layout.floorY - layout.height(ofRatio: ratio)),
                    atDepth: kind.middleDepth
                )
                let x = kind == .receiving ? knot.x + 8 - size.width : knot.x - 8
                var area = CGRect(
                    origin: CGPoint(x: min(max(x, 2), width - size.width - 2), y: bottom - size.height),
                    size: size
                )
                // Move the label up while it overlaps another one. If there is no space left, omit it. The
                // label with the reading of the group also shows these numbers.
                while tags.contains(where: { other in other.placed.area.insetBy(dx: -3, dy: -3).intersects(area) }) {
                    area.origin.y -= size.height + 3
                }
                if area.minY >= 2 {
                    tags.append((index, PlacedTag(tag: tag, origin: area.origin, side: .bottom, knot: knot)))
                }
            }
        }
        return tags
    }
}

private extension LoadDrawing.Kind {
    var depth: ClosedRange<CGFloat> {
        let start = CGFloat(rawValue) * SolidLoadDrawing.Layout.rowPitch
        return start...(start + SolidLoadDrawing.Layout.blockDepth)
    }

    var middleDepth: CGFloat { depth.lowerBound + SolidLoadDrawing.Layout.blockDepth / 2 }
}
