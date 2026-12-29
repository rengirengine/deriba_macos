import SwiftUI

/// The event icons that a plot draws. The legend cannot derive them from the events, because the plot
/// replaces several overlapping icons with one (`PlotPinGroup`).
struct DrawnEventFigures: PreferenceKey {
    static let defaultValue: [Figure] = []

    static func reduce(value: inout [Figure], nextValue: () -> [Figure]) {
        value += nextValue()
    }
}

/// The legend for the event icons above a graph, shown beside its title. It contains only the icons that the
/// graph currently shows (`DrawnEventFigures`).
struct EventLegend: View {
    /// The same figure can occur several times.
    let figures: [Figure]
    let context: GraphContext

    /// A fixed order, so that the entries do not swap places when another event occurs.
    private static let allFigures: [Figure] = [
        .pushpin, .moon, .pause, .play, .world, .waves, .lock(isOpen: false), .lock(isOpen: true), .wrench, .gauge, .dot,
    ]

    /// The figures in the order of the legend, without duplicates.
    static func order(_ figures: [Figure]) -> [Figure] {
        let shown = Set(figures)
        return allFigures.filter(shown.contains)
    }

    /// The figures in the legend with their names.
    static func entries(for figures: [Figure]) -> [(figure: Figure, word: String)] {
        order(figures).compactMap { figure in figure.eventWord.map { word in (figure, word) } }
    }

    var body: some View {
        LinesOfWords {
            ForEach(Self.entries(for: figures), id: \.word) { entry in
                HStack(spacing: 5) {
                    EventFigure(figure: entry.figure, context: context)
                    Text(entry.word)
                        .font(.subheadline)
                }
                .lineLimit(1)
                .fixedSize()
            }
        }
        .accessibilityHidden(true)
    }
}

/// Arranges the entries of a legend in as many lines as necessary. Without entries, it has the height of one
/// line.
struct LinesOfWords: Layout {
    private static let gap: CGFloat = 12
    private static let lineGap: CGFloat = 5
    private static let lineHeight: CGFloat = 14

    private func places(_ subviews: Subviews, in width: CGFloat) -> (places: [CGPoint], size: CGSize) {
        var places: [CGPoint] = []
        var size = CGSize(width: 0, height: Self.lineHeight)
        var next = CGPoint.zero
        for subview in subviews {
            let word = subview.sizeThatFits(.unspecified)
            if next.x > 0, next.x + word.width > width + 0.5 {
                next = CGPoint(x: 0, y: size.height + Self.lineGap)
            }
            places.append(next)
            size = CGSize(width: max(size.width, next.x + word.width), height: max(size.height, next.y + word.height))
            next.x += word.width + Self.gap
        }
        return (places, size)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        places(subviews, in: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, place) in zip(subviews, places(subviews, in: bounds.width).places) {
            subview.place(at: CGPoint(x: bounds.minX + place.x, y: bounds.minY + place.y), proposal: .unspecified)
        }
    }

    func explicitAlignment(
        of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) -> CGFloat? {
        subviews.first.map { subview in subview.dimensions(in: .unspecified)[guide] }
    }
}

/// Places the legend beside the title of a graph, or below it on a narrow page. The position of the legend
/// and the height of its line do not depend on the events, so the page does not move when an event appears or
/// disappears.
struct TitleAndLegend: Layout {
    /// The minimum width at which a title with a host and a problem fits beside the legend.
    static let smallestWidthForOneLine: CGFloat = 880
    private static let roomOfTitle: CGFloat = 430
    private static let gap: CGFloat = 16
    private static let lineGap: CGFloat = 6

    /// The positions of the title and the legend relative to the header.
    private func places(_ subviews: Subviews, in width: CGFloat) -> [CGRect] {
        guard let title = subviews.first else {
            return []
        }
        guard subviews.count > 1 else {
            return [frame(of: title, at: .zero, in: width)]
        }
        guard width >= Self.smallestWidthForOneLine else {
            let first = frame(of: title, at: .zero, in: width)
            return [first, frame(of: subviews[1], at: CGPoint(x: 0, y: first.maxY + Self.lineGap), in: width)]
        }
        let legend = subviews[1].dimensions(in: ProposedViewSize(width: width - Self.roomOfTitle, height: nil))
        let titleWidth = width - (legend.width > 0 ? legend.width + Self.gap : 0)
        let baseline = title.dimensions(in: ProposedViewSize(width: titleWidth, height: nil))[.firstTextBaseline]
        let legendY = max(baseline - legend[.firstTextBaseline], 0)
        return [
            frame(of: title, at: .zero, in: titleWidth),
            CGRect(x: width - legend.width, y: legendY, width: legend.width, height: legend.height),
        ]
    }

    private func frame(of subview: LayoutSubview, at origin: CGPoint, in width: CGFloat) -> CGRect {
        let height = subview.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        return CGRect(origin: origin, size: CGSize(width: width, height: height))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let width = proposal.width, width.isFinite else {
            return subviews.first?.sizeThatFits(proposal) ?? .zero
        }
        return CGSize(width: width, height: places(subviews, in: width).map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, place) in zip(subviews, places(subviews, in: bounds.width)) {
            subview.place(
                at: CGPoint(x: bounds.minX + place.minX, y: bounds.minY + place.minY),
                proposal: ProposedViewSize(width: place.width, height: nil)
            )
        }
    }
}

/// An event icon as drawn above the graph, for a line of text.
private struct EventFigure: View {
    let figure: Figure
    let context: GraphContext

    var body: some View {
        let reach = figure.eventReach(edge: context.inks.edgeWidth)
        let scale: CGFloat = 0.8
        let stage = context.finishedStage
        Canvas { graphics, size in
            let base = CGPoint(x: -reach.lowerBound * scale, y: size.height - 1)
            graphics.figure(
                figure, on: stage.point(base, atDepth: -figure.middleDepth * scale),
                scale: scale, ink: context.inks.slate, inks: context.inks, stage: stage
            )
        }
        .frame(width: (reach.upperBound - reach.lowerBound) * scale, height: 16)
        .alignmentGuide(.firstTextBaseline) { dimensions in dimensions.height - 2 }
        // The icon is taller than the line. The negative padding preserves the height of the line.
        .padding(.vertical, -3)
    }
}
