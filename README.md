# MiPow Bulb

Native **macOS** and **Apple Watch** apps for controlling [MiPow Playbulb](https://www.mipow.com) smart bulbs over Bluetooth Low Energy. You can switch the bulb on and off, set its color and white LED, and run its built-in effects. No phone, cloud or account needed.

Built with SwiftUI and CoreBluetooth. The Bluetooth protocol was reverse-engineered from the official Android app (see [BLE protocol](#ble-protocol)).

## Features

| | macOS | Apple Watch |
|---|:---:|:---:|
| Find nearby bulbs, reconnect to the last one on launch | ✅ | ✅ |
| On / off | ✅ | ✅ |
| Color | Color picker + presets | Presets; the Digital Crown sets the hue |
| White LED / brightness (also white-only bulbs) | Slider | Digital Crown |
| Effects: Flash, Pulse, Rainbow, Rainbow Fade, Candle | ✅ with speed | Flash, Pulse, Rainbow; the Digital Crown sets the speed |
| Fade out to off (5 min by default, keeps running with the wrist down) | – | ✅ the Digital Crown sets the minutes left |
| Wake-up timer stored on the bulb (works without the watch) | – | ✅ time, fade-in, color |
| Battery level (models with a battery) | ✅ | ✅ |
| Log of the bytes sent | ✅ | – |

The watch app is standalone and doesn't need an iPhone app. It has a bulb list, then four vertical pages: **Power**, **Color**, **Effects** and **Timer**. On each page the Digital Crown controls the main value.

- **Effects:** **Rainbow** blends smoothly through the colors, and a long press gives the stepped version. **Fade out** dims the current color to off over 5 minutes. While it runs, the tile shows a countdown and the Crown changes the minutes left (1–60). The bulb has no fade-out effect of its own, so the watch sends a slightly darker color every second. An extended runtime session (mindfulness type) keeps the app running after the wrist goes down.
- **Timer:** sets the bulb's built-in wake-up timer. Tap the hours or minutes, turn the Crown to change them, choose a fade-in time, then tap **Set**. The bulb keeps the timer and its own clock, so it turns on even when the watch is away. If the bulb loses power, for example from a wall switch, it forgets both.

The app icon is drawn by `Support/make_icon.swift`. To regenerate it:

```bash
swift Support/make_icon.swift Sources/watchOS/Assets.xcassets/AppIcon.appiconset/AppIcon.png
```

## Requirements

- macOS 13+ for the Mac app, watchOS 10+ for the watch app
- Xcode 15+ (Swift 5.9+)
- A Mac with Bluetooth LE
- [XcodeGen](https://github.com/yonaskolb/XcodeGen), only if you change the project layout

## Build & run

### Mac

```bash
./build_app.sh
open "build/MiPow Bulb.app"
```

`build_app.sh` builds the Swift package in release mode and wraps it in an ad-hoc signed `.app` bundle in `build/`. You can also open `Package.swift` in Xcode and run it from there. The Bluetooth permission text is built into the binary, so that works too. macOS asks for Bluetooth access on first launch.

### Apple Watch

```bash
open MiPowBulb.xcodeproj
```

1. Put your Apple developer team ID in `Support/Local.xcconfig` (git-ignored, read by `Support/Signing.xcconfig`):
   ```bash
   echo "DEVELOPMENT_TEAM = ABCDE12345" > Support/Local.xcconfig
   ```
   Sign in to Xcode with that Apple ID (**Settings → Accounts**). If the bundle ID `local.mipowbulb.watch` is already taken, change it in `project.yml`.
2. Choose your paired Apple Watch as the run destination and press **Run**.

watchOS keeps the Bluetooth connection only while the app is open on screen. When you raise your wrist again, the app reconnects. The Simulator has no Bluetooth, so a real watch is needed to control a bulb.

The Xcode project is generated from `project.yml`. After adding or removing source files, run:

```bash
xcodegen generate
```

## Project layout

```
Sources/
  Shared/     BulbProtocol (UUIDs, payloads), BulbManager (scan, connect, write),
              LightSettings (remembered color/white/speed, debounced writes)
  macOS/      Mac window UI (SwiftUI)
  watchOS/    Watch app UI (SwiftUI + Digital Crown)
Support/      Info.plist for the Mac app
project.yml   XcodeGen spec for both apps (MiPowBulbMac, MiPowBulbWatch)
Package.swift Swift package for the Mac app (used by build_app.sh)
```

## BLE protocol

Reverse-engineered from the official Android app (`com.mipow.androidplaybulbcolor`).

Every UUID is a 16-bit Bluetooth SIG-base UUID (`0000xxxx-0000-1000-8000-00805f9b34fb`). The primary service UUID depends on the bulb model, so the apps look for the characteristics in every service the bulb exposes.

| UUID | Purpose | Payload |
|------|---------|---------|
| service `FF00`–`FF1F`, `FE00`–`FE1F`, `FDxx`, `FCxx` | Advertised primary service; the exact one depends on the model | – |
| `FFFC` | Solid color | `[W, R, G, B]`. `00 00 00 00` turns the bulb **off**. Writing it also stops a running effect. |
| `FFFB` | Effect | `[W, R, G, B, mode, 00, speed, 00]`. Modes: 0 Flash, 1 Pulse, 2 Rainbow, 3 Rainbow Fade, 4 Candle. Speed runs from 20 (fast) to 175 (slow). |
| `2A39` | Brightness on white-only bulbs | `[01, level 0…20]`. 0 turns it off. |
| `FFFF` | Device name | UTF-8 string |
| `FFFE` | Timers (4 slots; slot 0 = Wake, 1 = Sleep) | Write: `[slot, action, now ss, now mm, now hh, 00, start mm, start hh, W, R, G, B, fade min]`, plus `[repeat, repeat]` on newer models (all except service `FF00`–`FF02`, `FF06`–`FF08`). Action 1 = brighten, 2 = dim, 4 = off. The "now" bytes set the bulb's clock. Read: `[action, hh, mm]` × 4 |
| `FFF9` | Timer / "security light" schedule | 13 bytes |
| `2A19` / `2A26` | Battery level / firmware version | read |

The bulb has no separate power command. "Off" writes an all-zero color, and "on" writes the color again. The apps use *write without response* when the characteristic supports it, and *write with response* when it doesn't.

### Example

```
FFFC ← 00 FF 00 00                  solid red
FFFC ← FF 00 00 00                  warm white only
FFFC ← 00 00 00 00                  off
FFFB ← 00 00 00 FF 03 00 3C 00      rainbow fade, speed 60
```

## Disclaimer

This is an unofficial project and has no affiliation with MiPow. It is provided as-is.
