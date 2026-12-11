import Foundation

public struct AdbError: Error, LocalizedError, Sendable {
    public let operation: String
    public let message: String

    public init(operation: String, message: String) {
        self.operation = operation
        self.message = message
    }

    public var errorDescription: String? {
        if message.isEmpty { return operation }
        return "\(operation): \(message)"
    }
}

public enum TransferProgressParser {
    private static let expression = try? NSRegularExpression(pattern: "([0-9]{1,3})\\s*%", options: [])

    public static func percent(from line: String) -> Int? {
        guard let expression else { return nil }
        let range = NSRange(line.startIndex..<line.endIndex, in: line)
        guard let match = expression.firstMatch(in: line, range: range),
              let captureRange = Range(match.range(at: 1), in: line),
              let value = Int(line[captureRange]) else { return nil }
        return min(100, max(0, value))
    }
}

/// Asynchronous wrapper around the adb command-line client. No command is run
/// on the main thread, and every operation is scoped to one device serial.
public actor AdbClient {
    public let executable: String
    private let runner: ProcessRunner

    public init(executable: String, runner: ProcessRunner = ProcessRunner()) {
        self.executable = executable
        self.runner = runner
    }

    // MARK: - Server & devices

    public func version() async throws -> String {
        let result = try await run(["version"], timeout: 10)
        guard result.succeeded else {
            throw AdbError(operation: "adb version", message: result.combinedOutput)
        }
        return result.combinedOutput
    }

    public func startServer() async throws {
        let result = try await run(["start-server"], timeout: 20)
        guard result.succeeded else {
            throw AdbError(operation: "Start adb server", message: result.combinedOutput)
        }
    }

    public func killServer() async throws {
        let result = try await run(["kill-server"], timeout: 20)
        guard result.succeeded else {
            throw AdbError(operation: "Stop adb server", message: result.combinedOutput)
        }
    }

    public func listDevices() async throws -> [DeviceSummary] {
        var result = try await run(["devices", "-l"], timeout: 20)
        if !result.succeeded && result.combinedOutput.lowercased().contains("daemon") {
            try await startServer()
            result = try await run(["devices", "-l"], timeout: 20)
        }
        guard result.succeeded else {
            throw AdbError(operation: "List devices", message: result.combinedOutput)
        }
        return AdbDevicesParser.parse(result.stdoutString)
    }

    public func mdnsServices() async throws -> [MDNSService] {
        let result = try await run(["mdns", "services"], timeout: 10)
        guard result.succeeded else {
            throw AdbError(operation: "Discover wireless debugging services", message: result.combinedOutput)
        }
        return MdnsParser.parse(result.stdoutString)
    }

    public func pair(endpoint: String, code: String) async throws -> String {
        let result = try await run(["pair", endpoint, code], timeout: 35)
        let output = result.combinedOutput
        let lowered = output.lowercased()
        if !result.succeeded || lowered.contains("failed") || lowered.contains("cannot") {
            throw AdbError(operation: "Pair device", message: output)
        }
        return output
    }

    public func connect(endpoint: String) async throws -> String {
        let result = try await run(["connect", endpoint], timeout: 25)
        let output = result.combinedOutput
        let lowered = output.lowercased()
        if !result.succeeded
            || lowered.contains("failed")
            || lowered.contains("cannot")
            || lowered.contains("unable") {
            throw AdbError(operation: "Connect to \(endpoint)", message: output)
        }
        return output
    }

    public func disconnect(endpoint: String) async {
        _ = try? await run(["disconnect", endpoint], timeout: 10)
    }

    public func reconnectOffline() async throws {
        let result = try await run(["reconnect", "offline"], timeout: 15)
        guard result.succeeded else {
            throw AdbError(operation: "Reconnect offline devices", message: result.combinedOutput)
        }
    }

    // MARK: - Shell commands

    public func shell(
        serial: String,
        _ command: String,
        timeout: TimeInterval = 25
    ) async throws -> String {
        let result = try await run(["-s", serial, "shell", command], timeout: timeout)
        guard result.succeeded else {
            throw AdbError(
                operation: "Shell command on \(serial)",
                message: result.combinedOutput
            )
        }
        return result.stdoutString
    }

    public func shellOptional(
        serial: String,
        _ command: String,
        timeout: TimeInterval = 25
    ) async -> String {
        guard let result = try? await run(["-s", serial, "shell", command], timeout: timeout),
              result.succeeded else { return "" }
        return result.stdoutString
    }

    public func execOut(
        serial: String,
        arguments: [String],
        timeout: TimeInterval = 40
    ) async throws -> Data {
        let result = try await run(["-s", serial, "exec-out"] + arguments, timeout: timeout)
        guard result.succeeded else {
            throw AdbError(operation: "Read device output", message: result.combinedOutput)
        }
        return result.stdout
    }

    // MARK: - Device information

    public func deviceDetails(serial: String) async throws -> DeviceDetails {
        async let propOutput = shell(serial: serial, "getprop", timeout: 20)
        async let sizeOutput = shellOptional(serial: serial, "wm size", timeout: 10)
        async let densityOutput = shellOptional(serial: serial, "wm density", timeout: 10)

        let props = GetPropParser.parse(try await propOutput)
        let display = DisplayInfoParser.parse(
            sizeOutput: await sizeOutput,
            densityOutput: await densityOutput
        )
        return DeviceDetailsParser.parse(props: props, display: display)
    }

    public func battery(serial: String) async throws -> BatterySnapshot {
        let output = try await shell(serial: serial, "dumpsys battery", timeout: 15)
        guard let snapshot = BatteryParser.parse(output) else {
            throw AdbError(operation: "Read battery", message: "The device did not expose battery state.")
        }
        return snapshot
    }

    public func performance(serial: String) async throws -> PerformanceSnapshot {
        async let memOutput = shell(serial: serial, "cat /proc/meminfo", timeout: 15)
        async let cpuOutput = shellOptional(serial: serial, "dumpsys cpuinfo", timeout: 15)
        async let uptimeOutput = shellOptional(serial: serial, "cat /proc/uptime", timeout: 10)

        guard let memory = MemInfoParser.parse(try await memOutput)?.memory else {
            throw AdbError(operation: "Read memory", message: "The device did not expose /proc/meminfo.")
        }
        guard let uptime = UptimeParser.parse(await uptimeOutput) else {
            throw AdbError(operation: "Read uptime", message: "The device did not expose /proc/uptime.")
        }
        let cpu = CpuUsageParser.parse(await cpuOutput)

        return PerformanceSnapshot(
            cpuPercent: cpu.percent,
            loadAverage: cpu.loadAverage,
            memory: memory,
            uptimeSeconds: uptime
        )
    }

    public func storage(serial: String) async throws -> StorageSnapshot {
        let preferred = await shellOptional(
            serial: serial,
            "df -k /data /storage/emulated/0",
            timeout: 15
        )
        var snapshot = DfParser.parse(preferred)
        if snapshot.volumes.isEmpty {
            let fallback = await shellOptional(serial: serial, "df -k", timeout: 20)
            snapshot = DfParser.parse(fallback)
        }

        let relevant = snapshot.volumes.filter {
            $0.mountPath == "/data"
                || $0.mountPath == "/storage/emulated"
                || $0.mountPath.hasPrefix("/storage/emulated/")
        }
        if !relevant.isEmpty {
            snapshot.volumes = relevant
        }

        guard !snapshot.volumes.isEmpty else {
            throw AdbError(operation: "Read storage", message: "The device did not return usable storage information.")
        }
        return snapshot
    }

    public func processes(serial: String, limit: Int = 30) async throws -> [RemoteProcess] {
        let topOutput = await shellOptional(serial: serial, "top -b -n 1 -m 40", timeout: 20)
        let top = TopParser.parse(topOutput, limit: limit)
        if !top.isEmpty { return top }

        let psOutput = await shellOptional(serial: serial, "ps -A -o PID,USER,NAME", timeout: 15)
        let ps = PsParser.parse(psOutput, limit: limit)
        if !ps.isEmpty { return ps }

        let simple = await shellOptional(serial: serial, "ps -A", timeout: 15)
        return PsParser.parse(simple, limit: limit)
    }

    public func notifications(serial: String, includeContent: Bool) async throws -> [AndroidNotification] {
        let command = includeContent ? "dumpsys notification --noredact" : "dumpsys notification"
        var result = try await run(["-s", serial, "shell", command], timeout: 30)

        if !result.succeeded && includeContent {
            result = try await run(["-s", serial, "shell", "dumpsys notification"], timeout: 30)
        }

        guard result.succeeded else {
            throw AdbError(operation: "Read notifications", message: result.combinedOutput)
        }
        return NotificationParser.parse(result.stdoutString)
    }

    // MARK: - Files

    public func listDirectory(serial: String, path: String) async throws -> [RemoteFileEntry] {
        let command = "ls -lA \(ShellQuote.quote(path))"
        let result = try await run(["-s", serial, "shell", command], timeout: 25)
        guard result.succeeded else {
            throw AdbError(
                operation: "Browse \(path)",
                message: result.combinedOutput.isEmpty ? "The directory could not be read." : result.combinedOutput
            )
        }
        return LsParser.parse(result.stdoutString, parentPath: path)
    }

    public func pull(
        serial: String,
        remotePath: String,
        localURL: URL,
        progress: (@Sendable (Int?) -> Void)? = nil
    ) async throws -> Int64 {
        try FileManager.default.createDirectory(
            at: localURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        let result = try await runner.runStreaming(
            executable: executable,
            arguments: ["-s", serial, "pull", remotePath, localURL.path],
            onStdoutLine: { line in
                if let percent = TransferProgressParser.percent(from: line) { progress?(percent) }
            },
            onStderrLine: { line in
                if let percent = TransferProgressParser.percent(from: line) { progress?(percent) }
            }
        )

        guard result.succeeded else {
            throw AdbError(operation: "Download \(remotePath)", message: result.combinedOutput)
        }
        let attributes = try? FileManager.default.attributesOfItem(atPath: localURL.path)
        let size = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        progress?(100)
        return size
    }

    public func push(
        serial: String,
        localURL: URL,
        remotePath: String,
        progress: (@Sendable (Int?) -> Void)? = nil
    ) async throws -> Int64 {
        let result = try await runner.runStreaming(
            executable: executable,
            arguments: ["-s", serial, "push", localURL.path, remotePath],
            onStdoutLine: { line in
                if let percent = TransferProgressParser.percent(from: line) { progress?(percent) }
            },
            onStderrLine: { line in
                if let percent = TransferProgressParser.percent(from: line) { progress?(percent) }
            }
        )

        guard result.succeeded else {
            throw AdbError(operation: "Upload \(localURL.lastPathComponent)", message: result.combinedOutput)
        }
        progress?(100)
        let attributes = try? FileManager.default.attributesOfItem(atPath: localURL.path)
        return (attributes?[.size] as? NSNumber)?.int64Value ?? 0
    }

    public func removeRemoteFile(serial: String, path: String) async {
        _ = try? await shell(serial: serial, "rm -f \(ShellQuote.quote(path))", timeout: 15)
    }

    // MARK: - Screenshot / recording / clipboard

    public func screenshot(serial: String) async throws -> Data {
        let data = try await execOut(serial: serial, arguments: ["screencap", "-p"], timeout: 30)
        guard data.count > 8, data[data.startIndex] == 0x89 else {
            throw AdbError(operation: "Take screenshot", message: "The device did not return a PNG image.")
        }
        return data
    }

    public func stopScreenRecording(serial: String) async {
        _ = await shellOptional(serial: serial, "pkill -INT screenrecord", timeout: 10)
    }

    public func sendClipboardText(serial: String, text: String) async throws {
        guard ShellQuote.inputTextArgument(text) != nil else {
            throw AdbError(
                operation: "Send text",
                message: "ADB input supports single-line text up to 2,000 characters."
            )
        }
        guard text.allSatisfy({ $0.isASCII }) else {
            throw AdbError(
                operation: "Send text",
                message: "Android's ADB text input does not support non-ASCII characters. Use scrcpy and paste with ⌘V instead."
            )
        }
        let argument = ShellQuote.inputTextArgument(text)!
        _ = try await shell(serial: serial, "input text \(argument)", timeout: 30)
    }

    /// Attempts to read the Android clipboard. Most stock Android builds do not
    /// expose this to the shell; callers should present a clear unsupported state.
    public func readClipboardText(serial: String) async throws -> String {
        let output = try await shell(serial: serial, "cmd clipboard get-text", timeout: 15)
        return output.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Internals

    private func run(_ arguments: [String], timeout: TimeInterval?) async throws -> ProcessResult {
        try await runner.run(
            executable: executable,
            arguments: arguments,
            timeout: timeout
        )
    }
}
