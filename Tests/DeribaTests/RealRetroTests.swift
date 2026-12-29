import Foundation
import Testing
@testable import Deriba

/// Reads the documents of this Mac with the deriba program of the source tree.
///
/// A command may fail with a sentence, for example `deriba status` if the recorder is not running. If it
/// succeeds, its document must decode. Commands that write files use a separate folder
/// (`Neighbor.withSeparateRetro`).
@Suite("The documents of deriba", .enabled(if: Neighbor.hasRetro))
struct RealRetroTests {
    private let retro = Neighbor.retro

    private func isAboutUnreadableDocument(_ failure: RetroFailure) -> Bool {
        failure.sentence.hasPrefix("The app could not read the output of")
    }

    private func decodes<Document>(_ name: String, _ read: () async throws -> Document) async {
        do {
            _ = try await read()
        } catch let failure as RetroFailure {
            #expect(!isAboutUnreadableDocument(failure), "\(name): \(failure.sentence)")
            #expect(!failure.sentence.isEmpty, "\(name)")
        } catch {
            Issue.record("\(name): \(error)")
        }
    }

    @Test("The documents of the time windows decode", arguments: [TimeWindow.Span.oneHour, .oneDay, .thirtyDays])
    func windows(span: TimeWindow.Span) async {
        let window = TimeWindow.last(span)
        await decodes("events") { try await retro.events(window) }
        await decodes("outages") { try await retro.outages(window) }
        await decodes("link") { try await retro.link(window) }
        await decodes("load") { try await retro.load(window) }
        await decodes("report") { try await retro.report(window) }
        await decodes("diagnose") { try await retro.diagnose(window) }
        await decodes("load --busy-above") { try await retro.load(window, busyAbove: .megabits10) }
        await decodes("outages --report") { try await retro.outagesReport(window) }
    }

    @Test("The documents of this moment decode")
    func now() async {
        await decodes("status") { try await retro.status() }
        await decodes("diagnose") { try await retro.diagnose() }
    }

    @Test("The series and the route of each target decode")
    func targets() async throws {
        let diagnosis: DiagnoseDocument
        do {
            diagnosis = try await retro.diagnose()
        } catch let failure as RetroFailure {
            // Without a configuration, there are no targets to read.
            #expect(!isAboutUnreadableDocument(failure), "\(failure.sentence)")
            return
        }
        for target in diagnosis.targets {
            await decodes("export \(target.targetIdentifier)") {
                try await retro.series(targetIdentifier: target.targetIdentifier, .standard)
            }
            if target.probeName == "Traceroute" {
                await decodes("hops \(target.targetIdentifier)") {
                    try await retro.hops(targetIdentifier: target.targetIdentifier, .standard)
                }
            }
        }
    }

    @Test("The files of a new installation, from its configuration to its checks")
    func installation() async throws {
        try await Neighbor.withSeparateRetro { retro, folder in
            // Without a configuration, deriba recommends creating one.
            do {
                _ = try await retro.report(.standard)
                Issue.record("deriba report did not need a configuration")
            } catch {
                #expect(Advice([error.sentenceForUser]).actions == [.createConfiguration])
            }

            try await retro.createConfiguration()
            await #expect(throws: RetroFailure.self) { try await retro.createConfiguration() }

            // This build of deriba cannot check a license, so it does not lock any functions.
            #expect(try await retro.license().state == .unlimited)
            await #expect(throws: RetroFailure.self) { try await retro.addLicense(key: "DRB1.a.b") }

            let locations = try await retro.fileLocations()
            #expect(Set(locations.map(\.kind)) == Set(FileLocation.Kind.allCases))
            let configuration = try #require(locations.first { location in location.kind == .configuration })
            #expect(configuration.exists)
            #expect(configuration.path.hasPrefix(folder.path))

            let report = try await retro.checkSetup()
            #expect(report.sections.count >= 5, "\(report.text)")
            #expect(report.sections.allSatisfy { section in !section.title.isEmpty && !section.checks.isEmpty })

            let rules = try await retro.alertRules()
            #expect(!rules.isEmpty)
            #expect(rules.allSatisfy { rule in AlertType(rawValue: rule.alertType) != nil && !rule.patternExplanation.isEmpty })
        }
    }

    @Test("deriba has the option with which the App Store app locks the questions")
    func optionOfStoreApp() async throws {
        // Without a text, deriba stops before it checks the connection. An unknown option has another reason.
        let failure = await #expect(throws: RetroFailure.self) { try await retro.ask("", isUnlicensed: true) }
        #expect(try #require(failure).sentence.contains("TEXT"))
    }

    @Test("The app takes over the configuration of the command line, and deriba reads the new one")
    func takeOver() async throws {
        try await Neighbor.withSeparateRetro { retro, folder in
            try await retro.createConfiguration()
            let file = folder.appending(path: "config/deriba/config")
            let starter = try Data(contentsOf: file)
            let ownership = await ConfigurationStore.ownership(ofFile: file)
            #expect(ownership == .person(file: file))
            let configuration = await ConfigurationStore(ownership: ownership, retro: retro, defaults: MemoryDefaults())
            let copy = try #require(await configuration.placeOfCopy)
            await configuration.takeOver()
            await configuration.change { plan in
                plan.targets.append(PlannedTarget(name: "Home", host: "192.0.2.1"))
            }
            #expect(await configuration.problem == nil)
            try #expect(Data(contentsOf: copy) == starter)
            #expect(try await retro.diagnose().targets.map(\.targetIdentifier).contains("Internet.Home"))
        }
    }

    @Test("A command that requires the recorder reports that it is not running")
    func stoppedDaemon() async throws {
        try await Neighbor.withSeparateRetro { retro, _ in
            let failure = await #expect(throws: RetroFailure.self) { try await retro.reload() }
            #expect(failure?.isAboutStoppedDaemon == true, "\(failure?.sentence ?? "")")
        }
    }

    /// `deriba doctor` exits with status 1 if it finds a problem. The app must nevertheless show its
    /// document.
    @Test("The checks of a configuration with two problems")
    func checksOfWrongConfiguration() async throws {
        try await Neighbor.withSeparateRetro { retro, folder in
            let file = folder.appending(path: "config/deriba/config")
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            let text = "*** Targets ***\nprobe = Nope\n+ A\nhost = 192.0.2.1\nport = many\n"
            try Data(text.utf8).write(to: file)
            let report = try await retro.checkSetup()
            #expect(report.problemCount > 0)
            let check = try #require(report.sections.first { section in section.title == "Configuration" }?.checks.first)
            #expect(check.state == .problem)
            #expect(check.lines.allSatisfy { line in line.hasPrefix(file.path + ":") }, "\(check.lines)")
            // The other commands require a configuration without problems.
            await #expect(throws: RetroFailure.self) { try await retro.alertRules() }
        }
    }

    @Test("The settings of each target have names, values and origins")
    func effectiveSettings() async throws {
        try await Neighbor.withSeparateRetro { retro, _ in
            try await retro.createConfiguration()
            for target in try await retro.diagnose().targets {
                let settings = try await retro.settings(ofTarget: target.targetIdentifier)
                #expect(settings.sections.count >= 3, "\(settings.sections)")
                #expect(settings.targetIdentifier == target.targetIdentifier)
                #expect(settings.value(of: "host") == target.host)
                #expect(settings.sections[1].rows.contains { row in row.name == "interval" && row.value.contains(" second") })
                for section in settings.sections.prefix(2) {
                    for row in section.rows {
                        #expect(!row.name.isEmpty && !row.value.isEmpty && !row.origin.isEmpty, "\(row)")
                    }
                }
            }
        }
    }

    @Test("A pattern has an explanation, a test and a reason when it is wrong")
    func patterns() async throws {
        #expect(try await retro.explanation(ofPattern: ">10%,>10%", type: .loss).contains("all of the latest 2 minutes"))
        #expect(try await retro.test(pattern: ">10%,>10%", type: .loss, history: "0,20,30").patternMatches)
        #expect(!(try await retro.test(pattern: ">10%,>10%", type: .loss, history: "20,30,0").patternMatches))
        #expect(try await retro.test(pattern: "==S,>100", type: .rtt, history: "120", isWholeHistory: true).patternMatches)
        await #expect(throws: RetroFailure.self) {
            try await retro.explanation(ofPattern: ">10%", type: .rtt)
        }
        await #expect(throws: RetroFailure.self) {
            try await retro.test(pattern: ">10%", type: .loss, history: "many")
        }
    }

    /// The demonstration explains and tests patterns without Deriba. Its results and its error messages must
    /// be the same as those of the deriba program.
    @Test("The demonstration reads a pattern as Deriba does", arguments: [
        (">10%", AlertType.loss, "0,20"), (">=10%,*1*,>=10%,*1*,>=10%,*15*", .loss, "0,20,0,30,40,0,0"),
        (">1.5%,*1*,!=2%", .loss, "3,U"), (">100,>100,>100,>100,>100,*10*", .rtt, "20,130,120,120,130,140,20"), (">=80,!=90", .rtt, "80,90"), ("!=90", .rtt, "U"),
        ("==S,>5%,>5%", .loss, "10,20"), ("==U,==U", .rtt, "10,U,U"), ("!=U,==U", .loss, "10,U"), ("<=5%,==0%", .loss, "5,0"),
        ("*3*", .loss, "0"), ("==S", .rtt, "0"), (">1%,==S", .loss, "0"), (">S", .loss, "0"), (">U", .rtt, "0"),
        ("*0*,>1%", .loss, "0"), (">10%", .rtt, "0"), (">10", .loss, "0"), ("banana", .loss, "0"), (">10%,", .loss, "0"), (">x%", .loss, "0"),
    ])
    func demonstratedPatterns(pattern: String, type: AlertType, history: String) async throws {
        func answer(_ ask: () async throws -> String) async -> String {
            do {
                return try await ask()
            } catch {
                return error.sentenceForUser
            }
        }
        let demonstration = Retro(runner: DemoRetroRunner())
        async let expected = answer { try await retro.explanation(ofPattern: pattern, type: type) }
        async let actual = answer { try await demonstration.explanation(ofPattern: pattern, type: type) }
        #expect(await actual == expected)
        for isWhole in [false, true] {
            async let expected = answer {
                try await retro.test(pattern: pattern, type: type, history: history, isWholeHistory: isWhole).conclusion
            }
            async let actual = answer {
                try await demonstration.test(pattern: pattern, type: type, history: history, isWholeHistory: isWhole).conclusion
            }
            #expect(await actual == expected, "\(pattern) with \(history)")
        }
    }

    /// The rows of a measurement of this Mac. The measurement ends after three rows.
    private func liveRows(probeType: String, settings: [String] = [], intervalSeconds: Double) async throws -> LiveRows? {
        var rows: LiveRows?
        for try await line in retro.live(
            hosts: ["127.0.0.1"], probeType: probeType, settings: settings, intervalSeconds: intervalSeconds
        ) {
            switch line {
            case .start(let start): rows = LiveRows(start)
            case .update(let update): rows?.add(update)
            case .event(let event): rows?.add(event)
            case .other: break
            }
            if let count = rows?.hosts.first?.series.rows.count, count >= 3 {
                break
            }
        }
        return rows
    }

    @Test("Live pings come second by second, and a host without an answer has its reason", .stopsHang)
    func live() async throws {
        let answering = try #require(try await liveRows(probeType: "ICMP", intervalSeconds: 0.5)?.hosts.first)
        #expect(answering.id == "127.0.0.1")
        #expect(answering.problem == nil)
        #expect(answering.series.rows.map(\.step).prefix(3) == [0, 1, 2])
        #expect(answering.series.rows.allSatisfy { row in row.statistics.sent == 2 && row.repliesMilliseconds.count == 2 })

        // No program accepts connections on this port.
        let silent = try #require(try await liveRows(probeType: "TCPPing", settings: ["port=1"], intervalSeconds: 1)?.hosts.first)
        #expect(silent.problem?.contains("connection refused") == true)
        #expect(silent.summary?.lastMilliseconds == nil)

        await #expect(throws: RetroFailure.self) {
            try await liveRows(probeType: "TCPPing", settings: ["port=99999"], intervalSeconds: 1)
        }
    }

    @Test("The live pings of the recorder have the targets of the configuration and the reason why nothing arrives", .stopsHang)
    func livePingsOfTargets() async throws {
        try await Neighbor.withSeparateRetro { retro, _ in
            try await retro.createConfiguration()
            let targets = try await retro.diagnose().targets
            var rows: LiveRows?
            reading: for try await line in retro.live(targetIdentifiers: targets.map(\.targetIdentifier)) {
                switch line {
                case .start(let start): rows = LiveRows(start)
                case .update(let update):
                    rows?.add(update)
                    break reading
                case .event, .other: break
                }
            }
            let first = try #require(rows)
            #expect(first.hosts.map(\.id) == targets.map(\.targetIdentifier))
            #expect(first.hosts.allSatisfy { host in host.series.rows.isEmpty })
            #expect(Advice(first.notes).actions == [.startRecording], "\(first.notes)")
        }
    }

    @Test("The login service is installed while its file exists")
    func loginService() async throws {
        let file = URL.libraryDirectory.appending(path: "LaunchAgents/org.deriba.plist")
        #expect(try await retro.isLoginServiceInstalled() == FileManager.default.fileExists(atPath: file.path))
    }
}
