import Foundation
import StoreKit

/// The products of the App Store app. Their identifiers in App Store Connect consist of the bundle
/// identifier, a period and the raw value.
enum StoreProduct: String, Codable, CaseIterable, Sendable {
    /// Free of charge. The trial begins with the first purchase and is shared by all Macs with the same Apple
    /// Account.
    case trial = "trial14"
    case full
}

/// A purchase whose signature was verified.
struct StorePurchase: Codable, Sendable, Equatable {
    let id: UInt64
    let product: StoreProduct
    /// The date of the first purchase. Repeating the purchase is free and creates a transaction with a later
    /// date.
    let date: Date
    /// True after a refund, or if the family no longer shares the purchase.
    var isRevoked = false
    /// True for a purchase in TestFlight or Xcode, which is free.
    var isTest = false
}

/// The App Store. It responds only to signed apps, so tests use their own implementation.
@MainActor
protocol Store {
    /// The price of the full version in the currency of the user, such as $19.99, or nil while it is not for
    /// sale.
    func priceOfFullVersion() async throws -> String?
    /// All purchases, including revoked ones. macOS also returns them offline. StoreKit does not report
    /// errors, so an empty list can also mean that the App Store did not respond.
    func purchases() async -> [StorePurchase]
    /// Purchases that begin or end outside this app: after the approval of a parent or guardian, on another
    /// Mac or through a refund.
    func changes() -> AsyncStream<StorePurchase>
    /// Returns nil if a parent or guardian must approve the purchase first (Ask to Buy). Throws
    /// `CancellationError` if the user cancels the dialog.
    func buy(_ product: StoreProduct) async throws -> StorePurchase?
    /// Reloads the purchases from the App Store. macOS can request the password of the Apple Account.
    func synchronize() async throws
}

struct StoreFailure: LocalizedError {
    let errorDescription: String?

    static let notForSale = StoreFailure(errorDescription: "The App Store does not offer the full version of Deriba at the moment. Try again later.")
    static let notGenuine = StoreFailure(errorDescription: "Deriba could not verify that your purchase came from the App Store. Wait a few minutes, and then try again.")
    static let incomplete = StoreFailure(errorDescription: "The App Store did not complete the request. Check whether your Mac is connected to the internet, and then try again.")
    static let nothingToRestore = StoreFailure(errorDescription: "The App Store did not find a purchase of the full version with your Apple Account. If you used a different Apple Account for the purchase, sign in to the App Store with that account.")
}

struct AppleStore: Store {
    let bundleIdentifier: String

    private func identifier(of product: StoreProduct) -> String { "\(bundleIdentifier).\(product.rawValue)" }

    private func purchase(of transaction: Transaction) -> StorePurchase? {
        StoreProduct.allCases.first { product in identifier(of: product) == transaction.productID }.map { product in
            StorePurchase(
                id: transaction.id, product: product, date: transaction.originalPurchaseDate,
                isRevoked: transaction.revocationDate != nil, isTest: transaction.environment != .production
            )
        }
    }

    private func product(_ product: StoreProduct) async throws -> Product? {
        try await answer {
            let products = try await Product.products(for: [identifier(of: product)])
            // A canceled request returns an empty list instead of an error.
            try Task.checkCancellation()
            return products.first
        }
    }

    /// Replaces the errors of StoreKit, most of which contain only a number or a title, with a sentence for
    /// the user.
    private func answer<Answer>(_ request: () async throws -> Answer) async throws -> Answer {
        do {
            return try await request()
        } catch StoreKitError.userCancelled {
            throw CancellationError()
        } catch let error as CancellationError {
            throw error
        } catch {
            throw StoreFailure.incomplete
        }
    }

    func priceOfFullVersion() async throws -> String? {
        try await product(.full)?.displayPrice
    }

    func purchases() async -> [StorePurchase] {
        var purchases: [StorePurchase] = []
        // `currentEntitlements` would omit a refund that the app has missed. It is also always empty in the
        // test environment of Xcode (macOS 27.0.1).
        for await result in Transaction.all {
            if let purchase = result.verified.flatMap(purchase) {
                purchases.append(purchase)
            }
        }
        return purchases
    }

    func changes() -> AsyncStream<StorePurchase> {
        AsyncStream { continuation in
            let reading = Task {
                for await result in Transaction.updates {
                    guard let transaction = result.verified else {
                        continue
                    }
                    if let purchase = purchase(of: transaction) {
                        continuation.yield(purchase)
                    }
                    // Until the transaction is finished, the App Store sends it again at each launch.
                    await transaction.finish()
                }
            }
            continuation.onTermination = { _ in reading.cancel() }
        }
    }

    func buy(_ product: StoreProduct) async throws -> StorePurchase? {
        guard let offered = try await self.product(product) else {
            throw StoreFailure.notForSale
        }
        switch try await answer({ try await offered.purchase() }) {
        case .success(let result):
            guard let transaction = result.verified, let purchase = purchase(of: transaction) else {
                throw StoreFailure.notGenuine
            }
            await transaction.finish()
            return purchase
        case .pending:
            return nil
        case .userCancelled:
            throw CancellationError()
        @unknown default:
            throw CancellationError()
        }
    }

    func synchronize() async throws {
        try await answer { try await AppStore.sync() }
    }
}

extension VerificationResult {
    /// The value if Apple signed it for this app and this Mac, or nil.
    var verified: SignedType? {
        if case .verified(let value) = self {
            return value
        }
        return nil
    }
}
