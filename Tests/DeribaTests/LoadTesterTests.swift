import Foundation
import Synchronization
import Testing
@testable import Deriba

@Suite("The test under load")
@MainActor
struct LoadTesterTests {
    private func wait(until condition: () -> Bool) async throws {
        while !condition() {
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    @Test("The test goes on without its page, and a second one cannot start beside it", .stopsHang)
    func survivesPage() async throws {
        let count = Mutex(0)
        let retro = Retro(runner: RunnerWithAnswers { command in
            if command == .measureLoad {
                count.withLock { count in count += 1 }
            }
            return nil
        })
        var spoken: [String] = []
        let tester = LoadTester(retro: retro, monitor: Monitor(retro: retro)) { text in spoken.append(text) }
        tester.start()
        tester.start()
        #expect(tester.isTesting)
        try await wait { !tester.isTesting }
        #expect(tester.result != nil)
        #expect(tester.problem == nil)
        #expect(count.withLock(\.self) == 1)
        #expect(spoken == ["The load test is complete."])
    }

    @Test("A canceled test has neither a result nor a problem", .stopsHang)
    func cancel() async throws {
        let retro = Retro(runner: DemoRetroRunner())
        let tester = LoadTester(retro: retro, monitor: Monitor(retro: retro)) { _ in }
        tester.start()
        tester.cancel()
        try await wait { !tester.isTesting }
        #expect(tester.result == nil)
        #expect(tester.problem == nil)
    }
}
