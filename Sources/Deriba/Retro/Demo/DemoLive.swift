import Foundation

/// Invents the lines of `deriba live`, either for hosts that the user enters or for the pings of the recorder
/// to its targets.
///
/// The result of a ping depends only on its host and its time. Therefore, tests can request the updates of 30
/// minutes at once.
///
/// The following events repeat every 5 minutes for hosts and every 20 minutes for targets: a slow ping, a
/// period in which only the first router responds, and two changes of the network. Names that end in
/// `.invalid` do not have an address, and addresses that begin with 192.0.2 never respond.
struct DemoLive {
    struct Host {
        /// The host as the user entered it, or the identifier of a target.
        let identifier: String
        let host: String
        let probeType: String
        let intervalSeconds: Double

        var measuresRoute: Bool { probeType.hasPrefix("Traceroute") }
    }

    let started: Date
    private let hosts: [Host]
    private let notes: [String]
    /// In seconds after `started`, like the other times of this type.
    private let firstUpdateSeconds: Double
    /// True for the pings of the recorder, false for hosts that the user enters.
    private let isRecorded: Bool
    /// The time of the last ping if the recorder was stopped, otherwise infinity.
    private let lastPingSeconds: Double
    /// The time between two changes of the network.
    private let networkSeconds: Double
    private let story: DemoStory

    /// A new measurement of hosts that the user enters.
    init(started: Date, hosts: [String], probeType: String, intervalSeconds: Double) {
        self.started = started
        self.hosts = hosts.map { host in
            Host(identifier: host, host: host, probeType: probeType, intervalSeconds: intervalSeconds)
        }
        notes = []
        firstUpdateSeconds = 0.5
        isRecorded = false
        lastPingSeconds = .infinity
        networkSeconds = 150
        story = DemoStory(now: started)
    }

    /// The pings of the recorder during the last `lastSeconds`. The first update contains all of them.
    /// `stopped` is the time at which the recorder stopped, or nil while it is running.
    init(targets: [DemoTarget], lastSeconds: Double, now: Date, stopped: Date?) {
        started = now.addingTimeInterval(-lastSeconds)
        hosts = targets.map { target in
            Host(
                identifier: target.identifier, host: target.host, probeType: target.probeName, intervalSeconds: target.intervalSeconds
            )
        }
        notes = stopped == nil ? [] : ["the recorder is not running. Start the recorder with `deriba start` to see new pings"]
        firstUpdateSeconds = lastSeconds
        isRecorded = true
        lastPingSeconds = stopped.map { [started] moment in moment.timeIntervalSince(started) } ?? .infinity
        networkSeconds = 600
        story = DemoStory(now: now)
    }

    var startLine: [String: Any] {
        [
            "kind": "start",
            "started_unix_seconds": unixSeconds(after: 0),
            "notes": notes,
            "targets": hosts.map { host -> [String: Any] in
                [
                    "target_identifier": host.identifier,
                    "host": host.host,
                    "probe_type": host.probeType,
                    "interval_seconds": host.intervalSeconds,
                    "resolution_seconds": (1 / host.intervalSeconds).rounded(.up) * host.intervalSeconds,
                    "route_resolution_seconds": host.measuresRoute ? DemoStory.routeIntervalSeconds : NSNull(),
                ]
            },
        ]
    }

    func seconds(ofUpdate index: Int) -> Double {
        firstUpdateSeconds + Double(index)
    }

    /// Returns an update, preceded by the changes of the network since the previous one.
    func lines(ofUpdate index: Int) -> [[String: Any]] {
        let now = seconds(ofUpdate: index)
        // The first update contains everything since the start.
        let previous = index == 0 ? -1 : now - 1
        let changes = stride(from: networkSeconds, through: now, by: networkSeconds).filter { change in change > previous }
        let update: [String: Any] = [
            "kind": "update",
            "unix_seconds": unixSeconds(after: now),
            "targets": hosts.map { host in target(host, after: previous, until: now) },
        ]
        return changes.map(networkChange) + [update]
    }

    private func networkChange(at seconds: Double) -> [String: Any] {
        let networks = [
            "IPv4 through en0 from 192.168.1.23 with the gateway 192.168.1.1",
            "IPv4 through en7 from 192.168.1.47 with the gateway 192.168.1.1",
        ]
        let isSecond = isOnSecondNetwork(at: seconds)
        return [
            "kind": "event",
            "unix_seconds": unixSeconds(after: seconds),
            "start_unix_seconds": unixSeconds(after: seconds),
            "event_kind": "network_changed",
            "message": "The computer was previously connected to the internet over \(networks[isSecond ? 0 : 1]) "
                + "and is now connected over \(networks[isSecond ? 1 : 0]). "
                + "The round-trip times before and after the change are not comparable.",
        ]
    }

    private func isOnSecondNetwork(at seconds: Double) -> Bool {
        Int(seconds / networkSeconds) % 2 == 1
    }

    /// The state of a host at `now`, with the rows that were completed after `previous`.
    private func target(_ host: Host, after previous: Double, until now: Double) -> [String: Any] {
        let hasAddress = !host.host.hasSuffix(".invalid")
        let pings = Pings(
            address: hasAddress ? address(of: host.host) : nil,
            intervalSeconds: host.intervalSeconds, canBeSent: hasAddress, timeoutSeconds: hasAddress ? 1.5 : 0,
            lastPingSeconds: lastPingSeconds,
            time: { number in milliseconds(to: host, at: Double(number) * host.intervalSeconds) }
        )
        return [
            "target_identifier": host.identifier,
            "address": pings.address ?? NSNull(),
            "message": hasAddress ? NSNull() : "cannot find the IP address of \"\(host.host)\": lookup \(host.host): no such host",
            "rows": rows(of: pings, after: previous, until: now),
            "summary": summary(of: pings, now: now),
            "hops": host.measuresRoute && hasAddress ? hops(to: host, after: previous, until: now) : [],
        ]
    }

    private func hops(to host: Host, after previous: Double, until now: Double) -> [[String: Any]] {
        DemoStory.route.enumerated().map { index, hop in
            let pings = Pings(
                address: hop.addresses.first, intervalSeconds: DemoStory.routeIntervalSeconds, lastPingSeconds: lastPingSeconds
            ) { number in
                hop.distance.flatMap { distance in
                    milliseconds(to: host, distance: distance, at: Double(number) * DemoStory.routeIntervalSeconds)
                }
            }
            return [
                "hop_number": index + 1,
                "address": pings.address ?? NSNull(),
                "rows": rows(of: pings, after: previous, until: now),
                "summary": summary(of: pings, now: now),
            ]
        }
    }

    /// The round-trip time of a ping that is sent at `seconds`, or nil for a lost ping. `distance` is the
    /// position on the route from 0 to 1. The value 1 stands for the host.
    private func milliseconds(to host: Host, distance: Double = 1, at seconds: Double) -> Double? {
        let target = story.targets.first { target in target.host == host.host }
        let isLocal = target?.layer == "router" || distance == DemoStory.route[0].distance
        // The events repeat after two changes of the network.
        let second = seconds.truncatingRemainder(dividingBy: 2 * networkSeconds)
        if host.host.hasSuffix(".invalid") || host.host.hasPrefix("192.0.2.") && distance == 1 || !isLocal && (40..<52).contains(second) {
            return nil
        }
        if distance == 1 && (20..<20 + min(host.intervalSeconds, 1)).contains(second) {
            return 800
        }
        let number = abs(host.host.hashValueStable)
        let seed = UInt64(number) &* 1_000_003 &+ UInt64((seconds + distance) * 1_000)
        let isSlower = story.noise(seed &+ 99) > 0.9
        let usual = (target?.usualMilliseconds ?? 8 + Double(number % 40)) * distance * (isOnSecondNetwork(at: seconds) ? 1.4 : 1)
        let time = usual * (0.94 + 0.12 * story.noise(seed) + (isSlower ? 0.6 * story.noise(seed &+ 199) : 0))
        // The stored measurements of `DemoStory` contain the same period of slow Wi-Fi.
        let wifiIsSlow = isRecorded && started.addingTimeInterval(seconds) >= story.slowWifi.lowerBound
        return time + (wifiIsSlow ? story.slowWifiMilliseconds(isLocal: isLocal) : 0)
    }

    private func address(of host: String) -> String {
        let isAddress = host.contains(":") || host.allSatisfy { character in character.isNumber || character == "." }
        if isAddress {
            return host
        }
        return host == "_gateway" ? "192.168.1.1" : "203.0.113.\(20 + host.count)"
    }

    /// The Unix time, rounded to milliseconds.
    private func unixSeconds(after seconds: Double) -> Double {
        ((started.timeIntervalSince1970 + seconds) * 1_000).rounded() / 1_000
    }

    // MARK: The pings of a host or of a router

    private struct Pings {
        /// Nil for a host without an address and for a router that does not respond.
        let address: String?
        let intervalSeconds: Double
        /// False for a host without an address.
        var canBeSent = true
        var timeoutSeconds = 1.5
        let lastPingSeconds: Double
        /// The round-trip time in milliseconds of the ping with this number, or nil for a lost ping.
        let time: (Int) -> Double?

        /// A row covers at least one second.
        var countPerRow: Int { Int((1 / intervalSeconds).rounded(.up)) }

        func sentCount(until now: Double) -> Int {
            Int(min(now, lastPingSeconds) / intervalSeconds + 0.001) + 1
        }

        /// The time at which the reply arrives or the timeout ends.
        func end(ofPing number: Int) -> Double {
            Double(number) * intervalSeconds + (time(number).map { milliseconds in milliseconds / 1_000 } ?? timeoutSeconds)
        }

        func numbers(ofRow row: Int) -> Range<Int> {
            row * countPerRow..<(row + 1) * countPerRow
        }

        func counts(sent: Int, lost: Int) -> [String: Any] {
            canBeSent ? ["sent": sent, "lost": lost, "not_sent": 0] : ["sent": 0, "lost": 0, "not_sent": lost]
        }
    }

    /// Returns the rows that were completed in this period. A row is complete when each of its pings has a
    /// reply or has timed out.
    private func rows(of pings: Pings, after previous: Double, until now: Double) -> [[String: Any]] {
        // Earlier rows were already complete, because a ping ends at most 1.5 seconds after it was sent.
        let first = pings.sentCount(until: previous) / pings.countPerRow - 4
        let rowCount = pings.sentCount(until: now) / pings.countPerRow
        return (max(first, 0)..<rowCount).compactMap { row -> [String: Any]? in
            let numbers = pings.numbers(ofRow: row)
            let end = numbers.map(pings.end(ofPing:)).max() ?? 0
            guard end > previous, end <= now else {
                return nil
            }
            let replies = numbers.compactMap(pings.time)
            let sorted = replies.sorted()
            let lostCount = numbers.count - replies.count
            let endOfRow = unixSeconds(after: Double(numbers.upperBound - 1) * pings.intervalSeconds)
            let reason = pings.canBeSent ? "no_answer" : "no_address"
            let row: [String: Any] = [
                "end_unix_seconds": endOfRow,
                "end_time_iso8601": Date(timeIntervalSince1970: endOfRow).ISO8601Format(),
                "address": pings.address ?? NSNull(),
                "measured_seconds": Double(numbers.count) * pings.intervalSeconds,
                "loss_percent": story.number(Double(lostCount) / Double(numbers.count) * 100),
                "reason": lostCount > 0 ? reason : NSNull(),
                "median_milliseconds": story.number(sorted.isEmpty ? nil : sorted[sorted.count / 2]),
                "jitter_milliseconds": story.number(Self.jitter(of: replies)),
                "fastest_milliseconds": story.number(sorted.first),
                "slowest_milliseconds": story.number(sorted.last),
                "distribution_milliseconds": sorted.map(story.number),
            ]
            return row.adding(pings.counts(sent: numbers.count, lost: lostCount))
        }
    }

    private func summary(of pings: Pings, now: Double) -> [String: Any] {
        let sentCount = pings.sentCount(until: now)
        let ended = (0..<sentCount).filter { number in pings.end(ofPing: number) <= now }.map(pings.time)
        // The recorder logs a ping only after its reply or timeout, so its log never contains waiting pings.
        let waitingCount = isRecorded ? 0 : sentCount - ended.count
        let replies = ended.compactMap { time in time }
        let sorted = replies.sorted()
        let lostCount = ended.count - replies.count
        let summary: [String: Any] = [
            "waiting": waitingCount,
            "loss_percent": story.number(ended.isEmpty ? nil : Double(lostCount) / Double(ended.count) * 100),
            "last_milliseconds": story.number(ended.last ?? nil),
            "median_milliseconds": story.number(sorted.isEmpty ? nil : sorted[sorted.count / 2]),
            "fastest_milliseconds": story.number(sorted.first),
            "slowest_milliseconds": story.number(sorted.last),
            "jitter_milliseconds": story.number(Self.jitter(of: replies)),
        ]
        return summary.adding(pings.counts(sent: ended.count + waitingCount, lost: lostCount))
    }

    private static func jitter(of replies: [Double]) -> Double? {
        let differences = zip(replies, replies.dropFirst()).map { first, second in abs(second - first) }
        return differences.isEmpty ? nil : differences.reduce(0, +) / Double(differences.count)
    }
}
