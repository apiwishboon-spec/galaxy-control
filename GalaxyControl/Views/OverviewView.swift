import SwiftUI
import Charts
import GalaxyControlCore

struct OverviewView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        PageScroll {
            PageHeader(
                title: "Overview",
                subtitle: "A calm view of your Galaxy phone's health and connection.",
                systemImage: "rectangle.grid.2x2"
            )

            if model.hasUnauthorizedDevice {
                InlineNotice(
                    kind: .info,
                    title: "USB debugging authorization needed",
                    message: "Unlock \(model.unauthorizedDeviceNames.joined(separator: ", ")) and tap Allow on the USB debugging prompt. Check “Always allow from this computer” to avoid repeating this."
                )
            }

            if model.adb == nil {
                adbSetupCard
            }

            if model.isConnected, let battery = model.battery {
                heroCard(battery: battery)
            } else if model.isConnected {
                Card {
                    HStack(spacing: 12) {
                        ProgressView().controlSize(.small)
                        Text("Reading device information…")
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                DeviceRequiredView(title: "No Galaxy device connected")
            }

            if model.isConnected {
                quickStats
                quickActions
                charts
                trustedSummary
                recentActivity
            }
        }
        .navigationTitle("Overview")
    }

    private var adbSetupCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                Label("Android platform tools are required", systemImage: "exclamationmark.triangle.fill")
                    .font(.headline)
                    .foregroundStyle(Palette.amber)
                Text("Galaxy Control uses the official adb command-line client. Install it with Homebrew, then refresh. App Sandbox is disabled so the app can run local tools, but nothing is uploaded.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("brew install android-platform-tools")
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                HStack {
                    Button("Open Settings") {
                        model.selectedSection = .settings
                    }
                    .buttonStyle(.borderedProminent)
                    Button("Check Again") {
                        Task {
                            await model.configureAdb()
                            await model.refreshAll(userInitiated: true)
                        }
                    }
                }
            }
        }
    }

    private func heroCard(battery: BatterySnapshot) -> some View {
        Card(padding: 20) {
            HStack(alignment: .center, spacing: 24) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: model.activeDevice?.connection.symbolName ?? "iphone")
                            .foregroundStyle(Palette.accent)
                        Text(model.activeDeviceName)
                            .font(.system(size: 28, weight: .semibold, design: .rounded))
                    }
                    Text(model.details?.model ?? model.activeDevice?.modelName ?? "Samsung Galaxy")
                        .font(.title3)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 8) {
                        StatusBadge(
                            text: model.activeConnectionLabel,
                            tint: Palette.accent,
                            systemImage: model.activeDevice?.connection.symbolName
                        )
                        if let android = model.details?.androidVersionText {
                            StatusBadge(text: android, tint: Palette.teal, systemImage: "candybarphone")
                        }
                        if let patch = model.details?.securityPatch {
                            StatusBadge(text: "Patch \(patch)", tint: .secondary, systemImage: "shield.lefthalf.filled")
                        }
                    }

                    if let volume = model.storageSnapshot?.primaryVolume {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("Internal storage")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text("\(AppFormat.bytes(volume.usedBytes)) of \(AppFormat.bytes(volume.totalBytes))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            UsageBar(
                                fraction: volume.usedFraction,
                                tint: volume.usedFraction > 0.9 ? Palette.rose : Palette.teal
                            )
                        }
                        .frame(maxWidth: 380)
                    }
                }

                Spacer()

                RingMetric(
                    fraction: Double(battery.percentage) / 100.0,
                    value: "\(battery.percentage)%",
                    caption: battery.status.isCharging ? "Charging" : "Battery",
                    tint: battery.percentage <= model.settings.lowBatteryThreshold ? Palette.amber : Palette.teal,
                    size: 132
                )

                VStack(alignment: .leading, spacing: 8) {
                    Label(battery.status.label, systemImage: battery.status.symbolName)
                        .font(.subheadline.weight(.medium))
                    Label(battery.powerSource.label, systemImage: battery.powerSource.symbolName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if battery.temperatureCelsius != nil {
                        Label(AppFormat.temperature(battery.temperatureCelsius), systemImage: "thermometer.medium")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let uptime = model.performance?.uptimeSeconds {
                        Label(AppFormat.uptime(uptime), systemImage: "clock")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 138, alignment: .leading)
            }
        }
    }

    private var quickStats: some View {
        MetricGrid {
            StatTile(
                title: "Battery",
                value: "\(model.battery?.percentage ?? 0)%",
                detail: model.battery?.status.label,
                systemImage: "battery.75percent",
                tint: Palette.teal
            )
            StatTile(
                title: "CPU",
                value: AppFormat.percent(model.performance?.cpuPercent, decimals: 1),
                detail: "Current device load",
                systemImage: "cpu",
                tint: Palette.accent
            )
            StatTile(
                title: "Memory",
                value: AppFormat.percent(
                    model.performance.map { $0.memory.usageFraction * 100 },
                    decimals: 0
                ),
                detail: model.performance.map {
                    "\(AppFormat.memoryBytes($0.memory.usedBytes)) of \(AppFormat.memoryBytes($0.memory.totalBytes))"
                } ?? "Waiting for data",
                systemImage: "memorychip",
                tint: Palette.teal
            )
            StatTile(
                title: "Storage",
                value: AppFormat.percent(
                    model.storageSnapshot?.primaryVolume.map { $0.usedFraction * 100 },
                    decimals: 0
                ),
                detail: model.storageSnapshot?.primaryVolume.map {
                    "\(AppFormat.bytes($0.usedBytes)) used"
                } ?? "Internal storage",
                systemImage: "internaldrive",
                tint: Palette.accent
            )
            StatTile(
                title: "Uptime",
                value: AppFormat.uptime(model.performance?.uptimeSeconds),
                detail: "Since last boot",
                systemImage: "clock",
                tint: Palette.amber
            )
            StatTile(
                title: "Temperature",
                value: AppFormat.temperature(model.battery?.temperatureCelsius),
                detail: "Battery sensor",
                systemImage: "thermometer.medium",
                tint: Palette.rose
            )
        }
    }

    private var quickActions: some View {
        Card {
            HStack(spacing: 10) {
                Text("Quick Actions")
                    .font(.headline)
                Spacer()
                Button {
                    Task { await model.takeScreenshot() }
                } label: {
                    Label("Screenshot", systemImage: "camera")
                }
                if model.isRecordingActive {
                    Button {
                        Task { await model.stopScreenRecording() }
                    } label: {
                        Label("Stop Recording", systemImage: "stop.circle")
                    }
                    .tint(Palette.rose)
                } else {
                    Button {
                        Task { await model.startScreenRecording() }
                    } label: {
                        Label("Record", systemImage: "record.circle")
                    }
                }
                Button {
                    model.startMirroring()
                } label: {
                    Label("Screen Control", systemImage: "rectangle.on.rectangle")
                }
                Button {
                    model.navigate(to: .fileTransfer)
                } label: {
                    Label("Transfer", systemImage: "arrow.left.arrow.right")
                }
            }
        }
    }

    private var charts: some View {
        HStack(alignment: .top, spacing: 16) {
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle(
                        title: "Battery · last 6 hours",
                        subtitle: "Local samples only. Nothing leaves this Mac."
                    )
                    if model.samples.isEmpty {
                        Text("Samples appear after a few polling cycles.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 140)
                    } else {
                        Chart(Array(model.samples.suffix(240))) { point in
                            if let level = point.batteryLevel {
                                LineMark(
                                    x: .value("Time", point.timestamp),
                                    y: .value("Battery", level)
                                )
                                .foregroundStyle(Palette.teal)
                                .interpolationMethod(.monotone)
                                AreaMark(
                                    x: .value("Time", point.timestamp),
                                    y: .value("Battery", level)
                                )
                                .foregroundStyle(
                                    LinearGradient(
                                        colors: [Palette.teal.opacity(0.28), Palette.teal.opacity(0.02)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .interpolationMethod(.monotone)
                            }
                        }
                        .chartYScale(domain: 0...100)
                        .chartYAxis {
                            AxisMarks(values: [0, 25, 50, 75, 100]) { value in
                                AxisGridLine()
                                AxisValueLabel {
                                    if let number = value.as(Int.self) {
                                        Text("\(number)%")
                                    }
                                }
                            }
                        }
                        .frame(height: 170)
                    }
                }
            }
            .frame(maxWidth: .infinity)

            Card {
                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle(
                        title: "CPU · recent samples",
                        subtitle: "Read from dumpsys cpuinfo"
                    )
                    if model.samples.filter({ $0.cpuPercent != nil }).isEmpty {
                        Text("CPU samples appear after a few polling cycles.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 140)
                    } else {
                        Chart(Array(model.samples.suffix(120))) { point in
                            if let cpu = point.cpuPercent {
                                LineMark(
                                    x: .value("Time", point.timestamp),
                                    y: .value("CPU", cpu)
                                )
                                .foregroundStyle(Palette.accent)
                                .interpolationMethod(.monotone)
                                .symbol(Circle())
                                .symbolSize(10)
                            }
                        }
                        .chartYScale(domain: 0...100)
                        .chartYAxis {
                            AxisMarks(values: [0, 25, 50, 75, 100]) { value in
                                AxisGridLine()
                                AxisValueLabel {
                                    if let number = value.as(Int.self) {
                                        Text("\(number)%")
                                    }
                                }
                            }
                        }
                        .frame(height: 170)
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var trustedSummary: some View {
        Card {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    SectionTitle(
                        title: "Trusted devices",
                        subtitle: "Wireless devices can reconnect automatically while paired."
                    )
                    Text(model.trustedDevices.isEmpty ? "No trusted devices yet." : "\(model.trustedDevices.count) remembered")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Manage") {
                    model.selectedSection = .device
                }
            }
        }
    }

    private var recentActivity: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    SectionTitle(title: "Recent activity")
                    Spacer()
                    Button("View All") {
                        model.selectedSection = .activity
                    }
                    .font(.caption)
                }
                if model.events.isEmpty {
                    Text("Connection, transfer, and recording events will appear here.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(model.events.prefix(5)) { event in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: event.kind.symbolName)
                                .foregroundStyle(event.success ? Palette.accent : Palette.rose)
                                .frame(width: 18)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(event.title)
                                    .font(.subheadline)
                                if !event.message.isEmpty {
                                    Text(event.message)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                            }
                            Spacer()
                            Text(AppFormat.relative(event.timestamp))
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        if event.id != model.events.prefix(5).last?.id {
                            Divider()
                        }
                    }
                }
            }
        }
    }
}
