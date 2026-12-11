import WidgetKit
import SwiftUI
import GalaxyControlCore

@main
struct GalaxyControlWidgetBundle: WidgetBundle {
    var body: some Widget {
        GalaxyControlWidget()
    }
}

struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: Date(), snapshot: .preview)
    }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        completion(SnapshotEntry(date: Date(), snapshot: SharedStore.loadWidgetSnapshot() ?? .preview))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let entry = SnapshotEntry(date: Date(), snapshot: SharedStore.loadWidgetSnapshot())
        // WidgetKit decides when to refresh; the app writes a fresh snapshot
        // while it is running. This is deliberately not a real-time promise.
        let next = Date().addingTimeInterval(15 * 60)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

struct GalaxyControlWidget: Widget {
    let kind = "GalaxyControlWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SnapshotProvider()) { entry in
            GalaxyControlWidgetView(entry: entry)
        }
        .configurationDisplayName("Galaxy Control")
        .description("Battery, CPU, memory and storage from your Galaxy phone.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct GalaxyControlWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    var body: some View {
        Group {
            if let snapshot = entry.snapshot {
                switch family {
                case .systemSmall:
                    SmallWidgetView(snapshot: snapshot)
                case .systemMedium:
                    MediumWidgetView(snapshot: snapshot)
                default:
                    LargeWidgetView(snapshot: snapshot)
                }
            } else {
                MissingSnapshotView()
            }
        }
        .containerBackground(for: .widget) {
            LinearGradient(
                colors: [
                    WidgetPalette.background,
                    WidgetPalette.background.opacity(0.92)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }
}

private enum WidgetPalette {
    static let accent = Color(red: 0.10, green: 0.52, blue: 0.72)
    static let teal = Color(red: 0.13, green: 0.62, blue: 0.60)
    static let green = Color(red: 0.20, green: 0.65, blue: 0.40)
    static let amber = Color(red: 0.92, green: 0.62, blue: 0.16)
    static let rose = Color(red: 0.82, green: 0.30, blue: 0.35)
    static let background = Color(red: 0.06, green: 0.13, blue: 0.18)
}

private struct SmallWidgetView: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: snapshot.isConnected ? "wifi" : "wifi.slash")
                    .font(.caption2)
                Text(snapshot.deviceName)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 0)
                Circle()
                    .fill(snapshot.isConnected ? WidgetPalette.green : .secondary)
                    .frame(width: 5, height: 5)
            }
            .foregroundStyle(.white.opacity(0.9))

            Spacer(minLength: 0)

            HStack(spacing: 10) {
                BatteryRing(level: snapshot.batteryLevel, isCharging: snapshot.isCharging, size: 66)
                VStack(alignment: .leading, spacing: 3) {
                    if let cpu = snapshot.cpuPercent {
                        metric("CPU", String(format: "%.0f%%", cpu), tint: WidgetPalette.accent)
                    }
                    if let fraction = snapshot.memoryUsageFraction {
                        metric("RAM", String(format: "%.0f%%", fraction * 100), tint: WidgetPalette.teal)
                    }
                }
                Spacer(minLength: 0)
            }

            Spacer(minLength: 0)

            Text(snapshot.isConnected ? snapshot.connectionLabel : "Offline")
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.55))
                .lineLimit(1)
        }
        .padding(2)
    }

    private func metric(_ label: String, _ value: String, tint: Color) -> some View {
        HStack(spacing: 3) {
            Text(label)
                .font(.system(size: 8, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
            Text(value)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(tint)
        }
    }
}

private struct MediumWidgetView: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HeaderView(snapshot: snapshot)
            HStack(alignment: .center, spacing: 16) {
                BatteryRing(level: snapshot.batteryLevel, isCharging: snapshot.isCharging, size: 82)
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        WidgetMetric(
                            title: "CPU",
                            value: snapshot.cpuPercent.map { String(format: "%.0f%%", $0) } ?? "—",
                            tint: WidgetPalette.accent
                        )
                        WidgetMetric(
                            title: "Memory",
                            value: snapshot.memoryUsageFraction.map { String(format: "%.0f%%", $0 * 100) } ?? "—",
                            tint: WidgetPalette.teal
                        )
                    }
                    HStack(spacing: 8) {
                        WidgetMetric(
                            title: "Storage",
                            value: snapshot.storageUsageFraction.map { String(format: "%.0f%%", $0 * 100) } ?? "—",
                            tint: WidgetPalette.accent
                        )
                        WidgetMetric(
                            title: "Uptime",
                            value: uptimeText,
                            tint: WidgetPalette.amber
                        )
                    }
                }
            }
            Text("Updated \(snapshot.updatedAt.formatted(date: .omitted, time: .shortened))")
                .font(.system(size: 9))
                .foregroundStyle(.white.opacity(0.45))
        }
        .padding(2)
    }

    private var uptimeText: String {
        guard let seconds = snapshot.uptimeSeconds else { return "—" }
        let total = Int(seconds)
        let days = total / 86_400
        let hours = (total % 86_400) / 3_600
        if days > 0 { return "\(days)d \(hours)h" }
        let minutes = (total % 3_600) / 60
        return hours > 0 ? "\(hours)h \(minutes)m" : "\(minutes)m"
    }
}

private struct LargeWidgetView: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HeaderView(snapshot: snapshot, large: true)
            Divider().overlay(.white.opacity(0.12))

            HStack(alignment: .center, spacing: 20) {
                BatteryRing(level: snapshot.batteryLevel, isCharging: snapshot.isCharging, size: 104)
                VStack(alignment: .leading, spacing: 6) {
                    Text(snapshot.isCharging ? "Charging" : (snapshot.isConnected ? "On battery" : "Disconnected"))
                        .font(.headline)
                        .foregroundStyle(.white)
                    if let model = snapshot.model {
                        Text(model)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    if let android = snapshot.androidVersion {
                        Text("Android \(android)")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.45))
                    }
                    Text(snapshot.connectionLabel)
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(WidgetPalette.accent.opacity(0.22), in: Capsule())
                        .foregroundStyle(WidgetPalette.accent)
                }
                Spacer()
            }

            VStack(spacing: 10) {
                UsageRow(
                    title: "Memory",
                    value: snapshot.memoryUsageFraction,
                    detail: memoryDetail,
                    tint: WidgetPalette.teal
                )
                UsageRow(
                    title: "Storage",
                    value: snapshot.storageUsageFraction,
                    detail: storageDetail,
                    tint: WidgetPalette.accent
                )
            }

            HStack(spacing: 10) {
                WidgetMetric(
                    title: "CPU",
                    value: snapshot.cpuPercent.map { String(format: "%.1f%%", $0) } ?? "—",
                    tint: WidgetPalette.accent
                )
                WidgetMetric(
                    title: "Uptime",
                    value: uptimeText,
                    tint: WidgetPalette.amber
                )
            }

            Spacer(minLength: 0)

            HStack {
                Text("Updated \(snapshot.updatedAt.formatted(date: .omitted, time: .shortened))")
                Spacer()
                Text("Open Galaxy Control to refresh")
            }
            .font(.system(size: 9))
            .foregroundStyle(.white.opacity(0.4))
        }
        .padding(2)
    }

    private var memoryDetail: String {
        guard let used = snapshot.memoryUsedBytes, let total = snapshot.memoryTotalBytes else { return "—" }
        return "\(bytes(used)) of \(bytes(total))"
    }

    private var storageDetail: String {
        guard let used = snapshot.storageUsedBytes, let total = snapshot.storageTotalBytes else { return "—" }
        return "\(bytes(used)) of \(bytes(total))"
    }

    private var uptimeText: String {
        guard let seconds = snapshot.uptimeSeconds else { return "—" }
        let total = Int(seconds)
        let days = total / 86_400
        let hours = (total % 86_400) / 3_600
        if days > 0 { return "\(days)d \(hours)h" }
        let minutes = (total % 3_600) / 60
        return hours > 0 ? "\(hours)h \(minutes)m" : "\(minutes)m"
    }

    private func bytes(_ value: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
    }
}

private struct HeaderView: View {
    let snapshot: WidgetSnapshot
    var large = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: snapshot.isConnected ? "iphone.gen3" : "iphone.slash")
                .foregroundStyle(snapshot.isConnected ? WidgetPalette.accent : .white.opacity(0.5))
                .font(large ? .title3 : .caption)
            VStack(alignment: .leading, spacing: 1) {
                Text(snapshot.deviceName)
                    .font(large ? .title3.weight(.semibold) : .caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if large {
                    Text("Galaxy Control")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.45))
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                Circle()
                    .fill(snapshot.isConnected ? WidgetPalette.green : .white.opacity(0.3))
                    .frame(width: 6, height: 6)
                Text(snapshot.isConnected ? snapshot.connectionLabel : "Offline")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.65))
            }
        }
    }
}

private struct WidgetMetric: View {
    let title: String
    let value: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.white.opacity(0.5))
            Text(value)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct UsageRow: View {
    let title: String
    let value: Double?
    let detail: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.75))
                Spacer()
                Text(value.map { String(format: "%.0f%%", $0 * 100) } ?? "—")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(tint)
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.1))
                    if let value {
                        Capsule()
                            .fill(tint)
                            .frame(width: max(0, min(1, value)) * geometry.size.width)
                    }
                }
            }
            .frame(height: 6)
            Text(detail)
                .font(.system(size: 9))
                .foregroundStyle(.white.opacity(0.4))
        }
    }
}

private struct BatteryRing: View {
    let level: Int?
    let isCharging: Bool
    let size: CGFloat

    private var fraction: Double {
        Double(max(0, min(100, level ?? 0))) / 100
    }

    private var tint: Color {
        guard let level else { return .white.opacity(0.4) }
        if level <= 15 { return WidgetPalette.rose }
        if level <= 30 { return WidgetPalette.amber }
        return WidgetPalette.teal
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(.white.opacity(0.1), lineWidth: 8)
            Circle()
                .trim(from: 0, to: max(0.001, fraction))
                .stroke(tint, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 1) {
                Text(level.map { "\($0)%" } ?? "—")
                    .font(.system(size: size * 0.22, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                if isCharging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: size * 0.11))
                        .foregroundStyle(WidgetPalette.green)
                }
            }
        }
        .frame(width: size, height: size)
    }
}

private struct MissingSnapshotView: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "iphone.gen3")
                .font(.title2)
                .foregroundStyle(WidgetPalette.accent)
            Text("Open Galaxy Control to sync")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
            Text("Widget data is written locally to the App Group while the app is running.")
                .font(.system(size: 9))
                .foregroundStyle(.white.opacity(0.5))
                .multilineTextAlignment(.center)
        }
        .padding(4)
    }
}

private extension WidgetSnapshot {
    static var preview: WidgetSnapshot {
        WidgetSnapshot(
            deviceName: "Galaxy A36",
            model: "SM-A366B",
            androidVersion: "15",
            connectionLabel: "Wi-Fi",
            isConnected: true,
            batteryLevel: 78,
            isCharging: true,
            cpuPercent: 12.4,
            memoryUsedBytes: 4_100_000_000,
            memoryTotalBytes: 8_000_000_000,
            storageUsedBytes: 78_000_000_000,
            storageTotalBytes: 128_000_000_000,
            uptimeSeconds: 184_000,
            lastConnection: Date(),
            updatedAt: Date()
        )
    }
}
