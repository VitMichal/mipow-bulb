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
    /// Seconds left of a running fade-out, or nil when none is running.
    @Published private(set) var fadeRemaining: TimeInterval?
    /// Called with true when a fade-out starts and false when it ends or is cancelled
    /// (the watch app uses it to keep running in the background).
    var onFadeActiveChanged: ((Bool) -> Void)?

    private var pending: DispatchWorkItem?
    private var fadeTimer: Timer?
    private var fadeStart = Date()
    private var fadeDuration: TimeInterval = 300
    private var fadeFrom: [Double] = [0, 0, 0, 0]
    private var fadeLastSent: [UInt8] = []
    private weak var fadeManager: BulbManager?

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
        cancelFadeOut()
        let c = rgb
        manager.setColor(white: UInt8(white), red: c.r, green: c.g, blue: c.b)
    }

    func sendPower(to manager: BulbManager) {
        cancelFadeOut()
        let c = rgb
        // "On" with everything black would do nothing – fall back to full white.
        if isOn, c.r == 0, c.g == 0, c.b == 0, white == 0 { white = 255 }
        manager.setPower(isOn, white: UInt8(white), red: c.r, green: c.g, blue: c.b)
    }

    func startEffect(_ effect: BulbProtocol.Effect, on manager: BulbManager) {
        cancelFadeOut()
        let c = rgb
        isOn = true
        manager.setEffect(effect, white: UInt8(white), red: c.r, green: c.g, blue: c.b, speed: UInt8(speed))
    }

    // MARK: - Fade out

    /// Dims the current color to off over `duration`, then marks the light as off.
    /// The bulb has no fade-to-off effect of its own, so the app sends a slightly darker color every second.
    func startFadeOut(on manager: BulbManager, duration: TimeInterval = 300) {
        cancelFadeOut()
        let c = rgb
        var from = [white, Double(c.r), Double(c.g), Double(c.b)]
        if from.allSatisfy({ $0 == 0 }) { from[0] = 255 } // nothing to fade from – start at full white
        fadeFrom = from
        fadeLastSent = []
        fadeStart = Date()
        fadeDuration = duration
        fadeManager = manager
        fadeRemaining = duration
        isOn = true
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.fadeTick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        fadeTimer = timer
        onFadeActiveChanged?(true)
        fadeTick()
    }

    /// Changes how long a running fade-out still takes. It continues from the current brightness,
    /// so turning it longer or shorter never makes the light jump.
    func setFadeRemaining(_ seconds: TimeInterval) {
        guard fadeTimer != nil, seconds > 0 else { return }
        if fadeLastSent.count == 4 { fadeFrom = fadeLastSent.map(Double.init) }
        fadeStart = Date()
        fadeDuration = seconds
        fadeRemaining = seconds
    }

    func cancelFadeOut() {
        guard fadeTimer != nil else { return }
        fadeTimer?.invalidate()
        fadeTimer = nil
        fadeRemaining = nil
        onFadeActiveChanged?(false)
    }

    private func fadeTick() {
        guard let manager = fadeManager else { cancelFadeOut(); return }
        let elapsed = Date().timeIntervalSince(fadeStart)
        let t = min(1, elapsed / fadeDuration)
        // Quadratic curve: the eye notices dimming more at low levels, so drop faster at the start.
        let factor = (1 - t) * (1 - t)
        let values = fadeFrom.map { UInt8(($0 * factor).rounded()) }
        if values != fadeLastSent {
            manager.setColor(white: values[0], red: values[1], green: values[2], blue: values[3])
            fadeLastSent = values
        }
        fadeRemaining = max(0, fadeDuration - elapsed)
        if t >= 1 {
            manager.setPower(false, white: 0, red: 0, green: 0, blue: 0)
            isOn = false
            cancelFadeOut()
        }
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
