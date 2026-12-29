import Foundation

/// The document of `deriba service uninstall --dry-run --json`, which describes the changes without making
/// them.
struct LoginServiceDocument: Decodable, Sendable {
    /// True if the login service is installed.
    let serviceFileExists: Bool
}
