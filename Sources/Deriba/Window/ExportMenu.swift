import SwiftUI

/// A graph of the current page that the user can export as a picture or as measurements.
struct ExportOffer: Hashable, Identifiable {
    let title: String
    /// It is nil while a live graph is moving.
    let picture: GraphPicture?
    /// It is nil for a graph whose measurements Deriba cannot export.
    let series: ExportedSeries?

    var id: String { "\(title) \(series?.fileName ?? "")" }

    /// Collects the offers of all graphs on a page in their order.
    struct Key: PreferenceKey {
        static let defaultValue: [ExportOffer] = []

        static func reduce(value: inout [ExportOffer], nextValue: () -> [ExportOffer]) {
            value += nextValue()
        }
    }
}

extension View {
    /// Adds a toolbar menu that exports the graphs of the page. The menu is missing on pages without such a
    /// graph.
    func exportsGraphs() -> some View {
        modifier(ExportMenu())
    }
}

private struct ExportMenu: ViewModifier {
    @Environment(AppModel.self) private var app
    @State private var offers: [ExportOffer] = []
    @State private var export: ExportedFile?
    @State private var problem: String?

    func body(content: Content) -> some View {
        content
            .onPreferenceChange(ExportOffer.Key.self) { [$offers] offers in
                $offers.wrappedValue = offers
            }
            .toolbar {
                if !offers.isEmpty {
                    ToolbarItem(placement: .primaryAction) {
                        menu
                    }
                }
            }
            .savePanel(for: $export, problem: $problem, titleOfProblem: "The Export Failed")
    }

    private var menu: some View {
        Menu("Export", systemImage: "square.and.arrow.up") {
            if offers.count == 1, let offer = offers.first {
                Section(offer.title) {
                    items(of: offer)
                }
            } else {
                ForEach(offers) { offer in
                    Menu(offer.title) {
                        items(of: offer)
                    }
                }
            }
        }
        .menuIndicator(.hidden)
        .help("Copy, share or save the graphs of this page, or export the measurements of \(app.navigation.timeWindow.phrase)")
    }

    @ViewBuilder
    private func items(of offer: ExportOffer) -> some View {
        if let picture = offer.picture {
            Button("Copy Picture", systemImage: "doc.on.doc") {
                picture.copy()
            }
            ShareLink("Share Picture…", item: picture, preview: SharePreview(offer.title))
            Button("Save Picture…", systemImage: "photo") {
                if let png = picture.png() {
                    export = ExportedFile(picture: png, fileName: picture.fileName)
                } else {
                    problem = "macOS could not draw a picture of this graph. Try to save the picture again."
                }
            }
        }
        if let series = offer.series {
            if offer.picture != nil {
                Divider()
            }
            formats(of: series)
        }
    }

    private func formats(of series: ExportedSeries) -> some View {
        ForEach(ExportFormat.allCases) { format in
            Button("Export Measurements as \(format.title)…") {
                startExport(of: series, format: format)
            }
        }
    }

    /// The deriba program writes the export to standard output, and the app writes it to the file that the
    /// user selects. In the App Sandbox, only the app may access this file (wiki/developers/app-store.md,
    /// "Limits of the App Sandbox").
    private func startExport(of series: ExportedSeries, format: ExportFormat) {
        let window = app.navigation.timeWindow
        Task {
            do {
                let contents = try await app.retro.export(
                    targetIdentifier: series.targetIdentifier,
                    hopNumber: series.hopNumber,
                    window,
                    format: format
                )
                export = ExportedFile(contents: contents, format: format, fileName: series.fileName)
            } catch {
                problem = error.sentenceForUser
            }
        }
    }
}
