import SwiftUI

/// The numbers of a dashboard tile: the first rows of a reading. They replace the value axis and the labels
/// that the graph has on its page.
struct TileReadout: View {
    /// A fixed height, so that the plot does not move when the numbers change.
    static let height: CGFloat = 40
    /// The space above the numbers of a full-width row for the name of its host.
    static let titleHeight: CGFloat = 22
    private static let largestRowCount = 3

    let reading: GraphReading?

    /// The size of the plot below the numbers.
    static func plotSize(in size: CGSize) -> CGSize {
        CGSize(width: size.width, height: max(size.height - height, 1))
    }

    var body: some View {
        ReadoutColumns(count: Self.largestRowCount) {
            if let reading {
                ForEach(reading.rows.prefix(Self.largestRowCount), id: \.name) { row in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(row.value)
                            .font(.title3.weight(.semibold))
                            .monospacedDigit()
                        HStack(spacing: 4) {
                            if let swatch = row.swatch {
                                Rectangle()
                                    .fill(swatch)
                                    .frame(width: 7, height: 7)
                            }
                            Text(row.name)
                                .font(.subheadline)
                        }
                    }
                }
                if reading.rows.isEmpty, let note = reading.notes.first {
                    Text(note)
                        .font(.callout)
                }
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: Self.height, alignment: .topLeading)
        // The plot provides these values to VoiceOver.
        .accessibilityHidden(true)
    }
}

/// Arranges texts in columns of equal width, so that a number stays in place when another one changes. A text
/// wider than its column shifts the next one. Texts that do not fit are omitted and never truncated.
struct ReadoutColumns: Layout {
    let count: Int
    var gap: CGFloat = 10

    /// The x-coordinates of the columns that fit.
    static func starts(ofWidths widths: [CGFloat], in width: CGFloat, count: Int, gap: CGFloat) -> [CGFloat] {
        let pitch = (width + gap) / CGFloat(max(count, 1))
        var starts: [CGFloat] = []
        var end: CGFloat = 0
        for (index, needed) in widths.enumerated() {
            let start = index == 0 ? 0 : max(CGFloat(index) * pitch, end + gap)
            guard index == 0 || start + needed <= width else {
                // All columns can still fit if they do not have the same width.
                let total = widths.reduce(0, +) + gap * CGFloat(widths.count - 1)
                if total <= width {
                    return widths.indices.map { index in widths[..<index].reduce(0, +) + gap * CGFloat(index) }
                }
                break
            }
            starts.append(start)
            end = start + needed
        }
        return starts
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let height = subviews.map { subview in subview.sizeThatFits(.unspecified).height }.max() ?? 0
        return CGSize(width: proposal.width ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { subview in subview.sizeThatFits(.unspecified) }
        let starts = Self.starts(ofWidths: sizes.map(\.width), in: bounds.width, count: count, gap: gap)
        for (index, subview) in subviews.enumerated() {
            if index < starts.count {
                subview.place(at: CGPoint(x: bounds.minX + starts[index], y: bounds.minY), proposal: ProposedViewSize(sizes[index]))
            } else {
                // SwiftUI requires a position for every subview, so omitted ones are placed outside the
                // visible area.
                subview.place(at: CGPoint(x: -10_000, y: -10_000), proposal: .zero)
            }
        }
    }
}

/// Places two views side by side with widths in the golden ratio, the narrower one first.
struct GoldenColumns: Layout {
    var gap: CGFloat = 16

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let second = ((bounds.width - gap) / .goldenRatio).rounded()
        let widths = [bounds.width - gap - second, second]
        for (subview, (x, width)) in zip(subviews, zip([bounds.minX, bounds.maxX - second], widths)) {
            subview.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: width, height: bounds.height))
        }
    }
}

extension CGFloat {
    static let goldenRatio: CGFloat = 1.618_034
}
