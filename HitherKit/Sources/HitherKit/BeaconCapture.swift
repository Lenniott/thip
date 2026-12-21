import CoreLocation
import SwiftUI

final class BeaconCapture: NSObject, CLLocationManagerDelegate {
    let targets: [BeaconTarget]
    private let manager = CLLocationManager()
    private let constraints: [CLBeaconIdentityConstraint]
    private var results: [UUID: String] = [:]
    private var pending: [BeaconSample] = []
    private var latest: [UUID: BeaconSample] = [:]
    private var failures: [UUID: Int] = [:]
    private var started: Date?
    private var status = "Waiting"

    init(targets: [BeaconTarget]) {
        self.targets = targets
        constraints = Set(targets.map(\.uuid)).map { CLBeaconIdentityConstraint(uuid: $0) }
        super.init()
    }

    func start(at date: Date) {
        guard !targets.isEmpty else { return }
        started = date
        manager.delegate = self
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
        locationManagerDidChangeAuthorization(manager)
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard started != nil else { return }
        guard manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways,
              manager.accuracyAuthorization == .fullAccuracy else {
            stopRanging()
            status = "Allow precise location"
            return
        }
        guard CLLocationManager.isRangingAvailable() else {
            status = "Ranging unavailable"
            return
        }
        status = "Waiting for iOS"
        for constraint in constraints where !manager.rangedBeaconConstraints.contains(constraint) {
            manager.startRangingBeacons(satisfying: constraint)
        }
    }

    func locationManager(_ manager: CLLocationManager, didRange beacons: [CLBeacon],
                         satisfying constraint: CLBeaconIdentityConstraint) {
        guard let started else { return }
        let now = Date()
        for target in targets where target.uuid == constraint.uuid {
            failures[target.id] = nil
            results[target.id] = beacons.isEmpty ? "No broadcast found" : "Check major and minor"
            for beacon in beacons where beacon.uuid == target.uuid &&
                beacon.major.uint16Value == target.major && beacon.minor.uint16Value == target.minor {
                guard beacon.timestamp >= started, PointData.isRecent(beacon.timestamp, at: now) else {
                    results[target.id] = "Stale reading"
                    continue
                }
                let sample = BeaconSample(id: target.id, time: beacon.timestamp, rssiDbm: beacon.rssi)
                pending.append(sample)
                if sample.rssiDbm < 0 {
                    latest[target.id] = sample
                    results[target.id] = "Signal expired"
                } else {
                    results[target.id] = "Seen without RSSI"
                }
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailRangingFor constraint: CLBeaconIdentityConstraint,
                         error: Error) {
        for target in targets where target.uuid == constraint.uuid {
            failures[target.id] = (error as NSError).code
            latest[target.id] = nil
        }
    }

    struct Reading: Identifiable {
        let target: BeaconTarget
        let status: String
        let rssi: Int?
        var id: UUID { target.id }
        var display: String { rssi.map { "\($0) dBm" } ?? status }
    }

    func readings(at date: Date) -> [Reading] {
        targets.map { target in
            if let code = failures[target.id] {
                return Reading(target: target, status: "Ranging error (\(code))", rssi: nil)
            }
            guard let sample = latest[target.id], PointData.isRecent(sample.time, at: date) else {
                return Reading(target: target, status: results[target.id] ?? status, rssi: nil)
            }
            return Reading(target: target, status: "Recent signal", rssi: sample.rssiDbm)
        }
    }

    func drain() -> [BeaconSample]? {
        defer { pending.removeAll() }
        return targets.isEmpty ? nil : pending
    }

    private func stopRanging() {
        for constraint in manager.rangedBeaconConstraints {
            manager.stopRangingBeacons(satisfying: constraint)
        }
        latest.removeAll()
        failures.removeAll()
        results.removeAll()
    }

    func stop() {
        started = nil
        manager.delegate = nil
        stopRanging()
    }
}

struct BeaconSetup: View {
    @ObservedObject var watch: RoomMonitor
    @State private var name = ""
    @State private var uuid = ""
    @State private var major = ""
    @State private var minor = ""

    private var candidate: BeaconTarget? {
        BeaconTarget(name: name, uuid: uuid, major: major, minor: minor)
    }

    var body: some View {
        Form {
            if !watch.beacons.isEmpty {
                Section("Saved on this iPhone") {
                    ForEach($watch.beacons) { $beacon in
                        VStack(alignment: .leading) {
                            Text(beacon.name)
                            Picker("Room", selection: $beacon.roomID) {
                                Text("Unassigned").tag(UUID?.none)
                                ForEach(watch.rooms.rooms.filter { !$0.outside }) { room in
                                    Text(room.name).tag(Optional(room.id))
                                }
                            }
                            Text("\(beacon.uuid.uuidString) · \(String(beacon.major)) / \(String(beacon.minor))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .onDelete { watch.beacons.remove(atOffsets: $0) }
                }
            }
            Section {
                TextField("Label", text: $name)
                TextField("UUID", text: $uuid, axis: .vertical)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                TextField("Major", text: $major).keyboardType(.numberPad)
                TextField("Minor", text: $minor).keyboardType(.numberPad)
                if let candidate, watch.beacons.contains(where: { $0.matches(candidate) }) {
                    Text("This iBeacon is already saved.")
                } else {
                    Button("Add iBeacon") {
                        guard let candidate else { return }
                        watch.beacons.append(candidate)
                        name = ""
                        uuid = ""
                        major = ""
                        minor = ""
                    }.disabled(candidate == nil)
                }
            } footer: {
                Text("Copy the UUID with or without hyphens. Major and minor each range from 0 to 65535. Enable precise location for live readings.")
            }
        }
        .navigationTitle("iBeacons")
    }
}
