import SwiftUI
import GalaxyControlCore

struct NotificationsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var settings = model.settings

        PageScroll {
            PageHeader(
                title: "Notifications",
                subtitle: "Read-only inspection, only when you ask for it.",
                systemImage: "bell"
            )

            Card {
                VStack(alignment: .leading, spacing: 14) {
                    SectionTitle(
                        title: "Inspection",
                        subtitle: "This is off by default. Galaxy Control does not collect notification content in the background."
                    )
                    Toggle(isOn: $settings.notificationInspectionEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Allow notification inspection")
                            Text("Runs dumpsys notification only while this section is open and you press Refresh.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.switch)

                    Toggle(isOn: $settings.showNotificationContent) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Show notification text")
                            Text("When off, only package names, timestamps and titles are displayed. Content is never stored in history or widgets.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.switch)
                    .disabled(!settings.notificationInspectionEnabled)

                    HStack(spacing: 8) {
                        Button {
                            Task { await model.refreshNotifications() }
                        } label: {
                            Label("Refresh Notifications", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!settings.notificationInspectionEnabled || !model.isConnected || model.isLoadingNotifications)

                        if model.isLoadingNotifications {
                            ProgressView().controlSize(.small)
                        }
                        if model.notificationsLoaded {
                            Text("\(model.androidNotifications.count) active")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if model.notificationsLoaded {
                            Button("Clear Display") {
                                model.androidNotifications = []
                                model.notificationsLoaded = false
                                model.notificationsError = nil
                            }
                            .font(.caption)
                        }
                    }
                }
            }

            if let error = model.notificationsError {
                InlineNotice(kind: .error, title: "Notification inspection unavailable", message: error)
            }

            if !settings.notificationInspectionEnabled {
                ContentUnavailableView(
                    "Inspection Is Off",
                    systemImage: "bell.slash",
                    description: Text("Enable inspection above, then refresh. This keeps notification content out of the app unless you explicitly ask.")
                )
                .frame(maxWidth: .infinity, minHeight: 240)
            } else if !model.isConnected {
                DeviceRequiredView(title: "No device connected")
            } else if !model.notificationsLoaded {
                ContentUnavailableView(
                    "No Snapshot Yet",
                    systemImage: "bell.badge",
                    description: Text("Press Refresh Notifications to read the active notifications from the phone.")
                )
                .frame(maxWidth: .infinity, minHeight: 240)
            } else if model.androidNotifications.isEmpty {
                ContentUnavailableView(
                    "No Active Notifications",
                    systemImage: "bell.slash",
                    description: Text("The device did not report any notification records.")
                )
                .frame(maxWidth: .infinity, minHeight: 240)
            } else {
                VStack(spacing: 10) {
                    ForEach(model.androidNotifications) { notification in
                        notificationCard(notification)
                    }
                }
            }

            privacyCard
        }
        .navigationTitle("Notifications")
    }

    private func notificationCard(_ notification: AndroidNotification) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "app.badge")
                        .foregroundStyle(Palette.accent)
                        .frame(width: 22)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text(notification.packageName)
                                .font(.system(.subheadline, design: .monospaced).weight(.medium))
                                .textSelection(.enabled)
                            if notification.isOngoing {
                                StatusBadge(text: "Ongoing", tint: Palette.teal)
                            }
                        }
                        if let title = notification.title, !title.isEmpty {
                            Text(title)
                                .font(.headline)
                                .textSelection(.enabled)
                        } else {
                            Text("No title")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        if let postedAt = notification.postedAt {
                            Text(AppFormat.relative(postedAt))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if let channel = notification.channel {
                            Text(channel)
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                }

                if model.settings.showNotificationContent {
                    if let text = notification.text, !text.isEmpty {
                        Text(text)
                            .font(.callout)
                            .textSelection(.enabled)
                            .padding(.leading, 32)
                    } else if notification.contentAvailable {
                        Text("No text content in this notification.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.leading, 32)
                    } else {
                        Text("Android did not expose this notification's content.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.leading, 32)
                    }
                } else {
                    Text("Content hidden")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .padding(.leading, 32)
                }
            }
        }
    }

    private var privacyCard: some View {
        Card {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "hand.raised.fill")
                    .foregroundStyle(Palette.teal)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Privacy by default")
                        .font(.subheadline.weight(.semibold))
                    Text("Notification inspection is an explicit, user-initiated snapshot. It is not polled, not written to SQLite, not sent to widgets, and not uploaded anywhere. Pairing codes and notification text are never persisted.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
