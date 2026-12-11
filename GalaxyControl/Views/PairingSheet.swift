import SwiftUI
import GalaxyControlCore

struct PairingSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var pairEndpoint = ""
    @State private var pairCode = ""
    @State private var connectEndpoint = ""
    @State private var mode: Mode = .qr

    private enum Mode: String, CaseIterable, Identifiable {
        case qr = "QR code"
        case code = "Pairing code"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center) {
                PageHeader(
                    title: "Pair Over Wi-Fi",
                    subtitle: "Authenticated wireless debugging for your Galaxy phone.",
                    systemImage: "wifi.badge.plus"
                )
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .disabled(model.pairingState.isBusy)
            }
            .padding(20)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    instructions

                    Card {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                SectionTitle(
                                    title: "Pair a device",
                                    subtitle: mode == .qr
                                        ? "Scan with your phone for the easiest setup. Pairing code is available as a fallback."
                                        : "Use the IP address, port and six-digit code shown on the phone."
                                )
                                Spacer()
                                Picker("Mode", selection: $mode) {
                                    ForEach(Mode.allCases) { m in
                                        Text(m.rawValue).tag(m)
                                    }
                                }
                                .pickerStyle(.segmented)
                                .frame(width: 220)
                            }

                            if mode == .qr {
                                qrPairingCard
                            } else {
                                codePairingCard
                            }
                            stateView
                        }
                    }

                    discoveredServices
                    manualConnect
                    trustedDevices

                    Text("QR pairing uses the Android wireless-debugging QR format (WIFI:T:ADB;S:...;P:...;;) and pairs through adb. If it doesn't work on your device/Android version, use the Pairing code tab.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(20)
            }
        }
        .frame(width: 620, height: 680)
        .task {
            await model.refreshMdns()
            if pairEndpoint.isEmpty, let service = model.mdnsServices.first(where: \.isPairingService) {
                pairEndpoint = service.endpoint
            }
            if mode == .qr, !model.qrPairing.isActive {
                model.startQrPairing()
            }
        }
        .onChange(of: mode) { _, newMode in
            if newMode == .qr {
                if !model.qrPairing.isActive { model.startQrPairing() }
            } else {
                model.stopQrPairing(message: "Switched to pairing code.")
            }
        }
        .onDisappear {
            if model.qrPairing.isActive {
                model.stopQrPairing(message: "QR pairing stopped.")
            }
        }
        .interactiveDismissDisabled(model.pairingState.isBusy)
    }

    @ViewBuilder
    private var qrPairingCard: some View {
        HStack(alignment: .top, spacing: 18) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.white)
                if let data = model.qrPairing.imageData, let image = NSImage(data: data) {
                    Image(nsImage: image)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .padding(10)
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "qrcode")
                            .font(.system(size: 34))
                            .foregroundStyle(.secondary)
                        Text("QR not generated")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(width: 170, height: 170)
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )

            VStack(alignment: .leading, spacing: 10) {
                Label(model.qrPairing.status, systemImage: model.qrPairing.isActive ? "qrcode.viewfinder" : "qrcode")
                    .font(.caption)
                    .foregroundStyle(model.qrPairing.isActive ? Palette.teal : .secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if model.qrPairing.isActive {
                    Text("On your phone: Developer options → Wireless debugging → **Pair device with QR code**, then scan this QR.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Generate a code, then scan it from the phone’s Wireless debugging screen. Your Mac will pair automatically when it sees the phone.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 8) {
                    if model.qrPairing.isActive {
                        Button {
                            model.stopQrPairing()
                        } label: {
                            Label("Stop", systemImage: "stop.fill")
                        }
                        .controlSize(.small)

                        ProgressView().controlSize(.small)
                        Text("Listening…")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } else {
                        Button {
                            model.startQrPairing()
                        } label: {
                            Label("Show QR code", systemImage: "qrcode")
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }

                    Button("Discover Services") {
                        Task { await model.refreshMdns() }
                    }
                    .controlSize(.small)
                    .disabled(model.isDiscovering)
                }
            }
        }
    }

    @ViewBuilder
    private var codePairingCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                TextField("192.168.1.42:37123", text: $pairEndpoint)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                TextField("6-digit code", text: $pairCode)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                    .frame(width: 130)
            }
            HStack {
                Button {
                    Task {
                        await model.pair(endpoint: pairEndpoint, code: pairCode)
                        pairCode = ""
                    }
                } label: {
                    Label("Pair Device", systemImage: "lock.shield")
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.pairingState.isBusy || pairEndpoint.isEmpty || pairCode.isEmpty)

                if model.pairingState.isBusy && !model.qrPairing.isActive {
                    ProgressView().controlSize(.small)
                }

                Button("Discover Services") {
                    Task { await model.refreshMdns() }
                }
                .disabled(model.isDiscovering)

                Spacer()
            }
        }
    }

    private var instructions: some View {
        Card {
            VStack(alignment: .leading, spacing: 7) {
                Label("On the phone", systemImage: "iphone")
                    .font(.subheadline.weight(.semibold))
                Text("1. Connect the phone and Mac to the same Wi‑Fi network.")
                Text("2. Open Settings → Developer options → Wireless debugging and turn it on.")
                if mode == .qr {
                    Text("3. Tap **Pair device with QR code** and scan the code shown here.")
                    Text("4. Keep this window open — Galaxy Control will pair automatically.")
                } else {
                    Text("3. Tap **Pair device with pairing code**. Keep that screen open.")
                    Text("4. Enter the address and code here. The temporary code is never saved.")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var stateView: some View {
        switch model.pairingState {
        case .idle:
            EmptyView()
        case .pairing:
            Text("Contacting the phone…")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .success(let message):
            Label(message, systemImage: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(Palette.green)
        case .failure(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(Palette.rose)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var discoveredServices: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    SectionTitle(
                        title: "Discovered services",
                        subtitle: "From adb mdns services. Discovery can take a few seconds."
                    )
                    Spacer()
                    if model.isDiscovering {
                        ProgressView().controlSize(.small)
                    }
                }
                if model.mdnsServices.isEmpty {
                    Text("No wireless debugging services found.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(model.mdnsServices) { service in
                        HStack(spacing: 8) {
                            Image(systemName: service.isPairingService ? "lock.shield" : "wifi")
                                .foregroundStyle(service.isPairingService ? Palette.amber : Palette.teal)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(service.name)
                                    .font(.caption)
                                    .lineLimit(1)
                                Text(service.endpoint)
                                    .font(.system(.caption2, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if service.isPairingService {
                                Button("Use for Pairing") {
                                    pairEndpoint = service.endpoint
                                }
                                .font(.caption)
                            } else {
                                Button("Connect") {
                                    Task { await model.connect(endpoint: service.endpoint) }
                                }
                                .font(.caption)
                            }
                        }
                    }
                }
                if let error = model.mdnsError {
                    Text(error)
                        .font(.caption2)
                        .foregroundStyle(Palette.rose)
                        .lineLimit(2)
                }
            }
        }
    }

    private var manualConnect: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(
                    title: "Already paired?",
                    subtitle: "Connect with the wireless debugging address. Trusted devices can reconnect automatically."
                )
                HStack {
                    TextField("192.168.1.42:37123", text: $connectEndpoint)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.body, design: .monospaced))
                    Button("Connect") {
                        Task { await model.connect(endpoint: connectEndpoint) }
                    }
                    .disabled(model.isConnecting || connectEndpoint.isEmpty)
                }
            }
        }
    }

    private var trustedDevices: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle(title: "Trusted devices", subtitle: "These are remembered on this Mac.")
                if model.trustedDevices.isEmpty {
                    Text("None yet.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(model.trustedDevices) { trusted in
                        HStack {
                            Image(systemName: trusted.isWireless ? "wifi" : "cable.connector")
                                .foregroundStyle(Palette.accent)
                            Text(trusted.displayName)
                                .font(.subheadline)
                            Spacer()
                            Text(trusted.endpoint ?? trusted.lastSerial)
                                .font(.system(.caption2, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            if let endpoint = trusted.endpoint, trusted.isWireless {
                                Button("Connect") {
                                    Task { await model.connect(endpoint: endpoint) }
                                }
                                .font(.caption)
                            }
                        }
                    }
                }
            }
        }
    }
}
