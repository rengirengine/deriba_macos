import SwiftUI

extension FigurePen {
    /// This Mac: an old all-in-one computer with a picture tube, a lamp and a disk drive.
    ///
    /// In its act, the screen turns on with a dot and a line, the drive ejects a disk and takes it back, and
    /// the screen turns off.
    func computer() {
        let disk = act([0, 0, 7.6, 6.2, 6.2, 3.2, 0, 0, 0], rest: 0)
        var pen = self
        pen.grown *= act([1, 1, 1.03, 1, 1, 1, 0.94, 1.02, 1], rest: 1)
        // The foot is set back from the front, in the shade of the case.
        pen.shape(Path(pen.plate(-8...9, 0.6...3.4)), ink.flank)
        pen.box(-10.5...10.5, 2.4...22.6, depth: 0...14)
        // The seam between the front panel and the case. In a small figure, it would touch the edge of the
        // front.
        let seam: CGFloat = 4.4
        if seam * scale * Stage.lean.width > 1.5 * edge {
            graphics.stroke(
                pen.line(pen.at(-10.5, 22.6, depth: seam), pen.at(10.5, 22.6, depth: seam), pen.at(10.5, 2.4, depth: seam)),
                with: .color(ink.deep), style: GraphicsContext.edge(fineEdge)
            )
        }
        pen.pictureTube()
        pen.graphics.fill(Path(pen.plate(-7.4...(-5.8), 5.4...7)), with: .color(inks.lamp))
        pen.graphics.fill(Path(pen.plate(-0.4...7.4, 5.6...6.8)), with: .color(ink.mark))
        if disk > 0 {
            pen.box(0.2...6.8, 5.6...6.6, depth: -disk...0)
        }
    }

    private func pictureTube() {
        let recess: CGFloat = 2.4
        let opening = plate(-7.6...7.6, 9.8...20)
        let shift = stage.shift(atDepth: recess * scale)
        let tube = opening.offsetBy(dx: (shift.width * 2).rounded() / 2, dy: (shift.height * 2).rounded() / 2).intersection(opening)
        // The left side and the bottom of the recess, and the screen.
        graphics.fill(Path(opening), with: .color(ink.flank))
        graphics.fill(face([
            CGPoint(x: opening.minX, y: opening.maxY), CGPoint(x: opening.maxX, y: opening.maxY),
            CGPoint(x: opening.maxX, y: tube.maxY), CGPoint(x: tube.minX, y: tube.maxY),
        ]), with: .color(ink.lid))
        graphics.fill(Path(tube), with: .color(ink.mark))
        let picture = tube.insetBy(dx: 1.4 * scale, dy: 1.4 * scale)
        switch switched([1, 2, 3, 3, 3, 3, 3, 2, 1], rest: 0) {
        case 1:
            graphics.fill(Path(CGRect(x: picture.midX - 1, y: picture.midY - 1, width: 2, height: 2)), with: .color(inks.lamp))
        case 2:
            graphics.fill(Path(CGRect(x: picture.minX, y: picture.midY - 1, width: picture.width, height: 2)), with: .color(inks.lamp))
        case 3:
            graphics.fill(Path(picture), with: .color(inks.lamp))
        default:
            // The highlight on the dark screen.
            var glint = Path()
            glint.move(to: CGPoint(x: picture.minX, y: picture.midY))
            glint.addQuadCurve(to: CGPoint(x: picture.minX + picture.width * 0.42, y: picture.minY), control: CGPoint(x: picture.minX, y: picture.minY))
            glint.addQuadCurve(
                to: CGPoint(x: picture.minX, y: picture.midY),
                control: CGPoint(x: picture.minX + picture.width * 0.16, y: picture.minY + picture.height * 0.18)
            )
            graphics.fill(glint, with: .color(ink.body))
        }
        graphics.stroke(Path(opening), with: .color(ink.deep), style: GraphicsContext.edge(fineEdge))
    }
}
