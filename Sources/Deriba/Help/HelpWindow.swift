import SwiftUI

struct HelpWindow: View {
    private let pages: [HelpPage]
    private let text: HelpText
    @State private var selection: String?

    init(isFromAppStore: Bool) {
        pages = HelpPage.pages(isFromAppStore: isFromAppStore)
        let website = isFromAppStore ? nil : WebsitePages.ofThisBuild(isFromAppStore: false)?.help
        text = HelpText(pages: Set(pages.map(\.name)), website: website)
        _selection = State(initialValue: pages.first?.name)
    }

    var body: some View {
        NavigationSplitView {
            List(pages, selection: $selection) { page in
                Text(page.title)
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 280)
        } detail: {
            if let page = pages.first(where: { page in page.name == selection }) {
                HelpPageView(page: page, text: text)
                    // Scrolls to the top when the user selects another page.
                    .id(page.name)
                    .navigationTitle(page.title)
            } else {
                ContentUnavailableView("Select a Help Page", systemImage: "questionmark.circle")
            }
        }
        .frame(minWidth: 620, minHeight: 360)
        .environment(\.openURL, OpenURLAction { link in
            guard let page = HelpText.page(of: link) else {
                return .systemAction
            }
            selection = page
            return .handled
        })
    }
}

struct HelpPageView: View {
    let page: HelpPage
    let text: HelpText

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(page.title)
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                ForEach(Array(page.blocks.enumerated()), id: \.offset) { _, block in
                    HelpBlock(block: block, text: text)
                }
            }
            .frame(maxWidth: 620, alignment: .leading)
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .textSelection(.enabled)
    }
}

private struct HelpBlock: View {
    let block: HelpPage.Block
    let text: HelpText

    var body: some View {
        switch block.kind {
        case .heading:
            Text(text.text(of: block.text ?? []))
                .font(.headline)
                .padding(.top, 10)
                .accessibilityAddTraits(.isHeader)
        case .paragraph, .quote:
            paragraph(block.text ?? [])
        case .code:
            Text(block.code ?? "")
                .font(.body.monospaced())
        case .list:
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array((block.items ?? []).enumerated()), id: \.offset) { index, item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(block.isOrdered == true ? "\(index + 1)." : "•")
                            .accessibilityHidden(block.isOrdered != true)
                        paragraph(item)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        case .table:
            table(block.rows ?? [])
        }
    }

    private func paragraph(_ spans: [HelpPage.Span]) -> some View {
        Text(text.text(of: spans))
            .fixedSize(horizontal: false, vertical: true)
    }

    private func table(_ rows: [[[HelpPage.Span]]]) -> some View {
        Grid(alignment: .topLeading, horizontalSpacing: 20, verticalSpacing: 8) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                GridRow {
                    ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                        paragraph(cell)
                            .bold(index == 0)
                    }
                }
                // VoiceOver reads a row as one element.
                .accessibilityElement(children: .combine)
                if index < rows.count - 1 {
                    Divider()
                }
            }
        }
    }
}
