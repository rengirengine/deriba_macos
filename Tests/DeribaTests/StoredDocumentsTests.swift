import Foundation
import Synchronization
import Testing
@testable import Deriba

/// Tests the documents that several views share while their command is running.
@Suite("The stored documents")
struct StoredDocumentsTests {
    /// Runs the demonstration. The first command waits until the test releases it.
    private final class RunnerWithSlowStart: RetroRunning {
        let startCount = Mutex(0), firstHasEnded = Mutex(false)
        private let demonstration = DemoRetroRunner()
        private let gate: AsyncStream<Never>
        let release: AsyncStream<Never>.Continuation

        init() {
            (gate, release) = AsyncStream.makeStream()
        }

        func output(of command: RetroCommand) async throws -> Data {
            let isFirst = startCount.withLock { count in
                count += 1
                return count == 1
            }
            if isFirst {
                for await _ in gate {}
                firstHasEnded.withLock { hasEnded in hasEnded = true }
                try Task.checkCancellation()
            }
            return try await demonstration.output(of: command)
        }

        func lines(of command: RetroCommand) -> AsyncThrowingStream<Data, any Error> {
            demonstration.lines(of: command)
        }
    }

    private func wait(until condition: () -> Bool) async throws {
        while !condition() {
            try await Task.sleep(for: .milliseconds(1))
        }
    }

    @Test("A command ends when nobody waits for its document anymore, and the next view starts it again", .stopsHang)
    func canceledByAll() async throws {
        let runner = RunnerWithSlowStart(), retro = Retro(runner: runner)
        defer { runner.release.finish() }
        let view = Task { try await retro.report(.standard) }
        try await wait { runner.startCount.withLock(\.self) == 1 }
        view.cancel()
        try await wait { runner.firstHasEnded.withLock(\.self) }
        await #expect(throws: CancellationError.self) { try await view.value }
        _ = try await retro.report(.standard)
        _ = try await retro.report(.standard)
        #expect(runner.startCount.withLock(\.self) == 2)
    }

    @Test("A view that goes away does not end the command for another one", .stopsHang)
    func canceledByOne() async throws {
        let runner = RunnerWithSlowStart(), retro = Retro(runner: runner)
        let first = Task { try await retro.report(.standard) }
        let second = Task { try await retro.report(.standard) }
        try await wait { runner.startCount.withLock(\.self) == 1 }
        try await Task.sleep(for: .milliseconds(50))
        first.cancel()
        try await Task.sleep(for: .milliseconds(50))
        runner.release.finish()
        _ = try await second.value
    }
}
