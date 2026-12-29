import Foundation

/// The document of `deriba alerts list --json`.
struct AlertsDocument: Decodable, Sendable {
    let alerts: [AlertRule]
}

struct AlertRule: Decodable, Sendable, Hashable, Identifiable {
    let alertName: String
    /// The raw value of an `AlertType`. Later versions of Deriba can add other types.
    let alertType: String
    /// For example `>=10%,*1*,>=10%` (wiki/alerts.md, "Define an alert").
    let pattern: String
    let patternExplanation: String
    let targetIdentifiers: [String]

    var id: String { alertName }
}

/// The document of `deriba alerts explain --json`.
struct PatternMeaning: Decodable, Sendable {
    let patternExplanation: String
}

/// The document of `deriba alerts test --json`.
struct PatternTest: Decodable, Sendable, Equatable {
    let patternMatches: Bool
}

/// The document of `deriba alerts send-test --json`.
struct AlertTestReport: Decodable, Sendable, Equatable {
    struct Delivery: Decodable, Sendable, Equatable {
        /// `notification`, an email address, or `|` followed by the path of a program.
        let recipient: String
        let recipientKind: RecipientKind
        let succeeded: Bool
        let errorMessage: String?
    }

    enum RecipientKind: String, RetroValue, CaseIterable {
        case desktopNotification = "desktop_notification"
        case email
        case program
        case other

        static let unrecognized = RecipientKind.other
    }

    let deliveries: [Delivery]
}
