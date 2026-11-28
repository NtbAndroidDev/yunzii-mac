# Yunzii for Mac

Unofficial native macOS app for **YUNZII** keyboards with a built-in LCD screen (tested on the **AL80**).
YUNZII only ships its companion software for Windows. This app fills that gap on macOS.

> Not affiliated with or endorsed by YUNZII. Use at your own risk.

## Features

- **Screen upload**: send static images and animated GIFs to the keyboard's LCD, with fit/crop and rotation options and a live screen mockup
- **Text generator**: make scrolling or static text frames without needing an image
- **Library & history**: keep your images, re-send them in one click, and see what was uploaded and when
- **Profiles & multiple keyboards**: switch between saved setups and connected devices
- **RGB lighting**: change effect, colour, brightness and speed
- **Keymap editor**: remap keys per layer over the VIA protocol, with keymap backup and restore
- **Device tab**: keyboard info and a live key tester
- **Scheduled images**: change the picture automatically at set times, with a daily write cap to protect the flash
- **Menu bar extra**: connection status, quick send, page switch, automatic clock sync when the keyboard is plugged in, and launch at login

The UI is currently in Vietnamese.

## Requirements

- macOS 13 Ventura or later (Apple Silicon or Intel)
- Xcode Command Line Tools (`xcode-select --install`)
- A YUNZII keyboard connected over **USB** (the screen cannot be updated over Bluetooth or 2.4 GHz)

## Build

```sh
./build.sh
open "build/Yunzii for Mac.app"
```

`build.sh` compiles a universal (arm64 + x86_64) binary with `swiftc` and ad-hoc signs it. No Xcode project is needed.

## Tests

```sh
./test.sh                 # logic self-tests, no keyboard needed
./device-test.sh [image]  # end-to-end test on a USB-connected AL80 (writes to the keyboard)
```

## Supported keyboards

| Model | Screen | Status |
|-------|--------|--------|
| AL80  | 96 × 160 | Tested |

The protocol code also knows the screen sizes of other models from the same vendor family (USB vendor IDs `0x28E9`, `0x379A`), but only the AL80 has been tested. The keymap editor and key tester only have the AL80 layout for now. Reports and PRs for other models are welcome.

## Data locations

- Library, history, profiles, schedules: `~/Library/Application Support/AL80Screen/`
- Diagnostics log (written on upload errors): `~/Library/Logs/AL80Screen.log`

## How it works

The keyboard exposes a vendor HID interface (usage page `0xFF60`, usage `0x61`). Images are converted to RGB565 and sent in 1 KB banks of 63-byte reports, each acknowledged by the keyboard, with the same pacing as the official Windows tool. See [`Sources/Protocol.swift`](Sources/Protocol.swift).
