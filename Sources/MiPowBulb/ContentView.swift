import AppKit
import CoreBluetooth
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var manager: BulbManager

    var body: some View {
        NavigationSplitView {
            DeviceListView()
                .navigationSplitViewColumnWidth(min: 220, ideal: 240)
        } detail: {
            if manager.connectionState == .connected {
                ControlView()
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "lightbulb").font(.system(size: 48)).foregroundStyle(.secondary)
                    Text(statusText).foregroundStyle(.secondary)
                    if manager.connectionState == .connecting { ProgressView() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var statusText: String {
        switch manager.bluetoothState {
        case .poweredOff: return "Bluetooth is off."
        case .unauthorized: return "Bluetooth access denied – allow it in System Settings › Privacy & Security › Bluetooth."
        case .unsupported: return "Bluetooth LE is not supported on this Mac."
        default: break
        }
        return manager.connectionState == .connecting
            ? "Connecting to \(manager.connectedName ?? "bulb")…"
            : "Select a bulb from the list."
    }
}

struct DeviceListView: View {
    @EnvironmentObject private var manager: BulbManager
    @State private var showAll = false

    var body: some View {
        List {
            Section("Bulbs") {
                ForEach(manager.bulbs.filter { showAll || $0.isKnownBulb }) { bulb in
                    Button { manager.connect(bulb) } label: {
                        HStack {
                            Image(systemName: bulb.isKnownBulb ? "lightbulb.fill" : "dot.radiowaves.left.and.right")
                            VStack(alignment: .leading) {
                                Text(bulb.name)
                                Text("\(bulb.serviceID.map { "svc \($0) · " } ?? "")\(bulb.rssi) dBm")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(alignment: .leading, spacing: 6) {
                Toggle("Show all BLE devices", isOn: $showAll).font(.caption)
                HStack {
                    Button(manager.isScanning ? "Scanning…" : "Scan") { manager.startScan() }
                        .disabled(manager.isScanning || manager.bluetoothState != .poweredOn)
                    if manager.connectionState != .disconnected {
                        Button("Disconnect") { manager.disconnect() }
                    }
                }
            }
            .padding(10)
        }
    }
}

struct ControlView: View {
    @EnvironmentObject private var manager: BulbManager

    @AppStorage("color") private var colorHex = "FF8800"
    @AppStorage("white") private var white = 0.0
    @AppStorage("speed") private var speed = 60.0
    @State private var isOn = true
    @State private var effect: BulbProtocol.Effect = .rainbowFade
    @State private var pendingSend: DispatchWorkItem?

    private var color: Binding<Color> {
        Binding(
            get: { Color(hex: colorHex) },
            set: { colorHex = $0.hexString; isOn = true; scheduleSend() }
        )
    }

    var body: some View {
        Form {
            Section {
                HStack {
                    Label(manager.connectedName ?? "Bulb", systemImage: "lightbulb.fill")
                        .font(.title2)
                    if let b = manager.battery { Text("🔋 \(b)%").foregroundStyle(.secondary) }
                    Spacer()
                    Toggle("Power", isOn: Binding(get: { isOn }, set: { isOn = $0; sendPower() }))
                        .toggleStyle(.switch)
                }
            }

            Section(manager.isColorBulb ? "Color" : "Brightness") {
                if manager.isColorBulb {
                    ColorPicker("Color", selection: color, supportsOpacity: false)
                    HStack(spacing: 8) {
                        ForEach(["FF0000", "FF8800", "FFFF00", "00FF00", "00FFFF", "0000FF", "FF00FF", "000000"], id: \.self) { hex in
                            Circle().fill(Color(hex: hex))
                                .overlay(Circle().stroke(.secondary, lineWidth: hex == colorHex ? 2 : 0.5))
                                .frame(width: 22, height: 22)
                                .onTapGesture { color.wrappedValue = Color(hex: hex) }
                        }
                    }
                }
                LabeledContent(manager.isColorBulb ? "White LED" : "Level") {
                    Slider(value: $white, in: 0...255) { editing in if !editing { isOn = true; scheduleSend() } }
                        .onChange(of: white) { _ in scheduleSend() }
                }
            }

            if manager.isColorBulb {
                Section("Effect") {
                    Picker("Mode", selection: $effect) {
                        ForEach(BulbProtocol.Effect.allCases) { Text($0.title).tag($0) }
                    }
                    LabeledContent("Speed") {
                        HStack {
                            Text("fast").font(.caption)
                            Slider(value: $speed, in: BulbProtocol.speedRange)
                            Text("slow").font(.caption)
                        }
                    }
                    HStack {
                        Button("Start effect") {
                            let c = rgb
                            isOn = true
                            manager.setEffect(effect, white: UInt8(white), red: c.r, green: c.g, blue: c.b, speed: UInt8(speed))
                        }
                        Button("Stop effect") { sendColorNow() }
                    }
                }
            }

            Section("Log") {
                ScrollView {
                    Text(manager.log.suffix(40).joined(separator: "\n"))
                        .font(.system(.caption, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(height: 110)
            }
        }
        .formStyle(.grouped)
    }

    private var rgb: (r: UInt8, g: UInt8, b: UInt8) {
        let v = UInt32(colorHex, radix: 16) ?? 0
        return (UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF))
    }

    /// Coalesces rapid picker/slider updates so the bulb isn't flooded with writes.
    private func scheduleSend() {
        pendingSend?.cancel()
        let work = DispatchWorkItem { sendColorNow() }
        pendingSend = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: work)
    }

    private func sendColorNow() {
        let c = rgb
        manager.setColor(white: UInt8(white), red: c.r, green: c.g, blue: c.b)
    }

    private func sendPower() {
        let c = rgb
        var w = UInt8(white)
        // If everything is black, "on" would do nothing – fall back to full white.
        if isOn, c.r == 0, c.g == 0, c.b == 0, w == 0 { w = 255; white = 255 }
        manager.setPower(isOn, white: w, red: c.r, green: c.g, blue: c.b)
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

    var hexString: String {
        let ns = NSColor(self).usingColorSpace(.sRGB) ?? .black
        let r = Int((ns.redComponent * 255).rounded())
        let g = Int((ns.greenComponent * 255).rounded())
        let b = Int((ns.blueComponent * 255).rounded())
        return String(format: "%02X%02X%02X", r, g, b)
    }
}
