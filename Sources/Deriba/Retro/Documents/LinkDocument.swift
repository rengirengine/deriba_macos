import Foundation

/// The document of `deriba link --json`. The fields outside `history` describe the current state.
struct LinkDocument: Decodable, Sendable {
    /// The averages that the recorder stored. If they are missing, `historyProblem` contains the reason.
    let history: LinkHistory?
    let historyProblem: String
    /// The interface of the route to the internet, or nil without a connection.
    let interfaceName: String?
    /// For example "IPv4 through en0 from 192.168.1.23 with the gateway 192.168.1.1".
    let network: String?
    /// One sentence for each value that could not be read.
    let problems: [String]
    let signalStrength: SignalStrength?
    /// The point-to-point interfaces through which packets to the internet leave, for example those of a VPN.
    let tunnelInterfaceNames: [String]
    /// Nil without a Wi-Fi connection. Also nil if the connection could not be read, with the reason in
    /// `problems`.
    let wifi: WiFiConnection?
}

struct LinkHistory: Decodable, Sendable {
    let start: Date
    let end: Date
    /// The time that each row covers.
    let resolutionSeconds: Double
    /// Oldest first.
    let rows: [LinkRow]
}

struct LinkRow: Decodable, Sendable, Hashable {
    let end: Date
    let noiseDbm: Double?
    let receivedBitsPerSecond: Double?
    let sentBitsPerSecond: Double?
    let signalDbm: Double?
    let signalStrength: SignalStrength?
    let transmitRateMegabitsPerSecond: Double?

    var signalToNoiseDecibels: Double? {
        guard let signalDbm, let noiseDbm else {
            return nil
        }
        return signalDbm - noiseDbm
    }
}

/// Unknown values are nil. macOS reveals the name of the network and the access point only to programs with
/// permission for Location Services.
struct WiFiConnection: Decodable, Sendable, Hashable {
    let networkName: String?
    let accessPoint: String?
    let channel: Int?
    let bandGigahertz: Double?
    let channelWidthMegahertz: Double?
    let signalDbm: Double?
    let noiseDbm: Double?
    let transmitRateMegabitsPerSecond: Double?
    let phyMode: String?

    var signalToNoiseDecibels: Double? {
        guard let signalDbm, let noiseDbm else {
            return nil
        }
        return signalDbm - noiseDbm
    }
}

/// One line of `deriba link --follow --json`.
struct LinkSample: Decodable, Sendable, Identifiable, Hashable {
    let occurredAt: Date
    let receivedBitsPerSecond: Double?
    let sentBitsPerSecond: Double?
    let signalDbm: Double?
    let signalStrength: SignalStrength?

    var id: Date { occurredAt }
}
