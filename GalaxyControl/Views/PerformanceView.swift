import SwiftUI
import Charts
import GalaxyControlCore

struct PerformanceView: View {
    @Environment(AppModel.self) private var model
    @State private var processSearch = ""

    private var filteredProcesses: [RemoteProcess] {
        guard !processSearch.isEmpty else { return model.processes }
        return model.processes.filter {
            $0.name.localizedCaseInsensitiveContains(processSearch)
                || String($0.pid).contains(processSearch)
        }
    }

    var body: some View {
        PageScroll {
            PageHeader(
                title: "Performance",
                subtitle: "CPU, memory, load average, uptime, and the busiest processes.",
                systemImage: "gauge.with.dots.needle.67percent"
            )

            if let performance = model.performance, model.isConnected {
                HStack(alignment: .top, spacing: 16) {
                    Card {
                        HStack(spacing: 24) {
                            RingMetric(
                                fraction: (performance.cpuPercent ?? 0) / 100,
                                value: AppFormat.percent(performance.cpuPercent, decimals: 0),
                                caption: "CPU",
                                tint: Palette.accent,
                                size: 140
                            )
                            VStack(alignment: .leading, spacing: 10) {
                                SectionTitle(
                                    title: "Load average",
                                    subtitle: "From dumpsys cpuinfo, when available"
                                )
                                if performance.loadAverage.isEmpty {
                                    Text("Not reported by this Android build.")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                } else {
                                    HStack(spacing: 10) {
                                        ForEach(Array(performance.loadAverage.prefix(3).enumerated()), id: \.offset) { index, value in
                                            VStack(spacing: 3) {
                                                Text(String(format: "%.2f", value))
                                                    .font(.system(.title3, design: .rounded).weight(.semibold))
                                                Text(["1 min", "5 min", "15 min"][min(index, 2)])
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                            }
                                            .frame(minWidth: 64)
                                        }
                                    }
                                }
                                LabeledValue(label: "Captured", value: AppFormat.time(performance.capturedAt))
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    .frame(maxWidth: .infinity)

                    Card {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionTitle(title: "Runtime", subtitle: "Since device boot")
                            HStack(spacing: 8) {
                                Image(systemName: "clock.fill")
                                    .foregroundStyle(Palette.teal)
                                Text(AppFormat.uptime(performance.uptimeSeconds))
                                    .font(.system(size: 24, weight: .semibold, design: .rounded))
                            }
                            Divider()
                            LabeledValue(
                                label: "Memory used",
                                value: AppFormat.memoryBytes(performance.memory.usedBytes)
                            )
                            LabeledValue(
                                label: "Memory available",
                                value: AppFormat.memoryBytes(performance.memory.availableBytes)
                            )
                            LabeledValue(
                                label: "Memory total",
                                value: AppFormat.memoryBytes(performance.memory.totalBytes)
                            )
                        }
                    }
                    .frame(width: 280)
                }

                memoryCard(performance)
                charts
                processCard
            } else {
                DeviceRequiredView(title: "Performance data unavailable")
            }
        }
        .navigationTitle("Performance")
    }

    private func memoryCard(_ performance: PerformanceSnapshot) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SectionTitle(title: "Memory", subtitle: "From /proc/meminfo")
                    Spacer()
                    Text(AppFormat.percent(performance.memory.usageFraction * 100, decimals: 1))
                        .font(.system(.title2, design: .rounded).weight(.semibold))
                        .foregroundStyle(Palette.teal)
                }
                UsageBar(
                    fraction: performance.memory.usageFraction,
                    tint: performance.memory.usageFraction > 0.9 ? Palette.rose : Palette.teal,
                    height: 12
                )
                HStack {
                    Text("\(AppFormat.memoryBytes(performance.memory.usedBytes)) used")
                    Spacer()
                    Text("\(AppFormat.memoryBytes(performance.memory.totalBytes)) total")
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                if let swapTotal = performance.memory.swapTotalBytes, let swapFree = performance.memory.swapFreeBytes {
                    Divider()
                    LabeledValue(
                        label: "Swap",
                        value: "\(AppFormat.memoryBytes(swapTotal - swapFree)) used of \(AppFormat.memoryBytes(swapTotal))"
                    )
                }
            }
        }
    }

    private var charts: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(
                    title: "Utilization · recent samples",
                    subtitle: "CPU and memory readings collected locally while the app is open."
                )
                if model.samples.filter({ $0.cpuPercent != nil || $0.memoryUsedBytes != nil }).isEmpty {
                    Text("No utilization samples yet.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 180)
                } else {
                    Chart {
                        ForEach(Array(model.samples.suffix(180))) { point in
                            if let cpu = point.cpuPercent {
                                LineMark(
                                    x: .value("Time", point.timestamp),
                                    y: .value("Percent", cpu)
                                )
                                .foregroundStyle(by: .value("Metric", "CPU"))
                                .interpolationMethod(.monotone)
                            }
                            if let used = point.memoryUsedBytes,
                               let total = point.memoryTotalBytes,
                               total > 0 {
                                LineMark(
                                    x: .value("Time", point.timestamp),
                                    y: .value("Percent", Double(used) / Double(total) * 100)
                                )
                                .foregroundStyle(by: .value("Metric", "Memory"))
                                .interpolationMethod(.monotone)
                            }
                        }
                    }
                    .chartForegroundStyleScale([
                        "CPU": Palette.accent,
                        "Memory": Palette.teal
                    ])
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
                    .frame(height: 200)
                }
            }
        }
    }

    private var processCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    SectionTitle(
                        title: "Processes",
                        subtitle: model.settings.showProcessList
                            ? "Top processes reported by the device. No process is modified or killed."
                            : "Process listing is disabled in Settings."
                    )
                    Spacer()
                    if model.settings.showProcessList {
                        TextField("Filter", text: $processSearch)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 160)
                        Button {
                            Task { await model.loadProcesses(force: true) }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .disabled(model.isLoadingProcesses)
                    }
                }

                if !model.settings.showProcessList {
                    Button("Enable in Settings") {
                        model.selectedSection = .settings
                    }
                } else if model.isLoadingProcesses && model.processes.isEmpty {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Reading process list…")
                            .foregroundStyle(.secondary)
                            .font(.caption)
                    }
                    .frame(maxWidth: .infinity, minHeight: 120)
                } else if filteredProcesses.isEmpty {
                    Text("No processes matched.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 100)
                } else {
                    Table(filteredProcesses) {
                        TableColumn("PID") { process in
                            Text("\(process.pid)")
                                .monospacedDigit()
                        }
                        .width(min: 50, ideal: 64, max: 80)
                        TableColumn("User", value: \.user)
                            .width(min: 70, ideal: 100)
                        TableColumn("Process", value: \.name)
                        TableColumn("CPU") { process in
                            Text(AppFormat.percent(process.cpuPercent, decimals: 1))
                                .monospacedDigit()
                        }
                        .width(min: 50, ideal: 64, max: 80)
                        TableColumn("Memory") { process in
                            Text(AppFormat.percent(process.memoryPercent, decimals: 1))
                                .monospacedDigit()
                        }
                        .width(min: 60, ideal: 72, max: 90)
                    }
                    .frame(minHeight: 260)
                }
            }
        }
    }
}
