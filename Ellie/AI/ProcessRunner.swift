import Foundation

/// Runs a command line program, feeds it text, and collects what it prints.
/// Everything happens off the main thread so the app never freezes while waiting.
enum ProcessRunner {
    struct Result: Sendable {
        let exitCode: Int32
        let output: String
        let error: String
    }

    nonisolated static func run(
        _ executable: URL,
        arguments: [String],
        input: String,
        workingDirectory: URL,
        timeout: Duration
    ) async throws -> Result {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = workingDirectory

        let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = stderr

        try process.run()

        // Stop the program if it runs too long.
        let watchdog = Task {
            try await Task.sleep(for: timeout)
            if process.isRunning { process.terminate() }
        }
        defer { watchdog.cancel() }

        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                stdin.fileHandleForWriting.write(Data(input.utf8))
                try? stdin.fileHandleForWriting.close()

                // Read the error output on another thread at the same time, so a
                // program that prints a lot of errors can't get stuck.
                let errorData = LockedData()
                let errorReader = DispatchGroup()
                errorReader.enter()
                DispatchQueue.global().async {
                    errorData.set(stderr.fileHandleForReading.readDataToEndOfFile())
                    errorReader.leave()
                }
                let outputData = stdout.fileHandleForReading.readDataToEndOfFile()
                errorReader.wait()
                process.waitUntilExit()

                if process.terminationReason == .uncaughtSignal {
                    continuation.resume(throwing: AIProviderError.timedOut)
                    return
                }
                continuation.resume(returning: Result(
                    exitCode: process.terminationStatus,
                    output: String(decoding: outputData, as: UTF8.self),
                    error: String(decoding: errorData.get(), as: UTF8.self)
                ))
            }
        }
    }
}

/// A tiny thread-safe box for bytes read on another thread.
nonisolated private final class LockedData: @unchecked Sendable {
    private var data = Data()
    private let lock = NSLock()
    func set(_ new: Data) { lock.lock(); data = new; lock.unlock() }
    func get() -> Data { lock.lock(); defer { lock.unlock() }; return data }
}
