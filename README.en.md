# Tool-Box

<p align="center"><a href="README.md">简体中文</a> | <strong>English</strong></p>


A system toolbox for iOS 16, built for [TrollStore](https://github.com/opa334/TrollStore).
It uses private APIs and TrollStore entitlements to provide app management,
process inspection, battery and device information, and network tools —
capabilities that are not available to ordinary App Store apps.

## Features

- **App manager** — list user / TrollStore / system apps with category
  detection, search, app details (bundle & data size, paths, entitlements,
  Info.plist), clear cache / clear all data, data backup & restore,
  (TrollStore itself and this app are protected from data clearing).
- **Process manager** — whole-device CPU and memory usage bars, process list
  sorted by memory, ownership labels (app / TrollStore / system daemon with
  Chinese descriptions), multi-select freeze / unfreeze / terminate,
  one-tap background-app cleanup. Critical system processes are protected.
- **Device info** — model, chip, serial, UDID, storage, network interfaces,
  and more.
- **Battery** — health, cycle count, design vs. current capacity,
  temperature, voltage, charging state, plus a history chart sampled every
  30 minutes.
- **Network toolbox** — batch TCP-connect latency tests, DNS lookup
  (IPv4/IPv6), HTTP latency test.
- **Storage analysis** — rank installed apps by total size with
  bundle/data breakdown.
- **Quick actions** — Respring, logout (backboardd), userspace reboot.
- **Appearance** — dark mode by default, switchable to light / system in
  the Tools tab. Floating capsule tab bar.

## Install

Download `ToolBox.ipa` from the latest
[Release](https://github.com/Jiong-Vip/TrollStore-Tool-Box/releases) and install it
with TrollStore. A normal sideload will not grant the required
entitlements, and most features will not work.

## Build

GitHub Actions (`.github/workflows/build-ipa.yml`) builds on a macOS
runner: XcodeGen generates the project from `project.yml`, the app is
compiled unsigned, fake-signed with ldid using
`JiongToolbox/Entitlements.plist`, packaged as `ToolBox.ipa`, and
published as a Release.

## Contact

Questions and feedback via the Telegram two-way bot: [@Drzo_Talk_Bot](https://t.me/Drzo_Talk_Bot)
(Messages are forwarded to me personally; never send passwords, tokens, or other secrets. Replies are best-effort.)

## Disclaimer

- This project is **not affiliated with, endorsed by, or sponsored by
  Apple Inc.** Apple, iOS, and iPhone are trademarks of Apple Inc.
- This software uses private APIs and elevated entitlements. It is
  provided for personal, educational, and research use only.
- Destructive actions (data clearing, process termination,
  respring, userspace reboot) can cause data loss or system instability.
  **Use at your own risk.** The author is not responsible for any damage
  to your device, data, or TrollStore installation.
- Do not use this software to violate Apple's terms, local laws, or the
  rights of others.

## License

[MITNC-1.1](LICENSE) (MIT + No Capture). Source-available, not OSI
open source.
