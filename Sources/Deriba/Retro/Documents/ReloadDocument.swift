import Foundation

/// The document of `deriba reload --json`.
struct ReloadDocument: Decodable, Sendable, Equatable {
    let measuredTargetCount: Int
    let probeCount: Int
    let addedTargetIdentifiers: [String]
    let removedTargetIdentifiers: [String]
    let warnings: [String]
}
