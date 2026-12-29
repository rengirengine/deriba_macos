import SwiftUI

/// The 2D drawing of the targets as groups of three bars: the latency while the link was idle, while this Mac
/// received much data, and while it sent much data.
///
/// The height of a bar is its latency as a multiple of the idle latency of its target. All idle bars
/// therefore have the same height, and a taller bar means that the target responded more slowly under load.
/// The coral part at the top of a bar represents the packet loss.
struct FlatLoadDrawing: View {
    let load: LoadDrawing
    let groups: [Group]
    /// How much of the load test group is displayed, from 0 to 1, while its bars rise.
    let testGrown: Double

    fileprivate typealias Kind = LoadDrawing.Kind
    typealias Group = LoadDrawing.Group
    private var context: GraphContext { load.context }

    /// The positions of the bars for one size of the drawing.
    private struct Layout {
        /// The height of a bar without measurements.
        static let plateHeight: CGFloat = 2
        /// The largest multiple that a bar can show. Taller bars are cut off there.
        static let largestRatio = 8.0
        /// The distance between two bars of a group, and between two groups.
        static let barGap: CGFloat = 3
        static let groupGap: CGFloat = 22
        /// The space above the tallest bar, which is sufficient for two tags.
        static let headroom: CGFloat = 60

        let leading: CGFloat
        let floorY: CGFloat
        /// The upper end of the scale, as a multiple of the idle latency.
        let largest: Double
        /// The height of an idle bar.
        let unit: CGFloat
        let barWidth: CGFloat
        let pitch: CGFloat

        init(_ groups: [Group], in size: CGSize, isTile: Bool) {
            floorY = size.height - (isTile ? 20 : 54)
            leading = isTile ? 1 : Ruler.gutter(forNumbersLike: "idle") + 4
            let ratios = groups.flatMap { group in Kind.allCases.compactMap(group.barRatio(of:)) }
            largest = min(max(ratios.max() ?? 1, 2), Self.largestRatio)
            unit = max(floorY - (isTile ? 2 : Self.headroom), 10) / largest
            pitch = min(max(size.width - leading - 2, 1) / CGFloat(max(groups.count, 1)), 240)
            let kindCount = CGFloat(Kind.allCases.count)
            barWidth = min(max((pitch - Self.groupGap - Self.barGap * (kindCount - 1)) / kindCount, 4), 64)
        }

        var groupWidth: CGFloat { barWidth * CGFloat(Kind.allCases.count) + Self.barGap * CGFloat(Kind.allCases.count - 1) }

        func start(ofGroup index: Int) -> CGFloat {
            leading + pitch * CGFloat(index) + 4
        }

        func start(of kind: Kind, inGroup index: Int) -> CGFloat {
            start(ofGroup: index) + (barWidth + Self.barGap) * CGFloat(kind.rawValue)
        }

        func height(ofRatio ratio: Double) -> CGFloat {
            max(min(ratio, Self.largestRatio) * unit, 2)
        }

        var rulerX: CGFloat { leading - Ruler.stageDistance }
    }

    var body: some View {
        let isTile = context.style.isTile
        return PiecePlot(
            pieces: { size in
                let layout = Layout(groups, in: size, isTile: isTile)
                let tags = tags(of: groups, layout: layout, width: size.width)
                return groups.enumerated().map { index, group in
                    let tallest = Kind.allCases.compactMap(group.barRatio(of:)).max() ?? 1
                    let top = max(layout.floorY - layout.height(ofRatio: tallest) - 4, 0)
                    return Piece(
                        id: group.id,
                        area: CGRect(
                            x: layout.start(ofGroup: index) - 4, y: top,
                            width: layout.groupWidth + 8, height: size.height - top
                        ),
                        reading: load.reading(of: group),
                        labels: tags.filter { tag in tag.groupIndex == index }.map(\.placed.area)
                    )
                }
            },
            // The chip can contain two notes, so its height is not limited. It can cover the Traffic graph
            // above this one.
            headroom: .infinity,
            restReading: groups.first.map(load.reading),
            context: context,
            marks: { graphics, size, reached, _ in
                draw(
                    groups, layout: Layout(groups, in: size, isTile: isTile), width: size.width,
                    testGrown: testGrown, reached: reached, in: &graphics
                )
            }
        )
    }

    private func draw(
        _ groups: [Group],
        layout: Layout,
        width: CGFloat,
        testGrown: Double,
        reached: String?,
        in graphics: inout GraphicsContext
    ) {
        let inks = context.inks
        let flat = Stage(pop: 0)
        // While the pointer is not on a tile, its readout displays the numbers of the first group.
        let marked = reached ?? (context.style.isTile ? groups.first?.id : nil)
        graphics.floor(
            from: layout.leading, to: layout.start(ofGroup: groups.count - 1) + layout.groupWidth + 4,
            y: layout.floorY, depth: 0...0, thickness: 2, inks: inks, stage: flat
        )
        if !context.style.isTile {
            let notches = LoadDrawing.notches(upTo: layout.largest, unit: layout.unit, floorY: layout.floorY)
            graphics.ruler(
                notches, endingAt: layout.rulerX, from: notches.map(\.y).min() ?? 0, to: layout.floorY, inks: inks, stage: flat
            )
        }
        for (index, group) in groups.enumerated() {
            for kind in Kind.allCases {
                // The groups rise one after another from left to right, and so do the bars of a group
                // (`Clay`).
                let part = 0.7 * Double(index) / Double(max(groups.count - 1, 1)) + 0.075 * Double(kind.rawValue)
                let grown = context.clock.entrance(ofPart: part) * (group.id == LoadDrawing.testID ? testGrown : 1)
                guard grown > 0 else {
                    continue
                }
                let start = layout.start(of: kind, inGroup: index)
                let edgeWidth = inks.edgeWidth * (group.id == marked ? 2 : 1)
                func bar(from bottom: CGFloat, height: CGFloat, ink: Ink) {
                    graphics.block(
                        CGRect(x: start, y: layout.floorY - bottom - height, width: layout.barWidth, height: height),
                        depth: 0...0, ink: ink, stage: flat, edgeWidth: edgeWidth
                    )
                }
                guard let ratio = group.barRatio(of: kind) else {
                    // Not measured.
                    bar(from: 0, height: Layout.plateHeight, ink: inks.slate)
                    continue
                }
                let height = max(layout.height(ofRatio: ratio) * grown, 2)
                let loss = group.answers[kind.rawValue].lossPercent ?? 0
                let lost = loss >= PingStatistics.smallestLossPercent ? min(max(height * loss / 100, 3), height) : 0
                if height > lost {
                    bar(from: 0, height: height - lost, ink: load.ink(of: kind))
                }
                if lost > 0 {
                    bar(from: height - lost, height: lost, ink: inks.coral)
                }
            }
        }
        guard !context.style.isTile else {
            // If the names do not fit, only the group whose numbers are displayed has a name.
            let widths = groups.map { group in GraphText.width(of: group.name, weight: .semibold) }
            let namesFit = widths.allSatisfy { width in width <= layout.pitch - 6 }
            for (index, group) in groups.enumerated() where namesFit || group.id == marked {
                graphics.label(
                    group.name, at: CGPoint(x: max(min(layout.start(ofGroup: index), width - widths[index] - 1), 0), y: layout.floorY + 5),
                    anchor: .topLeading, color: inks.label, weight: group.id == marked ? .semibold : .regular
                )
            }
            return
        }
        drawNames(of: groups, layout: layout, width: width, in: &graphics)
        if context.clock.entranceHasEnded {
            // Reverse order, so that the connecting line of a later tag is behind an earlier tag and does not
            // cross its text.
            for tag in tags(of: groups, layout: layout, width: width).reversed() {
                graphics.tag(tag.placed, inks: inks)
            }
        }
    }

    /// Draws the texts below the bars. Each bar has its kind of traffic, as a word or as a sign if the words
    /// do not fit. Each group has its name and its idle latency. If the names are wider than the groups, they
    /// alternate between two rows, and the idle latencies are omitted.
    private func drawNames(of groups: [Group], layout: Layout, width: CGFloat, in graphics: inout GraphicsContext) {
        let inks = context.inks
        func fits(_ texts: [String], _ width: CGFloat, weight: NSFont.Weight = .regular) -> Bool {
            texts.allSatisfy { text in GraphText.width(of: text, weight: weight) <= width }
        }
        let words = [Kind.allCases.map { kind in kind.title.lowercased() }, Kind.allCases.map(\.sign)]
            .first { words in fits(words, layout.barWidth + Layout.barGap) }
        let room = layout.pitch - 6
        let namesFit = fits(groups.map(\.name), room, weight: .semibold)
        let measures = groups.map { group in group.idleMilliseconds.map { idle in "idle \(Format.milliseconds(idle))" } ?? "" }
        let measuresFit = namesFit && fits(measures, room)
        // The right limit of the next name in each row. The names are placed from right to left, and a name
        // that does not fit moves to the left.
        var ends = [width - 2, width - 2]
        for (index, group) in groups.enumerated().reversed() {
            if let words {
                for kind in Kind.allCases {
                    graphics.label(
                        words[kind.rawValue],
                        at: CGPoint(x: layout.start(of: kind, inGroup: index) + layout.barWidth / 2, y: layout.floorY + 5), anchor: .top,
                        color: load.ink(of: kind).line
                    )
                }
            }
            let start = layout.start(ofGroup: index)
            let row = namesFit ? 0 : index % 2
            let nameWidth = min(GraphText.width(of: group.name, weight: .semibold).rounded(.up) + 1, 2 * layout.pitch - 6)
            let x = max(min(start, ends[row] - nameWidth), start - layout.pitch, 0)
            graphics.label(
                group.name, at: CGPoint(x: x, y: layout.floorY + (row == 0 ? 21 : 36)), anchor: .topLeading,
                color: inks.label, weight: .semibold, width: min(nameWidth, ends[row] - x)
            )
            ends[row] = x - 6
            if measuresFit {
                graphics.label(measures[index], at: CGPoint(x: start, y: layout.floorY + 36), anchor: .topLeading, color: inks.lagoon.line)
            }
        }
    }

    /// The positions of the tags with the indexes of their groups. A bar has a tag with its numbers if Deriba
    /// found a higher latency or more packet loss under load.
    private func tags(of groups: [Group], layout: Layout, width: CGFloat) -> [(groupIndex: Int, placed: PlacedTag)] {
        guard !context.style.isTile else {
            return []
        }
        var tags: [(groupIndex: Int, placed: PlacedTag)] = []
        for (index, group) in groups.enumerated() {
            let tallest = [Kind.receiving, .sending].compactMap(group.barRatio(of:)).max() ?? 1
            let bottom = layout.floorY - layout.height(ofRatio: tallest) - 10
            for kind in [Kind.receiving, .sending] {
                guard let effect = group.effect(of: kind), let ratio = group.barRatio(of: kind) else {
                    continue
                }
                let tag = Tag(title: effect.text, ink: load.ink(of: kind))
                let size = tag.size
                let knot = CGPoint(
                    x: layout.start(of: kind, inGroup: index) + layout.barWidth / 2, y: layout.floorY - layout.height(ofRatio: ratio)
                )
                // The tag of the middle bar extends to the left, and the tag of the right bar extends to the
                // right.
                let x = kind == .receiving ? knot.x + 8 - size.width : knot.x - 8
                var area = CGRect(origin: CGPoint(x: min(max(x, 2), width - size.width - 2), y: bottom - size.height), size: size)
                // A tag moves up until it does not overlap another one. If it then exceeds the top of the
                // drawing, it is omitted, and only the chip of the group displays its numbers.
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
