import Foundation

public struct ProcessResult: Sendable {
    public let exitCode: Int32
    public let stdout: Data
    public let stderr: Data
    public let timedOut: Bool

    public init(exitCode: Int32, stdout: Data, stderr: Data, timedOut: Bool = false) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
        self.timedOut = timedOut
    }

    public var succeeded: Bool { exitCode == 0 && !timedOut }

    public var stdoutString: String {
        String(decoding: stdout, as: UTF8.self)
    }

    public var stderrString: String {
        String(decoding: stderr, as: UTF8.self)
    }

    public var combinedOutput: String {
        let out = stdoutString.trimmingCharacters(in: .whitespacesAndNewlines)
        let err = stderrString.trimmingCharacters(in: .whitespacesAndNewlines)
        if out.isEmpty { return err }
        if err.isEmpty { return out }
        return out + "\n" + err
    }
}

public enum ProcessRunnerError: Error, LocalizedError, Sendable {
    case launchFailed(executable: String, reason: String)
    case timedOut(executable: String, seconds: Double)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .launchFailed(let executable, let reason):
            "Could not launch \(executable): \(reason)"
        case .timedOut(let executable, let seconds):
            "\(executable) did not finish within \(Int(seconds)) seconds."
        case .cancelled:
            "The operation was cancelled."
        }
    }
}

/// Executes one-shot subprocesses without blocking the UI. Every call runs on
/// a background queue and reads stdout/stderr concurrently so large outputs
/// cannot deadlock the child process.
public actor ProcessRunner {
    public init() {}

    public func run(
        executable: String,
        arguments: [String] = [],
        timeout: TimeInterval? = nil,
        environment: [String: String]? = nil
    ) async throws -> ProcessResult {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executable)
                process.arguments = arguments
                process.standardInput = FileHandle.nullDevice

                var env = ProcessInfo.processInfo.environment
                if let environment {
                    env.merge(environment) { _, new in new }
                }
                process.environment = env

                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                process.standardOutput = stdoutPipe
                process.standardError = stderrPipe

                do {
                    try process.run()
                } catch {
                    continuation.resume(
                        throwing: ProcessRunnerError.launchFailed(
                            executable: executable,
                            reason: error.localizedDescription
                        )
                    )
                    return
                }

                let timedOutLock = NSLock()
                var timedOut = false
                var timer: DispatchSourceTimer?

                if let timeout {
                    let source = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
                    source.schedule(deadline: .now() + timeout)
                    source.setEventHandler {
                        timedOutLock.lock()
                        if process.isRunning {
                            timedOut = true
                            process.terminate()
                        }
                        timedOutLock.unlock()
                    }
                    source.resume()
                    timer = source
                }

                var stdoutData = Data()
                var stderrData = Data()
                let group = DispatchGroup()

                group.enter()
                DispatchQueue.global(qos: .utility).async {
                    stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                    group.leave()
                }

                group.enter()
                DispatchQueue.global(qos: .utility).async {
                    stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                    group.leave()
                }

                process.waitUntilExit()
                group.wait()
                timer?.cancel()
                timer = nil

                timedOutLock.lock()
                let didTimeOut = timedOut
                timedOutLock.unlock()

                if didTimeOut, let timeout {
                    continuation.resume(
                        throwing: ProcessRunnerError.timedOut(
                            executable: executable,
                            seconds: timeout
                        )
                    )
                } else {
                    continuation.resume(
                        returning: ProcessResult(
                            exitCode: process.terminationStatus,
                            stdout: stdoutData,
                            stderr: stderrData,
                            timedOut: false
                        )
                    )
                }
            }
        }
    }

    /// Runs a long process while streaming stdout/stderr line-by-line. Used for
    /// adb push/pull progress and any command whose output can be large.
    public func runStreaming(
        executable: String,
        arguments: [String] = [],
        environment: [String: String]? = nil,
        onStdoutLine: (@Sendable (String) -> Void)? = nil,
        onStderrLine: (@Sendable (String) -> Void)? = nil
    ) async throws -> ProcessResult {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executable)
                process.arguments = arguments
                process.standardInput = FileHandle.nullDevice

                var env = ProcessInfo.processInfo.environment
                if let environment {
                    env.merge(environment) { _, new in new }
                }
                process.environment = env

                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                process.standardOutput = stdoutPipe
                process.standardError = stderrPipe

                do {
                    try process.run()
                } catch {
                    continuation.resume(
                        throwing: ProcessRunnerError.launchFailed(
                            executable: executable,
                            reason: error.localizedDescription
                        )
                    )
                    return
                }

                var stdoutData = Data()
                var stderrData = Data()
                let group = DispatchGroup()

                group.enter()
                DispatchQueue.global(qos: .utility).async {
                    stdoutData = Self.stream(
                        handle: stdoutPipe.fileHandleForReading,
                        onLine: onStdoutLine
                    )
                    group.leave()
                }

                group.enter()
                DispatchQueue.global(qos: .utility).async {
                    stderrData = Self.stream(
                        handle: stderrPipe.fileHandleForReading,
                        onLine: onStderrLine
                    )
                    group.leave()
                }

                process.waitUntilExit()
                group.wait()

                continuation.resume(
                    returning: ProcessResult(
                        exitCode: process.terminationStatus,
                        stdout: stdoutData,
                        stderr: stderrData
                    )
                )
            }
        }
    }

    private static func stream(
        handle: FileHandle,
        onLine: (@Sendable (String) -> Void)?
    ) -> Data {
        var collected = Data()
        var buffer = Data()

        while true {
            let chunk: Data?
            do {
                chunk = try handle.read(upToCount: 8_192)
            } catch {
                break
            }
            guard let chunk, !chunk.isEmpty else { break }
            collected.append(chunk)
            buffer.append(chunk)

            while let index = buffer.firstIndex(where: { $0 == 0x0A || $0 == 0x0D }) {
                let lineData = buffer[buffer.startIndex..<index]
                buffer.removeSubrange(buffer.startIndex...index)
                if let line = String(data: lineData, encoding: .utf8) {
                    let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { onLine?(trimmed) }
                }
            }
        }

        if !buffer.isEmpty, let line = String(data: buffer, encoding: .utf8) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { onLine?(trimmed) }
        }

        return collected
    }
}
