import Foundation
import SwiftUI

enum QuickAction: String, CaseIterable, Identifiable, Hashable {
    case openScreenControl
    case takeScreenshot
    case startRecording
    case stopRecording
    case refreshDevice
    case reconnectDevice
    case wakeDevice
    case sleepDevice
    case home
    case back
    case recentApps
    case transferFile
    case sendClipboard
    case openStorage
    case openLogs

    var id: String { rawValue }

    var title: String {
        switch self {
        case .openScreenControl: "Open Screen Control"
        case .takeScreenshot: "Take Screenshot"
        case .startRecording: "Start Recording"
        case .stopRecording: "Stop Recording"
        case .refreshDevice: "Refresh Device"
        case .reconnectDevice: "Reconnect Device"
        case .wakeDevice: "Wake Screen"
        case .sleepDevice: "Turn Screen Off"
        case .home: "Go Home"
        case .back: "Back"
        case .recentApps: "Recent Apps"
        case .transferFile: "Transfer a File"
        case .sendClipboard: "Send Clipboard Text"
        case .openStorage: "Open Storage"
        case .openLogs: "Open Diagnostic Logs"
        }
    }

    var systemImage: String {
        switch self {
        case .openScreenControl: "rectangle.on.rectangle"
        case .takeScreenshot: "camera"
        case .startRecording: "record.circle"
        case .stopRecording: "stop.circle"
        case .refreshDevice: "arrow.clockwise"
        case .reconnectDevice: "cable.connector"
        case .wakeDevice: "sun.max"
        case .sleepDevice: "moon"
        case .home: "house"
        case .back: "arrow.uturn.backward"
        case .recentApps: "square.on.square"
        case .transferFile: "arrow.up.doc"
        case .sendClipboard: "doc.on.clipboard"
        case .openStorage: "internaldrive"
        case .openLogs: "text.alignleft"
        }
    }

    var requiresDevice: Bool {
        switch self {
        case .openLogs, .openStorage:
            false
        default:
            true
        }
    }
}

enum QuickActionState: Equatable {
    case idle
    case running
    case success(String)
    case failure(String)

    var isRunning: Bool {
        if case .running = self { return true }
        return false
    }
}

struct AppNotice: Identifiable, Equatable {
    enum Kind: Equatable {
        case success
        case error
        case info
    }

    let id = UUID()
    let kind: Kind
    let title: String
    let message: String
    var isSystemNotificationHint: Bool = false

    var symbolName: String {
        switch kind {
        case .success: "checkmark.circle.fill"
        case .error: "exclamationmark.triangle.fill"
        case .info: "info.circle.fill"
        }
    }

    var tint: Color {
        switch kind {
        case .success: .green
        case .error: .red
        case .info: .accentColor
        }
    }
}

enum PairingState: Equatable {
    case idle
    case pairing
    case success(String)
    case failure(String)

    var isBusy: Bool {
        if case .pairing = self { return true }
        return false
    }
}

struct ScreenshotResult: Identifiable {
    let id = UUID()
    let url: URL
    let deviceName: String
}

struct ClipboardReadResult: Identifiable {
    let id = UUID()
    let text: String
}
