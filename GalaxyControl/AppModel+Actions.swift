import Foundation
import AppKit
import GalaxyControlCore

// MARK: - Wireless pairing and trusted devices

extension AppModel {
    func refreshMdns() async {
        guard let adb else {
            mdnsServices = []
            mdnsError = nil
            return
        }
        isDiscovering = true
        defer { isDiscovering = false }
        do {
            mdnsServices = try await adb.mdnsServices()
            mdnsError = nil
        } catch {
            mdnsServices = []
            mdnsError = error.localizedDescription
            log(.warning, "Wireless discovery failed: \(error.localizedDescription)")
        }
    }

    // MARK: - QR pairing

    func startQrPairing() {
        guard adb != nil else {
            pairingState = .failure("ADB is not available.")
            return
        }
        qrPairingTask?.cancel()
        qrPairing = QRPairingSession.make()
        log(.info, "QR pairing started (service \(qrPairing.serviceName))")
        qrPairingTask = Task { [weak self] in
            await self?.monitorQrPairing()
        }
    }

    func stopQrPairing(message: String? = nil) {
        let wasActive = qrPairing.isActive
        qrPairingTask?.cancel()
        qrPairingTask = nil
        guard wasActive || message != nil else { return }
        if wasActive {
            qrPairing.reset(message: message ?? "QR pairing stopped.")
        } else if let message {
            qrPairing.status = message
        }
    }

    private func monitorQrPairing() async {
        var attempted: Set<String> = []
        var ticks = 0
        while !Task.isCancelled {
            guard let adb else { return }
            ticks += 1
            do {
                let services = try await adb.mdnsServices()
                mdnsServices = services
                mdnsError = nil

                let pairingServices = services.filter(\.isPairingService)
                if let service = pairingServices.first(where: { !attempted.contains($0.endpoint) }) {
                    attempted.insert(service.endpoint)
                    qrPairing.status = "Phone found. Pairing with \(service.endpoint)…"
                    do {
                        _ = try await adb.pair(endpoint: service.endpoint, code: qrPairing.password)
                        qrPairing.status = "Paired. Connecting…"
                        addEvent(
                            kind: .pairing,
                            title: "QR pairing complete",
                            message: "Paired with \(service.endpoint). The QR password was not stored."
                        )
                        log(.info, "QR pairing succeeded for \(service.endpoint)")
                        try? await Task.sleep(nanoseconds: 800_000_000)
                        await refreshMdns()
                        if let connectService = bestConnectService(forEndpoint: service.endpoint) ?? mdnsServices.first(where: \.isConnectService) {
                            await connect(endpoint: connectService.endpoint, remember: true)
                        } else {
                            await refreshDevices(userInitiated: true)
                        }
                        qrPairing.isActive = false
                        qrPairing.status = "Paired and connected. You can close this sheet."
                        pairingState = .success("Paired using QR code.")
                        qrPairingTask = nil
                        return
                    } catch {
                        qrPairing.status = "Found \(service.endpoint) but pairing failed: \(error.localizedDescription). Waiting for another try…"
                        log(.warning, "QR pairing attempt failed for \(service.endpoint): \(error.localizedDescription)")
                    }
                } else if pairingServices.isEmpty {
                    if ticks % 5 == 0 {
                        qrPairing.status = "Waiting for your phone to scan this code… (make sure Wireless debugging is open)"
                    }
                }
            } catch {
                if !Task.isCancelled {
                    mdnsError = error.localizedDescription
                }
            }

            do {
                try await Task.sleep(nanoseconds: 2_000_000_000)
            } catch {
                return
            }
        }
    }

    func pair(endpoint: String, code: String) async {
        guard let adb else {
            pairingState = .failure("ADB is not available.")
            return
        }
        stopQrPairing(message: "QR pairing stopped because manual pairing was used.")
        let trimmedEndpoint = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCode = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedEndpoint.isEmpty, !trimmedCode.isEmpty else {
            pairingState = .failure("Enter the pairing address and code shown on the phone.")
            return
        }

        pairingState = .pairing
        adbStatus = .ready(adbVersion ?? "Ready")
        do {
            _ = try await adb.pair(endpoint: trimmedEndpoint, code: trimmedCode)
            pairingState = .success("Paired with \(trimmedEndpoint).")
            addEvent(
                kind: .pairing,
                title: "Wireless pairing complete",
                message: "Paired with \(trimmedEndpoint). The pairing code was not stored."
            )
            log(.info, "Wireless pairing succeeded for \(trimmedEndpoint)")

            // After pairing the phone usually exposes a connect service. Give
            // the mDNS daemon a short moment, then try to attach.
            try? await Task.sleep(nanoseconds: 800_000_000)
            await refreshMdns()
            if let service = bestConnectService(forEndpoint: trimmedEndpoint) {
                await connect(endpoint: service.endpoint, remember: true)
            } else {
                await refreshDevices(userInitiated: true)
            }
        } catch {
            pairingState = .failure(error.localizedDescription)
            addEvent(
                kind: .pairing,
                title: "Wireless pairing failed",
                message: error.localizedDescription,
                success: false
            )
            log(.error, "Wireless pairing failed for \(trimmedEndpoint): \(error.localizedDescription)")
        }
    }

    func connect(endpoint: String, remember: Bool = true) async {
        guard let adb else {
            pairingState = .failure("ADB is not available.")
            return
        }
        let trimmed = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            pairingState = .failure("Enter an address such as 192.168.1.42:37123.")
            return
        }

        isConnecting = true
        pairingState = .pairing
        defer { isConnecting = false }

        do {
            _ = try await adb.connect(endpoint: trimmed)
            try? await Task.sleep(nanoseconds: 500_000_000)
            await refreshDevices(userInitiated: true)

            let connected = devices.first { device in
                (device.serial == trimmed || device.wirelessEndpoint == trimmed)
                    && device.state.isUsable
            }
            if let connected {
                select(serial: connected.serial)
                if remember {
                    rememberDevice(connected)
                }
                pairingState = .success("Connected to \(trimmed).")
            } else {
                pairingState = .success("ADB accepted the connection. Waiting for the phone to authorize.")
            }
            addEvent(
                kind: .connection,
                title: "Wireless connection requested",
                message: trimmed
            )
            log(.info, "Requested wireless connection to \(trimmed)")
        } catch {
            pairingState = .failure(error.localizedDescription)
            addEvent(
                kind: .connection,
                title: "Wireless connection failed",
                message: error.localizedDescription,
                success: false
            )
            log(.error, "Wireless connection failed for \(trimmed): \(error.localizedDescription)")
        }
    }

    func disconnectWirelessDevice(_ device: DeviceSummary) async {
        guard let adb else { return }
        guard let endpoint = device.wirelessEndpoint else {
            showNotice(kind: .info, title: "USB device", message: "Unplug the USB cable to disconnect this device.")
            return
        }
        await adb.disconnect(endpoint: endpoint)
        devices.removeAll { $0.serial == device.serial }
        if selectedSerial == device.serial {
            selectedSerial = devices.first(where: { $0.state.isUsable })?.serial
            prepareSelection(load: selectedSerial != nil)
        }
        addEvent(
            kind: .connection,
            title: "Wireless device disconnected",
            message: device.displayName,
            success: true,
            serial: device.serial
        )
        publishWidgetSnapshot(force: true)
    }

    func reconnectOfflineDevices() async {
        guard let adb else {
            showNotice(kind: .error, title: "Reconnect", message: "ADB is not available.")
            return
        }
        do {
            try await adb.reconnectOffline()
            await refreshDevices(userInitiated: true)
            showNotice(kind: .success, title: "Reconnect requested", message: "Offline devices were asked to reconnect.")
        } catch {
            handleUserError(error, operation: "Reconnect offline devices")
        }
    }

    func startAdbServer() async {
        guard let adb else {
            showNotice(kind: .error, title: "ADB server", message: "ADB is not available.")
            return
        }
        do {
            try await adb.startServer()
            adbStatus = .ready(adbVersion ?? "Ready")
            await refreshDevices(userInitiated: true)
            showNotice(kind: .success, title: "ADB server started")
        } catch {
            handleUserError(error, operation: "Start ADB server")
        }
    }

    func restartAdbServer() async {
        guard let adb else {
            showNotice(kind: .error, title: "ADB server", message: "ADB is not available.")
            return
        }
        do {
            try? await adb.killServer()
            try await Task.sleep(nanoseconds: 300_000_000)
            try await adb.startServer()
            adbStatus = .ready(adbVersion ?? "Ready")
            devices = []
            await refreshDevices(userInitiated: true)
            showNotice(kind: .success, title: "ADB server restarted")
            log(.info, "ADB server restarted")
        } catch {
            handleUserError(error, operation: "Restart ADB server")
        }
    }

    // MARK: - Trusted device store

    func rememberActiveDevice() {
        guard let device = activeDevice else {
            showNotice(kind: .error, title: "Remember device", message: "Connect a device first.")
            return
        }
        rememberDevice(device)
    }

    func rememberDevice(_ device: DeviceSummary) {
        let hardwareSerial = device.serial == selectedSerial ? details?.serialNumber : nil
        let name = device.serial == selectedSerial ? activeDeviceName : device.displayName
        let trusted = TrustedDevice(
            displayName: name,
            hardwareSerial: hardwareSerial,
            lastSerial: device.serial,
            model: details?.model ?? device.model,
            isWireless: device.connection == .wireless,
            endpoint: device.wirelessEndpoint ?? activeTrustedDevice?.endpoint,
            lastConnected: Date(),
            autoReconnect: device.connection == .wireless
        )

        if let index = trustedDevices.firstIndex(where: { existing in
            existing.hardwareSerial == hardwareSerial && hardwareSerial != nil
                || existing.lastSerial == device.serial
        }) {
            var merged = trusted
            merged.id = trustedDevices[index].id
            merged.autoReconnect = trustedDevices[index].autoReconnect
            trustedDevices[index] = merged
        } else {
            trustedDevices.append(trusted)
        }

        TrustedDeviceStore.save(trustedDevices)
        showNotice(
            kind: .success,
            title: "Device remembered",
            message: "\(name) will be reconnected automatically when possible."
        )
        addEvent(
            kind: .system,
            title: "Device added to trusted devices",
            message: "\(name) · \(device.serial)",
            serial: device.serial
        )
        log(.info, "Trusted device saved: \(device.serial)")
    }

    func forgetTrustedDevice(_ device: TrustedDevice) {
        trustedDevices.removeAll { $0.id == device.id }
        TrustedDeviceStore.save(trustedDevices)
        reconnectBackoff[device.id] = nil
        nextReconnectAttempt[device.id] = nil
        addEvent(
            kind: .system,
            title: "Trusted device removed",
            message: device.displayName
        )
        showNotice(kind: .info, title: "Removed", message: "\(device.displayName) is no longer remembered.")
    }

    func setAutoReconnect(_ enabled: Bool, for device: TrustedDevice) {
        guard let index = trustedDevices.firstIndex(where: { $0.id == device.id }) else { return }
        trustedDevices[index].autoReconnect = enabled
        TrustedDeviceStore.save(trustedDevices)
        if !enabled {
            reconnectBackoff[device.id] = nil
            nextReconnectAttempt[device.id] = nil
        }
    }

    func synchronizeTrustedDevice(with details: DeviceDetails, serial: String) {
        guard let index = trustedDevices.firstIndex(where: {
            $0.lastSerial == serial
                || ($0.hardwareSerial != nil && $0.hardwareSerial == details.serialNumber)
        }) else { return }

        var trusted = trustedDevices[index]
        let old = trusted
        trusted.lastSerial = serial
        trusted.lastConnected = Date()
        trusted.displayName = details.model ?? trusted.displayName
        trusted.model = details.model ?? trusted.model
        if let hardwareSerial = details.serialNumber {
            trusted.hardwareSerial = hardwareSerial
        }
        if let summary = devices.first(where: { $0.serial == serial }) {
            trusted.isWireless = summary.connection == .wireless
            if let endpoint = summary.wirelessEndpoint {
                trusted.endpoint = endpoint
            }
        }
        if trusted != old {
            trustedDevices[index] = trusted
            TrustedDeviceStore.save(trustedDevices)
        }
    }

    // MARK: - Automatic reconnection

    func startAutoReconnectLoop() {
        autoReconnectTask?.cancel()
        autoReconnectTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 12_000_000_000)
                guard let self else { return }
                guard !self.isSleeping else { continue }
                self.attemptAutomaticReconnect(force: false)
            }
        }
    }

    func scheduleReconnectIfNeeded() {
        guard settings.autoReconnectEnabled else { return }
        reconnectServicesCache = nil
        attemptAutomaticReconnect(force: true)
    }

    func attemptAutomaticReconnect(force: Bool) {
        guard settings.autoReconnectEnabled else { return }
        guard adb != nil, !isSleeping, !isConnecting else { return }

        let candidates = trustedDevices.filter { $0.isWireless && $0.autoReconnect }
        guard !candidates.isEmpty else { return }

        let alreadyAttached = devices.contains { summary in
            summary.state.isUsable && candidates.contains { $0.matches(summary) }
        }
        guard !alreadyAttached else { return }

        let now = Date()
        let due = candidates.filter { device in
            force || (nextReconnectAttempt[device.id] ?? .distantPast) <= now
        }
        guard !due.isEmpty else { return }

        isConnecting = true
        log(.info, "Automatic reconnection attempt for \(due.map(\.displayName).joined(separator: ", "))")

        Task {
            defer { isConnecting = false }
            await refreshMdns()
            var connectedAny = false

            for trusted in due {
                let endpoint = nextEndpoint(for: trusted)
                guard let endpoint else {
                    bumpBackoff(for: trusted)
                    continue
                }

                do {
                    _ = try await adb?.connect(endpoint: endpoint)
                    try? await Task.sleep(nanoseconds: 600_000_000)
                    await refreshDevices(userInitiated: false)

                    if let summary = devices.first(where: { $0.state.isUsable && ($0.wirelessEndpoint == endpoint || $0.serial == endpoint) }) {
                        connectedAny = true
                        reconnectBackoff[trusted.id] = nil
                        nextReconnectAttempt[trusted.id] = nil
                        updateTrustedEndpoint(trusted, endpoint: endpoint, serial: summary.serial)
                        addEvent(
                            kind: .connection,
                            title: "Reconnected: \(trusted.displayName)",
                            message: "Wireless debugging · \(endpoint)",
                            serial: summary.serial
                        )
                        if selectedSerial == nil {
                            select(serial: summary.serial)
                        }
                    } else {
                        bumpBackoff(for: trusted)
                    }
                } catch {
                    bumpBackoff(for: trusted)
                    log(.warning, "Automatic reconnect failed for \(trusted.displayName): \(error.localizedDescription)")
                }
            }

            if connectedAny {
                await refreshAll(userInitiated: false)
            }
        }
    }

    private func nextEndpoint(for trusted: TrustedDevice) -> String? {
        if let service = bestConnectService(forTrusted: trusted) {
            return service.endpoint
        }
        if let endpoint = trusted.endpoint, !endpoint.isEmpty {
            return endpoint
        }
        return nil
    }

    private func updateTrustedEndpoint(_ trusted: TrustedDevice, endpoint: String, serial: String) {
        guard let index = trustedDevices.firstIndex(where: { $0.id == trusted.id }) else { return }
        trustedDevices[index].endpoint = endpoint
        trustedDevices[index].lastSerial = serial
        trustedDevices[index].lastConnected = Date()
        TrustedDeviceStore.save(trustedDevices)
        publishWidgetSnapshot(force: true)
    }

    private func bumpBackoff(for trusted: TrustedDevice) {
        let attempt = (reconnectBackoff[trusted.id] ?? 0) + 1
        reconnectBackoff[trusted.id] = attempt
        let base = max(10, settings.reconnectBaseDelaySeconds)
        let maximum = max(base, settings.reconnectMaxDelaySeconds)
        let delay = min(maximum, base * pow(2, Double(min(attempt - 1, 8))))
        nextReconnectAttempt[trusted.id] = Date().addingTimeInterval(delay)
    }

    private func bestConnectService(forTrusted trusted: TrustedDevice) -> MDNSService? {
        let identifiers = [trusted.hardwareSerial, trusted.lastSerial]
            .compactMap { $0?.lowercased() }
            .filter { !$0.isEmpty }
        return mdnsServices.first { service in
            guard service.isConnectService else { return false }
            let name = service.name.lowercased()
            return identifiers.contains { name.contains($0) }
        }
    }

    private func bestConnectService(forEndpoint endpoint: String) -> MDNSService? {
        let host = endpoint.split(separator: ":").first.map(String.init) ?? endpoint
        return mdnsServices.first { service in
            service.isConnectService && (service.host == host || service.endpoint == endpoint)
        }
    }
}

// MARK: - Screenshots, recording, mirroring, clipboard

extension AppModel {
    func takeScreenshot() async {
        guard let adb, let serial = selectedSerial,
              devices.first(where: { $0.serial == serial })?.state.isUsable == true else {
            quickActionStates[.takeScreenshot] = .failure("Connect a device first.")
            showNotice(kind: .error, title: "Screenshot", message: "Connect a device first.")
            return
        }

        quickActionStates[.takeScreenshot] = .running
        do {
            let data = try await adb.screenshot(serial: serial)
            let folder = settings.screenshotDirectoryURL
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let name = "GalaxyControl-\(AppFormat.fileTimestamp()).png"
            let url = FileNaming.uniqueURL(folder: folder, fileName: name)
            try data.write(to: url, options: .atomic)
            lastScreenshotURL = url
            quickActionStates[.takeScreenshot] = .success(url.lastPathComponent)
            addEvent(
                kind: .screen,
                title: "Screenshot saved",
                message: url.path,
                serial: serial
            )
            showNotice(
                kind: .success,
                title: "Screenshot saved",
                message: url.lastPathComponent
            )
            publishWidgetSnapshot(force: false)
        } catch {
            quickActionStates[.takeScreenshot] = .failure(error.localizedDescription)
            handleUserError(error, operation: "Take screenshot")
        }
        clearQuickActionLater(.takeScreenshot)
    }

    func startScreenRecording() async {
        guard let adb, let adbPath, let serial = selectedSerial else {
            showNotice(kind: .error, title: "Screen recording", message: "Connect a device first.")
            return
        }
        guard !recordings.isRecording else {
            showNotice(kind: .info, title: "Already recording")
            return
        }
        do {
            try await recordings.start(
                adb: adb,
                adbPath: adbPath,
                serial: serial,
                settings: settings
            )
            addEvent(
                kind: .recording,
                title: "Screen recording started",
                message: "Maximum 3 minutes per recording.",
                serial: serial
            )
            showNotice(kind: .info, title: "Recording started", message: "The device is recording its screen.")
        } catch {
            handleUserError(error, operation: "Start screen recording")
        }
    }

    func stopScreenRecording() async {
        guard let adb, let serial = selectedSerial else {
            showNotice(kind: .error, title: "Screen recording", message: "Connect a device first.")
            return
        }
        do {
            if let url = try await recordings.stop(adb: adb, serial: serial, settings: settings) {
                lastScreenshotURL = url
                addEvent(
                    kind: .recording,
                    title: "Recording saved",
                    message: url.path,
                    serial: serial
                )
                showNotice(
                    kind: .success,
                    title: "Recording saved",
                    message: url.lastPathComponent
                )
            }
        } catch {
            handleUserError(error, operation: "Save screen recording")
        }
    }

    func startMirroring() {
        guard let serial = selectedSerial, isConnected else {
            showNotice(kind: .error, title: "Screen control", message: "Connect a device first.")
            return
        }
        do {
            try scrcpy.start(
                serial: serial,
                deviceName: activeDeviceName,
                options: settings.scrcpyOptions
            )
            addEvent(
                kind: .screen,
                title: "Screen control started",
                message: "scrcpy · audio disabled",
                serial: serial
            )
            showNotice(kind: .info, title: "Screen control started", message: "A separate scrcpy window is opening.")
        } catch {
            handleUserError(error, operation: "Start screen control")
        }
    }

    func stopMirroring() {
        scrcpy.stop()
        addEvent(kind: .screen, title: "Screen control stopped", serial: selectedSerial)
    }

    func sendClipboardToDevice() async {
        guard let adb, let serial = selectedSerial else {
            showNotice(kind: .error, title: "Clipboard", message: "Connect a device first.")
            return
        }
        let pasteboard = NSPasteboard.general
        guard let text = pasteboard.string(forType: .string), !text.isEmpty else {
            showNotice(kind: .info, title: "Clipboard is empty", message: "Copy some text first.")
            return
        }

        quickActionStates[.sendClipboard] = .running
        do {
            try await adb.sendClipboardText(serial: serial, text: text)
            quickActionStates[.sendClipboard] = .success("Sent")
            addEvent(
                kind: .clipboard,
                title: "Text sent to device",
                message: "\(text.count) characters were typed into the focused field.",
                serial: serial
            )
            showNotice(
                kind: .success,
                title: "Text sent",
                message: "The text was typed into the focused field on the phone."
            )
        } catch {
            quickActionStates[.sendClipboard] = .failure(error.localizedDescription)
            handleUserError(error, operation: "Send clipboard text")
        }
        clearQuickActionLater(.sendClipboard)
    }

    func readClipboardFromDevice() async {
        guard let adb, let serial = selectedSerial else {
            showNotice(kind: .error, title: "Clipboard", message: "Connect a device first.")
            return
        }
        do {
            let text = try await adb.readClipboardText(serial: serial)
            if text.isEmpty {
                showNotice(
                    kind: .info,
                    title: "Clipboard not available",
                    message: "This Android build does not expose clipboard contents to ADB. Use scrcpy and copy on the phone instead."
                )
            } else {
                clipboardReadResult = ClipboardReadResult(text: text)
                copyToPasteboard(text)
                addEvent(
                    kind: .clipboard,
                    title: "Text copied from device",
                    message: "Content was placed on the Mac clipboard and is not stored.",
                    serial: serial
                )
            }
        } catch {
            handleUserError(error, operation: "Read device clipboard")
        }
    }

    func clearQuickActionLater(_ action: QuickAction) {
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard let self else { return }
            if case .running = self.quickActionStates[action] {
                self.quickActionStates[action] = nil
            }
        }
    }
}

// MARK: - Notifications

extension AppModel {
    func refreshNotifications() async {
        guard settings.notificationInspectionEnabled else {
            notificationsError = "Enable notification inspection in Settings first."
            return
        }
        guard let adb, let serial = selectedSerial else {
            notificationsError = "Connect a device first."
            return
        }
        guard devices.first(where: { $0.serial == serial })?.state.isUsable == true else {
            notificationsError = "The selected device is not connected."
            return
        }

        isLoadingNotifications = true
        defer { isLoadingNotifications = false }

        do {
            let result = try await adb.notifications(
                serial: serial,
                includeContent: settings.showNotificationContent
            )
            androidNotifications = result
            notificationsLoaded = true
            notificationsError = nil
            addEvent(
                kind: .system,
                title: "Notifications inspected",
                message: "\(result.count) active notifications were read on request.",
                serial: serial
            )
        } catch {
            notificationsError = error.localizedDescription
            log(.warning, "Notification inspection failed: \(error.localizedDescription)")
        }
    }
}

// MARK: - Quick actions

extension AppModel {
    func performQuickAction(_ action: QuickAction) {
        switch action {
        case .openScreenControl:
            navigate(to: .screenControl)
        case .takeScreenshot:
            Task { await takeScreenshot() }
        case .startRecording:
            Task { await startScreenRecording() }
        case .stopRecording:
            Task { await stopScreenRecording() }
        case .refreshDevice:
            Task { await refreshAll(userInitiated: true) }
        case .reconnectDevice:
            Task {
                await reconnectOfflineDevices()
                attemptAutomaticReconnect(force: true)
            }
        case .wakeDevice:
            sendKeyEvent(224, title: "Screen woken")
        case .sleepDevice:
            sendKeyEvent(223, title: "Screen turned off")
        case .home:
            sendKeyEvent(3, title: "Home")
        case .back:
            sendKeyEvent(4, title: "Back")
        case .recentApps:
            sendKeyEvent(187, title: "Recent apps")
        case .transferFile:
            navigate(to: .fileTransfer)
        case .sendClipboard:
            Task { await sendClipboardToDevice() }
        case .openStorage:
            navigate(to: .storage)
        case .openLogs:
            revealDiagnostics()
        }
        showQuickActions = false
    }

    var availableQuickActions: [QuickAction] {
        QuickAction.allCases.filter { action in
            if action == .stopRecording {
                return recordings.isRecording
            }
            if action == .startRecording {
                return !recordings.isRecording
            }
            return true
        }
    }

    private func sendKeyEvent(_ keyCode: Int, title: String) {
        guard let adb, let serial = selectedSerial, isConnected else {
            showNotice(kind: .error, title: title, message: "Connect a device first.")
            return
        }
        Task {
            do {
                _ = try await adb.shell(
                    serial: serial,
                    "input keyevent \(keyCode)",
                    timeout: 15
                )
                showNotice(kind: .success, title: title)
                addEvent(
                    kind: .screen,
                    title: title,
                    message: "Sent key event \(keyCode) to the device.",
                    serial: serial
                )
            } catch {
                handleUserError(error, operation: title)
            }
        }
    }

    func revealInFinder(_ url: URL) {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}
