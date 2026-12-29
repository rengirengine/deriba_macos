import Foundation

/// The document of `deriba --json`: the current problem with at most one repair (wiki/json.md, "The card").
/// The app shows the texts of the document unchanged, except for `tip`.
struct CardDocument: Decodable, Sendable, Equatable {
    let headline: String
    /// False if the internet connection is working, even if a single website is unavailable.
    let isBroken: Bool
    let state: State
    /// The button of the card, or nil when Deriba cannot repair the problem.
    let action: Action?
    /// The possible consequences of the repair.
    let risk: String
    /// The next step of the user when a repair is not available.
    let advice: String
    /// The result of the latest repair.
    let result: String
    let undo: Undo?
    let question: Question?
    /// A text that the user can send to another person, such as a report for the internet provider.
    let copy: CopiedText?
    /// An additional hint, which can contain a command. The app shows `sentenceOfTip` instead.
    let tip: String
    /// The subject of `tip`.
    let tipKind: TipKind?
    /// Technical details about the problem.
    let why: [String]
    /// The repairs since midnight, latest first, without the one that this card describes.
    let repairedToday: [RepairedLine]

    /// The text that VoiceOver reads when the card changes.
    var words: String {
        [headline, result, advice, sentenceOfTip].filter { text in !text.isEmpty }.joined(separator: " ")
    }

    /// The tip without a command. The app offers a button for the command.
    var sentenceOfTip: String {
        switch tipKind {
        case .connect: "Without Claude or ChatGPT, Deriba understands only instructions such as \"never touch the VPN\". If you want to ask questions in your own words, connect one of them."
        case .limit: "The costs of your questions to Claude and ChatGPT have reached your limit for this month."
        case .key: "Anthropic or OpenAI rejected your API key. Connect Claude or ChatGPT again with a valid key."
        case .settings: "The file with your API key is damaged. Connect Claude or ChatGPT again."
        // The headline already names the locked function.
        case .license: "Instructions such as \"what did I allow?\" do not require the full version."
        case .nothing, nil: tip
        }
    }

    enum TipKind: String, RetroValue {
        /// No LLM is connected.
        case connect
        case limit
        case key
        case settings
        /// The function requires the full version.
        case license
        case nothing = ""

        static let unrecognized = TipKind.nothing
    }

    enum State: String, RetroValue {
        case quiet
        case open
        case working
        case done
        case undone

        static let unrecognized = State.quiet
    }

    struct Action: Decodable, Sendable, Equatable {
        let label: String
        /// The repair requires the privileged helper. macOS asks for an administrator password once to
        /// install it.
        let needsHelper: Bool
        let repair: String
    }

    struct Undo: Decodable, Sendable, Equatable {
        let label: String
        let recordId: String
    }

    /// A question that the user answers with yes or no.
    struct Question: Decodable, Sendable, Equatable {
        /// The value of `about` in the question that offers to start the recorder.
        static let aboutRecorder = "recorder"

        let about: String
        let text: String

        /// True if the answer yes allows automatic repairs. In this case, `about` is `harmless` for all
        /// low-risk repairs or the name of one repair.
        var isAboutAutomaticRepairs: Bool {
            about != Self.aboutRecorder && about != "continue" && !about.hasPrefix("offer_")
        }
    }

    struct CopiedText: Decodable, Sendable, Equatable {
        let label: String
        let text: String
    }

    struct RepairedLine: Decodable, Sendable, Equatable {
        let text: String
        let unixSeconds: Date
    }
}

/// The document of `deriba llm --json`.
struct LanguageModelDocument: Decodable, Sendable, Equatable {
    let service: Service
    /// The service that deriba asks first, with the API key of the company.
    let companyService: Service
    /// Empty if no LLM is connected.
    let model: String
    let monthlyLimitDollars: Double
    /// An estimate for the current month.
    let spentDollars: Double

    var isConnected: Bool { !model.isEmpty }

    /// A service on the internet that requires an API key.
    enum Service: String, RetroValue {
        case claude
        case chatgpt
        case nothing = ""

        static let unrecognized = Service.nothing

        var name: String? {
            switch self {
            case .claude: "Claude"
            case .chatgpt: "ChatGPT"
            case .nothing: nil
            }
        }
    }
}

/// The document of `deriba connect --json`.
struct CompanyDocument: Decodable, Sendable, Equatable {
    /// Empty if this Mac is not connected to a company.
    let company: String
    let lastContact: Date?

    var isConnected: Bool { !company.isEmpty }
}
