import CoreLocation
import CoreMotion
import NetworkExtension
import SwiftUI

final class PointSensors: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let researchMotionInterval = 0.04

    private let location = CLLocationManager()
    private let motion = CMMotionManager()
    private let air = CMAltimeter()
    private var token: UUID?
    private var continuous = false
    private var monitoring = false
    private var start = Date()
    private var data = PointData()
    @Published private(set) var access = "Checking"
    @Published private(set) var status: [String: String] = [:]

    override init() {
        super.init()
        location.delegate = self
        location.desiredAccuracy = kCLLocationAccuracyBest
        locationManagerDidChangeAuthorization(location)
    }

    func request() { location.requestWhenInUseAuthorization() }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            access = manager.accuracyAuthorization == .fullAccuracy ? "Precise" : "Approximate"
        case .denied: access = "Denied"
        case .restricted: access = "Restricted"
        case .notDetermined: access = "Not requested"
        @unknown default: access = "Unknown"
        }
        if let token, !monitoring { startLocation(token) }
    }

    private func startLocation(_ id: UUID) {
        status["location"] = access
        guard access == "Precise" || access == "Approximate" else {
            status["wifi"] = "Needs precise location"
            return
        }
        location.startUpdatingLocation()
        guard access == "Precise" else {
            status["wifi"] = "Needs precise location"
            return
        }
        status["wifi"] = "Checking"
        NEHotspotNetwork.fetchCurrent { [weak self] network in
            DispatchQueue.main.async {
                guard let self, self.token == id, self.access == "Precise" else { return }
                if let address = network?.bssid, !address.isEmpty, address != "00:00:00:00:00:00" {
                    self.data.accessPoint = address
                    self.status["wifi"] = "Available"
                } else { self.status["wifi"] = "Unavailable" }
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard token != nil else { return }
        for fix in locations where valid(fix.timestamp) && fix.horizontalAccuracy >= 0 {
            let vertical = fix.verticalAccuracy >= 0
            data.location.append(.init(time: fix.timestamp, latitude: fix.coordinate.latitude,
                                       longitude: fix.coordinate.longitude, accuracy: fix.horizontalAccuracy,
                                       altitude: vertical ? fix.altitude : nil,
                                       verticalAccuracy: vertical ? fix.verticalAccuracy : nil))
            if status["location"] != access { status["location"] = access }
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if token != nil { status["location"] = "Unavailable" }
    }

    private func valid(_ time: Date) -> Bool {
        let elapsed = time.timeIntervalSince(start)
        return elapsed >= 0 && (continuous || elapsed < Double(PointData.seconds)) && PointData.isRecent(time, at: Date())
    }

    func begin(at date: Date, continuous: Bool = false, monitoring: Bool = false) {
        self.monitoring = monitoring
        self.continuous = continuous
        let id = UUID()
        start = date
        token = id
        data = PointData()
        status = ["motion": "Waiting", "magnetic": "Waiting", "barometer": "Waiting"]
        if !monitoring { startLocation(id) }
        let boot = Date().addingTimeInterval(-ProcessInfo.processInfo.systemUptime)
        if continuous && !monitoring { startRawMotion(id, boot: boot) }
        if CMAltimeter.isRelativeAltitudeAvailable() {
            air.startRelativeAltitudeUpdates(to: .main) { [weak self] value, error in
                guard let self, self.token == id else { return }
                guard let value, error == nil else {
                    self.status["barometer"] = "Access denied or unavailable"
                    return
                }
                let time = boot.addingTimeInterval(value.timestamp)
                guard self.valid(time) else { return }
                self.data.air.append(.init(time: time, pressureKPa: value.pressure.doubleValue,
                                           relativeMetres: value.relativeAltitude.doubleValue))
                if self.data.air.count == 1 { self.status["barometer"] = "Available" }
            }
        } else { status["barometer"] = "Unsupported" }

        guard motion.isDeviceMotionAvailable else {
            status["motion"] = "Unsupported"
            status["magnetic"] = "Unavailable"
            return
        }
        motion.deviceMotionUpdateInterval = 0.2
        let corrected = CMMotionManager.availableAttitudeReferenceFrames().contains(.xArbitraryCorrectedZVertical)
        motion.startDeviceMotionUpdates(using: corrected ? .xArbitraryCorrectedZVertical : .xArbitraryZVertical,
                                        to: .main) { [weak self] value, error in
            guard let self, self.token == id else { return }
            guard let value, error == nil else {
                self.status["motion"] = "Unavailable"
                return
            }
            let time = boot.addingTimeInterval(value.timestamp)
            guard self.valid(time) else { return }
            let a = value.userAcceleration, r = value.rotationRate, attitude = value.attitude
            let field = value.magneticField.field
            let gravity = value.gravity
            let calibrated = corrected && value.magneticField.accuracy != .uncalibrated
            self.data.motion.append(.init(time: time, acceleration: [a.x,a.y,a.z], rotation: [r.x,r.y,r.z],
                                          attitude: [attitude.pitch, attitude.roll, attitude.yaw],
                                          magnetic: calibrated ? [field.x,field.y,field.z] : nil,
                                          gravity: self.continuous ? [gravity.x, gravity.y, gravity.z] : nil,
                                          magneticAccuracy: self.continuous ? Int(value.magneticField.accuracy.rawValue) : nil))
            if self.data.motion.count == 1 { self.status["motion"] = "Available" }
            if calibrated && self.status["magnetic"] != "Available" { self.status["magnetic"] = "Available" }
        }
    }

    private func startRawMotion(_ id: UUID, boot: Date) {
        data.accelerometer = []
        data.gyroscope = []
        if motion.isAccelerometerAvailable {
            motion.accelerometerUpdateInterval = Self.researchMotionInterval
            motion.startAccelerometerUpdates(to: .main) { [weak self] value, _ in
                guard let self, self.token == id, let value else { return }
                let time = boot.addingTimeInterval(value.timestamp)
                guard self.valid(time) else { return }
                let a = value.acceleration
                self.data.accelerometer?.append(.init(time: time, vector: [a.x, a.y, a.z]))
            }
        }
        if motion.isGyroAvailable {
            motion.gyroUpdateInterval = Self.researchMotionInterval
            motion.startGyroUpdates(to: .main) { [weak self] value, _ in
                guard let self, self.token == id, let value else { return }
                let time = boot.addingTimeInterval(value.timestamp)
                guard self.valid(time) else { return }
                let r = value.rotationRate
                self.data.gyroscope?.append(.init(time: time, vector: [r.x, r.y, r.z]))
            }
        }
    }

    // Drain a short interval while keeping the altimeter and attitude reference running.
    func takeInterval() -> PointData {
        data.status = status
        let interval = data
        data = PointData()
        data.accessPoint = interval.accessPoint
        if continuous && !monitoring {
            data.accelerometer = []
            data.gyroscope = []
        }
        return interval
    }

    @discardableResult func end() -> PointData {
        token = nil
        continuous = false
        location.stopUpdatingLocation()
        motion.stopDeviceMotionUpdates()
        motion.stopAccelerometerUpdates()
        motion.stopGyroUpdates()
        air.stopRelativeAltitudeUpdates()
        if data.location.isEmpty && ["Precise", "Approximate"].contains(access) { status["location"] = "No fresh fix" }
        for key in ["motion", "magnetic", "barometer", "wifi"] where ["Checking","Waiting"].contains(status[key]) {
            status[key] = "No readings"
        }
        data.status = status
        defer { data = PointData() }
        return data
    }
}
