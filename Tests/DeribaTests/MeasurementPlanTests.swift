import Foundation
import Testing
@testable import Deriba

@Suite("The measurement plan of the settings")
struct MeasurementPlanTests {
    @Test("The starter plan has no problem and measures the router")
    func starter() {
        let plan = MeasurementPlan.starter
        #expect(plan.problem == nil)
        let text = plan.configurationText
        #expect(text.contains("+ Local\ntitle = Your own network\ninterval = 1\nalerts = packetloss, latency\n\n++ Gateway\nhost = _gateway"))
        #expect(text.contains("+ Internet\ntitle = Targets on the internet\ninterval = 1\nalerts = packetloss, latency\n"))
        #expect(text.contains("++ Cloudflare\nhost = 1.1.1.1\nprobe = Traceroute"))
        #expect(text.contains("+ Web\nprobe = Curl"))
        #expect(text.hasSuffix("\n"))
    }

    @Test("A name becomes a section name of the configuration", arguments: [
        ("Cloudflare", "Cloudflare"),
        ("Büro Köln", "Buro_Koln"),
        ("  my-router_2 ", "my-router_2"),
        ("a.b/c", "a_b_c"),
        ("Москва", "Moskva"),
        ("路由", "lu_you"),
        // The name of the data file of a target depends on this result, so the result must not change.
        ("Straße", "Stra_e"),
    ])
    func sectionNames(name: String, sectionName: String) {
        #expect(MeasurementPlan.sectionName(for: name) == sectionName)
    }

    @Test("The plan names its first problem")
    func problems() {
        var plan = MeasurementPlan(targets: [PlannedTarget(name: "Office", host: " ")])
        #expect(plan.problem?.contains("host name") == true)
        plan.targets = [PlannedTarget(name: "Office", host: "exa mple.org")]
        #expect(plan.problem?.contains("space") == true)
        plan.targets = [PlannedTarget(name: " ", host: "example.org")]
        #expect(plan.problem?.contains("Enter a name") == true)
        plan.targets = [PlannedTarget(name: "Office", host: "example.org"), PlannedTarget(name: "office", host: "example.com")]
        #expect(plan.problem?.contains("Two targets") == true)
        // A ping and a web page may have the same name, because they belong to different groups.
        plan.targets = [PlannedTarget(name: "Office", host: "example.org"), PlannedTarget(name: "Office", host: "example.org", method: .webPage)]
        #expect(plan.problem == nil)
        // Names in another alphabet remain different, even if they have the same number of letters.
        plan.targets = [PlannedTarget(name: "Москва", host: "example.org"), PlannedTarget(name: "Берлин", host: "example.com")]
        #expect(plan.problem == nil)
        // Both names result in the same section name of the configuration.
        plan.targets = [PlannedTarget(name: "a.b", host: "example.org"), PlannedTarget(name: "a b", host: "example.com")]
        #expect(plan.problem == "Two targets have the same name `a_b` in the configuration file. Choose a different name for one of these targets.")
        plan.targets = []
        plan.latencyLimitMilliseconds = 0
        #expect(plan.problem?.contains("limit") == true)
    }

    @Test("The address of a website becomes a host", arguments: [
        ("example.com", "example.com", "https://%host%/"),
        ("example.com/page", "example.com/page", "https://%host%/"),
        (" https://example.com ", "example.com", "https://%host%/"),
        ("https://example.com/a%20b?q=1#top", "example.com", "https://%host%/a%20b?q=1"),
        ("HTTP://192.168.1.1:8080/status", "192.168.1.1", "http://%host%:8080/status"),
        ("https://[2606:4700:4700::1111]/", "2606:4700:4700::1111", "https://%host%/"),
    ])
    func hostOfAddress(address: String, host: String, urlFormat: String) throws {
        let page = try #require(PlannedTarget(name: "Example", host: address, method: .webPage).withHostOfAddress)
        #expect(page.host == host)
        #expect(page.urlFormat == urlFormat)
        for method in PlannedTarget.Method.allCases where method != .webPage {
            let target = try #require(PlannedTarget(name: "Example", host: address, method: method).withHostOfAddress)
            #expect(target.host == host)
            #expect(target.urlFormat == PlannedTarget.standardURLFormat)
        }
    }

    @Test("An address without a host name is no target", arguments: ["https://", "https:///page", "://example.com", "file:///etc/hosts"])
    func addressWithoutHost(address: String) {
        #expect(PlannedTarget(name: "Example", host: address, method: .webPage).withHostOfAddress == nil)
        #expect(PlannedTarget(name: "Example", host: address).withHostOfAddress == nil)
    }

    @Test("Without notifications, no target names an alert")
    func notifications() {
        var plan = MeasurementPlan.starter
        plan.notifiesAboutPacketLoss = false
        plan.notifiesAboutLatency = false
        #expect(!plan.configurationText.contains("alerts ="))
        plan.notifiesAboutLatency = true
        plan.latencyLimitMilliseconds = 250
        #expect(plan.configurationText.contains("alerts = latency"))
        #expect(plan.configurationText.contains("pattern = >250,>250,>250,>250,>250,*10*\nedgetrigger = yes"))
        // The alert about latency does not apply to the time to fetch a web page.
        #expect(!plan.configurationText.contains("+ Web\nprobe = Curl\nurlformat = https://%host%/\ntitle = Time to fetch a page over HTTPS\nalerts"))
    }

    /// A plan with all methods and with alert rules of the user.
    static let everything: MeasurementPlan = {
        var plan = MeasurementPlan.starter
        plan.targets += [
            PlannedTarget(name: "Six", host: "2606:4700:4700::1111", usesIPv6: true),
            PlannedTarget(name: "Six Route", host: "2001:4860:4860::8888", recordsRoute: true, usesIPv6: true),
            PlannedTarget(name: "Mail", host: "mail.example.org", method: .tcpConnection, port: 993),
            PlannedTarget(name: "Resolver", host: "1.1.1.1", method: .dnsQuery, lookup: "example.org"),
        ]
        plan.alertRules = [
            PlannedAlertRule(name: "Heavy Loss", type: .loss, pattern: ">10%,>10%"),
            PlannedAlertRule(name: "slow", type: .rtt, pattern: ">250,>250"),
        ]
        return plan
    }()

    @Test("Each method has a group with its probe and its settings")
    func methods() {
        let plan = Self.everything
        #expect(plan.problem == nil)
        let text = plan.configurationText
        #expect(text.contains("++ Six\nhost = 2606:4700:4700::1111\nprobe = ICMPv6"))
        #expect(text.contains("++ Six_Route\nhost = 2001:4860:4860::8888\nprobe = Traceroute6"))
        #expect(text.contains("+ TCP\nprobe = TCPPing"))
        #expect(text.contains("++ Mail\nhost = mail.example.org\nport = 993"))
        #expect(text.contains("+ DNS\nprobe = DNS"))
        #expect(text.contains("++ Resolver\nhost = 1.1.1.1\nlookup = example.org"))
        // The configuration does not contain groups without targets.
        #expect(!MeasurementPlan.starter.configurationText.contains("+ TCP"))
        #expect(!MeasurementPlan.starter.configurationText.contains("+ DNS"))
    }

    @Test("The alert about packet loss has a higher limit for the methods with few checks per minute")
    func packetLoss() {
        let text = Self.everything.configurationText
        #expect(text.contains("+ packetloss\ntype = loss\npattern = >=10%,*1*,>=10%,*1*,>=10%,*15*\nedgetrigger = yes"))
        #expect(text.contains("+ failedchecks\ntype = loss\npattern = >=20%,*1*,>=20%,*1*,>=20%,*15*\nedgetrigger = yes"))
        #expect(text.contains("title = Time to open a TCP connection\nalerts = failedchecks, Heavy_Loss, latency, slow\n"))
        #expect(text.contains("title = Time to respond to a DNS query\nalerts = failedchecks, Heavy_Loss, latency, slow\n"))
    }

    @Test("A rule about the latency does not apply to the web pages")
    func rules() {
        let text = Self.everything.configurationText
        #expect(text.contains("+ Heavy_Loss\ntype = loss\npattern = >10%,>10%\nedgetrigger = yes"))
        #expect(text.contains("title = Your own network\ninterval = 1\nalerts = packetloss, Heavy_Loss, latency, slow"))
        #expect(text.contains("title = Time to fetch a page over HTTPS\nalerts = packetloss, Heavy_Loss\n"))
    }

    @Test("The plan names the problem of a rule and of a method")
    func problemsOfRulesAndMethods() {
        var plan = MeasurementPlan.starter
        for name in ["Latency", "PacketLoss", "failedchecks"] {
            plan.alertRules = [PlannedAlertRule(name: name, pattern: ">1%")]
            #expect(plan.problem?.contains("Another alert") == true)
        }
        plan.alertRules = [PlannedAlertRule(name: " ", pattern: ">1%")]
        #expect(plan.problem?.contains("Enter a name") == true)
        plan.alertRules = []
        plan.targets = [PlannedTarget(name: "Mail", host: "example.org", method: .tcpConnection, port: 0)]
        #expect(plan.problem?.contains("port") == true)
        plan.targets = [PlannedTarget(name: "Resolver", host: "1.1.1.1", method: .dnsQuery, lookup: " ")]
        #expect(plan.problem?.contains("DNS query") == true)
        plan.targets = [PlannedTarget(name: "Resolver", host: "1.1.1.1", method: .dnsQuery, lookup: "a b")]
        #expect(plan.problem?.contains("space") == true)
    }

    @Test("A plan that an earlier version has stored keeps its targets")
    func storedPlan() throws {
        let stored = Data("""
        {"targets": [{"id": "7E2A5B52-3C0F-4E0B-9B7B-0D6D7C1B7A11", "name": "Office", "host": "example.org",
          "method": "ping", "recordsRoute": true}],
         "notifiesAboutPacketLoss": false, "notifiesAboutLatency": true, "latencyLimitMilliseconds": 250}
        """.utf8)
        let plan = try JSONDecoder().decode(MeasurementPlan.self, from: stored)
        #expect(plan.targets.map(\.host) == ["example.org"])
        #expect(plan.targets.first?.recordsRoute == true)
        #expect(plan.targets.first?.port == 443)
        #expect(plan.latencyLimitMilliseconds == 250)
        #expect(!plan.notifiesAboutPacketLoss)
        #expect(plan.alertRules.isEmpty)
        // A plan that this version stores and reads again does not change.
        let everything = Self.everything
        #expect(try JSONDecoder().decode(MeasurementPlan.self, from: JSONEncoder().encode(everything)) == everything)
    }
}

/// Tests with the deriba program that it accepts the configuration that the app writes.
@Suite("The configuration of the plan", .enabled(if: Neighbor.hasRetro))
struct PlannedConfigurationTests {
    @Test("deriba accepts each plan of the settings without a warning", arguments: [
        MeasurementPlan.starter,
        MeasurementPlanTests.everything,
        MeasurementPlan(targets: [], notifiesAboutPacketLoss: false, notifiesAboutLatency: false),
        MeasurementPlan(targets: [PlannedTarget(name: "Büro Köln", host: "example.org", recordsRoute: true)], notifiesAboutPacketLoss: false),
    ])
    func check(plan: MeasurementPlan) async throws {
        try await Neighbor.withSeparateRetro { retro, folder in
            let file = folder.appending(path: "config/deriba/config")
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(plan.configurationText.utf8).write(to: file)
            let answer = try await Neighbor.runner(in: folder).output(of: .checkConfiguration(at: file))
            #expect(!String(decoding: answer, as: UTF8.self).contains("warning"), "\(String(decoding: answer, as: UTF8.self))")

            let targets = try await retro.diagnose().targets
            #expect(targets.count == plan.targets.count + 1)
            let rules = try await retro.alertRules()
            #expect(rules.map(\.alertName) == ["packetloss", "failedchecks", "latency"] + plan.alertRules.map { rule in MeasurementPlan.sectionName(for: rule.name) })
            for planned in plan.targets {
                let identifier = planned.method.groupName + "." + MeasurementPlan.sectionName(for: planned.name)
                let target = try #require(targets.first { target in target.targetIdentifier == identifier })
                let settings = try await retro.settings(ofTarget: identifier)
                #expect(settings.probe?.probeType == planned.probeType)
                // The Ping window uses the measurement method of the target.
                let pinged = PlannedTarget(host: target.host, probeName: target.probeName, settings: settings)
                #expect(pinged.probeType == planned.probeType)
                #expect(pinged.probeSettings.map(\.value) == planned.probeSettings.map(\.value))
            }
        }
    }

    @Test("deriba names the problem of a rule with a wrong pattern")
    func wrongPattern() async throws {
        try await Neighbor.withSeparateRetro { retro, folder in
            var plan = MeasurementPlan.starter
            plan.alertRules = [PlannedAlertRule(name: "Wrong", pattern: "banana")]
            let file = folder.appending(path: "config")
            try Data(plan.configurationText.utf8).write(to: file)
            await #expect(throws: RetroFailure.self) { try await retro.checkConfiguration(at: file) }
        }
    }
}
