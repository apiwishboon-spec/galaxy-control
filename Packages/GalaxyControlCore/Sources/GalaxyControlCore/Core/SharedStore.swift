import Foundation

public enum SharedStoreError: Error, LocalizedError, Sendable {
    case appGroupUnavailable(String)
    case encodingFailed(String)
    case writeFailed(String)

    public var errorDescription: String? {
        switch self {
        case .appGroupUnavailable(let group):
            "The App Group container \(group) is unavailable. Sign the app with a development team that includes the App Group entitlement to enable widgets."
        case .encodingFailed(let reason):
            "Could not encode widget data: \(reason)"
        case .writeFailed(let reason):
            "Could not write widget data: \(reason)"
        }
    }
}

/// Compact cache shared with the WidgetKit extension through an App Group.
/// Only aggregated device telemetry is stored here — never notification text,
/// clipboard content or command output.
public enum SharedStore {
    public static let appGroupID = "group.com.galaxycontrol.shared"
    public static let widgetBundleID = "com.galaxycontrol.app.widgets"
    public static let snapshotFileName = "widget-snapshot.json"

    public static var containerURL: URL? {
        // WidgetKit extensions are sandboxed. Without a provisioned team
        // signature the App Group container cannot be opened by the widget,
        // so local ad-hoc builds use the widget extension's own container.
        // The (unsandboxed) app writes into that container directly and the
        // widget reads it as its Application Support directory.
        widgetContainerURL
    }

    private static var widgetContainerURL: URL? {
        let fileManager = FileManager.default
        let isWidget = Bundle.main.bundleIdentifier == widgetBundleID
            || Bundle.main.bundleURL.pathExtension == "appex"

        if isWidget,
           let appSupport = fileManager.urls(
               for: .applicationSupportDirectory,
               in: .userDomainMask
           ).first {
            let directory = appSupport.appendingPathComponent("GalaxyControl", isDirectory: true)
            try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            return directory
        }

        let directory = fileManager.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Containers", isDirectory: true)
            .appendingPathComponent(widgetBundleID, isDirectory: true)
            .appendingPathComponent("Data/Library/Application Support/GalaxyControl", isDirectory: true)
        try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        return fileManager.fileExists(atPath: directory.path) ? directory : nil
    }

    public static var snapshotURL: URL? {
        containerURL?.appendingPathComponent(snapshotFileName)
    }

    public static func saveWidgetSnapshot(_ snapshot: WidgetSnapshot) throws {
        guard let url = snapshotURL else {
            throw SharedStoreError.appGroupUnavailable(appGroupID)
        }

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        let data: Data
        do {
            data = try encoder.encode(snapshot)
        } catch {
            throw SharedStoreError.encodingFailed(error.localizedDescription)
        }

        do {
            try data.write(to: url, options: .atomic)
        } catch {
            throw SharedStoreError.writeFailed(error.localizedDescription)
        }
    }

    public static func loadWidgetSnapshot() -> WidgetSnapshot? {
        guard let url = snapshotURL,
              let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try? decoder.decode(WidgetSnapshot.self, from: data)
    }
}
