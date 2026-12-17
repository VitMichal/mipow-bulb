import CoreBluetooth
import SwiftUI

struct WatchDeviceListView: View {
    @EnvironmentObject private var manager: BulbManager
    @State private var showAll = false

    var body: some View {
        List {
            if let message = statusMessage {
                Text(message).font(.footnote).foregroundStyle(.secondary)
            }
            if manager.connectionState == .connecting {
                HStack {
                    ProgressView().frame(width: 24)
                    Text("Connecting…")
                }
            }
            ForEach(manager.bulbs.filter { showAll || $0.isKnownBulb }) { bulb in
                Button { manager.connect(bulb) } label: {
                    VStack(alignment: .leading) {
                        Label(bulb.name, systemImage: bulb.isKnownBulb ? "lightbulb.fill" : "dot.radiowaves.left.and.right")
                        Text("\(bulb.rssi) dBm").font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            Button {
                manager.startScan()
            } label: {
                Label(manager.isScanning ? "Scanning…" : "Scan", systemImage: "arrow.clockwise")
            }
            .disabled(manager.isScanning || manager.bluetoothState != .poweredOn)
            Toggle("All devices", isOn: $showAll).font(.footnote)
        }
        .navigationTitle("Bulbs")
    }

    private var statusMessage: String? {
        switch manager.bluetoothState {
        case .poweredOff: "Bluetooth is off."
        case .unauthorized: "Allow Bluetooth for this app in Settings › Privacy."
        case .unsupported: "Bluetooth LE isn't available here."
        default: manager.bulbs.isEmpty && !manager.isScanning ? "No bulbs found. Tap Scan." : nil
        }
    }
}
