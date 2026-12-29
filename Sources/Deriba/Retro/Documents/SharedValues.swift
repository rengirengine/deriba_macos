import Foundation

// Values that several documents of deriba share.

/// The overall state of the internet connection.
enum Severity: String, RetroValue {
    case ok
    case degraded
    case down
    case unknown

    static let unrecognized = Severity.unknown
}

/// The location of a problem (wiki/json.md, "deriba diagnose").
enum ProblemLocation: String, RetroValue {
    case ok
    case notMeasured = "not_measured"
    case notConnected = "not_connected"
    case wifi
    case localNetwork = "local_network"
    case provider
    case vpnOrProvider = "vpn_or_provider"
    case ipv4
    case ipv6
    case destination
    /// The connection is working, but the DNS server does not return IP addresses. Therefore, websites do not
    /// open.
    case nameResolution = "name_resolution"
    case load
    case unknownLocation = "unknown_location"
    /// A location that this version of the app does not recognize. The `summary` of the document describes
    /// it.
    case other

    static let unrecognized = ProblemLocation.other
}

enum TargetState: String, RetroValue {
    case ok
    case slow
    case lossy
    case down
    case unknown

    static let unrecognized = TargetState.unknown

    /// A higher number means a worse state.
    var rank: Int {
        switch self {
        case .ok: 0
        case .unknown: 1
        case .slow: 2
        case .lossy: 3
        case .down: 4
        }
    }
}

/// The location of a target in relation to the computer.
enum Layer: String, RetroValue {
    case thisComputer = "this_computer"
    case router
    case localNetwork = "local_network"
    case internet

    static let unrecognized = Layer.internet
}

/// The rating of a Wi-Fi signal: `weak` below -70 dBm or less than 15 dB above the noise, otherwise `strong`
/// from -60 dBm and `moderate` below it.
enum SignalStrength: String, RetroValue {
    case strong
    case moderate
    case weak

    static let unrecognized = SignalStrength.moderate
}

/// An event that the graphs mark in their time window.
struct Mark: Decodable, Sendable, Hashable {
    let description: String
    let start: Date
    /// Equal to `start` for an event without a duration.
    let end: Date
    let kind: MarkKind
}

enum MarkKind: String, RetroValue {
    case asleep
    case daemonNotRunning = "daemon_not_running"
    case daemonStarted = "daemon_started"
    case networkChanged = "network_changed"
    case vpnConnected = "vpn_connected"
    case vpnDisconnected = "vpn_disconnected"
    case wifiRoamed = "wifi_roamed"
    case wifiChannelChanged = "wifi_channel_changed"
    case repair
    case loadTest = "load_test"
    case note
    case other

    static let unrecognized = MarkKind.other
}

/// The parts of a target identifier such as `Internet.Cloudflare`.
struct TargetName: Hashable, Sendable {
    let identifier: String

    /// The last part, such as `Cloudflare`.
    var name: String {
        identifier.split(separator: ".").last.map(String.init) ?? identifier
    }

    /// The parts before the name, such as `Internet`. Empty for a target at the top level of the
    /// configuration.
    var group: String {
        identifier.split(separator: ".").dropLast().joined(separator: ".")
    }
}
