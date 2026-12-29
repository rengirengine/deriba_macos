import Foundation

/// Runs the commands of Deriba. `ProcessRetroRunner` starts the deriba program, `MissingRetroRunner` replaces
/// it if the app cannot find the program, and `DemoRetroRunner` returns invented data for the demonstration
/// and the tests.
protocol RetroRunning: Sendable {
    /// Runs a command until it exits, and returns its standard output. A nonzero exit status throws a
    /// `RetroFailure`, unless the output describes the problem (`RetroCommand.reportsProblems`).
    func output(of command: RetroCommand) async throws -> Data

    /// Runs a command that prints lines continuously, such as `deriba events --follow --json`. Each element
    /// is one line without its line break. The command ends when the caller stops reading.
    func lines(of command: RetroCommand) -> AsyncThrowingStream<Data, any Error>
}

/// Starts a process for each command.
struct ProcessRetroRunner: RetroRunning {
    let installation: RetroInstallation

    /// Ends all running commands when the app quits. Otherwise, a command such as `deriba events --follow`
    /// would continue to run until it prints its next line.
    static func endRunningCommands() {
        ProcessRun.terminateAll()
    }

    func output(of command: RetroCommand) async throws -> Data {
        let run = ProcessRun(installation: installation, command: command)
        let outcome = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<ProcessRun.Outcome, any Error>) in
                ProcessRun.commands.addOperation {
                    continuation.resume(with: Result(catching: { try run.runToEnd() }))
                }
            }
        } onCancel: {
            run.terminate()
        }
        try Task.checkCancellation()
        let printedProblems = command.reportsProblems && outcome.status == 1 && !outcome.output.isEmpty
        guard outcome.status == 0 || printedProblems else {
            throw RetroFailure(sentence: RetroFailure.sentence(fromErrorOutput: outcome.errorOutput, of: command))
        }
        return outcome.output
    }

    func lines(of command: RetroCommand) -> AsyncThrowingStream<Data, any Error> {
        let run = ProcessRun(installation: installation, command: command)
        return AsyncThrowingStream { continuation in
            continuation.onTermination = { _ in
                run.terminate()
            }
            ProcessRun.readers.async {
                do {
                    let outcome = try run.runYieldingLines { line in
                        continuation.yield(line)
                    }
                    if outcome.status == 0 || run.wasTerminated {
                        continuation.finish()
                    } else {
                        continuation.finish(throwing: RetroFailure(
                            sentence: RetroFailure.sentence(fromErrorOutput: outcome.errorOutput, of: command)
                        ))
                    }
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }
}

/// Fails for each command with a message that tells the user what to do.
struct MissingRetroRunner: RetroRunning {
    func output(of command: RetroCommand) async throws -> Data {
        throw failure
    }

    func lines(of command: RetroCommand) -> AsyncThrowingStream<Data, any Error> {
        AsyncThrowingStream { continuation in
            continuation.finish(throwing: failure)
        }
    }

    private var failure: RetroFailure {
        RetroFailure(sentence: RetroInstallation.sentenceAboutMissingProgram())
    }
}

/// One process of deriba with its pipes.
///
/// Process and Pipe are not Sendable. This class is safe because a single thread reads each pipe, and because
/// `lock` guards the state that `start` shares with `terminate`, which any thread can call.
///
/// Reading from a pipe blocks the thread. Therefore, this work runs on the two queues below and not on the
/// threads of Swift concurrency.
private final class ProcessRun: @unchecked Sendable {
    /// Runs the commands of `output(of:)`, at most 8 at a time. Each command blocks a thread until `readers`
    /// has read its standard error. macOS limits the number of blocked threads
    /// (`kern.wq_max_constrained_threads`). Without the lower limit of this queue, the commands could occupy
    /// all of them and wait forever.
    static let commands: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "org.deriba.commands"
        queue.qualityOfService = .userInitiated
        queue.maxConcurrentOperationCount = 8
        return queue
    }()

    /// Reads the standard error of all commands, and runs the commands of `lines(of:)`.
    static let readers = DispatchQueue(label: "org.deriba.readers", qos: .userInitiated, attributes: .concurrent)

    struct Outcome: Sendable {
        let status: Int32
        let output: Data
        let errorOutput: Data
    }

    /// Guards `running`, which contains the processes that have started and have not exited.
    private static let runningLock = NSLock()
    nonisolated(unsafe) private static var running: [ObjectIdentifier: ProcessRun] = [:]

    static func terminateAll() {
        let runs = runningLock.withLock { Array(running.values) }
        for run in runs {
            run.terminate()
        }
    }

    private let process = Process()
    private let outputPipe = Pipe()
    private let errorPipe = Pipe()
    private let lock = NSLock()
    private var hasStarted = false
    private var terminationWasRequested = false
    private var errorOutput = Data()
    private let errorOutputWasRead = DispatchGroup()

    init(installation: RetroInstallation, command: RetroCommand) {
        process.executableURL = installation.retroProgram
        // Process raises an Objective-C exception for an argument with a NUL character, which would end the
        // app.
        process.arguments = command.arguments.map { argument in argument.replacing("\0", with: "") }
        process.environment = installation.environment
        process.standardInput = Self.standardInput(of: command)
        process.standardOutput = outputPipe
        process.standardError = errorPipe
    }

    /// A pipe that already contains the input, or the null device. Writing does not block, because the input
    /// is a single line and fits into the buffer of the pipe.
    private static func standardInput(of command: RetroCommand) -> Any {
        guard let input = command.input else {
            return FileHandle.nullDevice
        }
        let pipe = Pipe()
        try? pipe.fileHandleForWriting.write(contentsOf: Data(input.utf8))
        try? pipe.fileHandleForWriting.close()
        return pipe
    }

    var wasTerminated: Bool {
        lock.withLock { terminationWasRequested }
    }

    /// Ends the process, or prevents its start.
    func terminate() {
        lock.withLock {
            terminationWasRequested = true
            if hasStarted && process.isRunning {
                process.terminate()
            }
        }
    }

    func runToEnd() throws -> Outcome {
        try start()
        do {
            // readToEnd returns nil if the command did not print anything.
            return finish(output: try outputPipe.fileHandleForReading.readToEnd() ?? Data())
        } catch {
            // The process would otherwise wait forever for its output to be read.
            terminate()
            _ = finish(output: Data())
            throw error
        }
    }

    func runYieldingLines(_ yield: (Data) -> Void) throws -> Outcome {
        try start()
        let lineBreak = UInt8(ascii: "\n")
        var buffer = Data()
        while true {
            // availableData waits for more output. Empty data means that the output has ended.
            let chunk = outputPipe.fileHandleForReading.availableData
            if chunk.isEmpty {
                break
            }
            buffer.append(chunk)
            // A long line arrives in many chunks. Searching only the new chunk avoids a search of the whole
            // buffer each time.
            guard chunk.contains(lineBreak) else {
                continue
            }
            while let lineEnd = buffer.firstIndex(of: lineBreak) {
                let line = buffer[buffer.startIndex..<lineEnd]
                if !line.isEmpty {
                    yield(Data(line))
                }
                buffer.removeSubrange(buffer.startIndex...lineEnd)
            }
        }
        return finish(output: Data())
    }

    private func start() throws {
        try lock.withLock {
            if terminationWasRequested {
                throw CancellationError()
            }
            do {
                try process.run()
            } catch {
                throw RetroFailure(
                    sentence: "macOS could not start the program \(process.executableURL?.path ?? "deriba"): \(error.localizedDescription)"
                )
            }
            hasStarted = true
        }
        ProcessRun.runningLock.withLock {
            ProcessRun.running[ObjectIdentifier(self)] = self
        }
        // A process that fills the pipe of standard error waits for a reader. Therefore, both pipes are read
        // at the same time.
        errorOutputWasRead.enter()
        ProcessRun.readers.async {
            // An error while reading is ignored, because the exit status shows whether the command failed.
            self.errorOutput = (try? self.errorPipe.fileHandleForReading.readToEnd()) ?? Data()
            self.errorOutputWasRead.leave()
        }
    }

    private func finish(output: Data) -> Outcome {
        process.waitUntilExit()
        ProcessRun.runningLock.withLock {
            ProcessRun.running[ObjectIdentifier(self)] = nil
        }
        errorOutputWasRead.wait()
        return Outcome(status: process.terminationStatus, output: output, errorOutput: errorOutput)
    }
}
