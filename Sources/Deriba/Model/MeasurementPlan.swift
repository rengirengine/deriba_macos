import Foundation

/// The targets and notifications that the user selects in the settings.
///
/// The app writes the configuration file of Deriba from this plan and never parses that file.
struct MeasurementPlan: Codable, Equatable, Sendable {
    var targets: [PlannedTarget]
    var notifiesAboutPacketLoss = true
    var notifiesAboutLatency = true
    /// The latency alert notifies if the median round-trip time exceeds this value.
    var latencyLimitMilliseconds = 100
    /// The alerts that the user defined with patterns.
    var alertRules: [PlannedAlertRule] = []

    /// The targets of the starter configuration of Deriba. The first one also records its route, so the Route
    /// page has data.
    static let starter = MeasurementPlan(targets: [
        PlannedTarget(name: "Cloudflare", host: "1.1.1.1", method: .ping, recordsRoute: true),
        PlannedTarget(name: "Google", host: "8.8.8.8", method: .ping),
        PlannedTarget(name: "Quad9", host: "9.9.9.9", method: .ping),
        PlannedTarget(name: "Apple", host: "www.apple.com", method: .webPage),
    ])
}

/// A target on the internet or in the local network. The router is not included, because the diagnosis
/// requires it and the app always measures it.
struct PlannedTarget: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var host: String
    var method: Method = .ping
    /// Uses the Traceroute probe, which also measures all routers on the way.
    var recordsRoute = false
    /// Restricts the ping to IPv6. Otherwise, Deriba uses IPv4 if the network supports it.
    var usesIPv6 = false
    /// The port for the method `tcpConnection`.
    var port = 443
    /// The host name that a DNS query requests.
    var lookup = "example.com"
    /// The URL for the method `webPage`. deriba replaces `%host%` with the host.
    var urlFormat = Self.standardURLFormat

    static let standardURLFormat = "https://%host%/"

    enum Method: String, Codable, CaseIterable, Identifiable, Sendable {
        case ping
        /// The time to fetch a web page.
        case webPage
        /// The time to open a TCP connection.
        case tcpConnection
        /// The response time of a DNS server.
        case dnsQuery

        var id: String { rawValue }

        var title: String {
            switch self {
            case .ping: "Ping"
            case .webPage: "Web Page"
            case .tcpConnection: "TCP Connection"
            case .dnsQuery: "DNS Query"
            }
        }
    }
}

/// A custom alert. `pattern` describes the measurements of the latest minutes that cause a notification
/// (wiki/alerts.md).
struct PlannedAlertRule: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var type: AlertType = .loss
    var pattern: String
}

// Plans that an earlier version of the app stored do not contain the newer properties. The decoders use the
// default values for them. Otherwise, the stored targets would be lost.

extension MeasurementPlan {
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(targets: try container.decode([PlannedTarget].self, forKey: .targets))
        notifiesAboutPacketLoss = try container.decodeIfPresent(Bool.self, forKey: .notifiesAboutPacketLoss) ?? notifiesAboutPacketLoss
        notifiesAboutLatency = try container.decodeIfPresent(Bool.self, forKey: .notifiesAboutLatency) ?? notifiesAboutLatency
        latencyLimitMilliseconds = try container.decodeIfPresent(Int.self, forKey: .latencyLimitMilliseconds) ?? latencyLimitMilliseconds
        alertRules = try container.decodeIfPresent([PlannedAlertRule].self, forKey: .alertRules) ?? alertRules
    }
}

extension PlannedTarget {
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            name: try container.decode(String.self, forKey: .name),
            host: try container.decode(String.self, forKey: .host),
            method: try container.decode(Method.self, forKey: .method)
        )
        recordsRoute = try container.decodeIfPresent(Bool.self, forKey: .recordsRoute) ?? recordsRoute
        usesIPv6 = try container.decodeIfPresent(Bool.self, forKey: .usesIPv6) ?? usesIPv6
        port = try container.decodeIfPresent(Int.self, forKey: .port) ?? port
        lookup = try container.decodeIfPresent(String.self, forKey: .lookup) ?? lookup
        urlFormat = try container.decodeIfPresent(String.self, forKey: .urlFormat) ?? urlFormat
    }
}

extension PlannedTarget {
    /// The name of the Deriba probe that measures the target.
    var probeType: String {
        switch (method, recordsRoute, usesIPv6) {
        case (.ping, false, false): "ICMP"
        case (.ping, false, true): "ICMPv6"
        case (.ping, true, false): "Traceroute"
        case (.ping, true, true): "Traceroute6"
        case (.webPage, _, _): "Curl"
        case (.tcpConnection, _, _): "TCPPing"
        case (.dnsQuery, _, _): "DNS"
        }
    }

    /// The settings of the probe as the configuration file and `deriba live --set` expect them.
    var probeSettings: [(name: String, value: String)] {
        switch method {
        case .ping: []
        case .webPage: [("urlformat", urlFormat)]
        case .tcpConnection: [("port", String(port))]
        case .dnsQuery: [("lookup", lookup.trimmingCharacters(in: .whitespaces))]
        }
    }

    /// The method with its main setting, such as "TCP Connection to port 443".
    var methodTitle: String {
        switch method {
        case .ping: usesIPv6 ? "\(method.title) over IPv6" : method.title
        case .webPage: method.title
        case .tcpConnection: "\(method.title) to port \(port)"
        case .dnsQuery: "\(method.title) for \(lookup)"
        }
    }

    /// The target after the user entered the address of a website, such as `https://example.com/page`, as its
    /// host. A web page keeps the rest of the address. Nil if the address contains no host name.
    var withHostOfAddress: PlannedTarget? {
        let address = host.trimmingCharacters(in: .whitespaces)
        guard address.contains("://") else {
            return self
        }
        guard let parts = URLComponents(string: address), let scheme = parts.scheme, let name = parts.host, !name.isEmpty else {
            return nil
        }
        var target = self
        // The probes accept IPv6 addresses only without the brackets of a URL.
        target.host = name.trimmingCharacters(in: ["[", "]"])
        if method == .webPage {
            guard ["http", "https"].contains(scheme.lowercased()) else {
                return nil
            }
            let port = parts.port.map { port in ":\(port)" } ?? ""
            let path = parts.percentEncodedPath.isEmpty ? "/" : parts.percentEncodedPath
            let query = parts.percentEncodedQuery.map { query in "?\(query)" } ?? ""
            target.urlFormat = "\(scheme.lowercased())://%host%\(port)\(path)\(query)"
        }
        return target
    }

    /// A sentence about an invalid setting of the method, or nil.
    var problemOfMethod: String? {
        switch method {
        case .ping, .webPage:
            return nil
        case .tcpConnection:
            return (1...65_535).contains(port) ? nil : "The port must be between 1 and 65535."
        case .dnsQuery:
            let name = lookup.trimmingCharacters(in: .whitespaces)
            if name.isEmpty {
                return "Enter the host name for the DNS query."
            }
            return name.contains { character in character.isWhitespace || character == "#" }
                ? "The host name \(name) must not contain spaces or number signs."
                : nil
        }
    }
}

extension MeasurementPlan {
    /// A sentence about the first problem of the plan, or nil.
    var problem: String? {
        var sectionNames: Set<String> = []
        for target in targets {
            let host = target.host.trimmingCharacters(in: .whitespaces)
            if host.isEmpty {
                return "Enter a host name or an IP address for the target \(target.name.isEmpty ? "without a name" : target.name)."
            }
            if host.contains(where: { character in character.isWhitespace || character == "#" }) {
                return "The host \(host) must not contain spaces or number signs."
            }
            if let problem = target.problemOfMethod {
                return problem
            }
            let sectionName = Self.sectionName(for: target.name)
            if sectionName.isEmpty {
                return "Enter a name for the target with the host \(host)."
            }
            // Identifiers must differ in more than their case.
            if !sectionNames.insert(target.method.groupName + "." + sectionName.lowercased()).inserted {
                return "Two targets have the same name `\(sectionName)` in the configuration file. Choose a different name for one of these targets."
            }
        }
        if !(1...10_000).contains(latencyLimitMilliseconds) {
            return "The round-trip time limit must be between 1 and 10000 ms."
        }
        // The built-in alerts of the app.
        var alertNames: Set<String> = ["packetloss", "failedchecks", "latency"]
        for rule in alertRules {
            let sectionName = Self.sectionName(for: rule.name)
            if sectionName.isEmpty {
                return "Enter a name for the alert with the pattern \(rule.pattern)."
            }
            if !alertNames.insert(sectionName.lowercased()).inserted {
                return "Another alert has the name `\(sectionName)` in the configuration file. Choose a different name for your alert."
            }
        }
        return nil
    }

    /// The app recognizes its own configuration file by this line. If the line changed, the app would treat
    /// existing files as files of the user.
    static let firstLine = "# This file is written by the Deriba app. The app replaces it when"

    /// The configuration file in the format of SmokePing (wiki/configuration.md). It follows the starter
    /// configuration of `deriba config init` and uses only probes that work inside the App Sandbox.
    var configurationText: String {
        let lines = [
            Self.firstLine,
            "# the targets or the notifications change in its settings.",
        ] + alertLines + probeLines + targetLines
        return lines.joined(separator: "\n") + "\n"
    }

    /// In a pattern, each value represents one minute. The wildcard at the end keeps the alert active, so
    /// repeated failures cause a single notification.
    private var alertLines: [String] {
        func alert(_ name: String, type: AlertType, pattern: String, comment: String? = nil) -> [String] {
            ["", "+ " + name, "type = " + type.rawValue, "pattern = " + pattern, "edgetrigger = yes"]
                + (comment.map { comment in ["comment = " + comment] } ?? [])
        }
        let limit = latencyLimitMilliseconds
        var lines = ["", "*** Alerts ***", "to = notification"]
        lines += alert(
            "packetloss", type: .loss, pattern: ">=10%,*1*,>=10%,*1*,>=10%,*15*",
            comment: "at least 10% packet loss in three minutes with at most one other minute between two of them"
        )
        // These checks run six times a minute, so a single failure (17%) remains below the limit.
        lines += alert(
            "failedchecks", type: .loss, pattern: ">=20%,*1*,>=20%,*1*,>=20%,*15*",
            comment: "at least 20% failed checks in three minutes with at most one other minute between two of them"
        )
        lines += alert(
            "latency", type: .rtt, pattern: ">\(limit),>\(limit),>\(limit),>\(limit),>\(limit),*10*",
            comment: "median round-trip time above \(limit) ms in five consecutive minutes"
        )
        for rule in alertRules {
            lines += alert(
                Self.sectionName(for: rule.name), type: rule.type, pattern: rule.pattern.trimmingCharacters(in: .whitespaces)
            )
        }
        return lines
    }

    private var probeLines: [String] {
        ["", "*** Probes ***", "+ ICMP", "ipversion = auto", "", "+ Traceroute", "ipversion = auto"]
    }

    private var targetLines: [String] {
        var lines = ["", "*** Targets ***", "probe = ICMP"]
        lines += ["", "+ Local", "title = Your own network", "interval = 1"] + alertSetting(of: .ping)
        lines += ["", "++ Gateway", "host = _gateway"]
        for method in PlannedTarget.Method.allCases {
            let measured = targets.filter { target in target.method == method }
            if measured.isEmpty {
                continue
            }
            lines += ["", "+ " + method.groupName] + method.groupSettings + alertSetting(of: method)
            for target in measured {
                lines += ["", "++ " + Self.sectionName(for: target.name), "host = " + target.host.trimmingCharacters(in: .whitespaces)]
                lines += target.settings
            }
        }
        return lines
    }

    /// The line that assigns alerts to a group, or an empty list without alerts. Web pages have no latency
    /// alerts, because fetching a page often takes longer than the limit.
    private func alertSetting(of method: PlannedTarget.Method) -> [String] {
        func rules(of type: AlertType) -> [String] {
            alertRules.filter { rule in rule.type == type }.map { rule in Self.sectionName(for: rule.name) }
        }
        var alerts: [String] = []
        if notifiesAboutPacketLoss {
            alerts.append(method == .tcpConnection || method == .dnsQuery ? "failedchecks" : "packetloss")
        }
        alerts += rules(of: .loss)
        if method != .webPage {
            alerts += (notifiesAboutLatency ? ["latency"] : []) + rules(of: .rtt)
        }
        return alerts.isEmpty ? [] : ["alerts = " + alerts.joined(separator: ", ")]
    }

    /// Section names consist of letters, digits, hyphens and underscores. Names in other scripts are
    /// transliterated. The data file of a target has the same name, so changing this function would separate
    /// existing targets from their measurements.
    static func sectionName(for name: String) -> String {
        let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let latin = trimmed.applyingTransform(.toLatin, reverse: false) ?? trimmed
        var sectionName = ""
        for character in latin.folding(options: .diacriticInsensitive, locale: nil) {
            sectionName.append(allowed.contains(character) ? character : "_")
        }
        return sectionName
    }
}

extension PlannedTarget.Method {
    /// The section of the configuration file that contains the targets of this method.
    var groupName: String {
        switch self {
        case .ping: "Internet"
        case .webPage: "Web"
        case .tcpConnection: "TCP"
        case .dnsQuery: "DNS"
        }
    }

    /// The settings that all targets of the group share.
    fileprivate var groupSettings: [String] {
        switch self {
        case .ping: ["title = Targets on the internet", "interval = 1"]
        case .webPage: ["probe = Curl", "urlformat = \(PlannedTarget.standardURLFormat)", "title = Time to fetch a page over HTTPS"]
        case .tcpConnection: ["probe = TCPPing", "title = Time to open a TCP connection"]
        case .dnsQuery: ["probe = DNS", "title = Time to respond to a DNS query"]
        }
    }
}

extension PlannedTarget {
    /// The settings that differ from those of the group.
    fileprivate var settings: [String] {
        // The root of the target section already sets the probe to ICMP.
        let probe = method == .ping && probeType != "ICMP" ? ["probe = " + probeType] : []
        return probe + probeSettings
            .filter { setting in setting.value != PlannedTarget.standardURLFormat }
            .map { setting in "\(setting.name) = \(setting.value)" }
    }
}
