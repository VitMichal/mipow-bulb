# MiPow Bulb (macOS)

SwiftUI + CoreBluetooth app for controlling MiPow Playbulb lights: power on/off, color, white LED level and built-in effects.

```bash
./build_app.sh && open "build/MiPow Bulb.app"
```

You can also open `Package.swift` in Xcode and run it there. The Info.plist with the Bluetooth usage string is embedded in the binary.

## BLE protocol (reverse-engineered from the Android app `com.mipow.androidplaybulbcolor`)

Every UUID is a 16-bit SIG-base UUID (`0000xxxx-0000-1000-8000-00805f9b34fb`).

| Char | Purpose | Payload |
|------|---------|---------|
| service `FF00`–`FF1F`, `FE..`, `FD..`, `FC..` | Advertised primary service; the exact one depends on the model | – |
| `FFFC` | Solid color | `[W, R, G, B]`; `00 00 00 00` turns it off. Also stops a running effect |
| `FFFB` | Effect | `[W, R, G, B, mode, 00, speed, 00]`; mode 0 Flash, 1 Pulse, 2 Rainbow, 3 Rainbow Fade, 4 Candle; speed is 20 (fast) to 175 (slow) |
| `2A39` | Brightness on mono bulbs | `[01, level 0…20]`; 0 turns it off |
| `FFFF` | Device name | UTF-8 |
| `FFFE` | Mode | read |
| `FFF9` | Timer / "security" schedule | 13 bytes |
| `2A19` / `2A26` | Battery / firmware | read |

The app writes with *write without response* when the characteristic supports it.
