import SwiftUI
import Charts
import GalaxyControlCore

struct BatteryView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        PageScroll {
            PageHeader(
                title: "Battery",
                subtitle: "Live readings from dumpsys battery, plus locally stored samples.",
                systemImage: "battery.75percent"
            )

            if let battery = model.battery, model.isConnected {
                HStack(alignment: .top, spacing: 16) {
                    Card {
                        HStack(spacing: 24) {
                            RingMetric(
                                fraction: Double(battery.percentage) / 100.0,
                                value: "\(battery.percentage)%",
                                caption: battery.status.label,
                                tint: battery.percentage <= model.settings.lowBatteryThreshold
                                    ? Palette.amber
                                    : Palette.teal,
                                size: 150
                            )
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(spacing: 8) {
                                    StatusBadge(
                                        text: battery.status.label,
                                        tint: battery.status.isCharging ? Palette.green : Palette.accent,
                                        systemImage: battery.status.symbolName
                                    )
                                    StatusBadge(
                                        text: battery.powerSource.label,
                                        tint: Palette.teal,
                                        systemImage: battery.powerSource.symbolName
                                    )
                                }
                                LabeledValue(label: "Level", value: "\(battery.level) / \(battery.scale)")
                                LabeledValue(label: "Technology", value: battery.technology ?? "—")
                                LabeledValue(label: "Read at", value: AppFormat.time(battery.capturedAt))
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    .frame(maxWidth: .infinity)

                    Card {
                        VStack(alignment: .leading, spacing: 8) {
                            SectionTitle(title: "Low battery alert")
                            Text("A local notification is sent when the battery falls to \(model.settings.lowBatteryThreshold)% while discharging.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Link(destination: URL(string: "x-apple.systempreferences:com.apple.preference.notifications")!) {
                                Label("System Notification Settings", systemImage: "bell.badge")
                                    .font(.caption)
                            }
                        }
                    }
                    .frame(width: 250)
                }

                MetricGrid {
                    StatTile(
                        title: "Temperature",
                        value: AppFormat.temperature(battery.temperatureCelsius),
                        detail: "Battery sensor",
                        systemImage: "thermometer.medium",
                        tint: battery.temperatureCelsius.map { $0 > 40 ? Palette.rose : Palette.teal } ?? Palette.teal
                    )
                    StatTile(
                        title: "Voltage",
                        value: AppFormat.voltage(battery.voltageVolts),
                        detail: "Current terminal voltage",
                        systemImage: "bolt",
                        tint: Palette.accent
                    )
                    StatTile(
                        title: "Current",
                        value: AppFormat.current(battery.currentAmps),
                        detail: (battery.currentAmps ?? 0) < 0 ? "Discharging" : "Charging or idle",
                        systemImage: "waveform.path.ecg",
                        tint: Palette.teal
                    )
                    StatTile(
                        title: "Charge counter",
                        value: battery.chargeCounterMilliampHours.map { String(format: "%.0f mAh", $0) } ?? "—",
                        detail: "Reported estimate, not design capacity",
                        systemImage: "battery.100percent.bolt",
                        tint: Palette.accent
                    )
                    StatTile(
                        title: "Power source",
                        value: battery.powerSource.label,
                        detail: battery.status.isCharging ? "Charging" : "Not charging",
                        systemImage: battery.powerSource.symbolName,
                        tint: Palette.amber
                    )
                    StatTile(
                        title: "Samples stored",
                        value: "\(model.samples.count)",
                        detail: "Last 6 hours in memory",
                        systemImage: "chart.xyaxis.line",
                        tint: Palette.teal
                    )
                }

                batteryChart
                dischargeNote
            } else {
                DeviceRequiredView(title: "Battery data unavailable")
            }
        }
        .navigationTitle("Battery")
    }

    private var batteryChart: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(
                    title: "Battery level · last 6 hours",
                    subtitle: "One local sample per polling cycle. Charts are illustrative of stored readings, not a forecast."
                )
                if model.samples.isEmpty {
                    Text("No samples yet. Leave the app open for a few polling cycles.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 180)
                } else {
                    Chart(Array(model.samples.suffix(360))) { point in
                        if let level = point.batteryLevel {
                            AreaMark(
                                x: .value("Time", point.timestamp),
                                y: .value("Battery", level)
                            )
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [Palette.teal.opacity(0.30), Palette.teal.opacity(0.02)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .interpolationMethod(.monotone)
                            LineMark(
                                x: .value("Time", point.timestamp),
                                y: .value("Battery", level)
                            )
                            .foregroundStyle(Palette.teal)
                            .interpolationMethod(.monotone)
                            .lineStyle(StrokeStyle(lineWidth: 2))
                        }
                    }
                    .chartYScale(domain: 0...100)
                    .chartYAxis {
                        AxisMarks(values: [0, 20, 40, 60, 80, 100]) { value in
                            AxisGridLine()
                            AxisValueLabel {
                                if let number = value.as(Int.self) {
                                    Text("\(number)%")
                                }
                            }
                        }
                    }
                    .chartXAxis {
                        AxisMarks(values: .automatic(desiredCount: 5)) { _ in
                            AxisGridLine()
                            AxisValueLabel(format: .dateTime.hour().minute())
                        }
                    }
                    .frame(height: 220)
                }
            }
        }
    }

    private var dischargeNote: some View {
        Card {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "info.circle")
                    .foregroundStyle(Palette.accent)
                VStack(alignment: .leading, spacing: 4) {
                    Text("About these readings")
                        .font(.subheadline.weight(.semibold))
                    Text("Battery level, voltage, current and temperature are reported by Android through ADB. Galaxy Control does not estimate battery health, capacity, or remaining time, and it does not infer usage from notification or clipboard content.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
