import Foundation
import Testing
@testable import Deriba

/// The documents of the commands that describe the installation, the configuration and its alerts, and the
/// texts that the app derives from them.
@Suite("The documents about the configuration")
struct ConfigurationDocumentsTests {
    private func decode<Document: Decodable>(_ type: Document.Type, _ text: String) throws -> Document {
        try RetroJSON.decode(type, from: Data(text.utf8), of: .ofTest)
    }

    @Test("deriba doctor: sections with checks and notes, and the report to copy")
    func setupReport() throws {
        let report = try decode(SetupReport.self, """
        {"problem_count": 1, "sections": [
          {"kind": "platform", "title": "Platform", "notes": [],
           "checks": [{"state": "ok", "description": "darwin/arm64, go1.27.5, deriba 1d63dbc"}]},
          {"kind": "configuration", "title": "Configuration", "notes": [],
           "checks": [{"state": "problem", "description": "/a/config:5: unknown probe \\"Nope\\"\\n/a/config:9: unknown probe \\"No\\""}]},
          {"kind": "alert_delivery", "title": "Alert delivery", "notes": ["Run `deriba alerts send-test` to send a test message to all recipients."],
           "checks": [{"state": "absent", "description": "the notifier app is missing"},
                      {"state": "a_state_of_a_later_version", "description": "a check"}]}]}
        """)
        #expect(report.problemCount == 1)
        #expect(report.sections.map(\.title) == ["Platform", "Configuration", "Alert delivery"])
        #expect(report.sections.flatMap(\.checks).map(\.state) == [.ok, .problem, .absent, .unrecognized])
        #expect(report.sections[1].checks[0].lines == ["/a/config:5: unknown probe \"Nope\"", "/a/config:9: unknown probe \"No\""])
        #expect(report.text == """

        Platform
          [ok] darwin/arm64, go1.27.5, deriba 1d63dbc

        Configuration
          [!!] /a/config:5: unknown probe "Nope"
               /a/config:9: unknown probe "No"

        Alert delivery
          [--] the notifier app is missing
          [--] a check
               Run `deriba alerts send-test` to send a test message to all recipients.

        """)
    }

    @Test("deriba config paths: the files that a person opens have a kind of their own")
    func fileLocations() throws {
        let locations = try decode(FileLocationsDocument.self, """
        {"problem": "", "paths": [
          {"kind": "configuration_file", "path": "/a b/config", "exists": true, "chosen_because": "the XDG default, ~/.config"},
          {"kind": "daemon_socket", "path": "/a b/daemon.sock", "exists": false, "chosen_because": "inside the state directory"},
          {"kind": "event_log", "path": "/a b/events.jsonl", "exists": false, "chosen_because": "inside the state directory"}]}
        """).paths
        #expect(locations.map(\.kind) == [.configuration, .other, .eventLog])
        #expect(locations.map(\.exists) == [true, false, false])
        #expect(locations[0].url.path == "/a b/config")
        #expect(locations[0].chosenBecause == "the XDG default, ~/.config")
    }

    @Test("deriba config explain: a table of the settings with their origins")
    func effectiveSettings() throws {
        func origin(_ kind: String, _ description: String, line: Int? = nil) -> String {
            let position = line.map { line in "{\"file\": \"/a b/config\", \"line\": \(line)}" } ?? "null"
            return "{\"kind\": \"\(kind)\", \"section\": null, \"position\": \(position), \"description\": \"\(description)\"}"
        }
        let settings = try #require(try decode(EffectiveSettingsDocument.self, """
        {"targets": [{
          "target_identifier": "Web.Apple", "is_measured": true, "position": {"file": "/a b/config", "line": 49},
          "settings": [
            {"name": "host", "value": "www.example.org", "unit": "", "origin": \(origin("set_here", "set in the target section", line: 50))},
            {"name": "port", "value": "8443", "unit": "", "origin": \(origin("inherited", "inherited from the section Web", line: 46))},
            {"name": "alerts", "value": "", "unit": "", "origin": \(origin("set_here", "set in the target section", line: 48))}],
          "member_target_identifiers": [],
          "probe": {"probe_name": "Pages", "probe_type": "Curl", "position": null, "settings": [
            {"name": "interval", "value": "15", "unit": "seconds", "origin": \(origin("inherited", "inherited from the section *** Targets ***", line: 8))},
            {"name": "pace", "value": "automatic", "unit": "", "origin": \(origin("default", "default: an interval of 60 seconds"))},
            {"name": "timeout", "value": "1", "unit": "seconds", "origin": \(origin("default", "default of Curl probes"))},
            {"name": "port", "value": "8443", "unit": "", "origin": \(origin("target", "set for the target"))}]},
          "storage": {"data_file_path": "/a b/targets/Web.Apple.history", "hop_directory": "/a b/routers/Web.Apple", "kept_data": [
            {"resolution_seconds": null, "kept_seconds": 604800, "description": "individual pings for 7 days"},
            {"resolution_seconds": 60, "kept_seconds": 7776000, "description": "statistics per minute for 90 days"}]},
          "alerts": [{"alert_name": "slow", "alert_type": "rtt", "pattern": ">80", "pattern_explanation": "The median is above 80 ms."}]}]}
        """).targets.first)
        #expect(settings.sections.map(\.title) == ["Target Web.Apple", "Probe Pages", "Storage", "Alerts"])
        #expect(settings.probe?.probeType == "Curl")

        let target = settings.sections[0].rows
        #expect(target.map(\.name) == ["host", "port", "alerts"])
        #expect(target.map(\.value) == ["www.example.org", "8443", "(none)"])
        #expect(target.map(\.origin) == ["set in the target section", "inherited from the section Web", "set in the target section"])
        #expect(target[0].detailedOrigin == "set in the target section (/a b/config:50)")

        let probe = settings.sections[1].rows
        #expect(probe.map(\.value) == ["15 seconds", "automatic", "1 second", "8443"])
        #expect(probe.map(\.origin) == [
            "inherited from the section Targets", "default: an interval of 60 seconds", "default of Curl probes", "set for the target (see above)",
        ])
        #expect(probe.map(\.detailedOrigin)[..<2] == ["inherited from the section Targets (/a b/config:8)", "default: an interval of 60 seconds"])

        let storage = settings.sections[2].rows
        #expect(storage.map(\.name) == ["measurements of the target", "measurements of the routers", "stored data", "stored data"])
        #expect(storage.map(\.value) == [
            "/a b/targets/Web.Apple.history", "/a b/routers/Web.Apple", "individual pings for 7 days", "statistics per minute for 90 days",
        ])
        #expect(storage.map(\.origin) == ["", "", "", ""])
        #expect(storage[1].note.hasPrefix("The recorder stores these measurements in a separate file for each router"))

        #expect(settings.sections[3].rows == [.init(name: "slow", value: ">80", note: "The median is above 80 ms.")])
        #expect(settings.value(of: "host") == "www.example.org")
        #expect(settings.value(of: "interval") == "15")
        #expect(settings.value(of: "lookup") == nil)
    }

    @Test("deriba config explain: a group of targets has settings alone")
    func settingsOfGroup() throws {
        let settings = try #require(try decode(EffectiveSettingsDocument.self, """
        {"targets": [{"target_identifier": "Web", "is_measured": false, "position": {"file": "/config", "line": 4}, "settings": [
          {"name": "title", "value": "Pages", "unit": "", "origin":
            {"kind": "an_origin_of_a_later_version", "section": null, "position": null, "description": "set elsewhere"}}],
          "member_target_identifiers": [], "probe": null, "storage": null, "alerts": []}]}
        """).targets.first)
        #expect(settings.sections.map(\.title) == ["Target Web"])
        #expect(settings.sections[0].rows == [.init(name: "title", value: "Pages", origin: "set elsewhere", detailedOrigin: "set elsewhere")])
    }

    @Test("deriba alerts list: the rules with their targets, also of a type of a later version")
    func alertRules() throws {
        let rules = try decode(AlertsDocument.self, """
        {"alerts": [
          {"alert_name": "packetloss", "alert_type": "loss", "pattern": ">0%", "pattern_explanation": "The latest minute lost pings.",
           "comment": "", "recipients": [], "edge_triggered": true, "target_identifiers": ["Local.Gateway", "Internet.Cloudflare"]},
          {"alert_name": "shaky", "alert_type": "jitter", "pattern": ">5", "pattern_explanation": "The times differ.",
           "comment": "", "recipients": [], "edge_triggered": false, "target_identifiers": []}]}
        """).alerts
        #expect(rules.map(\.alertName) == ["packetloss", "shaky"])
        #expect(rules.map { rule in AlertType(rawValue: rule.alertType) } == [.loss, nil])
        #expect(rules.map(\.targetIdentifiers) == [["Local.Gateway", "Internet.Cloudflare"], []])
        #expect(rules[0].patternExplanation == "The latest minute lost pings.")
    }

    @Test("deriba alerts test: the conclusion")
    func patternTest() throws {
        #expect(try decode(PatternTest.self, #"{"pattern_matches": true}"#).conclusion
            == "Deriba would send a notification after these minutes.")
        #expect(try decode(PatternTest.self, #"{"pattern_matches": false}"#).conclusion
            == "Deriba would not send a notification after these minutes.")
    }

    @Test("deriba alerts send-test: the number of the messages, and what to check or what failed")
    func alertTestReport() throws {
        func report(_ deliveries: [(recipient: String, kind: String, error: String?)]) throws -> AlertTestReport {
            let elements = deliveries.map { delivery in
                """
                {"alert_name": "packetloss", "target_identifier": "Local.Gateway", "recipient": "\(delivery.recipient)",
                 "recipient_kind": "\(delivery.kind)", "succeeded": \(delivery.error == nil),
                 "error_message": \(delivery.error.map { error in "\"\(error)\"" } ?? "null"), "duration_milliseconds": 85}
                """
            }
            return try decode(AlertTestReport.self, "{\"deliveries\": [\(elements.joined(separator: ", "))]}")
        }
        let notification = (recipient: "notification", kind: "desktop_notification", error: String?.none)
        #expect(try report([notification]).sentences(ofAlert: nil) == ["The recorder sent 1 of 1 test message.", "Check whether the notifications appeared."])
        #expect(try report([notification, notification]).sentences(ofAlert: "packetloss")
            == ["The recorder sent 2 of 2 test messages.", "Check whether the notifications appeared."])
        #expect(try report([("a@example.org", "email", nil)]).sentences(ofAlert: nil).last == "Check whether the e-mails arrived.")
        #expect(try report([("|/a/program", "program", nil)]).sentences(ofAlert: nil).last == "Check whether the alert programs ran as expected.")
        #expect(try report([("a pigeon", "pigeon", nil)]).sentences(ofAlert: nil).last == "Check whether the test messages arrived.")
        #expect(try report([notification, ("|/a/program", "program", "the program exited with status 2")]).sentences(ofAlert: nil)
            == ["The recorder sent 1 of 2 test messages.", "|/a/program: the program exited with status 2"])
        #expect(try report([]).sentences(ofAlert: nil) == ["The recorder did not send a test message, because none of the targets uses an alert with a recipient."])
        #expect(try report([]).sentences(ofAlert: "latency") == ["The recorder did not send a test message, because neither the alert latency nor its targets have a recipient."])
    }

    @Test("deriba reload: what the recorder measures now")
    func reload() throws {
        #expect(try decode(ReloadDocument.self, """
        {"reloaded": true, "configuration_path": "/a.folder/config", "measured_target_count": 2, "probe_count": 1,
         "warnings": ["no target uses the alert slow"], "added_target_identifiers": ["Local.Second", "Web.Third"],
         "removed_target_identifiers": ["Web.First"]}
        """).text == """
        The recorder has loaded the configuration file and now measures 2 targets with 1 probe.
        The new targets are \(Format.list(["Local.Second", "Web.Third"])).
        The recorder no longer measures Web.First.
        Warning: no target uses the alert slow
        """)
        #expect(try decode(ReloadDocument.self, """
        {"measured_target_count": 1, "probe_count": 3, "warnings": [], "added_target_identifiers": [], "removed_target_identifiers": []}
        """).text == "The recorder has loaded the configuration file and now measures 1 target with 3 probes.")
    }
}
