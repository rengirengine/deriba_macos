import Foundation
import Testing
@testable import Deriba

/// App Store Connect rejects texts that are too long. The app cannot offer a product whose identifier differs
/// from the one in the code.
@Suite("The texts and the products for the App Store")
struct ListingTests {
    private static let folder = URL(filePath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appending(path: "AppStore")

    private let listing: String

    init() throws {
        listing = try String(contentsOf: Self.folder.appending(path: "Listing.md"), encoding: .utf8)
    }

    @Test("Each text of the listing has the length that its heading names, and Apple accepts it")
    func lengths() {
        let texts = listing.matches(of: /(?m)^#+ (.+) \((\d+) of (\d+) (characters|bytes)\)$[^`]*```text\n((?s:.*?))\n```/)
        #expect(texts.count == 8)
        for text in texts {
            let (_, title, length, limit, unit, content) = text.output
            #expect(Int(length) == (unit == "bytes" ? content.utf8.count : content.count), "\(title)")
            #expect(Int(length)! <= Int(limit)!, "\(title)")
        }
    }

    private struct StoreKitFile: Decodable {
        struct Product: Decodable {
            struct Localization: Decodable {
                let displayName: String
                let description: String
            }

            let productID: String
            let referenceName: String
            let type: String
            let displayPrice: String
            let localizations: [Localization]
        }

        let products: [Product]
    }

    @Test("The app, the StoreKit file and the listing have the same two products")
    func products() throws {
        let file = try JSONDecoder().decode(StoreKitFile.self, from: Data(contentsOf: Self.folder.appending(path: "Deriba.storekit")))
        let settings = try String(contentsOf: Self.folder.appending(path: "Deriba.xcconfig"), encoding: .utf8)
        let identifier = try #require(settings.firstMatch(of: /(?m)^PRODUCT_BUNDLE_IDENTIFIER = (\S+)$/)).1
        #expect(file.products.map(\.productID) == StoreProduct.allCases.map { product in "\(identifier).\(product.rawValue)" })
        #expect(file.products.map(\.displayPrice) == ["0.0", "19.99"])
        #expect(file.products.map(\.referenceName) == ["\(License.daysOfTrial)-day Trial", "Full Version"])
        for product in StoreProduct.allCases {
            #expect(listing.contains("`BUNDLE_ID.\(product.rawValue)`"))
        }
        for product in file.products {
            #expect(product.type == "NonConsumable")
            let text = try #require(product.localizations.first)
            #expect((2...30).contains(text.displayName.count) && text.description.count <= 45)
            #expect(listing.contains("| \(text.displayName) |") && listing.contains("| \(text.description) |"))
        }
    }

    @Test("No text for the App Store names a company or another place to buy")
    func otherPlaces() {
        for text in listing.matches(of: /```text\n((?s:.*?))\n```/).map(\.output.1) {
            for word in ["company", "companies", "Deriba Cloud", "website of Deriba", "license", "$"] {
                #expect(!text.localizedCaseInsensitiveContains(word), "\(word)")
            }
        }
    }
}
