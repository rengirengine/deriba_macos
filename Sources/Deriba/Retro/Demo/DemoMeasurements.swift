import Foundation

// The documents of the demonstration that contain the measurements of a time window.

extension DemoStory {
    private static let folder = "~/Library/Group Containers/DEMO.deriba/data/history"

    // MARK: The targets and the routers

    func report(in window: ClosedRange<Date>) -> [String: Any] {
        [
            "ip_versions": [["ip_version": 4, "target_count": 4, "targets_with_data": 4,
                             "median_milliseconds_average": 15.2, "loss_percent_average": 1.9]],
            "targets": targets.map { target in summary(of: target, in: window) },
            "window_start_unix_seconds": seconds(window.lowerBound), "window_end_unix_seconds": seconds(window.upperBound),
        ]
    }

    private func summary(of target: DemoTarget, in window: ClosedRange<Date>) -> [String: Any] {
        let description: [String: Any] = [
            "target_identifier": target.identifier, "probe_name": target.probeName, "host": target.host,
            "ip_version": target.ipVersion ?? NSNull(), "data_file_path": "\(Self.folder)/targets/\(target.identifier).history",
            "measured_since_unix_seconds": NSNull(), "problem": "",
        ]
        return description.adding(statistics(
            of: rows(of: target, in: window), measuredSeconds: measuredSeconds(in: window), intervalSeconds: target.intervalSeconds
        ))
    }

    func hops(of target: DemoTarget, in window: ClosedRange<Date>) -> [String: Any] {
        // If the route changed within the window, the statistics begin at the change.
        let hasRouteChange = window.contains(routeChanged)
        let counted = hasRouteChange ? routeChanged...window.upperBound : window
        let summary = summary(of: target, in: counted)
        var hops: [[String: Any]] = Self.route.enumerated().map { index, hop in
            let rows = rows(of: target, in: counted, distance: hop.distance)
            let description: [String: Any] = [
                "hop_number": index + 1, "addresses": hop.addresses, "problem": "",
                "names": hop.names, "domain": hop.names.isEmpty ? NSNull() : "example.net",
                "data_file_path": "\(Self.folder)/routers/\(target.identifier)/\(index + 1).history",
            ]
            return description.adding(statistics(
                of: rows, measuredSeconds: measuredSeconds(in: counted), intervalSeconds: Self.routeIntervalSeconds
            ))
        }
        // The loop goes from the target to the first router and keeps the lowest value.
        var continuingMedian = summary["median_milliseconds"] as? Double
        var continuingLoss = summary["loss_percent"] as? Double
        for index in hops.indices.reversed() {
            continuingMedian = [continuingMedian, hops[index]["median_milliseconds"] as? Double].compactMap(\.self).min()
            continuingLoss = [continuingLoss, hops[index]["loss_percent"] as? Double].compactMap(\.self).min()
            hops[index]["continuing_median_milliseconds"] = number(continuingMedian)
            hops[index]["continuing_loss_percent"] = number(continuingLoss)
        }
        let destinationHopNumber = Self.route.count + 1
        let lossPercent = summary["loss_percent"] as? Double ?? 0
        let firstWithLoss = hops.first { hop in
            hop["loss_percent"] is Double && (hop["continuing_loss_percent"] as? Double ?? 0) >= lossPercent / 2
        }
        let losesPings = lossPercent >= PingStatistics.smallestLossPercent
        return [
            "destination_hop_number": destinationHopNumber, "hops": hops,
            "loss_starts_at_hop_number": losesPings ? firstWithLoss?["hop_number"] ?? destinationHopNumber : NSNull(),
            "route_entries": routeEntries(in: window),
            "route_since_unix_seconds": hasRouteChange ? seconds(routeChanged) : NSNull(), "target": summary,
            "window_start_unix_seconds": seconds(window.lowerBound), "window_end_unix_seconds": seconds(window.upperBound),
        ]
    }

    private func routeEntries(in window: ClosedRange<Date>) -> [[String: Any]] {
        guard window.contains(routeChanged) else {
            return []
        }
        return [[
            "observed_at_unix_seconds": seconds(routeChanged), "kind": "route_changed",
            "descriptions": ["the router at hop 2 changed from 198.51.100.7 to 198.51.100.1"],
            "destination_hop_number": Self.route.count + 1,
            "hops": Self.route.enumerated().map { index, hop -> [String: Any] in
                ["hop_number": index + 1, "addresses": hop.addresses]
            },
        ]]
    }

    // MARK: The rows of a target or of a router

    func series(of target: DemoTarget, hopNumber: Int?, in window: ClosedRange<Date>) -> [String: Any] {
        let hop = hopNumber.map { number in Self.route[number - 1] }
        let rows = rows(of: target, in: window, distance: hop == nil ? 1 : hop?.distance)
        let address = hop == nil ? target.address : hop?.addresses.first
        let intervalSeconds = hop == nil ? target.intervalSeconds : Self.routeIntervalSeconds
        return [
            "measured_since_unix_seconds": NSNull(),
            "start_unix_seconds": seconds(window.lowerBound),
            "end_unix_seconds": seconds(window.upperBound),
            "hop_addresses": hop?.addresses ?? [],
            "hop_number": hopNumber ?? NSNull(),
            "host": target.host,
            "marks": marks(in: window),
            "resolution_seconds": resolutionSeconds(of: window),
            "rows": rows.map { row -> [String: Any] in
                let description: [String: Any] = [
                    "end_unix_seconds": seconds(row.end),
                    "end_time_iso8601": row.end.ISO8601Format(),
                    "address": address ?? NSNull(),
                    "distribution_milliseconds": row.distribution.map(number),
                ]
                return description.adding(statistics(of: [row], measuredSeconds: row.measuredSeconds, intervalSeconds: intervalSeconds))
            },
            "target_identifier": target.identifier,
        ]
    }

    func commaSeparatedValues(of series: [String: Any]) -> String {
        let columns = ["end_unix_seconds", "sent", "lost", "loss_percent", "median_milliseconds"]
        let rows = series["rows"] as? [[String: Any]] ?? []
        let lines = rows.map { row in
            columns.map { column in row[column].map { value in value is NSNull ? "" : "\(value)" } ?? "" }.joined(separator: ",")
        }
        return ([columns.joined(separator: ",")] + lines).joined(separator: "\n") + "\n"
    }

    // MARK: The link

    func linkSample(at moment: Date) -> [String: Any] {
        let second = UInt64(moment.timeIntervalSince1970)
        let burst = noise(second / 20) > 0.7 ? 9.0 : 1.0
        return [
            "interface_name": "en0", "occurred_at_unix_seconds": Int(moment.timeIntervalSince1970),
            "received_bits_per_second": (400_000 + 1_800_000 * noise(second)) * burst,
            "sent_bits_per_second": 120_000 + 380_000 * noise(second &+ 5),
            "signal_dbm": -78 + (4 * noise(second &+ 9)).rounded(), "signal_strength": "weak",
        ]
    }

    func link(in window: ClosedRange<Date>) -> [String: Any] {
        [
            "history": ["start_unix_seconds": seconds(window.lowerBound), "end_unix_seconds": seconds(window.upperBound),
                        "resolution_seconds": resolutionSeconds(of: window), "rows": linkRows(in: window)],
            "history_problem": "", "interface_name": "en0",
            "network": "IPv4 through en0 from 192.168.1.23 with the gateway 192.168.1.1",
            "problems": [] as [Any], "received_bits_per_second": 1_250_000, "sent_bits_per_second": 310_000,
            "signal_strength": "weak", "tunnel_interface_names": [] as [Any], "wifi": wifi(signal: -78),
        ]
    }

    private func linkRows(in window: ClosedRange<Date>) -> [[String: Any]] {
        rowEnds(in: window).filter { end in !asleep.contains(end) }.map { end in
            let seed = UInt64(end.timeIntervalSince1970 / 60)
            let isWeak = slowWifi.contains(end) || wifiLoss.contains(end)
            let isUploading = upload.contains(end)
            return [
                "end_unix_seconds": seconds(end), "noise_dbm": -94 + (2 * noise(seed &+ 1)).rounded(),
                "signal_dbm": (isWeak ? -78 : -52) - (6 * noise(seed &+ 2)).rounded(),
                "signal_strength": isWeak ? "weak" : "strong",
                "received_bits_per_second": (300_000 + 5_000_000 * noise(seed &+ 3) * noise(seed &+ 4)).rounded(),
                "sent_bits_per_second": isUploading ? 8_000_000 : (150_000 + 300_000 * noise(seed &+ 5)).rounded(),
                "transmit_rate_megabits_per_second": isWeak ? 144 : 866, "tunnel_share": 0,
                "known_minutes": resolutionSeconds(of: window) / 60,
            ]
        }
    }

    func wifi(signal: Double) -> [String: Any] {
        [
            "network_name": NSNull(), "access_point": NSNull(), "channel": 149, "band_gigahertz": 5,
            "channel_width_megahertz": 80, "signal_dbm": signal, "noise_dbm": -94,
            "transmit_rate_megabits_per_second": 866, "phy_mode": "802.11ax",
        ]
    }

    // MARK: The traffic and the load test

    func load(in window: ClosedRange<Date>, busyAbove limit: BusyLimit = .standard) -> [String: Any] {
        // In `link(in:)`, downloads reach about 5 Mbit/s and uploads 8 Mbit/s. With a higher limit, no minute
        // is busy.
        let receives = limit.bitsPerSecond < 5_000_000
        let sends = limit.bitsPerSecond < 8_000_000
        func group(minutes: Int, median: Double, loss: Double) -> [String: Any] {
            ["minutes": minutes, "median_milliseconds": median, "loss_percent": loss]
        }
        let noMinutes: [String: Any] = ["minutes": 0, "median_milliseconds": NSNull(), "loss_percent": NSNull()]
        let loaded: [[String: Any]] = targets.filter { target in target.layer == "internet" }.map { target in
            let isSlowed = target.identifier == "Internet.Cloudflare"
            let usual = target.usualMilliseconds
            return [
                "target_identifier": target.identifier, "probe_name": target.probeName, "host": target.host,
                "idle": group(minutes: 1_080, median: usual, loss: 0),
                "receiving": receives ? group(minutes: 190, median: usual * 1.02, loss: 0) : noMinutes,
                "sending": sends ? group(minutes: 20, median: usual * (isSlowed ? 7.5 : 1), loss: isSlowed ? 20 : 0) : noMinutes,
                "receiving_effect": receives ? "none" : "unknown",
                "sending_effect": !sends ? "unknown" : isSlowed ? "slower_and_more_loss" : "none",
                "minutes_without_link": 0, "problem": "",
            ]
        }
        return [
            "busy_above_bits_per_second": limit.bitsPerSecond,
            "findings": sends ? ["Internet.Cloudflare responded more slowly and lost more pings while the computer sent data. "
                + "Compared with the idle minutes, the median round-trip time increased from 12.0 ms to 90.0 ms and the packet loss from 0% to 20%."] : [],
            "targets": loaded,
            "window_start_unix_seconds": seconds(window.lowerBound), "window_end_unix_seconds": seconds(window.upperBound),
        ]
    }

    func loadTest(endedAt: Date) -> [String: Any] {
        [
            "base_round_trip_time_milliseconds": 18, "loaded_round_trip_time_milliseconds": 120, "effect": "slower",
            "started_at_unix_seconds": seconds(endedAt) - 22,
            "ended_at_unix_seconds": seconds(endedAt),
            "findings": ["The round-trip time increased from 18.0 ms to 120.0 ms under load, which is 6.7 times as long. "
                + "Therefore, other programs can respond slowly during large uploads and downloads."],
            "interface_name": "en0", "received_bits_per_second": 94_000_000, "sent_bits_per_second": 18_500_000,
            "responsiveness_round_trips_per_minute": 500, "recorded": true, "record_problem": "",
        ]
    }
}

extension [String: Any] {
    /// Merges two dictionaries. The values of `others` replace existing ones.
    func adding(_ others: [String: Any]) -> [String: Any] {
        merging(others) { _, other in other }
    }
}
