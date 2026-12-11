import Foundation
import AppKit

public enum DiagnosticLevel: String, Sendable {
    case debug = "DEBUG"
    case info = "INFO"
    case warning = "WARN"
    case error = "ERROR"
}

/// A small rotating text log for troubleshooting. It intentionally lives
/// outside the telemetry database so it can be revealed in Finder and attached
/// to a bug report without exposing notification or clipboard content.
public actor DiagnosticLogger {
    public static let directoryURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/GalaxyControl", isDirectory: true)
    public static let logURL = directoryURL.appendingPathComponent("GalaxyControl.log")

    private var handle: FileHandle?

    public init() {}

    public func log(_ level: DiagnosticLevel, _ message: String) {
        let timestamp = ISO8601DateFormatter().string(from: Date())
        let line = "\(timestamp) [\(level.rawValue)] \(message)\n"
        guard let data = line.data(using: .utf8) else { return }

        do {
            try FileManager.default.createDirectory(
                at: Self.directoryURL,
                withIntermediateDirectories: true
            )
            try rotateIfNeeded()
            if handle == nil {
                if !FileManager.default.fileExists(atPath: Self.logURL.path) {
                    FileManager.default.createFile(atPath: Self.logURL.path, contents: nil)
                }
                handle = try FileHandle(forWritingTo: Self.logURL)
                try handle?.seekToEnd()
            }
            try handle?.write(contentsOf: data)
        } catch {
            // Logging must never take down the app.
        }
    }

    public func flush() {
        try? handle?.synchronize()
    }

    public func close() {
        try? handle?.synchronize()
        try? handle?.close()
        handle = nil
    }

    public func recentLines(limit: Int = 300) -> [String] {
        guard let data = try? Data(contentsOf: Self.logURL) else { return [] }
        let text = String(decoding: data, as: UTF8.self)
        let lines = text.components(separatedBy: .newlines).filter { !$0.isEmpty }
        return Array(lines.suffix(max(1, limit)))
    }

    public static func revealInFinder() {
        try? FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: logURL.path) {
            FileManager.default.createFile(atPath: logURL.path, contents: nil)
        }
        NSWorkspace.shared.activateFileViewerSelecting([logURL])
    }

    private func rotateIfNeeded() throws {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: Self.logURL.path),
              let size = attributes[.size] as? NSNumber,
              size.intValue > 1_500_000 else { return }

        try? handle?.close()
        handle = nil
        let backup = Self.directoryURL.appendingPathComponent("GalaxyControl.previous.log")
        try? FileManager.default.removeItem(at: backup)
        try? FileManager.default.moveItem(at: Self.logURL, to: backup)
    }
}
