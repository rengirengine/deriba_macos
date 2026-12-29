import Foundation

/// The document of `deriba diagnose --json`.
struct DiagnoseDocument: Decodable, Sendable {
    /// Steps that the user can take.
    let advice: [String]
    /// The measurements that explain the location.
    let explanation: [String]
    let link: DiagnosedLink
    /// Facts that do not affect the location, such as a weak signal while all targets respond.
    let observations: [String]
    let severity: Severity
    let summary: String
    let targets: [DiagnosedTarget]
    let location: ProblemLocation
    let windowStart: Date
    let windowEnd: Date
}

/// The connection between the computer and its router.
struct DiagnosedLink: Decodable, Sendable {
    /// The state at the end of the window. If it is false, the other fields can describe the latest
    /// connection.
    let isConnected: Bool
    /// `interfaceName` and `isWifi` are nil if Deriba cannot determine the interface.
    let interfaceName: String?
    let isWifi: Bool?
    let noiseDbm: Double?
    let receivedBitsPerSecond: Double?
    let sentBitsPerSecond: Double?
    let signalDbm: Double?
    /// Nil if the signal is unknown or the computer does not use Wi-Fi.
    let signalStrength: SignalStrength?

    var usesWifi: Bool { isConnected && isWifi == true }
}

struct DiagnosedTarget: Decodable, Sendable, Identifiable, Hashable {
    let targetIdentifier: String
    let probeName: String
    let host: String
    let layer: Layer
    let state: TargetState
    let medianMilliseconds: Double?
    let lossPercent: Double?
    /// The median of the 7 days before the window, or nil with fewer than 6 hours of data.
    let usualMedianMilliseconds: Double?
    /// The reason why the measurements of the target could not be read. Otherwise empty.
    let problem: String

    var id: String { targetIdentifier }
    var name: TargetName { TargetName(identifier: targetIdentifier) }
}
