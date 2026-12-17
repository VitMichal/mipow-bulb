import SwiftUI

/// Three vertical pages: power, color, effects. The Digital Crown controls the main value on each page.
struct WatchControlView: View {
    @EnvironmentObject private var manager: BulbManager

    var body: some View {
        TabView {
            PowerPage()
            if manager.isColorBulb {
                ColorPage()
                EffectsPage()
            }
        }
        .tabViewStyle(.verticalPage)
        .navigationTitle(manager.connectedName ?? "Bulb")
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
    @State private var crown = 60.0
    @State private var running: BulbProtocol.Effect?

    var body: some View {
        ScrollView {
            VStack(spacing: 4) {
                Text("Speed: \(speedLabel)  ·  Crown").font(.caption2).foregroundStyle(.secondary)
                ForEach(BulbProtocol.Effect.allCases) { effect in
                    Button {
                        running = effect
                        light.startEffect(effect, on: manager)
                    } label: {
                        HStack {
                            Text(effect.title)
                            Spacer()
                            if running == effect { Image(systemName: "checkmark") }
                        }
                    }
                }
                Button("Stop", role: .destructive) {
                    running = nil
                    light.sendNow(to: manager)
                }
            }
        }
        .focusable()
        .digitalCrownRotation($crown, from: BulbProtocol.speedRange.lowerBound, through: BulbProtocol.speedRange.upperBound,
                               by: 5, sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
        .onAppear { crown = light.speed }
        .onChange(of: crown) { _, new in
            light.speed = new
            if let running { light.startEffect(running, on: manager) }
        }
    }

    private var speedLabel: String {
        let r = BulbProtocol.speedRange
        let fraction = (crown - r.lowerBound) / (r.upperBound - r.lowerBound)
        return fraction < 0.33 ? "fast" : fraction < 0.66 ? "medium" : "slow"
    }
}
