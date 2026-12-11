import SwiftUI
import GalaxyControlCore

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @State private var columnVisibility = NavigationSplitViewVisibility.all

    var body: some View {
        @Bindable var model = model

        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView(selection: $model.selectedSection)
                .navigationSplitViewColumnWidth(min: 205, ideal: 228, max: 270)
        } detail: {
            DetailRouter()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .tint(Palette.accent)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            StatusBarView()
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                DevicePicker()
            }
            ToolbarItemGroup(placement: .primaryAction) {
                ActivityIndicators()
                Button {
                    Task { await model.refreshAll(userInitiated: true) }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .help("Refresh device information (⌘R)")
                .disabled(model.isRefreshing || model.adb == nil)

                QuickActionsMenu()

                Button {
                    model.showPairingSheet = true
                } label: {
                    Label("Pair", systemImage: "wifi.badge.plus")
                }
                .help("Pair a device over Wi-Fi")
            }
        }
        .sheet(isPresented: $model.showPairingSheet) {
            PairingSheet()
                .environment(model)
        }
        .overlay(alignment: .top) {
            if let notice = model.notice {
                InlineNotice(kind: notice.kind, title: notice.title, message: notice.message)
                    .frame(maxWidth: 480)
                    .padding(.top, 12)
                    .padding(.horizontal, 20)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .shadow(color: .black.opacity(0.12), radius: 12, y: 6)
                    .onTapGesture { model.notice = nil }
                    .animation(.easeInOut(duration: 0.2), value: notice.id)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: model.notice?.id)
    }
}

struct SidebarView: View {
    @Binding var selection: SidebarSection
    @Environment(AppModel.self) private var model

    private let groups: [(String, [SidebarSection])] = [
        ("Device", [.overview, .device, .battery, .performance, .storage, .notifications]),
        ("Control", [.screenControl, .fileTransfer]),
        ("History", [.activity]),
        ("Galaxy Control", [.settings])
    ]

    var body: some View {
        List(selection: $selection) {
            ForEach(groups, id: \.0) { group in
                Section(group.0) {
                    ForEach(group.1) { section in
                        Label {
                            HStack {
                                Text(section.title)
                                Spacer()
                                if section == .activity, !model.events.isEmpty {
                                    Text("\(model.events.count)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        } icon: {
                            Image(systemName: section.systemImage)
                        }
                        .tag(section)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            SidebarFooter()
        }
    }
}

struct SidebarFooter: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            HStack(spacing: 8) {
                Image(systemName: model.isConnected ? "checkmark.circle.fill" : "circle.dashed")
                    .foregroundStyle(model.isConnected ? Palette.green : Color.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.isConnected ? model.activeDeviceName : "No device connected")
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                    Text(model.isConnected ? model.activeConnectionLabel : "Waiting for adb")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if model.isMirroringActive {
                    Image(systemName: "rectangle.on.rectangle.fill")
                        .foregroundStyle(Palette.accent)
                        .help("Screen control is active")
                }
                if model.isRecordingActive {
                    Image(systemName: "record.circle")
                        .foregroundStyle(Palette.rose)
                        .help("Screen recording is active")
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
        }
        .background(.bar)
    }
}

struct DevicePicker: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Menu {
            if model.devices.isEmpty {
                Text("No devices found")
            }
            ForEach(model.devices) { device in
                Button {
                    model.select(serial: device.serial)
                } label: {
                    Label {
                        Text("\(device.displayName) — \(device.state.label) (\(device.connection.label))")
                    } icon: {
                        Image(systemName: device.connection.symbolName)
                    }
                }
            }
            Divider()
            Button("Refresh Devices") {
                Task { await model.refreshAll(userInitiated: true) }
            }
            Button("Pair Over Wi-Fi…") {
                model.showPairingSheet = true
            }
            if model.adb != nil {
                Button("Restart ADB Server") {
                    Task { await model.restartAdbServer() }
                }
            }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: model.activeDevice?.connection.symbolName ?? "iphone")
                    .foregroundStyle(model.isConnected ? Palette.accent : Color.secondary)
                VStack(alignment: .leading, spacing: 0) {
                    Text(model.isConnected ? model.activeDeviceName : "No Device")
                        .font(.caption.weight(.semibold))
                    Text(model.isConnected ? model.activeConnectionLabel : "Disconnected")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 4)
        }
        .menuStyle(.borderlessButton)
        .frame(minWidth: 126, minHeight: 28, alignment: .leading)
    }
}

struct ActivityIndicators: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 10) {
            if model.isMirroringActive {
                Label("Mirroring", systemImage: "rectangle.on.rectangle.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Palette.accent)
                    .help("scrcpy is mirroring the screen")
            }
            if model.isRecordingActive {
                Label(model.recordings.elapsedText, systemImage: "record.circle")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Palette.rose)
                    .help("Screen recording is active")
            }
            if model.transfers.hasActiveTransfers {
                Label("Transferring", systemImage: "arrow.left.arrow.right")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Palette.teal)
            }
        }
        .frame(minWidth: 1, minHeight: 22)
    }
}

struct QuickActionsMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Menu {
            ForEach(model.availableQuickActions) { action in
                Button {
                    model.performQuickAction(action)
                } label: {
                    Label(action.title, systemImage: action.systemImage)
                }
                .disabled(action.requiresDevice && !model.isConnected)
            }
        } label: {
            Label("Quick Actions", systemImage: "bolt.fill")
        }
        .help("Quick Actions")
    }
}

struct StatusBarView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: 5) {
                Circle()
                    .fill(model.isConnected ? Palette.green : Color.secondary.opacity(0.5))
                    .frame(width: 7, height: 7)
                Text(model.deviceStateLabel)
                    .font(.caption)
            }

            Divider().frame(height: 12)

            HStack(spacing: 4) {
                Image(systemName: "terminal")
                Text(adbLabel)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .help(model.adbStatus.label)

            if let version = model.adbVersion {
                Text(version)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }

            Spacer()

            if let error = model.connectionError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(Palette.rose)
                    .lineLimit(1)
                    .help(error)
            }

            if let widgetError = model.widgetError {
                Label("Widget cache unavailable", systemImage: "square.grid.2x2")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .help(widgetError)
            }

            Text("Updated \(AppFormat.relative(model.lastUpdated))")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .frame(height: 26)
        .background(.bar)
        .overlay(alignment: .top) {
            Divider()
        }
    }

    private var adbLabel: String {
        if model.adb == nil { return "adb not found" }
        switch model.adbStatus {
        case .checking: return "Checking adb…"
        case .ready: return "adb ready"
        case .missing: return "adb missing"
        case .error: return "adb error"
        }
    }
}

struct DetailRouter: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        switch model.selectedSection {
        case .overview:
            OverviewView()
        case .device:
            DeviceView()
        case .battery:
            BatteryView()
        case .performance:
            PerformanceView()
        case .storage:
            StorageView()
        case .notifications:
            NotificationsView()
        case .screenControl:
            ScreenControlView()
        case .fileTransfer:
            FileTransferView()
        case .activity:
            ActivityView()
        case .settings:
            SettingsView()
        }
    }
}
