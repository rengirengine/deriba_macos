import SwiftUI

/// The report about the outages for the internet provider. The deriba program creates the text, and the user
/// can copy, save or share it.
struct ProviderReportSheet: View {
    /// The width for the lines of the report, which have at most 100 characters. A window with a visible
    /// sidebar is at least as wide.
    nonisolated static let width: CGFloat = 820

    /// The sheet is narrower if `width` does not fit in the window. The report then scrolls horizontally.
    var sheetWidth: CGFloat = width

    nonisolated static func width(inWindowOfWidth windowWidth: CGFloat) -> CGFloat {
        windowWidth >= width ? width : PageSize.smallestWidth
    }

    @Environment(\.dismiss) private var dismiss
    @State private var export: ExportedFile?
    @State private var exportProblem: String?
    @State private var choosesPeriod = false

    var body: some View {
        Loaded(id: "provider report") { retro, window in
            try await retro.outagesReport(window)
        } content: { state in
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Report for Your Internet Provider")
                        .font(.headline)
                    Spacer()
                    // The sheet covers the toolbar, so the user changes the time window here.
                    TimeWindowPicker(choosesPeriod: $choosesPeriod)
                        .labelsHidden()
                }
                Text("Deriba lists only the outages and the periods of packet loss whose cause was outside your local network.")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                LoadStateView(state: state) { report in
                    // The report contains tables, whose columns require a monospaced font.
                    ScrollView([.vertical, .horizontal]) {
                        Text(report)
                            .font(.callout.monospaced())
                            .textSelection(.enabled)
                            .padding(10)
                    }
                    // Aligns a report that is shorter than its frame with the top.
                    .defaultScrollAnchor(.topLeading)
                    .background(.background.secondary, in: .rect(cornerRadius: 6))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack {
                    if let report = state.value {
                        ShareLink(item: report)
                        CopyButton(text: report)
                        Button("Save…") {
                            export = ExportedFile(text: report, fileName: "Outage Report")
                        }
                    }
                    Spacer()
                    Button("Done") {
                        dismiss()
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .scenePadding()
            // In a short window, the height of the sheet shrinks.
            .frame(width: sheetWidth)
            .frame(minHeight: 360, idealHeight: 520, maxHeight: 520)
        }
        .savePanel(for: $export, problem: $exportProblem, titleOfProblem: "The Report Was Not Saved")
    }
}
