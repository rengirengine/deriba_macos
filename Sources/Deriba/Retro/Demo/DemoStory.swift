import Foundation

struct DemoTarget {
    let identifier: String
    let host: String
    let address: String
    let probeName: String
    let layer: String
    let ipVersion: Int?
    /// The median round-trip time without a problem.
    let usualMilliseconds: Double
    let intervalSeconds: Double
    let measuresHops: Bool
}

/// A row of the invented measurements. It contains 20 pings, regardless of the number that the recorder would
/// send in the same time.
struct DemoRow {
    static let pingCount = 20

    let end: Date
    /// 0 while the computer was asleep.
    let measuredSeconds: Double
    /// The round-trip times of the answered pings in milliseconds, in the order of the pings.
    let times: [Double]

    var lossPercent: Double? {
        measuredSeconds > 0 ? Double(Self.pingCount - times.count) / Double(Self.pingCount) * 100 : nil
    }

    var median: Double? {
        times.isEmpty ? nil : times.sorted()[times.count / 2]
    }

    /// 20 values that divide the sorted times into equal parts, computed like `distribution_milliseconds` in
    /// deriba.
    var distribution: [Double] {
        let sorted = times.sorted()
        return sorted.isEmpty ? [] : (0..<20).map { part in sorted[(2 * part + 1) * sorted.count / 40] }
    }
}

/// The invented day of measurements. All times are relative to `now`.
struct DemoStory {
    /// The end of the latest row.
    let now: Date
    let targets = [
        DemoTarget(identifier: "Local.Gateway", host: "_gateway", address: "192.168.1.1", probeName: "ICMP", layer: "router",
                   ipVersion: 4, usualMilliseconds: 3, intervalSeconds: 1, measuresHops: false),
        DemoTarget(identifier: "Internet.Cloudflare", host: "1.1.1.1", address: "1.1.1.1", probeName: "Traceroute", layer: "internet",
                   ipVersion: 4, usualMilliseconds: 12, intervalSeconds: 1, measuresHops: true),
        DemoTarget(identifier: "Internet.Google", host: "8.8.8.8", address: "8.8.8.8", probeName: "ICMP", layer: "internet",
                   ipVersion: 4, usualMilliseconds: 20.6, intervalSeconds: 1, measuresHops: false),
        DemoTarget(identifier: "Internet.Quad9", host: "9.9.9.9", address: "9.9.9.9", probeName: "ICMP", layer: "internet",
                   ipVersion: 4, usualMilliseconds: 25, intervalSeconds: 1, measuresHops: false),
        DemoTarget(identifier: "Web.Apple", host: "www.apple.com", address: "203.0.113.80", probeName: "Curl", layer: "internet",
                   ipVersion: nil, usualMilliseconds: 140, intervalSeconds: 60, measuresHops: false),
    ]

    /// The routers on the route to a target. `distance` is the position on the route from 0 to 1, or nil for
    /// a router that does not respond. The target is hop 5 and is not in this list, as in the document of
    /// `deriba hops`.
    static let route: [(addresses: [String], names: [String], distance: Double?)] = [
        (["192.168.1.1"], [], 0.2), (["198.51.100.1"], ["access.example.net"], 0.6), ([], [], nil),
        (["203.0.113.9", "203.0.113.13"], ["core1.example.net", "core2.example.net"], 0.92),
    ]
    static let routeIntervalSeconds = 5.0

    private static let shortestRowSeconds = 300.0

    init(now: Date) {
        self.now = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / Self.shortestRowSeconds).rounded(.down) * Self.shortestRowSeconds)
    }

    func before(hours: Double, minutes: Double = 0) -> Date {
        now.addingTimeInterval(-(hours * 3600 + minutes * 60))
    }

    // The events of the day.
    var outage: ClosedRange<Date> { before(hours: 15, minutes: 25)...before(hours: 15) }
    var wifiLoss: ClosedRange<Date> { before(hours: 11, minutes: 15)...before(hours: 11, minutes: 5) }
    var asleep: ClosedRange<Date> { before(hours: 9, minutes: 30)...before(hours: 7) }
    var upload: ClosedRange<Date> { before(hours: 20)...before(hours: 19, minutes: 40) }
    var slowWifi: ClosedRange<Date> { before(hours: 0, minutes: 15)...now }
    /// The additional round-trip time during slow Wi-Fi, for pings to the router (`isLocal`) and to the
    /// internet.
    func slowWifiMilliseconds(isLocal: Bool) -> Double { isLocal ? 82 : 70 }
    var networkChanged: Date { before(hours: 5) }
    var routeChanged: Date { before(hours: 13) }
    var noteRecorded: Date { before(hours: 3) }
    var loadTestEnded: Date { before(hours: 2) }
    var channelChanged: Date { before(hours: 0, minutes: 12) }

    func target(named name: String) -> DemoTarget? {
        targets.first { target in
            target.identifier.caseInsensitiveCompare(name) == .orderedSame
                || target.identifier.split(separator: ".").last.map(String.init)?.caseInsensitiveCompare(name) == .orderedSame
        }
    }

    /// The message of deriba for a name that `target(named:)` does not find.
    func sentence(aboutUnknownTarget name: String) -> String {
        let identifiers = targets.map(\.identifier)
        return "Unknown target \"\(name)\" (Deriba measures the targets \(identifiers.dropLast().joined(separator: ", ")) and \(identifiers.last ?? ""))"
    }

    /// Reads `--last SPAN`, or `--since` and `--until` in Unix seconds. The default is 24 hours.
    func window(of arguments: [String]) -> ClosedRange<Date> {
        func value(after option: String) -> String? {
            guard let index = arguments.firstIndex(of: option), index + 1 < arguments.count else {
                return nil
            }
            return arguments[index + 1]
        }
        if let since = value(after: "--since").flatMap(Double.init),
           let until = value(after: "--until").flatMap(Double.init), since < until {
            return Date(timeIntervalSince1970: since)...Date(timeIntervalSince1970: until)
        }
        var seconds = 86_400.0
        if let span = value(after: "--last"), let amount = Double(span.dropLast()) {
            switch span.last {
            case "m": seconds = amount * 60
            case "h": seconds = amount * 3_600
            case "d": seconds = amount * 86_400
            case "w": seconds = amount * 604_800
            default: break
            }
        }
        return now.addingTimeInterval(-seconds)...now
    }

    // MARK: The rows

    /// Returns a pseudorandom number from 0 up to 1 that depends only on the seed.
    func noise(_ seed: UInt64) -> Double {
        var value = seed &+ 0x9E37_79B9_7F4A_7C15
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        value = value ^ (value >> 31)
        return Double(value >> 11) / Double(1 << 53)
    }

    /// The row of a target, or of the router at `distance` on the route to it.
    func row(of target: DemoTarget, end: Date, seconds: Double, distance: Double? = 1) -> DemoRow {
        if asleep.contains(end) {
            return DemoRow(end: end, measuredSeconds: 0, times: [])
        }
        guard let distance else {
            return DemoRow(end: end, measuredSeconds: seconds, times: [])
        }
        let targetSeed = UInt64(abs(target.identifier.hashValueStable)) &* 1_000_003
        let rowSeed = targetSeed &+ UInt64(end.timeIntervalSince1970 / 60)
        var usual = target.usualMilliseconds * distance
        // Round-trip times increase in the evening, by up to 12% at 20:00.
        let hour = Double(Calendar.current.component(.hour, from: end))
        usual *= 1 + 0.12 * max(0, sin((hour - 14) / 24 * 2 * .pi))
        var lostPings = noise(rowSeed &+ 7) > 0.985 ? 1 : 0
        if slowWifi.contains(end) || wifiLoss.contains(end) {
            usual += slowWifiMilliseconds(isLocal: target.layer == "router")
        }
        if wifiLoss.contains(end) {
            lostPings = 8
        }
        if outage.contains(end) && target.layer == "internet" {
            lostPings = DemoRow.pingCount
        }
        if upload.contains(end) && target.identifier == "Internet.Cloudflare" {
            usual *= 7.5
            lostPings = 4
        }
        let times = (0..<DemoRow.pingCount - lostPings).map { ping in
            let seed = rowSeed &* 31 &+ UInt64(ping)
            var time = usual * (0.94 + 0.12 * noise(seed))
            if noise(seed &+ 99) > 0.9 {
                time += usual * 0.6 * noise(seed &+ 199)
            }
            return (time * 100).rounded() / 100
        }
        return DemoRow(end: end, measuredSeconds: seconds, times: times)
    }

    func resolutionSeconds(of window: ClosedRange<Date>) -> Double {
        window.upperBound.timeIntervalSince(window.lowerBound) <= 3.5 * 86_400 ? Self.shortestRowSeconds : 3_600
    }

    func rowEnds(in window: ClosedRange<Date>) -> [Date] {
        let resolution = resolutionSeconds(of: window)
        let first = (window.lowerBound.timeIntervalSince1970 / resolution).rounded(.up) * resolution
        return stride(from: first, through: window.upperBound.timeIntervalSince1970, by: resolution)
            .map(Date.init(timeIntervalSince1970:))
    }

    func rows(of target: DemoTarget, in window: ClosedRange<Date>, distance: Double? = 1) -> [DemoRow] {
        let resolution = resolutionSeconds(of: window)
        return rowEnds(in: window).map { end in row(of: target, end: end, seconds: resolution, distance: distance) }
    }

    // MARK: The values of the documents

    /// The length of the window without the time during which the computer was asleep.
    func measuredSeconds(in window: ClosedRange<Date>) -> Double {
        let sleep = asleep.clamped(to: window)
        return window.upperBound.timeIntervalSince(window.lowerBound) - sleep.upperBound.timeIntervalSince(sleep.lowerBound)
    }

    /// The statistics of the pings in these rows (wiki/json.md, "The statistics of pings"). The median is the
    /// average of the row medians.
    func statistics(of rows: [DemoRow], measuredSeconds: Double, intervalSeconds: Double) -> [String: Any] {
        func average(_ values: [Double]) -> Double? {
            values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        }
        let sent = measuredSeconds / intervalSeconds
        let lossPercent = average(rows.compactMap(\.lossPercent))
        let lost = (sent * (lossPercent ?? 0) / 100).rounded()
        let reason: Any = lost > 0 ? "no_answer" : NSNull()
        let times = rows.flatMap(\.times)
        let differences = rows.flatMap { row in
            zip(row.times, row.times.dropFirst()).map { first, second in abs(second - first) }
        }
        return [
            "sent": Int(sent),
            "lost": Int(lost),
            "not_sent": 0,
            "measured_seconds": measuredSeconds,
            "loss_percent": number(lossPercent),
            "reason": reason,
            "median_milliseconds": number(average(rows.compactMap(\.median))),
            "jitter_milliseconds": number(average(differences)),
            "fastest_milliseconds": number(times.min()),
            "slowest_milliseconds": number(times.max()),
        ]
    }

    /// Returns null for an unknown number, as in the documents of Deriba.
    func number(_ value: Double?) -> Any {
        guard let value, value.isFinite else {
            return NSNull()
        }
        return (value * 1000).rounded() / 1000
    }

    func seconds(_ moment: Date) -> Int {
        Int(moment.timeIntervalSince1970)
    }
}
