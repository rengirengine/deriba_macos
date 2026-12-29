import SwiftUI

/// Places the chip of a piece (`Piece`) above it, in the same layout pass that measures the chip.
///
/// The chip is centered. It can move sideways to avoid tags and taller pieces, but part of it remains above
/// the middle of the piece. If the drawing is too low, the chip extends beyond its upper edge, up to
/// `headroom`.
struct PieceChipPlacement: Layout {
    /// The distance of the chip from the top of its piece.
    static let gap: CGFloat = 8
    /// The distance of the chip from an area that it avoids.
    static let sideGap: CGFloat = 4
    /// How far a chip may extend above the drawing, over the title of the graph. The first graph of a page
    /// has 46 points above its drawing. The uppermost of them fade out below the toolbar (`PlacePage`), and
    /// the chip must not reach that area.
    static let titleHeight: CGFloat = 30
    /// The cost of each point between the middle of the chip and the middle of the piece. With this value, a
    /// chip moves sideways only if it would otherwise cover a large area.
    static let distanceWeight: CGFloat = 2.5

    /// The area of the piece that the chip describes.
    let piece: CGRect
    /// The areas of the tags and of the other pieces.
    var avoid: [ChipPlacement.Area] = []
    /// How far the chip may extend above the drawing.
    var headroom = Self.titleHeight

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

    /// The top left corner of a chip of the given size, in the coordinates
    /// of a drawing of the given size.
    func origin(ofChipOfSize chip: CGSize, in drawing: CGSize) -> CGPoint {
        let y = max(piece.minY - Self.gap - chip.height, -headroom)
        let centered = piece.midX - chip.width / 2
        let sides = avoid.flatMap { area in
            [area.rect.maxX + Self.sideGap, area.rect.minX - Self.sideGap - chip.width]
        }
        // The centered position comes first, because `min` returns the first of equal costs.
        let places = ([centered, piece.midX - chip.width, piece.midX] + sides)
            .map { x in min(max(x, piece.midX - chip.width), piece.midX) }
            .map { x in min(max(x, 0), max(drawing.width - chip.width, 0)) }
        let x = places.min { first, second in
            cost(of: CGRect(origin: CGPoint(x: first, y: y), size: chip)) < cost(of: CGRect(origin: CGPoint(x: second, y: y), size: chip))
        }
        return CGPoint(x: x ?? centered, y: y)
    }

    private func cost(of chip: CGRect) -> CGFloat {
        avoid.reduce(Self.distanceWeight * abs(chip.midX - piece.midX)) { sum, area in
            let common = area.rect.intersection(chip)
            return common.isNull ? sum : sum + common.width * common.height * area.weight
        }
    }
}
