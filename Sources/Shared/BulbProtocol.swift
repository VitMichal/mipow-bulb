import CoreBluetooth

/// MiPow Playbulb BLE protocol, reverse-engineered from the official Android app
/// (`com.mipow.androidplaybulbcolor`, classes MiSelectColorActivity / MiFlashSetActivity / Knob / BluetoothDeviceGatt).
///
/// All attributes use 16-bit Bluetooth SIG-base UUIDs (`0000xxxx-0000-1000-8000-00805f9b34fb`).
/// The primary service UUID depends on the bulb model (FF00…FF1F, FE00…FE1F, FD.., FC..),
/// so characteristics are looked up across all discovered services.
enum BulbProtocol {
    /// Color: 4 bytes `[white, red, green, blue]`. All zero = off. Writing it also stops a running effect.
    static let color = CBUUID(string: "FFFC")
    /// Effect: 8 bytes `[white, red, green, blue, mode, 0x00, speed, 0x00]`.
    static let effect = CBUUID(string: "FFFB")
    /// Brightness for mono (white-only) bulbs: 2 bytes `[0x01, level 0...20]`; level 0 = off.
    static let brightness = CBUUID(string: "2A39")
    /// Device name (read/write, UTF-8).
    static let name = CBUUID(string: "FFFF")
    /// Battery level (standard) – only on battery powered models.
    static let battery = CBUUID(string: "2A19")

    /// 16-bit service IDs the Android app treats as "its" bulbs (MiMainActivity.SERVICE_ID_ARR).
    static let knownServiceIDs: Set<String> = {
        var ids = Set<String>()
        for prefix in ["FF", "FE", "FD", "FC"] {
            for n in 0x00...0x1F { ids.insert(prefix + String(format: "%02X", n)) }
        }
        return ids
    }()

    static func shortID(_ uuid: CBUUID) -> String {
        let s = uuid.uuidString.uppercased()
        if s.count == 4 { return s }
        if s.count == 36, s.hasSuffix("-0000-1000-8000-00805F9B34FB") {
            return String(s.dropFirst(4).prefix(4))
        }
        return String(s.suffix(4))
    }

    enum Effect: UInt8, CaseIterable, Identifiable {
        case flash = 0, pulse = 1, rainbow = 2, rainbowFade = 3, candle = 4
        var id: UInt8 { rawValue }
        var title: String {
            switch self {
            case .flash: "Flash"
            case .pulse: "Pulse"
            case .rainbow: "Rainbow"
            case .rainbowFade: "Rainbow Fade"
            case .candle: "Candle"
            }
        }
    }

    /// Speed range used by the Android app's slider (lower = faster).
    static let speedRange: ClosedRange<Double> = 20...175

    static func colorPayload(white: UInt8, red: UInt8, green: UInt8, blue: UInt8) -> Data {
        Data([white, red, green, blue])
    }

    static func effectPayload(white: UInt8, red: UInt8, green: UInt8, blue: UInt8,
                              effect: Effect, speed: UInt8) -> Data {
        Data([white, red, green, blue, effect.rawValue, 0x00, speed, 0x00])
    }

    static func brightnessPayload(level: UInt8) -> Data {
        Data([0x01, min(level, 20)])
    }
}
