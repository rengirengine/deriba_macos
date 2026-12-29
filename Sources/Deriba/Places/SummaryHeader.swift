import SwiftUI

/// The summary and the explanation of a diagnosis. The Overview page shows the current diagnosis, and the
/// Targets page shows the diagnosis of the time window.
struct SummaryHeader<Details: View>: View {
    let severity: Severity
    let summary: String
    var sentences: [String] = []
    @ViewBuilder let details: Details

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: severity.symbolName)
                .font(.largeTitle)
                .foregroundStyle(severity.color)
                .accessibilityLabel(severity.title)
            VStack(alignment: .leading, spacing: 10) {
                SentenceText(summary, font: .title2.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                ForEach(sentences, id: \.self) { sentence in
                    SentenceText(sentence)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                details
            }
            // Limits the lines to about 100 characters, as in the captions of the graphs.
            .frame(maxWidth: 680, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension SummaryHeader {
    /// Replaces paragraphs that name a command of Deriba with buttons (`Advice`).
    init<Below: View>(_ diagnosis: DiagnoseDocument, @ViewBuilder details: () -> Below) where Details == TupleView<(AdviceButtons, Below)> {
        let paragraphs = (diagnosis.explanation + diagnosis.observations).map { paragraph in Advice([paragraph]) }
        self.init(severity: diagnosis.severity, summary: diagnosis.summary, sentences: paragraphs.compactMap(\.paragraph)) {
            AdviceButtons(paragraphs.flatMap(\.actions))
            details()
        }
    }
}
