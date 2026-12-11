import Foundation
import Observation
import SwiftUI
import AppKit
import WidgetKit
import Network
import GalaxyControlCore

@Observable
@MainActor
final class AppModel {
    let settings = AppSettings()
    let scrcpy = ScrcpyController()
    let recordings = ScreenRecordingController()
    let transfers = TransferManager()
    let storage = StorageBrowser()
    let notifier = SystemNotifier()
    let logger = DiagnosticLogger()

    // Navigation
    var selectedSection: SidebarSection = .overview
    var showPairingSheet = false
    var showQuickActions = false

    // Devices
    var devices: [DeviceSummary] = []
    var selectedSerial: String?
    var details: DeviceDetails?
    var battery: BatterySnapshot?
    var performance: PerformanceSnapshot?
    var storageSnapshot: StorageSnapshot?
    var processes: [RemoteProcess] = []
    var mdnsServices: [MDNSService] = []
    var trustedDevices: [TrustedDevice] = []

    // Tools
    var adb: AdbClient?
    var adbPath: String?
    var adbVersion: String?
    var adbStatus: ToolStatus = .checking
    var scrcpyPath: String?
    var adbExecutablePath: String?

    // History & state
    var events: [ActivityEvent] = []
    var samples: [TelemetryPoint] = []
    var lastUpdated: Date?
    var lastConnectionDate: Date?
    var lastKnownSummary: DeviceSummary?
    var databaseSizeBytes: Int64 = 0
    var diagnosticsTail: [String] = []

    // Loading / errors
    var isRefreshing = false
    var isLoadingDetails = false
    var isLoadingProcesses = false
    var isLoadingNotifications = false
    var isDiscovering = false
    var isConnecting = false
    var connectionError: String?
    var mdnsError: String?
    var notificationsError: String?
    var notificationsLoaded = false
    var widgetError: String?
    var notice: AppNotice?
    var isSleeping = false

    // Feature state
    var androidNotifications: [AndroidNotification] = []
    var pairingState: PairingState = .idle
    var qrPairing = QRPairingSession()
    var quickActionStates: [QuickAction: QuickActionState] = [:]
    var clipboardReadResult: ClipboardReadResult?
    var lastScreenshotURL: URL?

    // Internals shared across extensions
    @ObservationIgnored var qrPairingTask: Task<Void, Never>?

    // Internals shared across extensions
    @ObservationIgnored var historyStore: HistoryStore?
    @ObservationIgnored var configuredAdbOverride: String?
    @ObservationIgnored var configuredScrcpyOverride: String?
    @ObservationIgnored var activeRefreshInterval: Double = 0
    @ObservationIgnored var lastDetailsFetch: Date?
    @ObservationIgnored var lastStorageFetch: Date?
    @ObservationIgnored var lastHistoryPersist: Date?
    @ObservationIgnored var lastWidgetWrite: Date?
    @ObservationIgnored var lastProcessFetch: Date?
    @ObservationIgnored var lowBatteryAlertSent = false
    @ObservationIgnored var lastChargingState: Bool?
    @ObservationIgnored var reconnectBackoff: [UUID: Int] = [:]
    @ObservationIgnored var nextReconnectAttempt: [UUID: Date] = [:]
    @ObservationIgnored var reconnectServicesCache: (date: Date, services: [MDNSService])?
    @ObservationIgnored var pollTask: Task<Void, Never>?
    @ObservationIgnored var autoReconnectTask: Task<Void, Never>?
    @ObservationIgnored var telemetryInFlight = false
    @ObservationIgnored var isUpdatingNotificationSetting = false
    @ObservationIgnored var sleepObservers: [NSObjectProtocol] = []
    @ObservationIgnored var networkMonitor: NWPathMonitor?
    @ObservationIgnored var lastNetworkSatisfied: Bool?
    @ObservationIgnored var noticeTask: Task<Void, Never>?

    init() {
        trustedDevices = TrustedDeviceStore.load()
        transfers.onEvent = { [weak self] event in
            self?.addEvent(event)
        }
        transfers.onCompleted = { [weak self] item in
            guard let self else { return }
            self.showNotice(
                kind: .success,
                title: "\(item.direction.label) complete",
                message: item.fileName
            )
        }
        recordings.onAutoFinish = { [weak self] in
            guard let self, let adb = self.adb, let serial = self.selectedSerial else { return }
            Task {
                do {
                    if let url = try await self.recordings.stop(
                        adb: adb,
                        serial: serial,
                        settings: self.settings
                    ) {
                        self.addEvent(
                            kind: .recording,
                            title: "Recording saved",
                            message: url.path,
                            serial: serial
                        )
                        self.lastScreenshotURL = url
                        self.showNotice(
                            kind: .success,
                            title: "Recording saved",
                            message: url.lastPathComponent
                        )
                    }
                } catch {
                    self.handleUserError(error, operation: "Save recording")
                }
            }
        }
        Task {
            await bootstrap()
        }
    }

    deinit {
        pollTask?.cancel()
        autoReconnectTask?.cancel()
        networkMonitor?.cancel()
        for observer in sleepObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    // MARK: - Derived state

    var activeDevice: DeviceSummary? {
        guard let selectedSerial else { return nil }
        if let current = devices.first(where: { $0.serial == selectedSerial }) {
            return current
        }
        if lastKnownSummary?.serial == selectedSerial {
            return lastKnownSummary
        }
        return nil
    }

    var isConnected: Bool {
        guard let selectedSerial else { return false }
        return devices.contains { $0.serial == selectedSerial && $0.state.isUsable }
    }

    var activeDeviceName: String {
        if let model = details?.model, !model.isEmpty { return model }
        if let lastKnownSummary, lastKnownSummary.serial == selectedSerial {
            return lastKnownSummary.displayName
        }
        if let device = activeDevice { return device.displayName }
        return "No device"
    }

    var activeConnectionLabel: String {
        guard isConnected, let device = activeDevice else { return selectedSerial == nil ? "Not connected" : "Offline" }
        return device.connection.label
    }

    var deviceStateLabel: String {
        guard let device = activeDevice else { return "Not connected" }
        if isConnected { return "Connected" }
        return device.state.label
    }

    var hasUnauthorizedDevice: Bool {
        devices.contains { $0.state == .unauthorized }
    }

    var unauthorizedDeviceNames: [String] {
        devices.filter { $0.state == .unauthorized }.map(\.displayName)
    }

    var activeTrustedDevice: TrustedDevice? {
        guard let selectedSerial else { return nil }
        return trustedDevices.first { trusted in
            trusted.lastSerial == selectedSerial
                || (trusted.hardwareSerial.map { selectedSerial.contains($0) } ?? false)
                || (trusted.hardwareSerial != nil && details?.serialNumber == trusted.hardwareSerial)
        }
    }

    var isActiveDeviceRemembered: Bool {
        activeTrustedDevice != nil
    }

    var devicesWord: String {
        devices.count == 1 ? "device" : "devices"
    }

    var isRecordingActive: Bool {
        recordings.isRecording
    }

    var isMirroringActive: Bool {
        scrcpy.isRunning
    }

    var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    var buildNumber: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }

    var adbSetupInstruction: String {
        "Install the Android platform tools with\nbrew install android-platform-tools\n\nThen connect the phone with USB debugging enabled."
    }

    var scrcpySetupInstruction: String {
        "Install scrcpy with\nbrew install scrcpy\n\nOr choose a custom path in Settings."
    }

    // MARK: - Bootstrap

    func bootstrap() async {
        settings.ensureDirectoriesExist()
        settings.onChange = { [weak self] in
            self?.settingsDidChange()
        }
        await openHistoryStore()
        configureScrcpy()
        await configureAdb()
        await notifier.refreshAuthorizationStatus()
        if settings.systemNotificationsEnabled && !notifier.isAuthorized {
            _ = await notifier.requestAuthorization()
        }
        startSleepWakeObservers()
        startNetworkMonitor()
        startPolling()
        startAutoReconnectLoop()
        await refreshAll(userInitiated: false)
        await refreshDiagnosticsTail()
        addEvent(
            kind: .system,
            title: "Galaxy Control started",
            message: "ADB: \(adbPath.map { ExecutableLocator.homeRelativePath($0) } ?? "not found")"
        )
        log(.info, "Application started. adb=\(adbPath ?? "missing"), scrcpy=\(scrcpyPath ?? "missing")")
    }

    func openHistoryStore() async {
        do {
            let store = try HistoryStore(url: HistoryStore.defaultURL())
            historyStore = store
            events = try await store.events(limit: 400)
            await transfers.loadHistory()
            try await store.prune(olderThanDays: settings.historyRetentionDays)
            databaseSizeBytes = await store.databaseSizeBytes()
        } catch {
            historyStore = nil
            log(.error, "History database unavailable: \(error.localizedDescription)")
            showNotice(
                kind: .error,
                title: "History unavailable",
                message: error.localizedDescription
            )
        }
    }

    func configureAdb() async {
        configuredAdbOverride = settings.adbPathOverride
        guard let path = ExecutableLocator.locate("adb", overridePath: settings.adbPathOverride) else {
            adb = nil
            adbPath = nil
            adbExecutablePath = nil
            adbVersion = nil
            adbStatus = .missing("adb not found")
            scrcpy.adbPath = nil
            transfers.configure(adb: nil, history: historyStore)
            log(.warning, "adb executable was not found")
            return
        }

        adbPath = path
        adbExecutablePath = path
        scrcpy.adbPath = path
        let client = AdbClient(executable: path)
        do {
            let version = try await client.version()
            let firstLine = version.components(separatedBy: .newlines).first ?? version
            adbVersion = firstLine.trimmingCharacters(in: .whitespacesAndNewlines)
            adbStatus = .ready(adbVersion ?? "Ready")
            adb = client
            transfers.configure(adb: client, history: historyStore)
            log(.info, "Using adb at \(path): \(adbVersion ?? "")")
        } catch {
            adb = client
            adbStatus = .error(error.localizedDescription)
            adbVersion = nil
            transfers.configure(adb: client, history: historyStore)
            log(.error, "adb version check failed: \(error.localizedDescription)")
        }
    }

    func configureScrcpy() {
        configuredScrcpyOverride = settings.scrcpyPathOverride
        let path = ExecutableLocator.locate("scrcpy", overridePath: settings.scrcpyPathOverride)
        scrcpyPath = path
        scrcpy.configure(executable: path)
        if path != nil {
            Task { await scrcpy.detectVersion() }
        }
        log(path == nil ? .warning : .info, "scrcpy path: \(path ?? "not found")")
    }

    func settingsDidChange() {
        if settings.adbPathOverride != configuredAdbOverride {
            Task {
                await configureAdb()
                await refreshAll(userInitiated: true)
            }
        }
        if settings.scrcpyPathOverride != configuredScrcpyOverride {
            configureScrcpy()
        }
        if settings.refreshIntervalSeconds != activeRefreshInterval {
            startPolling()
        }
        if !settings.notificationInspectionEnabled {
            androidNotifications = []
            notificationsLoaded = false
            notificationsError = nil
        }
        let retention = settings.historyRetentionDays
        if retention > 0 {
            Task {
                try? await historyStore?.prune(olderThanDays: retention)
                databaseSizeBytes = await historyStore?.databaseSizeBytes() ?? databaseSizeBytes
            }
        }
    }

    // MARK: - Polling

    func startPolling() {
        pollTask?.cancel()
        activeRefreshInterval = max(1, settings.refreshIntervalSeconds)
        pollTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                if !self.isSleeping && self.adb != nil {
                    await self.refreshAll(userInitiated: false)
                }
                let interval = max(1, self.settings.refreshIntervalSeconds)
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
            }
        }
    }

    func refreshAll(userInitiated: Bool) async {
        if isRefreshing && userInitiated { return }
        if userInitiated { isRefreshing = true }
        defer { if userInitiated { isRefreshing = false } }

        await refreshDevices(userInitiated: userInitiated)

        if userInitiated {
            await refreshMdns()
            await loadDetails(force: true)
            await refreshTelemetry(force: true)
            if settings.showProcessList {
                await loadProcesses(force: true)
            }
            publishWidgetSnapshot(force: true)
            if connectionError == nil {
                showNotice(kind: .info, title: "Device refreshed", message: "Device information is up to date.")
            }
        } else {
            await refreshTelemetry(force: false)
        }
    }

    func refreshDevices(userInitiated: Bool) async {
        guard let adb else {
            adbStatus = .missing("adb not found")
            return
        }

        let previousDevices = devices
        do {
            let latest = try await adb.listDevices()
            devices = latest

            let previousStates = Dictionary(uniqueKeysWithValues: previousDevices.map { ($0.serial, $0.state) })
            let currentSerials = Set(latest.map(\.serial))

            for device in latest where device.state.isUsable {
                if previousStates[device.serial]?.isUsable != true {
                    handleDeviceConnected(device)
                }
            }

            for old in previousDevices {
                if old.state.isUsable && !currentSerials.contains(old.serial) {
                    handleDeviceDisconnected(old)
                } else if old.state.isUsable,
                          latest.first(where: { $0.serial == old.serial })?.state.isUsable == false {
                    handleDeviceDisconnected(old)
                }
            }

            if selectedSerial == nil, let first = latest.first(where: { $0.state.isUsable }) {
                select(serial: first.serial)
            } else if selectedSerial == nil, let first = latest.first {
                selectedSerial = first.serial
                prepareSelection(load: false)
            }

            if let device = latest.first(where: { $0.serial == selectedSerial }), device.state.isUsable {
                lastKnownSummary = device
                connectionError = nil
            } else if selectedSerial != nil {
                connectionError = devices.isEmpty ? nil : "The selected device is not available."
            }

            if case .missing = adbStatus { adbStatus = .ready(adbVersion ?? "Ready") }
            if case .error = adbStatus { adbStatus = .ready(adbVersion ?? "Ready") }
        } catch {
            adbStatus = .error(error.localizedDescription)
            connectionError = error.localizedDescription
            if userInitiated {
                handleUserError(error, operation: "List devices")
            } else {
                log(.warning, "Device refresh failed: \(error.localizedDescription)")
            }
        }
    }

    private func handleDeviceConnected(_ device: DeviceSummary) {
        lastKnownSummary = device
        lastConnectionDate = Date()
        addEvent(
            kind: .connection,
            title: "Connected: \(device.displayName)",
            message: "\(device.connection.label) connection · \(device.serial)",
            serial: device.serial
        )
        log(.info, "Device connected: \(device.serial) over \(device.connection.rawValue)")
        publishWidgetSnapshot(force: true)
    }

    private func handleDeviceDisconnected(_ device: DeviceSummary) {
        addEvent(
            kind: .connection,
            title: "Disconnected: \(device.displayName)",
            message: "The device is no longer available over \(device.connection.label).",
            success: false,
            serial: device.serial
        )
        if device.serial == selectedSerial {
            connectionError = "\(device.displayName) disconnected."
        }
        log(.warning, "Device disconnected: \(device.serial)")
        publishWidgetSnapshot(force: true)
        scheduleReconnectIfNeeded()
    }

    // MARK: - Selection

    func select(serial: String) {
        guard selectedSerial != serial else { return }
        selectedSerial = serial
        prepareSelection(load: true)
    }

    func prepareSelection(load: Bool) {
        details = nil
        battery = nil
        performance = nil
        storageSnapshot = nil
        processes = []
        androidNotifications = []
        notificationsLoaded = false
        notificationsError = nil
        connectionError = nil
        samples = []
        lastDetailsFetch = nil
        lastStorageFetch = nil
        lastProcessFetch = nil
        lowBatteryAlertSent = false
        lastChargingState = nil
        clipboardReadResult = nil
        storage.configure(adb: adb, serial: selectedSerial)

        if let selectedSerial, let summary = devices.first(where: { $0.serial == selectedSerial }) {
            lastKnownSummary = summary
        }

        guard load else { return }
        Task {
            await loadSamples()
            await loadDetails(force: true)
            await refreshTelemetry(force: true)
            await storage.load(path: StorageBrowser.rootPath)
            publishWidgetSnapshot(force: true)
        }
    }

    func loadSamples() async {
        guard let selectedSerial, let historyStore else { return }
        let since = Date().addingTimeInterval(-6 * 3_600)
        samples = (try? await historyStore.telemetry(serial: selectedSerial, since: since, limit: 2_000)) ?? []
    }

    // MARK: - Telemetry

    func refreshTelemetry(force: Bool) async {
        guard !telemetryInFlight else { return }
        guard let adb, let serial = selectedSerial else { return }
        guard devices.first(where: { $0.serial == serial })?.state.isUsable == true else { return }

        telemetryInFlight = true
        defer { telemetryInFlight = false }

        if force || details == nil || (lastDetailsFetch.map { Date().timeIntervalSince($0) > 300 } ?? true) {
            await loadDetails(force: force)
        }

        let newBattery = try? await adb.battery(serial: serial)
        let newPerformance = try? await adb.performance(serial: serial)

        if let newBattery {
            battery = newBattery
            processBatteryState(newBattery)
        }
        if let newPerformance {
            performance = newPerformance
        }

        let needsStorage = force
            || storageSnapshot == nil
            || (lastStorageFetch.map { Date().timeIntervalSince($0) > 60 } ?? true)
        if needsStorage {
            if let newStorage = try? await adb.storage(serial: serial) {
                storageSnapshot = newStorage
                lastStorageFetch = Date()
            }
        }

        if newBattery != nil || newPerformance != nil {
            lastUpdated = Date()
            connectionError = nil
            let point = TelemetryPoint(
                timestamp: Date(),
                batteryLevel: battery?.percentage,
                isCharging: battery?.status.isCharging,
                cpuPercent: performance?.cpuPercent,
                memoryUsedBytes: performance?.memory.usedBytes,
                memoryTotalBytes: performance?.memory.totalBytes,
                storageUsedBytes: storageSnapshot?.primaryVolume?.usedBytes,
                storageTotalBytes: storageSnapshot?.primaryVolume?.totalBytes
            )
            appendSample(point)
            persistSampleThrottled(point, serial: serial)
            publishWidgetSnapshot(force: false)
        } else {
            log(.warning, "Telemetry unavailable for \(serial)")
        }

        if selectedSection == .performance && settings.showProcessList {
            let due = lastProcessFetch.map { Date().timeIntervalSince($0) > 8 } ?? true
            if due {
                await loadProcesses(force: false)
            }
        }
    }

    private func appendSample(_ point: TelemetryPoint) {
        samples.append(point)
        if samples.count > 3_000 {
            samples.removeFirst(samples.count - 3_000)
        }
    }

    private func persistSampleThrottled(_ point: TelemetryPoint, serial: String) {
        let due = lastHistoryPersist.map {
            Date().timeIntervalSince($0) >= max(10, settings.historyIntervalSeconds)
        } ?? true
        guard due else { return }
        lastHistoryPersist = Date()
        let store = historyStore
        Task {
            try? await store?.insertTelemetry(point, serial: serial)
        }
    }

    func processBatteryState(_ battery: BatterySnapshot) {
        let charging = battery.status.isCharging

        if let previous = lastChargingState, previous != charging {
            addEvent(
                kind: .battery,
                title: charging ? "Charging started" : "Charging stopped",
                message: "Battery at \(battery.percentage)% · \(battery.powerSource.label)",
                serial: selectedSerial
            )
            if settings.systemNotificationsEnabled && settings.chargingNotificationsEnabled {
                notifier.post(
                    identifier: "charging",
                    title: charging ? "\(activeDeviceName) is charging" : "\(activeDeviceName) is on battery",
                    body: "Battery at \(battery.percentage)%."
                )
            }
        }
        lastChargingState = charging

        if charging {
            lowBatteryAlertSent = false
            return
        }

        let threshold = settings.lowBatteryThreshold
        if battery.percentage <= threshold {
            if !lowBatteryAlertSent {
                lowBatteryAlertSent = true
                addEvent(
                    kind: .battery,
                    title: "Battery low: \(battery.percentage)%",
                    message: "The configured low-battery threshold is \(threshold)%.",
                    success: true,
                    serial: selectedSerial
                )
                if settings.systemNotificationsEnabled && settings.lowBatteryAlertsEnabled {
                    notifier.post(
                        identifier: "low-battery",
                        title: "\(activeDeviceName) battery is low",
                        body: "\(battery.percentage)% remaining. Connect a charger when convenient."
                    )
                }
            }
        } else if battery.percentage > threshold + 5 {
            lowBatteryAlertSent = false
        }
    }

    func loadDetails(force: Bool) async {
        guard let adb, let serial = selectedSerial else { return }
        guard devices.first(where: { $0.serial == serial })?.state.isUsable == true else { return }
        guard !isLoadingDetails else { return }

        isLoadingDetails = true
        defer { isLoadingDetails = false }

        do {
            let newDetails = try await adb.deviceDetails(serial: serial)
            details = newDetails
            lastDetailsFetch = Date()
            synchronizeTrustedDevice(with: newDetails, serial: serial)
            publishWidgetSnapshot(force: false)
        } catch {
            if force {
                connectionError = error.localizedDescription
            }
            log(.warning, "Could not load device details: \(error.localizedDescription)")
        }
    }

    func loadProcesses(force: Bool) async {
        guard let adb, let serial = selectedSerial else { return }
        guard devices.first(where: { $0.serial == serial })?.state.isUsable == true else { return }
        guard !isLoadingProcesses else { return }
        if !force, let lastProcessFetch, Date().timeIntervalSince(lastProcessFetch) < 8 { return }

        isLoadingProcesses = true
        defer { isLoadingProcesses = false }
        do {
            processes = try await adb.processes(serial: serial, limit: 40)
            lastProcessFetch = Date()
        } catch {
            log(.warning, "Could not read process list: \(error.localizedDescription)")
        }
    }

    // MARK: - Widget

    func publishWidgetSnapshot(force: Bool) {
        guard selectedSerial != nil else { return }
        let due = lastWidgetWrite.map { Date().timeIntervalSince($0) >= 30 } ?? true
        guard force || due else { return }

        let volume = storageSnapshot?.primaryVolume
        let connected = isConnected
        let snapshot = WidgetSnapshot(
            deviceName: activeDeviceName,
            model: details?.model ?? lastKnownSummary?.model,
            androidVersion: details?.androidVersion,
            connectionLabel: connected ? activeConnectionLabel : "Offline",
            isConnected: connected,
            batteryLevel: battery?.percentage,
            isCharging: battery?.status.isCharging ?? false,
            cpuPercent: performance?.cpuPercent,
            memoryUsedBytes: performance?.memory.usedBytes,
            memoryTotalBytes: performance?.memory.totalBytes,
            storageUsedBytes: volume?.usedBytes,
            storageTotalBytes: volume?.totalBytes,
            uptimeSeconds: performance?.uptimeSeconds,
            lastConnection: lastConnectionDate,
            updatedAt: Date()
        )

        do {
            try SharedStore.saveWidgetSnapshot(snapshot)
            widgetError = nil
            lastWidgetWrite = Date()
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            widgetError = error.localizedDescription
            log(.warning, "Widget snapshot failed: \(error.localizedDescription)")
        }
    }

    // MARK: - Notifications & notices

    func showNotice(kind: AppNotice.Kind, title: String, message: String = "") {
        noticeTask?.cancel()
        let item = AppNotice(kind: kind, title: title, message: message)
        notice = item
        noticeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 5_500_000_000)
            guard let self, self.notice?.id == item.id else { return }
            self.notice = nil
        }
    }

    func handleUserError(_ error: Error, operation: String) {
        let message = error.localizedDescription
        connectionError = message
        showNotice(kind: .error, title: operation, message: message)
        addEvent(
            kind: .error,
            title: "\(operation) failed",
            message: message,
            success: false,
            serial: selectedSerial
        )
        log(.error, "\(operation): \(message)")
    }

    func addEvent(_ event: ActivityEvent) {
        events.insert(event, at: 0)
        if events.count > 500 {
            events.removeLast(events.count - 500)
        }
        let store = historyStore
        Task {
            try? await store?.insertEvent(event)
            self.databaseSizeBytes = await store?.databaseSizeBytes() ?? self.databaseSizeBytes
        }
        if event.kind == .error {
            log(.error, "\(event.title): \(event.message)")
        }
    }

    func addEvent(
        kind: ActivityKind,
        title: String,
        message: String = "",
        success: Bool = true,
        serial: String? = nil
    ) {
        addEvent(
            ActivityEvent(
                deviceSerial: serial ?? selectedSerial,
                kind: kind,
                title: title,
                message: message,
                success: success
            )
        )
    }

    func log(_ level: DiagnosticLevel, _ message: String) {
        let logger = logger
        Task {
            await logger.log(level, message)
        }
    }

    func refreshDiagnosticsTail() async {
        diagnosticsTail = await logger.recentLines(limit: 250)
    }

    func refreshDatabaseSize() async {
        databaseSizeBytes = await historyStore?.databaseSizeBytes() ?? 0
    }

    func copyToPasteboard(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    // MARK: - Navigation

    func navigate(to section: SidebarSection, dismissQuickActions: Bool = true) {
        selectedSection = section
        if dismissQuickActions {
            showQuickActions = false
        }
    }

    // MARK: - App lifecycle

    func startSleepWakeObservers() {
        let center = NSWorkspace.shared.notificationCenter
        let sleep = center.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.isSleeping = true
                self?.log(.info, "Mac is going to sleep; automatic reconnection paused")
            }
        }
        let wake = center.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.isSleeping = false
                self.log(.info, "Mac woke; refreshing device state")
                await self.refreshAll(userInitiated: false)
                self.attemptAutomaticReconnect(force: true)
            }
        }
        sleepObservers = [sleep, wake]
    }

    func startNetworkMonitor() {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let satisfied = path.status == .satisfied
            Task { @MainActor in
                guard let self else { return }
                let wasSatisfied = self.lastNetworkSatisfied
                self.lastNetworkSatisfied = satisfied

                // NWPathMonitor can emit many updates for the same active
                // network. Only react when connectivity actually returns.
                guard satisfied, wasSatisfied != true else { return }

                self.reconnectServicesCache = nil
                self.reconnectBackoff.removeAll()
                self.nextReconnectAttempt.removeAll()

                let hasWirelessCandidates = self.trustedDevices.contains {
                    $0.isWireless && $0.autoReconnect
                }
                guard self.settings.reconnectOnNetworkChange, hasWirelessCandidates else { return }
                self.log(.info, "Network became available; retrying trusted wireless devices")
                self.attemptAutomaticReconnect(force: true)
            }
        }
        lastNetworkSatisfied = nil
        networkMonitor = monitor
        monitor.start(queue: DispatchQueue(label: "com.galaxycontrol.network"))
    }

    // MARK: - History maintenance

    func clearHistory() async {
        guard let historyStore else { return }
        do {
            try await historyStore.clearHistory()
            events = []
            samples = []
            transfers.items = []
            transfers.history = []
            databaseSizeBytes = 0
            showNotice(kind: .success, title: "History cleared", message: "Telemetry, activity and transfer history were removed.")
            log(.info, "User cleared local history")
        } catch {
            handleUserError(error, operation: "Clear history")
        }
    }

    func revealDiagnostics() {
        DiagnosticLogger.revealInFinder()
    }
}
