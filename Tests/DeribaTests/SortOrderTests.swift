import Foundation
@testable import Deriba
import Testing

/// Tests the order of the rows after a click on a column title.
struct SortOrderTests {
    private struct Row: Identifiable {
        let id: String
        let median: Double
        let jitter: Double
        let loss: Double
    }

    private let rows = [
        Row(id: "slow", median: 90, jitter: 9, loss: 0),
        Row(id: "usual", median: 40, jitter: 4, loss: 0),
        Row(id: "fast", median: 5, jitter: 1, loss: 0),
    ]
    private let median = KeyPathComparator(\Row.median, order: .reverse)
    private let jitter = KeyPathComparator(\Row.jitter, order: .reverse)
    private let loss = KeyPathComparator(\Row.loss, order: .reverse)

    @Test("The first click on a column that has the same order turns the rows around")
    func sameOrder() {
        let order = SortOrder.visibleChange(of: rows, from: [median], to: [jitter, median])
        #expect(order.map(\.keyPath) == [jitter.keyPath, median.keyPath])
        #expect(rows.sorted(using: order).map(\.id) == ["fast", "usual", "slow"])
    }

    @Test("A click that changes the rows keeps its direction")
    func otherOrder() {
        let mixed = rows.sorted { first, second in first.id < second.id }
        let name = KeyPathComparator(\Row.id)
        #expect(SortOrder.visibleChange(of: mixed, from: [name], to: [median, name]) == [median, name])
    }

    @Test("A second click on a column keeps its direction, and so does a column of equal values")
    func noOtherOrder() {
        let ascending = KeyPathComparator(\Row.loss)
        #expect(SortOrder.visibleChange(of: rows, from: [loss], to: [ascending]) == [ascending])
        #expect(SortOrder.visibleChange(of: rows, from: [median], to: [loss, median]) == [loss, median])
    }
}
