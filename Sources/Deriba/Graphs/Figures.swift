import SwiftUI

/// A small drawn figure that represents a place, a state or an event. It consists of the solids of `Stage`,
/// which `FigurePen` draws.
///
/// The figure of a place is on the solid of this place. The figure of a state floats above the place that has
/// the state. The figure of an event floats above the time axis, and a line connects it to the time of the
/// event.
///
/// Each figure has a short animation, its act (`Clay`). It runs when new measurements arrive and while the
/// pointer is on the piece of the figure.
enum Figure: Hashable {
    // Places on the route of a packet.

    /// This Mac.
    case computer
    /// The Wi-Fi, with one arc for a weak signal and three arcs for a strong one.
    case mast(arcs: Int)
    case router
    /// A device of the local network, or a target on this Mac.
    case device
    /// A target on the internet.
    case globe

    // States that are not OK.

    /// Slow.
    case tortoise
    /// Packet loss, drawn as falling packets.
    case bricks
    /// Down.
    case cross
    case warning
    /// Not measured.
    case question

    // Events on a time axis.

    case moon
    case pause
    case play
    case lock(isOpen: Bool)
    /// A repair by Deriba.
    case wrench
    case gauge
    case pushpin
    case dot
    /// A move to another access point or channel, drawn as Wi-Fi waves without the mast. The waves are one
    /// solid with grooves, so that they remain distinguishable at the small size of an event.
    case waves
    /// A change of the network, drawn as a globe without its stand.
    case world

    /// The depth of the middle of the figure at scale 1. It aligns the figure of a place with the middle of
    /// its solid, and the figure of an event with its connecting line.
    var middleDepth: CGFloat {
        switch self {
        case .computer: 7
        case .router: 8
        case .mast, .globe: 7
        case .device: 6
        case .moon, .waves: 1.5
        // The balls and the needle of the pin have their middle at the front.
        case .dot, .world, .pushpin: 0
        default: 2
        }
    }

    /// The width of the front and the height above the base, at scale 1.
    var size: CGSize {
        switch self {
        case .computer: CGSize(width: 21, height: 29)
        case .mast(let arcs): CGSize(width: 26, height: 19 + 3.6 * CGFloat(max(arcs, 0)))
        case .router: CGSize(width: 28, height: 29)
        case .device: CGSize(width: 20, height: 18)
        case .globe: CGSize(width: 21, height: 31)
        case .tortoise: CGSize(width: 22, height: 12)
        case .bricks: CGSize(width: 13, height: 14)
        case .cross: CGSize(width: 10, height: 12)
        case .warning: CGSize(width: 16, height: 16)
        case .question: CGSize(width: 12, height: 12)
        case .moon: CGSize(width: 13, height: 15)
        case .pause: CGSize(width: 10, height: 14)
        case .play: CGSize(width: 11, height: 11)
        case .lock(let isOpen): isOpen ? CGSize(width: 17, height: 17) : CGSize(width: 11, height: 16)
        case .wrench: CGSize(width: 9, height: 14)
        case .gauge: CGSize(width: 15, height: 10)
        case .pushpin: CGSize(width: 11, height: 14)
        case .dot: CGSize(width: 9, height: 9)
        case .waves: CGSize(width: 15, height: 12)
        case .world: CGSize(width: 13, height: 14)
        }
    }

    /// The point on the figure of a place at which the connecting line of a tag starts, at scale 1. It is on
    /// the lid of the modem between its antennas, and on the screw at the top of the globe.
    var knot: (x: CGFloat, height: CGFloat, depth: CGFloat) {
        switch self {
        case .router: (0, 8.6, 13)
        case .globe: (3.5, 27.4, middleDepth)
        default: (0, size.height, 0)
        }
    }
}

extension GraphicsContext {
    /// Draws a figure. `base` is the middle of the lower side of its front.
    ///
    /// `grown` is the displayed part of its height. It increases during the entrance animation and is small
    /// for a place that is down. `act` is the number of seconds since its act began, or nil if the figure
    /// does not move (`Clay.beat`).
    func figure(
        _ figure: Figure,
        on base: CGPoint,
        scale: CGFloat = 1,
        ink: Ink,
        inks: Inks,
        stage: Stage,
        grown: CGFloat = 1,
        act: Double? = nil
    ) {
        guard grown > 0.02 else {
            return
        }
        FigurePen(
            graphics: self, base: base, scale: scale, ink: ink, inks: inks, stage: stage, grown: grown, beat: Clay.beat(at: act)
        ).draw(figure)
    }
}

extension FigurePen {
    func draw(_ figure: Figure) {
        switch figure {
        case .computer:
            computer()

        case .router:
            router()

        case .globe:
            globe()

        case .world:
            world(at: at(0, 7), radius: 6.5)

        case .tortoise:
            tortoise()

        case .device:
            box(-10...10, 0...12, depth: 0...12)
            dot(at(-6, 8.5), 1.4, color: beat.map { beat in Int(beat) % 2 == 0 } ?? true ? inks.lamp : nil)
            dash(line(at(-1.5, 8.5), at(6.5, 8.5)), width: 1.3)
            dash(line(at(-6.5, 4.5), at(6.5, 4.5)), width: 1.3)

        case .mast(let arcs):
            box(-7...7, 0...3, depth: 2...12)
            let top = at(0, 13, depth: 7)
            rod(line(at(0, 3, depth: 7), top), width: 2)
            // During an act, the arcs appear one after another.
            let shown = beat.map { beat in min(Int(beat) % 3 + 1, arcs) } ?? arcs
            for index in 0..<max(shown, 0) {
                var arc = Path()
                arc.addArc(
                    center: top, radius: (5.2 + 3.6 * CGFloat(index)) * scale,
                    startAngle: .degrees(222), endAngle: .degrees(318), clockwise: false
                )
                rod(arc, width: 1.8)
            }
            orb(top, 2.6)

        case .waves:
            // A quarter of a disc with its corner at the bottom. The grooves are lines on its front, so that
            // Increase Contrast does not make them wider.
            let point = (x: CGFloat(0), height: CGFloat(1))
            prism([front(point.x, point.height)] + arc(around: point, radius: 10.5, from: 45, to: 135, steps: 12), depth: 0...3)
            for radius: CGFloat in [3.8, 7.1] {
                var groove = Path()
                groove.addLines(arc(around: point, radius: radius, from: 47, to: 133, steps: 8))
                dash(groove, width: 1.3)
            }

        case .bricks:
            // During an act, the packets fall.
            let fall = 1.6 * wave
            for (x, height) in [(-4.5, 8.0), (0.0, 4.0), (4.5, 0.0)] as [(CGFloat, CGFloat)] {
                let foot = max(height - fall, 0)
                box((x - 2)...(x + 2), foot...(foot + 4), depth: 0...4)
            }

        case .cross:
            let shake = act([-1, 1, -1, 1, -1, 1, -1, 1, 0], rest: 0)
            rod(line(at(-4.5 + shake, 1.5), at(4.5 + shake, 10.5)), width: 2.6)
            rod(line(at(-4.5 + shake, 10.5), at(4.5 + shake, 1.5)), width: 2.6)

        case .warning:
            let hop = 2 * wave
            prism([front(0, 13.5 + hop), front(8, hop), front(-8, hop)], depth: 0...4)
            dash(line(at(0, 9.2 + hop), at(0, 5.2 + hop)), width: 1.8)
            dot(at(0, 2.6 + hop), 1.1)

        case .question:
            orb(at(0, 6), 6)
            graphics.draw(
                Text("?").font(.system(size: 9 * scale, weight: .heavy, design: .rounded)).foregroundStyle(ink.mark),
                at: at(0, 6), anchor: .center
            )

        case .moon:
            // The outline of a crescent: an arc of a circle, and then an arc of a second circle that is cut
            // out of it.
            let axis: CGFloat = 0.45, half: CGFloat = 1.05, radius: CGFloat = 6.5
            let center = CGPoint(x: -0.5, y: 6.5)
            let cut = CGPoint(x: center.x + 4.4 * cos(axis), y: center.y + 4.4 * sin(axis))
            let horn = CGPoint(x: center.x + radius * cos(axis + half), y: center.y + radius * sin(axis + half))
            let cutRadius = hypot(horn.x - cut.x, horn.y - cut.y)
            let cutHalf = atan2(horn.y - cut.y, horn.x - cut.x) - axis
            var crescent: [CGPoint] = []
            for index in 0...14 {
                let angle = axis + half + (2 * .pi - 2 * half) * CGFloat(index) / 14
                crescent.append(front(center.x + radius * cos(angle), center.y + radius * sin(angle)))
            }
            for index in 1..<10 {
                let angle = axis - cutHalf - (2 * .pi - 2 * cutHalf) * CGFloat(index) / 10
                crescent.append(front(cut.x + cutRadius * cos(angle), cut.y + cutRadius * sin(angle)))
            }
            prism(crescent, depth: 0...3)

        case .pause:
            // Two lines connect the bars to the line of the event.
            var bridle = Path()
            for x: CGFloat in [-3.25, 3.25] {
                bridle.move(to: at(0, 0, depth: 2))
                bridle.addLine(to: at(x, 3, depth: 2))
            }
            graphics.stroke(bridle, with: .color(ink.line), style: GraphicsContext.edge(edge))
            box(-5...(-1.5), 3...14, depth: 0...4)
            box(1.5...5, 3...14, depth: 0...4)

        case .play:
            // The lower side crosses the middle of the base, where the line of the event ends.
            prism([front(-4.5, 9), front(6, 3.25), front(-4.5, -2.5)], depth: 0...4)

        case .lock(let isOpen):
            // The shackle is behind the body. In an open lock, one of its ends is in the body and the other
            // one is beside it.
            let body: CGFloat = isOpen ? -2.5 : 0
            let ends: ClosedRange<CGFloat> = isOpen ? 0.7...7.1 : -3.2...3.2
            let bend: CGFloat = isOpen ? 11.5 : 10
            var shackle = Path()
            shackle.move(to: at(ends.lowerBound, 7, depth: 2))
            shackle.addLine(to: at(ends.lowerBound, bend, depth: 2))
            shackle.addArc(
                center: at(ends.lowerBound + 3.2, bend, depth: 2), radius: 3.2 * scale,
                startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false
            )
            shackle.addLine(to: at(ends.upperBound, isOpen ? 8 : 7, depth: 2))
            rod(shackle, width: 1.8)
            box((body - 5.5)...(body + 5.5), 0...7.5, depth: 0...4)
            dot(at(body, 3.8), 1.2)

        case .wrench:
            prism([
                front(-1.6, 0), front(1.6, 0), front(1.6, 6.4), front(4.5, 8.6), front(4.5, 12), front(2, 14),
                front(2, 10), front(-2, 10), front(-2, 14), front(-4.5, 12), front(-4.5, 8.6), front(-1.6, 6.4),
            ], depth: 0...4)

        case .gauge:
            let dial = (0...12).map { index -> CGPoint in
                let angle = CGFloat.pi - CGFloat.pi * CGFloat(index) / 12
                return front(7.5 * cos(angle), 7.5 * sin(angle))
            }
            prism(dial, depth: 0...4)
            // During an act, the needle swings.
            let swing = act([0.9, 0.2, -0.5, 0.9, 0.2, -0.5, 0.9, 0.2, 0.5], rest: 0.6)
            dash(line(at(0, 1.2), at(5.3 * sin(swing), 1.2 + 5.3 * cos(swing))), width: 1.5)
            dot(at(0, 1.2), 1.2)

        case .pushpin:
            // A tilted pin, which consists of the needle, the grip and the cap. The point of the needle is on
            // the base.
            let angle: CGFloat = -0.52
            func leaning(_ x: CGFloat, _ height: CGFloat) -> CGPoint {
                at(x * cos(angle) - height * sin(angle), x * sin(angle) + height * cos(angle))
            }
            rod(line(leaning(0, 0), leaning(0, 5.4)), width: 0.8)
            prism(
                [leaning(-1.8, 5.4), leaning(1.8, 5.4), leaning(2.8, 10.2), leaning(-2.8, 10.2)].map { point in
                    stage.point(point, atDepth: 0.4 * scale)
                },
                depth: 0...2.7
            )
            prism(
                [leaning(-4.6, 10.2), leaning(4.6, 10.2), leaning(4.6, 13.4), leaning(-4.6, 13.4)],
                depth: 0...3.5
            )

        case .dot:
            orb(at(0, 4.5), 4.5)
        }
    }
}
