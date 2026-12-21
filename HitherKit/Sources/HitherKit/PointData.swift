import Foundation

public struct PointData: Codable {
    static let seconds = 30

    static func isRecent(_ time: Date, at now: Date) -> Bool {
        abs(now.timeIntervalSince(time)) < 5
    }

    public struct Fix: Codable {
        public let time: Date
        public let latitude, longitude, accuracy: Double
        public let altitude, verticalAccuracy: Double?
    }

    public struct Motion: Codable {
        public let time: Date
        public let acceleration, rotation, attitude: [Double]
        public let magnetic: [Double]?
        public var gravity: [Double]?
        public var magneticAccuracy: Int?
    }

    public struct VectorSample: Codable {
        public let time: Date
        public let vector: [Double]
    }

    public struct Pedometer: Codable {
        public let start, end: Date
        public let steps: Int
        public let distanceMetres: Double?
        public let floorsAscended, floorsDescended: Int?
    }

    public struct Air: Codable {
        public let time: Date
        public let pressureKPa, relativeMetres: Double
    }

    public var location: [Fix] = []
    public var motion: [Motion] = []
    public var air: [Air] = []
    public var accelerometer: [VectorSample]?
    public var gyroscope: [VectorSample]?
    public var accessPoint: String?
    public var status: [String: String] = [:]

    mutating func retainReadings(from start: Date, until end: Date) {
        location = location.filter { $0.time >= start && $0.time < end }
        motion = motion.filter { $0.time >= start && $0.time < end }
        air = air.filter { $0.time >= start && $0.time < end }
    }

    private func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        return (sorted[(values.count - 1) / 2] + sorted[values.count / 2]) / 2
    }

    // Only allow listed measurements into JSONL. Exact fixes and network identity stay local.
    func summary() -> [String: String] {
        func magnitude(_ vector: [Double]) -> Double {
            sqrt(vector.reduce(0) { $0 + $1 * $1 })
        }
        var fields = ["motionCount": String(motion.count), "airCount": String(air.count),
                      "locationCount": String(location.count), "durationSec": String(Self.seconds)]
        for key in ["location", "wifi", "motion", "barometer", "magnetic"] {
            fields[key] = status[key] ?? "Unknown"
        }
        func add(_ key: String, _ value: Double?) {
            if let value, value.isFinite { fields[key] = String(value) }
        }
        let magnetic = motion.compactMap(\.magnetic).map(magnitude)
        add("fieldMicroTesla", median(magnetic))
        add("pressureKPa", median(air.map(\.pressureKPa)))
        add("relativeMetres", median(air.map(\.relativeMetres)))
        add("accuracyMetres", median(location.map(\.accuracy)))
        add("verticalAccuracyMetres", median(location.compactMap(\.verticalAccuracy)))
        add("motionG", median(motion.map { magnitude($0.acceleration) }))
        add("rotationRadSec", median(motion.map { magnitude($0.rotation) }))
        add("pitchRad", median(motion.map { $0.attitude[0] }))
        add("rollRad", median(motion.map { $0.attitude[1] }))
        return fields
    }
}


public struct BeaconTarget: Codable, Identifiable {
    public var roomID: UUID?
    public let id: UUID
    public let name: String
    public let uuid: UUID
    public let major, minor: UInt16

    public init?(name: String, uuid: String, major: String, minor: String) {
        let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var value = uuid.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.count == 32 {
            for offset in [20, 16, 12, 8] {
                value.insert("-", at: value.index(value.startIndex, offsetBy: offset))
            }
        }
        guard !label.isEmpty, let identity = UUID(uuidString: value),
              let major = UInt16(major.trimmingCharacters(in: .whitespacesAndNewlines)),
              let minor = UInt16(minor.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        id = UUID()
        self.name = label
        self.uuid = identity
        self.major = major
        self.minor = minor
    }

    func matches(_ other: Self) -> Bool {
        uuid == other.uuid && major == other.major && minor == other.minor
    }
}

public struct BeaconSample: Codable {
    public let id: UUID
    public let time: Date
    public let rssiDbm: Int
}

