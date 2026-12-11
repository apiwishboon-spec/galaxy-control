import Foundation
import Observation
import GalaxyControlCore

enum SidebarSection: String, CaseIterable, Identifiable, Hashable {
    case overview
    case device
    case battery
    case performance
    case storage
    case notifications
    case screenControl
    case fileTransfer
    case activity
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: "Overview"
        case .device: "Device"
        case .battery: "Battery"
        case .performance: "Performance"
        case .storage: "Storage"
        case .notifications: "Notifications"
        case .screenControl: "Screen Control"
        case .fileTransfer: "File Transfer"
        case .activity: "Activity"
        case .settings: "Settings"
        }
    }

    var systemImage: String {
        switch self {
        case .overview: "rectangle.grid.2x2"
        case .device: "iphone"
        case .battery: "battery.75percent"
        case .performance: "gauge.with.dots.needle.67percent"
        case .storage: "internaldrive"
        case .notifications: "bell"
        case .screenControl: "rectangle.on.rectangle"
        case .fileTransfer: "arrow.left.arrow.right"
        case .activity: "clock.arrow.circlepath"
        case .settings: "gearshape"
        }
    }

    var group: String {
        switch self {
        case .overview, .device, .battery, .performance, .storage, .notifications:
            "Device"
        case .screenControl, .fileTransfer:
            "Control"
        case .activity:
            "History"
        case .settings:
            "Galaxy Control"
        }
    }
}

@Observable
@MainActor
final class AppSettings {
    private static let storageKey = "galaxycontrol.settings.v1"

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var isLoading = false
    @ObservationIgnored var onChange: (() -> Void)?

    // Connection
    var autoReconnectEnabled: Bool = true { didSet { persist() } }
    var reconnectBaseDelaySeconds: Double = 20 { didSet { persist() } }
    var reconnectMaxDelaySeconds: Double = 300 { didSet { persist() } }
    var reconnectOnNetworkChange: Bool = true { didSet { persist() } }

    // Monitoring & history
    var refreshIntervalSeconds: Double = 5 { didSet { persist() } }
    var historyIntervalSeconds: Double = 30 { didSet { persist() } }
    var historyRetentionDays: Int = 7 { didSet { persist() } }
    var showProcessList: Bool = true { didSet { persist() } }

    // Alerts
    var systemNotificationsEnabled: Bool = false { didSet { persist() } }
    var lowBatteryAlertsEnabled: Bool = true { didSet { persist() } }
    var lowBatteryThreshold: Int = 20 { didSet { persist() } }
    var chargingNotificationsEnabled: Bool = true { didSet { persist() } }

    // Privacy
    var notificationInspectionEnabled: Bool = false { didSet { persist() } }
    var showNotificationContent: Bool = false { didSet { persist() } }

    // Screen control
    var scrcpyMaxSize: Int = 1024 { didSet { persist() } }
    var scrcpyBitRateMbps: Int = 8 { didSet { persist() } }
    var scrcpyAlwaysOnTop: Bool = false { didSet { persist() } }
    var scrcpyStayAwake: Bool = true { didSet { persist() } }
    var scrcpyTurnScreenOff: Bool = false { didSet { persist() } }
    var scrcpyClipboardSyncEnabled: Bool = false { didSet { persist() } }
    var recordingBitRateMbps: Int = 8 { didSet { persist() } }
    var recordingMaxSize: Int = 0 { didSet { persist() } }

    // Paths
    var adbPathOverride: String = "" { didSet { persist() } }
    var scrcpyPathOverride: String = "" { didSet { persist() } }
    var screenshotDirectory: String = "~/Pictures/Galaxy Control" { didSet { persist() } }
    var recordingDirectory: String = "~/Movies/Galaxy Control" { didSet { persist() } }
    var downloadDirectory: String = "~/Downloads/Galaxy Control" { didSet { persist() } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        load()
    }

    var scrcpyOptions: ScrcpyOptions {
        ScrcpyOptions(
            maxSize: scrcpyMaxSize > 0 ? scrcpyMaxSize : nil,
            videoBitRate: scrcpyBitRateMbps > 0 ? scrcpyBitRateMbps * 1_000_000 : nil,
            alwaysOnTop: scrcpyAlwaysOnTop,
            stayAwake: scrcpyStayAwake,
            turnScreenOff: scrcpyTurnScreenOff,
            clipboardSync: scrcpyClipboardSyncEnabled
        )
    }

    var screenshotDirectoryURL: URL { expandedURL(screenshotDirectory) }
    var recordingDirectoryURL: URL { expandedURL(recordingDirectory) }
    var downloadDirectoryURL: URL { expandedURL(downloadDirectory) }

    func ensureDirectoriesExist() {
        for url in [screenshotDirectoryURL, recordingDirectoryURL, downloadDirectoryURL] {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }

    func resetToDefaults() {
        isLoading = true
        autoReconnectEnabled = true
        reconnectBaseDelaySeconds = 20
        reconnectMaxDelaySeconds = 300
        reconnectOnNetworkChange = true
        refreshIntervalSeconds = 5
        historyIntervalSeconds = 30
        historyRetentionDays = 7
        showProcessList = true
        systemNotificationsEnabled = false
        lowBatteryAlertsEnabled = true
        lowBatteryThreshold = 20
        chargingNotificationsEnabled = true
        notificationInspectionEnabled = false
        showNotificationContent = false
        scrcpyMaxSize = 1024
        scrcpyBitRateMbps = 8
        scrcpyAlwaysOnTop = false
        scrcpyStayAwake = true
        scrcpyTurnScreenOff = false
        scrcpyClipboardSyncEnabled = false
        recordingBitRateMbps = 8
        recordingMaxSize = 0
        adbPathOverride = ""
        scrcpyPathOverride = ""
        screenshotDirectory = "~/Pictures/Galaxy Control"
        recordingDirectory = "~/Movies/Galaxy Control"
        downloadDirectory = "~/Downloads/Galaxy Control"
        isLoading = false
        persist()
    }

    private func expandedURL(_ path: String) -> URL {
        URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
    }

    private func load() {
        guard let data = defaults.data(forKey: Self.storageKey),
              let payload = try? JSONDecoder().decode(Payload.self, from: data) else { return }

        isLoading = true
        autoReconnectEnabled = payload.autoReconnectEnabled
        reconnectBaseDelaySeconds = max(5, payload.reconnectBaseDelaySeconds)
        reconnectMaxDelaySeconds = max(30, payload.reconnectMaxDelaySeconds)
        reconnectOnNetworkChange = payload.reconnectOnNetworkChange
        refreshIntervalSeconds = max(1, payload.refreshIntervalSeconds)
        historyIntervalSeconds = max(10, payload.historyIntervalSeconds)
        historyRetentionDays = max(1, payload.historyRetentionDays)
        showProcessList = payload.showProcessList
        systemNotificationsEnabled = payload.systemNotificationsEnabled
        lowBatteryAlertsEnabled = payload.lowBatteryAlertsEnabled
        lowBatteryThreshold = min(50, max(5, payload.lowBatteryThreshold))
        chargingNotificationsEnabled = payload.chargingNotificationsEnabled
        notificationInspectionEnabled = payload.notificationInspectionEnabled
        showNotificationContent = payload.showNotificationContent
        scrcpyMaxSize = max(0, payload.scrcpyMaxSize)
        scrcpyBitRateMbps = min(50, max(1, payload.scrcpyBitRateMbps))
        scrcpyAlwaysOnTop = payload.scrcpyAlwaysOnTop
        scrcpyStayAwake = payload.scrcpyStayAwake
        scrcpyTurnScreenOff = payload.scrcpyTurnScreenOff
        scrcpyClipboardSyncEnabled = payload.scrcpyClipboardSyncEnabled
        recordingBitRateMbps = min(50, max(1, payload.recordingBitRateMbps))
        recordingMaxSize = max(0, payload.recordingMaxSize)
        adbPathOverride = payload.adbPathOverride
        scrcpyPathOverride = payload.scrcpyPathOverride
        screenshotDirectory = payload.screenshotDirectory
        recordingDirectory = payload.recordingDirectory
        downloadDirectory = payload.downloadDirectory
        isLoading = false
    }

    private func persist() {
        guard !isLoading else { return }
        let payload = Payload(
            autoReconnectEnabled: autoReconnectEnabled,
            reconnectBaseDelaySeconds: reconnectBaseDelaySeconds,
            reconnectMaxDelaySeconds: reconnectMaxDelaySeconds,
            reconnectOnNetworkChange: reconnectOnNetworkChange,
            refreshIntervalSeconds: refreshIntervalSeconds,
            historyIntervalSeconds: historyIntervalSeconds,
            historyRetentionDays: historyRetentionDays,
            showProcessList: showProcessList,
            systemNotificationsEnabled: systemNotificationsEnabled,
            lowBatteryAlertsEnabled: lowBatteryAlertsEnabled,
            lowBatteryThreshold: lowBatteryThreshold,
            chargingNotificationsEnabled: chargingNotificationsEnabled,
            notificationInspectionEnabled: notificationInspectionEnabled,
            showNotificationContent: showNotificationContent,
            scrcpyMaxSize: scrcpyMaxSize,
            scrcpyBitRateMbps: scrcpyBitRateMbps,
            scrcpyAlwaysOnTop: scrcpyAlwaysOnTop,
            scrcpyStayAwake: scrcpyStayAwake,
            scrcpyTurnScreenOff: scrcpyTurnScreenOff,
            scrcpyClipboardSyncEnabled: scrcpyClipboardSyncEnabled,
            recordingBitRateMbps: recordingBitRateMbps,
            recordingMaxSize: recordingMaxSize,
            adbPathOverride: adbPathOverride,
            scrcpyPathOverride: scrcpyPathOverride,
            screenshotDirectory: screenshotDirectory,
            recordingDirectory: recordingDirectory,
            downloadDirectory: downloadDirectory
        )
        if let data = try? JSONEncoder().encode(payload) {
            defaults.set(data, forKey: Self.storageKey)
        }
        onChange?()
    }

    private struct Payload: Codable {
        var autoReconnectEnabled: Bool
        var reconnectBaseDelaySeconds: Double
        var reconnectMaxDelaySeconds: Double
        var reconnectOnNetworkChange: Bool
        var refreshIntervalSeconds: Double
        var historyIntervalSeconds: Double
        var historyRetentionDays: Int
        var showProcessList: Bool
        var systemNotificationsEnabled: Bool
        var lowBatteryAlertsEnabled: Bool
        var lowBatteryThreshold: Int
        var chargingNotificationsEnabled: Bool
        var notificationInspectionEnabled: Bool
        var showNotificationContent: Bool
        var scrcpyMaxSize: Int
        var scrcpyBitRateMbps: Int
        var scrcpyAlwaysOnTop: Bool
        var scrcpyStayAwake: Bool
        var scrcpyTurnScreenOff: Bool
        var scrcpyClipboardSyncEnabled: Bool
        var recordingBitRateMbps: Int
        var recordingMaxSize: Int
        var adbPathOverride: String
        var scrcpyPathOverride: String
        var screenshotDirectory: String
        var recordingDirectory: String
        var downloadDirectory: String
    }
}
