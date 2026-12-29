import Foundation

/// The document of `deriba events --json`. The events are in chronological order.
struct EventsDocument: Decodable, Sendable {
    let events: [Event]
}

/// A line of `deriba events --follow --json`.
enum EventLine: Decodable, Sendable, Hashable {
    case event(Event)
    /// Deriba could not read all events since the previous line, for example because a part of the event log
    /// was deleted.
    case eventsAreMissing

    private enum CodingKeys: CodingKey {
        case eventsAreMissing
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if try container.decodeIfPresent(Bool.self, forKey: .eventsAreMissing) == true {
            self = .eventsAreMissing
        } else {
            self = .event(try Event(from: decoder))
        }
    }
}

/// An event in the log of the recorder. Some kinds have additional fields that the app does not read
/// (wiki/api.md, "Events").
struct Event: Decodable, Sendable, Hashable {
    /// Increases with each event. Nil if the line in the log has no number.
    let eventNumber: Int?
    let occurredAt: Date
    let eventKind: EventKind
    /// For example "The computer was asleep for 7 minutes."
    let description: String
    let targetIdentifier: String?
}

enum EventKind: String, RetroValue, CaseIterable {
    case daemonStarted = "daemon_started"
    case daemonStopped = "daemon_stopped"
    case workerExited = "worker_exited"
    case configurationWarning = "configuration_warning"
    case configurationReloaded = "configuration_reloaded"
    case configurationReloadFailed = "configuration_reload_failed"
    case storageFailed = "storage_failed"
    case measuringFailed = "measuring_failed"
    case alertRaised = "alert_raised"
    case alertCleared = "alert_cleared"
    case alertMatched = "alert_matched"
    case alertTested = "alert_tested"
    case notificationFailed = "notification_failed"
    case computerWoke = "computer_woke"
    case networkChanged = "network_changed"
    case vpnConnected = "vpn_connected"
    case vpnDisconnected = "vpn_disconnected"
    case wifiRoamed = "wifi_roamed"
    case wifiChannelChanged = "wifi_channel_changed"
    /// Deriba repaired the connection or undid a repair.
    case repair
    case loadTest = "load_test"
    case note
    case alertsNotEvaluated = "alerts_not_evaluated"
    case alertStateNotRestored = "alert_state_not_restored"
    case alertStateNotSaved = "alert_state_not_saved"
    case eventsNotWritten = "events_not_written"
    case other

    static let unrecognized = EventKind.other

    /// The category in the filter of the Events page.
    var category: EventCategory {
        switch self {
        case .alertRaised, .alertCleared, .alertMatched, .alertTested, .notificationFailed:
            return .alerts
        case .computerWoke, .networkChanged, .vpnConnected, .vpnDisconnected, .wifiRoamed, .wifiChannelChanged, .repair:
            return .connection
        case .note, .loadTest:
            return .notes
        case .daemonStarted, .daemonStopped, .workerExited, .configurationWarning, .configurationReloaded,
             .configurationReloadFailed, .storageFailed, .measuringFailed, .alertsNotEvaluated,
             .alertStateNotRestored, .alertStateNotSaved, .eventsNotWritten, .other:
            return .recorder
        }
    }
}

enum EventCategory: String, CaseIterable, Identifiable, Sendable {
    case alerts
    case connection
    case notes
    case recorder

    var id: String { rawValue }

    var title: String {
        switch self {
        case .alerts: "Alerts"
        case .connection: "Connection"
        case .notes: "Notes and Load Tests"
        case .recorder: "Recorder"
        }
    }

    var symbolName: String {
        switch self {
        case .alerts: "bell"
        case .connection: "network"
        case .notes: "note.text"
        case .recorder: "recordingtape"
        }
    }
}
