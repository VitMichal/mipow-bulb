import WatchKit
import SwiftUI

/// Vertical pages: power, color, effects, wake-up timer. The Digital Crown controls the main value on each page.
struct WatchControlView: View {
    @EnvironmentObject private var manager: BulbManager
    /// Launch with `-startPage 1` / `2` / `3` to open Color / Effects / Timer directly (used for README screenshots).
    @State private var page = UserDefaults.standard.integer(forKey: "startPage")

    var body: some View {
        TabView(selection: $page) {
            PowerPage().tag(0)
            if manager.isColorBulb {
                ColorPage().tag(1)
                EffectsPage().tag(2)
            }
            TimerPage().tag(3)
        }
        .tabViewStyle(.verticalPage)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { manager.disconnect() } label: { Image(systemName: "xmark") }
            }
        }
    }
}

// MARK: - Power + white level

private struct PowerPage: View {
    @EnvironmentObject private var manager: BulbManager
    @EnvironmentObject private var light: LightSettings
    @State private var crown = 0.0

    var body: some View {
        VStack(spacing: 8) {
            Button {
                light.isOn.toggle()
                light.sendPower(to: manager)
            } label: {
                Image(systemName: "power")
                    .font(.system(size: 40, weight: .semibold))
                    .frame(width: 90, height: 90)
                    .background(Circle().fill(light.isOn ? Color(hex: light.colorHex).opacity(0.85) : .gray.opacity(0.3)))
                    .foregroundStyle(light.isOn ? .black : .white)
            }
            .buttonStyle(.plain)

            VStack(spacing: 2) {
                Text(manager.isColorBulb ? "White LED" : "Brightness").font(.caption2).foregroundStyle(.secondary)
                Gauge(value: crown, in: 0...255) { EmptyView() }
                    .gaugeStyle(.accessoryLinearCapacity)
                    .tint(.white)
                Text("\(Int(crown / 255 * 100)) %  ·  turn Crown").font(.caption2).foregroundStyle(.secondary)
            }
            if let b = manager.battery {
                Text("Battery \(b) %").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal)
        .focusable()
        .digitalCrownRotation($crown, from: 0, through: 255, by: 5, sensitivity: .medium,
                               isContinuous: false, isHapticFeedbackEnabled: true)
        .onAppear { crown = light.white }
        .onChange(of: crown) { _, new in
            guard abs(new - light.white) >= 1 else { return }
            light.white = new
            light.sendSoon(to: manager)
        }
    }
}

// MARK: - Color

private struct ColorPage: View {
    @EnvironmentObject private var manager: BulbManager
    @EnvironmentObject private var light: LightSettings
    @State private var hue = 0.0

    private let presets = ["FF0000", "FF8800", "FFFF00", "00FF00",
                           "00FFFF", "0000FF", "FF00FF", "000000"]

    var body: some View {
        VStack(spacing: 6) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                ForEach(presets, id: \.self) { hex in
                    Circle()
                        .fill(Color(hex: hex))
                        .overlay(Circle().stroke(.white, lineWidth: hex == light.colorHex ? 3 : (hex == "000000" ? 1 : 0)))
                        .aspectRatio(1, contentMode: .fit)
                        .onTapGesture {
                            light.colorHex = hex
                            light.sendNow(to: manager)
                            light.isOn = true
                        }
                }
            }
            HStack(spacing: 6) {
                Circle().fill(Color(hex: light.colorHex)).frame(width: 16, height: 16)
                Text("Crown: hue").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal)
        .focusable()
        .digitalCrownRotation($hue, from: 0, through: 1, by: 0.005, sensitivity: .low,
                               isContinuous: true, isHapticFeedbackEnabled: true)
        .onChange(of: hue) { _, new in
            light.setHue(new)
            light.sendSoon(to: manager)
        }
    }
}

// MARK: - Effects

private struct EffectsPage: View {
    @EnvironmentObject private var manager: BulbManager
    @EnvironmentObject private var light: LightSettings
    /// The Crown is read as relative clicks, so the same rotation can drive the effect speed
    /// or, while a fade-out runs, its remaining minutes.
    @State private var crownTicks = 0.0
    @State private var lastTick = 0.0
    @State private var running: BulbProtocol.Effect?

    var body: some View {
        // A grid instead of a list: everything fits on one screen, because a scroll view inside a
        // vertical-page TabView can't be scrolled (swipes change page, the Crown sets the speed).
        // Rainbow blends smoothly by default (Rainbow Fade); a long press gives the stepped Rainbow.
        VStack(spacing: 6) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                ForEach(Self.tiles) { effect in
                    EffectTile(title: tileTitle(effect), icon: effect.icon, isActive: isActive(effect),
                               onTap: { start(effect) },
                               onLongPress: effect == .rainbowFade ? { start(.rainbow) } : nil)
                }
                // Fade out: dims the current color to off over 5 minutes. Tap again to cancel;
                // while it runs, the Crown sets the minutes left.
                EffectTile(title: light.fadeRemaining.map(Self.minutesSeconds) ?? "Fade out",
                           icon: "moon.zzz.fill", isActive: light.fadeRemaining != nil, tint: .indigo,
                           onTap: {
                               if light.fadeRemaining != nil {
                                   light.cancelFadeOut()
                               } else {
                                   running = nil
                                   light.startFadeOut(on: manager)
                               }
                           })
            }
            EffectTile(title: "Stop", icon: "stop.fill", isActive: false, tint: .red, height: 30, horizontal: true,
                       onTap: {
                           running = nil
                           light.sendNow(to: manager)
                       })
            Text(crownLabel).font(.caption2).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 4)
        .focusable()
        .digitalCrownRotation($crownTicks, from: -100_000, through: 100_000, by: 1, sensitivity: .low,
                               isContinuous: true, isHapticFeedbackEnabled: true)
        .onChange(of: crownTicks) { _, new in
            let steps = new.rounded() - lastTick
            guard steps != 0 else { return }
            lastTick = new.rounded()
            crownTurned(by: steps)
        }
    }

    private func crownTurned(by steps: Double) {
        if let remaining = light.fadeRemaining {
            let minutes = min(Self.maxFadeMinutes, max(1, (remaining / 60).rounded(.up) + steps))
            light.setFadeRemaining(minutes * 60)
        } else {
            let r = BulbProtocol.speedRange
            light.speed = min(r.upperBound, max(r.lowerBound, light.speed + steps * 5))
            if let running { light.startEffect(running, on: manager) }
        }
    }

    /// watchOS keeps the app running in the background for at most an hour.
    private static let maxFadeMinutes = 60.0

    private var crownLabel: String {
        if let remaining = light.fadeRemaining {
            return "Fade: \(Int((remaining / 60).rounded(.up))) min · Crown"
        }
        return "Speed: \(speedLabel) · Crown"
    }

    private static let tiles: [BulbProtocol.Effect] = [.flash, .pulse, .rainbowFade]

    private static func minutesSeconds(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded(.up))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    private func start(_ effect: BulbProtocol.Effect) {
        running = effect
        light.startEffect(effect, on: manager)
    }

    private func isActive(_ tile: BulbProtocol.Effect) -> Bool {
        tile == .rainbowFade ? (running == .rainbowFade || running == .rainbow) : running == tile
    }

    private func tileTitle(_ tile: BulbProtocol.Effect) -> String {
        tile == .rainbowFade && running == .rainbow ? "Steps" : tile.shortTitle
    }

    private var speedLabel: String {
        let r = BulbProtocol.speedRange
        let fraction = (light.speed - r.lowerBound) / (r.upperBound - r.lowerBound)
        return fraction < 0.33 ? "fast" : fraction < 0.66 ? "medium" : "slow"
    }
}

private struct EffectTile: View {
    let title: String
    let icon: String
    let isActive: Bool
    var tint: Color = .orange
    var height: CGFloat = 42
    var horizontal = false
    let onTap: () -> Void
    var onLongPress: (() -> Void)?

    var body: some View {
        let layout = horizontal ? AnyLayout(HStackLayout(spacing: 4)) : AnyLayout(VStackLayout(spacing: 2))
        layout {
            Image(systemName: icon).font(.system(size: horizontal ? 12 : 15, weight: .semibold))
            Text(title).font(.system(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, minHeight: height)
        .background(RoundedRectangle(cornerRadius: 10).fill(isActive ? tint.opacity(0.85) : Color.white.opacity(0.14)))
        .foregroundStyle(isActive ? .black : (tint == .red ? .red : .white))
        .contentShape(RoundedRectangle(cornerRadius: 10))
        .onTapGesture(perform: onTap)
        .onLongPressGesture(minimumDuration: 0.5) {
            guard let onLongPress else { return }
            WKInterfaceDevice.current().play(.click)
            onLongPress()
        }
    }
}

private extension BulbProtocol.Effect {
    var shortTitle: String {
        switch self {
        case .flash: "Flash"
        case .pulse: "Pulse"
        case .rainbow: "Steps"
        case .rainbowFade: "Rainbow"
        case .candle: "Candle"
        }
    }

    var icon: String {
        switch self {
        case .flash: "bolt.fill"
        case .pulse: "waveform.path"
        case .rainbow, .rainbowFade: "rainbow"
        case .candle: "flame.fill"
        }
    }
}
