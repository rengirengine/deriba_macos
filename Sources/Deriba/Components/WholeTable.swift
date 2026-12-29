import SwiftUI

/// The dimensions, in points, of a table that shows all of its rows inside a scrolling page.
enum TableMetrics {
    static let headerHeight: CGFloat = 28
    /// The space between the header and the first row.
    static let spaceAboveRows: CGFloat = 5
    static let rowHeight: CGFloat = 24
    /// Contains the space that macOS adds around the rows. In macOS 27.0, this is 5 points above and 10
    /// points below the rows.
    static let hiddenHeight: CGFloat = 24

    static func height(rowCount: Int) -> CGFloat {
        headerHeight + spaceAboveRows + CGFloat(max(rowCount, 1)) * rowHeight
    }
}

extension View {
    /// Gives a table the height of all its rows, for use in a scrolling page.
    ///
    /// The table has additional space below its last row. If the frame did not include this space, a click or
    /// a new sort order could scroll the table by a few points, although scrolling is disabled. The table is
    /// therefore taller than its rows. The excess is clipped, because macOS would draw the stripe of an empty
    /// row there.
    func showsWholeTable(rowCount: Int) -> some View {
        let height = TableMetrics.height(rowCount: rowCount)
        return scrollDisabled(true)
            .frame(height: height + TableMetrics.hiddenHeight)
            .frame(height: height, alignment: .top)
            .clipped()
    }
}
