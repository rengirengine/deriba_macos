import Foundation
import Observation

/// The shared objects of the app. The scenes pass this model to the views through the environment.
@MainActor
@Observable
final class AppModel {
    /// Where the measurements come from.
    enum Source: Sendable, Equatable {
        /// The deriba program inside the app bundle.
        case bundle
        /// The deriba program of a source tree. It uses the files of the command-line installation.
        case commandLine
        /// The invented data of `DemoRetroRunner`.
        case demonstration
        /// The deriba program was not found, so the app has no measurements.
        case missing
    }

    let source: Source
    let retro: Retro
    let monitor: Monitor
    let recorder: Recorder
    let repairer: Repairer
    let configuration: ConfigurationStore
    let pinger: Pinger
    let loadTester: LoadTester
    let liveTargets = LiveTargets()
    let license: License
    let navigation: Navigation
    /// The preferences of the views, which differ from those of the user in the demonstration.
    let defaults: UserDefaults

    static let demonstrationArgument = "--demo"

    /// `installation` is nil when the deriba program was not found. Tests pass their own `store`.
    init(
        arguments: [String] = ProcessInfo.processInfo.arguments,
        installation: RetroInstallation? = RetroInstallation.locate(),
        defaults: UserDefaults = .standard,
        store: (any Store)? = nil
    ) {
        let runner: any RetroRunning
        let ownership: ConfigurationStore.Ownership
        var agent: BundledLoginAgent?
        var defaults = defaults
        if arguments.contains(Self.demonstrationArgument) {
            source = .demonstration
            runner = DemoRetroRunner()
            ownership = .demonstration
            // The demonstration must not change the user's settings.
            defaults = MemoryDefaults()
        } else if let installation {
            runner = ProcessRetroRunner(installation: installation)
            switch installation.kind {
            case .bundled(let propertyListName):
                source = .bundle
                ownership = Self.ownershipOfBundledConfiguration()
                agent = BundledLoginAgent(propertyListName: propertyListName)
            case .direct:
                source = .bundle
                ownership = ConfigurationStore.ownership(ofFile: Self.configurationOfCommandLine(installation.environment))
            case .development:
                source = .commandLine
                ownership = .commandLine
            }
        } else {
            source = .missing
            runner = MissingRetroRunner()
            ownership = .commandLine
        }
        self.defaults = defaults
        retro = Retro(runner: runner)
        monitor = Monitor(retro: retro)
        configuration = ConfigurationStore(ownership: ownership, retro: retro, defaults: defaults)
        pinger = Pinger(retro: retro)
        loadTester = LoadTester(retro: retro, monitor: monitor)
        recorder = Recorder(
            retro: retro,
            monitor: monitor,
            configuration: configuration,
            agent: agent,
            website: source == .bundle && agent == nil ? WebsiteEdition(bundle: .main) : nil,
            defaults: defaults
        )
        if case .bundled = installation?.kind {
            license = License(retro: retro, store: store ?? AppleStore(bundleIdentifier: Bundle.main.bundleIdentifier ?? ""), defaults: defaults)
        } else {
            license = License(retro: retro)
        }
        navigation = Navigation(license: license)
        // The App Sandbox prevents the App Store app from installing the helper.
        let hasHelper = source != .demonstration && agent == nil
        let program = hasHelper ? installation?.retroProgram : nil
        repairer = Repairer(
            retro: retro, monitor: monitor, recorder: recorder, isUnlicensed: { [license] in license.isUnlicensedStoreApp }
        ) {
            guard let program else {
                return true
            }
            return try await HelperInstallation.install(program: program)
        }
    }

    /// The app from the website and the `deriba` command share this file. The path must be the one that
    /// deriba determines.
    private static func configurationOfCommandLine(_ environment: [String: String]) -> URL {
        let directory = environment["XDG_CONFIG_HOME"].flatMap { path in path.hasPrefix("/") ? URL(filePath: path) : nil }
        return (directory ?? URL.homeDirectory.appending(path: ".config")).appending(path: "deriba/config")
    }

    /// In the App Store app, the configuration file is in the container of the app group.
    private static func ownershipOfBundledConfiguration() -> ConfigurationStore.Ownership {
        guard let group = RetroInstallation.firstApplicationGroup(),
              let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else {
            return .commandLine
        }
        return .app(file: container.appending(path: "config"))
    }

    // MARK: What the page of the main window shows

    /// The target of the Route page: the one that another page requested, or else the first target with a
    /// route.
    var routeTarget: DiagnosedTarget? {
        let targets = monitor.targetsWithRoute
        return targets.first { target in target.targetIdentifier == navigation.routeTargetIdentifier } ?? targets.first
    }

    /// The targets with a live graph on the current page. Empty on pages without a Smoke graph and while Live
    /// is off.
    var targetsOfLivePage: [DiagnosedTarget] {
        guard navigation.isLive else {
            return []
        }
        switch navigation.place {
        case .thisMac, .localNetwork, .internet:
            return monitor.targets(at: navigation.place)
        case .route:
            return routeTarget.map { target in [target] } ?? []
        case .overview, .outages, .events, .targets, .wifi:
            return []
        }
    }

    var pageIsLive: Bool { !targetsOfLivePage.isEmpty }

    /// The time window of the stored data on the page while Live is selected. The sections show it beside
    /// their titles. Nil otherwise, because the toolbar then shows the time window.
    var windowOfStoredParts: String? {
        navigation.isLive ? navigation.timeWindow.title : nil
    }

    /// The values that `deriba live --target` reads when it starts. The command restarts when one of them
    /// changes.
    struct LiveRequest: Hashable {
        let targetIdentifiers: [String]
        let isRecording: Bool
        let configurationCount: Int
    }

    var liveRequest: LiveRequest {
        LiveRequest(
            targetIdentifiers: targetsOfLivePage.map(\.targetIdentifier),
            isRecording: monitor.isRecording,
            configurationCount: monitor.configurationCount
        )
    }

    /// The main window reads the output of `deriba link` again when one of these values changes.
    struct LinkRequest: Hashable {
        let measuredUntil: Date?
        let generation: Int
    }

    /// Nil on pages that do not show data about the network link.
    var linkRequest: LinkRequest? {
        switch navigation.place {
        case .overview, .wifi, .thisMac:
            return LinkRequest(measuredUntil: monitor.measuredUntil, generation: monitor.generation)
        case .localNetwork, .internet, .route, .outages, .events, .targets:
            return nil
        }
    }

    // MARK: Actions that several views offer

    /// Adds the license key of a link from the purchase email.
    func open(_ link: URL) async {
        // The App Store does not permit license keys.
        guard !license.isFromAppStore, let key = License.key(in: link) else {
            return
        }
        // Opening another sheet would close the note and lose its text. Wait until the user closes it.
        for await sheet in Observations({ self.navigation.sheet }) where sheet != .note {
            break
        }
        navigation.sheet = .fullVersion(nil)
        await license.read()
        // Any website can open such a link, so the key must not replace an existing license. The sheet shows
        // the current license instead. Its email is empty if deriba cannot read the license.
        if license.document?.state != .licensed || license.document?.email == "" {
            await license.add(key: key)
        }
    }

    func toggleRecording() {
        Task {
            await changeRecording()
        }
    }

    func changeRecording() async {
        if monitor.isRecording {
            await recorder.stop()
        } else {
            await recorder.start()
        }
    }

    func changePlan(_ edit: @escaping @MainActor (inout MeasurementPlan) -> Void) {
        Task {
            await configuration.change(edit)
            await readChangedPlan()
        }
    }

    /// A running recorder reports a new configuration with an event. A stopped recorder does not, so the pages
    /// would keep the old list of targets until the next regular reading.
    func readChangedPlan() async {
        if !monitor.isRecording {
            await monitor.read()
        }
    }

    /// Replaces Create Configuration with Start Recording if the app contains deriba. In that case, the app
    /// creates the configuration at the first start of the recording.
    func offered(_ action: AdvisedAction) -> AdvisedAction {
        action == .createConfiguration && source == .bundle ? .startRecording : action
    }

    func perform(_ action: AdvisedAction) {
        switch action {
        case .startRecording:
            Task {
                await recorder.start()
            }
        case .startAtLogin:
            Task {
                await recorder.setStartsAtLogin(true)
            }
        case .createConfiguration:
            Task {
                await recorder.createConfiguration()
            }
        case .reloadConfiguration:
            Task {
                await recorder.reloadConfiguration()
            }
        case .checkSetup:
            navigation.sheet = .setup
        case .providerReport:
            navigation.sheet = .providerReport
        case .showLoad:
            navigation.show(.thisMac)
        case .showOutages:
            navigation.show(.outages)
        case .showRoute(let targetIdentifier):
            navigation.routeTargetIdentifier = targetIdentifier
            navigation.show(.route)
        }
    }
}
