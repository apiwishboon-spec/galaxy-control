# Galaxy Control 1.0

A local-only Android control center for macOS.

## Highlights

- USB and authenticated wireless ADB, with pairing-code setup and trusted-device reconnect.
- Live battery, CPU, memory, storage, uptime and device details.
- Local SQLite history with configurable polling and retention.
- Storage browser, file transfer and transfer history.
- One-click scrcpy screen mirroring, screenshot and screen recording.
- Small, medium and large WidgetKit widgets backed by a cached snapshot.
- No accounts, cloud backend or telemetry.

## Install

1. Download `GalaxyControl-1.0.pkg`.
2. Open it and accept the Apache 2.0 license agreement.
3. Install `adb` and `scrcpy` if you do not already have them:

   ```sh
   brew install android-platform-tools scrcpy
   ```

4. Launch Galaxy Control once so macOS registers the widget extension.
5. Enable USB debugging on the phone, then connect over USB or pair over Wi-Fi.

## Signing status

This build is **ad-hoc signed** and the package is **not notarized** unless the release notes say
otherwise. macOS may ask you to confirm the first launch:

**System Settings → Privacy & Security → Open Anyway**

A Developer ID signed and notarized build is the next distribution step.

## Verified

Core tests pass. Wireless ADB, telemetry, widget registration/snapshot writing and scrcpy server
launch were exercised against a Samsung SM-A366B (Galaxy A36 5G, Android 17). USB, clipboard reads,
visible mirroring, notification dumps and `screenrecord` still need broader device validation. See
`docs/LIMITATIONS.md`.

## License

Copyright © 2026 Apiwish Anutaravanchickul. Apache License 2.0.
