# Architecture

Galaxy Control is a native macOS app built with SwiftUI and structured as a small layered system. The
goal is to keep device I/O, parsing and persistence testable outside the UI, and to keep the app
responsive while ADB commands are in flight.

## Layers

```
┌──────────────────────────────────────────────────────────────┐
│ SwiftUI views                                                │
│ ContentView, Overview, Device, Battery, Performance, …       │
└──────────────────────────────┬───────────────────────────────┘
                               │ @Environment(AppModel.self)
┌──────────────────────────────▼───────────────────────────────┐
│ AppModel (@Observable, @MainActor)                           │
│ AppModel+Actions                                             │
│ Settings, navigation, polling, widgets, notices              │
└───────┬──────────────────┬───────────────────┬───────────────┘
        │                  │                   │
┌───────▼────────┐ ┌───────▼────────┐ ┌────────▼──────────────┐
│ App services   │ │ GalaxyControl  │ │ Local persistence     │
│ Scrcpy         │ │ Core (package) │ │ HistoryStore (SQLite) │
│ Recording      │ │ AdbClient      │ │ SharedStore (cache)    │
│ Transfers      │ │ Parsers        │ │ DiagnosticLogger       │
│ StorageBrowser │ │ Models         │ │ UserDefaults           │
└────────────────┘ └───────┬────────┘ └───────────────────────┘
                           │ ProcessRunner
                    ┌──────▼──────┐
                    │ adb/scrcpy  │
                    └─────────────┘
```

### `GalaxyControlCore`

The local Swift package contains everything that does not need SwiftUI:

- `Models/Models.swift` — `DeviceSummary`, `DeviceDetails`, `BatterySnapshot`, `PerformanceSnapshot`,
  `StorageSnapshot`, `RemoteFileEntry`, `AndroidNotification`, `ActivityEvent`, `TelemetryPoint`,
  `TrustedDevice`, `WidgetSnapshot`, `ScrcpyOptions`.
- `Parsing/Parsers.swift` — pure parsers for `adb devices`, `getprop`, `wm size/density`, `dumpsys
  battery`, `/proc/meminfo`, `dumpsys cpuinfo`, `/proc/uptime`, `df`, `ls -lA`, `top`, `ps`, `adb
  mdns services`, `dumpsys notification`, plus shell/input-text escaping.
- `Core/ProcessRunner.swift` — async one-shot and streaming process execution with timeouts and
  concurrent stdout/stderr capture.
- `Core/ExecutableLocator.swift` — finds `adb` and `scrcpy` in Homebrew, SDK, `~/.local/bin` and
  PATH. macOS GUI apps do not inherit a login shell PATH, so this matters.
- `Core/AdbClient.swift` — typed ADB command surface: devices, mDNS, pairing, connect, shell,
  details, battery, performance, storage, processes, notifications, directory listing, push/pull,
  screenshot, recording stop, text input and clipboard read.
- `Core/HistoryStore.swift` — SQLite3-backed local history with schema migration, telemetry samples,
  activity events, transfer records, pruning and size reporting.
- `Core/SharedStore.swift` — writes the compact widget snapshot into the widget extension's
  container so ad-hoc local builds work; a provisioned team build can use the App Group instead.
- `Core/DiagnosticLogger.swift` — rotating local log file and Finder reveal.

### App state

`AppModel` is a single `@Observable @MainActor` object created by `GalaxyControlApp` and injected with
`.environment(model)`. Views read it with `@Environment(AppModel.self)`.

Responsibilities:

- bootstrap tool discovery and the history database;
- poll device list and telemetry on a configurable interval;
- maintain the selected device, details, battery, performance, storage and processes;
- publish widget snapshots;
- manage notices, activity events and diagnostics;
- schedule automatic reconnection and react to sleep/wake and network changes.

`AppModel+Actions.swift` contains the command-oriented work: pairing, wireless connect/disconnect,
ADB server restart, trusted-device management, screenshots, recording, mirroring, clipboard and quick
actions. This keeps the main state file focused on state transitions.

### UI

`ContentView` is a `NavigationSplitView` with a grouped sidebar, device picker, toolbar indicators,
quick-action menu, status bar and detail router. Each feature screen is a separate view:

- `OverviewView` — device hero, live stats, charts, trusted devices and recent activity.
- `DeviceView` — identity, display, connection and trusted-device management.
- `BatteryView` — ring metric, sensor tiles, level chart and privacy note.
- `PerformanceView` — CPU ring, load average, memory, uptime, utilization chart and process table.
- `StorageView` — volume usage and a breadcrumb-based remote file browser.
- `NotificationsView` — explicit inspection controls and notification cards.
- `ScreenControlView` — mirroring lifecycle, recording, clipboard and scrcpy output.
- `FileTransferView` — uploads, downloads, progress and transfer history.
- `ActivityView` — searchable, grouped local event log with retention/size summary.
- `SettingsView` — connection, polling, alerts, privacy, screen control, files, tools and data.
- `PairingSheet` — mDNS discovery, pairing-code flow, manual connect and trusted devices.

Shared visual building blocks (`Card`, `PageHeader`, `StatTile`, `UsageBar`, `RingMetric`,
`StatusBadge`, `InlineNotice`, `DeviceRequiredView`) live in `Views/Components.swift`.

## Data flow

1. **Poll tick** — `AppModel.refreshAll` lists devices, then `refreshTelemetry` reads battery,
   performance and (less frequently) storage.
2. **Selected device changes** — `prepareSelection` clears stale data, configures the storage browser
   and reloads details, samples and telemetry.
3. **History** — every telemetry tick may produce an in-memory `TelemetryPoint`; a throttled writer
   inserts it into SQLite. Activity events are inserted immediately.
4. **Widget** — `publishWidgetSnapshot` throttles writes to once per 30 seconds, encodes a compact
   `WidgetSnapshot`, writes it atomically and calls `WidgetCenter.reloadAllTimelines()`.
5. **User command** — actions run `adb` through `AdbClient`, update app state, append an activity
   event and show a transient notice.

All ADB and scrcpy work is asynchronous. The UI never blocks on process execution; UI state updates
happen on the main actor.

## Concurrency

- The app uses Swift concurrency with `async/await`.
- `AppModel` and UI service controllers are `@MainActor`.
- `HistoryStore` and `DiagnosticLogger` are actors; their APIs are called with `await`.
- `ProcessRunner` captures stdout and stderr concurrently and enforces timeouts.
- Polling is a cancellable `Task` restarted when the interval changes.
- Automatic reconnection runs on its own loop and backs off exponentially per trusted device.
- The app pauses polling and reconnection while the Mac sleeps.

## Persistence

| Store | Location | Contents |
| --- | --- | --- |
| SQLite | `~/Library/Application Support/GalaxyControl/history.sqlite3` | telemetry samples, activity events, transfer records |
| Widget container | `~/Library/Containers/com.galaxycontrol.app.widgets/Data/Library/Application Support/GalaxyControl/widget-snapshot.json` | compact widget snapshot only |
| Logs | `~/Library/Logs/GalaxyControl` | rotating diagnostics |
| UserDefaults | standard app domain | settings and trusted-device list |

The database is pruned to the configured retention period. Clearing history removes telemetry,
events and transfer records but keeps settings and trusted devices.

## Widget extension

`GalaxyControlWidgets` is a WidgetKit extension. Its timeline provider loads the shared snapshot,
renders a placeholder when missing, and asks WidgetKit for a new timeline after 15 minutes. This is
deliberately a cache, not a push or real-time channel. The app is the only writer.

## Error handling

- `AdbClient` throws typed `AdbError` values with the operation and the combined process output.
- `AppModel.handleUserError` surfaces a notice, records an activity event and writes a log line.
- Background refresh failures are logged but do not interrupt the UI.
- Missing tools produce an actionable setup card instead of a crash.
- Widget write failures are shown in the UI and logged; the app continues to work.

## Design decisions

- **Package instead of app-target code** — parsing and ADB behavior can be tested with `swift test`
  without launching the app.
- **SwiftUI + Observation** — no Combine plumbing for basic state; `@Observable` keeps view updates
  focused.
- **SQLite3 C API** — avoids a third-party dependency and keeps the database local and inspectable.
- **Pairing code, not QR** — the QR payload format for Android wireless debugging has not been
  verified experimentally against the target phone, so the app does not fabricate one.
- **Recording via `screenrecord`** — independent of scrcpy's recording options and consistent with
  the documented three-minute platform limit.
- **App Sandbox disabled for the app, enabled for the widget** — the app launches local Homebrew
  tools; WidgetKit requires its extension to be sandboxed. Ad-hoc local builds share the snapshot
  through the widget extension's container; a provisioned team build can use the App Group.
