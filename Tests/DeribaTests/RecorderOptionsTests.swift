import Foundation
import ServiceManagement
import Synchronization
import Testing
@testable import Deriba

@Suite("The options of the recorder")
@MainActor
struct RecorderOptionsTests {
    private let retro = Retro(runner: DemoRetroRunner())

    private func recorder(
        agent: (any LoginAgent)? = nil, website: WebsiteEdition? = nil, retro: Retro? = nil, defaults: UserDefaults = MemoryDefaults(),
        ownership: ConfigurationStore.Ownership = .demonstration
    ) async -> (Recorder, Monitor) {
        let retro = retro ?? self.retro
        let monitor = Monitor(retro: retro)
        await monitor.read()
        let configuration = ConfigurationStore(ownership: ownership, retro: retro, defaults: defaults)
        return (Recorder(retro: retro, monitor: monitor, configuration: configuration, agent: agent, website: website, defaults: defaults), monitor)
    }

    @Test("The recording starts at login, and it goes on without the service")
    func startsAtLogin() async throws {
        let (recorder, monitor) = await recorder()
        #expect(recorder.startsAtLogin == nil)
        await recorder.readLoginService()
        #expect(recorder.startsAtLogin == false)
        await recorder.setStartsAtLogin(true)
        #expect(recorder.startsAtLogin == true)
        #expect(monitor.isRecording)
        await recorder.setStartsAtLogin(false)
        #expect(recorder.startsAtLogin == false)
        #expect(monitor.isRecording)
        #expect(recorder.problemOfLoginService == nil)
    }

    @Test("The app from the website starts its recorder at login, until somebody turns that off")
    func firstStartOfWebsiteEdition() async throws {
        let (recorder, monitor) = await recorder(website: WebsiteEdition(version: "1.0", isInstalled: true))
        await recorder.stop()
        await recorder.start()
        #expect(recorder.startsAtLogin == true)
        #expect(monitor.isRecording)
        await recorder.setStartsAtLogin(false)
        await recorder.stop()
        await recorder.start()
        #expect(recorder.startsAtLogin == false)
        #expect(monitor.isRecording)
    }

    @Test("The app does not start its recorder from the disk image of the download")
    func diskImage() async throws {
        let (recorder, monitor) = await recorder(website: WebsiteEdition(version: "1.0", isInstalled: false))
        await recorder.stop()
        await recorder.start()
        let problem = "After a restart of your Mac, macOS would not find the recorder at the current location of Deriba. Move Deriba to your Applications folder, and open it there."
        #expect(recorder.problem == problem)
        #expect(recorder.titleOfProblem == "The Recording Did Not Start")
        #expect(!monitor.isRecording)
        await recorder.setStartsAtLogin(true)
        #expect(recorder.problemOfLoginService == problem)
        #expect(!monitor.isRecording)
    }

    @Test("The start at login writes the first configuration, without which deriba does not start")
    func firstStartAtLogin() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "recorder-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "config")
        let (recorder, _) = await recorder(website: WebsiteEdition(version: "1.0", isInstalled: true), ownership: .app(file: file))
        await recorder.stop()
        await recorder.setStartsAtLogin(true)
        #expect(recorder.problemOfLoginService == nil)
        #expect(FileManager.default.fileExists(atPath: file.path))
    }

    /// Provides the demonstration and counts the starts of the recorder.
    private final class Starts: Sendable {
        private let count = Mutex(0)
        /// If true, the recorder does not respond to `deriba status` and `deriba stop`.
        let isSilent = Mutex(false)
        var value: Int { count.withLock(\.self) }

        /// Returns a new demonstration with its own recorder. The count includes the starts of all these
        /// recorders.
        func retro() -> Retro {
            Retro(runner: RunnerWithAnswers { command in
                if command.arguments.first == "start" {
                    self.count.withLock { count in count += 1 }
                }
                if self.isSilent.withLock(\.self), [.status, .stop].contains(command) {
                    throw RetroFailure(sentence: "The recorder did not respond.")
                }
                return nil
            })
        }
    }

    @Test("After an update, the app also starts the new recorder if the first start was the one at login")
    func updateAfterStartAtLogin() async throws {
        let starts = Starts(), retro = starts.retro(), defaults = MemoryDefaults()
        let (first, _) = await recorder(website: WebsiteEdition(version: "1.0", isInstalled: true), retro: retro, defaults: defaults)
        await first.setStartsAtLogin(true)
        #expect(starts.value == 0)
        let (second, _) = await recorder(website: WebsiteEdition(version: "1.1", isInstalled: true), retro: retro, defaults: defaults)
        await second.restartAfterUpdate()
        #expect(starts.value == 1)
    }

    @Test("If the recorder does not answer after an update, the app tries again at its next start")
    func updateOfSilentRecorder() async throws {
        let starts = Starts(), retro = starts.retro(), defaults = MemoryDefaults()
        defaults.set("1.0", forKey: Preferences.versionOfRecorderKey)
        let website = WebsiteEdition(version: "1.1", isInstalled: true)
        starts.isSilent.withLock { isSilent in isSilent = true }
        let (first, _) = await recorder(website: website, retro: retro, defaults: defaults)
        await first.restartAfterUpdate()
        #expect(starts.value == 0)
        starts.isSilent.withLock { isSilent in isSilent = false }
        for _ in 0..<2 {
            let (next, _) = await recorder(website: website, retro: retro, defaults: defaults)
            await next.restartAfterUpdate()
        }
        #expect(starts.value == 1)
    }

    @Test("If the login service cannot be installed after an update, the app tries again at its next start")
    func failedUpdateByHomebrew() async throws {
        let defaults = MemoryDefaults(), fails = Mutex(true)
        defaults.set("1.0", forKey: Preferences.versionOfRecorderKey)
        defaults.set(true, forKey: Preferences.expectsLoginServiceKey)
        let retro = Retro(runner: RunnerWithAnswers { command in
            if command == .installLoginService(metricsAddress: nil), fails.withLock(\.self) {
                throw RetroFailure(sentence: "The disk is full.")
            }
            return nil
        })
        let (recorder, _) = await recorder(website: WebsiteEdition(version: "1.1", isInstalled: true), retro: retro, defaults: defaults)
        await recorder.restartAfterUpdate()
        #expect(recorder.problemOfLoginService == "The disk is full.")
        #expect(recorder.startsAtLogin == false)
        fails.withLock { fails in fails = false }
        await recorder.restartAfterUpdate()
        #expect(recorder.startsAtLogin == true)
    }

    @Test("After an update, the app starts the new recorder once")
    func update() async throws {
        let starts = Mutex(0)
        let retro = Retro(runner: RunnerWithAnswers { command in
            if command.arguments.first == "start" {
                starts.withLock { count in count += 1 }
            }
            return nil
        })
        let defaults = MemoryDefaults()
        defaults.set("1.0", forKey: Preferences.versionOfRecorderKey)
        let (recorder, _) = await recorder(website: WebsiteEdition(version: "1.1", isInstalled: true), retro: retro, defaults: defaults)
        await recorder.restartAfterUpdate()
        await recorder.restartAfterUpdate()
        #expect(starts.withLock { count in count } == 1)
        #expect(defaults.string(forKey: Preferences.versionOfRecorderKey) == "1.1")
    }

    @Test("An update that removed the login service installs it again")
    func updateByHomebrew() async throws {
        let defaults = MemoryDefaults()
        defaults.set("1.0", forKey: Preferences.versionOfRecorderKey)
        defaults.set(true, forKey: Preferences.expectsLoginServiceKey)
        let (recorder, monitor) = await recorder(website: WebsiteEdition(version: "1.1", isInstalled: true), defaults: defaults)
        await recorder.restartAfterUpdate()
        #expect(recorder.startsAtLogin == true)
        #expect(monitor.isRecording)
    }

    @Test("The address of the metrics applies at once and to the next start")
    func metricsAddress() async throws {
        let (recorder, monitor) = await recorder()
        #expect(recorder.metricsAddress == nil)
        await recorder.setMetricsAddress("127.0.0.1:9375")
        #expect(monitor.status?.metricsAddress == "127.0.0.1:9375")
        await recorder.stop()
        #expect(!monitor.isRecording)
        #expect(recorder.metricsAddress == "127.0.0.1:9375")
        await recorder.start()
        #expect(monitor.status?.metricsAddress == "127.0.0.1:9375")
        await recorder.setMetricsAddress(nil)
        #expect(monitor.isRecording)
        #expect(monitor.status?.metricsAddress == nil)
        #expect(recorder.problemOfMetrics == nil)
    }

    @Test("The recorder loads the configuration again, and the reason of a failure is a problem of the recording")
    func reload() async throws {
        let sentence = "Line 3 of the configuration is wrong."
        let reloadCount = Mutex(0)
        let (recorder, _) = await recorder(retro: Retro(runner: RunnerWithAnswers { command in
            guard command.arguments.first == "reload" else {
                return nil
            }
            let isFirst = reloadCount.withLock { count in
                count += 1
                return count == 1
            }
            if isFirst {
                throw RetroFailure(sentence: sentence)
            }
            return nil
        }))
        await recorder.reloadConfiguration()
        #expect(recorder.problem == sentence)
        #expect(recorder.titleOfProblem == "The Configuration File Was Not Reloaded")
        await recorder.reloadConfiguration()
        #expect(recorder.problem == nil)
        #expect(reloadCount.withLock { count in count } == 2)
    }

    @Test("A wrong address is refused before the recording stops")
    func wrongAddress() async throws {
        let (recorder, monitor) = await recorder()
        await recorder.setMetricsAddress("banana")
        #expect(recorder.problemOfMetrics?.contains("banana") == true)
        #expect(recorder.problemOfLoginService == nil)
        #expect(recorder.metricsAddress == nil)
        #expect(monitor.isRecording)
    }

    @Test("The recording goes on with the previous address when the new one is in use")
    func busyAddress() async throws {
        let busyAddress = "127.0.0.1:1234"
        let (recorder, monitor) = await recorder(retro: Retro(runner: RunnerWithAnswers { command in
            guard command.arguments.first == "start", command.arguments.contains(busyAddress) else {
                return nil
            }
            throw RetroFailure(sentence: "The address is in use.")
        }))
        await recorder.setMetricsAddress("127.0.0.1:9375")
        await recorder.setMetricsAddress(busyAddress)
        #expect(recorder.problemOfMetrics == "The address is in use.")
        #expect(monitor.isRecording)
        #expect(monitor.status?.metricsAddress == "127.0.0.1:9375")
        // The next start uses the previous address.
        await recorder.stop()
        await recorder.start()
        #expect(recorder.problem == nil)
        #expect(recorder.metricsAddress == "127.0.0.1:9375")
    }

    // MARK: The login agent of the App Store app

    @MainActor
    private final class FakeAgent: LoginAgent {
        var build = "1"
        var status = SMAppService.Status.notRegistered
        var isAllowed = true
        /// True if the user has turned off Deriba in System Settings.
        var isDenied = false
        private(set) var steps: [String] = []

        func register() throws {
            steps.append("register")
            status = isDenied ? .requiresApproval : .enabled
            if isDenied {
                throw CocoaError(.featureUnsupported)
            }
        }

        func unregister() async throws {
            steps.append("unregister")
            status = .notRegistered
        }

        func openSystemSettings() {
            steps.append("settings")
        }

        func askForPermission() -> Bool {
            steps.append("ask")
            return isAllowed
        }
    }

    @Test("The recorder of the App Store app has no options")
    func bundledRecorder() async throws {
        let (recorder, _) = await recorder(agent: FakeAgent())
        #expect(!recorder.hasOptions)
        await recorder.readLoginService()
        #expect(recorder.startsAtLogin == nil)
    }

    @Test("The App Store app asks before its agent stays in the background, and it asks only once")
    func permission() async throws {
        let agent = FakeAgent()
        let (recorder, _) = await recorder(agent: agent)
        agent.isAllowed = false
        await recorder.start()
        #expect(agent.steps == ["ask"])
        #expect(recorder.problem == nil)
        agent.isAllowed = true
        await recorder.start()
        #expect(agent.steps == ["ask", "ask", "register"])
        await recorder.start()
        #expect(agent.steps == ["ask", "ask", "register", "unregister", "register"])
        #expect(recorder.problem == nil)
    }

    @Test("A start that macOS does not allow leads to the system settings")
    func deniedAgent() async throws {
        let agent = FakeAgent()
        agent.isDenied = true
        let (recorder, _) = await recorder(agent: agent)
        await recorder.start()
        #expect(recorder.problem?.contains("select General and then Login Items & Extensions") == true)
        #expect(recorder.titleOfProblem == "The Recording Did Not Start")
        #expect(agent.steps == ["ask", "register", "settings"])
    }

    @Test("After Stop, the agent does not start at the next login, even if the recorder did not respond")
    func stopOfSilentDaemon() async throws {
        let starts = Starts(), retro = starts.retro(), agent = FakeAgent()
        let (recorder, _) = await recorder(agent: agent, retro: retro)
        await recorder.start()
        starts.isSilent.withLock { isSilent in isSilent = true }
        await recorder.stop()
        #expect(agent.status == .notRegistered)
        #expect(recorder.problem == "The recorder did not respond.")
        #expect(recorder.titleOfProblem == "The Recording Did Not Stop")
    }

    @Test("After an update, the App Store app stops the old recorder and starts the new one once")
    func updateOfAgent() async throws {
        let stops = Mutex(0)
        let retro = Retro(runner: RunnerWithAnswers { command in
            guard command == .stop else {
                return nil
            }
            stops.withLock { count in count += 1 }
            return Data()
        })
        let agent = FakeAgent()
        let (recorder, _) = await recorder(agent: agent, retro: retro)
        await recorder.start()
        await recorder.restartAfterUpdate()
        #expect(agent.steps == ["ask", "register"])
        agent.build = "2"
        await recorder.restartAfterUpdate()
        await recorder.restartAfterUpdate()
        #expect(agent.steps == ["ask", "register", "unregister", "register"])
        #expect(stops.withLock(\.self) == 1)
    }

    @Test("An update does not start a recorder that the person has stopped")
    func updateOfStoppedAgent() async throws {
        let agent = FakeAgent(), defaults = MemoryDefaults()
        defaults.set("0", forKey: Preferences.buildOfAgentKey)
        let (recorder, _) = await recorder(agent: agent, defaults: defaults)
        await recorder.restartAfterUpdate()
        #expect(agent.steps == [])
    }
}
