import Foundation
import Testing
@testable import Deriba

@Suite("The help pages")
struct HelpTests {
    private static let folder = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "Sources/Deriba/Help")

    private func pages(_ name: String) throws -> [HelpPage] {
        try HelpPage.read(Data(contentsOf: Self.folder.appending(path: name)))
    }

    /// Apple rejects apps that mention other ways to buy them (guideline 3.1.1).
    @Test("The pages of the App Store app do not lead to the website")
    func appStore() throws {
        let pages = try pages("HelpPagesOfAppStore.json")
        let text = HelpText(pages: Set(pages.map(\.name)), website: nil)
        let links = pages.flatMap(\.blocks).flatMap(Self.spans).flatMap { span in
            text.text(of: [span]).runs.compactMap(\.link)
        }
        #expect(!links.isEmpty)
        for link in links {
            #expect(link.scheme == HelpText.scheme || ["platform.claude.com", "platform.openai.com"].contains(link.host()))
        }
        let words = pages.flatMap(\.blocks).flatMap(Self.spans).map(\.text).joined()
        #expect(!words.contains("$1") && !words.contains("Restart Wi-Fi"))
    }

    @Test("Links lead to pages in the app, or otherwise to the website")
    func links() throws {
        let website = URL(string: "https://example.com/help/")
        let text = HelpText(pages: ["repairs"], website: website)
        let spans = try JSONDecoder().decode([HelpPage.Span].self, from: Data("""
        [{"text": "one", "page": "repairs", "anchor": "undo"}, {"text": "two", "page": "install", "anchor": "license"}, {"text": "three"}]
        """.utf8))
        let links = spans.map { span in text.text(of: [span]).runs.first?.link }
        #expect(links[0].flatMap(HelpText.page) == "repairs")
        #expect(links[1]?.absoluteString == "https://example.com/help/install/#license")
        #expect(links[2] == nil)
        #expect(try pages("HelpPages.json").map(\.name).contains("repairs"))
    }

    private static func spans(of block: HelpPage.Block) -> [HelpPage.Span] {
        (block.text ?? []) + (block.items ?? []).flatMap(\.self) + (block.rows ?? []).flatMap(\.self).flatMap(\.self)
    }
}
