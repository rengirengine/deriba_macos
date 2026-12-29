import SwiftUI

extension FigurePen {
    /// A modem with a sloped panel of indicator lamps and two antennas, one upright and one tilted.
    ///
    /// In its animation, the antennas turn one after the other and then return to their initial position.
    func router() {
        let left = act([-28, 24, 14, 14, 14, 14, 14, -42, -35], rest: -35)
        let right = act([3, 3, 3, -8, 47, 38, 38, -4, 3], rest: 3)
        bar([(0, 0), (0, 2.6), (4.6, 8.6), (16, 8.6), (16, 0)], x: -14...14)
        // The slots in the top face. They leave the point free at which the connecting line of a label starts
        // (`Figure.knot`).
        for x: CGFloat in [-6.5, -3.5, -0.5] {
            dash(line(at(x, 8.6, depth: 6.4), at(x, 8.6, depth: 9.6)), width: 1)
        }
        lamps()
        antenna(x: -8.5, angle: left)
        antenna(x: 8.5, angle: right)
    }

    private func lamps() {
        // A point on the panel. `part` is the position between the lower edge (0) and the upper edge (1).
        func panel(_ x: CGFloat, _ part: CGFloat) -> CGPoint {
            at(x, 2.6 + 6 * part, depth: 4.6 * part)
        }
        // The first lamp is always on, and the last two are always off. The three lamps between them blink
        // during the animation.
        let data = switched([
            [true, false, false], [true, true, false], [false, true, true], [true, false, true], [false, true, false],
            [true, true, true], [false, false, true], [true, false, false], [false, true, false],
        ], rest: [true, false, false])
        for (index, isLit) in ([true] + data + [false, false]).enumerated() {
            let x = -11 + 3.4 * CGFloat(index)
            graphics.fill(
                face([panel(x - 0.9, 0.36), panel(x + 0.9, 0.36), panel(x + 0.9, 0.66), panel(x - 0.9, 0.66)]),
                with: .color(isLit ? inks.lamp : ink.mark)
            )
        }
    }

    private func antenna(x: CGFloat, angle: Double) {
        let depth: CGFloat = 13
        let turn = CGFloat(Angle.degrees(angle).radians)
        func paddle(_ across: CGFloat, _ along: CGFloat) -> CGPoint {
            at(x + across * cos(turn) + along * sin(turn), 9.6 - across * sin(turn) + along * cos(turn), depth: depth)
        }
        var blade = Path()
        blade.move(to: paddle(-0.9, 0))
        blade.addLine(to: paddle(-1.8, 5))
        blade.addLine(to: paddle(-1.8, 12))
        blade.addQuadCurve(to: paddle(0, 13.8), control: paddle(-1.8, 13.8))
        blade.addQuadCurve(to: paddle(1.8, 12), control: paddle(1.8, 13.8))
        blade.addLine(to: paddle(1.8, 5))
        blade.addLine(to: paddle(0.9, 0))
        blade.closeSubpath()
        shape(blade, ink.body)
        // The hinge of the antenna.
        let hinge = paddle(0, 0), radius = 1.5 * scale
        shape(Path(ellipseIn: CGRect(x: hinge.x - radius, y: hinge.y - radius, width: radius * 2, height: radius * 2)), ink.flank)
    }
}
