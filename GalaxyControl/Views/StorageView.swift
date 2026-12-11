import SwiftUI
import GalaxyControlCore

struct StorageView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var storage = model.storage

        PageScroll(spacing: 14) {
            PageHeader(
                title: "Storage",
                subtitle: "Browse shared storage and download files over ADB. Protected paths remain inaccessible.",
                systemImage: "internaldrive"
            )

            if model.isConnected {
                volumesCard
                Card(padding: 0) {
                    VStack(spacing: 0) {
                        browserToolbar
                        Divider()
                        if storage.isLoading && storage.entries.isEmpty {
                            HStack(spacing: 8) {
                                ProgressView().controlSize(.small)
                                Text("Reading folder…")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, minHeight: 260)
                        } else if let error = storage.error {
                            VStack(spacing: 10) {
                                Image(systemName: "folder.badge.questionmark")
                                    .font(.system(size: 28))
                                    .foregroundStyle(.secondary)
                                Text(error)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                                Button("Try Again") { storage.reload() }
                            }
                            .padding(24)
                            .frame(maxWidth: .infinity, minHeight: 260)
                        } else if storage.entries.isEmpty {
                            ContentUnavailableView(
                                "Empty Folder",
                                systemImage: "folder",
                                description: Text("There are no files or folders here.")
                            )
                            .frame(maxWidth: .infinity, minHeight: 260)
                        } else {
                            List(selection: $storage.selectedID) {
                                ForEach(storage.entries) { entry in
                                    FileRow(entry: entry)
                                        .tag(entry.id)
                                        .onTapGesture(count: 2) {
                                            if entry.isDirectory {
                                                storage.open(entry)
                                            } else {
                                                download(entry)
                                            }
                                        }
                                        .contextMenu {
                                            if entry.isDirectory {
                                                Button("Open") { storage.open(entry) }
                                            } else {
                                                Button("Download…") { download(entry) }
                                            }
                                        }
                                }
                            }
                            .listStyle(.inset)
                            .frame(minHeight: 340)
                        }
                    }
                }

                Card {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "lock.shield")
                            .foregroundStyle(Palette.teal)
                        Text("Browsing is rooted at /sdcard (shared storage). Galaxy Control does not request root and cannot read protected app data. File sizes and timestamps come directly from the device listing.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            } else {
                DeviceRequiredView(title: "Storage unavailable")
            }
        }
        .navigationTitle("Storage")
        .onAppear {
            model.storage.loadInitial()
        }
    }

    private var volumesCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "Volumes", subtitle: "Filtered from df to the device's shared storage.")
                if let snapshot = model.storageSnapshot, !snapshot.volumes.isEmpty {
                    ForEach(snapshot.volumes) { volume in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(volume.mountPath)
                                    .font(.subheadline.weight(.medium))
                                    .textSelection(.enabled)
                                Spacer()
                                Text("\(AppFormat.bytes(volume.usedBytes)) used · \(AppFormat.bytes(volume.availableBytes)) free")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            UsageBar(
                                fraction: volume.usedFraction,
                                tint: volume.usedFraction > 0.9 ? Palette.rose : Palette.accent,
                                height: 9
                            )
                            HStack {
                                Text(AppFormat.bytes(volume.totalBytes))
                                Spacer()
                                Text(AppFormat.percent(volume.usedFraction * 100, decimals: 1))
                            }
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                        }
                        if volume.id != snapshot.volumes.last?.id {
                            Divider()
                        }
                    }
                } else {
                    Text("Storage information is loading…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var browserToolbar: some View {
        HStack(spacing: 8) {
            Button {
                model.storage.goUp()
            } label: {
                Image(systemName: "chevron.up")
            }
            .disabled(!model.storage.canGoUp)
            .help("Go to parent folder")

            Button {
                model.storage.reload()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .help("Reload folder")

            Divider().frame(height: 14)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(Array(model.storage.breadcrumbs.enumerated()), id: \.offset) { index, crumb in
                        if index > 0 {
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        Button(crumb.title) {
                            model.storage.navigate(to: crumb.path)
                        }
                        .buttonStyle(.plain)
                        .font(.caption.weight(index == model.storage.breadcrumbs.count - 1 ? .semibold : .regular))
                        .foregroundStyle(index == model.storage.breadcrumbs.count - 1 ? Color.primary : Color.secondary)
                    }
                }
            }

            Spacer()

            if let entry = selectedEntry {
                if !entry.isDirectory {
                    Button {
                        download(entry)
                    } label: {
                        Label("Download", systemImage: "arrow.down.circle")
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Button {
                        model.storage.open(entry)
                    } label: {
                        Label("Open", systemImage: "folder")
                    }
                }
            }
        }
        .padding(10)
    }

    private var selectedEntry: RemoteFileEntry? {
        guard let id = model.storage.selectedID else { return nil }
        return model.storage.entries.first { $0.id == id }
    }

    private func download(_ entry: RemoteFileEntry) {
        guard let serial = model.selectedSerial else { return }
        model.transfers.download(
            remotePath: entry.path,
            serial: serial,
            destinationDirectory: model.settings.downloadDirectoryURL
        )
        model.showNotice(
            kind: .info,
            title: "Download started",
            message: entry.name
        )
    }
}

struct FileRow: View {
    let entry: RemoteFileEntry

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: symbolName)
                .foregroundStyle(entry.isDirectory ? Palette.accent : Color.secondary)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.name)
                    .lineLimit(1)
                Text(entry.isDirectory ? "Folder" : (AppFormat.bytes(entry.sizeBytes)))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let modified = entry.modifiedAt {
                Text(modified.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 2)
    }

    private var symbolName: String {
        if entry.isSymlink { return "link" }
        if entry.isDirectory { return "folder.fill" }
        switch (entry.name as NSString).pathExtension.lowercased() {
        case "jpg", "jpeg", "png", "gif", "webp", "heic":
            return "photo"
        case "mp4", "mkv", "mov", "webm":
            return "film"
        case "mp3", "m4a", "wav", "flac":
            return "music.note"
        case "apk":
            return "shippingbox"
        case "pdf":
            return "doc.richtext"
        default:
            return "doc"
        }
    }
}
