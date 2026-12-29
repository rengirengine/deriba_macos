import Foundation
import Observation

/// Pings any hosts until the user stops the measurement.
///
/// The measurement requires neither a configuration nor the recorder, and deriba does not store it.
@MainActor
@Observable
final class Pinger {
    /// The time between two pings to a host in seconds.
    enum Interval: Double, CaseIterable, Identifiable, Sendable {
        case tenthOfSecond = 0.1
        case halfSecond = 0.5
        case oneSecond = 1
        case twoSeconds = 2
        case fiveSeconds = 5

        var id: Double { rawValue }

        /// Completes the phrase "a ping every …".
        var title: String { Format.interval(seconds: rawValue) }
    }

    /// The host and the method of the measurement. The host can be a list that is separated by spaces or
    /// commas.
    var target = PlannedTarget(name: "", host: "")
    var interval = Interval.oneSecond
    var axisLength = LiveRows.AxisLength.oneMinute

    /// The latest measurement. It remains visible after `stop` until the next one begins.
    private(set) var rows: LiveRows?
    private(set) var problem: String?
    private(set) var isMeasuring = false

    /// The host for which `prepare` has read `target.urlFormat`.
    @ObservationIgnored private var hostOfURL = ""
    @ObservationIgnored private let retro: Retro
    @ObservationIgnored private var measuring: Task<Void, Never>?

    init(retro: Retro) {
        self.retro = retro
    }

    /// The hosts of the list without duplicates.
    var hosts: [String] {
        var hosts: [String] = []
        for part in target.host.split(whereSeparator: { character in character.isWhitespace || character == "," }) {
            if !hosts.contains(String(part)) {
                hosts.append(String(part))
            }
        }
        return hosts
    }

    var canStart: Bool { !hosts.isEmpty && !isMeasuring }

    func start() {
        guard canStart else {
            return
        }
        if let problem = target.problemOfMethod {
            self.problem = problem
            VoiceOver.speak(problem)
            return
        }
        var target = target
        if hosts != [hostOfURL] {
            // The form does not show the URL. Its path can contain a secret, which no other host may receive.
            target.urlFormat = PlannedTarget.standardURLFormat
        }
        isMeasuring = true
        // Remove the previous graphs. Otherwise, the new ones would keep their vertical marker and their
        // scales.
        rows = nil
        problem = nil
        let lines = retro.live(
            hosts: hosts,
            probeType: target.probeType,
            settings: target.probeSettings.map { setting in "\(setting.name)=\(setting.value)" },
            intervalSeconds: interval.rawValue
        )
        measuring = Task {
            defer { isMeasuring = false }
            do {
                try await LiveRows.read(lines) { rows in self.rows = rows }
            } catch {
                if !Task.isCancelled {
                    problem = error.sentenceForUser
                    VoiceOver.speak(error.sentenceForUser)
                }
            }
        }
    }

    func stop() {
        measuring?.cancel()
    }

    /// Fills the form with the host and the method of a configured target. A running measurement continues.
    func prepare(for target: DiagnosedTarget) async {
        let latest = measuring
        let settings = try? await retro.settings(ofTarget: target.targetIdentifier)
        // The user can start a measurement while deriba reads the settings. The form must then keep its host.
        guard measuring == latest else {
            return
        }
        self.target = PlannedTarget(host: target.host, probeName: target.probeName, settings: settings)
        hostOfURL = target.host
        if !isMeasuring {
            rows = nil
            problem = nil
        }
    }
}

extension PlannedTarget {
    /// Derives the method from the probe of a configured target.
    init(host: String, probeName: String, settings: EffectiveSettings?) {
        self.init(name: "", host: host)
        let probeType = settings?.probe?.probeType ?? probeName
        switch probeType {
        case "Curl":
            method = .webPage
        case "TCPPing":
            method = .tcpConnection
        case "DNS":
            method = .dnsQuery
        default:
            method = .ping
            recordsRoute = probeType.hasPrefix("Traceroute")
            usesIPv6 = probeType.hasSuffix("6")
        }
        port = settings?.value(of: "port").flatMap(Int.init) ?? port
        lookup = settings?.value(of: "lookup") ?? lookup
        urlFormat = settings?.value(of: "urlformat") ?? urlFormat
    }
}
