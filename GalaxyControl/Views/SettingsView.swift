import SwiftUI
import AppKit
import GalaxyControlCore

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var adbDraft = ""
    @State private var scrcpyDraft = ""
    @State private var showClearConfirmation = false

    var body: some View {
        @Bindable var settings = model.settings

        VStack(spacing: 0) {
            HStack {
                PageHeader(
                    title: "Settings",
                    subtitle: "Connection, monitoring, privacy and tool paths.",
                    systemImage: "gearshape"
                )
                Spacer()
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .padding(.bottom, 8)

            Form {
                connectionSection(settings)
                monitoringSection(settings)
                alertsSection(settings)
                privacySection(settings)
                screenSection(settings)
                fileSection(settings)
                toolsSection
                dataSection
                aboutSection
            }
            .formStyle(.grouped)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            adbDraft = model.settings.adbPathOverride
            scrcpyDraft = model.settings.scrcpyPathOverride
        }
        .navigationTitle("Settings")
        .confirmationDialog(
            "Clear all local history?",
            isPresented: $showClearConfirmation,
            titleVisibility: .visible
        ) {
            Button("Clear History", role: .destructive) {
                Task { await model.clearHistory() }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    // MARK: - Sections

    private func connectionSection(_ settings: AppSettings) -> some View {
        Section {
            Toggle("Reconnect trusted wireless devices automatically", isOn: Binding(
                get: { settings.autoReconnectEnabled },
                set: { settings.autoReconnectEnabled = $0 }
            ))
            Toggle("Retry when the network becomes available", isOn: Binding(
                get: { settings.reconnectOnNetworkChange },
                set: { settings.reconnectOnNetworkChange = $0 }
            ))
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Initial retry delay")
                    Spacer()
                    Text("\(Int(settings.reconnectBaseDelaySeconds)) s")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Slider(value: Binding(
                    get: { settings.reconnectBaseDelaySeconds },
                    set: { settings.reconnectBaseDelaySeconds = $0 }
                ), in: 10...120, step: 5)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Maximum retry delay")
                    Spacer()
                    Text("\(Int(settings.reconnectMaxDelaySeconds)) s")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Slider(value: Binding(
                    get: { settings.reconnectMaxDelaySeconds },
                    set: { settings.reconnectMaxDelaySeconds = $0 }
                ), in: 60...900, step: 30)
            }
            LabeledContent("Trusted devices", value: "\(model.trustedDevices.count)")
            HStack {
                Button("Restart ADB Server") {
                    Task { await model.restartAdbServer() }
                }
                .disabled(model.adb == nil)
                Button("Reconnect Offline Devices") {
                    Task { await model.reconnectOfflineDevices() }
                }
                .disabled(model.adb == nil)
            }
        } header: {
            Text("Connection")
        } footer: {
            Text("Reconnection is paced with exponential backoff and paused while the Mac is asleep. Pairing codes are never stored.")
        }
    }

    private func monitoringSection(_ settings: AppSettings) -> some View {
        Section {
            Picker("Polling interval", selection: Binding(
                get: { Int(settings.refreshIntervalSeconds) },
                set: { settings.refreshIntervalSeconds = Double($0) }
            )) {
                Text("2 seconds").tag(2)
                Text("5 seconds").tag(5)
                Text("10 seconds").tag(10)
                Text("30 seconds").tag(30)
                Text("60 seconds").tag(60)
            }
            Picker("History sample interval", selection: Binding(
                get: { settings.historyIntervalSeconds },
                set: { settings.historyIntervalSeconds = Double($0) }
            )) {
                Text("15 seconds").tag(15)
                Text("30 seconds").tag(30)
                Text("1 minute").tag(60)
                Text("5 minutes").tag(300)
            }
            Picker("Keep history for", selection: Binding(
                get: { settings.historyRetentionDays },
                set: { settings.historyRetentionDays = $0 }
            )) {
                Text("1 day").tag(1)
                Text("3 days").tag(3)
                Text("7 days").tag(7)
                Text("14 days").tag(14)
                Text("30 days").tag(30)
            }
            Toggle("Show process list in Performance", isOn: Binding(
                get: { settings.showProcessList },
                set: { settings.showProcessList = $0 }
            ))
        } header: {
            Text("Monitoring & History")
        } footer: {
            Text("Polling only touches battery, memory, CPU, storage and uptime. Notification inspection is never automatic.")
        }
    }

    private func alertsSection(_ settings: AppSettings) -> some View {
        Section {
            Toggle("Send macOS notifications", isOn: Binding(
                get: { settings.systemNotificationsEnabled },
                set: { enabled in
                    settings.systemNotificationsEnabled = enabled
                    if enabled {
                        Task {
                            let granted = await model.notifier.requestAuthorization()
                            if !granted {
                                model.showNotice(
                                    kind: .info,
                                    title: "Notifications not allowed",
                                    message: "Allow Galaxy Control notifications in System Settings to receive low-battery and charging alerts."
                                )
                            }
                        }
                    }
                }
            ))
            LabeledContent("Notification permission", value: model.notifier.statusText)
            Toggle("Low battery alerts", isOn: Binding(
                get: { settings.lowBatteryAlertsEnabled },
                set: { settings.lowBatteryAlertsEnabled = $0 }
            ))
            .disabled(!settings.systemNotificationsEnabled)
            Stepper(value: Binding(
                get: { settings.lowBatteryThreshold },
                set: { settings.lowBatteryThreshold = $0 }
            ), in: 5...50, step: 5) {
                Text("Low battery threshold: \(settings.lowBatteryThreshold)%")
            }
            .disabled(!settings.systemNotificationsEnabled || !settings.lowBatteryAlertsEnabled)
            Toggle("Charging state changes", isOn: Binding(
                get: { settings.chargingNotificationsEnabled },
                set: { settings.chargingNotificationsEnabled = $0 }
            ))
            .disabled(!settings.systemNotificationsEnabled)
        } header: {
            Text("Alerts")
        } footer: {
            Text("Alerts are generated locally by the app. No push service or remote telemetry is involved.")
        }
    }

    private func privacySection(_ settings: AppSettings) -> some View {
        Section {
            Toggle("Allow notification inspection", isOn: Binding(
                get: { settings.notificationInspectionEnabled },
                set: { settings.notificationInspectionEnabled = $0 }
            ))
            Toggle("Show notification text", isOn: Binding(
                get: { settings.showNotificationContent },
                set: { settings.showNotificationContent = $0 }
            ))
            .disabled(!settings.notificationInspectionEnabled)
            LabeledContent("Telemetry uploads", value: "None")
            LabeledContent("Root access", value: "Never requested")
            LabeledContent("ADB over public network", value: "Never enabled")
        } header: {
            Text("Privacy")
        } footer: {
            Text("Notification inspection runs only on demand, is not stored in history, and is excluded from widget snapshots. Clipboard reads depend on Android support and are never persisted.")
        }
    }

    private func screenSection(_ settings: AppSettings) -> some View {
        Section {
            Picker("Maximum window size", selection: Binding(
                get: { settings.scrcpyMaxSize },
                set: { settings.scrcpyMaxSize = $0 }
            )) {
                Text("Native resolution").tag(0)
                Text("1920 px").tag(1920)
                Text("1280 px").tag(1280)
                Text("1024 px").tag(1024)
                Text("800 px").tag(800)
            }
            Stepper(value: Binding(
                get: { settings.scrcpyBitRateMbps },
                set: { settings.scrcpyBitRateMbps = $0 }
            ), in: 1...32, step: 1) {
                Text("Video bit rate: \(settings.scrcpyBitRateMbps) Mbps")
            }
            Toggle("Keep scrcpy window on top", isOn: Binding(
                get: { settings.scrcpyAlwaysOnTop },
                set: { settings.scrcpyAlwaysOnTop = $0 }
            ))
            Toggle("Keep device awake while mirroring", isOn: Binding(
                get: { settings.scrcpyStayAwake },
                set: { settings.scrcpyStayAwake = $0 }
            ))
            Toggle("Turn device screen off while mirroring", isOn: Binding(
                get: { settings.scrcpyTurnScreenOff },
                set: { settings.scrcpyTurnScreenOff = $0 }
            ))
            Toggle("Enable clipboard synchronization", isOn: Binding(
                get: { settings.scrcpyClipboardSyncEnabled },
                set: { settings.scrcpyClipboardSyncEnabled = $0 }
            ))
            if settings.scrcpyClipboardSyncEnabled, !model.scrcpy.supportsClipboardAutosync {
                Text("This scrcpy version does not report clipboard autosync support. Galaxy Control will omit the flag.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Stepper(value: Binding(
                get: { settings.recordingBitRateMbps },
                set: { settings.recordingBitRateMbps = $0 }
            ), in: 1...32, step: 1) {
                Text("Recording bit rate: \(settings.recordingBitRateMbps) Mbps")
            }
            LabeledContent("Audio", value: "Disabled for screen control")
        } header: {
            Text("Screen Control")
        } footer: {
            Text("scrcpy is launched with --no-audio. Recording uses Android screenrecord and is limited to three minutes per clip.")
        }
    }

    private func fileSection(_ settings: AppSettings) -> some View {
        Section {
            pathRow(
                title: "Screenshots",
                path: Binding(
                    get: { settings.screenshotDirectory },
                    set: { settings.screenshotDirectory = $0 }
                )
            ) {
                chooseFolder(current: settings.screenshotDirectoryURL) { url in
                    settings.screenshotDirectory = url.path
                }
            }
            pathRow(
                title: "Recordings",
                path: Binding(
                    get: { settings.recordingDirectory },
                    set: { settings.recordingDirectory = $0 }
                )
            ) {
                chooseFolder(current: settings.recordingDirectoryURL) { url in
                    settings.recordingDirectory = url.path
                }
            }
            pathRow(
                title: "Downloads",
                path: Binding(
                    get: { settings.downloadDirectory },
                    set: { settings.downloadDirectory = $0 }
                )
            ) {
                chooseFolder(current: settings.downloadDirectoryURL) { url in
                    settings.downloadDirectory = url.path
                }
            }
        } header: {
            Text("Files")
        } footer: {
            Text("Choose existing folders. Galaxy Control creates them when needed and never moves files outside these locations.")
        }
    }

    private var toolsSection: some View {
        Section {
            LabeledContent("ADB status") {
                HStack(spacing: 6) {
                    Circle()
                        .fill(model.adb == nil ? Palette.rose : Palette.green)
                        .frame(width: 7, height: 7)
                    Text(model.adbStatus.label)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            if let path = model.adbExecutablePath {
                LabeledContent("Resolved adb") {
                    Text(ExecutableLocator.homeRelativePath(path))
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                }
            }
            HStack {
                TextField("Custom adb path (optional)", text: $adbDraft)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.caption, design: .monospaced))
                Button("Choose…") {
                    chooseExecutable(current: adbDraft) { adbDraft = $0 }
                }
                Button("Apply") {
                    model.settings.adbPathOverride = adbDraft
                    Task {
                        await model.configureAdb()
                        await model.refreshAll(userInitiated: true)
                    }
                }
            }

            LabeledContent("scrcpy") {
                Text(model.scrcpy.version ?? (model.scrcpyPath.map { ExecutableLocator.homeRelativePath($0) } ?? "Not found"))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            HStack {
                TextField("Custom scrcpy path (optional)", text: $scrcpyDraft)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.caption, design: .monospaced))
                Button("Choose…") {
                    chooseExecutable(current: scrcpyDraft) { scrcpyDraft = $0 }
                }
                Button("Apply") {
                    model.settings.scrcpyPathOverride = scrcpyDraft
                    model.configureScrcpy()
                }
            }

            HStack {
                Button("Recheck Tools") {
                    Task {
                        await model.configureAdb()
                        model.configureScrcpy()
                    }
                }
                Spacer()
                Text("brew install android-platform-tools scrcpy")
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        } header: {
            Text("Tools")
        } footer: {
            Text("App Sandbox is disabled so the app can launch local adb and scrcpy binaries. Distribution builds should be signed with your own team.")
        }
    }

    private var dataSection: some View {
        Section {
            LabeledContent("History database", value: AppFormat.bytes(model.databaseSizeBytes))
            LabeledContent("Application Support") {
                Text(AppPaths.applicationSupport.path)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .lineLimit(1)
            }
            HStack {
                Button("Open Application Support") {
                    NSWorkspace.shared.open(AppPaths.applicationSupport)
                }
                Button("Open Logs") {
                    model.revealDiagnostics()
                }
                Button("Clear History…", role: .destructive) {
                    showClearConfirmation = true
                }
            }
            Button("Reset All Settings") {
                model.settings.resetToDefaults()
                adbDraft = ""
                scrcpyDraft = ""
                model.showNotice(kind: .info, title: "Settings reset", message: "Trusted devices were left unchanged.")
            }
        } header: {
            Text("Data")
        } footer: {
            Text("History retention removes old telemetry samples and events automatically. Clearing history never removes trusted devices.")
        }
    }

    private var aboutSection: some View {
        Section {
            LabeledContent("Version", value: "\(model.appVersion) (\(model.buildNumber))")
            LabeledContent("Tested with", value: "Samsung Galaxy A36 5G")
            LabeledContent("Minimum macOS", value: "14.0")
            HStack(spacing: 8) {
                Image(systemName: "lock.shield.fill")
                    .foregroundStyle(Palette.teal)
                Text("No telemetry, no accounts, no cloud. Local ADB and local files only.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Divider()
            LabeledContent("Copyright", value: "© 2026 Apiwish Anutaravanchickul")
            LabeledContent("License") {
                HStack(spacing: 8) {
                    Text("Apache License 2.0")
                    Link("View", destination: URL(string: "https://www.apache.org/licenses/LICENSE-2.0")!)
                        .font(.caption)
                }
            }
            Text("Open source. You may use, modify and redistribute this project under the terms of the Apache License 2.0.")
                .font(.caption)
                .foregroundStyle(.secondary)
        } header: {
            Text("About Galaxy Control")
        }
    }

    // MARK: - Helpers

    private func pathRow(
        title: String,
        path: Binding<String>,
        choose: @escaping () -> Void
    ) -> some View {
        HStack {
            Text(title)
                .frame(width: 100, alignment: .leading)
            TextField("Path", text: path)
                .textFieldStyle(.roundedBorder)
                .font(.system(.caption, design: .monospaced))
            Button("Choose…", action: choose)
            Button("Reveal") {
                let url = URL(fileURLWithPath: (path.wrappedValue as NSString).expandingTildeInPath)
                try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                NSWorkspace.shared.open(url)
            }
        }
    }

    private func chooseFolder(current: URL, completion: @escaping (URL) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = current
        panel.prompt = "Choose"
        if panel.runModal() == .OK, let url = panel.url {
            completion(url)
        }
    }

    private func chooseExecutable(current: String, completion: @escaping (String) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        if !current.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: (current as NSString).expandingTildeInPath)
                .deletingLastPathComponent()
        }
        if panel.runModal() == .OK, let url = panel.url {
            completion(url.path)
        }
    }
}
