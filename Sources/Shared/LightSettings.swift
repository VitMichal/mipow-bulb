import Foundation
import SwiftUI

/// The light the user has picked, shared by every screen and remembered between launches.
/// Writes to the bulb are coalesced so dragging a slider or turning the Digital Crown doesn't flood it.
@MainActor
final class LightSettings: ObservableObject {
    @AppStorage("color") var colorHex = "FF8800" { willSet { objectWillChange.send() } }
    @AppStorage("white") var white = 0.0 { willSet { objectWillChange.send() } }
    @AppStorage("speed") var speed = 60.0 { willSet { objectWillChange.send() } }
    @Published var isOn = true

    private var pending: DispatchWorkItem?

    var rgb: (r: UInt8, g: UInt8, b: UInt8) {
        let v = UInt32(colorHex, radix: 16) ?? 0
        return (UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF))
    }

    func setHue(_ hue: Double) {
        colorHex = Self.hex(hue: hue)
    }

    func sendSoon(to manager: BulbManager) {
        isOn = true
        pending?.cancel()
        let work = DispatchWorkItem { [weak self, weak manager] in
            guard let self, let manager else { return }
            self.sendNow(to: manager)
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: work)
    }

    func sendNow(to manager: BulbManager) {
        let c = rgb
        manager.setColor(white: UInt8(white), red: c.r, green: c.g, blue: c.b)
    }

    func sendPower(to manager: BulbManager) {
        let c = rgb
        // "On" with everything black would do nothing – fall back to full white.
        if isOn, c.r == 0, c.g == 0, c.b == 0, white == 0 { white = 255 }
        manager.setPower(isOn, white: UInt8(white), red: c.r, green: c.g, blue: c.b)
    }

    func startEffect(_ effect: BulbProtocol.Effect, on manager: BulbManager) {
        let c = rgb
        isOn = true
        manager.setEffect(effect, white: UInt8(white), red: c.r, green: c.g, blue: c.b, speed: UInt8(speed))
    }

    /// Fully saturated color for a hue in 0…1.
    static func hex(hue: Double) -> String {
        let h = (hue.truncatingRemainder(dividingBy: 1) + 1).truncatingRemainder(dividingBy: 1) * 6
        let x = 1 - abs(h.truncatingRemainder(dividingBy: 2) - 1)
        let (r, g, b): (Double, Double, Double) = switch Int(h) {
        case 0: (1, x, 0)
        case 1: (x, 1, 0)
        case 2: (0, 1, x)
        case 3: (0, x, 1)
        case 4: (x, 0, 1)
        default: (1, 0, x)
        }
        return String(format: "%02X%02X%02X", Int(r * 255), Int(g * 255), Int(b * 255))
    }
}

extension Color {
    init(hex: String) {
        let v = UInt32(hex, radix: 16) ?? 0
        self.init(.sRGB,
                  red: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255)
    }
}
