import Foundation

private func median(_ values: [Double]) -> Double {
    let sorted = values.sorted()
    return (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
}

enum RoomPosition: String, Codable, CaseIterable, Identifiable {
    case centre, floor, overhead, doorway
    var id: Self { self }

    var title: String {
        switch self {
        case .centre: "Centre"
        case .floor: "Floor"
        case .overhead: "Overhead"
        case .doorway: "Doorway"
        }
    }

    var instruction: String {
        switch self {
        case .centre: "Stand in the centre and hold the phone at waist height."
        case .floor: "Set the phone flat on the floor in the centre."
        case .overhead: "Stand in the centre and hold the phone comfortably above your head."
        case .doorway: "Stand in the doorway and hold the phone at waist height."
        }
    }

    var preparationSeconds: Int { self == .floor || self == .overhead ? 5 : 2 }
    static let seconds = 8
}

struct SpotCheck: Codable {
    static let duration = 20
    let started: Date
    var samples: [SignalObservation] = []
    var pauses: [DateInterval]?
    var point: PointData?
    var position: RoomPosition?
    var doorway: String?
    var connectedRoom: UUID?
    var calibrationRun: UUID?

    struct Summary {
        let started: Date
        let levels: [UUID: Double]
        let names: [UUID: String]
        let counts: [UUID: Int]
    }

    func summary() -> Summary {
        let duration = position != nil ? RoomPosition.seconds : (point == nil ? Self.duration : PointData.seconds)
        var bins: [UUID: [Int: [Double]]] = [:]
        var names: [UUID: String] = [:]
        var counts: [UUID: Int] = [:]
        for sample in samples {
            let age = sample.timestamp.timeIntervalSince(started) - (pauses ?? []).filter { $0.end <= sample.timestamp }.reduce(0) { $0 + $1.duration }
            guard age >= 0, age < Double(duration) else { continue }
            let id = sample.deviceId
            counts[id, default: 0] += 1
            if let data = sample.advertisement["localName"], let name = String(data: data, encoding: .utf8),
               !name.isEmpty { names[id] = name }
            if let rssi = sample.rssiDbm {
                bins[id, default: [:]][Int(age) / 5, default: []].append(Double(rssi))
            }
        }
        if position != nil {
            let levels = bins.compactMapValues { periods -> Double? in
                let readings = periods.values.flatMap { $0 }
                return readings.count >= 2 ? median(readings) : nil
            }
            return Summary(started: started, levels: levels, names: names, counts: counts)
        }
        // Weight each five-second period equally, regardless of advertising rate.
        let levels = bins.compactMapValues { periods -> Double? in
            guard periods.count >= (point == nil ? 3 : 4) else { return nil }
            return median(periods.values.map(median))
        }
        return Summary(started: started, levels: levels, names: names, counts: counts)
    }
}

