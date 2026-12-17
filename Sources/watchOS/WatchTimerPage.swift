import SwiftUI
import WatchKit

/// Wake-up timer, stored on the bulb itself: at the set time the light comes on in the current
/// color, brightening over the fade-in time. Works without the watch, as long as the bulb has power.
struct TimerPage: View {
    @EnvironmentObject private var manager: BulbManager
    @EnvironmentObject private var light: LightSettings

    @AppStorage("wakeHour") private var hour = 7
    @AppStorage("wakeMinute") private var minute = 0
    @AppStorage("wakeFade") private var fadeMinutes = 10

    private enum Field { case hour, minute }
    @State private var editing: Field = .hour
    @State private var crownTicks = 0.0
    @State private var lastTick = 0.0
    @State private var didLoadFromBulb = false

    private static let fadeChoices = [0, 5, 10, 15, 20, 30]

    var body: some View {
        VStack(spacing: 6) {
            Text(statusText)
                .font(.caption2)
                .foregroundStyle(manager.wakeTimer?.isOn == true ? .green : .secondary)
                .lineLimit(1)

            HStack(spacing: 2) {
                timeField(String(format: "%02d", hour), field: .hour)
                Text(":").font(.system(size: 34, weight: .semibold, design: .rounded))
                timeField(String(format: "%02d", minute), field: .minute)
            }

            HStack(spacing: 6) {
                Button {
                    let i = Self.fadeChoices.firstIndex(of: fadeMinutes) ?? 0
                    fadeMinutes = Self.fadeChoices[(i + 1) % Self.fadeChoices.count]
                } label: {
                    Label(fadeMinutes == 0 ? "No fade" : "\(fadeMinutes) min", systemImage: "sunrise.fill")
                        .font(.system(size: 12, weight: .medium))
                        .frame(maxWidth: .infinity, minHeight: 28)
                }
                .buttonStyle(.plain)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.14)))

                Circle().fill(Color(hex: wakeColorHex)).frame(width: 22, height: 22)
                    .overlay(Circle().stroke(.white.opacity(0.5), lineWidth: 1))
            }

            HStack(spacing: 6) {
                Button("Set") {
                    let c = light.rgb
                    var w = UInt8(light.white)
                    if c.r == 0, c.g == 0, c.b == 0, w == 0 { w = 255 } // black would never "turn on"
                    manager.setWakeTimer(hour: hour, minute: minute, white: w, red: c.r, green: c.g, blue: c.b,
                                         fadeMinutes: fadeMinutes)
                    WKInterfaceDevice.current().play(.success)
                }
                .tint(.orange)
                Button("Off", role: .destructive) {
                    manager.clearWakeTimer()
                    WKInterfaceDevice.current().play(.click)
                }
            }
            .controlSize(.small)
            .disabled(!manager.supportsTimer)
        }
        .padding(.horizontal, 4)
        .focusable()
        .digitalCrownRotation($crownTicks, from: -100_000, through: 100_000, by: 1, sensitivity: .low,
                               isContinuous: true, isHapticFeedbackEnabled: true)
        .onChange(of: crownTicks) { _, new in
            let steps = Int(new.rounded() - lastTick)
            guard steps != 0 else { return }
            lastTick = new.rounded()
            switch editing {
            case .hour: hour = ((hour + steps) % 24 + 24) % 24
            case .minute: minute = ((minute + steps) % 60 + 60) % 60
            }
        }
        .onAppear(perform: loadFromBulb)
        .onChange(of: manager.wakeTimer) { _, _ in loadFromBulb() }
    }

    private func timeField(_ text: String, field: Field) -> some View {
        Text(text)
            .font(.system(size: 34, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .padding(.horizontal, 4)
            .background(RoundedRectangle(cornerRadius: 8).fill(editing == field ? Color.orange.opacity(0.35) : .clear))
            .onTapGesture { editing = field }
    }

    /// Show the time saved on the bulb the first time it's read.
    private func loadFromBulb() {
        guard !didLoadFromBulb, let t = manager.wakeTimer else { return }
        didLoadFromBulb = true
        if t.isOn { hour = t.hour; minute = t.minute }
    }

    private var wakeColorHex: String {
        let c = light.rgb
        if c.r == 0, c.g == 0, c.b == 0 { return "FFF4E0" } // white LED only
        return light.colorHex
    }

    private var statusText: String {
        if !manager.supportsTimer { return "No timer on this bulb" }
        guard let t = manager.wakeTimer else { return "Wake up · Crown: time" }
        return t.isOn ? String(format: "Bulb wakes at %02d:%02d", t.hour, t.minute) : "Wake timer off"
    }
}
