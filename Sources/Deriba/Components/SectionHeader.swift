import SwiftUI

/// The title of a graph or of another section of a page.
struct SectionHeader: View {
    let title: String
    /// Additional information, such as the host of a target.
    var detail: String?
    /// A problem that can appear and disappear. It is on the same line as the title, so that the content
    /// below does not move. Help tags show the full text of `detail` and `problem`, which can be truncated.
    var problem: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .layoutPriority(1)
            if let detail {
                Text(detail)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(detail)
            }
            if let problem {
                ProblemLabel(problem)
                    .lineLimit(1)
                    // The symbol is slightly taller than the line and would increase its height.
                    .padding(.vertical, -1)
                    .help(SentenceText.complete(problem))
            }
        }
    }
}
