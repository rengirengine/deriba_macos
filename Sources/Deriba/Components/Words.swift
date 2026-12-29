import SwiftUI

// The titles and symbols for the values of deriba. A state always has a title and a symbol, so that its color
// is never the only indication.

extension Severity {
    var title: String {
        switch self {
        case .ok: "Connection Working"
        case .degraded: "Connection Problem"
        case .down: "Connection Not Working"
        case .unknown: "Connection State Unknown"
        }
    }

    var symbolName: String {
        switch self {
        case .ok: "checkmark.circle.fill"
        case .degraded: "exclamationmark.triangle.fill"
        case .down: "xmark.octagon.fill"
        case .unknown: "questionmark.circle"
        }
    }

    var color: Color {
        switch self {
        case .ok: .green
        case .degraded: .orange
        case .down: .red
        case .unknown: .secondary
        }
    }

    /// The symbol of the menu bar item. macOS draws it in a single color, so its shape must indicate the
    /// severity.
    var menuBarSymbolName: String {
        switch self {
        case .ok: "scope"
        case .degraded: "exclamationmark.triangle"
        case .down: "xmark.octagon"
        case .unknown: "questionmark.circle"
        }
    }
}

extension TargetState {
    var title: String {
        switch self {
        case .ok: "OK"
        case .slow: "Slow"
        case .lossy: "Packet Loss"
        case .down: "Not Responding"
        case .unknown: "Not Measured"
        }
    }

    var symbolName: String {
        switch self {
        case .ok: "checkmark.circle.fill"
        case .slow: "tortoise.fill"
        case .lossy: "exclamationmark.triangle.fill"
        case .down: "xmark.octagon.fill"
        case .unknown: "questionmark.circle"
        }
    }

    var color: Color {
        switch self {
        case .ok: .green
        case .slow, .lossy: .orange
        case .down: .red
        case .unknown: .secondary
        }
    }
}

extension ProblemLocation {
    /// The location of a problem in a few words, for example for a table column. Nil if this version of the app
    /// does not recognize the location.
    var title: String? {
        switch self {
        case .ok: "None"
        case .notMeasured: "Not Measured"
        case .notConnected: "Link to Router"
        case .wifi: "Wi-Fi"
        case .localNetwork: "Local Network"
        case .provider: "Internet Provider"
        case .vpnOrProvider: "VPN or Provider"
        case .ipv4: "IPv4"
        case .ipv6: "IPv6"
        case .destination: "Target"
        case .nameResolution: "DNS Server"
        case .load: "Traffic of This Mac"
        case .unknownLocation: "Unknown"
        case .other: nil
        }
    }
}

extension Incident {
    /// The location of the problem in a few words, or the summary of deriba if `location` has no title.
    var placeOfProblem: String { location.title ?? summary }
}

extension IncidentKind {
    var title: String {
        switch self {
        case .outage: "Outage"
        case .packetLoss: "Packet Loss"
        case .notConnected: "Not Connected"
        case .other: "Incident"
        }
    }

    var symbolName: String {
        switch self {
        case .outage: "xmark.octagon.fill"
        case .packetLoss: "exclamationmark.triangle.fill"
        case .notConnected: "network.slash"
        case .other: "questionmark.circle"
        }
    }

    var color: Color {
        switch self {
        case .outage: .red
        case .packetLoss: .orange
        case .notConnected, .other: .secondary
        }
    }
}

extension EventKind {
    var title: String {
        switch self {
        case .daemonStarted: "Recorder started"
        case .daemonStopped: "Recorder stopped"
        case .workerExited: "Recorder process failed"
        case .configurationWarning: "Configuration warning"
        case .configurationReloaded: "Configuration reloaded"
        case .configurationReloadFailed: "Configuration not reloaded"
        case .storageFailed: "Measurements not stored"
        case .measuringFailed: "Target not measured"
        case .alertRaised: "Alert started"
        case .alertCleared: "Alert ended"
        case .alertMatched: "Alert condition met"
        case .alertTested: "Alert tested"
        case .notificationFailed: "Notification not sent"
        case .computerWoke: "Mac woke"
        case .networkChanged: "Network changed"
        case .vpnConnected: "VPN connected"
        case .vpnDisconnected: "VPN disconnected"
        case .wifiRoamed: "Access point changed"
        case .wifiChannelChanged: "Wi-Fi channel changed"
        case .repair: "Repair"
        case .loadTest: "Load test"
        case .note: "Note"
        case .alertsNotEvaluated: "Alerts not checked"
        case .alertStateNotRestored: "Alert state not restored"
        case .alertStateNotSaved: "Alert state not saved"
        case .eventsNotWritten: "Events not stored"
        case .other: "Other event"
        }
    }
}

extension Layer {
    var title: String {
        switch self {
        case .thisComputer: "This Mac"
        case .router: "Router"
        case .localNetwork: "Local Network"
        case .internet: "Internet"
        }
    }
}

extension SignalStrength {
    var title: String {
        switch self {
        case .strong: "Strong"
        case .moderate: "Moderate"
        case .weak: "Weak"
        }
    }
}

extension RouteEntryKind {
    var title: String {
        switch self {
        case .firstRecord: "Route First Recorded"
        case .routeChanged: "Route Changed"
        case .addressesAdded: "IP Addresses Added"
        case .lengthChanged: "Number of Routers Changed"
        case .other: "Change to the Route"
        }
    }
}

extension Monitor.Attention {
    var symbolName: String? {
        switch self {
        case .none: nil
        case .noticeable: "exclamationmark.circle"
        case .placeOfProblem: "exclamationmark.triangle.fill"
        }
    }

    /// VoiceOver reads this text after the name of the place.
    var description: String? {
        switch self {
        case .none: nil
        case .noticeable: "At least one measurement is not normal"
        case .placeOfProblem: "Location of the current problem"
        }
    }
}

extension TargetState {
    /// Completes a sentence that begins with the names of several targets, such as "respond slowly".
    var pluralPhrase: String {
        switch self {
        case .ok: "respond normally"
        case .slow: "respond slowly"
        case .lossy: "lose pings"
        case .down: "are not responding"
        case .unknown: "were not measured"
        }
    }
}

extension DiagnosedTarget {
    /// Completes a sentence that begins with the name of the target, such as "responds in 14.1 ms".
    var phrase: String {
        switch state {
        case .ok:
            guard let median = medianMilliseconds else {
                return "responds"
            }
            return "responds in \(Format.milliseconds(median))"
        case .slow:
            let median = Format.milliseconds(medianMilliseconds)
            guard let usual = usualMedianMilliseconds else {
                return "responds slowly (\(median))"
            }
            return "responds slowly (\(median) instead of the usual \(Format.milliseconds(usual)))"
        case .lossy:
            return "loses \(Format.percent(lossPercent)) of the pings"
        case .down:
            return "is not responding"
        case .unknown:
            return "was not measured"
        }
    }
}

extension PatternTest {
    var conclusion: String {
        patternMatches
            ? "Deriba would send a notification after these minutes."
            : "Deriba would not send a notification after these minutes."
    }
}

extension AlertTestReport {
    /// The number of successful deliveries, and what the user should check or why deliveries failed.
    /// `alertName` is nil if all alerts were tested.
    func sentences(ofAlert alertName: String?) -> [String] {
        if deliveries.isEmpty {
            return [alertName.map { name in "The recorder did not send a test message, because neither the alert \(name) nor its targets have a recipient." }
                ?? "The recorder did not send a test message, because none of the targets uses an alert with a recipient."]
        }
        let failed = deliveries.filter { delivery in !delivery.succeeded }
        let count = "The recorder sent \(deliveries.count - failed.count) of \(Format.count(deliveries.count, "test message", "test messages"))."
        if failed.isEmpty {
            return [count, "Check whether \(Format.list(thingsToCheck))."]
        }
        return [count] + failed.map { delivery in
            "\(delivery.recipient): \(delivery.errorMessage ?? "the recorder did not report a reason")"
        }
    }

    private var thingsToCheck: [String] {
        let usedKinds = Set(deliveries.map(\.recipientKind))
        return RecipientKind.allCases.filter(usedKinds.contains).map { kind in
            switch kind {
            case .desktopNotification: "the notifications appeared"
            case .email: "the e-mails arrived"
            case .program: "the alert programs ran as expected"
            case .other: "the test messages arrived"
            }
        }
    }
}

extension ReloadDocument {
    var text: String {
        let targets = Format.count(measuredTargetCount, "target", "targets")
        var lines = ["The recorder has loaded the configuration file and now measures \(targets) with \(Format.count(probeCount, "probe", "probes"))."]
        if !addedTargetIdentifiers.isEmpty {
            lines.append("\(addedTargetIdentifiers.count == 1 ? "The new target is" : "The new targets are") \(Format.list(addedTargetIdentifiers)).")
        }
        if !removedTargetIdentifiers.isEmpty {
            lines.append("The recorder no longer measures \(Format.list(removedTargetIdentifiers)).")
        }
        lines += warnings.map { warning in "Warning: \(warning)" }
        return lines.joined(separator: "\n")
    }
}

/// A round-trip time in a table column. A narrow column uses a shorter format.
struct MillisecondsText: View {
    let value: Double?

    init(_ value: Double?) {
        self.value = value
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            Text(Format.milliseconds(value))
            Text(Format.shortMilliseconds(value))
        }
        .monospacedDigit()
        .accessibilityLabel(Format.milliseconds(value))
    }
}

struct StateLabel: View {
    let title: String
    let symbolName: String
    let color: Color

    init(_ state: TargetState) {
        title = state.title
        symbolName = state.symbolName
        color = state.color
    }

    init(_ kind: IncidentKind) {
        title = kind.title
        symbolName = kind.symbolName
        color = kind.color
    }

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: symbolName)
                .foregroundStyle(color)
        }
    }
}
