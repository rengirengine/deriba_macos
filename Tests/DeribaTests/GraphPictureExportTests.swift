import AppKit
import SwiftUI
import Testing
@testable import Deriba

@MainActor
@Suite("The picture of a graph")
struct GraphPictureExportTests {
    private let loadedAt = Date.now
    private let retro = Retro(runner: DemoRetroRunner())

    private func picture(style: GraphStyle = .solid, isDark: Bool = false, number: Int = 1) async throws -> GraphPicture {
        let diagnosis = try await retro.diagnose()
        let target = try #require(diagnosis.targets.first { target in target.probeName == "Traceroute" })
        let graph = SmokeGraph(target: target)
        let document = try await graph.load(from: retro, window: .standard)
        return GraphPicture(
            key: GraphPicture.Key(
                title: "Internet/Cloudflare", detail: graph.detail, time: GraphPicture.time(of: .standard, loadedAt: loadedAt), documentNumber: number,
                style: style, isDark: isDark, increasesContrast: false
            ),
            height: SmokeGraph.spec.height(for: style), hasEvents: true, caption: graph.caption(of: document),
            context: .atRest(scheme: isDark ? .dark : .light, style: style)
        ) { context in
            graph.drawing(of: document, context: context)
        }
    }

    @Test("The picture is a PNG with two pixels for each point and with the drawing", arguments: [GraphStyle.solid, .flat], [false, true])
    func png(style: GraphStyle, isDark: Bool) async throws {
        let png = try #require(try await picture(style: style, isDark: isDark).png())
        let image = try #require(NSBitmapImageRep(data: png)?.cgImage)
        #expect(image.width == Int(2 * GraphPicture.width))
        #expect(image.height > Int(2 * SmokeGraph.spec.height(for: style)))
        let bytes = try Pixels(of: image).bytes
        let shades = Set(stride(from: 0, to: bytes.count, by: 4 * 997).map { start in Array(bytes[start..<start + 4]) })
        #expect(shades.count > 10)
        if let folder = ProcessInfo.processInfo.environment["DERIBA_PICTURES_TO_LOOK_AT"] {
            try png.write(to: URL(filePath: folder).appending(path: "picture-\(style.isFlat ? "flat" : "solid")-\(isDark ? "dark" : "light").png"))
        }
    }

    /// The picture that the toolbar receives from a graph on a page of this width.
    private func offeredPicture(of graph: SmokeGraph, in app: AppModel, pageWidth: CGFloat) async throws -> GraphPicture {
        var offers: [ExportOffer] = []
        let page = GraphSlot(graph)
            .onPreferenceChange(ExportOffer.Key.self) { offered in MainActor.assumeIsolated { offers = offered } }
            .environment(app)
            .environment(\.colorScheme, .light)
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: pageWidth, height: 500), styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: page)
        defer { window.close() }
        while true {
            window.layoutIfNeeded()
            if let picture = offers.first?.picture {
                return picture
            }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    @Test("The picture of a graph on a page has the legend of the figures in the picture", .stopsHang)
    func legend() async throws {
        let app = AppModel(arguments: [AppModel.demonstrationArgument], installation: nil, defaults: MemoryDefaults())
        await app.monitor.read()
        app.navigation.show(.last(.sevenDays))
        let graph = SmokeGraph(target: try #require(app.monitor.targets.first { target in target.probeName == "Traceroute" }))
        let titleHeight = NSHostingView(rootView: SectionHeader(title: graph.title, detail: graph.detail)).fittingSize.height
        /// The line between the title and the drawing. A wide page has room for more figures than the picture.
        func legend(pageWidth: CGFloat) async throws -> Pixels {
            let png = try #require(try await offeredPicture(of: graph, in: app, pageWidth: pageWidth).png())
            let image = try #require(NSBitmapImageRep(data: png)?.cgImage)
            let line = CGRect(x: 0, y: 2 * (24 + titleHeight + 6), width: CGFloat(image.width), height: 2 * 14)
            return try Pixels(of: #require(image.cropping(to: line)))
        }
        let ofNarrowPage = try await legend(pageWidth: 852), ofWidePage = try await legend(pageWidth: 1_500)
        #expect(ofNarrowPage.bytes.contains { value in value < 100 })
        #expect(ofWidePage.isEqual(to: ofNarrowPage))
    }

    @Test("The time under a picture names its day")
    func time() {
        let moment = Date.now
        let day = moment.formatted(date: .abbreviated, time: .shortened)
        #expect(GraphPicture.time(of: nil, loadedAt: moment) == day)
        #expect(GraphPicture.time(of: .last(.sevenDays), loadedAt: moment) == "Last 7 days until \(day)")
        let period = TimeWindow.between(moment.addingTimeInterval(-1_800), moment)
        #expect(GraphPicture.time(of: period, loadedAt: .now) == period.title)
    }

    @Test("A new document makes another picture, and the name of the file has no folder")
    func identity() async throws {
        let first = try await picture()
        #expect(try await picture() == first)
        #expect(try await picture(number: 2) != first)
        #expect(try await picture(isDark: true) != first)
        #expect(first.fileName == "Internet-Cloudflare")
    }
}
