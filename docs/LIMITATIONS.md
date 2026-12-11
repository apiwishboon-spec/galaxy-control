# Limitations and Known Gaps

This project is honest about what is verified and what is not. The sections below are part of the
deliverable, not fine print.

## Device validation

The build was exercised against a real **Samsung SM-A366B (Galaxy A36 5G, Android 17)** over
wireless ADB. Wireless connection, battery/CPU/memory/storage telemetry, widget snapshot writing and
scrcpy server launch were observed. The following still depend on the phone, its Android version,
and Samsung One UI:

- USB debugging handshakes (only wireless ADB was exercised);
- wireless pairing-code exchange/discovery timing on a fresh pairing;
- notification dump variations and permission delivery;
- clipboard read support (`cmd clipboard get-text` is not available on all Android builds);
- `screenrecord` limits and codec behavior;
- scrcpy's visible mirroring window and clipboard autosync;
- widget rendering after it is placed on the desktop (registration and live snapshot were verified);
- widget refresh behavior in an installed, signed build.

Treat any of these as needing validation before relying on them.

## QR wireless pairing is not implemented

Android wireless debugging can display a QR code, but the payload format and its interoperability
with this phone could not be verified experimentally in this environment. Galaxy Control therefore
does **not** generate or parse a QR payload. It uses the official pairing-code flow
(`adb pair host:port code`) and documents that choice in the UI.

The pairing-code flow is fully implemented. A QR flow should only be added after capturing and
verifying a real payload end to end.

## ADB and environment assumptions

- The app requires `adb`; it is not bundled.
- `scrcpy` is optional, but screen control requires it.
- Both are discovered in common Homebrew, Android SDK, `~/.local/bin` and PATH locations. Custom
  paths can be set in Settings.
- The shared ADB server may be restarted or used by other tools. Galaxy Control does not isolate it.
- The app has App Sandbox disabled so it can execute local tools. A distribution build needs your own
  signing and notarization decisions.
- WidgetKit requires the extension to be sandboxed and signed. Ad-hoc/local builds share the
  snapshot through the extension's own container; a provisioned team build can enable the App Group
  `group.com.galaxycontrol.shared` for both bundle identifiers instead.

## Screen control

- Mirroring is an external `scrcpy` window, not embedded video inside the app.
- Audio is disabled by default (`--no-audio`) and there is no in-app audio control.
- Clipboard autosync is only passed when the detected scrcpy version supports it (2.1+).
- scrcpy behavior and flags can change between releases. A future scrcpy may reject an option.
- Only one scrcpy process is tracked per app session. Starting a second mirroring session requires
  stopping the first.
- If the app quits while scrcpy is running, the child process should terminate with the app, but this
  is not a guaranteed supervision service.

## Screen recording

- Recording uses Android `screenrecord`, which is limited to about three minutes per clip on many
  Android versions. The app schedules an automatic stop and pull, but the exact limit is
  device-defined.
- Recordings are pulled to the configured Movies folder after stopping. If the pull fails, the
  remote file may remain in `/sdcard`.
- Recording captures video only; audio is not recorded.
- If the app crashes while recording, the on-device `screenrecord` process may continue until the
  platform limit. The next launch does not automatically recover an orphaned recording.
- Storage space on the phone can cause a recording to fail; the app reports the error but cannot
  predict free space perfectly.

## Clipboard

- Mac → Android uses `input text`, which supports single-line ASCII text only. Non-ASCII characters,
  emoji and newlines are rejected with an explanation.
- Android → Mac depends on the OEM/Android build exposing the clipboard to shell. Most stock builds do
  not; the app surfaces a clear failure instead of pretending it worked.
- Full bidirectional clipboard sync is best handled by scrcpy with clipboard autosync enabled and
  pasting in the mirrored window.
- Clipboard content is never persisted.

## Storage and files

- The browser is rooted at `/sdcard` (shared storage). Protected app data, `/data`, and system
  partitions are not browsable.
- File listings are parsed from `ls -lA`; unusual filenames, SELinux labels or toybox variants may
  produce incomplete metadata.
- Uploads overwrite existing remote files with the same name in the target folder.
- There is no delete, rename, or move UI in this version.
- Downloads do not resume or verify checksums.
- Very large transfers depend on ADB and device performance; progress is parsed from ADB output and
  may be coarse.

## Notifications

- Inspection is off by default and only runs when the user presses Refresh.
- The parser is best-effort against `dumpsys notification` output. Android version and OEM changes
  can make titles, text, channels or timestamps incomplete.
- `--noredact` may be ignored or restricted on some builds. The app falls back to a redacted dump.
- Notification content is not written to history, widgets or logs.
- The app cannot dismiss, reply to, or act on notifications.

## Telemetry and health claims

- Battery level, voltage, current, temperature and charge counter are reported values from Android.
- Galaxy Control does not calculate battery health, design capacity, cycle count, or remaining time.
- CPU usage comes from `dumpsys cpuinfo` when available; otherwise the CPU ring may show an unknown
  value. Load average is displayed only when the device reports it.
- Memory is read from `/proc/meminfo`; vendor kernels may report swap differently.
- There is no synthetic “health score” or capacity claim.

## History and widgets

- History is local SQLite and is pruned on the configured retention schedule. It is not a
  time-series database and is not intended for long-term analytics.
- Polling only runs while the app is running and the Mac is awake.
- Widget data is a cache written by the app. WidgetKit decides when to refresh; there is no promise
  of real-time updates, background polling, or push.
- Widgets show a placeholder if no snapshot exists, if the shared container is unavailable, or if
  the extension cannot read the snapshot.

## Multiple devices

- The app lists multiple connected devices and lets you select one.
- Telemetry, screen control, recording and transfers are scoped to the selected device.
- Automatic reconnection tracks multiple trusted wireless devices, but only one device is active in
  the UI at a time.
- There is no simultaneous multi-device dashboard.

## Platform scope

- macOS 14+ only. No iOS or Windows client.
- The UI is designed and tested on macOS 27.2. Earlier macOS 14/15 behavior should be compatible but
  was not exercised in this environment.
- The app is not sandboxed and is not notarized by a distribution identity in this repository.
- Network discovery depends on mDNS being allowed on the local network; restrictive firewalls or
  isolated Wi-Fi networks can prevent discovery.
