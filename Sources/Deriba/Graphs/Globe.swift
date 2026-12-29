import SwiftUI

extension FigurePen {
    /// A target on the internet: a desk globe in a half ring, tilted like the axis of the earth.
    ///
    /// In its act, the globe makes one turn to the east and slows down until it is at rest. The stand does
    /// not move.
    func globe() {
        let depth: CGFloat = 7
        let tilt = World.tilt
        // The ring extends further to the right than the globe extends to the left, so the foot is left of
        // the middle.
        let center: (x: CGFloat, height: CGFloat) = (-1.6, 15.6)
        drum(x: center.x, radius: 6.6, height: 1.6...3, depth: depth)
        drum(x: center.x, radius: 2.2, height: 3...4.4, depth: depth)
        let ring: CGFloat = 11
        var arm = Path()
        arm.addLines(arc(around: center, radius: ring, from: 84 - tilt, to: -84 - tilt, steps: 36, depth: depth))
        rod(arm, width: 1.3)
        // The pins at the poles. The upper one extends beyond the ring, as a screw that holds the globe.
        for (pole, end) in [(90 - tilt, 12.2), (-90 - tilt, 11)] as [(Double, CGFloat)] {
            let turn = CGFloat(Angle.degrees(pole).radians)
            func pin(_ distance: CGFloat) -> CGPoint {
                at(center.x + distance * cos(turn), center.height + distance * sin(turn), depth: depth)
            }
            rod(line(pin(8), pin(end)), width: 1.3)
        }
        world(at: at(center.x, center.height, depth: depth), radius: 8.6, tilt: tilt)
    }

    /// The globe without its stand.
    func world(at center: CGPoint, radius: CGFloat, tilt: Double = World.tilt) {
        let turn = act([76, 142, 200, 249, 289, 320, 342, 356, 360], rest: 0, end: 360)
        let radius = radius * scale
        let toBall = CGAffineTransform(translationX: center.x, y: center.y).scaledBy(x: radius, y: radius * grown)
        let ball = Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)).applying(toBall)
        let lands = World.lands(facing: World.home - turn, tilt: tilt).applying(toBall)
        graphics.drawLayer { layer in
            layer.clip(to: ball)
            // The sea in the shade, the sea in the light, and the land.
            layer.fill(ball, with: .color(ink.body))
            layer.fill(Path(ellipseIn: CGRect(x: -1.24, y: -1.22, width: 2, height: 2)).applying(toBall), with: .color(ink.lid))
            layer.fill(lands, with: .color(ink.flank))
        }
        graphics.stroke(ball, with: .color(ink.deep), style: GraphicsContext.edge(edge))
    }
}

/// Coarse outlines of the land areas, and their orthographic projection onto a ball.
enum World {
    /// The tilt of the earth's axis, in degrees.
    static let tilt = 23.4
    /// The latitude in the middle of the visible side, in degrees.
    private static let view = 12.0

    /// The longitude in the middle of the visible side at rest. Of three sides with much land, it is the one
    /// closest to the time zone of this Mac.
    static let home = side(of: .current)

    static func side(of zone: TimeZone) -> Double {
        // 240 seconds of time difference correspond to one degree of longitude.
        let longitude = (Double(zone.secondsFromGMT()) - zone.daylightSavingTimeOffset()) / 240
        return [-85, 18, 115].min { first, second in abs(first - longitude) < abs(second - longitude) } ?? 18
    }

    /// The corners of each land area: longitude and latitude in degrees.
    private static let corners: [[(Double, Double)]] = [
        // Africa and Arabia, without the narrow Red Sea
        [
            (-17, 15), (-13, 27), (-6, 35), (10, 36), (20, 31), (34, 31), (40, 38), (54, 30), (59, 22), (52, 15), (44, 11), (51, 11), (41, -3), (40, -15),
            (33, -27), (26, -34), (18, -34), (12, -17), (9, 3), (-8, 5),
        ],
        // Europe and Asia
        [
            (-10, 37), (-10, 44), (-2, 45), (-4, 50), (8, 55), (5, 61), (14, 68), (26, 71), (44, 67), (68, 71), (80, 73), (104, 77), (140, 73),
            (180, 69), (188, 66), (163, 59), (157, 51), (153, 59), (137, 54), (140, 47), (129, 41), (126, 35), (121, 38), (121, 29), (108, 20), (108, 10),
            (101, 12), (103, 2), (97, 10), (91, 22), (80, 14), (77, 8), (72, 20), (60, 26), (50, 28), (36, 38), (27, 38), (22, 40), (14, 44), (4, 43), (-2, 37),
        ],
        // Australia
        [(114, -22), (130, -12), (136, -12), (140, -17), (143, -11), (153, -27), (147, -38), (131, -32), (116, -34)],
        // North America
        [
            (-168, 66), (-156, 71), (-125, 70), (-95, 71), (-82, 68), (-94, 60), (-80, 52), (-76, 62), (-57, 52), (-66, 45), (-76, 35), (-81, 25), (-84, 30), (-97, 27),
            (-96, 19), (-88, 21), (-84, 10), (-78, 8), (-95, 15), (-105, 20), (-118, 34), (-124, 47), (-135, 58), (-152, 60), (-164, 55),
        ],
        // Greenland
        [(-45, 60), (-53, 67), (-68, 77), (-35, 83), (-20, 78), (-24, 69)],
        // South America
        [(-78, 8), (-62, 10), (-50, 1), (-35, -7), (-39, -16), (-48, -27), (-58, -37), (-68, -53), (-74, -50), (-71, -19), (-81, -5)],
        // Large islands: Britain and Ireland, Japan, Borneo and Sumatra, New Guinea, Madagascar, New Zealand
        [(-10, 52), (-7, 57), (-3, 59), (1, 52), (-5, 50)],
        [(130, 31), (131, 35), (138, 38), (141, 45), (146, 43), (141, 35), (135, 33)],
        [(95, 6), (104, 0), (109, 2), (117, 7), (118, 0), (115, -4), (106, -7), (101, -3)],
        [(131, 0), (141, -2), (151, -10), (138, -9)],
        [(44, -24), (44, -16), (50, -13), (47, -26)],
        [(166, -46), (172, -40), (173, -34), (179, -38), (171, -46)],
        // Antarctica
        [(-180, -72), (-120, -73), (-60, -67), (0, -70), (60, -67), (120, -66), (180, -72), (180, -90), (-180, -90)],
    ]

    /// The land areas on the visible side of a ball with radius 1 around the origin. `longitude` is in the
    /// middle of the visible side, and the axis leans to the right by `tilt`.
    static func lands(facing longitude: Double, tilt: Double) -> Path {
        var lands = Path()
        for land in corners {
            var outline: [CGPoint] = []
            var isSeen = false
            for (index, corner) in land.enumerated() {
                let next = land[(index + 1) % land.count]
                let steps = max(Int((max(abs(next.0 - corner.0), abs(next.1 - corner.1)) / 8).rounded(.up)), 1)
                for step in 0..<steps {
                    let part = Double(step) / Double(steps)
                    let place = place(corner.0 + (next.0 - corner.0) * part, corner.1 + (next.1 - corner.1) * part, facing: longitude, tilt: tilt)
                    isSeen = isSeen || place.isSeen
                    outline.append(place.point)
                }
            }
            if isSeen {
                lands.addLines(outline)
                lands.closeSubpath()
            }
        }
        return lands
    }

    /// Projects a point of the globe. A point behind the horizon is moved to the horizon, so that the outline
    /// of a land area ends there.
    private static func place(_ longitude: Double, _ latitude: Double, facing middle: Double, tilt: Double) -> (point: CGPoint, isSeen: Bool) {
        let turn = Angle.degrees(longitude - middle).radians, up = Angle.degrees(latitude).radians, view = Angle.degrees(view).radians
        let x = cos(up) * sin(turn)
        let ahead = cos(up) * cos(turn)
        let y = sin(up) * cos(view) - ahead * sin(view)
        let near = sin(up) * sin(view) + ahead * cos(view)
        let toHorizon = near >= 0 ? 1 : 1 / max(hypot(x, y), 0.001)
        let lean = Angle.degrees(tilt).radians
        return (
            CGPoint(x: (x * cos(lean) + y * sin(lean)) * toHorizon, y: (x * sin(lean) - y * cos(lean)) * toHorizon),
            near >= 0
        )
    }
}
