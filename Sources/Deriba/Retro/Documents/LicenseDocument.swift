import Foundation

/// The document of `deriba license --json`. The App Store app creates this document from its purchases
/// (`License`).
struct LicenseDocument: Decodable, Sendable, Equatable {
    let state: State
    /// The end of the trial in the states `trial` and `expired`. Unix time 0 means that there is no date.
    let trialEnds: Date
    /// The email address of the buyer. Empty without a license.
    let email: String
    /// The functions that currently require the full version.
    let locked: [LockedFunction]

    /// Nil without a trial, and for a trial that has not begun.
    var endOfTrial: Date? {
        state == .trial && trialEnds.timeIntervalSince1970 > 0 ? trialEnds : nil
    }

    enum State: String, RetroValue {
        /// This build cannot check licenses, so it does not have limits.
        case unlimited
        /// Only in the App Store app, where the user has to start the trial.
        case beforeTrial = "before_trial"
        case trial
        case licensed
        /// The Mac is connected to a company, which includes all features.
        case company
        case expired

        static let unrecognized = State.unlimited
    }
}

/// The functions that require the full version after the trial.
enum LockedFunction: String, RetroValue {
    case history
    case report
    case automatic
    case box
    /// A function that a later version of Deriba has added.
    case unrecognized = ""

    /// Explains to the user why a control is not available.
    var sentence: String {
        switch self {
        case .history: "Viewing measurements older than 24 hours requires the full version of Deriba."
        case .report: "The report for your internet provider requires the full version of Deriba."
        case .automatic: "Automatic repairs require the full version of Deriba."
        case .box: "Asking questions in your own words requires the full version of Deriba."
        case .unrecognized: ""
        }
    }

    /// The function as an element of a list within a sentence.
    var phrase: String {
        switch self {
        case .history: "measurements older than 24 hours"
        case .report: "the report for your internet provider"
        case .automatic: "automatic repairs"
        case .box: "questions in your own words"
        case .unrecognized: ""
        }
    }
}
