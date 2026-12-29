import SwiftUI

/// Draws one figure at one position and at one time of its act.
///
/// The coordinates of a figure are `x` from the middle of its front, the height above its base, and the depth
/// behind its front. The pen converts them to points of the stage (`Stage`).
///
/// In an act, each moving part has one value per beat (`act(_:rest:end:)`), and `Clay.glide` interpolates
/// between them.
struct FigurePen {
    let graphics: GraphicsContext
    /// The middle of the lower edge of the front.
    let base: CGPoint
    let scale: CGFloat
    let ink: Ink
    let inks: Inks
    let stage: Stage
    /// The height of the figure as a fraction of its full height.
    var grown: CGFloat = 1
    /// The position in the act, or nil at rest (`Clay.beat`).
    var beat: Double?

    /// The width of the edges in points. It does not depend on `scale`.
    var edge: CGFloat { inks.edgeWidth }

    /// The width of an edge inside a face, such as that of a screen. In a small figure, it remains narrow
    /// when Increase Contrast widens the other edges.
    var fineEdge: CGFloat { min(edge, max((scale * 1.6).rounded(.down), 1)) }

    /// The current value of a moving part. `beats` contains one value for each beat of the act. `end` is the
    /// value at the end of the act if it differs from `rest` but looks the same, such as 360 degrees.
    func act(_ beats: [Double], rest: Double, end: Double? = nil) -> Double {
        beat.map { beat in Clay.glide(from: rest, through: beats, to: end ?? rest, at: beat) } ?? rest
    }

    /// The current state of a part that switches without a transition, such as a lamp. `beats` contains one
    /// state for each beat of the act.
    func switched<State>(_ beats: [State], rest: State) -> State {
        guard let index = beat.map({ beat in Int(beat) }), beats.indices.contains(index) else {
            return rest
        }
        return beats[index]
    }

    /// An oscillation with four periods in an act, from 0 at rest to 1 at the largest displacement.
    var wave: Double {
        beat.map { beat in (1 - cos(8 * .pi * beat / Double(Clay.beatsPerAct))) / 2 } ?? 0
    }

    // MARK: Points

    func front(_ x: CGFloat, _ height: CGFloat) -> CGPoint {
        CGPoint(x: base.x + x * scale, y: base.y - height * scale * grown)
    }

    func at(_ x: CGFloat, _ height: CGFloat, depth: CGFloat = 0) -> CGPoint {
        stage.point(front(x, height), atDepth: depth * scale)
    }

    /// A corner of a rectangle on the front, rounded to half points so that small faces have sharp edges.
    func crisp(_ x: CGFloat, _ height: CGFloat) -> CGPoint {
        let corner = front(x, height)
        return CGPoint(x: (corner.x * 2).rounded() / 2, y: (corner.y * 2).rounded() / 2)
    }

    /// A rectangle on the front, rounded to half points.
    func plate(_ x: ClosedRange<CGFloat>, _ height: ClosedRange<CGFloat>) -> CGRect {
        let top = crisp(x.lowerBound, height.upperBound), bottom = crisp(x.upperBound, height.lowerBound)
        return CGRect(x: top.x, y: top.y, width: bottom.x - top.x, height: bottom.y - top.y)
    }

    func line(_ points: CGPoint...) -> Path {
        var path = Path()
        path.addLines(points)
        return path
    }

    func face(_ points: [CGPoint]) -> Path {
        var path = Path()
        path.addLines(points)
        path.closeSubpath()
        return path
    }

    /// The points of an arc on the front around `center`. The angles are in degrees, counterclockwise from
    /// the right.
    func arc(around center: (x: CGFloat, height: CGFloat), radius: CGFloat, from start: Double, to end: Double, steps: Int, depth: CGFloat = 0) -> [CGPoint] {
        (0...steps).map { index in
            let angle = Angle.degrees(start + (end - start) * Double(index) / Double(steps)).radians
            return at(center.x + radius * CGFloat(cos(angle)), center.height + radius * CGFloat(sin(angle)), depth: depth)
        }
    }

    // MARK: Solids

    /// A solid with a rectangular front.
    func box(_ x: ClosedRange<CGFloat>, _ height: ClosedRange<CGFloat>, depth: ClosedRange<CGFloat>) {
        let top = crisp(x.lowerBound, height.upperBound), bottom = crisp(x.upperBound, height.lowerBound)
        graphics.block(
            CGRect(x: top.x, y: top.y, width: bottom.x - top.x, height: max(bottom.y - top.y, 1)),
            depth: (depth.lowerBound * scale)...(depth.upperBound * scale), ink: ink, stage: stage, edgeWidth: edge
        )
    }

    /// A solid whose front is a polygon.
    func prism(_ corners: [CGPoint], depth: ClosedRange<CGFloat>) {
        graphics.prism(
            corners, depth: (depth.lowerBound * scale)...(depth.upperBound * scale), ink: ink, stage: stage, edgeWidth: edge
        )
    }

    /// A solid whose right face is a polygon. Each corner has a depth and a height.
    func bar(_ flank: [(depth: CGFloat, height: CGFloat)], x: ClosedRange<CGFloat>) {
        graphics.bar(
            flank.map { corner in CGPoint(x: corner.depth * scale, y: front(0, corner.height).y) },
            from: front(x.lowerBound, 0).x, to: front(x.upperBound, 0).x, ink: ink, stage: stage, edgeWidth: edge
        )
    }

    /// An upright cylinder, such as the foot of the globe. Its top and bottom are symmetrical ellipses,
    /// although the projection of the stage is oblique.
    func drum(x: CGFloat, radius: CGFloat, height: ClosedRange<CGFloat>, depth: CGFloat) {
        func rim(_ height: CGFloat) -> CGRect {
            let middle = at(x, height, depth: depth)
            let reach = radius * scale, rise = reach * 0.3 * grown
            return CGRect(x: middle.x - reach, y: middle.y - rise, width: reach * 2, height: rise * 2)
        }
        let lid = rim(height.upperBound), foot = rim(height.lowerBound)
        let wall = Path(CGRect(x: lid.minX, y: lid.midY, width: lid.width, height: foot.midY - lid.midY))
        shape(Path(ellipseIn: foot).union(wall).union(Path(ellipseIn: lid)), ink.body)
        shape(Path(ellipseIn: lid), ink.lid)
    }

    /// Fills a face and draws its edge.
    func shape(_ path: Path, _ tone: Color) {
        graphics.fill(path, with: .color(tone))
        graphics.stroke(path, with: .color(ink.deep), style: GraphicsContext.edge(edge))
    }

    func rod(_ path: Path, width: CGFloat) {
        graphics.wire(path, width: max(width * scale, 1), ink: ink, edgeWidth: edge)
    }

    func orb(_ center: CGPoint, _ radius: CGFloat) {
        graphics.ball(center: center, radius: radius * scale, ink: ink, edgeWidth: edge, squash: grown)
    }

    // MARK: Marks on a face

    /// Fills a dot, by default in `Ink.mark`.
    func dot(_ center: CGPoint, _ radius: CGFloat, color: Color? = nil) {
        let radius = radius * scale
        graphics.fill(
            Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
            with: .color(color ?? ink.mark)
        )
    }

    /// Draws a line in `Ink.mark`.
    func dash(_ path: Path, width: CGFloat) {
        graphics.stroke(path, with: .color(ink.mark), style: GraphicsContext.edge(max(width * scale, 1)))
    }
}
