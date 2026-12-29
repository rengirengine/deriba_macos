import Foundation

/// The arguments of one `deriba` command. This file defines all commands that the app runs. The rest of the
/// app calls the functions of `Retro`.
struct RetroCommand: Sendable, Hashable, CustomStringConvertible {
    let arguments: [String]
    /// True for commands that exit with status 1 when they find a problem, although they print the complete
    /// result, such as `deriba doctor`.
    let reportsProblems: Bool
    /// The standard input of the command. Secrets belong here and not in `arguments`, because other users can
    /// see the arguments of a process. `description` does not contain the input.
    let input: String?

    init(_ arguments: [String], reportsProblems: Bool = false, input: String? = nil) {
        self.arguments = arguments
        self.reportsProblems = reportsProblems
        self.input = input
    }

    var description: String {
        (["deriba"] + arguments).joined(separator: " ")
    }
}

enum ExportFormat: String, Sendable, CaseIterable, Identifiable {
    case csv
    case json
    case svg

    var id: String { rawValue }

    var title: String {
        switch self {
        case .csv: "CSV"
        case .json: "JSON"
        case .svg: "SVG Chart"
        }
    }
}

/// The value that an alert pattern compares: the packet loss in percent, or the median round-trip time in
/// milliseconds.
enum AlertType: String, Codable, Sendable, CaseIterable, Identifiable {
    case loss
    case rtt

    var id: String { rawValue }
}

/// The rate from which a minute counts as busy. The raw value is the argument of `deriba load --busy-above`.
enum BusyLimit: String, Sendable, CaseIterable, Identifiable {
    case kilobits250 = "250k"
    case kilobits500 = "500k"
    case megabits1 = "1M"
    case megabits2 = "2M"
    case megabits5 = "5M"
    case megabits10 = "10M"
    case megabits25 = "25M"
    case megabits50 = "50M"
    case megabits100 = "100M"

    /// The default of deriba.
    static let standard = BusyLimit.megabits1

    var id: String { rawValue }

    var bitsPerSecond: Double {
        switch self {
        case .kilobits250: 250_000
        case .kilobits500: 500_000
        case .megabits1: 1_000_000
        case .megabits2: 2_000_000
        case .megabits5: 5_000_000
        case .megabits10: 10_000_000
        case .megabits25: 25_000_000
        case .megabits50: 50_000_000
        case .megabits100: 100_000_000
        }
    }
}

// wiki/commands.md describes the commands. In several of them, `--` ends the options, so a text that begins
// with a hyphen is not read as an option.
extension RetroCommand {
    // The current state
    static let status = RetroCommand(["status", "--json"])
    static let diagnose = RetroCommand(["diagnose", "--json"])
    static let card = RetroCommand(["--json"])

    // Repairs. `fix` and `undo` print the card after each step.
    static func fix(_ repair: String) -> RetroCommand {
        RetroCommand(["fix", repair, "--json"])
    }

    static func undo(recordIdentifier: String) -> RetroCommand {
        RetroCommand(["undo", recordIdentifier, "--json"])
    }

    static func answer(_ question: String, isYes: Bool) -> RetroCommand {
        RetroCommand(["answer", question, isYes ? "yes" : "no"])
    }

    static func ask(_ text: String, isUnlicensed: Bool) -> RetroCommand {
        RetroCommand(["ask", "--json"] + (isUnlicensed ? ["--unlicensed"] : []) + ["--", text])
    }

    // The LLM that answers questions
    static let languageModel = RetroCommand(["llm", "--json"])
    static let disconnectLanguageModel = RetroCommand(["llm", "disconnect"])

    static func limitLanguageModel(dollars: Int) -> RetroCommand {
        RetroCommand(["llm", "limit", String(dollars)])
    }

    static func connectLanguageModel(key: String) -> RetroCommand {
        RetroCommand(["llm", "connect"], input: key + "\n")
    }

    // The company of this Mac
    static let company = RetroCommand(["connect", "--json"])
    static let disconnectCompany = RetroCommand(["disconnect"])

    static func connectCompany(link: String) -> RetroCommand {
        RetroCommand(["connect", "-"], input: link + "\n")
    }

    // The license of the app from the website
    static let license = RetroCommand(["license", "--json"])

    static func addLicense(key: String) -> RetroCommand {
        RetroCommand(["license", "add", "-"], input: key + "\n")
    }

    /// `deriba events --follow` first prints the events of the selected window. The app needs only new
    /// events, so the window is short.
    static let followEvents = RetroCommand(["events", "--follow", "--json", "--last", "1m"])
    static let followLink = RetroCommand(["link", "--follow", "--json"])

    /// Pings the hosts without the configuration. `settings` are the settings of the probe, such as
    /// `port=443`.
    static func live(
        hosts: [String],
        probeType: String,
        settings: [String],
        intervalSeconds: Double
    ) -> RetroCommand {
        var arguments = ["live", "--json", "--probe", probeType, "--interval", String(intervalSeconds)]
        for setting in settings {
            arguments += ["--set", setting]
        }
        return RetroCommand(arguments + ["--"] + hosts)
    }

    /// The pings of the recorder to these targets. The longest time axis of a live graph covers 30 minutes.
    /// The additional minute contains the check before the axis, because the graphs extend the column of a
    /// check to the next one (`LiveSeries.columns`).
    static func live(targetIdentifiers: [String]) -> RetroCommand {
        RetroCommand(["live", "--json", "--last", "31m"] + targetIdentifiers.flatMap { identifier in ["--target", identifier] })
    }

    // The measurements of a time window
    static func diagnose(_ window: TimeWindow) -> RetroCommand {
        RetroCommand(["diagnose", "--json"] + window.arguments)
    }

    static func events(_ window: TimeWindow) -> RetroCommand {
        RetroCommand(["events", "--json"] + window.spanArguments)
    }

    static func outages(_ window: TimeWindow) -> RetroCommand {
        RetroCommand(["outages", "--json"] + window.arguments)
    }

    static func outagesReport(_ window: TimeWindow) -> RetroCommand {
        RetroCommand(["outages", "--report"] + window.arguments)
    }

    static func link(_ window: TimeWindow) -> RetroCommand {
        RetroCommand(["link", "--json"] + window.arguments)
    }

    static func load(_ window: TimeWindow, busyAbove limit: BusyLimit) -> RetroCommand {
        RetroCommand(["load", "--json", "--busy-above", limit.rawValue] + window.arguments)
    }

    static func report(_ window: TimeWindow) -> RetroCommand {
        RetroCommand(["report", "--json"] + window.arguments)
    }

    static func hops(targetIdentifier: String, _ window: TimeWindow) -> RetroCommand {
        RetroCommand(["hops", targetIdentifier, "--json"] + window.arguments)
    }

    /// The rows of a target, or of one hop on the route to it.
    static func export(
        targetIdentifier: String,
        hopNumber: Int? = nil,
        _ window: TimeWindow,
        format: ExportFormat = .json
    ) -> RetroCommand {
        var arguments = ["export", targetIdentifier, "--format", format.rawValue]
        if let hopNumber {
            arguments += ["--hop", String(hopNumber)]
        }
        return RetroCommand(arguments + window.arguments)
    }

    // Actions
    static let measureLoad = RetroCommand(["load", "--measure", "--json"])
    static let stop = RetroCommand(["stop"])
    static let reload = RetroCommand(["reload", "--json"])

    static func start(metricsAddress: String?) -> RetroCommand {
        RetroCommand(["start"] + metricsArguments(metricsAddress))
    }

    static func note(_ text: String) -> RetroCommand {
        RetroCommand(["note", "--json", "--", text])
    }

    // The configuration and the installation
    static func checkConfiguration(at file: URL) -> RetroCommand {
        RetroCommand(["config", "check", "--config", file.path])
    }

    static let createConfiguration = RetroCommand(["config", "init"])
    static let fileLocations = RetroCommand(["config", "paths", "--json"])
    static let checkSetup = RetroCommand(["doctor", "--json"], reportsProblems: true)

    static func explainSettings(targetIdentifier: String) -> RetroCommand {
        RetroCommand(["config", "explain", targetIdentifier, "--json"])
    }

    static func installLoginService(metricsAddress: String?) -> RetroCommand {
        RetroCommand(["service", "install"] + metricsArguments(metricsAddress))
    }

    /// Checks the address without changing anything. Deriba validates its options first and reports an
    /// invalid address.
    static func checkMetricsAddress(_ address: String) -> RetroCommand {
        RetroCommand(["service", "install", "--dry-run"] + metricsArguments(address))
    }

    static let removeLoginService = RetroCommand(["service", "uninstall"])
    /// Reports whether the login service is installed, without changing anything.
    static let previewLoginService = RetroCommand(["service", "uninstall", "--dry-run", "--json"])

    private static func metricsArguments(_ address: String?) -> [String] {
        address.map { address in ["--metrics-address", address] } ?? []
    }

    // Alerts
    static let alertRules = RetroCommand(["alerts", "list", "--json"])

    static func explainPattern(_ pattern: String, type: AlertType) -> RetroCommand {
        RetroCommand(["alerts", "explain", "--json", "--type", type.rawValue, "--", pattern])
    }

    /// `isWholeHistory` is true if the history begins with the first measured minute. Patterns that begin
    /// with `==S` require it.
    static func testPattern(
        _ pattern: String,
        type: AlertType,
        history: String,
        isWholeHistory: Bool
    ) -> RetroCommand {
        RetroCommand(
            ["alerts", "test", "--json", "--type", type.rawValue, "--pattern", pattern, "--history", history]
                + (isWholeHistory ? ["--complete-since-start"] : [])
        )
    }

    /// Sends a test message for all alerts, or for the alert with this name.
    static func sendTestAlert(named name: String?) -> RetroCommand {
        RetroCommand(["alerts", "send-test", "--json"] + (name.map { name in ["--", name] } ?? []), reportsProblems: true)
    }
}
