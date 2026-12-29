import Foundation

// The documents of the demonstration that describe the state of the connection: status, diagnosis, outages
// and events.

extension DemoStory {
    // MARK: The current state

    func status(metricsAddress: String? = nil) -> [String: Any] {
        [
            "daemon_process_id": 4711, "daemon_version": "demo", "worker_version": "demo",
            "started_at_unix_seconds": seconds(before(hours: 30)),
            "configuration_path": "~/Library/Group Containers/DEMO.deriba/config",
            "metrics_address": metricsAddress ?? NSNull(), "is_serving_metrics": metricsAddress != nil,
            "measured_target_count": targets.count,
            "measured_until_unix_seconds": seconds(now),
            "targets": targets.map(status(of:)),
            "worker_problem": NSNull(),
            "last_wake": ["woke_at_unix_seconds": seconds(asleep.upperBound),
                          "slept_seconds": asleep.upperBound.timeIntervalSince(asleep.lowerBound)],
            "network": ["description": "IPv4 through en0 from 192.168.1.23 with the gateway 192.168.1.1",
                        "since_unix_seconds": seconds(networkChanged)],
            "link": ["interface_name": "en0", "tunnel_interface_names": [] as [Any],
                     "received_bits_per_second": 1_250_000, "sent_bits_per_second": 310_000, "wifi": wifi(signal: -78),
                     "observed_at_unix_seconds": seconds(now)],
        ]
    }

    private func status(of target: DemoTarget) -> [String: Any] {
        let lastMinute: [String: Any] = ["address": target.address, "message": NSNull()]
        let row = row(of: target, end: now, seconds: 60)
        return [
            "target_identifier": target.identifier, "host": target.host,
            "probe_name": target.probeName, "probe_type": target.probeName,
            "interval_seconds": target.intervalSeconds,
            "route_interval_seconds": target.measuresHops ? Self.routeIntervalSeconds : NSNull(),
            "last_minute": lastMinute.adding(statistics(
                of: [row], measuredSeconds: row.measuredSeconds, intervalSeconds: target.intervalSeconds
            )),
            "active_alerts": [] as [Any],
        ]
    }

    func diagnosis() -> [String: Any] {
        let window = before(hours: 0, minutes: 5)...now
        return [
            "advice": ["Move the computer closer to the router or Wi-Fi access point, or remove obstacles between them."],
            "explanation": [
                "The router responds slowly (85.0 ms instead of the usual 3.00 ms).",
                "The computer is connected to the router over Wi-Fi (en0). The signal is weak (-78 dBm).",
                "The targets on the internet have the same problem, because their pings also pass through the router.",
            ],
            "link": diagnosedLink(signal: -78, strength: "weak"),
            "marks": marks(in: window),
            "observations": [] as [Any],
            "severity": "degraded",
            "summary": "The problem is in your Wi-Fi connection.",
            "targets": targets.map { target in
                diagnosis(of: target, state: "slow", rows: [row(of: target, end: now, seconds: 300)], in: window)
            },
            "location": "wifi", "cause": "wifi_signal",
            "window_start_unix_seconds": seconds(window.lowerBound),
            "window_end_unix_seconds": seconds(window.upperBound),
        ]
    }

    private func diagnosis(of target: DemoTarget, state: String, rows: [DemoRow], in window: ClosedRange<Date>) -> [String: Any] {
        let description: [String: Any] = [
            "target_identifier": target.identifier, "probe_name": target.probeName, "host": target.host,
            "address": target.address, "layer": target.layer, "ip_version": target.ipVersion ?? NSNull(),
            "state": state, "usual_median_milliseconds": target.usualMilliseconds, "problem": "",
        ]
        return description
            .adding(statistics(of: rows, measuredSeconds: measuredSeconds(in: window), intervalSeconds: target.intervalSeconds))
            .adding(["median_milliseconds": number(middleMedian(of: rows))])
    }

    /// The median of the row medians. A single slow row does not change it.
    private func middleMedian(of rows: [DemoRow]) -> Double? {
        let medians = rows.compactMap(\.median).sorted()
        return medians.isEmpty ? nil : medians[medians.count / 2]
    }

    private func diagnosedLink(signal: Double, strength: String) -> [String: Any] {
        [
            "gateway_addresses": ["192.168.1.1"], "has_tunnel": false, "interface_name": "en0", "is_connected": true,
            "is_wifi": true, "noise_dbm": -94, "received_bits_per_second": NSNull(), "sent_bits_per_second": NSNull(),
            "signal_dbm": signal, "signal_strength": strength, "tunnel_interface_names": [] as [Any],
        ]
    }

    // MARK: The diagnosis of a window

    /// The diagnosis of a window, with a simplified form of the rules of `deriba diagnose`.
    func diagnosis(in window: ClosedRange<Date>) -> [String: Any] {
        let measured = targets.map { target in
            let rows = rows(of: target, in: window)
            return (target: target, rows: rows, state: state(of: rows, usualMilliseconds: target.usualMilliseconds))
        }
        let badLayers = measured.filter { entry in !["ok", "unknown"].contains(entry.state) }.map(\.target.layer)

        var location = ("ok", "ok", "Your internet connection is working.", ["The router and 4 targets on the internet respond normally."])
        if measured.allSatisfy({ entry in entry.state == "unknown" }) {
            location = ("not_measured", "unknown", "Your internet connection was not measured in this time window.", [])
        } else if badLayers.contains("router") {
            location = ("wifi", "degraded", "The problem is in your Wi-Fi connection.",
                       ["The computer is connected to the router over Wi-Fi (en0). The signal is weak (-78 dBm).",
                        "The targets on the internet have the same problem, because their pings also pass through the router."])
        } else if badLayers.contains("internet") {
            location = ("provider", "down", "The problem is in the network of your internet provider (ISP).",
                       ["Your local network is working, because the router responds normally.",
                        "Therefore, the problem is between your router and the internet."])
        }
        return [
            "advice": [] as [Any], "explanation": location.3, "observations": [] as [Any], "marks": marks(in: window),
            "link": diagnosedLink(signal: -55, strength: "strong"),
            "severity": location.1, "summary": location.2, "location": location.0, "cause": cause(ofLocation: location.0),
            "targets": measured.map { entry in diagnosis(of: entry.target, state: entry.state, rows: entry.rows, in: window) },
            "window_start_unix_seconds": seconds(window.lowerBound), "window_end_unix_seconds": seconds(window.upperBound),
        ]
    }

    /// The demonstration uses a single `cause` for each `location`.
    private func cause(ofLocation location: String) -> String {
        switch location {
        case "ok": "none"
        case "wifi": "wifi_signal"
        default: location
        }
    }

    private func state(of rows: [DemoRow], usualMilliseconds usual: Double) -> String {
        let losses = rows.compactMap(\.lossPercent)
        guard !losses.isEmpty else {
            return "unknown"
        }
        let loss = losses.reduce(0, +) / Double(losses.count)
        let isSlow = (middleMedian(of: rows) ?? 0) >= max(2 * usual, usual + 20)
        return loss >= 95 ? "down" : loss >= 5 ? "lossy" : isSlow ? "slow" : "ok"
    }

    // MARK: The outages

    func outages(in window: ClosedRange<Date>) -> [String: Any] {
        let incidents = [
            incident(outage, kind: "outage", loss: 100, location: "provider", summary: "The problem is in the network of your internet provider (ISP).",
                     explanation: [
                         "Your local network is working, because the router responds normally.",
                         "4 targets on the internet are not responding.",
                         "Therefore, the problem is between your router and the internet.",
                     ], routerState: "ok", internetState: "down"),
            incident(wifiLoss, kind: "packet_loss", loss: 40, location: "wifi", summary: "The problem is in your Wi-Fi connection.",
                     explanation: [
                         "The router loses 40% of the pings.",
                         "The computer is connected to the router over Wi-Fi (en0). The signal is weak (-79 dBm).",
                         "The targets on the internet have the same problem, because their pings also pass through the router.",
                     ], routerState: "lossy", internetState: "lossy"),
        ].filter { incident in incident.period.overlaps(window) }
        return [
            "down_seconds": incidents.map(\.downSeconds).reduce(0, +), "incidents": incidents.map(\.document),
            "measured_seconds": measuredSeconds(in: window),
            "only_hours_until_unix_seconds": NSNull(),
            "targets": targets.map { target -> [String: Any] in
                ["target_identifier": target.identifier, "probe_name": target.probeName, "host": target.host,
                 "layer": target.layer, "ip_version": target.ipVersion ?? NSNull(), "problem": ""]
            },
            "window_start_unix_seconds": seconds(window.lowerBound), "window_end_unix_seconds": seconds(window.upperBound),
        ]
    }

    private func incident(
        _ period: ClosedRange<Date>, kind: String, loss: Double, location: String, summary: String,
        explanation: [String], routerState: String, internetState: String
    ) -> (period: ClosedRange<Date>, downSeconds: Double, document: [String: Any]) {
        let duration = period.upperBound.timeIntervalSince(period.lowerBound)
        let part: [String: Any] = ["start_unix_seconds": seconds(period.lowerBound), "end_unix_seconds": seconds(period.upperBound),
                                   "duration_seconds": duration]
        let downSeconds = kind == "outage" ? duration : 0
        let measured: [[String: Any]] = targets.map { target in
            let state = target.layer == "router" ? routerState : internetState
            return [
                "target_identifier": target.identifier, "layer": target.layer, "state": state,
                "loss_percent": state == "ok" ? 0 : loss, "reason": state == "ok" ? NSNull() : "no_answer",
                "median_milliseconds": state == "down" ? NSNull() : number(target.usualMilliseconds + (state == "ok" ? 0 : 70)),
                "usual_median_milliseconds": target.usualMilliseconds,
            ]
        }
        return (period, downSeconds, part.adding([
            "kind": kind, "is_ongoing": false, "down_seconds": downSeconds, "loss_percent": loss, "reason": "no_answer",
            "outages": kind == "outage" ? [part] : [],
            "location": location, "cause": cause(ofLocation: location), "summary": summary, "explanation": explanation,
            "link": kind == "outage" ? diagnosedLink(signal: -55, strength: "strong") : diagnosedLink(signal: -79, strength: "weak"),
            "marks": marks(in: period), "targets": measured,
        ]))
    }

    /// The text of `deriba outages --report`.
    func providerReport(in window: ClosedRange<Date>) -> String {
        let offset = TimeZone.current.secondsFromGMT(for: window.upperBound)
        let lines = [
            "Report on outages and packet loss of an internet connection",
            "",
            Self.wrapped("Time window: \(Self.time(window.lowerBound)) to \(Self.time(window.upperBound)). "
                + String(format: "All times are local times (UTC%+03d:%02d).", offset / 3_600, abs(offset) / 60 % 60)),
            Self.wrapped("Summary: The program Deriba measured this connection from a computer in the local network for 21.5 hours of the time window. "
                + "It detected 1 outage between the router of this network and the internet. The connection was interrupted for 25 min in total."),
            "",
            "Outages and periods of packet loss:",
            Self.wrapped("Outage from \(Self.time(outage.lowerBound)) to \(Self.time(outage.upperBound)) (25 min). None of the 4 targets on the internet responded, "
                + "while the router of the local network responded to all pings.", after: "  1. "),
            "",
            "Method:",
        ] + Self.methodOfReport.map { paragraph in Self.wrapped(paragraph, after: "  ") }
        return lines.joined(separator: "\n") + "\n"
    }

    private static let methodOfReport = [
        "Deriba sent requests (pings) to the following targets and recorded the number of lost pings per minute. "
            + "After three consecutive lost pings to a target, the program also recorded the exact times of the first lost ping and of the next reply.",
        "Targets on the internet: 1.1.1.1 (ICMP echo requests at intervals of 1 second), 8.8.8.8 (ICMP echo requests at intervals of 1 second), "
            + "9.9.9.9 (ICMP echo requests at intervals of 1 second) and www.apple.com (HTTP requests at intervals of 1 minute).",
        "Router: the default gateway of the computer (ICMP echo requests at intervals of 1 second).",
        "Outages are periods of at least two ping intervals in which none of the targets on the internet responded. "
            + "They begin when the last of these targets stops responding and end with the first reply from one of them. "
            + "Periods of packet loss contain at least two minutes in which more than half of these targets lost at least two pings and at least 5% of their pings. "
            + "For the packet loss, Deriba considers only targets whose interval is at most five times as long as the shortest one. "
            + "Problems that were less than one minute apart, and minutes with packet loss that were up to five minutes apart, form one period.",
        "The pings to the targets on the internet passed through the router of the local network. "
            + "During the listed periods, this router responded normally or had less than half of the packet loss of the targets on the internet. "
            + "Therefore, the problem occurred between the router and the internet, either in a separate modem or in the network of the internet provider.",
        "The report omits 1 other period in which the problem occurred in another part of the connection or could not be located.",
    ]

    /// Breaks a paragraph into lines of at most 100 characters, as deriba does. The first line begins with
    /// `prefix`, and the others are aligned with its text.
    private static func wrapped(_ paragraph: String, after prefix: String = "") -> String {
        var lines: [String] = []
        var line = ""
        for word in paragraph.split(separator: " ") {
            if !line.isEmpty, prefix.count + line.count + 1 + word.count > 100 {
                lines.append(line)
                line = ""
            }
            line += (line.isEmpty ? "" : " ") + word
        }
        return prefix + (lines + [line]).joined(separator: "\n" + String(repeating: " ", count: prefix.count))
    }

    /// For example "2026-12-20 14:03:12".
    private static func time(_ moment: Date) -> String {
        moment.formatted(Date.ISO8601FormatStyle(dateTimeSeparator: .space, timeZone: .current)
            .year().month().day().time(includingFractionalSeconds: false))
    }

    /// For example "14:03".
    private static func clockTime(_ moment: Date) -> String {
        String(time(moment).dropFirst("2026-12-20 ".count).prefix("14:03".count))
    }

    // MARK: Marks and events

    func marks(in window: ClosedRange<Date>) -> [[String: Any]] {
        func mark(_ kind: String, _ description: String, _ start: Date, _ end: Date) -> [String: Any]? {
            guard end >= window.lowerBound && start <= window.upperBound else {
                return nil
            }
            return ["kind": kind, "description": description, "start_unix_seconds": seconds(start), "end_unix_seconds": seconds(end)]
        }
        return [
            mark("asleep", "The computer was asleep.", asleep.lowerBound, asleep.upperBound),
            mark("network_changed", Self.changeOfNetwork, networkChanged, networkChanged),
            mark("note", "The technician replaced the modem.", noteRecorded, noteRecorded),
            mark("load_test", Self.resultOfLoadTest, loadTestEnded.addingTimeInterval(-22), loadTestEnded),
            mark("wifi_channel_changed", Self.changeOfChannel, channelChanged, channelChanged),
        ].compactMap { mark in mark }
    }

    private static let changeOfNetwork = "The computer was previously connected to the internet over IPv4 through en7 from 192.168.1.47 "
        + "with the gateway 192.168.1.1 and is now connected over IPv4 through en0 from 192.168.1.23 with the gateway 192.168.1.1. "
        + "The round-trip times before and after the change are not comparable."
    private static let resultOfLoadTest = "Deriba tested the connection under load and measured a download speed of 94.0 Mbit/s, "
        + "an upload speed of 18.5 Mbit/s and a round-trip time of 120.0 ms."
    private static let changeOfChannel = "The channel of the Wi-Fi connection of en0 changed from 36 to 149, "
        + "because the computer connected to another access point or its access point selected another channel. "
        + "The operating system does not tell the recorder which access point the computer uses."

    static func event(at occurredAt: Date, kind: String, description: String, more: [String: Any] = [:]) -> [String: Any] {
        let event: [String: Any] = [
            "event_number": Int(occurredAt.timeIntervalSince1970 * 1_000),
            "occurred_at_unix_seconds": Int(occurredAt.timeIntervalSince1970),
            "event_kind": kind,
            "description": description,
        ]
        return event.adding(more)
    }

    func events(in window: ClosedRange<Date>, notes: [(occurredAt: Date, text: String)]) -> [[String: Any]] {
        let alert: [String: Any] = ["target_identifier": "Internet.Cloudflare", "alert_name": "packetloss"]
        // The alert is raised after three minutes with packet loss. It is cleared when more than 15 minutes
        // without packet loss have passed.
        let raised = outage.lowerBound.addingTimeInterval(180)
        let cleared = outage.upperBound.addingTimeInterval(960)
        var events: [(Date, [String: Any])] = [
            (raised, Self.event(at: raised, kind: "alert_raised",
                                description: "The alert packetloss started for Internet.Cloudflare. 100% of the pings to 1.1.1.1 were lost "
                                    + "between \(Self.clockTime(raised.addingTimeInterval(-60))) and \(Self.clockTime(raised)), compared with the threshold of 10%.",
                                more: alert)),
            (cleared, Self.event(at: cleared, kind: "alert_cleared",
                                 description: "The alert packetloss ended for Internet.Cloudflare. "
                                     + "Between \(Self.clockTime(cleared.addingTimeInterval(-60))) and \(Self.clockTime(cleared)), 1.1.1.1 responded to all pings. "
                                     + "The alert started at \(Self.clockTime(raised)) and was active for 38 min.",
                                 more: alert)),
            (asleep.upperBound,
             Self.event(at: asleep.upperBound, kind: "computer_woke",
                        description: "The computer was asleep for about 2 h 30 min, unless its clock was set forward. "
                            + "The recorder could not measure the connection during this time.")),
            (networkChanged, Self.event(at: networkChanged, kind: "network_changed", description: Self.changeOfNetwork)),
            (noteRecorded, Self.event(at: noteRecorded, kind: "note", description: "The technician replaced the modem.")),
            (loadTestEnded, Self.event(at: loadTestEnded, kind: "load_test", description: Self.resultOfLoadTest)),
            (channelChanged, Self.event(at: channelChanged, kind: "wifi_channel_changed", description: Self.changeOfChannel)),
        ]
        for note in notes {
            events.append((note.occurredAt, Self.event(at: note.occurredAt, kind: "note", description: note.text)))
        }
        return events
            .filter { occurredAt, _ in occurredAt >= window.lowerBound }
            .sorted { first, second in first.0 < second.0 }
            .map { _, event in event }
    }
}
