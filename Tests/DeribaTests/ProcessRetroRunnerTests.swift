import Foundation
import Testing
@testable import Deriba

/// Tests the processes of the commands with the shell of macOS in place of deriba.
@Suite("The processes of the commands")
struct ProcessRetroRunnerTests {
    private let runner = ProcessRetroRunner(installation: RetroInstallation(
        kind: .development, retroProgram: URL(filePath: "/bin/sh"), environment: [:]
    ))

    /// macOS limits the number of threads for the dispatch queues of a process to 64, or to a higher number
    /// on a Mac with many cores. This test runs more commands than that.
    @Test("All commands end, however many run at once", .stopsHang)
    func manyCommands() async throws {
        let count = 200
        let outputs = try await withThrowingTaskGroup(of: Data.self) { group in
            for number in 0..<count {
                group.addTask {
                    try await runner.output(of: RetroCommand(["-c", "echo \(number)"]))
                }
            }
            return try await group.reduce(into: Set<Data>()) { outputs, output in outputs.insert(output) }
        }
        #expect(outputs == Set((0..<count).map { number in Data("\(number)\n".utf8) }))
    }

    @Test("A command without output returns empty data")
    func commandWithoutOutput() async throws {
        #expect(try await runner.output(of: RetroCommand(["-c", "true"])).isEmpty)
    }

    @Test("A command reads its input, also if it does not need it")
    func input() async throws {
        #expect(try await runner.output(of: RetroCommand(["-c", "cat"], input: "a line\n")) == Data("a line\n".utf8))
        #expect(try await runner.output(of: RetroCommand(["-c", "true"], input: "a line\n")).isEmpty)
    }

    /// A text field keeps a NUL character that the user has pasted.
    @Test("A NUL in a text does not end the app")
    func textWithNul() async throws {
        #expect(try await runner.output(of: RetroCommand(["-c", "echo \"$0\"", "Restarted\0 the router"])) == Data("Restarted the router\n".utf8))
    }

    /// `deriba live` prints the pings of 30 minutes in one line. A pipe can hold only a small part of such a
    /// line.
    @Test("A line of several megabytes comes as a whole, and soon", .stopsHang)
    func longLine() async throws {
        let command = RetroCommand(["-c", "head -c 8000000 /dev/zero | tr '\\0' x; echo; echo; echo end"])
        let start = ContinuousClock.now
        var counts: [Int] = []
        for try await line in runner.lines(of: command) {
            counts.append(line.count)
        }
        #expect(counts == [8_000_000, 3])
        // If the app searched the whole line again after each part, the test would take 18 seconds.
        #expect(ContinuousClock.now - start < .seconds(8))
    }

    /// This test runs in a separate process, because it would otherwise end the commands of all other tests.
    @Test("A command that follows deriba ends when the app quits", .stopsHang)
    func endOfTheApp() async {
        await #expect(processExitsWith: .success) {
            do {
                let command = RetroCommand(["-c", "echo $$; exec sleep 300"])
                var lines = ProcessRetroRunnerTests().runner.lines(of: command).makeAsyncIterator()
                let line = try #require(try await lines.next())
                let process = try #require(Int32(String(decoding: line, as: UTF8.self)))
                #expect(kill(process, 0) == 0)
                ProcessRetroRunner.endRunningCommands()
                #expect(try await lines.next() == nil)
                #expect(kill(process, 0) == -1)
            } catch {
                Issue.record(error)
            }
        }
    }

    // MARK: The password dialog

    /// Runs a test with a script in place of osascript, which would show a password dialog.
    private static func withInterpreter(_ script: String, _ test: (URL) async throws -> Void) async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "osascript-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("#!/bin/sh\n\(script)\n".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        try await test(file)
    }

    @Test("The helper is there after the password, and a canceled dialog is no problem")
    func helper() async throws {
        let program = URL(filePath: "/nowhere/deriba")
        try await Self.withInterpreter(#"[ "$1" = -e ] && [ "$3" = /nowhere/deriba ]"#) { interpreter in
            try await #expect(HelperInstallation.install(program: program, interpreter: interpreter))
        }
        try await Self.withInterpreter("echo '0:9: execution error: User canceled. (-128)' >&2; exit 1") { interpreter in
            try await #expect(!HelperInstallation.install(program: program, interpreter: interpreter))
        }
        try await Self.withInterpreter("echo 'The disk is full.' >&2; exit 1") { interpreter in
            let failure = await #expect(throws: RetroFailure.self) {
                try await HelperInstallation.install(program: program, interpreter: interpreter)
            }
            #expect(failure?.sentence == "Deriba could not install its helper: The disk is full.")
        }
    }

    @Test("The question for the password ends when the app quits", .stopsHang)
    func endOfQuestion() async {
        await #expect(processExitsWith: .success) {
            try await ProcessRetroRunnerTests.withInterpreter("exec sleep 100") { interpreter in
                let ending = Task {
                    while !Task.isCancelled {
                        ProcessRetroRunner.endRunningCommands()
                        try? await Task.sleep(for: .milliseconds(20))
                    }
                }
                await #expect(throws: RetroFailure.self) {
                    try await HelperInstallation.install(program: URL(filePath: "/nowhere/deriba"), interpreter: interpreter)
                }
                ending.cancel()
            }
        }
    }
}
