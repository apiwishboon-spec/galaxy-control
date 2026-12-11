import SwiftUI
import AppKit
import UniformTypeIdentifiers
import GalaxyControlCore

struct FileTransferView: View {
    @Environment(AppModel.self) private var model
    @State private var showImporter = false
    @State private var remoteDestination = "/sdcard/Download"
    @State private var filterActive = false

    private var visibleItems: [TransferItem] {
        filterActive ? model.transfers.activeItems : model.transfers.items
    }

    var body: some View {
        PageScroll {
            PageHeader(
                title: "File Transfer",
                subtitle: "Push and pull files between this Mac and shared storage on the phone.",
                systemImage: "arrow.left.arrow.right"
            )

            uploadCard
            transfersCard

            if !model.transfers.history.isEmpty {
                historyCard
            }
        }
        .navigationTitle("File Transfer")
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.item],
            allowsMultipleSelection: true
        ) { result in
            handleImport(result)
        }
        .onAppear {
            let path = model.storage.currentPath
            if !path.isEmpty {
                remoteDestination = path
            }
        }
    }

    private var uploadCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(
                    title: "Upload to device",
                    subtitle: "Files are pushed into the folder below. Existing remote files with the same name are replaced by adb."
                )
                HStack(spacing: 10) {
                    Image(systemName: "folder")
                        .foregroundStyle(Palette.accent)
                    TextField("Remote folder", text: $remoteDestination)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.body, design: .monospaced))
                    Button("Use Storage Folder") {
                        remoteDestination = model.storage.currentPath
                    }
                    .font(.caption)
                    Button {
                        showImporter = true
                    } label: {
                        Label("Choose Files…", systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.isConnected)
                }
                Text("Downloads start from Storage or by double-clicking a file there. All transfers use adb push/pull and are recorded locally.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var transfersCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SectionTitle(title: "Transfers", subtitle: "Progress is parsed from adb output.")
                    Spacer()
                    Toggle("Active only", isOn: $filterActive)
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                    Button("Clear Finished") {
                        model.transfers.clearCompleted()
                    }
                    .font(.caption)
                    .disabled(model.transfers.items.allSatisfy(\.isActive))
                }

                if let error = model.transfers.lastError {
                    InlineNotice(kind: .error, title: "Transfer error", message: error)
                }

                if visibleItems.isEmpty {
                    ContentUnavailableView(
                        "No Transfers",
                        systemImage: "arrow.up.arrow.down",
                        description: Text("Choose files to upload, or download a file from Storage.")
                    )
                    .frame(maxWidth: .infinity, minHeight: 200)
                } else {
                    VStack(spacing: 10) {
                        ForEach(visibleItems) { item in
                            transferRow(item)
                        }
                    }
                }
            }
        }
    }

    private func transferRow(_ item: TransferItem) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 10) {
                Image(systemName: item.direction == .upload ? "arrow.up.circle.fill" : "arrow.down.circle.fill")
                    .foregroundStyle(item.direction == .upload ? Palette.accent : Palette.teal)
                    .font(.title3)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.fileName)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                    Text(item.direction == .upload ? item.localPath : item.remotePath)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                StatusBadge(text: item.state.label, tint: stateTint(item.state))
                if item.state == .completed {
                    Button("Reveal") { model.transfers.reveal(item: item) }
                        .font(.caption)
                }
                if case .failed(let message) = item.state {
                    Text(message)
                        .font(.caption2)
                        .foregroundStyle(Palette.rose)
                        .lineLimit(1)
                        .frame(maxWidth: 220, alignment: .trailing)
                }
            }
            if item.isActive {
                if let progress = item.progress {
                    UsageBar(fraction: progress, tint: Palette.accent, height: 6)
                    HStack {
                        Text(item.direction.label)
                        Spacer()
                        Text("\(Int(progress * 100))%")
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                } else {
                    ProgressView()
                        .progressViewStyle(.linear)
                }
            } else if item.byteCount > 0 {
                Text("\(AppFormat.bytes(item.byteCount)) · \(AppFormat.relative(item.completedAt))")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(10)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
    }

    private var historyCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(
                    title: "Transfer history",
                    subtitle: "Local SQLite records. Paths are kept, file contents are not."
                )
                ForEach(model.transfers.history.prefix(12)) { record in
                    HStack(spacing: 10) {
                        Image(systemName: record.direction == .upload ? "arrow.up" : "arrow.down")
                            .foregroundStyle(record.success ? Palette.accent : Palette.rose)
                            .frame(width: 16)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(URL(fileURLWithPath: record.localPath).lastPathComponent)
                                .font(.subheadline)
                            Text(record.remotePath)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Text(AppFormat.bytes(record.byteCount))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(AppFormat.relative(record.timestamp))
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    if record.id != model.transfers.history.prefix(12).last?.id {
                        Divider()
                    }
                }
            }
        }
    }

    private func stateTint(_ state: TransferItem.State) -> Color {
        switch state {
        case .queued: .secondary
        case .running: Palette.accent
        case .completed: Palette.green
        case .failed: Palette.rose
        }
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let serial = model.selectedSerial else { return }
            for url in urls {
                let accessed = url.startAccessingSecurityScopedResource()
                model.transfers.upload(
                    localURL: url,
                    serial: serial,
                    remoteDirectory: remoteDestination
                )
                if accessed { url.stopAccessingSecurityScopedResource() }
            }
            model.showNotice(
                kind: .info,
                title: "Upload started",
                message: urls.count == 1 ? urls[0].lastPathComponent : "\(urls.count) files"
            )
        case .failure(let error):
            model.handleUserError(error, operation: "Choose files")
        }
    }
}
