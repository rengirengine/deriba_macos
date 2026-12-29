import Foundation
import Testing
@testable import Deriba

/// The settings, the configuration file and the recorder must always have the same plan.
@Suite("The configuration of the app")
@MainActor
struct ConfigurationStoreTests {
    /// The error of `deriba reload` while the recorder is stopped.
    private static let stopped = "The recorder is not running (its socket /nowhere/deribad.sock does not exist). Start the recorder with `deriba start`"

    /// Runs a test with a configuration file in a temporary folder. `reloadProblem` is the error of `deriba
    /// reload`. The file contains `personalText`, as if the user had written it, or the text that the app
    /// writes if `personalText` is nil.
    private func withConfiguration(
        reloadProblem: String,
        personalText: String? = nil,
        duringCheck: @escaping @Sendable (URL) throws -> Void = { _ in },
        _ test: (ConfigurationStore, URL) async throws -> Void
    ) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "configuration-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "config")
        let retro = Retro(runner: RunnerWithAnswers { command in
            if command.arguments.first == "config" {
                try duringCheck(file)
            }
            guard command.arguments.first == "reload" else {
                return nil
            }
            throw RetroFailure(sentence: reloadProblem)
        })
        if let personalText {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(personalText.utf8).write(to: file)
        }
        let ownership = ConfigurationStore.ownership(ofFile: file)
        let configuration = ConfigurationStore(ownership: ownership, retro: retro, defaults: MemoryDefaults())
        try configuration.writeConfigurationIfMissing()
        try await test(configuration, file)
    }

    @Test("A change that the recorder does not take leaves the plan and the file as they were", arguments: [
        "Deriba could not reach the recorder, because it did not respond within 10 seconds.",
        // The recorder runs, although its answer contains `deriba start`.
        "The recorder did not load the changed configuration: /nowhere/config is not readable. The recorder continues to use the previous configuration. Restart the recorder with `deriba stop` and `deriba start` to load the changed file",
    ])
    func refusedChange(problem: String) async throws {
        try await withConfiguration(reloadProblem: problem) { configuration, file in
            let text = try String(contentsOf: file, encoding: .utf8)
            await configuration.change { plan in
                plan.targets.removeLast()
            }
            #expect(configuration.problem == problem)
            #expect(configuration.plan == .starter)
            try #expect(String(contentsOf: file, encoding: .utf8) == text)
            // Saving the same values again clears the problem.
            await configuration.change { _ in }
            #expect(configuration.problem == nil)
        }
    }

    @Test("A change while the recorder is stopped waits in the file for its next start")
    func changeOfStoppedRecorder() async throws {
        try await withConfiguration(reloadProblem: Self.stopped) { configuration, file in
            await configuration.change { plan in
                plan.targets.removeLast()
            }
            #expect(configuration.problem == nil)
            #expect(configuration.plan.targets.count == MeasurementPlan.starter.targets.count - 1)
            try #expect(String(contentsOf: file, encoding: .utf8) == configuration.plan.configurationText)
        }
    }

    @Test("A change that begins during another one keeps both")
    func simultaneousChanges() async throws {
        try await withConfiguration(reloadProblem: Self.stopped) { configuration, file in
            async let first: Void = configuration.change { plan in
                plan.latencyLimitMilliseconds = 250
            }
            async let second: Void = configuration.change { plan in
                plan.notifiesAboutPacketLoss = false
            }
            _ = await (first, second)
            #expect(configuration.problem == nil)
            #expect(configuration.plan.latencyLimitMilliseconds == 250)
            #expect(!configuration.plan.notifiesAboutPacketLoss)
            try #expect(String(contentsOf: file, encoding: .utf8) == configuration.plan.configurationText)
        }
    }

    @Test("Without its preferences, the app does not replace the targets of its earlier file without a copy")
    func lostPreferences() async throws {
        var earlier = MeasurementPlan.starter
        earlier.targets.append(PlannedTarget(name: "Mine", host: "my-server.example"))
        try await withConfiguration(reloadProblem: Self.stopped, personalText: earlier.configurationText) { configuration, file in
            #expect(!configuration.canEdit)
            let copy = try #require(configuration.placeOfCopy)
            await configuration.takeOver()
            #expect(configuration.canEdit)
            try #expect(String(contentsOf: copy, encoding: .utf8) == earlier.configurationText)
        }
        // The app replaces the file of the starter plan without asking, because the user cannot lose any
        // changes.
        try await withConfiguration(reloadProblem: Self.stopped, personalText: MeasurementPlan.starter.configurationText) { configuration, _ in
            #expect(configuration.canEdit)
        }
    }

    @Test("The app stores the plan of its first file, whose text can be another one in a later version")
    func planOfFirstFile() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "configuration-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let defaults = MemoryDefaults(), ownership = ConfigurationStore.Ownership.app(file: folder.appending(path: "config"))
        try ConfigurationStore(ownership: ownership, retro: Retro(runner: DemoRetroRunner()), defaults: defaults).writeConfigurationIfMissing()
        let stored = try #require(defaults.data(forKey: Preferences.measurementPlan.key))
        #expect(try JSONDecoder().decode(MeasurementPlan.self, from: stored) == .starter)
    }

    @Test("The app changes only a file that it wrote itself")
    func ownershipOfFile() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "configuration-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "config")
        #expect(ConfigurationStore.ownership(ofFile: file) == .app(file: file))
        try Data(MeasurementPlan.starter.configurationText.utf8).write(to: file)
        #expect(ConfigurationStore.ownership(ofFile: file) == .app(file: file))
        try Data("*** Targets ***\n".utf8).write(to: file)
        #expect(ConfigurationStore.ownership(ofFile: file) == .person(file: file))
    }

    private static let personalText = "*** Targets ***\nprobe = ICMP\n+ Mine\nhost = 192.0.2.1\n"

    @Test("The app copies the file of a person before it manages the targets, and an earlier copy stays")
    func takeOver() async throws {
        try await withConfiguration(reloadProblem: Self.stopped, personalText: Self.personalText) { configuration, file in
            let folder = file.deletingLastPathComponent()
            func text(of name: String) throws -> String {
                try String(contentsOf: folder.appending(path: name), encoding: .utf8)
            }
            // Nothing changes without the permission of the user.
            #expect(!configuration.canEdit)
            await configuration.change { plan in
                plan.targets = []
            }
            try #expect(FileManager.default.contentsOfDirectory(atPath: folder.path) == ["config"])
            try #expect(text(of: "config") == Self.personalText)

            try Data("an earlier copy".utf8).write(to: folder.appending(path: "config.before-app"))
            #expect(configuration.placeOfCopy?.lastPathComponent == "config.before-app-2")
            await configuration.takeOver()
            #expect(configuration.problem == nil)
            try #expect(text(of: "config.before-app") == "an earlier copy")
            try #expect(text(of: "config.before-app-2") == Self.personalText)
            try #expect(text(of: "config") == MeasurementPlan.starter.configurationText)
            #expect(configuration.canEdit)
            #expect(configuration.placeOfCopy == nil)
            await configuration.change { plan in
                plan.targets.removeLast()
            }
            try #expect(text(of: "config") == configuration.plan.configurationText)
            #expect(configuration.plan != .starter)
        }
    }

    private static let answerAboutPerson = "Another program has changed the configuration file since Deriba wrote it. To keep these changes, Deriba did not overwrite the file. If you want to replace it, click Manage the Targets in the App in the settings."

    @Test("A file that a person writes while the app runs stays, and the app offers to copy it")
    func fileOfPersonAfterStart() async throws {
        try await withConfiguration(reloadProblem: Self.stopped) { configuration, file in
            #expect(configuration.canEdit)
            try Data(Self.personalText.utf8).write(to: file)
            await configuration.change { plan in
                plan.targets.removeLast()
            }
            #expect(configuration.problem == Self.answerAboutPerson)
            #expect(configuration.plan == .starter)
            #expect(configuration.ownership == .person(file: file))
            try #expect(String(contentsOf: file, encoding: .utf8) == Self.personalText)
            try #expect(FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path) == ["config"])
            await configuration.takeOver()
            #expect(configuration.canEdit)
            try #expect(String(contentsOf: file.appendingPathExtension("before-app"), encoding: .utf8) == Self.personalText)
        }
    }

    @Test("A file that a person saves during the check stays")
    func fileOfPersonDuringCheck() async throws {
        let text = Self.personalText
        try await withConfiguration(reloadProblem: Self.stopped, duringCheck: { file in
            try Data(text.utf8).write(to: file)
        }) { configuration, file in
            await configuration.change { plan in
                plan.targets.removeLast()
            }
            #expect(configuration.problem == Self.answerAboutPerson)
            #expect(configuration.ownership == .person(file: file))
            try #expect(String(contentsOf: file, encoding: .utf8) == text)
            try #expect(FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path) == ["config"])
        }
    }

    @Test("A file with the name config.new belongs to the person")
    func fileWithNameOfCandidate() async throws {
        try await withConfiguration(reloadProblem: Self.stopped) { configuration, file in
            let other = file.appendingPathExtension("new")
            try Data(Self.personalText.utf8).write(to: other)
            await configuration.change { plan in
                plan.targets.removeLast()
            }
            #expect(configuration.problem == nil)
            try #expect(String(contentsOf: other, encoding: .utf8) == Self.personalText)
        }
    }

    @Test("A link to a disk that is not connected belongs to the person")
    func linkToMissingDisk() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "configuration-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "config"), destination = "/Volumes/not-connected-\(UUID().uuidString)/config"
        try FileManager.default.createSymbolicLink(atPath: file.path, withDestinationPath: destination)
        #expect(ConfigurationStore.ownership(ofFile: file) == .person(file: file))
        try #expect(FileManager.default.destinationOfSymbolicLink(atPath: file.path) == destination)
    }

    @Test("The file of a person stays, without a copy, when the recorder does not take the plan of the app")
    func refusedTakeOver() async throws {
        try await withConfiguration(reloadProblem: "The recorder did not respond.", personalText: Self.personalText) { configuration, file in
            await configuration.takeOver()
            #expect(configuration.problem == "The recorder did not respond.")
            #expect(!configuration.canEdit)
            try #expect(String(contentsOf: file, encoding: .utf8) == Self.personalText)
            try #expect(FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path) == ["config"])
        }
    }

    @Test("A configuration file that is a link stays a link, and its copy has the text of the person")
    func takeOverOfLink() async throws {
        try await withConfiguration(reloadProblem: Self.stopped, personalText: Self.personalText) { configuration, file in
            let original = file.deletingLastPathComponent().appending(path: "original")
            try FileManager.default.moveItem(at: file, to: original)
            try FileManager.default.createSymbolicLink(at: file, withDestinationURL: original)
            let copy = try #require(configuration.placeOfCopy)
            await configuration.takeOver()
            #expect(configuration.problem == nil)
            try #expect(FileManager.default.destinationOfSymbolicLink(atPath: file.path) == original.path)
            try #expect(String(contentsOf: file, encoding: .utf8) == MeasurementPlan.starter.configurationText)
            try #expect(String(contentsOf: copy, encoding: .utf8) == Self.personalText)
        }
    }

    @Test("A stored plan that the app cannot read stays in the preferences")
    func unreadablePlan() async throws {
        let stored = Data(#"{"targets": "from a later version"}"#.utf8)
        let defaults = MemoryDefaults()
        defaults.set(stored, forKey: "measurementPlan")
        let configuration = ConfigurationStore(ownership: .demonstration, retro: Retro(runner: DemoRetroRunner()), defaults: defaults)
        #expect(configuration.plan == .starter)
        #expect(configuration.problem?.contains("`unreadableMeasurementPlan`") == true)
        // The next change replaces the plan that the app could not read, but a copy remains in the
        // preferences.
        await configuration.change { plan in
            plan.targets.removeLast()
        }
        #expect(configuration.problem == nil)
        #expect(defaults.data(forKey: "measurementPlan") != stored)
        #expect(defaults.data(forKey: "unreadableMeasurementPlan") == stored)
    }
}
