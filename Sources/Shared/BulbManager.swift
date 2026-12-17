import CoreBluetooth
import Foundation
import Combine

struct DiscoveredBulb: Identifiable, Equatable {
    let id: UUID
    let peripheral: CBPeripheral
    var name: String
    var rssi: Int
    var serviceID: String?
    var isKnownBulb: Bool { serviceID != nil || name.uppercased().contains("PLAYBULB") || name.uppercased().contains("MIPOW") }
}

@MainActor
final class BulbManager: NSObject, ObservableObject {
    enum ConnectionState: Equatable { case disconnected, connecting, connected }

    @Published private(set) var bluetoothState: CBManagerState = .unknown
    @Published private(set) var isScanning = false
    @Published private(set) var bulbs: [DiscoveredBulb] = []
    @Published private(set) var connectionState: ConnectionState = .disconnected
    @Published private(set) var connectedName: String?
    @Published private(set) var isColorBulb = true
    @Published private(set) var battery: Int?
    /// The bulb's wake-up timer as last read from it, or nil if not read (yet) or not supported.
    @Published private(set) var wakeTimer: BulbProtocol.TimerState?
    /// The model's 16-bit service ID (e.g. "FF02"); it decides the timer command layout.
    @Published private(set) var serviceID: String?
    @Published var log: [String] = []

    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var characteristics: [String: CBCharacteristic] = [:]
    private let lastBulbKey = "lastBulbIdentifier"
    /// Give up on a connection attempt (including service discovery) after this long, then rescan.
    private let connectTimeout: TimeInterval = 5
    private var connectTimeoutWork: DispatchWorkItem?
    private var scanStopWork: DispatchWorkItem?

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    // MARK: - Scanning / connection

    func startScan() {
        guard central.state == .poweredOn else { return }
        bulbs.removeAll()
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        isScanning = true
        // Replace any earlier stop timer, so an old one can't end this scan early.
        scanStopWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.stopScan() }
        scanStopWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 15, execute: work)
    }

    func stopScan() {
        scanStopWork?.cancel()
        scanStopWork = nil
        if central.isScanning { central.stopScan() }
        isScanning = false
    }

    private func startConnectTimeout() {
        connectTimeoutWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.connectionState == .connecting else { return }
            self.append("⏱ No connection after \(Int(self.connectTimeout)) s – giving up and rescanning")
            self.disconnect()
            self.startScan()
        }
        connectTimeoutWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + connectTimeout, execute: work)
    }

    private func cancelConnectTimeout() {
        connectTimeoutWork?.cancel()
        connectTimeoutWork = nil
    }

    func connect(_ bulb: DiscoveredBulb) {
        stopScan()
        disconnect()
        peripheral = bulb.peripheral
        bulb.peripheral.delegate = self
        connectionState = .connecting
        connectedName = bulb.name
        serviceID = bulb.serviceID
        central.connect(bulb.peripheral)
        startConnectTimeout()
        UserDefaults.standard.set(bulb.id.uuidString, forKey: lastBulbKey)
        append("Connecting to \(bulb.name)…")
    }

    func disconnect() {
        cancelConnectTimeout()
        if let p = peripheral { central.cancelPeripheralConnection(p) }
        peripheral = nil
        cancelConnectTimeout()
        characteristics.removeAll()
        connectionState = .disconnected
        battery = nil
        wakeTimer = nil
    }

    private func reconnectLastBulb() {
        guard let idString = UserDefaults.standard.string(forKey: lastBulbKey),
              let id = UUID(uuidString: idString),
              let p = central.retrievePeripherals(withIdentifiers: [id]).first else { return }
        peripheral = p
        p.delegate = self
        connectionState = .connecting
        connectedName = p.name ?? "Playbulb"
        serviceID = nil // learned from the discovered services
        central.connect(p)
        startConnectTimeout()
        append("Reconnecting to last bulb \(connectedName ?? "")…")
    }

    // MARK: - Commands

    func setPower(_ on: Bool, white: UInt8, red: UInt8, green: UInt8, blue: UInt8) {
        if on {
            setColor(white: white, red: red, green: green, blue: blue)
        } else if isColorBulb {
            write(BulbProtocol.colorPayload(white: 0, red: 0, green: 0, blue: 0), to: BulbProtocol.color)
        } else {
            write(BulbProtocol.brightnessPayload(level: 0), to: BulbProtocol.brightness)
        }
    }

    func setColor(white: UInt8, red: UInt8, green: UInt8, blue: UInt8) {
        if isColorBulb {
            write(BulbProtocol.colorPayload(white: white, red: red, green: green, blue: blue), to: BulbProtocol.color)
        } else {
            // Mono bulb: map overall intensity to 0…20 like the Android app does.
            let level = UInt8((Double(max(white, red, green, blue)) / 255.0 * 20).rounded())
            write(BulbProtocol.brightnessPayload(level: level), to: BulbProtocol.brightness)
        }
    }

    func setEffect(_ effect: BulbProtocol.Effect, white: UInt8, red: UInt8, green: UInt8, blue: UInt8, speed: UInt8) {
        write(BulbProtocol.effectPayload(white: white, red: red, green: green, blue: blue, effect: effect, speed: speed),
              to: BulbProtocol.effect)
    }

    /// Sets the bulb's wake-up timer: at hour:minute the light comes on in this color,
    /// brightening over `fadeMinutes` (0…30). Also sets the bulb's clock to now.
    func setWakeTimer(hour: Int, minute: Int, white: UInt8, red: UInt8, green: UInt8, blue: UInt8,
                      fadeMinutes: Int, repeatDaily: Bool = true) {
        write(BulbProtocol.timerPayload(serviceID: serviceID, hour: hour, minute: minute,
                                        white: white, red: red, green: green, blue: blue,
                                        fadeMinutes: fadeMinutes, repeatDaily: repeatDaily),
              to: BulbProtocol.timer)
        readTimersSoon()
    }

    func clearWakeTimer() {
        write(BulbProtocol.timerOffPayload(serviceID: serviceID), to: BulbProtocol.timer)
        readTimersSoon()
    }

    var supportsTimer: Bool { characteristics[BulbProtocol.shortID(BulbProtocol.timer)] != nil }

    private func readTimersSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let self, let p = self.peripheral,
                  let ch = self.characteristics[BulbProtocol.shortID(BulbProtocol.timer)] else { return }
            p.readValue(for: ch)
        }
    }

    private func write(_ data: Data, to uuid: CBUUID) {
        let key = BulbProtocol.shortID(uuid)
        guard let p = peripheral, connectionState == .connected, let ch = characteristics[key] else {
            append("⚠️ Can't write \(key): not connected or characteristic missing")
            return
        }
        let type: CBCharacteristicWriteType = ch.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        p.writeValue(data, for: ch, type: type)
        append("→ \(key): \(data.map { String(format: "%02X", $0) }.joined(separator: " "))")
    }

    private func append(_ line: String) {
        log.append(line)
        if log.count > 200 { log.removeFirst(log.count - 200) }
    }
}

// MARK: - CBCentralManagerDelegate

extension BulbManager: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            bluetoothState = central.state
            if central.state == .poweredOn {
                // Launch with `-noAutoConnect YES` to stay on the bulb list (used for README screenshots).
                if !UserDefaults.standard.bool(forKey: "noAutoConnect") { reconnectLastBulb() }
                if connectionState == .disconnected { startScan() }
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                                    advertisementData: [String: Any], rssi RSSI: NSNumber) {
        MainActor.assumeIsolated {
            let advertised = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []
            let serviceID = advertised.map(BulbProtocol.shortID).first { BulbProtocol.knownServiceIDs.contains($0) }
            let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name ?? "Unknown"
            let bulb = DiscoveredBulb(id: peripheral.identifier, peripheral: peripheral, name: name,
                                      rssi: RSSI.intValue, serviceID: serviceID)
            if let i = bulbs.firstIndex(where: { $0.id == bulb.id }) {
                bulbs[i] = bulb
            } else {
                bulbs.append(bulb)
            }
            bulbs.sort { ($0.isKnownBulb ? 0 : 1, -$0.rssi) < ($1.isKnownBulb ? 0 : 1, -$1.rssi) }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated {
            append("Connected, discovering services…")
            peripheral.discoverServices(nil)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated {
            append("❌ Failed to connect: \(error?.localizedDescription ?? "unknown")")
            cancelConnectTimeout()
            connectionState = .disconnected
            startScan()
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated {
            append("Disconnected\(error.map { ": \($0.localizedDescription)" } ?? "")")
            if self.peripheral?.identifier == peripheral.identifier {
                characteristics.removeAll()
                connectionState = .disconnected
            }
        }
    }
}

// MARK: - CBPeripheralDelegate

extension BulbManager: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            for s in peripheral.services ?? [] {
                let id = BulbProtocol.shortID(s.uuid)
                append("Service \(id)")
                if serviceID == nil, BulbProtocol.knownServiceIDs.contains(id) { serviceID = id }
                peripheral.discoverCharacteristics(nil, for: s)
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        MainActor.assumeIsolated {
            for ch in service.characteristics ?? [] {
                characteristics[BulbProtocol.shortID(ch.uuid)] = ch
            }
            let colorKey = BulbProtocol.shortID(BulbProtocol.color)
            let brightKey = BulbProtocol.shortID(BulbProtocol.brightness)
            if characteristics[colorKey] != nil || characteristics[brightKey] != nil {
                isColorBulb = characteristics[colorKey] != nil
                if connectionState != .connected {
                    cancelConnectTimeout()
                    connectionState = .connected
                    append("Ready (\(isColorBulb ? "color" : "mono") bulb). Characteristics: "
                           + characteristics.keys.sorted().joined(separator: ", "))
                }
            }
            if let bat = characteristics[BulbProtocol.shortID(BulbProtocol.battery)] {
                peripheral.readValue(for: bat)
            }
            if let timer = service.characteristics?.first(where: { $0.uuid == BulbProtocol.timer }) {
                peripheral.readValue(for: timer)
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        MainActor.assumeIsolated {
            if characteristic.uuid == BulbProtocol.battery, let b = characteristic.value?.first {
                battery = Int(b)
            }
            if characteristic.uuid == BulbProtocol.timer, let data = characteristic.value {
                append("← FFFE: \(data.map { String(format: "%02X", $0) }.joined(separator: " "))")
                wakeTimer = BulbProtocol.parseTimer(data)
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        MainActor.assumeIsolated {
            if let error { append("❌ Write \(BulbProtocol.shortID(characteristic.uuid)) failed: \(error.localizedDescription)") }
        }
    }
}
