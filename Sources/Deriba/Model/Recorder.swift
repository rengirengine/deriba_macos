import Foundation
import Observation
import ServiceManagement

/// The version and the location of the app from the website.
struct WebsiteEdition: Sendable, Equatable {
    /// The version of the app and of the recorder that it contains.
    let version: String
    /// False if the app runs from the disk image of the download or from the temporary folder that macOS uses
    /// for a downloaded app that was not moved (App Translocation). launchd would not find the recorder there
    /// after a restart of the Mac.
    let isInstalled: Bool

    init(version: String, isInstalled: Bool) {
        self.version = version
        self.isInstalled = isInstalled
    }

    init(bundle: Bundle) {
        let path = bundle.bundleURL.path
        self.init(
            version: bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
            isInstalled: !path.hasPrefix("/Volumes/") && !path.contains("/AppTranslocation/")
        )
    }
}

/// Starts and stops the recorder, the background program that measures the connection.
///
/// The App Store app registers the login agent of its bundle with `SMAppService`. launchd starts the agent
/// immediately and at each login, and the agent starts the recorder. The other builds run `deriba start` and
/// `deriba stop`. They also have two options: starting the recorder at login and an address for its metrics.
@MainActor
@Observable
final class Recorder {
    enum Activity: Sendable {
        case idle
        case starting
        case stopping
    }

    private(set) var activity = Activity.idle
    /// The error message of the latest start, stop or configuration change.
    private(set) var problem: String?
    /// The title of the alert that shows `problem`.
    private(set) var titleOfProblem = ""

    /// True if launchd starts the recorder at login. Nil until `readLoginService` has checked it.
    private(set) var startsAtLogin: Bool?
    private(set) var problemOfLoginService: String?
    /// The metrics address for the next start of the recorder.
    private var chosenMetricsAddress: String?
    private(set) var problemOfMetrics: String?

    @ObservationIgnored private let retro: Retro
    @ObservationIgnored private let monitor: Monitor
    @ObservationIgnored private let configuration: ConfigurationStore
    /// The login agent of the App Store app. Nil in the other builds.
    @ObservationIgnored private let agent: (any LoginAgent)?
    /// The app from the website, which contains its own recorder. Nil in the other builds.
    @ObservationIgnored private let website: WebsiteEdition?
    @ObservationIgnored private let defaults: UserDefaults

    init(
        retro: Retro,
        monitor: Monitor,
        configuration: ConfigurationStore,
        agent: (any LoginAgent)? = nil,
        website: WebsiteEdition? = nil,
        defaults: UserDefaults = .standard
    ) {
        self.retro = retro
        self.monitor = monitor
        self.configuration = configuration
        self.agent = agent
        self.website = website
        self.defaults = defaults
        chosenMetricsAddress = defaults.string(forKey: Preferences.metricsAddress.key) ?? Preferences.metricsAddress.defaultValue
    }

    /// False in the App Store app, whose login agent always starts at login with fixed options.
    var hasOptions: Bool { agent == nil }

    /// Describes the login agent in the dialog that asks for permission and in the settings.
    static let sentenceAboutAgent = "The recorder, a background program, measures your internet connection even after you quit Deriba and starts again whenever you log in. If you want to end the recording, select Stop Recording in the menu bar."

    /// The address on which the recorder serves its metrics for Prometheus, or nil. A recorder that was
    /// started in the terminal can have a different address than `chosenMetricsAddress`.
    var metricsAddress: String? {
        monitor.status.map(\.metricsAddress) ?? chosenMetricsAddress
    }

    var isBusy: Bool { activity != .idle }

    /// The reason why this copy of the app must not start its recorder, or nil.
    private var problemOfPlace: String? {
        website?.isInstalled == false
            ? "After a restart of your Mac, macOS would not find the recorder at the current location of Deriba. Move Deriba to your Applications folder, and open it there."
            : nil
    }

    /// Call this after the recorder of this version has started, or after the user has changed the login
    /// service. `restartAfterUpdate` compares the stored version.
    private func storeVersion() {
        if let website {
            defaults.set(website.version, forKey: Preferences.versionOfRecorderKey)
        }
    }

    func dismissProblem() {
        problem = nil
        problemOfLoginService = nil
        problemOfMetrics = nil
    }

    func start() async {
        guard !isBusy else {
            return
        }
        activity = .starting
        problem = nil
        titleOfProblem = "The Recording Did Not Start"
        defer { activity = .idle }
        if let problemOfPlace {
            problem = problemOfPlace
            return
        }
        do {
            if let agent {
                guard defaults.string(forKey: Preferences.buildOfAgentKey) != nil || agent.askForPermission() else {
                    return
                }
                try configuration.writeConfigurationIfMissing()
                if agent.status == .enabled {
                    // The agent is registered, but its recorder was stopped. launchd starts a registered job
                    // again only after a new registration.
                    try await agent.unregister()
                }
                do {
                    try agent.register()
                } catch where agent.status == .requiresApproval {
                    // The user has turned off Deriba in System Settings.
                }
                defaults.set(agent.build, forKey: Preferences.buildOfAgentKey)
                if agent.status == .requiresApproval {
                    problem = "macOS does not allow Deriba to measure your connection in the background yet. Open System Settings, select General and then Login Items & Extensions, and allow Deriba."
                    agent.openSystemSettings()
                    return
                }
            } else {
                try configuration.writeConfigurationIfMissing()
                await readLoginService()
                if website != nil, startsAtLogin == false, defaults.string(forKey: Preferences.versionOfRecorderKey) == nil {
                    // The first start installs the login service, so that the recording continues after a
                    // restart of the Mac. If the user turns this off later, the stored version prevents
                    // another installation.
                    try await retro.installLoginService(metricsAddress: chosenMetricsAddress)
                    defaults.set(true, forKey: Preferences.expectsLoginServiceKey)
                    startsAtLogin = true
                } else {
                    // An installed service has its own metrics address.
                    try await retro.start(metricsAddress: startsAtLogin == true ? nil : chosenMetricsAddress)
                }
            }
            problem = await problemAfterWaiting(untilRecording: true)
            if problem == nil {
                storeVersion()
            }
        } catch {
            problem = error.sentenceForUser
        }
    }

    func stop() async {
        guard !isBusy else {
            return
        }
        activity = .stopping
        problem = nil
        titleOfProblem = "The Recording Did Not Stop"
        defer { activity = .idle }
        var failure: (any Error)?
        do {
            try await retro.stop()
        } catch {
            failure = error
        }
        do {
            // Unregister the agent even if the recorder did not respond. Otherwise, launchd would start it at
            // the next login.
            try await agent?.unregister()
            if let failure {
                throw failure
            }
            problem = await problemAfterWaiting(untilRecording: false)
        } catch {
            problem = error.sentenceForUser
            await monitor.read(storedDataChanged: true)
        }
    }

    /// After an update of the app, the recorder of the previous version continues to run. This method
    /// replaces it once per version. If that fails, the next launch tries again. Updates with Homebrew remove
    /// the login service, so it is installed again.
    func restartAfterUpdate() async {
        if let agent, agent.status == .enabled, defaults.string(forKey: Preferences.buildOfAgentKey) != agent.build {
            // Stop the recorder first, so that it stores its latest minute. Ending the agent alone would not
            // allow this.
            try? await retro.stop()
            await start()
        }
        guard let website, website.isInstalled, let previousVersion = defaults.string(forKey: Preferences.versionOfRecorderKey),
              previousVersion != website.version else {
            return
        }
        await readLoginService()
        if startsAtLogin == false, defaults.bool(forKey: Preferences.expectsLoginServiceKey) {
            await setStartsAtLogin(true)
        } else if monitor.status?.daemonVersion == website.version {
            storeVersion()
        } else if monitor.isRecording {
            await stop()
            if !monitor.isRecording {
                await start()
            }
        }
    }

    /// Creates the first configuration, which the recorder requires.
    func createConfiguration() async {
        titleOfProblem = "The Configuration File Was Not Created"
        await changeConfiguration(configuration.createConfiguration)
    }

    /// Reloads the configuration after a change outside the app.
    func reloadConfiguration() async {
        titleOfProblem = "The Configuration File Was Not Reloaded"
        await changeConfiguration {
            try await retro.reload()
        }
    }

    private func changeConfiguration(_ change: @MainActor () async throws -> Void) async {
        problem = nil
        do {
            try await change()
        } catch {
            problem = error.sentenceForUser
        }
        await monitor.read(storedDataChanged: true)
    }

    // MARK: Options outside the App Store

    private struct Options: Equatable {
        var startsAtLogin: Bool
        var metricsAddress: String?
    }

    func readLoginService() async {
        guard hasOptions, let isInstalled = try? await retro.isLoginServiceInstalled() else {
            return
        }
        startsAtLogin = isInstalled
    }

    func setStartsAtLogin(_ startsAtLogin: Bool) async {
        problemOfLoginService = await change { options in
            options.startsAtLogin = startsAtLogin
        }
    }

    func setMetricsAddress(_ address: String?) async {
        problemOfMetrics = await change { options in
            options.metricsAddress = address
        }
    }

    /// Changes the options and returns the reason if that fails. A running recorder is restarted, because it
    /// reads its options only at its start.
    private func change(_ edit: (inout Options) -> Void) async -> String? {
        guard !isBusy, hasOptions else {
            return nil
        }
        if let problemOfPlace {
            return problemOfPlace
        }
        activity = .starting
        defer { activity = .idle }
        await readLoginService()
        let previous = Options(startsAtLogin: startsAtLogin ?? false, metricsAddress: metricsAddress)
        var options = previous
        edit(&options)
        guard options != previous else {
            return nil
        }
        let wasRecording = monitor.isRecording
        var problem: String?
        do {
            if let address = options.metricsAddress {
                try await retro.checkMetricsAddress(address)
            }
            problem = try await apply(options, after: previous, records: wasRecording)
        } catch {
            problem = error.sentenceForUser
            await monitor.read(storedDataChanged: true)
        }
        if problem != nil, wasRecording, !monitor.isRecording {
            // Continue the recording with the previous options. The new address could be in use by another
            // program, for example.
            _ = try? await apply(previous, after: options, records: true)
        }
        chosenMetricsAddress = problem == nil ? options.metricsAddress : previous.metricsAddress
        defaults.set(chosenMetricsAddress, forKey: Preferences.metricsAddress.key)
        await readLoginService()
        if problem == nil, options.startsAtLogin != previous.startsAtLogin {
            defaults.set(options.startsAtLogin, forKey: Preferences.expectsLoginServiceKey)
            storeVersion()
        }
        return problem
    }

    /// Installing the login service also starts the recorder. Without the service, the recorder starts only
    /// if `records` is true. Returns the problem if the recorder did not start.
    private func apply(_ options: Options, after previous: Options, records: Bool) async throws -> String? {
        if options.startsAtLogin {
            try configuration.writeConfigurationIfMissing()
            try await retro.installLoginService(metricsAddress: options.metricsAddress)
            return await problemAfterWaiting(untilRecording: true)
        }
        if previous.startsAtLogin {
            try await retro.removeLoginService()
        } else if monitor.isRecording {
            try await retro.stop()
        }
        if records {
            try await retro.start(metricsAddress: options.metricsAddress)
        }
        return await problemAfterWaiting(untilRecording: records)
    }

    /// Waits up to 15 seconds, because the recorder needs time to open or remove its socket.
    private func problemAfterWaiting(untilRecording isRecording: Bool) async -> String? {
        for _ in 0..<15 {
            await monitor.read(storedDataChanged: true)
            if monitor.isRecording == isRecording {
                return nil
            }
            try? await Task.sleep(for: .seconds(1))
        }
        return isRecording ? monitor.statusProblem : nil
    }
}
