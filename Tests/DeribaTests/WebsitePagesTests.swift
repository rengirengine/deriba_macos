import Foundation
import Testing
@testable import Deriba

@Suite("The links to the website")
struct WebsitePagesTests {
    @Test("The links open the pages of the website")
    func links() throws {
        let pages = try #require(WebsitePages(domain: "example.com", isFromAppStore: false))
        #expect(pages.privacy.absoluteString == "https://example.com/privacy/")
        #expect(pages.support.absoluteString == "https://example.com/support/")
        #expect(pages.shop?.absoluteString == "https://example.com/buy/")
    }

    @Test("The App Store app opens pages without a link to the shop")
    func linksOfAppStoreApp() throws {
        let pages = try #require(WebsitePages(domain: "example.com", isFromAppStore: true))
        #expect(pages.privacy.absoluteString == "https://example.com/app-store/privacy/")
        #expect(pages.support.absoluteString == "https://example.com/app-store/support/")
        #expect(pages.shop == nil)
    }

    @Test("A build without a domain has no links", arguments: [nil, "", "https:", "example.com/en"])
    func noLinks(domain: String?) {
        #expect(WebsitePages(domain: domain, isFromAppStore: false) == nil)
    }
}
