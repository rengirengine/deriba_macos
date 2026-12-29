import SwiftUI

/// The plot area of a time graph and the conversion between times and x-coordinates.
struct PlotFrame {
    /// The height for the event icons above the area.
    static let pinLaneHeight: CGFloat = 26
    /// The distance between the event icons and the area.
    static let pinsDistance: CGFloat = 6
    /// The height for the labels of the time axis below the area.
    static let timeAxisHeight: CGFloat = 22

    /// The size of the whole drawing, including the margins.
    let size: CGSize
    /// The front plane of the stage, in which the marks are drawn.
    let area: CGRect
    let span: ClosedRange<Date>
    let depth: CGFloat
    /// The y-coordinate of the floor at the front of the stage.
    let floorY: CGFloat
    let step: PlotMargins.Step
    /// The x-coordinates between which the 3D shapes are cut away for the playhead marker, or nil for
    /// complete shapes. `Slice` draws with a frame that has a cut.
    private(set) var cut: ClosedRange<CGFloat>?
    /// The x-coordinates between which columns are drawn, or nil for all columns. `Slice` draws the graph
    /// again on each pointer movement and omits the columns outside its window.
    private var reach: ClosedRange<CGFloat>?
    /// See `PlotMargins.bladeRise`.
    let bladeRise: CGFloat?
    /// The width of a pixel in points for a live graph, or nil for a stored series. The marks of a live graph
    /// move to the left by whole pixels, so their edges do not blur.
    let livePixel: CGFloat?
    /// The offset that aligns the marks of a live graph with whole pixels. It is at most half a pixel.
    private let shift: CGFloat

    init(size: CGSize, margins: PlotMargins, span: ClosedRange<Date>, livePixel: CGFloat? = nil) {
        self.size = size
        let area = CGRect(
            x: margins.leading,
            y: margins.pinLane,
            width: max(size.width - margins.leading - margins.trailing, 1),
            height: max(size.height - margins.pinLane - margins.timeAxisHeight, 1)
        )
        self.area = area
        self.span = span
        depth = margins.depth
        step = margins.step
        floorY = area.maxY - margins.foot
        bladeRise = margins.bladeRise
        self.livePixel = livePixel
        shift = livePixel.map { pixel in Self.shift(ofLive: span, width: area.width, pixel: pixel) } ?? 0
    }

    /// The offset between the end of the axis and the nearest pixel, with the pixels counted from a fixed
    /// time.
    private static func shift(ofLive span: ClosedRange<Date>, width: CGFloat, pixel: CGFloat) -> CGFloat {
        // The pixel count since the reference date is very large. Without rounding the length of the axis,
        // its floating-point error would move the marks.
        let seconds = span.upperBound.timeIntervalSince(span.lowerBound).rounded()
        let pixels = span.upperBound.timeIntervalSinceReferenceDate / seconds * (width / pixel)
        return (pixels - pixels.rounded()) * pixel
    }

    /// The y-coordinate of the top of the playhead marker at the front of the stage.
    var bladeTop: CGFloat {
        bladeRise.map { rise in floorY - rise } ?? ceilingY - 8
    }

    /// The time of the playhead in this graph. In a live graph, it changes while the columns move past the
    /// pointer.
    @MainActor
    func moment(of playhead: Playhead) -> Date? {
        if livePixel != nil, let part = playhead.partOfLiveAxis {
            return moment(atX: area.minX + area.width * part)
        }
        return playhead.moment
    }

    /// The playhead marker, or nil if the time is outside the time window.
    func blade(at moment: Date?) -> Blade? {
        guard let moment, span.contains(moment) else {
            return nil
        }
        return Blade(x: x(moment), top: bladeTop, floorY: floorY, depth: depth, step: step)
    }

    /// The same frame with a gap for the playhead marker in its 3D shapes.
    func opened(by blade: Blade) -> PlotFrame {
        var frame = self
        frame.cut = blade.cut
        let lean = Stage.lean.width
        frame.reach = (blade.window.minX - depth * lean - 4)...(blade.window.maxX + step.depth * lean + 4)
        return frame
    }

    /// The y-coordinate of the top of the playhead label, below the event icons. A graph with `bladeRise` has
    /// labels above its 3D shapes, and the playhead label is placed among them.
    var chipTop: CGFloat {
        bladeRise == nil ? area.minY : 0
    }

    /// The smallest y-coordinate of a value at the front of the stage. A shape of this height also fits into
    /// the area at the back of the stage, which is drawn higher.
    var ceilingY: CGFloat {
        area.minY - depth * Stage.lean.height + 2
    }

    /// The y-coordinate of the top of a column whose value exceeds the scale of a live graph. The complete
    /// top face with its outline fits below the top of the stage.
    var highestLidY: CGFloat {
        ceilingY - 3
    }

    private var seconds: Double {
        max(span.upperBound.timeIntervalSince(span.lowerBound), 1)
    }

    func x(_ moment: Date) -> CGFloat {
        area.minX + area.width * CGFloat(moment.timeIntervalSince(span.lowerBound) / seconds) + shift
    }

    /// The x-coordinate of a tick, which is a line of one point. It is rounded to whole points, or to whole
    /// pixels in a live graph, so the line is sharp.
    func notchX(_ moment: Date) -> CGFloat {
        let unit = livePixel ?? 1
        return (x(moment) / unit).rounded() * unit + 0.5
    }

    func moment(atX x: CGFloat) -> Date {
        let part = min(max((x - shift - area.minX) / area.width, 0), 1)
        return span.lowerBound.addingTimeInterval(seconds * Double(part))
    }

    /// The left and right side of a column within the area, or nil if the period is outside.
    func columns(of period: ClosedRange<Date>) -> (start: CGFloat, end: CGFloat)? {
        let start = max(x(period.lowerBound), area.minX)
        let end = min(x(period.upperBound), area.maxX)
        return end > start ? (start, end) : nil
    }

    /// The width of a column, which limits the width of the outlines (`SlabColumn.narrowest`). In a live
    /// graph, the oldest column becomes narrower as it leaves the area. Its full width is used, so the
    /// outlines of the other columns do not change.
    private func width(of period: ClosedRange<Date>, between sides: (start: CGFloat, end: CGFloat)) -> CGFloat {
        livePixel == nil ? sides.end - sides.start : x(period.upperBound) - x(period.lowerBound)
    }

    /// The whole column, or its parts on both sides of `cut`.
    func standing(from start: CGFloat, to end: CGFloat) -> [(start: CGFloat, end: CGFloat)] {
        guard let cut, start < cut.upperBound, end > cut.lowerBound else {
            return [(start, end)]
        }
        return [(start, min(end, cut.lowerBound)), (max(start, cut.upperBound), end)]
            .filter { part in part.1 > part.0 }
    }

    /// The columns of one data series, grouped into runs of adjacent columns.
    ///
    /// `extent` returns the top and the bottom of a row, or nil if the row has no value. Its second argument
    /// is the animated part of the height, because columns grow during the entrance and when new measurements
    /// arrive (`Clay`). `order` delays the entrance of a whole series, from 0 for the first one to 1 for the
    /// last one.
    func runs<Row>(
        of rows: [Row],
        period: (Row) -> ClosedRange<Date>,
        clock: GraphClock,
        newest: Int?,
        order: Double = 0,
        extent: (Row, Double) -> (top: CGFloat, bottom: CGFloat)?
    ) -> [[SlabColumn]] {
        var runs: [[SlabColumn]] = [[]]
        let sidesOfRows = rows.map { row in columns(of: period(row)) }
        let narrowest = zip(rows, sidesOfRows).compactMap { row, sides in sides.map { sides in width(of: period(row), between: sides) } }.min()
        for (index, (row, sides)) in zip(rows, sidesOfRows).enumerated() {
            guard let sides, reach.map({ reach in sides.end >= reach.lowerBound && sides.start <= reach.upperBound }) ?? true else {
                continue
            }
            var grown = clock.entrance(ofPart: 0.7 * part(of: period(row).upperBound) + 0.15 * order)
            if index == newest {
                grown *= clock.arrival
            }
            guard grown > 0, let extent = extent(row, grown) else {
                if !runs[runs.count - 1].isEmpty {
                    runs.append([])
                }
                continue
            }
            for part in standing(from: sides.start, to: sides.end) {
                // Start a new run after a gap in the data and after the gap for the playhead marker.
                if let last = runs[runs.count - 1].last, part.start > last.end + 0.5 {
                    runs.append([])
                }
                runs[runs.count - 1].append(SlabColumn(
                    start: part.start,
                    end: part.end,
                    top: min(extent.top, extent.bottom - 1),
                    bottom: extent.bottom,
                    narrowest: narrowest
                ))
            }
        }
        return runs
    }

    /// The position of a time in the window, from 0 at the start to 1 at the end. It determines when a mark
    /// enters during the animation.
    func part(of moment: Date) -> Double {
        min(max(moment.timeIntervalSince(span.lowerBound) / seconds, 0), 1)
    }

    /// The x-coordinate of the right side of the value axis (`GraphicsContext.ruler`).
    var rulerX: CGFloat { area.minX - Ruler.stageDistance }
    /// The x-coordinates between which the time labels must fit: from the value axis to the block for the
    /// current second, and inside the drawing. The labels therefore do not overlap the value axis, the block
    /// or the labels of the newest values.
    var timeLabelsRoom: ClosedRange<CGFloat> { max(rulerX, 0)...min(area.maxX + LiveBlock.gap, size.width) }
    /// The x-coordinate of the labels of the newest values, to the right of the stage and of the block for
    /// the current second.
    var tagsX: CGFloat { area.maxX + depth * Stage.lean.width + LiveBlock.room + Self.stringLength }
    /// The length of the connecting lines of those labels.
    static let stringLength: CGFloat = 18
    /// The y-coordinates between which those labels are placed.
    var tagsRoom: ClosedRange<CGFloat> { 2...(area.maxY + Self.timeAxisHeight - 2) }
}
