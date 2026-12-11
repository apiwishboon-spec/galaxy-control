# Galaxy Control

A native macOS SwiftUI app for monitoring and controlling Android devices over USB or authenticated
wireless ADB. It was built and tested with a Samsung Galaxy A36 5G, and works with any device that
exposes the standard ADB surface. It combines live device telemetry, storage browsing, file transfer,
screenshots and screen recording, notification inspection on demand, and scrcpy-powered screen
control in a calm, local-only utility.

Galaxy Control has no accounts, no cloud backend, and no telemetry uploads. Everything runs on your
Mac and talks directly to the phone through `adb` and `scrcpy`.

---

**Download:** https://galaxy-control.apiwish-boon.workers.dev

## Highlights

- **USB and wireless ADB** — detects connected devices, supports authenticated pairing with a
  six-digit code, remembers trusted devices, and reconnects them with exponential backoff.
- **Live device overview** — model, Android version, build fingerprint, display resolution and
  density, battery, CPU, memory, uptime and shared-storage usage.
- **Battery and performance history** — Swift Charts backed by a local SQLite database. Polling and
  history intervals are configurable.
- **Storage browser and file transfer** — browse `/sdcard`, download files, upload files, and review
  transfer history. Protected app data is never accessed.
- **Screen control** — launches `scrcpy` with `--no-audio` by default, keeps you informed when
  mirroring or recording is active, and streams recent scrcpy output into the app.
- **Screen recording** — uses Android's `screenrecord`, pulls the clip to your Movies folder, and
  stops automatically at the platform limit.
- **Screenshots** — `screencap` over `exec-out`, saved to a configurable folder.
- **Clipboard transfer** — send ASCII text to the focused field with ADB, or read the device
  clipboard when the Android build supports it. Limitations are surfaced in the UI.
- **On-demand notification inspection** — off by default, never polled, never stored in history,
  and never written to widgets.
- **Quick Actions** — screenshot, wake, lock, home, back, recent apps, clipboard and screen control.
- **Three widget sizes** — small, medium and large WidgetKit widgets backed by a compact shared
  snapshot written by the running app.
- **Local diagnostics** — rotating log file plus Finder reveal, with a history database you can
  clear at any time.

## Requirements

| Item | Requirement |
| --- | --- |
| macOS | 14.0 or later |
| Xcode | 16 or later (built and verified with Xcode 27.2 / Swift 6.4) |
| Android tools | `adb` from Android platform tools, `scrcpy` 2.1+ for clipboard autosync |
| Phone | Samsung Galaxy A36 5G or another Android device with USB debugging |
| Signing | Ad-hoc for local use (widgets supported); an Apple development team for distribution |

Install the tools with Homebrew:

```sh
brew install android-platform-tools scrcpy
```

## Quick start

1. Install the Android tools above.
2. On the phone, enable **Developer options → USB debugging**.
3. Connect the phone over USB and accept the debugging prompt.
4. Build and run the app:

```sh
open GalaxyControl.xcodeproj
# Select the GalaxyControl scheme, then Run (⌘R)
```

Or from the command line:

```sh
./Scripts/build.sh
./Scripts/install.sh
```

`install.sh` copies the app to `/Applications` (or `~/Applications` when not writable), registers
the widget extension, removes stale build-folder registrations and launches the app. Installing
outside the build folder matters for WidgetKit discovery.

On first launch the app locates `adb` in Homebrew, the Android SDK and common PATH locations. If it
cannot find the tools, use **Settings → Tools** to choose a custom executable path.

### Installer package

Build a macOS installer that places the app in `/Applications` and shows the Apache 2.0 license
agreement, a welcome page and a conclusion page:

```sh
./Scripts/package-pkg.sh
open dist/GalaxyControl-1.0.pkg
```

The default package is unsigned because this repository does not ship a Developer ID certificate.
For a warning-free public download, sign and notarize it:

```sh
PKG_SIGN_IDENTITY="Developer ID Installer: Your Name (TEAMID)" \
NOTARY_PROFILE="galaxycontrol-notary" \
./Scripts/package-pkg.sh
```

See [docs/RELEASE.md](docs/RELEASE.md) for the complete signing, notarization, GitHub release and
Cloudflare Pages workflow.

## Wireless pairing

Galaxy Control uses the official ADB pairing flow. It does **not** invent a QR payload format.

1. Put the phone and Mac on the same Wi-Fi network.
2. On the phone open **Settings → Developer options → Wireless debugging**.
3. Tap **Pair device with pairing code** and leave the screen open.
4. In Galaxy Control choose **Pair Over Wi-Fi**.
5. Enter the IP address, port and six-digit code shown on the phone.
6. After pairing, the app discovers the connect service and attaches automatically.

Pairing codes are used once in memory and are never persisted. Trusted wireless devices can be
reconnected automatically when they appear on the network.

## Widgets

The app writes a compact snapshot (`widget-snapshot.json`) into the widget extension's own
container while it is running. The extension reads that file and renders small, medium and large
layouts.

- Widget data includes only device name, model, Android version, connection label, battery level and
  charging state, CPU, memory, storage, uptime and timestamps.
- Notification text, clipboard content, file paths, serial numbers and command output are excluded.
- WidgetKit controls refresh timing. The app calls `WidgetCenter.reloadAllTimelines()` after new
  snapshots, but widgets are **not** a real-time feed. The UI says so.
- The local snapshot lives at
  `~/Library/Containers/com.galaxycontrol.app.widgets/Data/Library/Application Support/GalaxyControl/widget-snapshot.json`.
  A provisioned team build can switch `SharedStore` back to the App Group
  `group.com.galaxycontrol.shared` if you enable App Groups for both bundle identifiers.

### Adding the widget

WidgetKit only lists extensions from an installed, signed app that has been launched once:

1. Run `./Scripts/build.sh` and then `./Scripts/install.sh`, which installs the app in
   `/Applications` (or `~/Applications` if not writable) and removes stale build-folder registrations.
2. Launch Galaxy Control once (the install script does this) so macOS registers the extension.
3. Click the menu-bar clock or right-click the desktop, choose **Edit Widgets**, search for
   **Galaxy Control**, and add a small, medium or large widget.
4. Connect the phone and let one polling cycle finish so the app writes a snapshot.

If the widget is absent, check registration with
`pluginkit -m -p com.apple.widgetkit-extension -v | grep -i galaxy`, then run
`killall NotificationCenter chronod`, relaunch the app and reopen the gallery. A build made with
`UNSIGNED=1` has no signature and will not register.

## Privacy

- No telemetry, analytics, accounts or cloud sync.
- No notification content is collected unless you enable inspection and press **Refresh**.
- Clipboard reads are explicit and never persisted.
- Pairing codes are never stored.
- ADB is never exposed on a public interface by this app; it uses the local ADB server.
- No root access. Only shared storage (`/sdcard`) is browsable.
- Screenshots, recordings, downloads, history and logs stay on your Mac.

See [docs/PRIVACY.md](docs/PRIVACY.md) for the complete data inventory.

## Project layout

```
GalaxyControl/                  SwiftUI app, views, services, app state
GalaxyControlWidgets/           WidgetKit extension (small, medium, large)
Packages/GalaxyControlCore/     Shared Swift package: models, parsers, ADB, SQLite, widget store
Config/                         Generated Info.plists and entitlements
Scripts/                        Icon generation, build, test and packaging scripts
docs/                           Architecture, privacy, testing and limitations
project.yml                     XcodeGen project definition
GalaxyControl.xcodeproj/        Generated Xcode project
```

`GalaxyControlCore` is the only shared dependency. The app and widget targets link it directly, so
there is no duplicated parser or storage code.

## Build, test and package

```sh
./Scripts/build.sh      # Debug build into .build/xcode
./Scripts/test.sh       # swift test for GalaxyControlCore
./Scripts/release.sh    # Release build + dist/GalaxyControl-1.0.zip
./Scripts/package-pkg.sh # + dist/GalaxyControl-1.0.pkg installer
./Scripts/verify.sh     # tests + Debug build
```

The project is generated with [XcodeGen](https://github.com/yonaskolb/XcodeGen) from `project.yml`.
If XcodeGen is installed, `Scripts/build.sh` regenerates the project automatically; otherwise the
checked-in `.xcodeproj` is used.

## Documentation

- [Architecture](docs/ARCHITECTURE.md)
- [Privacy and data inventory](docs/PRIVACY.md)
- [Testing and verification](docs/TESTING.md)
- [Limitations and known gaps](docs/LIMITATIONS.md)
- [Release and distribution](docs/RELEASE.md)
- [User guide](docs/USER_GUIDE.md)
- [Download site](website/index.html)

## Status

This repository builds successfully, runs on macOS, and passes its core test suite. Core flows were
exercised against a **Samsung SM-A366B (Galaxy A36 5G, Android 17)** over wireless ADB: connection,
telemetry, widget registration/snapshot writing, and scrcpy server launch. USB debugging, clipboard
reads, visible mirroring, notification dumps and `screenrecord` still need validation on more devices
and Android versions. QR pairing is implemented (Android wireless-debugging QR format) with pairing code as fallback. See
[docs/LIMITATIONS.md](docs/LIMITATIONS.md) before treating any behavior as device-validated.

## License

Copyright © 2026 **Apiwish Anutaravanchickul**.

Licensed under the [Apache License, Version 2.0](LICENSE). You may use, modify and redistribute the
project, including commercially, provided you keep the copyright and license notices and state any
changes. The license also includes an express patent grant and a trademark-use limitation. It is
**not** MIT.

Third-party tools are not bundled: `adb` and `scrcpy` remain separate projects under their own
licenses.
