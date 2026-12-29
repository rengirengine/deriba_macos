import SwiftUI

// The text, tags, rulers and scales of the graphs. The solids are in Stage.swift.
//
// The text of a graph is never gray. It has the label color or the `line` color of an ink.

enum GraphText {
    /// For scales, names below solids and the second line of a tag.
    static let small = Font.subheadline
    /// For the first line of a tag.
    static let strong = Font.body.weight(.semibold)

    /// The width of a text in one of the two sizes. It is available before drawing, for the placement of tags
    /// and chips.
    static func width(of text: String, isStrong: Bool = false, weight: NSFont.Weight = .regular) -> CGFloat {
        width(of: text, style: isStrong ? .body : .subheadline, weight: isStrong ? .semibold : weight)
    }

    static func width(of text: String, style: NSFont.TextStyle, weight: NSFont.Weight) -> CGFloat {
        let key = "\(style.rawValue) \(weight.rawValue) \(text)" as NSString
        if let known = widths.object(forKey: key) {
            return CGFloat(known.doubleValue)
        }
        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.preferredFont(forTextStyle: style).pointSize, weight: weight)
        let width = NSAttributedString(string: text, attributes: [.font: font]).size().width
        widths.setObject(NSNumber(value: Double(width)), forKey: key)
        return width
    }

    /// The widths that were already measured. Measuring a text is slow, and the chip of the vertical marker
    /// needs the widths for each move of the pointer. `NSCache` is thread-safe.
    nonisolated(unsafe) private static let widths: NSCache<NSString, NSNumber> = {
        let widths = NSCache<NSString, NSNumber>()
        widths.countLimit = 2_000
        return widths
    }()
}

/// A small label with a number or a name, connected by a line to the solid that it describes. In the code,
/// this line is called the string, and its end at the solid is called the knot.
///
/// The first line of the text has the label color. The second line explains the first and has the color of
/// the solid, as does the connecting line. The tags therefore replace a legend.
struct Tag {
    /// The side of a tag at which its connecting line ends.
    enum Side {
        case leading, top, bottom
    }

    let title: String
    var detail: String?
    let ink: Ink
    /// Both texts share one line, for tags in a column.
    var isInline = false

    static let height: (one: CGFloat, two: CGFloat) = (22, 35)
    private static let padding: CGFloat = 7

    var size: CGSize {
        CGSize(
            width: Self.width(title: title, detail: detail, isInline: isInline),
            height: detail == nil || isInline ? Self.height.one : Self.height.two
        )
    }

    /// The width of a tag with these texts. A graph reserves it for a tag whose text changes, so that the
    /// layout remains constant.
    static func width(title: String, detail: String?, isInline: Bool = false) -> CGFloat {
        let title = GraphText.width(of: title, isStrong: true)
        let detail = detail.map { detail in GraphText.width(of: detail) } ?? 0
        let text = isInline ? title + (detail > 0 ? detail + 5 : 0) : max(title, detail)
        return text.rounded(.up) + 2 * padding
    }

    /// The point of a tag at which its connecting line ends. At the top and the bottom of a tag, the line is
    /// vertical if the tag is wide enough.
    func hole(of plate: CGRect, on side: Side, towards knot: CGPoint) -> CGPoint {
        let x = min(max(knot.x, plate.minX + 8), plate.maxX - 8)
        return switch side {
        case .leading: CGPoint(x: plate.minX, y: plate.midY)
        case .top: CGPoint(x: x, y: plate.minY)
        case .bottom: CGPoint(x: x, y: plate.maxY)
        }
    }

    fileprivate var textStart: CGFloat { Self.padding }
}

/// A tag with its upper left corner and the end of its connecting line at the solid (`knot`).
struct PlacedTag {
    let tag: Tag
    let origin: CGPoint
    let side: Tag.Side
    let knot: CGPoint

    var area: CGRect { CGRect(origin: origin, size: tag.size) }
}

extension GraphicsContext {
    func tag(_ placed: PlacedTag, inks: Inks) {
        tag(placed.tag, at: placed.origin, tied: placed.side, to: placed.knot, inks: inks)
    }

    /// Draws a tag with its upper left corner at `origin`, and the line that connects it to `knot` on its
    /// solid.
    func tag(_ tag: Tag, at origin: CGPoint, tied side: Tag.Side, to knot: CGPoint, inks: Inks) {
        let plate = CGRect(origin: CGPoint(x: origin.x.rounded(), y: origin.y.rounded()), size: tag.size)
        guard shows(min(plate.minX, knot.x) - 4...max(plate.maxX, knot.x) + 4) else {
            return
        }
        let hole = tag.hole(of: plate, on: side, towards: knot)
        let edge = Self.edge(inks.edgeWidth)
        // At both ends, the line is perpendicular to the side of the tag.
        let isLevel = side == .leading
        let reach = isLevel ? CGSize(width: (hole.x - knot.x) / 2, height: 0) : CGSize(width: 0, height: (hole.y - knot.y) / 2)
        var string = Path()
        string.move(to: knot)
        string.addCurve(
            to: hole,
            control1: CGPoint(x: knot.x + reach.width, y: knot.y + reach.height),
            control2: CGPoint(x: hole.x - reach.width, y: hole.y - reach.height)
        )
        // The line is drawn on the background of the window, so it uses the ink with enough contrast to the
        // window.
        stroke(string, with: .color(tag.ink.line), style: edge)
        self.knot(at: knot, ink: tag.ink, inks: inks)

        // The edge is half of `edgeWidth` wide and lies inside the plate, so that it is sharp.
        fill(Path(plate), with: .color(inks.paper.edge))
        fill(Path(plate.insetBy(dx: inks.edgeWidth / 2, dy: inks.edgeWidth / 2)), with: .color(inks.paper.body))

        let title = resolve(Text(tag.title).font(GraphText.strong).monospacedDigit().foregroundStyle(inks.label))
        let x = plate.minX + tag.textStart
        guard let words = tag.detail else {
            draw(title, at: CGPoint(x: x, y: plate.midY), anchor: .leading)
            return
        }
        let detail = resolve(Text(words).font(GraphText.small).monospacedDigit().foregroundStyle(tag.ink.line))
        if tag.isInline {
            // Both texts share one baseline.
            let room = CGSize(width: CGFloat.infinity, height: .infinity)
            let titleSize = title.measure(in: room)
            let top = plate.midY - titleSize.height / 2
            draw(title, at: CGPoint(x: x, y: top), anchor: .topLeading)
            draw(
                detail,
                at: CGPoint(x: x + titleSize.width + 5, y: top + title.firstBaseline(in: room) - detail.firstBaseline(in: room)),
                anchor: .topLeading
            )
        } else {
            draw(title, at: CGPoint(x: x, y: plate.minY + 3), anchor: .topLeading)
            draw(detail, at: CGPoint(x: x, y: plate.minY + 18), anchor: .topLeading)
        }
    }

    /// Draws tags in a column at `x`. Each tag is as close to the height of its knot, or to `height`, as the
    /// other tags and `room` allow.
    func tagColumn(_ tags: [(tag: Tag, knot: CGPoint)], x: CGFloat, height: CGFloat? = nil, room: ClosedRange<CGFloat>, inks: Inks) {
        guard shows((tags.map(\.knot.x).min() ?? x) - 4 ... .infinity) else {
            return
        }
        for placed in TagColumn.places(of: tags, x: x, height: height, room: room) {
            tag(placed, inks: inks)
        }
    }

    /// The dot at the end of a tag's connecting line, on the solid.
    func knot(at point: CGPoint, ink: Ink, inks: Inks) {
        let knot = Path(ellipseIn: CGRect(x: point.x - 2, y: point.y - 2, width: 4, height: 4))
        fill(knot, with: .color(ink.body))
        stroke(knot, with: .color(ink.line), style: Self.edge(inks.edgeWidth))
    }

    /// A small ball with a highlight. It marks the newest value of a series during recording and travels
    /// along the lines of the Path graph.
    func bead(at center: CGPoint, radius: CGFloat, ink: Ink, inks: Inks) {
        guard radius > 0.5 else {
            return
        }
        let body = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        fill(body, with: .color(ink.body))
        stroke(body, with: .color(ink.deep), lineWidth: inks.edgeWidth)
        let glint = Path(ellipseIn: CGRect(
            x: center.x - radius * 0.58,
            y: center.y - radius * 0.62,
            width: radius * 0.62,
            height: radius * 0.44
        ))
        fill(glint, with: .color(inks.gloss))
    }

    /// Draws a label. With `width`, a longer text is truncated with an ellipsis.
    func label(
        _ text: String,
        at point: CGPoint,
        anchor: UnitPoint,
        color: Color,
        weight: Font.Weight = .regular,
        width: CGFloat? = nil,
        isLarge: Bool = false
    ) {
        let label = resolve(Text(text).font((isLarge ? Font.body : GraphText.small).weight(weight)).monospacedDigit().foregroundStyle(color))
        guard let width else {
            draw(label, at: point, anchor: anchor)
            return
        }
        let whole = label.measure(in: CGSize(width: CGFloat.infinity, height: .infinity))
        let size = CGSize(width: min(whole.width.rounded(.up), max(width, 0)), height: whole.height)
        draw(label, in: CGRect(
            x: point.x - size.width * anchor.x, y: point.y - size.height * anchor.y,
            width: size.width, height: size.height
        ))
    }

    /// The value scale of a stage: a gray vertical bar with a tick mark (notch) and a number at each value.
    /// `x` is the right side of the bar.
    ///
    /// If the values share one unit and the uppermost value has it, the unit appears once, above the
    /// uppermost number. Otherwise, each number keeps its unit.
    func ruler(
        _ values: [(y: CGFloat, text: String)],
        endingAt x: CGFloat,
        from top: CGFloat,
        to bottom: CGFloat,
        inks: Inks,
        stage: Stage
    ) {
        guard shows(-.infinity...x + 4) else {
            return
        }
        let stick = CGRect(x: x - Ruler.width, y: top - Ruler.overhang, width: Ruler.width, height: bottom - top + 2 * Ruler.overhang)
        let far = stage.shift(atDepth: 3)
        fill(
            Path(sweeping: CGPoint(x: stick.minX, y: stick.minY), to: CGPoint(x: stick.maxX, y: stick.minY), from: .zero, to: far),
            with: .color(inks.floor.lid)
        )
        fill(
            Path(sweeping: CGPoint(x: stick.maxX, y: stick.minY), to: CGPoint(x: stick.maxX, y: stick.maxY), from: .zero, to: far),
            with: .color(inks.floor.flank)
        )
        fill(Path(stick), with: .color(inks.floor.body))
        let units = Set(values.compactMap { value in value.text.firstIndex(of: " ").map { space in String(value.text[space...]) } })
        let highest = values.min { first, second in first.y < second.y }
        for value in values {
            let y = value.y.rounded() + 0.5
            var notch = Path()
            notch.move(to: CGPoint(x: stick.minX - 4, y: y))
            notch.addLine(to: CGPoint(x: stick.maxX, y: y))
            stroke(notch, with: .color(inks.label), lineWidth: 1)
            var text = value.text
            if units.count == 1, let unit = units.first, let highest, highest.text.hasSuffix(unit) {
                text = text.replacing(unit, with: "")
                if value.y == highest.y {
                    label(
                        String(unit.dropFirst()), at: CGPoint(x: x - Ruler.labelsDistance, y: y - Ruler.unitDistance),
                        anchor: .trailing, color: inks.label
                    )
                }
            }
            label(text, at: CGPoint(x: x - Ruler.labelsDistance, y: y), anchor: .trailing, color: inks.label)
        }
    }

    /// Draws a word beside a ruler, such as "hop" beside the hop numbers.
    func rulerWord(_ text: String, atY y: CGFloat, endingAt x: CGFloat, color: Color) {
        label(text, at: CGPoint(x: x - Ruler.labelsDistance, y: y), anchor: .trailing, color: color)
    }

    /// Draws a tick mark.
    func notch(from start: CGPoint, to end: CGPoint, color: Color) {
        var path = Path()
        path.move(to: start)
        path.addLine(to: end)
        stroke(path, with: .color(color), lineWidth: 1)
    }
}

/// The dimensions of `GraphicsContext.ruler`.
enum Ruler {
    static let width: CGFloat = 4
    /// How far the bar extends beyond its first and last notch.
    static let overhang: CGFloat = 7
    /// The distance of the unit from the number below it.
    static let unitDistance: CGFloat = 13
    /// The distance of the numbers from the right side of the ruler.
    static let labelsDistance: CGFloat = 11
    static let stageDistance: CGFloat = 8

    /// The width to reserve before a stage for a ruler with numbers as wide as `widest`.
    static func gutter(forNumbersLike widest: String) -> CGFloat {
        GraphText.width(of: widest).rounded(.up) + labelsDistance + stageDistance + 2
    }
}

/// A linear scale from values to y-coordinates.
struct ValueScale {
    let lower: Double
    let upper: Double
    /// The y-coordinate of `upper`.
    let top: CGFloat
    /// The y-coordinate of `lower`.
    let bottom: CGFloat
    /// The smallest y-coordinate for values beyond the scale, so that the whole lid of the solid remains
    /// visible (`PlotFrame.highestLidY`). It is nil in a graph that clips these solids at the top of its
    /// stage.
    var highestLid: CGFloat?

    func y(_ value: Double) -> CGFloat {
        max(place(of: value), highestLid ?? -.infinity)
    }

    private func place(of value: Double) -> CGFloat {
        guard upper > lower else {
            return bottom
        }
        return bottom - (bottom - top) * CGFloat((value - lower) / (upper - lower))
    }
}

enum Nice {
    private static let steps = [1, 1.5, 2, 2.5, 3, 4, 5, 6, 8, 10]

    /// The upper end of a scale: the smallest round number that is not below `value`, such as 150 for 108.
    static func ceiling(_ value: Double) -> Double {
        guard value > 0, value.isFinite else {
            return 1
        }
        let magnitude = pow(10, (log10(value)).rounded(.down))
        let step = steps.first { step in step * magnitude >= value * 0.999 } ?? 10
        return step * magnitude
    }
}

/// Positions tags in a column without overlap, such as the tags to the right of a time graph.
enum TagColumn {
    /// The positions of tags in a column at `x`. Each tag is as close to the height of its knot as the other
    /// tags and `room` allow. With `height`, the tags are grouped around this height instead and do not move
    /// with their knots.
    static func places(
        of tags: [(tag: Tag, knot: CGPoint)], x: CGFloat, height: CGFloat? = nil, room: ClosedRange<CGFloat>
    ) -> [PlacedTag] {
        let tags = tags.sorted { first, second in first.knot.y < second.knot.y }
        let heights = tags.map(\.tag.size.height)
        let asked = zip(tags, heights).map { entry, tagHeight in (height ?? entry.knot.y) - tagHeight / 2 }
        return zip(tags, tops(asked: asked, heights: heights, in: room)).map { entry, top in
            PlacedTag(tag: entry.tag, origin: CGPoint(x: x, y: top), side: .leading, knot: entry.knot)
        }
    }

    /// The y-coordinates of the tops of the tags. `asked` must be sorted from top to bottom, so that the
    /// connecting lines do not cross.
    ///
    /// Tags that would overlap form a pile. A pile is placed at the average of the requested positions, as
    /// far as `room` allows.
    static func tops(asked: [CGFloat], heights: [CGFloat], in room: ClosedRange<CGFloat>, gap: CGFloat = 3) -> [CGFloat] {
        struct Pile {
            var first: Int
            var count = 1
            var top: CGFloat
            var height: CGFloat
        }
        func inRoom(_ pile: Pile) -> CGFloat {
            max(min(pile.top, room.upperBound - pile.height), room.lowerBound)
        }
        var piles: [Pile] = []
        for index in asked.indices {
            var pile = Pile(first: index, top: asked[index], height: heights[index])
            pile.top = inRoom(pile)
            // Merges the pile with the one above it if they overlap.
            while let over = piles.last, over.top + over.height + gap > pile.top {
                piles.removeLast()
                pile = Pile(first: over.first, count: over.count + pile.count, top: 0, height: over.height + gap + pile.height)
                var offset: CGFloat = 0
                for member in pile.first..<(pile.first + pile.count) {
                    pile.top += (asked[member] - offset) / CGFloat(pile.count)
                    offset += heights[member] + gap
                }
                pile.top = inRoom(pile)
            }
            piles.append(pile)
        }
        var tops: [CGFloat] = []
        for pile in piles {
            var top = pile.top
            for member in pile.first..<(pile.first + pile.count) {
                tops.append(top)
                top += heights[member] + gap
            }
        }
        return tops
    }
}

extension Path {
    /// Adds the area between two edges that run from left to right.
    mutating func addClosedOutline(upperEdge: [CGPoint], lowerEdge: [CGPoint]) {
        guard !upperEdge.isEmpty else {
            return
        }
        addLines(upperEdge + lowerEdge.reversed())
        closeSubpath()
    }
}
