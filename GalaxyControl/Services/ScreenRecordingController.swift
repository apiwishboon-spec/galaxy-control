import Foundation
import Observation
import GalaxyControlCore

enum ScreenRecordingError: Error, LocalizedError {
    case noDevice
    case launchFailed(String)
    case recordingFailed(String)
    case downloadFailed(String)
    case noRecording

    var errorDescription: String? {
        switch self {
        case .noDevice: "Connect a device before recording."
        case .launchFailed(let message): "Could not start screen recording: \(message)"
        case .recordingFailed(let message): "Screen recording failed: \(message)"
        case .downloadFailed(let message): "The recording could not be downloaded: \(message)"
        case .noRecording: "There is no recording to stop."
        }
    }
}

@Observable
@MainActor
final class ScreenRecordingController {
    var isRecording = false
    var isBusy = false
    var startedAt: Date?
    var remotePath: String?
    var outputURL: URL?
    var lastError: String?
    var outputLines: [String] = []

    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var errorPipe: Pipe?
    @ObservationIgnored private var isStopping = false
    @ObservationIgnored var onAutoFinish: (() -> Void)?

    var elapsed: TimeInterval {
        guard let startedAt else { return 0 }
        return Date().timeIntervalSince(startedAt)
    }

    var elapsedText: String { AppFormat.duration(elapsed) }

    func start(
        adb: AdbClient,
        adbPath: String,
        serial: String,
        settings: AppSettings
    ) async throws {
        guard process == nil else { return }

        isBusy = true
        defer { isBusy = false }
        lastError = nil
        outputURL = nil
        outputLines.removeAll()

        let timestamp = AppFormat.fileTimestamp().replacingOccurrences(of: " ", with: "-")
        let remote = "/sdcard/Movies/GalaxyControl-\(timestamp).mp4"
        _ = try? await adb.shell(serial: serial, "mkdir -p /sdcard/Movies", timeout: 10)

        let child = Process()
        child.executableURL = URL(fileURLWithPath: adbPath)
        child.arguments = [
            "-s", serial,
            "shell", "screenrecord",
            "--bit-rate", String(max(1, settings.recordingBitRateMbps) * 1_000_000),
            "--time-limit", "180",
            remote
        ]
        child.standardInput = FileHandle.nullDevice
        child.standardOutput = FileHandle.nullDevice

        let pipe = Pipe()
        child.standardError = pipe
        errorPipe = pipe

        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
            Task { @MainActor [weak self] in
                let lines = text.components(separatedBy: .newlines).filter { !$0.isEmpty }
                self?.outputLines.append(contentsOf: lines)
                if let count = self?.outputLines.count, count > 40 {
                    self?.outputLines.removeFirst(count - 40)
                }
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
            isRecording = false
            throw ScreenRecordingError.launchFailed(error.localizedDescription)
        }

        process = child
        remotePath = remote
        startedAt = Date()
        isRecording = true
        isStopping = false

        // A device that does not support screenrecord exits almost immediately.
        try? await Task.sleep(nanoseconds: 450_000_000)
        if !child.isRunning && isRecording {
            let detail = outputLines.suffix(3).joined(separator: " ")
            isRecording = false
            startedAt = nil
            process = nil
            remotePath = nil
            child.terminationHandler = nil
            pipe.fileHandleForReading.readabilityHandler = nil
            errorPipe = nil
            throw ScreenRecordingError.recordingFailed(
                detail.isEmpty ? "The device closed the screenrecord process." : detail
            )
        }
    }

    /// Stops the device-side screenrecord process and pulls the finished MP4 to
    /// the configured recording folder.
    func stop(adb: AdbClient, serial: String, settings: AppSettings) async throws -> URL? {
        guard let remotePath else { throw ScreenRecordingError.noRecording }

        isBusy = true
        defer { isBusy = false }

        if process?.isRunning == true {
            isStopping = true
            await adb.stopScreenRecording(serial: serial)
            for _ in 0..<60 {
                if process?.isRunning != true { break }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            if process?.isRunning == true {
                process?.terminate()
            }
        }

        let fileName = URL(fileURLWithPath: remotePath).lastPathComponent
        let folder = settings.recordingDirectoryURL
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let localURL = FileNaming.uniqueURL(folder: folder, fileName: fileName)

        do {
            let size = try await adb.pull(serial: serial, remotePath: remotePath, localURL: localURL)
            guard size > 0 else {
                throw ScreenRecordingError.downloadFailed("The recording file was empty.")
            }
            outputURL = localURL
        } catch {
            lastError = error.localizedDescription
            cleanUpProcess()
            self.remotePath = nil
            isRecording = false
            startedAt = nil
            throw ScreenRecordingError.downloadFailed(error.localizedDescription)
        }

        await adb.removeRemoteFile(serial: serial, path: remotePath)
        cleanUpProcess()
        self.remotePath = nil
        isRecording = false
        startedAt = nil
        lastError = nil
        return localURL
    }

    func discard() {
        cleanUpProcess()
        remotePath = nil
        isRecording = false
        startedAt = nil
    }

    private func cleanUpProcess() {
        errorPipe?.fileHandleForReading.readabilityHandler = nil
        errorPipe = nil
        process?.terminationHandler = nil
        process = nil
        isStopping = false
    }

    private func processDidTerminate(_ terminated: Process, code: Int32) {
        guard process === terminated else { return }
        errorPipe?.fileHandleForReading.readabilityHandler = nil
        errorPipe = nil
        process = nil
        let wasStopping = isStopping
        isStopping = false

        if isRecording && !wasStopping {
            let detail = outputLines.suffix(3).joined(separator: " ")
            if code != 0 && !detail.isEmpty {
                lastError = detail
            }
            isRecording = false
            startedAt = nil
            onAutoFinish?()
        } else if code != 0 {
            let detail = outputLines.suffix(2).joined(separator: " ")
            if !detail.isEmpty { lastError = detail }
        }
    }
}

enum FileNaming {
    static func uniqueURL(folder: URL, fileName: String) -> URL {
        let base = URL(fileURLWithPath: fileName)
        let name = base.deletingPathExtension().lastPathComponent
        let ext = base.pathExtension
        var candidate = folder.appendingPathComponent(fileName)
        var index = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            let suffix = ext.isEmpty ? "\(name) \(index)" : "\(name) \(index).\(ext)"
            candidate = folder.appendingPathComponent(suffix)
            index += 1
        }
        return candidate
    }
}
