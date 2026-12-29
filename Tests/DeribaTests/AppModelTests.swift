import AppKit
import Foundation
import Testing
@testable import Deriba

@Suite("The model of the app")
@MainActor
struct AppModelTests {
    private func model(arguments: [String] = [], defaults: UserDefaults = MemoryDefaults()) -> AppModel {
        AppModel(arguments: arguments, installation: nil, defaults: defaults)
    }

    @Test("Without Deriba, the app says so and does not invent measurements")
    func missingRetro() async throws {
        let app = model()
        await app.monitor.read()
        #expect(app.source == .missing)
        #expect(!app.monitor.isRecording)
        #expect(app.monitor.severity == .unknown)
        #expect(app.monitor.targets.isEmpty)
        #expect(app.monitor.summary == "The app could not find the program deriba, which measures your internet connection.")
        #expect(app.monitor.diagnosisProblem?.contains("make build") == true)
        await #expect(throws: RetroFailure.self) {
            for try await _ in app.retro.followEvents() {}
        }
    }

    @Test("The sentence about a missing Deriba has the path that the variable names")
    func placeOfRetro() {
        let sentence = RetroInstallation.sentenceAboutMissingProgram(
            processEnvironment: [RetroInstallation.programVariable: "/nowhere/deriba"]
        )
        #expect(sentence.contains("`/nowhere/deriba`"))
    }

    @Test("The demonstration appears only with its argument")
    func demonstration() async {
        let app = model(arguments: [AppModel.demonstrationArgument])
        await app.monitor.read()
        #expect(app.source == .demonstration)
        #expect(!app.monitor.targets.isEmpty)
    }

    @Test("The app stays open without a window as long as its own settings show the menu bar item")
    func lastWindow() {
        let delegate = AppDelegate()
        delegate.defaults = MemoryDefaults()
        #expect(delegate.applicationShouldTerminateAfterLastWindowClosed(.shared) == !Preferences.showsMenuBarItem.defaultValue)
        for showsMenuBarItem in [true, false] {
            delegate.defaults.set(showsMenuBarItem, forKey: Preferences.showsMenuBarItem.key)
            #expect(delegate.applicationShouldTerminateAfterLastWindowClosed(.shared) == !showsMenuBarItem)
        }
    }

    @Test("The settings of the demonstration report only real changes")
    func changesOfMemoryDefaults() {
        final class Observer: NSObject {
            var count = 0
            override func observeValue(
                forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?
            ) {
                count += 1
            }
        }
        let defaults = MemoryDefaults()
        let observer = Observer()
        defaults.addObserver(observer, forKeyPath: "example", context: nil)
        defer { defaults.removeObserver(observer, forKeyPath: "example") }
        for value: Any? in [true, true, false, false, "text", "text", nil, nil] {
            defaults.set(value, forKey: "example")
        }
        #expect(observer.count == 4)
        #expect(defaults.object(forKey: "example") == nil)
    }

    @Test("The demonstration neither reads nor changes the settings of the user")
    func settingsOfDemonstration() async throws {
        let defaults = MemoryDefaults()
        let retro = Retro(runner: DemoRetroRunner())
        let monitor = Monitor(retro: retro)
        await monitor.read()
        /// Simulates a start of the app with the settings of the user.
        func parts() -> (configuration: ConfigurationStore, recorder: Recorder) {
            let configuration = ConfigurationStore(ownership: .demonstration, retro: retro, defaults: defaults)
            return (configuration, Recorder(
                retro: retro, monitor: monitor, configuration: configuration, defaults: defaults
            ))
        }
        let user = parts()
        await user.configuration.change { plan in
            plan.targets = [PlannedTarget(name: "Home", host: "192.0.2.1")]
        }
        await user.recorder.setMetricsAddress("127.0.0.1:9375")
        // While the recorder is running, `metricsAddress` returns its address instead of the stored one.
        await user.recorder.stop()

        let app = model(arguments: [AppModel.demonstrationArgument], defaults: defaults)
        #expect(app.configuration.plan == .starter)
        #expect(app.recorder.metricsAddress == nil)
        #expect(app.defaults !== defaults)
        await app.monitor.read()
        await app.configuration.change { plan in
            plan.targets = []
        }
        #expect(app.configuration.plan.targets.isEmpty)
        await app.recorder.setMetricsAddress("127.0.0.1:1234")
        #expect(app.recorder.metricsAddress == "127.0.0.1:1234")

        let afterwards = parts()
        #expect(afterwards.configuration.plan == user.configuration.plan)
        #expect(afterwards.recorder.metricsAddress == "127.0.0.1:9375")
    }
}
