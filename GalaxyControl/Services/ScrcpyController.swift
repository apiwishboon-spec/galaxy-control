import Foundation
import Observation
import GalaxyControlCore

enum ScrcpyControllerError: Error, LocalizedError {
    case notConfigured
    case alreadyRunning
    case launchFailed(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            "scrcpy was not found. Install it with Homebrew or choose its path in Settings."
        case .alreadyRunning:
            "Screen control is already running for this device."
        case .launchFailed(let message):
            "Could not launch scrcpy: \(message)"
        }
    }
}

@Observable
@MainActor
final class ScrcpyController {
    enum Status: Equatable {
        case notConfigured
        case stopped
        case starting
        case running
        case stopping
        case failed(String)

        var label: String {
            switch self {
            case .notConfigured: "Not available"
            case .stopped: "Stopped"
            case .starting: "Starting"
            case .running: "Mirroring"
            case .stopping: "Stopping"
            case .failed: "Failed"
            }
        }

        var isRunning: Bool {
            if case .running = self { return true }
            return false
        }

        var isBusy: Bool {
            switch self {
            case .starting, .stopping: true
            default: false
            }
        }

        var symbolName: String {
            switch self {
            case .notConfigured: "exclamationmark.triangle"
            case .stopped: "rectangle.on.rectangle"
            case .starting, .stopping: "hourglass"
            case .running: "rectangle.on.rectangle.fill"
            case .failed: "xmark.octagon"
            }
        }
    }

    var status: Status = .notConfigured
    var executablePath: String?
    var adbPath: String?
    var version: String?
    var startedAt: Date?
    var processIdentifier: Int32?
    var lastError: String?
    var outputLines: [String] = []
    var clipboardSyncActive = false

    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var errorPipe: Pipe?
    @ObservationIgnored private var isStopping = false
    @ObservationIgnored private let runner = ProcessRunner()

    var isRunning: Bool { status.isRunning }
    var isBusy: Bool { status.isBusy }

    var versionNumber: String? {
        guard let version else { return nil }
        return version.split(whereSeparator: { $0 == " " || $0 == "\n" }).dropFirst().first.map(String.init)
    }

    var supportsClipboardAutosync: Bool {
        guard let versionNumber else { return false }
        let parts = versionNumber.split(separator: ".").prefix(2).compactMap { Int($0) }
        guard parts.count == 2 else { return false }
        return parts[0] > 2 || (parts[0] == 2 && parts[1] >= 1)
    }

    func configure(executable: String?) {
        executablePath = executable
        if executable == nil {
            status = .notConfigured
            version = nil
            clipboardSyncActive = false
        } else if case .notConfigured = status {
            status = .stopped
        }
    }

    func detectVersion() async {
        guard let executablePath else {
            version = nil
            return
        }
        do {
            let result = try await runner.run(
                executable: executablePath,
                arguments: ["--version"],
                timeout: 6,
                environment: scrcpyEnvironment()
            )
            let line = result.combinedOutput
                .components(separatedBy: .newlines)
                .first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty })
            version = line?.trimmingCharacters(in: .whitespaces)
        } catch {
            version = nil
        }
    }

    /// scrcpy shells out to `adb`, but GUI apps don't inherit the login shell
    /// PATH. Pass an environment that can find Homebrew/SDK tools and point
    /// scrcpy at the same adb binary the app resolved.
    private func scrcpyEnvironment() -> [String: String] {
        var environment = ProcessInfo.processInfo.environment

        let adbPath = self.adbPath ?? ExecutableLocator.locate("adb")
        if let adbPath {
            environment["ADB"] = adbPath
        }

        var directories: [String] = []
        if let adbPath {
            directories.append((adbPath as NSString).deletingLastPathComponent)
        }
        directories.append(contentsOf: [
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/bin",
            "/bin",
            "/usr/sbin",
            "/sbin"
        ])
        if let existing = environment["PATH"] {
            directories.append(contentsOf: existing.split(separator: ":").map(String.init))
        }

        var seen = Set<String>()
        environment["PATH"] = directories
            .filter { !$0.isEmpty && seen.insert($0).inserted }
            .joined(separator: ":")
        return environment
    }

    func start(serial: String, deviceName: String, options: ScrcpyOptions) throws {
        guard let executablePath else { throw ScrcpyControllerError.notConfigured }
        guard process == nil else { throw ScrcpyControllerError.alreadyRunning }

        var arguments = [
            "-s", serial,
            "--no-audio",
            "--window-title", "Galaxy Control — \(deviceName)"
        ]

        if let maxSize = options.maxSize, maxSize > 0 {
            arguments.append(contentsOf: ["--max-size", String(maxSize)])
        }
        if let bitRate = options.videoBitRate, bitRate > 0 {
            arguments.append(contentsOf: ["--video-bit-rate", String(bitRate)])
        }
        if options.alwaysOnTop { arguments.append("--always-on-top") }
        if options.stayAwake { arguments.append("--stay-awake") }
        if options.turnScreenOff { arguments.append("--turn-screen-off") }

        if supportsClipboardAutosync {
            arguments.append(options.clipboardSync ? "--clipboard-autosync" : "--no-clipboard-autosync")
        }

        let child = Process()
        child.executableURL = URL(fileURLWithPath: executablePath)
        child.arguments = arguments
        child.environment = scrcpyEnvironment()
        child.standardInput = FileHandle.nullDevice
        child.standardOutput = FileHandle.nullDevice

        let pipe = Pipe()
        child.standardError = pipe
        errorPipe = pipe
        outputLines = []
        lastError = nil

        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
            Task { @MainActor [weak self] in
                self?.appendOutput(text)
            }
        }

        child.terminationHandler = { [weak self] terminated in
            let code = terminated.terminationStatus
            Task { @MainActor [weak self] in
                self?.processDidTerminate(terminated, code: code)
            }
        }

        do {
            try child.run()
        } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            errorPipe = nil
            process = nil
            status = .failed(error.localizedDescription)
            lastError = error.localizedDescription
            throw ScrcpyControllerError.launchFailed(error.localizedDescription)
        }

        process = child
        processIdentifier = child.processIdentifier
        startedAt = Date()
        status = .running
        clipboardSyncActive = options.clipboardSync && supportsClipboardAutosync
    }

    func stop() {
        guard let process else {
            status = executablePath == nil ? .notConfigured : .stopped
            return
        }
        guard process.isRunning else {
            self.process = nil
            status = .stopped
            return
        }
        isStopping = true
        status = .stopping
        process.terminate()
    }

    func reconnect(serial: String, deviceName: String, options: ScrcpyOptions) async throws {
        stop()
        for _ in 0..<20 {
            if process == nil { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        if process != nil {
            process?.terminate()
            process = nil
        }
        try start(serial: serial, deviceName: deviceName, options: options)
    }

    func clearOutput() {
        outputLines.removeAll()
    }

    private func appendOutput(_ text: String) {
        let lines = text.components(separatedBy: .newlines).filter { !$0.isEmpty }
        guard !lines.isEmpty else { return }
        outputLines.append(contentsOf: lines)
        if outputLines.count > 60 {
            outputLines.removeFirst(outputLines.count - 60)
        }
    }

    private func processDidTerminate(_ terminated: Process, code: Int32) {
        guard process === terminated else { return }
        errorPipe?.fileHandleForReading.readabilityHandler = nil
        errorPipe = nil
        process = nil
        processIdentifier = nil
        startedAt = nil
        clipboardSyncActive = false
        let wasStopping = isStopping
        isStopping = false

        if wasStopping || code == 0 {
            status = .stopped
        } else {
            let detail = outputLines.suffix(3).joined(separator: " ")
            let message = detail.isEmpty ? "scrcpy exited with code \(code)." : detail
            status = .failed(message)
            lastError = message
        }
    }
}
