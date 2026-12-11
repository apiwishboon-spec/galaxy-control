import SwiftUI
import GalaxyControlCore

struct PairingSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var pairEndpoint = ""
    @State private var pairCode = ""
    @State private var connectEndpoint = ""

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
                            SectionTitle(
                                title: "Pairing code",
                                subtitle: "Use the IP address, port and six-digit code shown under Wireless debugging → Pair device with pairing code."
                            )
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

                                if model.pairingState.isBusy {
                                    ProgressView().controlSize(.small)
                                }

                                Button("Discover Services") {
                                    Task { await model.refreshMdns() }
                                }
                                .disabled(model.isDiscovering)

                                Spacer()
                            }
                            stateView
                        }
                    }

                    discoveredServices
                    manualConnect
                    trustedDevices

                    Text("QR pairing is not implemented because its payload format has not been verified against this phone. The pairing-code flow above uses the official adb pair command and does not invent a QR format.")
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
        }
        .interactiveDismissDisabled(model.pairingState.isBusy)
    }

    private var instructions: some View {
        Card {
            VStack(alignment: .leading, spacing: 7) {
                Label("On the phone", systemImage: "iphone")
                    .font(.subheadline.weight(.semibold))
                Text("1. Connect the phone and Mac to the same Wi-Fi network.")
                Text("2. Open Settings → Developer options → Wireless debugging and turn it on.")
                Text("3. Tap Pair device with pairing code. Keep that screen open while pairing.")
                Text("4. Enter the address and code here. The temporary code is never saved.")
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
