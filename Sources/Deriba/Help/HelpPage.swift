import Foundation

/// A page of the wiki. `make wiki` in deriba_cli converts the Markdown files of the wiki to the JSON files in
/// this folder.
struct HelpPage: Decodable, Identifiable, Hashable {
    let name: String
    let title: String
    let blocks: [Block]

    var id: String { name }

    struct Block: Decodable, Hashable {
        enum Kind: String, Decodable {
            case heading, paragraph, quote, list, table, code
        }

        let kind: Kind
        let text: [Span]?
        let items: [[Span]]?
        let isOrdered: Bool?
        /// The first row contains the titles of the columns.
        let rows: [[[Span]]]?
        let code: String?

        enum CodingKeys: String, CodingKey {
            case kind, text, items, rows, code
            case isOrdered = "is_ordered"
        }
    }

    struct Span: Decodable, Hashable {
        let text: String
        let isCode: Bool?
        let isStrong: Bool?
        let page: String?
        let anchor: String?
        let url: String?

        enum CodingKeys: String, CodingKey {
            case text, page, anchor, url
            case isCode = "is_code"
            case isStrong = "is_strong"
        }
    }

    /// The App Store app has its own help pages, because it makes fewer repairs and must not mention the
    /// website.
    static func pages(isFromAppStore: Bool) -> [HelpPage] {
        let name = isFromAppStore ? "HelpPagesOfAppStore" : "HelpPages"
        // `swift run` stores the files in a separate bundle.
        let bundles = [Bundle.main, Bundle(url: Bundle.main.bundleURL.appending(path: "Deriba_Deriba.bundle"))]
        for bundle in bundles.compactMap(\.self) {
            if let file = bundle.url(forResource: name, withExtension: "json"), let content = try? Data(contentsOf: file) {
                return (try? read(content)) ?? []
            }
        }
        return []
    }

    static func read(_ content: Data) throws -> [HelpPage] {
        try JSONDecoder().decode([HelpPage].self, from: content)
    }
}

/// Converts the spans of a page to a text with links.
struct HelpText {
    static let scheme = "deriba-help"

    /// The names of the pages in the app. Links to other pages open the website.
    let pages: Set<String>
    /// The address of the help pages on the website. It is nil in the App Store app.
    let website: URL?

    func text(of spans: [HelpPage.Span]) -> AttributedString {
        spans.reduce(into: AttributedString()) { text, span in
            var part = AttributedString(span.text)
            if span.isCode == true {
                part.inlinePresentationIntent = .code
            } else if span.isStrong == true {
                part.inlinePresentationIntent = .stronglyEmphasized
            }
            part.link = link(of: span)
            text += part
        }
    }

    private func link(of span: HelpPage.Span) -> URL? {
        if let address = span.url {
            return URL(string: address)
        }
        guard let page = span.page else {
            return nil
        }
        if pages.contains(page) {
            return URL(string: "\(Self.scheme):\(page)")
        }
        guard let address = website?.appending(path: "\(page)/") else {
            return nil
        }
        return span.anchor.flatMap { anchor in URL(string: "\(address.absoluteString)#\(anchor)") } ?? address
    }

    /// Returns the name of the page if the link leads to a page in the app.
    static func page(of link: URL) -> String? {
        link.scheme == scheme ? link.absoluteString.dropFirst(scheme.count + 1).description : nil
    }
}
