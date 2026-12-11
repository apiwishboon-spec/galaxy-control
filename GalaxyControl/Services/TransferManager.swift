import Foundation
import Observation
import AppKit
import GalaxyControlCore

struct TransferItem: Identifiable, Equatable {
    enum State: Equatable {
        case queued
        case running
        case completed
        case failed(String)

        var label: String {
            switch self {
            case .queued: "Queued"
            case .running: "Transferring"
            case .completed: "Completed"
            case .failed: "Failed"
            }
        }
    }

    let id = UUID()
    let direction: TransferDirection
    let serial: String
    let fileName: String
    let localPath: String
    let remotePath: String
    var state: State = .queued
    var progress: Double?
    var byteCount: Int64 = 0
    var startedAt: Date = Date()
    var completedAt: Date?
    var error: String?

    var localURL: URL { URL(fileURLWithPath: localPath) }
    var isActive: Bool {
        switch state {
        case .queued, .running: true
        default: false
        }
    }
}

@Observable
@MainActor
final class TransferManager {
    var items: [TransferItem] = []
    var history: [TransferRecord] = []
    var lastError: String?
    var isConfigured = false

    @ObservationIgnored private var adb: AdbClient?
    @ObservationIgnored private var historyStore: HistoryStore?
    @ObservationIgnored var onEvent: ((ActivityEvent) -> Void)?
    @ObservationIgnored var onCompleted: ((TransferItem) -> Void)?

    var activeItems: [TransferItem] {
        items.filter(\.isActive)
    }

    var hasActiveTransfers: Bool {
        items.contains(where: \.isActive)
    }

    func configure(adb: AdbClient?, history: HistoryStore?) {
        self.adb = adb
        self.historyStore = history
        isConfigured = adb != nil
        if history != nil {
            Task { await loadHistory() }
        }
    }

    func loadHistory() async {
        guard let historyStore else { return }
        history = (try? await historyStore.transfers(limit: 300)) ?? []
    }

    func download(
        remotePath: String,
        serial: String,
        destinationDirectory: URL
    ) {
        guard let adb else {
            lastError = "ADB is not available."
            return
        }
        let fileName = URL(fileURLWithPath: remotePath).lastPathComponent
        guard !fileName.isEmpty else {
            lastError = "The selected item has no file name."
            return
        }

        try? FileManager.default.createDirectory(at: destinationDirectory, withIntermediateDirectories: true)
        let localURL = FileNaming.uniqueURL(folder: destinationDirectory, fileName: fileName)
        let item = TransferItem(
            direction: .download,
            serial: serial,
            fileName: fileName,
            localPath: localURL.path,
            remotePath: remotePath
        )
        items.insert(item, at: 0)

        Task {
            await runDownload(itemID: item.id, adb: adb, localURL: localURL)
        }
    }

    func upload(localURL: URL, serial: String, remoteDirectory: String) {
        guard let adb else {
            lastError = "ADB is not available."
            return
        }
        let directory = remoteDirectory.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !directory.isEmpty else {
            lastError = "Choose a destination folder on the device."
            return
        }

        let remotePath = directory.hasSuffix("/")
            ? directory + localURL.lastPathComponent
            : directory + "/" + localURL.lastPathComponent

        let item = TransferItem(
            direction: .upload,
            serial: serial,
            fileName: localURL.lastPathComponent,
            localPath: localURL.path,
            remotePath: remotePath
        )
        items.insert(item, at: 0)

        Task {
            await runUpload(itemID: item.id, adb: adb, localURL: localURL)
        }
    }

    func clearCompleted() {
        items.removeAll { !$0.isActive }
    }

    func clearError() {
        lastError = nil
    }

    func reveal(item: TransferItem) {
        guard FileManager.default.fileExists(atPath: item.localURL.path) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([item.localURL])
    }

    private func runDownload(itemID: UUID, adb: AdbClient, localURL: URL) async {
        setState(itemID, .running)
        do {
            let bytes = try await adb.pull(
                serial: itemSerial(itemID),
                remotePath: itemRemotePath(itemID),
                localURL: localURL,
                progress: { [weak self] percent in
                    Task { @MainActor [weak self] in
                        self?.setProgress(itemID, percent)
                    }
                }
            )
            complete(itemID, byteCount: bytes, success: true, message: nil)
        } catch {
            complete(itemID, byteCount: 0, success: false, message: error.localizedDescription)
        }
    }

    private func runUpload(itemID: UUID, adb: AdbClient, localURL: URL) async {
        setState(itemID, .running)
        do {
            let bytes = try await adb.push(
                serial: itemSerial(itemID),
                localURL: localURL,
                remotePath: itemRemotePath(itemID),
                progress: { [weak self] percent in
                    Task { @MainActor [weak self] in
                        self?.setProgress(itemID, percent)
                    }
                }
            )
            complete(itemID, byteCount: bytes, success: true, message: nil)
        } catch {
            complete(itemID, byteCount: 0, success: false, message: error.localizedDescription)
        }
    }

    private func itemSerial(_ id: UUID) -> String {
        items.first(where: { $0.id == id })?.serial ?? ""
    }

    private func itemRemotePath(_ id: UUID) -> String {
        items.first(where: { $0.id == id })?.remotePath ?? ""
    }

    private func setState(_ id: UUID, _ state: TransferItem.State) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].state = state
        if case .running = state {
            items[index].startedAt = Date()
        }
    }

    private func setProgress(_ id: UUID, _ percent: Int?) {
        guard let index = items.firstIndex(where: { $0.id == id }),
              let percent else { return }
        items[index].progress = min(1, max(0, Double(percent) / 100.0))
    }

    private func complete(_ id: UUID, byteCount: Int64, success: Bool, message: String?) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].completedAt = Date()
        items[index].byteCount = byteCount
        items[index].progress = success ? 1 : items[index].progress
        items[index].state = success ? .completed : .failed(message ?? "Transfer failed")
        items[index].error = success ? nil : message
        let item = items[index]

        let record = TransferRecord(
            timestamp: Date(),
            deviceSerial: item.serial,
            direction: item.direction,
            localPath: item.localPath,
            remotePath: item.remotePath,
            byteCount: byteCount,
            success: success,
            message: message
        )

        history.insert(record, at: 0)
        let store = historyStore
        Task { try? await store?.insertTransfer(record) }

        if success {
            onCompleted?(item)
        }

        onEvent?(
            ActivityEvent(
                deviceSerial: item.serial,
                kind: .transfer,
                title: success
                    ? "\(item.direction.label) complete: \(item.fileName)"
                    : "\(item.direction.label) failed: \(item.fileName)",
                message: success
                    ? "\(item.remotePath) → \(item.localPath)"
                    : (message ?? "The transfer did not finish."),
                success: success
            )
        )
    }
}
