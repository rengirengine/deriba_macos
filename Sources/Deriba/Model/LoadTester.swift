import Foundation
import Observation

/// Measures the connection under load. The test takes about 20 seconds and continues while the user looks at
/// another page.
@MainActor
@Observable
final class LoadTester {
    /// The latest result since the launch of the app.
    private(set) var result: LoadTestDocument?
    private(set) var problem: String?
    private var testing: Task<Void, Never>?

    @ObservationIgnored private let retro: Retro
    @ObservationIgnored private let monitor: Monitor
    @ObservationIgnored private let speak: @MainActor (String) -> Void

    init(retro: Retro, monitor: Monitor, speak: @escaping @MainActor (String) -> Void = VoiceOver.speak) {
        self.retro = retro
        self.monitor = monitor
        self.speak = speak
    }

    var isTesting: Bool { testing != nil }

    /// deriba runs the `networkQuality` program of macOS and records the test as an event, so the graphs mark
    /// its time. Simultaneous tests would slow each other, so a second one does not start.
    func start() {
        guard testing == nil else {
            return
        }
        problem = nil
        testing = Task {
            defer { testing = nil }
            do {
                result = try await retro.measureLoad()
                speak("The load test is complete.")
                await monitor.read(storedDataChanged: true)
            } catch {
                if !Task.isCancelled {
                    problem = error.sentenceForUser
                    speak(error.sentenceForUser)
                }
            }
        }
    }

    func cancel() {
        testing?.cancel()
    }
}
