import SwiftUI

/// The oblique projection of the 3D graphs.
///
/// The viewer looks from the front, slightly from above and from the right. A solid therefore shows three
/// faces: its front, its top (the lid) and its right side (the flank). Each face has one flat color of the
/// solid's `Ink`, and all outlines of a solid have the same width.
///
/// Points at a greater depth are drawn further to the right and further up. Their size does not change, so
/// the fronts keep the scale of the axes.
struct Stage {
    /// The offset on the screen for one point of depth.
    static let lean = CGSize(width: 0.6, height: -0.45)

    /// The displayed part of the depth: 0 in a 2D drawing and 1 in a 3D drawing. The entrance animation of a
    /// graph can increase it from 0 to 1.
    var pop: CGFloat = 1

    func shift(atDepth depth: CGFloat) -> CGSize {
        CGSize(width: depth * Self.lean.width * pop, height: depth * Self.lean.height * pop)
    }

    /// The position on the screen of a point of the front plane that is moved to a depth.
    func point(_ point: CGPoint, atDepth depth: CGFloat) -> CGPoint {
        let shift = shift(atDepth: depth)
        return CGPoint(x: point.x + shift.width, y: point.y + shift.height)
    }
}

/// One column of a slab, in the coordinates of the front plane. A slab is a solid that consists of columns
/// side by side.
struct SlabColumn {
    let start: CGFloat
    let end: CGFloat
    var top: CGFloat
    var bottom: CGFloat
    /// The width of the narrowest column in the slab before the vertical marker split it, or nil for the
    /// width of this column. It limits the width of the outlines. Without it, the outlines would become
    /// thinner at the marker, and at the start of a live graph, where columns move out of the drawing.
    var narrowest: CGFloat?

    /// The parts of the right side that the next column does not cover.
    func flanks(beside next: SlabColumn?) -> [ClosedRange<CGFloat>] {
        guard let next else {
            return [top...bottom]
        }
        var parts: [ClosedRange<CGFloat>] = []
        if top < next.top {
            parts.append(top...min(bottom, next.top))
        }
        if bottom > next.bottom {
            parts.append(max(top, next.bottom)...bottom)
        }
        return parts
    }
}

extension GraphicsContext {
    /// The line style of an outline. Round joins and caps close the corners at which two outlines meet.
    static func edge(_ width: CGFloat) -> StrokeStyle {
        StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
    }

    /// Whether a range of x-coordinates can be visible inside the clip. `Slice` draws a graph again in a
    /// narrow clip, so the drawing functions skip everything outside of it.
    func shows(_ xs: ClosedRange<CGFloat>) -> Bool {
        let clip = clipBoundingRect
        return !clip.isNull && xs.upperBound >= clip.minX && xs.lowerBound <= clip.maxX
    }

    /// Draws a slab between two depths. Each element of `runs` contains columns that touch each other, such
    /// as those between two gaps in the measurements.
    ///
    /// The flanks and lids are drawn from left to right, and then the fronts, because each face covers the
    /// ones before it. For the same reason, draw several slabs in the order of their depth, beginning with
    /// the deepest.
    ///
    /// A step between two columns has its own outlines if it is at least three line widths high. The outlines
    /// of a lower step would cover its surface. An `edgeWidth` of 0 omits all outlines.
    ///
    /// The outline behind low steps has gaps of one or two points, which are visible in slabs with wide
    /// columns. `closesLowSteps` closes them.
    func slab(
        _ runs: [[SlabColumn]], depth: ClosedRange<CGFloat>, ink: Ink, stage: Stage, edgeWidth: CGFloat, closesLowSteps: Bool = false
    ) {
        let near = stage.shift(atDepth: depth.lowerBound)
        let far = stage.shift(atDepth: depth.upperBound)
        let width = Self.edgeWidth(edgeWidth, for: Array(runs.joined()))
        let edge = Self.edge(width)
        // Tiles have no outlines, because these would cover their narrow columns.
        let hasEdges = edgeWidth > 0
        let step = 3 * width
        // Includes a margin of 4 points for the outlines.
        func shows(_ column: SlabColumn) -> Bool {
            self.shows(column.start + min(near.width, 0) - 4...column.end + max(far.width, 0) + 4)
        }
        /// Draws the flank and the lid of a column. With `closesLowSteps`, `back` collects the outline behind
        /// the lids. It is drawn as one line up to the next higher lid, which covers its end, or up to the
        /// next high step.
        func drawFlankAndLid(of column: SlabColumn, after before: SlabColumn?, before next: SlabColumn?, back: inout Path) {
            var edges = Path()
            for part in column.flanks(beside: next) {
                // The flank extends half a point under the neighboring lids, which prevents a visible seam.
                let lower = next == nil ? part.upperBound : part.upperBound + 0.5
                let flank = Path(
                    sweeping: CGPoint(x: column.end, y: part.lowerBound - 0.5),
                    to: CGPoint(x: column.end, y: lower),
                    from: near,
                    to: far
                )
                fill(flank, with: .color(ink.flank))
                if next == nil || part.upperBound - part.lowerBound >= step {
                    edges.addPath(Path(
                        sweeping: CGPoint(x: column.end, y: part.lowerBound),
                        to: CGPoint(x: column.end, y: part.upperBound),
                        from: near,
                        to: far
                    ))
                }
            }
            // A lid at the same height as the previous one overlaps it by half a point, which prevents a
            // visible seam.
            let rise = before.map { before in before.top - column.top }
            let isLevel = rise.map { rise in abs(rise) < 0.5 } ?? false
            let lid = Path(
                sweeping: CGPoint(x: column.start - (isLevel ? 0.5 : 0), y: column.top),
                to: CGPoint(x: column.end, y: column.top),
                from: near,
                to: far
            )
            fill(lid, with: .color(ink.lid))
            // The back outline of a low step connects to the one of the previous lid. The first lid of a run
            // and a lid after a high step also have an outline at their left side.
            if closesLowSteps {
                if back.isEmpty, let rise, abs(rise) < step {
                    // This lid covers the end of the previous line. The new line therefore starts shortly
                    // before the covered part and then follows the left side of the lid.
                    let covered = min(max(rise, 0) * Stage.lean.width / -Stage.lean.height, far.width - near.width)
                    let start = CGPoint(x: column.start + far.width - covered, y: column.top + rise + far.height)
                    back.addLines([CGPoint(x: start.x - 1.5 * width, y: start.y), start])
                } else if back.isEmpty {
                    back.move(to: CGPoint(x: column.start + near.width, y: column.top + near.height))
                }
                back.addLine(to: CGPoint(x: column.start + far.width, y: column.top + far.height))
                back.addLine(to: CGPoint(x: column.end + far.width, y: column.top + far.height))
                let goesOn = next.map { next in (0..<step).contains(next.top - column.top) } ?? false
                if !goesOn {
                    edges.addPath(back)
                    back = Path()
                }
            } else {
                edges.move(to: CGPoint(x: column.start + far.width, y: column.top + far.height))
                edges.addLine(to: CGPoint(x: column.end + far.width, y: column.top + far.height))
                if let rise, !isLevel, abs(rise) < step {
                    edges.move(to: CGPoint(x: column.start + far.width, y: column.top + rise + far.height))
                    edges.addLine(to: CGPoint(x: column.start + far.width, y: column.top + far.height))
                }
                if rise.map({ rise in abs(rise) >= step }) ?? true {
                    edges.move(to: CGPoint(x: column.start + near.width, y: column.top + near.height))
                    edges.addLine(to: CGPoint(x: column.start + far.width, y: column.top + far.height))
                }
            }
            if hasEdges {
                stroke(edges, with: .color(ink.deep), style: edge)
            }
        }
        var fronts = Path()
        for run in runs {
            var back = Path()
            for index in run.indices where shows(run[index]) {
                drawFlankAndLid(
                    of: run[index], after: index > 0 ? run[index - 1] : nil,
                    before: index + 1 < run.count ? run[index + 1] : nil, back: &back
                )
            }
            // The rest of the line if the run continues outside the clip.
            if hasEdges {
                stroke(back, with: .color(ink.deep), style: edge)
            }
            let front = run.filter(shows)
            let upperEdge = front.flatMap { column in
                [CGPoint(x: column.start, y: column.top), CGPoint(x: column.end, y: column.top)]
            }
            let lowerEdge = front.flatMap { column in
                [CGPoint(x: column.start, y: column.bottom), CGPoint(x: column.end, y: column.bottom)]
            }
            fronts.addClosedOutline(upperEdge: upperEdge, lowerEdge: lowerEdge)
        }
        let toFront = CGAffineTransform(translationX: near.width, y: near.height)
        fill(fronts.applying(toFront), with: .color(ink.body))
        if hasEdges {
            stroke(fronts.applying(toFront), with: .color(ink.deep), style: edge)
        }
    }

    /// The width of the outlines of a slab. The limit is a third of the narrowest column, and of the height
    /// if there is only one column. Otherwise, the wide outlines of Increase Contrast and of a selection
    /// would cover small fronts. The limit is a whole number of points and at least 1.
    private static func edgeWidth(_ asked: CGFloat, for columns: [SlabColumn]) -> CGFloat {
        var narrowest = columns.map { column in column.narrowest ?? (column.end - column.start) }.min() ?? 0
        if columns.count == 1 {
            narrowest = min(narrowest, columns[0].bottom - columns[0].top)
        }
        return min(asked, max((narrowest / 3).rounded(.down), 1))
    }

    /// Draws a box, such as a hop of the route. `rect` is its front.
    func block(_ rect: CGRect, depth: ClosedRange<CGFloat>, ink: Ink, stage: Stage, edgeWidth: CGFloat) {
        let column = SlabColumn(start: rect.minX, end: rect.maxX, top: rect.minY, bottom: rect.maxY)
        prism(
            [
                CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
                CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY),
            ],
            depth: depth, ink: ink, stage: stage, edgeWidth: Self.edgeWidth(edgeWidth, for: [column])
        )
    }

    /// Draws a solid whose front is a polygon, such as a part of a figure.
    ///
    /// The sides that face the top or the right are visible. They have the color of a lid or of a flank,
    /// depending on the direction that predominates. A corner has an outline only if the direction changes by
    /// more than 0.5 radians or a visible side meets a hidden one. Curves consist of many short sides and
    /// therefore have no lines across them.
    func prism(_ front: [CGPoint], depth: ClosedRange<CGFloat>, ink: Ink, stage: Stage, edgeWidth: CGFloat) {
        guard front.count > 2 else {
            return
        }
        // The same limit as in `edgeWidth(_:for:)`.
        let xs = front.map(\.x), ys = front.map(\.y)
        let narrowest = min((xs.max() ?? 0) - (xs.min() ?? 0), (ys.max() ?? 0) - (ys.min() ?? 0))
        let edgeWidth = min(edgeWidth, max((narrowest / 3).rounded(.down), 1))
        // The corners in clockwise order.
        var area: CGFloat = 0
        for (index, corner) in front.enumerated() {
            let next = front[(index + 1) % front.count]
            area += corner.x * next.y - next.x * corner.y
        }
        let corners = area < 0 ? front.reversed() : front
        let count = corners.count
        let near = stage.shift(atDepth: depth.lowerBound)
        let far = stage.shift(atDepth: depth.upperBound)
        let sweep = CGSize(width: far.width - near.width, height: far.height - near.height)
        func side(_ index: Int) -> CGSize {
            let start = corners[index], end = corners[(index + 1) % count]
            return CGSize(width: end.x - start.x, height: end.y - start.y)
        }
        func shows(_ index: Int) -> Bool {
            side(index).height * sweep.width - side(index).width * sweep.height > 0.001
        }
        var edges = Path()
        // The visible sides are filled as one area, and then all lids as another one. Separate areas would
        // have gaps between short sides.
        var sides = Path(), lids = Path()
        for index in 0..<count where shows(index) {
            let start = corners[index], end = corners[(index + 1) % count]
            let direction = side(index)
            let face = Path(sweeping: start, to: end, from: near, to: far)
            sides.addPath(face)
            if direction.width > direction.height {
                lids.addPath(face)
            }
            edges.move(to: CGPoint(x: start.x + far.width, y: start.y + far.height))
            edges.addLine(to: CGPoint(x: end.x + far.width, y: end.y + far.height))
        }
        for index in 0..<count {
            let before = (index + count - 1) % count
            let first = side(before), second = side(index)
            let turn = abs(atan2(
                first.width * second.height - first.height * second.width,
                first.width * second.width + first.height * second.height
            ))
            if shows(before) != shows(index) || (shows(index) && turn > 0.5) {
                edges.move(to: CGPoint(x: corners[index].x + near.width, y: corners[index].y + near.height))
                edges.addLine(to: CGPoint(x: corners[index].x + far.width, y: corners[index].y + far.height))
            }
        }
        fill(sides, with: .color(ink.flank))
        fill(lids, with: .color(ink.lid))
        stroke(edges, with: .color(ink.deep), style: Self.edge(edgeWidth))
        var face = Path()
        face.addLines(corners)
        face.closeSubpath()
        face = face.applying(CGAffineTransform(translationX: near.width, y: near.height))
        fill(face, with: .color(ink.body))
        stroke(face, with: .color(ink.deep), style: Self.edge(edgeWidth))
    }

    /// Draws a solid whose flank is a polygon, such as a housing with a sloped panel. In `flank`, x is the
    /// depth and y is the y-coordinate on the front plane.
    ///
    /// Each side of the polygon creates one face. It is visible if it faces the top or the viewer, and it has
    /// the color of a lid or of a front, depending on the direction that predominates.
    func bar(_ flank: [CGPoint], from start: CGFloat, to end: CGFloat, ink: Ink, stage: Stage, edgeWidth: CGFloat) {
        guard flank.count > 2, end > start else {
            return
        }
        var area: CGFloat = 0
        for (index, corner) in flank.enumerated() {
            let next = flank[(index + 1) % flank.count]
            area += corner.x * next.y - next.x * corner.y
        }
        // The corners in clockwise order, so the outside is to the left of each side.
        let corners = area < 0 ? flank.reversed() : flank
        func point(_ x: CGFloat, _ corner: CGPoint) -> CGPoint {
            stage.point(CGPoint(x: x, y: corner.y), atDepth: corner.x)
        }
        var edges = Path()
        for (index, corner) in corners.enumerated() {
            let next = corners[(index + 1) % corners.count]
            // How far the face is turned toward the viewer and toward the top.
            let ahead = corner.y - next.y, up = next.x - corner.x
            guard ahead - up * Stage.lean.height * stage.pop > 0.001 else {
                continue
            }
            var face = Path()
            face.addLines([point(start, corner), point(end, corner), point(end, next), point(start, next)])
            face.closeSubpath()
            fill(face, with: .color(up > ahead ? ink.lid : ink.body))
            edges.addPath(face)
        }
        var side = Path()
        side.addLines(corners.map { corner in point(end, corner) })
        side.closeSubpath()
        fill(side, with: .color(ink.flank))
        edges.addPath(side)
        stroke(edges, with: .color(ink.deep), style: Self.edge(edgeWidth))
    }

    /// Draws a ball with one flat color each for the body, the lit part and the shaded part. `squash` is the
    /// ratio of its height to its width.
    func ball(center: CGPoint, radius: CGFloat, ink: Ink, edgeWidth: CGFloat, squash: CGFloat = 1) {
        guard radius > 0.5, squash > 0.05 else {
            return
        }
        // The outline is at most as wide as the radius, so small balls keep their colors.
        let edgeWidth = min(edgeWidth, max(radius, 1))
        func oval(_ center: CGPoint, _ radius: CGFloat) -> Path {
            Path(ellipseIn: CGRect(
                x: center.x - radius, y: center.y - radius * squash,
                width: radius * 2, height: radius * 2 * squash
            ))
        }
        let outline = oval(center, radius)
        drawLayer { layer in
            layer.clip(to: outline)
            layer.fill(outline, with: .color(ink.flank))
            layer.fill(oval(CGPoint(x: center.x - radius * 0.22, y: center.y - radius * 0.2 * squash), radius), with: .color(ink.body))
            layer.fill(oval(CGPoint(x: center.x - radius * 0.34, y: center.y - radius * 0.36 * squash), radius * 0.42), with: .color(ink.lid))
        }
        stroke(outline, with: .color(ink.deep), style: Self.edge(edgeWidth))
    }

    /// Draws a line with round ends and an outline, such as a cable. The outline on each side is at most as
    /// wide as the line, so thin lines keep their color with the wide outlines of Increase Contrast.
    func wire(_ path: Path, width: CGFloat, ink: Ink, edgeWidth: CGFloat) {
        let edgeWidth = min(edgeWidth, max(width, 1))
        stroke(path, with: .color(ink.deep), style: Self.edge(width + 2 * edgeWidth))
        stroke(path, with: .color(ink.body), style: Self.edge(width))
    }

    /// Draws the floor, a gray plate below the solids. It has no outline.
    func floor(from start: CGFloat, to end: CGFloat, y: CGFloat, depth: ClosedRange<CGFloat>, thickness: CGFloat, inks: Inks, stage: Stage) {
        let near = stage.shift(atDepth: depth.lowerBound)
        let far = stage.shift(atDepth: depth.upperBound)
        fill(Path(sweeping: CGPoint(x: start, y: y), to: CGPoint(x: end, y: y), from: near, to: far), with: .color(inks.floor.lid))
        fill(Path(sweeping: CGPoint(x: end, y: y), to: CGPoint(x: end, y: y + thickness), from: near, to: far), with: .color(inks.floor.flank))
        let front = CGRect(x: start + near.width, y: y + near.height, width: end - start, height: thickness)
        fill(Path(front), with: .color(inks.floor.body))
    }
}

extension Path {
    /// The area between a line at one offset and the same line at another offset. A horizontal line creates a
    /// lid, and a vertical line creates a flank.
    init(sweeping start: CGPoint, to end: CGPoint, from near: CGSize, to far: CGSize) {
        self.init()
        addLines([
            CGPoint(x: start.x + near.width, y: start.y + near.height),
            CGPoint(x: end.x + near.width, y: end.y + near.height),
            CGPoint(x: end.x + far.width, y: end.y + far.height),
            CGPoint(x: start.x + far.width, y: start.y + far.height),
        ])
        closeSubpath()
    }
}
