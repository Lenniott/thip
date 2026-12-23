import Foundation
import CryptoKit

struct RoomWalk: Codable, Identifiable {
    let id: UUID
    let date: Date
    let levels: [UUID: Double]
    let counts: [UUID: Int]

    let sensors: [String: String]?
    let position: RoomPosition?
    let doorway: String?
    let connectedRoom: UUID?
    let calibrationRun: UUID?
    let accessPoint: String?
    let fix: PointData.Fix?

    init(id: UUID, check: SpotCheck) {
        self.id = id
        date = check.started
        let summary = check.summary()
        levels = summary.levels
        counts = summary.counts
        var summaryFields = check.point?.summary()
        if check.position != nil { summaryFields?["durationSec"] = String(RoomPosition.seconds) }
        sensors = summaryFields
        position = check.position
        doorway = check.doorway
        connectedRoom = check.connectedRoom
        calibrationRun = check.calibrationRun
        accessPoint = check.point?.accessPoint
        fix = check.point?.location.min { $0.accuracy < $1.accuracy }
    }
}

struct Room: Codable, Identifiable {
    let id: UUID
    var name: String
    let outside: Bool
    var walks: [RoomWalk] = []
    var points: [RoomWalk]?
    var area: Area?
    var corrections: [[UUID: Double]]?
    var neighbours: [UUID]?
    var kind: String?
    var connector: Bool?

    mutating func learn(_ levels: [UUID: Double]) {
        guard levels.count >= 3 else { return }
        corrections = Array(((corrections ?? []) + [levels]).suffix(5))
    }

    var hasHeightPair: Bool {
        let heights = (points ?? []).filter { $0.connectedRoom == nil && $0.position != .doorway }
        return heights.contains { $0.position == .floor } && heights.contains { $0.position == .overhead }
    }

    var centre: RoomWalk? { points?.last { ($0.position == nil || $0.position == .centre) && $0.levels.count >= 3 } }

    init(name: String, outside: Bool = false) {
        id = UUID()
        self.name = name
        self.outside = outside
    }

    // Give each walk an equal vote. Require repeat visibility and exclude
    // signals that vary widely across walks.
    var fingerprint: [UUID: Double] {
        let recent = walks.suffix(5)
        guard recent.count >= 3 else { return [:] }
        var values: [UUID: [Double]] = [:]
        for walk in recent {
            for (key, value) in walk.levels { values[key, default: []].append(value) }
        }
        return values.compactMapValues { values in
            guard values.count > recent.count / 2 else { return nil }
            let sorted = values.sorted()
            let level = (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
            guard values.filter({ abs($0 - level) <= 8 }).count > recent.count / 2 else { return nil }
            return level
        }
    }

    var ready: Bool { fingerprint.count >= 3 }
}

struct RoomMatch {
    static let version = "walk-median-v1"
    let room: UUID?
    let strongest: UUID?
    let detail: String
    let scores: [UUID: Double]

    let sharedCounts: [UUID: Int]
    private let watchMode: Bool
    let stationary: Bool
    private let references: [UUID: [UUID: Double]]

    private let profiles: [UUID: WatchProfile]?

    init(rooms: [Room], observed: [UUID: Double], stationary: Bool = false, watchMode: Bool = false,
         profiles: [UUID: WatchProfile]? = nil) {
        self.profiles = profiles
        self.watchMode = watchMode
        self.stationary = stationary
        let models = rooms.map { room in
            let levels = watchMode ? room.watchReference : (stationary ? (room.centre?.levels ?? [:]) : room.fingerprint)
            return (room.id, levels)
        }.filter { $0.1.count >= 3 }
        references = Dictionary(uniqueKeysWithValues: models)
        let loudest = observed.max { $0.value < $1.value }?.key
        let baseline = models.filter { model in model.1.max { $0.value < $1.value }?.key == loudest }
        strongest = baseline.count == 1 ? baseline.first?.0 : nil

        var counts: [UUID: Int] = [:]
        var errors: [UUID: Double] = [:]
        if let profiles {
            for (id, profile) in profiles {
                let result = profile.match(observed)
                counts[id] = result.shared
                errors[id] = result.score
            }
        }
        for (id, reference) in models where profiles == nil {
            let offsets = reference.compactMap { key, level in observed[key].map { $0 - level } }.sorted()
            counts[id] = offsets.count
            // The short Watch window can see only a fraction of a longer calibration.
            guard offsets.count >= 3 else { continue }
            if !watchMode && offsets.count * 3 < reference.count { continue }
            // Centre each change on the group median to compare relative strengths.
            // Keep an absolute component so a uniform large drop still matters.
            let centre = (offsets[(offsets.count - 1) / 2] + offsets[offsets.count / 2]) / 2
            let error = offsets.reduce(0.0) { sum, delta in
                sum + 0.6 * min(20, abs(delta)) + 0.4 * min(20, abs(delta - centre))
            }
            errors[id] = error / Double(offsets.count)
        }
        sharedCounts = counts
        scores = errors
        let ranked = errors.sorted { $0.value < $1.value }
        guard let best = ranked.first, best.value <= 8 else {
            room = nil
            detail = ranked.isEmpty ? "Too few familiar signals" : "No close match"
            return
        }
        if ranked.count > 1 && ranked[1].value - best.value < 2 {
            room = nil
            detail = "Rooms look too similar"
            return
        }
        room = best.key
        detail = best.value <= 4 ? "Close match" : "Possible match"
    }

    static func alias(_ id: UUID, launch: UUID) -> String {
        let digest = SHA256.hash(data: Data((launch.uuidString + id.uuidString).utf8))
        return digest.prefix(10).map { String(format: "%02x", $0) }.joined()
    }

    static func encodedLevels(_ input: [UUID: Double], launch: UUID) -> String {
        input.map { id, level in "\(alias(id, launch: launch))=\(level)" }.sorted().joined(separator: ",")
    }

    // Only pseudonymous, launch-scoped signal levels go to diagnostics.
    func diagnostics(rooms: [Room], observed: [UUID: Double], launch: UUID, includeReferences: Bool = true) -> [String: String] {
        func levels(_ input: [UUID: Double]) -> String {
            Self.encodedLevels(input, launch: launch)
        }
        var fields = ["algorithm": Self.version, "roomId": room?.uuidString ?? "unknown",
                      "strongest": strongest?.uuidString ?? "unknown", "quality": detail,
                      "observed": levels(observed), "maxErrorDb": "8", "marginDb": "2",
                      "minimumOverlap": watchMode ? "3" : "3 and one third", "errorCapDb": "20", "relativeWeight": "0.4"]
        if stationary { fields["algorithm"] = "centre-median-v1" }
        if !includeReferences { return fields }
        if let profiles {
            for (id, profile) in profiles {
                fields["base.\(id)"] = levels(profile.base)
                for (index, visit) in profile.visits.enumerated() {
                    fields["visit.\(id).\(index)"] = levels(visit)
                }
            }
        }
        for item in rooms {
            guard let reference = references[item.id] else { continue }
            fields["reference.\(item.id)"] = levels(reference)
            if item.outside { fields["outsideId"] = item.id.uuidString }
        }
        return fields
    }
}

struct MotionWindow {
    static let walking: TimeInterval = 3
    private var lastMovement: TimeInterval?

    mutating func duration(at time: TimeInterval, moving: Bool?) -> TimeInterval {
        if moving == true { lastMovement = time }
        guard let lastMovement else { return WatchReading.window }
        // Grow gradually to avoid bringing the previous room back after a stop.
        return min(WatchReading.window, Self.walking + max(0, time - lastMovement))
    }
}

struct WatchReading {
    static let version = "watch-v6"
    static let window: TimeInterval = 8
    // Allow older readings to stabilise a median only while that same
    // device is still being heard. A solitary fresh reading cannot score.
    static func stillVisible(_ samples: [SignalObservation], at now: Date) -> [SignalObservation] {
        let current = Set(samples.compactMap { sample -> UUID? in
            let age = now.timeIntervalSince(sample.timestamp)
            return age >= 0 && age < MotionWindow.walking && sample.rssiDbm != nil ? sample.deviceId : nil
        })
        return samples.filter { current.contains($0.deviceId) }
    }

    let duration: TimeInterval
    let match: RoomMatch
    let levels: [UUID: Double]
    let percentages: [UUID: Int]

    init(rooms: [Room], samples: [SignalObservation], at date: Date, profiles: [UUID: WatchProfile]? = nil,
         duration: TimeInterval = WatchReading.window) {
        self.duration = duration
        var values: [UUID: [Int]] = [:]
        for sample in samples {
            let age = date.timeIntervalSince(sample.timestamp)
            guard age >= 0, age < duration, let value = sample.rssiDbm else { continue }
            values[sample.deviceId, default: []].append(value)
        }
        levels = values.compactMapValues { readings in
            guard readings.count >= 2 else { return nil }
            let sorted = readings.sorted()
            return Double(sorted[sorted.count / 2] + sorted[(sorted.count - 1) / 2]) / 2
        }
        match = RoomMatch(rooms: rooms, observed: levels, stationary: true, watchMode: true,
                          profiles: profiles ?? WatchProfile.contrasted(Dictionary(uniqueKeysWithValues: rooms.map { ($0.id, WatchProfile(room: $0)) })))
        // Independent similarity scale. At 4 dB the score is 75%, at 8 dB it is 50%.
        percentages = match.scores.mapValues { Int(max(0, 100 - $0 * 6.25).rounded()) }
    }
}
