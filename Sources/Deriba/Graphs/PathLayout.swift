import SwiftUI

/// The positions of the cards in the flat Path graph for one size of the drawing.
///
/// The columns follow the path of a packet. The cards of a column form a vertically centered stack. If a
/// column has many places, its cards become lower, and further places form additional stacks to the right.
struct PathLayout {
    static let lineWidth: CGFloat = 2.5
    /// The minimum height of a card with the state below the name.
    static let twoLinesHeight: CGFloat = 36
    /// The minimum width of a card with a figure. The longest state, "Not Responding", still fits.
    static let widthWithFigure: CGFloat = 134
    private static let tallestCard: CGFloat = 48
    /// The maximum number of cards in a stack.
    private static let rowsBelowEachOther = 7
    private static let gap: CGFloat = 6
    /// The minimum distance between two columns, with room for the gap in a broken line.
    private static let columnGap: CGFloat = 48
    /// The maximum width of a card. The last column has the longest names.
    private static let widest: (card: CGFloat, lastCard: CGFloat) = (220, 300)

    let columnCount: Int
    /// Either all cards have figures or none.
    let hasFigures: Bool
    /// The cards of each column, in the order of its rows.
    private let cards: [[CGRect]]

    /// The line to a place: from the previous column to the branch, vertically to the row of the place, and
    /// then to its card.
    struct Way {
        let start: CGPoint
        let branch: CGPoint
        let turn: CGPoint
        let end: CGPoint
    }

    init(_ tokens: [PathDrawing.Token], in size: CGSize) {
        let columnCount = (tokens.map(\.column).max() ?? 0) + 1
        self.columnCount = columnCount
        // Leaves room for the edges of the cards.
        let room = CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1)
        let free = max(room.width - Self.columnGap * CGFloat(columnCount - 1), 1)
        let counts = (0..<columnCount).map { column in tokens.count { token in token.column == column } }
        let stackCounts = counts.map(Self.stackCount)
        // The last column gets a third more width for its long names. A column with several stacks gets even
        // more.
        let shares = stackCounts.enumerated().map { column, stackCount in
            stackCount > 1 ? CGFloat(stackCount + 1) : column == columnCount - 1 ? 4 / 3 : 1
        }
        let share = free / shares.reduce(0, +)
        let widths = zip(shares, stackCounts).enumerated().map { column, entry in
            min(share * entry.0, (column == columnCount - 1 ? Self.widest.lastCard : Self.widest.card) * CGFloat(max(entry.1, 1)))
        }
        // The lines between the columns get the remaining width.
        let between = columnCount > 1 ? (room.width - widths.reduce(0, +)) / CGFloat(columnCount - 1) : 0
        var x = room.minX
        cards = zip(counts, widths).map { count, width in
            defer { x += width + between }
            return Self.cards(count, x: x, width: width, room: room)
        }
        hasFigures = cards.joined().allSatisfy { card in card.width >= Self.widthWithFigure }
    }

    /// The number of stacks for `count` places.
    private static func stackCount(_ count: Int) -> Int {
        (count + rowsBelowEachOther - 1) / rowsBelowEachOther
    }

    private static func cards(_ count: Int, x: CGFloat, width: CGFloat, room: CGRect) -> [CGRect] {
        guard count > 0 else {
            return []
        }
        let stackCount = stackCount(count)
        let rowCount = (count + stackCount - 1) / stackCount
        let height = min((room.height - gap * CGFloat(rowCount - 1)) / CGFloat(rowCount), tallestCard).rounded(.down)
        let top = (room.midY - (height * CGFloat(rowCount) + gap * CGFloat(rowCount - 1)) / 2).rounded()
        let stackWidth = (width - gap * CGFloat(stackCount - 1)) / CGFloat(stackCount)
        return (0..<count).map { index in
            CGRect(
                x: x + (stackWidth + gap) * CGFloat(index / rowCount), y: top + (height + gap) * CGFloat(index % rowCount),
                width: stackWidth, height: height
            )
        }
    }

    func card(of token: PathDrawing.Token) -> CGRect {
        cards[token.column][token.row]
    }

    /// The line to a place. It is nil for a place on this Mac and for a card outside the first stack of its
    /// column.
    func way(to token: PathDrawing.Token) -> Way? {
        guard token.column > 0, let before = cards[token.column - 1].first else {
            return nil
        }
        let card = card(of: token)
        guard card.minX == cards[token.column][0].minX else {
            return nil
        }
        // The line starts to the right of all stacks of the previous column.
        let start = cards[token.column - 1].map(\.maxX).max() ?? before.maxX
        let branchX = ((start + card.minX) / 2).rounded()
        return Way(
            start: CGPoint(x: start, y: before.midY),
            branch: CGPoint(x: branchX, y: before.midY),
            turn: CGPoint(x: branchX, y: card.midY),
            end: CGPoint(x: card.minX, y: card.midY)
        )
    }

    /// The point at a fraction of the length of a line, or nil for a line of length 0.
    static func point(on points: [CGPoint], atPart part: Double) -> CGPoint? {
        let steps = zip(points, points.dropFirst()).map { start, end in
            (start: start, end: end, length: hypot(end.x - start.x, end.y - start.y))
        }
        var left = steps.reduce(0) { sum, step in sum + step.length } * min(max(part, 0), 1)
        for step in steps where step.length > 0 {
            if left <= step.length {
                let share = left / step.length
                return CGPoint(
                    x: step.start.x + (step.end.x - step.start.x) * share, y: step.start.y + (step.end.y - step.start.y) * share
                )
            }
            left -= step.length
        }
        return nil
    }
}
