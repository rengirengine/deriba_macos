import Foundation
import Testing
@testable import Deriba

@Suite("The rules of wiki/json.md")
struct RetroJSONTests {
    @Test("A field in snake_case is the property with the same words", arguments: [
        ("median_milliseconds", "medianMilliseconds"),
        ("signal_dbm", "signalDbm"),
        ("window_start_unix_seconds", "windowStart"),
        ("only_hours_until_unix_seconds", "onlyHoursUntil"),
        ("ip_versions", "ipVersions"),
        ("host", "host"),
    ])
    func propertyNames(field: String, property: String) {
        #expect(RetroJSON.propertyName(ofField: field) == property)
    }

    private struct Sample: Decodable {
        let occurredAt: Date
        let lossPercent: Double?
        let location: ProblemLocation
        let names: [String]
    }

    @Test("Times are Unix seconds, an unknown number is null, and new fields and values are accepted")
    func lenientDecoding() throws {
        let document = Data("""
        {"occurred_at_unix_seconds": 1797778557, "loss_percent": null, "location": "a_location_of_a_later_version",
         "names": [], "a_field_of_a_later_version": {"x": 1}}
        """.utf8)
        let sample = try RetroJSON.decode(Sample.self, from: document, of: .ofTest)
        #expect(sample.occurredAt == Date(timeIntervalSince1970: 1_797_778_557))
        #expect(sample.lossPercent == nil)
        #expect(sample.location == ProblemLocation.unrecognized)
        #expect(sample.names.isEmpty)
    }

    @Test("Names that cannot be resolved are a problem at the DNS server")
    func nameResolution() throws {
        let location = try RetroJSON.decode([ProblemLocation].self, from: Data(#"["name_resolution"]"#.utf8), of: .ofTest)
        #expect(location == [.nameResolution])
        #expect(location.map(\.title) == ["DNS Server"])
    }

    @Test("The last line of deriba live is accepted, and so is a line of a later version", arguments: ["end", "a_kind_of_a_later_version"])
    func lineOfUnknownKind(kind: String) throws {
        let line = try RetroJSON.decode(LiveLine.self, from: Data(#"{"kind": "\#(kind)"}"#.utf8), of: .ofTest)
        guard case .other = line else {
            Issue.record("\(line)")
            return
        }
    }

    @Test("A line about missing events is not an event, and the lines after it follow")
    func missingEvents() async throws {
        let event = Data(#"{"occurred_at_unix_seconds": 1797778557, "event_kind": "note", "description": "A note."}"#.utf8)
        let retro = Retro(runner: RunnerWithLines(
            lines: [Data(#"{"events_are_missing":true}"#.utf8), event],
            failure: RetroFailure(sentence: "The command ended.")
        ))
        var lines: [EventLine] = []
        await #expect(throws: RetroFailure.self) {
            for try await line in retro.followEvents() {
                lines.append(line)
            }
        }
        #expect(lines == [.eventsAreMissing, .event(try RetroJSON.decode(Event.self, from: event, of: .ofTest))])
    }

    @Test("A document without a field that the app needs fails with a sentence")
    func missingField() {
        let document = Data(#"{"loss_percent": 1.5}"#.utf8)
        #expect {
            try RetroJSON.decode(Sample.self, from: document, of: .ofTest)
        } throws: { error in
            error.sentenceForUser.hasPrefix("The app could not read the output of `deriba test`: the field ")
        }
    }

    @Test("A message of standard error loses the name of the program")
    func errorOutput() {
        let message = Data("deriba: the recorder is not running, because its socket does not exist.\n".utf8)
        #expect(RetroFailure.sentence(fromErrorOutput: message, of: .status)
            == "The recorder is not running, because its socket does not exist.")
    }

    @Test("If only an administrator can do something, the message contains the whole command, without the key or the link itself", arguments: [
        (RetroCommand.addLicense(key: "DRB1.a.b"), "Run `sudo deriba license add KEY` in Terminal, with your key instead of KEY"),
        (.connectCompany(link: "https://deriba.example/join/CODE"), "Run `sudo deriba connect LINK` in Terminal, with your link instead of LINK"),
        (.disconnectCompany, "Run `sudo deriba disconnect` in Terminal"),
    ])
    func commandForAllUsers(command: RetroCommand, sentence: String) {
        let message = "deriba: this command requires administrator rights, because Deriba runs for all users of this Mac. Run it with sudo\n"
        #expect(RetroFailure.sentence(fromErrorOutput: Data(message.utf8), of: command)
            == "This command requires administrator rights, because Deriba runs for all users of this Mac. \(sentence)")
    }

    @Test("A message about an option loses the usage and the option", arguments: [
        ("deriba: invalid --metrics-address \"abc\". Use an IP address and port, such as 127.0.0.1:9375\nusage: deriba service install [--dry-run]\nRun `deriba help service install` to see all options.\n",
         "Invalid address \"abc\". Use an IP address and port, such as 127.0.0.1:9375"),
        ("deriba: --metrics-address \"127.0.0.1:0\" requires a port from 1 to 65535\nusage: deriba start\n",
         "Address \"127.0.0.1:0\" requires a port from 1 to 65535"),
        ("deriba: Deriba did not start the recorder, because the recorder cannot serve GET /metrics on 127.0.0.1:9375 (--metrics-address): address already in use\n",
         "Deriba did not start the recorder, because the recorder cannot serve GET /metrics on 127.0.0.1:9375: address already in use"),
    ])
    func usage(message: String, sentence: String) {
        #expect(RetroFailure.sentence(fromErrorOutput: Data(message.utf8), of: .status) == sentence)
    }
}
