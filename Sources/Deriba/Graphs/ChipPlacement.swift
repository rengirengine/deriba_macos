import SwiftUI

/// Positions the playhead label (`BladeChip`) beside the playhead marker. The labels of single shapes use
/// `PieceChipPlacement`.
///
/// `places` contains the possible positions in order of preference. Each position is moved into the drawing
/// if necessary. If the label would cover an area to avoid, a position just beyond this area is also
/// considered.
///
/// The label is placed at the position with the lowest cost. The cost is the size of the covered areas
/// multiplied by their weights, plus the distance from the subject multiplied by `distanceWeight`. Covering
/// the subject or extending below the drawing has the highest weight.
struct ChipPlacement: Layout {
    /// A possible position of the label.
    struct Place: Sendable {
        let point: CGPoint
        /// The point of the label that is placed at `point`, such as `.topLeading` for a label to the right
        /// of the point.
        let anchor: UnitPoint
    }

    /// An area that the label should not cover. The cost is the size of the covered part multiplied by the
    /// weight.
    struct Area: Sendable {
        let rect: CGRect
        let weight: CGFloat
    }

    /// A position relative to the subject and not to the drawing. It remains equal while the label moves with
    /// the subject and changes when the label has to jump.
    struct Spot: Hashable {
        /// The index in `places`.
        let place: Int
        /// The index in `avoid` of the area that the label was moved past, or nil.
        var area: Int?
    }

    /// The weight of the covered part of the subject.
    static let subjectWeight: CGFloat = 50
    /// The cost of one point of distance from the subject, in square points.
    static let distanceWeight: CGFloat = 6
    /// Costs that differ by less than this value are treated as equal.
    static let tieTolerance: CGFloat = 0.01
    /// The distance between the label and an area that it was moved past.
    static let slideGap: CGFloat = 4

    let places: [Place]
    /// The area that the label describes: the playhead marker.
    let subject: CGRect
    var avoid: [Area] = []

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let chip = subviews.first else {
            return
        }
        let size = chip.sizeThatFits(.unspecified)
        let origin = origin(ofChipOfSize: size, in: bounds.size)
        chip.place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), proposal: ProposedViewSize(size))
    }

    func origin(ofChipOfSize chip: CGSize, in drawing: CGSize) -> CGPoint {
        stand(ofChipOfSize: chip, in: drawing).origin
    }

    /// Returns the position with the lowest cost and the top left corner of the label there. The label stays
    /// at `last` until another position costs less than half as much. This prevents it from jumping back and
    /// forth between two similar positions.
    func stand(ofChipOfSize chip: CGSize, in drawing: CGSize, after last: Spot? = nil) -> (spot: Spot?, origin: CGPoint) {
        var best: (spot: Spot, origin: CGPoint, cost: CGFloat)?
        var kept: (spot: Spot, origin: CGPoint, cost: CGFloat)?
        for (index, place) in places.enumerated() {
            let asked = CGPoint(x: place.point.x - place.anchor.x * chip.width, y: place.point.y - place.anchor.y * chip.height)
            let spots = [(spot: Spot(place: index), x: asked.x)] + slides(of: CGRect(origin: asked, size: chip), at: place)
                .map { slide in (Spot(place: index, area: slide.area), slide.x) }
            for (spot, x) in spots {
                let origin = CGPoint(
                    x: min(max(x, 0), max(drawing.width - chip.width, 0)),
                    y: min(max(asked.y, 0), max(drawing.height - chip.height, 0))
                )
                // A label taller than the drawing covers the content below, such as the caption. This part
                // has the same weight as the subject.
                let cost = cost(of: CGRect(origin: origin, size: chip))
                    + max(chip.height - drawing.height, 0) * chip.width * Self.subjectWeight
                // With equal costs, the earlier position is preferred. The tolerance prevents rounding errors
                // from moving the label.
                if best == nil || cost < best!.cost - Self.tieTolerance {
                    best = (spot, origin, cost)
                }
                if spot == last {
                    kept = (spot, origin, cost)
                }
            }
        }
        if let kept, let best, kept.cost <= 2 * best.cost {
            return (kept.spot, kept.origin)
        }
        return (best?.spot, best?.origin ?? .zero)
    }

    /// The x-coordinates of a label that is moved away from its subject, just beyond each area that it would
    /// cover.
    private func slides(of rect: CGRect, at place: Place) -> [(area: Int, x: CGFloat)] {
        avoid.enumerated().compactMap { index, area in
            guard area.rect.intersects(rect) else {
                return nil
            }
            if place.anchor.x <= 0 {
                return (index, area.rect.maxX + Self.slideGap)
            }
            if place.anchor.x >= 1 {
                return (index, area.rect.minX - Self.slideGap - rect.width)
            }
            return nil
        }
    }

    private func cost(of rect: CGRect) -> CGFloat {
        func covered(_ area: CGRect) -> CGFloat {
            let common = area.intersection(rect)
            return common.isNull ? 0 : common.width * common.height
        }
        let distance = max(subject.minX - rect.maxX, rect.minX - subject.maxX, 0)
            + max(subject.minY - rect.maxY, rect.minY - subject.maxY, 0)
        return covered(subject) * Self.subjectWeight
            + avoid.reduce(0) { sum, area in sum + covered(area.rect) * area.weight }
            + Self.distanceWeight * distance
    }
}
