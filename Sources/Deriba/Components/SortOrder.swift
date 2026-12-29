import SwiftUI

/// Ensures that a click on a column header has a visible effect.
enum SortOrder {
    /// Returns the sort order after a click on a column header. `rows` are currently sorted by `before`, and
    /// `asked` is the order that the click requests.
    ///
    /// Two columns can produce the same order. Targets with a high median often have a high jitter, for
    /// example. The first click on the other column would then have no visible effect, so it sorts in the
    /// opposite direction.
    static func visibleChange<Row: Identifiable>(
        of rows: [Row], from before: [KeyPathComparator<Row>], to asked: [KeyPathComparator<Row>]
    ) -> [KeyPathComparator<Row>] {
        guard var column = asked.first, column.keyPath != before.first?.keyPath,
              rows.sorted(using: asked).map(\.id) == rows.map(\.id) else {
            return asked
        }
        column.order = column.order == .forward ? .reverse : .forward
        let reversed = [column] + asked.dropFirst()
        // If all rows have the same value, both directions produce the same order.
        return rows.sorted(using: reversed).map(\.id) == rows.map(\.id) ? asked : reversed
    }
}

extension Binding {
    /// The sort order of a table that currently shows `rows`. Changes go through `SortOrder.visibleChange`.
    @MainActor
    func changingRows<Row: Identifiable & Sendable>(_ rows: [Row]) -> Binding<Value> where Value == [KeyPathComparator<Row>] {
        Binding(
            get: { wrappedValue },
            set: { asked in wrappedValue = SortOrder.visibleChange(of: rows, from: wrappedValue, to: asked) }
        )
    }
}
