import SwiftUI

/// A name and its value, shown as one row of `Facts`.
struct Fact: Identifiable {
    let name: String
    let value: String

    var id: String { name }

    /// Returns nil if the value is unknown. `Facts` omits such rows.
    init?(_ name: String, _ value: String?) {
        guard let value, !value.isEmpty else {
            return nil
        }
        self.name = name
        self.value = value
    }
}

/// Facts in two columns, with the names on the left and the values on the right.
struct Facts: View {
    let facts: [Fact]

    init(_ facts: [Fact?]) {
        self.facts = facts.compactMap { fact in fact }
    }

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 6) {
            ForEach(facts) { fact in
                GridRow {
                    Text(fact.name)
                        .foregroundStyle(.secondary)
                    Text(fact.value)
                        .textSelection(.enabled)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}
