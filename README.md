# Yunzii for Mac

[![Latest release](https://img.shields.io/github/v/release/NtbAndroidDev/yunzii-mac?label=download)](https://github.com/NtbAndroidDev/yunzii-mac/releases/latest) [![macOS 13+](https://img.shields.io/badge/macOS-13%2B-000000?logo=apple&logoColor=white)](#requirements)
[![Universal](https://img.shields.io/badge/Apple%20Silicon%20%7C%20Intel-universal-555555)](#build-from-source)
[![Swift](https://img.shields.io/badge/Swift-SwiftUI-F05138?logo=swift&logoColor=white)](Sources)
[![Languages](https://img.shields.io/badge/i18n-vi%20%7C%20en%20%7C%20zh%20%7C%20ja%20%7C%20ko-2b7bb9)](#translations)
[![Tested on AL80](https://img.shields.io/badge/tested%20on-YUNZII%20AL80-ff6f3c)](#supported-keyboards)
[![Last commit](https://img.shields.io/github/last-commit/NtbAndroidDev/yunzii-mac)](https://github.com/NtbAndroidDev/yunzii-mac/commits/main)
[![Unofficial](https://img.shields.io/badge/status-unofficial-lightgrey)](#yunzii-for-mac)
[![Buy Me a Coffee](https://img.shields.io/badge/Buy%20me%20a%20coffee-FFDD00?logo=buymeacoffee&logoColor=black)](https://buymeacoffee.com/ntb1nh)

Unofficial native macOS app for **YUNZII** keyboards with a built-in LCD screen (tested on the **AL80**).
YUNZII only ships its companion software for Windows. This app fills that gap on macOS.

> Not affiliated with or endorsed by YUNZII. Use at your own risk.

<p align="center">
  <img src="docs/screenshots/send.png" width="720" alt="Send Image: choose where the GIF shows on the keyboard, with frame strip and live screen preview">
</p>

<table>
  <tr>
    <td><img src="docs/screenshots/start.png" alt="Start screen with drop zone and quick resend"></td>
    <td><img src="docs/screenshots/library.png" alt="Library of everything sent to the keyboard"></td>
  </tr>
  <tr>
    <td align="center"><sub>Drop an image, GIF or video, or resend a recent one</sub></td>
    <td align="center"><sub>Library: everything you have sent, ready to resend</sub></td>
  </tr>
</table>

## Download

**[⬇️ Download Yunzii for Mac (.dmg)](https://github.com/NtbAndroidDev/yunzii-mac/releases/latest/download/Yunzii-for-Mac.dmg)**: works on Apple Silicon and Intel Macs running macOS 13 or later. Older versions are on the [Releases](https://github.com/NtbAndroidDev/yunzii-mac/releases) page.

1. Open the downloaded **Yunzii-for-Mac.dmg** and drag **Yunzii for Mac** onto the **Applications** folder.
2. Open **Yunzii for Mac** from Applications. macOS will say it *cannot verify the developer*. Click **Done** (do not move it to the Bin).
3. Open **System Settings › Privacy & Security**, scroll down to the message about *Yunzii for Mac* and click **Open Anyway**, then confirm with your password or Touch ID.
4. Plug the keyboard in with a **USB cable** (wired mode).

You only need to do steps 2–3 once. macOS shows this warning because the app is free and not signed with a paid Apple Developer certificate. The full source code is in this repository.

<details>
<summary>Prefer the Terminal?</summary>

After dragging the app into Applications, this removes the download quarantine flag so it opens directly:

```sh
xattr -dr com.apple.quarantine "/Applications/Yunzii for Mac.app"
```
</details>

## Features

- **Screen upload**: send static images and animated GIFs to the keyboard's LCD, with fit/crop and rotation options and a live screen mockup
- **Text generator**: make scrolling or static text frames without needing an image
- **Library**: everything you have sent to the keyboard is kept here, ready to re-send in one click
- **Profiles & multiple keyboards**: switch between saved setups and connected devices
- **RGB lighting**: change effect, colour, brightness and speed
- **Keymap editor**: remap keys per layer over the VIA protocol, with keymap backup and restore
- **Knob**: change what turning the rotary knob left/right does on each layer (when the firmware exposes the VIA encoder map)
- **Advanced keycodes**: build modifier combos (⌘⇧4), Mod-Tap, Layer-Tap and One-shot modifiers without typing hex
- **Macros**: edit the keyboard's VIA macros (type text, press shortcuts, hold/release keys, delays), import/export as JSON; only changed blocks are written to the keyboard
- **Device tab**: keyboard info and a live key tester
- **Scheduled images**: change the picture automatically at set times, with a daily write cap to protect the flash
- **Menu bar extra**: connection status, quick send, page switch, automatic clock sync when the keyboard is plugged in, and launch at login

**Languages:** English, Vietnamese, Simplified Chinese, Japanese and Korean. The app follows the macOS language by default; pick another one in **Settings (⌘,) › Language** (the app restarts to apply it).

## Requirements

- macOS 13 Ventura or later (Apple Silicon or Intel)
- A YUNZII keyboard connected over **USB** (the screen cannot be updated over Bluetooth or 2.4 GHz)
- To build from source: Xcode Command Line Tools (`xcode-select --install`)

## Build from source

```sh
./build.sh
open "build/Yunzii for Mac.app"
```

`build.sh` compiles a universal (arm64 + x86_64) binary with `swiftc` and ad-hoc signs it. No Xcode project is needed.
The app icon is drawn in code by [`tools/make-icon.swift`](tools/make-icon.swift) on every build, and the build number (`CFBundleVersion`) is the git commit count.

A locally built app runs without the Gatekeeper warning, because it was not downloaded.

### Releasing

`./tools/make-dmg.sh` packages the built app into `build/Yunzii-for-Mac.dmg`. Pushing a version tag builds and publishes a release automatically through [GitHub Actions](.github/workflows/release.yml), with the version number taken from the tag:

```sh
git tag v1.1 && git push origin v1.1
```

## Tests

```sh
./test.sh                 # logic self-tests, no keyboard needed
./device-test.sh [image]  # end-to-end test on a USB-connected AL80 (writes to the keyboard)
```

## Macros, knob and advanced keycodes

- **Macros** (sidebar › Keyboard › Macro): pick a slot M0…Mn, add steps (*Type Text*, *Shortcut…*, *Tap / Hold / Release a key*, *Wait*), then **Write to Keyboard** (⌘S). To trigger a macro, assign it to a key in **Keymap › Special › M0…**.
  Text is typed by the keyboard firmware, so it can only contain ASCII characters and is typed as on a US layout (no accented letters).
  Macros can be exported to / imported from JSON. Steps the app cannot edit (16-bit keycodes written by other tools) are kept as they are.
- **Knob**: in **Keymap**, the *Knob* row under the layout sets what turning left / right does on the current layer. Pressing the knob is the round key on the layout. The row only appears when the firmware exposes the VIA encoder map. Keymap backups include the knob settings.
- **Advanced keycodes**: in **Keymap**, select a key and click **Advanced Code** to build a modifier combo (e.g. ⌘⇧4), Mod-Tap (tap = key, hold = modifier), Layer-Tap (tap = key, hold = layer) or a One-shot modifier.

These use standard VIA commands (dynamic macros `0x0C`–`0x0F`, encoder `0x14`/`0x15`) and have not been tested on a physical AL80 yet. Reports are welcome.

## Supported keyboards

| Model | Screen | Status |
|-------|--------|--------|
| AL80  | 96 × 160 | Tested |

The protocol code also knows the screen sizes of other models from the same vendor family (USB vendor IDs `0x28E9`, `0x379A`), but only the AL80 has been tested. The keymap editor and key tester only have the AL80 layout for now (the macro editor works with any VIA keyboard of the family). Reports and PRs for other models are welcome.

## Translations

Vietnamese is the source language: every user-facing string is written as `L("…")` in Vietnamese and that text is the lookup key (see [`Sources/Localization.swift`](Sources/Localization.swift)). Translations live in `Resources/<lang>.lproj/Localizable.strings`.

```sh
python3 tools/l10n.py check                       # missing keys / placeholder mismatches per language
python3 tools/l10n.py template /tmp/keys.json     # {key: ""} to hand to a translator
python3 tools/l10n.py merge de /tmp/de.json       # write Resources/de.lproj/Localizable.strings
AL80_L10N_MISSING=1 "build/Yunzii for Mac.app/Contents/MacOS/YunziiMac"   # print untranslated keys while using the app
```

To add a language, merge its table, then add it to `LANGS` in `tools/l10n.py`, `Lang.available` in `Sources/Localization.swift` and `CFBundleLocalizations` in `build.sh`.

## Data locations

- Library, presets, schedules: `~/Library/Application Support/AL80Screen/`
- Diagnostics log (written on upload errors): `~/Library/Logs/AL80Screen.log`

## How it works

The keyboard exposes a vendor HID interface (usage page `0xFF60`, usage `0x61`). Images are converted to RGB565 and sent in 1 KB banks of 63-byte reports, each acknowledged by the keyboard, with the same pacing as the official Windows tool. See [`Sources/Protocol.swift`](Sources/Protocol.swift).

## Support

If this app saves you from booting Windows just to change your keyboard screen, you can buy me a coffee ☕

<a href="https://buymeacoffee.com/ntb1nh"><img src="https://img.shields.io/badge/Buy%20me%20a%20coffee-FFDD00?style=for-the-badge&logo=buymeacoffee&logoColor=black" alt="Buy Me a Coffee" height="40"></a>
