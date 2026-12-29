import Foundation

// The documents of the demonstration that describe the installation, the settings and the alerts.

extension DemoStory {
    // MARK: The installation

    /// This folder does not exist.
    private static let folder = "~/Library/Group Containers/DEMO.deriba"

    static let recorderIsNotRunning = "the recorder is not running (its socket \(folder)/state/deribad.sock does not exist). "
        + "Start the recorder with `deriba start`"

    private static let reasonOfFolder = "inside the container of the app group from the environment variable DERIBA_APP_GROUP"

    func setupReport(isRecording: Bool, startsAtLogin: Bool) -> [String: Any] {
        func section(_ kind: String, _ title: String, notes: [String] = [], _ checks: [(state: String, description: String)]) -> [String: Any] {
            [
                "kind": kind,
                "title": title,
                "checks": checks.map { check in ["state": check.state, "description": check.description] },
                "notes": notes,
            ]
        }
        return [
            "problem_count": 0,
            "sections": [
                section("platform", "Platform", [("ok", "This is version demo of Deriba, compiled with go1.27.5 for macOS on arm64.")]),
                section("paths", "Paths", [
                    ("ok", "Deriba uses the configuration file \(Self.folder)/config (\(Self.reasonOfFolder))."),
                    ("ok", "Deriba uses the state directory \(Self.folder)/state (\(Self.reasonOfFolder))."),
                ]),
                section("configuration", "Configuration", [
                    ("ok", "The configuration file \(Self.folder)/config does not contain errors. "
                        + "With this file, the recorder measures \(targets.count) targets and stores the measurements in \(Self.folder)/data."),
                ]),
                section("network", "Network", [
                    ("ok", "The computer is connected to the internet over IPv4 through en0. "
                        + "In the configuration file, the host _gateway stands for the router 192.168.1.1."),
                    ("absent", "The computer is not connected to the internet over IPv6."),
                ]),
                section("icmp", "ICMP sockets (for the probes ICMP, ICMPv6, Traceroute and Traceroute6)", [
                    ("ok", "Deriba can open unprivileged datagram sockets."),
                    ("ok", "Traceroute probes can receive the replies of IPv4 routers through unprivileged datagram sockets."),
                ]),
                section(
                    "alert_delivery", "Alert delivery",
                    notes: ["Run `deriba alerts send-test` to send a test message to all recipients."],
                    [("ok", "macOS displays the alerts as notifications, which the notifier app at "
                        + "/Applications/Deriba.app/Contents/Helpers/DeribaNotifier.app/Contents/MacOS/deriba-notifier sends.")]
                ),
                section("daemon", "Recorder (deribad)", [
                    isRecording
                        ? ("ok", "The recorder is running (process 4711). Other programs can access its API through the socket \(Self.folder)/state/deribad.sock.")
                        : ("absent", Self.recorderIsNotRunning),
                    startsAtLogin
                        ? ("ok", "With the login service in ~/Library/LaunchAgents/org.deriba.plist, launchd starts the recorder whenever you log in.")
                        : ("absent", "The recorder does not start when you log in, because the login service of launchd is not installed. "
                            + "Run `deriba service install` to install the service."),
                ]),
            ],
        ]
    }

    /// `exists` is false, which disables the button Show in Finder.
    func fileLocations() -> [String: Any] {
        func path(_ kind: String, _ name: String, _ reason: String) -> [String: Any] {
            ["kind": kind, "path": "\(Self.folder)/\(name)", "exists": false, "chosen_because": reason]
        }
        return [
            "paths": [
                path("configuration_file", "config", Self.reasonOfFolder),
                path("data_directory", "data", Self.reasonOfFolder),
                path("state_directory", "state", Self.reasonOfFolder),
                path("daemon_log", "state/deribad.log", "inside the state directory"),
                path("event_log", "state/events.jsonl", "inside the state directory"),
            ],
            "problem": "",
        ]
    }

    /// The document of `deriba reload --json`.
    func reloadAnswer() -> [String: Any] {
        [
            "reloaded": true,
            "configuration_path": "\(Self.folder)/config",
            "measured_target_count": targets.count,
            "probe_count": Set(targets.map(\.probeName)).count,
            "added_target_identifiers": [] as [String],
            "removed_target_identifiers": [] as [String],
            "warnings": [] as [String],
        ]
    }

    func settings(of target: DemoTarget) -> [String: Any] {
        func setHere(_ line: Int, in section: String = "target section") -> [String: Any] {
            origin("set_here", "set in the \(section)", line: line)
        }
        func inherited(from section: String, _ line: Int) -> [String: Any] {
            origin("inherited", "inherited from the section \(section)", section: section, line: line)
        }
        func standard(_ description: String) -> [String: Any] {
            origin("default", description)
        }
        func setting(_ name: String, _ value: String, unit: String = "", _ origin: [String: Any]) -> [String: Any] {
            ["name": name, "value": value, "unit": unit, "origin": origin]
        }
        let name = TargetName(identifier: target.identifier)
        let probeDefault = standard("default of \(target.probeName) probes")
        let isPage = target.probeName == "Curl"
        let interval = target.intervalSeconds
        let savingInterval = min(5 * interval, 60).formatted()
        return [
            "target_identifier": target.identifier,
            "is_measured": true,
            "position": position(line: 49),
            "settings": [
                setting("host", target.host, setHere(50)),
                setting("probe", target.probeName, target.measuresHops ? setHere(51) : inherited(from: "*** Targets ***", 32)),
                setting("title", name.name, standard("default: the name of the section")),
                setting("alerts", isPage ? "packetloss" : "packetloss, latency", inherited(from: name.group, 47)),
            ],
            "member_target_identifiers": [] as [String],
            "probe": [
                "probe_name": target.probeName,
                "probe_type": target.probeName,
                "position": position(line: 28),
                "settings": [
                    setting("interval", interval.formatted(), unit: "seconds", isPage
                        ? setHere(29, in: "probe section")
                        : standard("default: the usual interval of \(target.probeName) probes")),
                ] + (target.measuresHops ? [
                    setting("routeinterval", Self.routeIntervalSeconds.formatted(), unit: "seconds",
                            standard("default: many routers respond only to a limited number of pings per second")),
                ] : []) + [
                    setting("pace", "automatic",
                            standard("default: an interval of \(savingInterval) seconds on battery power and in Low Power Mode")),
                ] + (isPage ? [
                    setting("urlformat", "https://%host%/", origin("target", "set for the target")),
                ] : [
                    setting("timeout", "1.5", unit: "seconds", probeDefault),
                    setting("packetsize", "56", unit: "bytes", probeDefault),
                    setting("ipversion", "auto", setHere(29, in: "probe section")),
                ]),
            ] as [String: Any],
            "storage": [
                "data_file_path": "\(Self.folder)/data/history/targets/\(target.identifier).history",
                "hop_directory": target.measuresHops ? "\(Self.folder)/data/history/routers/\(target.identifier)" : NSNull(),
                "kept_data": [
                    ["resolution_seconds": NSNull(), "kept_seconds": 604_800, "description": "individual pings for 7 days"],
                    ["resolution_seconds": 60, "kept_seconds": 7_776_000, "description": "statistics per minute for 90 days"],
                    ["resolution_seconds": 3_600, "kept_seconds": 157_680_000, "description": "statistics per hour for 5 years"],
                ],
            ] as [String: Any],
            "alerts": [] as [Any],
        ]
    }

    private func position(line: Int) -> [String: Any] {
        ["file": "\(Self.folder)/config", "line": line]
    }

    /// `line` is nil for a value that is not set in the configuration file.
    private func origin(_ kind: String, _ description: String, section: String? = nil, line: Int? = nil) -> [String: Any] {
        [
            "kind": kind,
            "section": section ?? NSNull(),
            "position": line.map(position(line:)) ?? NSNull(),
            "description": description,
        ]
    }

    /// The alerts in the configuration that `deriba config init` creates.
    static let alertPatterns: [(name: String, type: AlertType, pattern: String)] = [
        ("packetloss", .loss, ">=10%,*1*,>=10%,*1*,>=10%,*15*"),
        ("latency", .rtt, ">100,>100,>100,>100,>100,*10*"),
    ]

    func alertRules() -> [[String: Any]] {
        Self.alertPatterns.map { alert in
            let measured = targets.filter { target in alert.type == .loss || target.probeName != "Curl" }
            return [
                "alert_name": alert.name,
                "alert_type": alert.type.rawValue,
                "pattern": alert.pattern,
                "pattern_explanation": (try? DemoPattern(alert.pattern, type: alert.type).explanation) ?? "",
                "comment": "",
                "recipients": [["recipient": "notification", "recipient_kind": "desktop_notification"]],
                "edge_triggered": true,
                "target_identifiers": measured.map(\.identifier),
            ]
        }
    }

    /// Reports a successful delivery without sending a message.
    func testDelivery(ofAlert alertName: String) -> [String: Any] {
        [
            "alert_name": alertName,
            "target_identifier": "Local.Gateway",
            "recipient": "notification",
            "recipient_kind": "desktop_notification",
            "succeeded": true,
            "error_message": NSNull(),
            "duration_milliseconds": 100,
        ]
    }
}
