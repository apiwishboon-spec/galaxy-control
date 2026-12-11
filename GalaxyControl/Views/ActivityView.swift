import SwiftUI
import GalaxyControlCore

struct ActivityView: View {
    @Environment(AppModel.self) private var model
    @State private var selectedKind: ActivityKind?
    @State private var searchText = ""
    @State private var showClearConfirmation = false

    private var filteredEvents: [ActivityEvent] {
        model.events.filter { event in
            let kindMatches = selectedKind == nil || event.kind == selectedKind
            let searchMatches = searchText.isEmpty
                || event.title.localizedCaseInsensitiveContains(searchText)
                || event.message.localizedCaseInsensitiveContains(searchText)
            return kindMatches && searchMatches
        }
    }

    private var groupedEvents: [(String, [ActivityEvent])] {
        let grouped = Dictionary(grouping: filteredEvents) { AppFormat.dayHeading($0.timestamp) }
        return grouped.sorted { lhs, rhs in
            (lhs.value.first?.timestamp ?? .distantPast) > (rhs.value.first?.timestamp ?? .distantPast)
        }
    }

    var body: some View {
        PageScroll(spacing: 14) {
            PageHeader(
                title: "Activity",
                subtitle: "Connection, transfer, recording, and error events stored only on this Mac.",
                systemImage: "clock.arrow.circlepath"
            )

            summary
            filterBar

            if model.events.isEmpty {
                ContentUnavailableView(
                    "No Activity Yet",
                    systemImage: "clock",
                    description: Text("Events appear as you connect devices, transfer files, take screenshots, and record the screen.")
                )
                .frame(maxWidth: .infinity, minHeight: 260)
            } else if filteredEvents.isEmpty {
                ContentUnavailableView.search(text: searchText)
                    .frame(maxWidth: .infinity, minHeight: 220)
            } else {
                ForEach(groupedEvents, id: \.0) { day, events in
                    Card {
                        VStack(alignment: .leading, spacing: 0) {
                            HStack {
                                Text(day)
                                    .font(.headline)
                                Spacer()
                                Text("\(events.count) events")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.bottom, 8)

                            ForEach(events) { event in
                                eventRow(event)
                                if event.id != events.last?.id {
                                    Divider()
                                        .padding(.leading, 32)
                                }
                            }
                        }
                    }
                }
            }

            storageNote
        }
        .navigationTitle("Activity")
        .confirmationDialog(
            "Clear all local history?",
            isPresented: $showClearConfirmation,
            titleVisibility: .visible
        ) {
            Button("Clear Telemetry, Activity and Transfers", role: .destructive) {
                Task { await model.clearHistory() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes the SQLite database contents and cannot be undone. Trusted devices and settings are kept.")
        }
        .searchable(text: $searchText, placement: .toolbar, prompt: "Search activity")
    }

    private var summary: some View {
        MetricGrid(minimum: 150) {
            StatTile(
                title: "Events",
                value: "\(model.events.count)",
                detail: "Local history",
                systemImage: "list.bullet.rectangle",
                tint: Palette.accent
            )
            StatTile(
                title: "Transfers",
                value: "\(model.events.filter { $0.kind == .transfer }.count)",
                detail: "Uploads and downloads",
                systemImage: "arrow.left.arrow.right",
                tint: Palette.teal
            )
            StatTile(
                title: "Recordings",
                value: "\(model.events.filter { $0.kind == .recording && $0.success }.count)",
                detail: "Saved clips",
                systemImage: "record.circle",
                tint: Palette.rose
            )
            StatTile(
                title: "Errors",
                value: "\(model.events.filter { !$0.success }.count)",
                detail: "Failed operations",
                systemImage: "exclamationmark.triangle",
                tint: model.events.contains { !$0.success } ? Palette.amber : Palette.green
            )
            StatTile(
                title: "Database",
                value: AppFormat.bytes(model.databaseSizeBytes),
                detail: "\(model.settings.historyRetentionDays)-day retention",
                systemImage: "cylinder.split.1x2",
                tint: Palette.accent
            )
        }
    }

    private var filterBar: some View {
        HStack(spacing: 10) {
            Picker("Filter", selection: $selectedKind) {
                Text("All Events").tag(ActivityKind?.none)
                Divider()
                ForEach(ActivityKind.allCases, id: \.self) { kind in
                    Label(kind.label, systemImage: kind.symbolName)
                        .tag(ActivityKind?.some(kind))
                }
            }
            .frame(width: 180)

            if selectedKind != nil {
                Button("Clear Filter") { selectedKind = nil }
                    .font(.caption)
            }

            Spacer()

            Button {
                Task {
                    await model.refreshDatabaseSize()
                    model.revealDiagnostics()
                }
            } label: {
                Label("Diagnostics Log", systemImage: "text.alignleft")
            }
            .font(.caption)

            Button(role: .destructive) {
                showClearConfirmation = true
            } label: {
                Label("Clear History", systemImage: "trash")
            }
            .font(.caption)
        }
    }

    private func eventRow(_ event: ActivityEvent) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: event.success ? event.kind.symbolName : "exclamationmark.triangle.fill")
                .foregroundStyle(event.success ? Palette.accent : Palette.rose)
                .frame(width: 20)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(event.title)
                        .font(.subheadline.weight(.medium))
                    StatusBadge(text: event.kind.label, tint: .secondary)
                }
                if !event.message.isEmpty {
                    Text(event.message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer()
            Text(event.timestamp.formatted(date: .omitted, time: .standard))
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .monospacedDigit()
        }
        .padding(.vertical, 8)
    }

    private var storageNote: some View {
        Card {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "externaldrive.badge.checkmark")
                    .foregroundStyle(Palette.accent)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Local-only history")
                        .font(.subheadline.weight(.semibold))
                    Text("Telemetry samples, activity events, and transfer paths live in an SQLite database under Application Support. Notification content and clipboard content are never written to it. You can change retention or disable history in Settings.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
