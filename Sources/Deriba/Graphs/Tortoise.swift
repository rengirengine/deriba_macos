import SwiftUI

extension FigurePen {
    /// Slow: a tortoise with a shell of three parts on a rim.
    ///
    /// In its act, it draws in its head and legs, waits, looks out and stands up again.
    func tortoise() {
        // The position of the head from 0 (drawn in) to 1, the height of the shell above the ground, and the
        // vertical scale of the shell.
        let head = act([0.55, 0, 0, 0, 0, 0.45, 0.8, 1.06, 1], rest: 1)
        let stand = act([2.4, 0, 0, 0, 0, 0, 0, 3.5, 3], rest: 3)
        let squash = act([1, 0.88, 1.04, 1, 1, 1, 1, 1.03, 1], rest: 1)
        if stand > 0 {
            legs(stand)
        }
        if head > 0 {
            headAndNeck(head, stand)
        }
        shell(stand, squash)
    }

    private func legs(_ stand: CGFloat) {
        // The far legs have a darker tone and are drawn first.
        for (x, lift, tone) in [(-4.9, 1.0, ink.flank), (4.2, 1.0, ink.flank), (-7.4, 0, ink.body), (1.7, 0, ink.body)] as [(CGFloat, CGFloat, Color)] {
            var leg = Path()
            leg.move(to: front(x - 1.4, stand + 1.6))
            leg.addLine(to: front(x - 1.7, lift))
            leg.addLine(to: front(x + 1.7, lift))
            leg.addLine(to: front(x + 1.5, stand + 1.6))
            leg.closeSubpath()
            shape(leg, tone)
        }
    }

    private func headAndNeck(_ out: CGFloat, _ stand: CGFloat) {
        let x = -7 * (1 - out), height = stand + 0.6 - 1.6 * (1 - out)
        func skin(_ dx: CGFloat, _ dy: CGFloat) -> CGPoint {
            front(4 + dx + x, height + dy)
        }
        var skull = Path()
        skull.move(to: skin(-2, 0.2))
        skull.addQuadCurve(to: skin(3, 1.8), control: skin(1.6, 0.2))
        skull.addLine(to: skin(6, 1.9))
        skull.addQuadCurve(to: skin(6.6, 4), control: skin(7.2, 2.4))
        skull.addQuadCurve(to: skin(2.6, 4.9), control: skin(4.8, 5.9))
        skull.addQuadCurve(to: skin(-2, 3.8), control: skin(0.8, 3.6))
        skull.closeSubpath()
        shape(skull, ink.body)
        dot(skin(4.9, 3.9), 0.6)
    }

    private func shell(_ stand: CGFloat, _ squash: CGFloat) {
        func point(_ x: CGFloat, _ height: CGFloat) -> CGPoint {
            front(x, stand + height * squash)
        }
        // The three parts of the shell, from the tail to the head. Each one is curved, so the outline of the
        // shell is uneven.
        let feet: [CGFloat] = [-10, -5.3, 0.5, 5.2]
        let tops: [(x: CGFloat, height: CGFloat)] = [(-9.4, 2.4), (-5, 7.2), (0.2, 7.2), (4.8, 2.4)]
        let bulges: [(x: CGFloat, height: CGFloat)] = [(-9, 7.6), (-2.4, 10.2), (4, 7.6)]
        for index in 0..<3 {
            var lump = Path()
            lump.move(to: point(feet[index], 0.8))
            lump.addLine(to: point(tops[index].x, tops[index].height))
            lump.addQuadCurve(to: point(tops[index + 1].x, tops[index + 1].height), control: point(bulges[index].x, bulges[index].height))
            lump.addLine(to: point(feet[index + 1], 0.8))
            lump.closeSubpath()
            let tone = index == 2 ? ink.flank : ink.body
            graphics.fill(lump, with: .color(tone))
            // The lit upper edge of the part.
            graphics.drawLayer { layer in
                layer.clip(to: lump)
                let down = CGAffineTransform(translationX: 0.6 * scale, y: 2.2 * scale)
                layer.fill(lump, with: .color(index == 2 ? ink.body : ink.lid))
                layer.fill(lump.applying(down), with: .color(tone))
            }
            graphics.stroke(lump, with: .color(ink.deep), style: GraphicsContext.edge(edge))
        }
        // The rim.
        rod(line(point(-10, 0.6), point(5.6, 0.6)), width: 1)
    }
}
