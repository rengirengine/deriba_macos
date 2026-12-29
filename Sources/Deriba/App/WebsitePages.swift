import Foundation

/// The pages of the website that the app opens. The build setting DERIBA_WEBSITE contains the domain.
struct WebsitePages {
    let privacy: URL
    let support: URL
    /// The wiki. It is nil in the App Store app, because the wiki links to the shop.
    let help: URL?
    /// The shop for license keys. It is nil in the App Store app, which must not link to it (guideline 3.1.1
    /// of App Review). For the same reason, this app has separate privacy and support pages.
    let shop: URL?

    /// Returns nil for a build without a domain.
    init?(domain: String?, isFromAppStore: Bool) {
        guard let domain, let website = URL(string: "https://\(domain)/"), website.host() == domain else {
            return nil
        }
        let pages = isFromAppStore ? website.appending(path: "app-store/") : website
        privacy = pages.appending(path: "privacy/")
        support = pages.appending(path: "support/")
        help = isFromAppStore ? nil : website.appending(path: "help/")
        shop = isFromAppStore ? nil : website.appending(path: "buy/")
    }

    static func ofThisBuild(isFromAppStore: Bool) -> WebsitePages? {
        WebsitePages(domain: Bundle.main.object(forInfoDictionaryKey: "DeribaWebsite") as? String, isFromAppStore: isFromAppStore)
    }
}
