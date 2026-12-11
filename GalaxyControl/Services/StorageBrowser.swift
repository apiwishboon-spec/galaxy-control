import Foundation
import Observation
import GalaxyControlCore

@Observable
@MainActor
final class StorageBrowser {
    static let rootPath = "/sdcard"

    var currentPath = rootPath
    var entries: [RemoteFileEntry] = []
    var isLoading = false
    var error: String?
    var selectedID: RemoteFileEntry.ID?

    @ObservationIgnored private var adb: AdbClient?
    @ObservationIgnored private var serial: String?
    @ObservationIgnored private var loadTask: Task<Void, Never>?

    var canGoUp: Bool {
        currentPath != Self.rootPath && currentPath != "/"
    }

    var breadcrumbs: [(title: String, path: String)] {
        var result: [(title: String, path: String)] = [("Internal storage", Self.rootPath)]
        guard currentPath.hasPrefix(Self.rootPath), currentPath != Self.rootPath else {
            return result
        }
        let relative = currentPath.dropFirst(Self.rootPath.count)
        var path = Self.rootPath
        for component in relative.split(separator: "/") where !component.isEmpty {
            path += "/\(component)"
            result.append((String(component), path))
        }
        return result
    }

    func configure(adb: AdbClient?, serial: String?) {
        self.adb = adb
        self.serial = serial
        loadTask?.cancel()
        entries = []
        error = nil
        selectedID = nil
        currentPath = Self.rootPath
    }

    func loadInitial() {
        guard entries.isEmpty, error == nil else { return }
        Task { await load(path: currentPath) }
    }

    func reload() {
        Task { await load(path: currentPath) }
    }

    func open(_ entry: RemoteFileEntry) {
        guard entry.isDirectory else { return }
        Task { await load(path: entry.path) }
    }

    func goUp() {
        guard canGoUp else { return }
        let parent = (currentPath as NSString).deletingLastPathComponent
        let target = parent.isEmpty ? Self.rootPath : parent
        Task { await load(path: target) }
    }

    func navigate(to path: String) {
        Task { await load(path: path) }
    }

    func load(path: String) async {
        guard let adb, let serial else {
            error = "Connect a device to browse its storage."
            return
        }
        loadTask?.cancel()
        isLoading = true
        error = nil
        selectedID = nil

        do {
            let result = try await adb.listDirectory(serial: serial, path: path)
            guard !Task.isCancelled else { return }
            entries = result
            currentPath = path
            isLoading = false
        } catch {
            guard !Task.isCancelled else { return }
            if !entries.isEmpty && path != currentPath {
                // Keep showing the last valid folder if navigation failed.
            }
            self.error = error.localizedDescription
            isLoading = false
        }
    }
}
