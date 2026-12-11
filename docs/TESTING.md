# Testing and Verification

## Automated tests

The core package has a test target that runs without a device or the app UI:

```sh
swift test --package-path Packages/GalaxyControlCore
# or
./Scripts/test.sh
```

Current status: **22 tests, 0 failures**.

Coverage includes:

- `adb devices` parsing, including offline and unauthorized states;
- `getprop` and device-detail parsing;
- display size/density override parsing;
- battery parsing, including charging and power-source mapping;
- `/proc/meminfo` and swap parsing;
- CPU/load parsing from `dumpsys cpuinfo`;
- uptime parsing;
- `df` storage parsing;
- `ls -lA` file-listing parsing, including names with spaces and symlinks;
- `top` and `ps` process parsing;
- mDNS service parsing and matching;
- notification dump parsing;
- shell quoting and `input text` escaping;
- process runner success, failure, timeout and streaming behavior;
- SQLite history round-trip, pruning and size reporting;
- widget snapshot round-trip and shared-container path.

## Build verification

The app and widget extension are built together:

```sh
xcodebuild \
  -project GalaxyControl.xcodeproj \
  -scheme GalaxyControl \
  -configuration Debug \
  -derivedDataPath .build/xcode \
  CODE_SIGNING_ALLOWED=NO \
  build
```

Verified result:

- `** BUILD SUCCEEDED **` with no compiler warnings in the app target;
- `Galaxy Control.app` produced with the widget extension embedded at
  `Contents/PlugIns/GalaxyControlWidgets.appex`;
- app launches and remains running (smoke test);
- app icon asset set contains every macOS icon size.

`./Scripts/verify.sh` runs the test suite and the Debug build in one step.

## What has not been tested

The build was exercised against a real **Samsung SM-A366B (Galaxy A36 5G, Android 17)** over wireless
ADB: connection, telemetry parsing, snapshot writing, scrcpy server launch and widget registration
were observed. The following are still **implemented but not fully validated**:

- USB ADB handshakes (only wireless ADB was exercised);
- notification dumps, `screenrecord` limits and clipboard reads on the target build;
- scrcpy's visible mirroring window and clipboard autosync (the server launch was tested with
  `--no-window`);
- widget rendering after it is placed on the desktop (registration and a live snapshot were
  verified);
- notification permission prompts and low-battery alert delivery;
- App Sandbox-disabled distribution notarization requirements.

## Manual test matrix (for a machine with a device)

Use a Galaxy A36 5G with USB debugging enabled. Record the result for each row.

| # | Scenario | Expected |
| --- | --- | --- |
| 1 | Launch with no phone connected | Setup card, no crash, ADB status visible |
| 2 | Connect over USB, accept prompt | Device appears, overview populates |
| 3 | Reject the USB prompt | Unauthorized notice, no telemetry |
| 4 | Unplug while connected | Disconnected event, UI returns to no-device state |
| 5 | Wireless debugging on, pair with code | Pair succeeds, device connects, code never stored |
| 6 | Reboot phone, same network | Trusted wireless device reconnects with backoff |
| 7 | Toggle Wi-Fi off/on | Auto-reconnect retries when the network returns |
| 8 | Change polling interval | New interval takes effect without restart |
| 9 | Battery below threshold | Local notification once per discharge cycle |
| 10 | Browse `/sdcard` | Folders open, breadcrumbs work, protected paths inaccessible |
| 11 | Download a photo | Progress appears, file lands in configured folder, history entry saved |
| 12 | Upload a file | Progress appears, file appears on device |
| 13 | Take a screenshot | PNG saved, Quick Action reports success |
| 14 | Record 10 seconds, stop | MP4 saved, recording indicator clears |
| 15 | Let recording hit 3 minutes | Auto-finish saves the clip |
| 16 | Start scrcpy | External window opens, no audio, mirroring indicator visible |
| 17 | Stop scrcpy | Indicator clears, status returns to stopped |
| 18 | Send ASCII clipboard text | Text appears in focused field |
| 19 | Read device clipboard | Works or shows a clear unsupported message |
| 20 | Enable notification inspection, refresh | Active notifications appear |
| 21 | Disable notification inspection | List clears and stays empty |
| 22 | Clear history | Activity, telemetry and transfer records removed |
| 23 | Add widget (installed build) | Small/medium/large render cached data |
| 24 | Quit app, refresh widget | Snapshot remains, timestamp reflects last write |
| 25 | Sleep/wake Mac | Polling pauses, refresh resumes, reconnect retries |

## Release checklist

- [ ] `./Scripts/verify.sh` passes.
- [ ] App launches with no device attached.
- [ ] Manual matrix rows relevant to the release are executed on a real device.
- [ ] The app and widget extension are signed (ad-hoc is enough locally) and installed under
      `~/Applications` or `/Applications`.
- [ ] `pluginkit -m -p com.apple.widgetkit-extension -v | grep -i galaxy` lists the extension.
- [ ] Widget extension is embedded and shows cached data after the app polls once.
- [ ] Privacy document matches the shipped build.
- [ ] No pairing codes, clipboard text or notification text appear in logs or database.
- [ ] `dist/GalaxyControl-1.0.zip` is created by `./Scripts/release.sh`.
