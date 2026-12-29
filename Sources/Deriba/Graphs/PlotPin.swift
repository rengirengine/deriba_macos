import SwiftUI

/// An event that a time graph displays as a figure above its area.
struct PlotPin {
    let period: ClosedRange<Date>
    let figure: Figure
    let description: String

    init(_ mark: Mark) {
        period = mark.start...max(mark.start, mark.end)
        figure = mark.kind.figure
        description = mark.description
    }

    init(moment: Date, figure: Figure, description: String) {
        period = moment...moment
        self.figure = figure
        self.description = description
    }

    /// The descriptions of the events during a period, for a chip. If there are more than `limit`, the last
    /// line states the number of the remaining events.
    static func descriptions(of pins: [PlotPin], during period: ClosedRange<Date>) -> [String] {
        let limit = 4
        let descriptions = pins.filter { pin in pin.period.overlaps(period) }.map(\.description)
        guard descriptions.count > limit else {
            return descriptions
        }
        return descriptions.prefix(limit - 1) + ["\(descriptions.count - limit + 1) more events occurred at this time."]
    }

    /// The x-coordinates of the figures.
    ///
    /// `asked` contains the preferred positions, the middles of the events, from left to right. `reaches`
    /// contains the left and the right end of each figure relative to its position (`Figure.eventReach`).
    /// Figures that would overlap move apart (`TagColumn.tops`) and remain within `room`. If `room` is too
    /// narrow for all figures, they overlap evenly.
    static func figureXs(
        asked: [CGFloat], reaches: [ClosedRange<CGFloat>], room: ClosedRange<CGFloat>, gap: CGFloat = 3
    ) -> [CGFloat] {
        let widths = reaches.map { reach in reach.upperBound - reach.lowerBound }
        guard let last = widths.last else {
            return []
        }
        let needed = widths.reduce(0, +) + gap * CGFloat(widths.count - 1)
        let length = room.upperBound - room.lowerBound
        let lefts: [CGFloat]
        if needed <= length || widths.count == 1 {
            lefts = TagColumn.tops(
                asked: zip(asked, reaches).map { x, reach in x + reach.lowerBound },
                heights: widths, in: room, gap: gap
            )
        } else {
            let squeeze = max(length - last, 0) / max(needed - last, 1)
            var left = room.lowerBound
            lefts = widths.map { width in
                defer { left += (width + gap) * squeeze }
                return left
            }
        }
        return zip(lefts, reaches).map { left, reach in left - reach.lowerBound }
    }

    /// The line from the floor to a figure. It is vertical at the bottom and curves to the figure at the top.
    /// The curve is taller if the figure is further to the side, which avoids sharp bends.
    static func string(from knot: CGPoint, to base: CGPoint) -> Path {
        var path = Path()
        path.move(to: knot)
        let height = knot.y - base.y
        let bend = min(max(abs(base.x - knot.x) * 1.2, 10), 30, max(height, 0))
        path.addLine(to: CGPoint(x: knot.x, y: base.y + bend))
        path.addCurve(
            to: base,
            control1: CGPoint(x: knot.x, y: base.y + bend * 0.45),
            control2: CGPoint(x: base.x, y: base.y + bend * 0.55)
        )
        return path
    }
}

/// Events that share one figure above a time graph.
///
/// If more than two figures would overlap, as in a long time window, one figure with the number of events
/// replaces them. Two lines connect it to the first and to the last event.
struct PlotPinGroup {
    struct Member {
        let pin: PlotPin
        /// The x-coordinates of the start and of the end of the event.
        let start: CGFloat
        let end: CGFloat

        var middle: CGFloat { (start + end) / 2 }
    }

    /// In the order of their middles. A group has at least one member.
    let members: [Member]

    /// The largest distance between the first and the last event of a group. It ensures that a group
    /// indicates when its events occurred, even if the whole time window is crowded.
    static let largestWidth: CGFloat = 60
    /// The distance between the figure and the number.
    static let textDistance: CGFloat = 3
    /// The height of the middle of the number above the lower end of the figure.
    static let textHeight: CGFloat = 7

    var start: CGFloat { members.map(\.start).min() ?? 0 }
    var end: CGFloat { members.map(\.end).max() ?? 0 }
    var middle: CGFloat { ((members.first?.middle ?? 0) + (members.last?.middle ?? 0)) / 2 }

    /// The figure of a note if the group contains one, because the user wrote it. Otherwise, the most
    /// frequent figure.
    var figure: Figure {
        let figures = members.map(\.pin.figure)
        if figures.contains(.pushpin) {
            return .pushpin
        }
        var counts: [Figure: Int] = [:]
        for figure in figures {
            counts[figure, default: 0] += 1
        }
        let most = counts.values.max()
        return figures.first { figure in counts[figure] == most } ?? .dot
    }

    /// The number beside the figure, or nil for a single event. It is "×12" for twelve events with this
    /// figure. If the figures differ, it is "+11" for eleven additional events.
    var text: String? {
        guard members.count > 1 else {
            return nil
        }
        let figure = figure
        return members.allSatisfy { member in member.pin.figure == figure } ? "×\(members.count)" : "+\(members.count - 1)"
    }

    /// Combines events into groups. `members` must be in the order of their middles, and `width` returns the
    /// width of a figure.
    static func groups(of members: [Member], width: (Figure) -> CGFloat) -> [PlotPinGroup] {
        let gap: CGFloat = 3
        var groups: [PlotPinGroup] = []
        var crowd: [Member] = []
        func endCrowd() {
            // Two figures fit side by side.
            groups += crowd.count > 2
                ? [PlotPinGroup(members: crowd)]
                : crowd.map { member in PlotPinGroup(members: [member]) }
            crowd = []
        }
        for member in members {
            if let first = crowd.first, let last = crowd.last {
                let needed = (width(last.pin.figure) + width(member.pin.figure)) / 2 + gap
                if member.middle - last.middle >= needed || member.middle - first.middle > largestWidth {
                    endCrowd()
                }
            }
            crowd.append(member)
        }
        endCrowd()
        return groups
    }
}
