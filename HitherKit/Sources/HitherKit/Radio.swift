import CoreBluetooth
import SwiftUI

extension RoomMonitor: CBCentralManagerDelegate {
    func startRoomRadio() -> Bool {
        guard !roomScanning, let central, central.state == .poweredOn else { return false }
        roomScanning = true
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        return true
    }

    func stopRoomRadio() {
        guard roomScanning else { return }
        central?.stopScan()
        roomScanning = false
    }


    func refresh(request: Bool = false) {
        let auth = CBManager.authorization
        let state: String = switch auth {
        case .allowedAlways: "Allowed"
        case .notDetermined: "Not requested"
        case .restricted: "Restricted"
        case .denied: "Denied"
        @unknown default: "Unknown"
        }
        if state != permission {
            permission = state
            record("permission.bluetooth", ["state": state])
        }
        if central == nil && (request || auth == .allowedAlways) {
            central = CBCentralManager(delegate: self, queue: .main,
                                       options: [CBCentralManagerOptionShowPowerAlertKey: false])
        }
    }

    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        radio = switch central.state {
        case .poweredOn: "On"
        case .poweredOff: "Off"
        case .unsupported: "Unsupported"
        case .unauthorized: "Unauthorized"
        case .resetting: "Resetting"
        default: "Unknown"
        }
        if central.state != .poweredOn {
            pause()
            rooms.interrupt()
        }
        refresh()
        reconcile()
    }

    public func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard roomScanning else { return }
        let now = Date()
        let id = peripheral.identifier
        if running {
            receive(SignalObservation(deviceId: id, timestamp: now,
                                            rssiDbm: RSSI.intValue == 127 ? nil : RSSI.intValue, advertisement: [:]))
            return
        }
        var raw: [String: Data] = [:]
        for (key, value) in advertisementData {
            switch value {
            case let bytes as Data: raw[key] = bytes
            case let services as [CBUUID: Data]:
                for (uuid, bytes) in services { raw[key + "." + uuid.uuidString] = bytes }
            case let ids as [CBUUID]: raw[key] = Data(ids.map(\.uuidString).joined(separator: ",").utf8)
            default: raw[key] = Data(String(describing: value).utf8)
            }
        }
        rooms.receive(SignalObservation(deviceId: id, timestamp: now,
                                        rssiDbm: RSSI.intValue == 127 ? nil : RSSI.intValue, advertisement: raw))
    }
}

struct BluetoothSection: View {
    @ObservedObject var model: RoomMonitor

    var body: some View {
        Section("Bluetooth") {
            LabeledContent("Permission", value: model.permission)
            LabeledContent("Radio", value: model.radio)
            if model.permission == "Not requested" {
                Button("Check Bluetooth access") { model.refresh(request: true) }
            } else if model.permission == "Denied" {
                Text("Allow Bluetooth for this app in Settings to check the radio.")
            } else if model.permission == "Restricted" {
                Text("Device restrictions prevent Bluetooth access.")
            } else if model.radio == "Off" {
                Text("Turn on Bluetooth in Settings to use nearby signals.")
            }
        }
    }
}

