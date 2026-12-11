import SwiftUI
import GalaxyControlCore

struct DeviceView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        PageScroll {
            PageHeader(
                title: "Device",
                subtitle: "Identity, connection details and trusted devices.",
                systemImage: "iphone"
            )

            if model.hasUnauthorizedDevice {
                InlineNotice(
                    kind: .info,
                    title: "Authorization required",
                    message: "Unlock the phone and accept the USB debugging prompt. The device will remain unusable until you do."
                )
            }

            if let device = model.activeDevice {
                connectionCard(device)
                if model.details != nil {
                    identityCard
                    displayCard
                } else if model.isConnected {
                    Card {
                        HStack(spacing: 10) {
                            ProgressView().controlSize(.small)
                            Text("Reading device properties…")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } else {
                DeviceRequiredView(title: "No device selected")
            }

            trustedDevicesCard
            setupCard
        }
        .navigationTitle("Device")
    }

    private func connectionCard(_ device: DeviceSummary) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Image(systemName: device.connection.symbolName)
                                .foregroundStyle(Palette.accent)
                            Text(device.displayName)
                                .font(.title3.weight(.semibold))
                        }
                        HStack(spacing: 8) {
                            DeviceStatusBadge(device: device)
                            StatusBadge(text: device.connection.label, tint: Palette.accent)
                            if model.isActiveDeviceRemembered {
                                StatusBadge(text: "Trusted", tint: Palette.teal, systemImage: "checkmark.shield")
                            }
                        }
                    }
                    Spacer()
                    HStack(spacing: 8) {
                        if device.connection == .wireless {
                            Button("Disconnect") {
                                Task { await model.disconnectWirelessDevice(device) }
                            }
                        }
                        Button("Remember Device") {
                            model.rememberActiveDevice()
                        }
                        .disabled(!model.isConnected)
                        Button("Pair Another…") {
                            model.showPairingSheet = true
                        }
                    }
                }

                Divider()

                VStack(spacing: 8) {
                    LabeledValue(label: "Serial", value: device.serial, monospaced: true)
                    if let transport = device.transportID {
                        LabeledValue(label: "Transport ID", value: transport, monospaced: true)
                    }
                    if let modelName = device.model {
                        LabeledValue(label: "Model", value: modelName)
                    }
                    if let product = device.product {
                        LabeledValue(label: "Product", value: product)
                    }
                    if let endpoint = device.wirelessEndpoint {
                        LabeledValue(label: "Wireless endpoint", value: endpoint, monospaced: true)
                    }
                    LabeledValue(label: "Connection", value: device.connection.label)
                    if let last = model.lastConnectionDate {
                        LabeledValue(label: "Connected at", value: AppFormat.dateTime(last))
                    }
                }
            }
        }
    }

    private var identityCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "Identity", subtitle: "Read-only properties from getprop.")
                if let details = model.details {
                    LazyVGrid(
                        columns: [GridItem(.flexible(), alignment: .topLeading), GridItem(.flexible(), alignment: .topLeading)],
                        alignment: .leading,
                        spacing: 10
                    ) {
                        detail("Manufacturer", details.manufacturer)
                        detail("Brand", details.brand)
                        detail("Model", details.model)
                        detail("Device", details.device)
                        detail("Product", details.product)
                        detail("Hardware", details.hardware)
                        detail("Board", details.board)
                        detail("Serial number", details.serialNumber)
                        detail("Android", details.androidVersionText)
                        detail("SDK", details.sdkInt.map(String.init))
                        detail("Security patch", details.securityPatch)
                        detail("Build ID", details.buildID)
                        detail("Build type", details.buildType)
                        detail("Build tags", details.buildTags)
                        detail("ABI", details.abi)
                        detail("Baseband", details.baseband)
                        detail("Debuggable", details.isDebuggable.map { $0 ? "Yes" : "No" })
                        detail("Fingerprint", details.buildFingerprint)
                    }
                }
            }
        }
    }

    private var displayCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "Display", subtitle: "Physical and overridden resolution from wm size / density.")
                if let display = model.details?.display {
                    MetricGrid(minimum: 180) {
                        StatTile(
                            title: "Effective resolution",
                            value: AppFormat.resolution(width: display.effectiveWidth, height: display.effectiveHeight),
                            detail: display.overrideWidth != nil ? "Override active" : "Physical",
                            systemImage: "rectangle.inset.filled",
                            tint: Palette.accent
                        )
                        StatTile(
                            title: "Density",
                            value: display.effectiveDensityDPI.map { "\($0) dpi" } ?? "—",
                            detail: display.overrideDensityDPI != nil ? "Override active" : "Physical",
                            systemImage: "circle.grid.3x3",
                            tint: Palette.teal
                        )
                    }
                }
            }
        }
    }

    private var trustedDevicesCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SectionTitle(
                        title: "Trusted devices",
                        subtitle: "Only devices you explicitly remember are reconnected. Pairing codes are never stored."
                    )
                    Spacer()
                    Button {
                        model.showPairingSheet = true
                    } label: {
                        Label("Add", systemImage: "plus")
                    }
                }

                if model.trustedDevices.isEmpty {
                    Text("No trusted devices. Connect a device and choose Remember Device.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 8)
                } else {
                    ForEach(model.trustedDevices) { trusted in
                        HStack(alignment: .center, spacing: 12) {
                            Image(systemName: trusted.isWireless ? "wifi" : "cable.connector")
                                .foregroundStyle(Palette.accent)
                                .frame(width: 22)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(trusted.displayName)
                                    .font(.subheadline.weight(.medium))
                                Text([trusted.model, trusted.endpoint ?? trusted.lastSerial]
                                    .compactMap { $0 }
                                    .joined(separator: " · "))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            if let endpoint = trusted.endpoint, trusted.isWireless {
                                Button("Connect") {
                                    Task { await model.connect(endpoint: endpoint) }
                                }
                                .disabled(model.isConnecting)
                            }
                            Toggle("Auto", isOn: Binding(
                                get: { trusted.autoReconnect },
                                set: { model.setAutoReconnect($0, for: trusted) }
                            ))
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                            .labelsHidden()
                            .help("Reconnect this device automatically when it appears on the network")
                            Button(role: .destructive) {
                                model.forgetTrustedDevice(trusted)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                            .help("Forget this device")
                        }
                        if trusted.id != model.trustedDevices.last?.id {
                            Divider()
                        }
                    }
                }
            }
        }
    }

    private var setupCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "Connect your Galaxy A36", subtitle: "USB is best for first-time setup.")
                VStack(alignment: .leading, spacing: 8) {
                    setupStep(1, "On the phone, open Settings → About phone → Software information and tap Build number seven times.")
                    setupStep(2, "Open Settings → Developer options and enable USB debugging.")
                    setupStep(3, "Connect the phone over USB and tap Allow on the debugging prompt.")
                    setupStep(4, "For wireless debugging, enable Wireless debugging in Developer options, then use Pair Over Wi-Fi.")
                }
                Text("Galaxy Control never enables ADB over TCP on a public interface, never uses root, and never silently collects notification content.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func setupStep(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(number)")
                .font(.caption2.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 18, height: 18)
                .background(Palette.accent, in: Circle())
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func detail(_ label: String, _ value: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value?.isEmpty == false ? value! : "—")
                .font(.callout)
                .textSelection(.enabled)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
