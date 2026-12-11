# User Guide

## 1. Install the Android tools

Galaxy Control does not bundle ADB or scrcpy.

```sh
brew install android-platform-tools scrcpy
```

The app searches Homebrew, the Android SDK, `~/.local/bin` and PATH. If it still cannot find a tool,
open **Settings → Tools** and choose the executable manually.

## 2. Prepare the phone

1. Open **Settings → About phone → Software information**.
2. Tap **Build number** seven times to unlock Developer options.
3. Open **Settings → Developer options** and enable **USB debugging**.
4. Connect the phone to the Mac with a data-capable USB cable.
5. Unlock the phone and tap **Allow** on the USB debugging prompt.

The sidebar footer and toolbar show the current connection state. If the phone appears as
“unauthorized”, unlock it and accept the prompt.

## 3. Connect over Wi-Fi

USB is best for first-time setup. For wireless debugging:

1. Keep the phone and Mac on the same Wi-Fi network.
2. Open **Settings → Developer options → Wireless debugging** and enable it.
3. Tap **Pair device with pairing code** and leave the screen open.
4. In Galaxy Control click **Pair Over Wi-Fi**.
5. Enter the IP address, port and six-digit code shown on the phone.
6. Press **Pair Device**.

The code is used once and is not stored. After pairing, the app discovers the connect service and
attaches. Use **Remember Device** to reconnect this phone automatically in the future.

## 4. Overview

The Overview screen shows:

- device model, Android version, build and connection type;
- battery, CPU, memory, uptime and storage tiles;
- battery and utilization charts from samples collected while the app runs;
- quick actions and recent activity.

A device must be connected and authorized for live data. If ADB is missing, a setup card explains
what to install.

## 5. Device

**Device** shows identity properties, effective display resolution/density, connection details and
the trusted-device list. From here you can:

- remember the active device;
- disconnect a wireless device;
- pair another device;
- enable or disable automatic reconnect per trusted device;
- forget a trusted device.

## 6. Battery

The Battery screen shows the current level, charging state, power source, temperature, voltage,
current and charge counter. It also charts stored level samples.

These are raw Android readings. The app does not claim battery health, design capacity or remaining
time. Low-battery alerts are optional and local.

## 7. Performance

The Performance screen shows CPU usage, load average, memory usage, uptime and a process table.

- The process list can be disabled in Settings.
- Processes are read-only; the app never kills or modifies them.
- Utilization charts use samples collected locally.

## 8. Storage and file transfer

**Storage** browses shared storage starting at `/sdcard`.

- Double-click a folder to open it.
- Double-click a file to download it.
- Use the breadcrumb bar to navigate.
- **Upload** is available from **File Transfer**.

Protected app data and system partitions are intentionally inaccessible. Transfers are recorded
locally, but file contents are not.

## 9. Notifications

Notification inspection is **off by default**.

1. Open **Notifications**.
2. Enable **Allow notification inspection**.
3. Optionally enable **Show notification text**.
4. Press **Refresh Notifications**.

The app reads a single snapshot of active notifications. It does not poll, store the content in
history, include it in widgets, or log it. Press **Clear Display** to forget the snapshot in the UI.

## 10. Screen control

**Screen Control** launches scrcpy in an external window.

- **Start Screen Control** mirrors and controls the phone.
- Audio is disabled by default.
- **Stop** ends the scrcpy process.
- **Reconnect** restarts scrcpy.
- The recording card uses Android `screenrecord` and saves an MP4 after stopping.
- The clipboard card sends ASCII text to the focused field or attempts to read the device clipboard.
- The output card shows the last 60 lines of scrcpy messages.

Settings let you choose maximum window size, bit rate, always-on-top, stay-awake, turn-screen-off,
clipboard synchronization and recording bit rate.

## 11. Quick Actions

The bolt menu in the toolbar offers common actions such as screenshot, wake, lock, home, back,
recent apps, clipboard transfer and screen control. Actions that need a device are disabled when no
device is connected.

## 12. Activity and diagnostics

**Activity** is a searchable, grouped event log for connections, transfers, recordings, pairing and
errors.

- Use the filter menu to narrow by event kind.
- **Diagnostics Log** reveals the rotating log file in Finder.
- **Clear History** removes telemetry, activity and transfer records. Settings and trusted devices
  are kept.

## 13. Settings

Settings covers:

- **Connection** — automatic reconnect, retry timing, network-change retry, ADB server controls.
- **Monitoring & History** — polling interval, history interval, retention and process list.
- **Alerts** — local notification permission, low-battery threshold and charging alerts.
- **Privacy** — notification inspection controls and a summary of no-upload/no-root behavior.
- **Screen Control** — scrcpy and recording options.
- **Files** — screenshot, recording and download folders.
- **Tools** — resolved ADB/scrcpy paths and custom overrides.
- **Data** — database size, Application Support access, logs, clear history and reset settings.
- **About** — version and platform information.

## 14. Widgets

Add a Galaxy Control widget from the macOS widget gallery. Three sizes are supported.

1. Install the app in `~/Applications` or `/Applications` (not only inside the build folder) and
   launch it once, so macOS registers the widget extension.
2. Click the menu-bar clock, or right-click the desktop, and choose **Edit Widgets**.
3. Search for **Galaxy Control** and add the small, medium or large widget.
4. Connect the phone and wait for a polling cycle so the app writes a snapshot.

The widget reads the last compact snapshot the app wrote while it was running. It is a cache, not a
live feed. If it shows **“Open Galaxy Control to sync”**, launch the app and let it poll once. If the
widget never appears in the gallery, run:

```
pluginkit -m -p com.apple.widgetkit-extension -v | grep -i galaxy
killall NotificationCenter chronod
open "$HOME/Applications/Galaxy Control.app"
```

Unsigned builds cannot register the extension; rebuild with `./Scripts/build.sh`, which signs
ad-hoc by default.

## Troubleshooting

| Symptom | What to try |
| --- | --- |
| “adb not found” | `brew install android-platform-tools`; set a custom path in Settings → Tools. |
| Device shows unauthorized | Unlock the phone and accept the USB debugging prompt. |
| Wireless pairing fails | Keep the pairing screen open, verify the port and code, ensure both devices share a network. |
| scrcpy missing | `brew install scrcpy`; set the path in Settings → Tools. |
| scrcpy says `Command not found: [adb]` | Older build; use the current version, which passes `ADB` and a Homebrew-aware `PATH` to scrcpy. |
| Clipboard send fails | Use single-line ASCII text; use scrcpy clipboard sync for full support. |
| Widget says “Open app to sync” | Launch the app and let it poll once; verify that the extension is registered (see §14). |
| No notifications listed | Enable inspection, connect the device, press Refresh; some builds restrict dumpsys. |
| History seems empty | Wait for polling cycles; check retention and polling settings. |
