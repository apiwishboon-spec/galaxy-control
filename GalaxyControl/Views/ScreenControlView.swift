import SwiftUI
import AppKit
import GalaxyControlCore

struct ScreenControlView: View {
    @Environment(AppModel.self) private var model

    private var scrcpyFailure: String? {
        if case .failed(let message) = model.scrcpy.status { return message }
        if case .notConfigured = model.scrcpy.status {
            return "scrcpy was not found. Install it with Homebrew or set a custom path in Settings."
        }
        return nil
    }

    var body: some View {
        PageScroll {
            PageHeader(
                title: "Screen Control",
                subtitle: "Mirror and control the phone with scrcpy. Audio is disabled by default.",
                systemImage: "rectangle.on.rectangle"
            )

            if !model.isConnected {
                DeviceRequiredView(title: "No device connected")
            }

            mirroringCard
            recordingCard
            clipboardCard
            optionsCard
            logCard
        }
        .navigationTitle("Screen Control")
    }

    private var mirroringCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 8) {
                            Image(systemName: model.scrcpy.status.symbolName)
                                .foregroundStyle(model.scrcpy.isRunning ? Palette.green : Color.secondary)
                            Text("Mirroring")
                                .font(.title3.weight(.semibold))
                            StatusBadge(
                                text: model.scrcpy.status.label,
                                tint: model.scrcpy.isRunning ? Palette.green : Color.secondary
                            )
                        }
                        if let version = model.scrcpy.version {
                            Text(version)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else if let path = model.scrcpyPath {
                            Text(ExecutableLocator.homeRelativePath(path))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    HStack(spacing: 8) {
                        if model.scrcpy.isRunning {
                            Button {
                                model.stopMirroring()
                            } label: {
                                Label("Stop", systemImage: "stop.fill")
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(Palette.rose)
                            Button {
                                Task {
                                    do {
                                        try await model.scrcpy.reconnect(
                                            serial: model.selectedSerial ?? "",
                                            deviceName: model.activeDeviceName,
                                            options: model.settings.scrcpyOptions
                                        )
                                    } catch {
                                        model.handleUserError(error, operation: "Reconnect screen control")
                                    }
                                }
                            } label: {
                                Label("Reconnect", systemImage: "arrow.triangle.2.circlepath")
                            }
                            .disabled(model.scrcpy.isBusy)
                        } else {
                            Button {
                                model.startMirroring()
                            } label: {
                                Label("Start Screen Control", systemImage: "play.fill")
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(!model.isConnected || model.scrcpy.executablePath == nil || model.scrcpy.isBusy)
                        }
                    }
                }

                if let scrcpyFailure {
                    InlineNotice(kind: .error, title: "scrcpy unavailable", message: scrcpyFailure)
                }

                Divider()

                HStack(spacing: 22) {
                    Label("Audio disabled", systemImage: "speaker.slash")
                    Label(
                        model.settings.scrcpyMaxSize > 0 ? "Max \(model.settings.scrcpyMaxSize) px" : "Native resolution",
                        systemImage: "rectangle.compress.vertical"
                    )
                    Label("\(model.settings.scrcpyBitRateMbps) Mbps", systemImage: "speedometer")
                    if model.settings.scrcpyStayAwake {
                        Label("Stay awake", systemImage: "sun.max")
                    }
                    if model.settings.scrcpyAlwaysOnTop {
                        Label("Always on top", systemImage: "pin")
                    }
                    if model.scrcpy.clipboardSyncActive {
                        Label("Clipboard sync", systemImage: "doc.on.clipboard")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                if model.scrcpy.isRunning, let started = model.scrcpy.startedAt {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(Palette.green)
                            .frame(width: 8, height: 8)
                        Text("Active since \(AppFormat.time(started))")
                            .font(.caption)
                        if let pid = model.scrcpy.processIdentifier {
                            Text("· pid \(pid)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private var recordingCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SectionTitle(
                        title: "Screen recording",
                        subtitle: "Uses Android's screenrecord command, up to 3 minutes per clip."
                    )
                    Spacer()
                    if model.recordings.isRecording {
                        TimelineView(.periodic(from: .now, by: 1)) { _ in
                            StatusBadge(
                                text: model.recordings.elapsedText,
                                tint: Palette.rose,
                                systemImage: "record.circle"
                            )
                        }
                        Button {
                            Task { await model.stopScreenRecording() }
                        } label: {
                            Label("Stop & Save", systemImage: "stop.circle")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Palette.rose)
                        .disabled(model.recordings.isBusy)
                    } else {
                        Button {
                            Task { await model.startScreenRecording() }
                        } label: {
                            Label("Start Recording", systemImage: "record.circle")
                        }
                        .disabled(!model.isConnected || model.recordings.isBusy)
                    }
                }

                if let error = model.recordings.lastError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(Palette.rose)
                }

                if let url = model.recordings.outputURL {
                    HStack(spacing: 10) {
                        Image(systemName: "film")
                            .foregroundStyle(Palette.accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(url.lastPathComponent)
                                .font(.subheadline)
                            Text(url.deletingLastPathComponent().path)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Button("Open") { NSWorkspace.shared.open(url) }
                        Button("Reveal") { model.revealInFinder(url) }
                    }
                    .padding(10)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                } else {
                    Text("Recordings are pulled to \(model.settings.recordingDirectory) after stopping.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var clipboardCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(
                    title: "Clipboard",
                    subtitle: "Text transfer uses ADB input and works only with ASCII text in the focused field."
                )
                HStack {
                    Button {
                        Task { await model.sendClipboardToDevice() }
                    } label: {
                        Label("Send Mac Clipboard", systemImage: "doc.on.clipboard")
                    }
                    .disabled(!model.isConnected)

                    Button {
                        Task { await model.readClipboardFromDevice() }
                    } label: {
                        Label("Read Device Clipboard", systemImage: "arrow.down.doc")
                    }
                    .disabled(!model.isConnected)

                    if case .success(let detail) = model.quickActionStates[.sendClipboard] {
                        StatusBadge(text: detail, tint: Palette.green, systemImage: "checkmark")
                    }
                    if case .failure(let detail) = model.quickActionStates[.sendClipboard] {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(Palette.rose)
                            .lineLimit(2)
                    }
                    Spacer()
                }

                Text("Android's `input text` does not support newlines or non-ASCII characters reliably. For full clipboard sync, start screen control with clipboard sync enabled and paste in the mirrored window.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if let result = model.clipboardReadResult {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text("Last text read")
                                .font(.caption.weight(.semibold))
                            Spacer()
                            Button("Copy Again") {
                                model.copyToPasteboard(result.text)
                            }
                            .font(.caption)
                        }
                        Text(result.text)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .lineLimit(6)
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
        }
    }

    private var optionsCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    SectionTitle(title: "Screen control options", subtitle: "Applies the next time mirroring starts.")
                    Spacer()
                    Button("Open Display Settings") {
                        model.selectedSection = .settings
                    }
                    .font(.caption)
                }
                HStack(spacing: 22) {
                    LabeledValue(label: "Window size", value: model.settings.scrcpyMaxSize > 0 ? "\(model.settings.scrcpyMaxSize) px" : "Native")
                    LabeledValue(label: "Video bit rate", value: "\(model.settings.scrcpyBitRateMbps) Mbps")
                }
            }
        }
    }

    private var logCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    SectionTitle(title: "scrcpy output", subtitle: "Last 60 lines from stderr.")
                    Spacer()
                    if !model.scrcpy.outputLines.isEmpty {
                        Button("Clear") { model.scrcpy.clearOutput() }
                            .font(.caption)
                    }
                }
                if model.scrcpy.outputLines.isEmpty {
                    Text("No output. Start screen control to see scrcpy messages.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                } else {
                    ScrollView {
                        Text(model.scrcpy.outputLines.joined(separator: "\n"))
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 150)
                    .padding(8)
                    .background(Color(nsColor: .textBackgroundColor).opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }
}
