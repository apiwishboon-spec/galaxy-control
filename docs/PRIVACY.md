# Privacy and Data Inventory

Galaxy Control is designed to be useful without an account, a server, or background data collection.
This document lists what the app stores, where it goes, and what it deliberately does not do.

## Summary

| Question | Answer |
| --- | --- |
| Does the app upload telemetry? | No. |
| Does it require an account or cloud service? | No. |
| Does it collect notification text automatically? | No. Inspection is off by default and user-initiated. |
| Does it persist pairing codes? | No. |
| Does it persist clipboard content? | No. Clipboard text exists only in memory during the transfer. |
| Does it use root? | No. |
| Does it expose ADB publicly? | No. It uses the local ADB server and standard ADB connections. |
| Can it read protected app storage? | No. The browser is rooted at shared storage (`/sdcard`). |

## Data stored locally

### Settings — `UserDefaults`

- Connection: automatic reconnect, retry delays, reconnect on network change.
- Monitoring: polling interval, history interval, retention, process-list visibility.
- Alerts: notification permission, low-battery threshold, charging alerts.
- Privacy: notification inspection and content visibility toggles.
- Screen control: scrcpy size/bit rate/window options, recording bit rate.
- Paths: screenshot, recording and download folders.
- Tool overrides: custom `adb` and `scrcpy` paths.

These values never leave the Mac.

### Trusted devices — `UserDefaults`

For each device the user explicitly chooses to remember:

- display name and model;
- hardware serial when exposed by Android;
- last ADB serial and wireless endpoint;
- wireless vs USB flag;
- last connection time;
- automatic-reconnect preference.

Pairing codes are **not** stored.

### History — SQLite

The database lives at:

```
~/Library/Application Support/GalaxyControl/history.sqlite3
```

It contains:

- **telemetry samples** — timestamp, battery level, charging state, CPU percent, memory used/total,
  storage used/total, device serial;
- **activity events** — timestamp, device serial, kind, title, message, success flag;
- **transfer records** — timestamp, device serial, direction, local path, remote path, byte count,
  success flag.

It does **not** contain notification text, clipboard content, screenshots, recordings or file
contents. Retention is configurable (1–30 days); clearing history removes all three tables.

### Widget snapshot

A compact JSON document at:

```
~/Library/Containers/com.galaxycontrol.app.widgets/Data/Library/Application Support/GalaxyControl/widget-snapshot.json
```

Fields: device name, model, Android version, connection label, connected flag, battery level,
charging flag, CPU percent, memory used/total, storage used/total, uptime, last connection time and
snapshot time.

No notification text, clipboard content, file paths, serial numbers, command output or free-form
messages are written.

A provisioned team build can use the App Group container
`group.com.galaxycontrol.shared/widget-snapshot.json` instead.

### Diagnostics — log file

A rotating log under:

```
~/Library/Logs/GalaxyControl
```

Logs contain operational messages such as the resolved tool paths, connection/disconnection events,
pairing endpoint (not code), device serial, refresh failures and widget write failures. They never
contain pairing codes, clipboard content or notification text. Logs are local and can be revealed or
deleted from Finder.

## Device access

Galaxy Control uses the standard Android Debug Bridge:

- It reads properties, battery, memory, CPU, uptime, storage, process and notification data through
  ADB shell commands.
- It reads and writes files only in shared storage through `adb pull` and `adb push`.
- It takes screenshots with `screencap` and records the screen with `screenrecord`.
- It sends text through `input text` and attempts to read the clipboard through
  `cmd clipboard get-text` when the Android build supports it.
- Screen control launches `scrcpy` with `--no-audio` by default.

The app does not request root, does not remount partitions, does not modify system settings, and
does not silently run commands outside the features described in the UI.

## Device discovery and networking

- USB discovery uses the local ADB server.
- Wireless discovery uses `adb mdns services` on the local network.
- Wireless pairing uses `adb pair` with the endpoint and code the user enters.
- Manual connection uses `adb connect`.
- The app never enables ADB over TCP on a public interface.
- The app opens no listening TCP port of its own.
- All data remains between the Mac, the local ADB server and the phone.

## macOS permissions

- **Notifications** — requested only when the user enables system notifications. Used for local
  low-battery and charging alerts.
- **Files and folders** — the app writes to folders chosen in Settings. The sandbox is disabled so
  local `adb` and `scrcpy` binaries can run; the app does not scan unrelated folders.
- **Widget container** — used only for the widget snapshot.

## Data deletion

- **Clear History** in Activity or Settings removes telemetry, activity and transfer records.
- **Forgot trusted device** removes that entry from local preferences.
- **Reset All Settings** restores defaults without deleting trusted devices.
- Deleting the app and its Application Support folder removes all local data.
- The widget snapshot can be removed by deleting the widget extension container or the app.

## What is intentionally absent

- No analytics SDK.
- No crash-reporting upload.
- No remote configuration.
- No advertising identifiers.
- No remote push notifications.
- No hidden background collection of notification content.
- No “battery health” or “capacity” estimates presented as facts.
