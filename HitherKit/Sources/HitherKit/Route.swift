import Foundation

public enum Area: String, Codable, CaseIterable {
    case unspecified = "Unassigned"
    case basement = "Basement"
    case ground = "Ground floor"
    case upper = "Upstairs"
    case second = "Second floor"
    case third = "Third floor"
    case hallway = "Hallway"
    case landing = "Landing"
    case stairs = "Stairs"

    var floor: Int? {
        switch self {
        case .basement: -1
        case .ground, .hallway: 0
        case .upper, .landing: 1
        case .second: 2
        case .third: 3
        default: nil
        }
    }
}

// Core Motion may deliver a recent measurement several seconds after sampling.
struct WatchHeight {
    private var latest: (air: PointData.Air, intervalMs: Int)?

    mutating func update(_ air: PointData.Air?, intervalMs: Int, now: Date) -> Double? {
        if let air { latest = (air, intervalMs) }
        guard let sample = latest, (0..<3000).contains(intervalMs - sample.intervalMs),
              PointData.isRecent(sample.air.time, at: now) else {
            latest = nil
            return nil
        }
        return sample.air.relativeMetres
    }
}

// Direct room taps only. A single transition button press may precede a tap.
// Do not infer a path through skipped areas, a long pause or an outside label.
struct WalkConnections {
    private var last: (room: UUID, time: Int)?
    private var boundaries = 0
    private var links: [UUID: Set<UUID>] = [:]
    var isEmpty: Bool { links.isEmpty }

    mutating func boundary() { boundaries += 1 }

    mutating func mark(_ room: Room, ms: Int) {
        defer {
            last = room.outside ? nil : (room.id, ms)
            boundaries = 0
        }
        guard let last, !room.outside, last.room != room.id, boundaries <= 1,
              (1000...60000).contains(ms - last.time) else { return }
        links[last.room, default: []].insert(room.id)
        links[room.id, default: []].insert(last.room)
    }

    func apply(to rooms: inout [Room]) {
        let valid = Set(rooms.map(\.id))
        for index in rooms.indices {
            guard let neighbours = links[rooms[index].id] else { continue }
            let additions = neighbours.intersection(valid).sorted { $0.uuidString < $1.uuidString }
            rooms[index].neighbours = Array(((rooms[index].neighbours ?? []) + additions).suffix(20))
        }
    }
}

struct DualWindow {
    private var lastHeight: (time: Double, value: Double)?
    private var lastChange: Double?

    mutating func select(short: WatchReading, long: WatchReading, time: Double,
                         moving: Bool?, height: Double?) -> WatchReading {
        if let height {
            if let lastHeight, time - lastHeight.time <= 2,
               abs(height - lastHeight.value) >= 0.2 { lastChange = time }
            lastHeight = (time, height)
        } else { lastHeight = nil }
        if moving == true { lastChange = time }
        let changing = lastChange.map { time - $0 <= 2 } ?? false
        // A decisive fresh match can displace an older room. A noisy or
        // sparse short interval alone cannot force a switch.
        if changing && short.match.room != nil { return short }
        return long
    }
}

struct SteadyHeight {
    private var readings: [(time: Double, value: Double)] = []

    mutating func add(_ value: Double, at time: Double) -> Double? {
        guard value.isFinite, time.isFinite else { return nil }
        if let last = readings.last {
            guard time > last.time else { return nil }
            if time - last.time > 2 { readings.removeAll() }
        }
        readings.append((time, value))
        readings.removeAll { time - $0.time > 4 }
        guard let first = readings.first, time - first.time >= 2.8, readings.count >= 3 else { return nil }
        let values = readings.map(\.value).sorted()
        guard values.last! - values[0] <= 0.2 else { return nil }
        return (values[(values.count - 1) / 2] + values[values.count / 2]) / 2
    }
}

struct FloorHeight {
    static let fallback = 2.8

    static func measuredSpacing(change: Double, sweep: Bool) -> Double? {
        let distance = abs(change)
        return (sweep ? distance.isFinite && distance > 0.2 : accepts(distance)) ? distance : nil
    }

    static func accepts(_ metres: Double) -> Bool { (1.8...5).contains(metres) }

    static func level(height: Double, spacing: Double) -> Int? {
        let scaled = height / spacing * fallback
        if (-1.0...1.2).contains(scaled) { return 0 }
        if (2.4...3.8).contains(scaled) { return 1 }
        return nil
    }
}

/// Only a recent transition between two stable heights gives a floor hint.
/// Absolute air pressure and the first height alone cannot identify a floor.
struct RelativeFloor {
    private var steady = SteadyHeight()
    private var levels: [(time: Double, height: Double)] = []
    private var last: Double?
    private var landing: (floor: Int, height: Double)?
    private(set) var hint: Int?
    private var stableHeight: Double?
    private(set) var inferred = false

    // Bootstrap a level only before we have seen a landing. Measured
    // changes below always take precedence over this provisional anchor.
    mutating func inferStart(from vote: RoomVote, room: Room?) {
        guard landing == nil, hint == nil, let height = stableHeight,
              let room, let level = room.area?.floor, vote.strongWinner == room.id else { return }
        landing = (level, height)
        inferred = true
        hint = level
    }

    // Reading a room and authorizing its alert are separate decisions.
    // Unknown height is no evidence against a Bluetooth estimate.
    func visibleRoom(_ candidate: Room?, twoFloors: Bool) -> UUID? {
        guard let candidate, !candidate.outside else { return nil }
        if twoFloors, let hint, let level = candidate.area?.floor, level != hint { return nil }
        return candidate.id
    }

    func permits(_ area: Area?, twoFloors: Bool) -> Bool {
        !twoFloors || (hint != nil && area?.floor == hint)
    }

    mutating func update(height: Double?, time: Double, spacing: Double) {
        hint = nil
        stableHeight = nil
        if let last, time - last > 2 || time <= last { self = RelativeFloor() }
        guard let height, height.isFinite else { self = RelativeFloor(); return }
        last = time
        levels.removeAll { time - $0.time > 45 }
        // Small hand movements need not erase a confirmed landing. Stop
        // authorizing it immediately if the current sample leaves its band.
        if let landing, abs(height - landing.height) <= 0.65 { hint = landing.floor }
        guard let stable = steady.add(height, at: time) else { return }
        stableHeight = stable
        let distance = FloorHeight.accepts(spacing) ? spacing : FloorHeight.fallback
        let tolerance = min(0.65, distance * 0.2)
        // Keep a confirmed landing while fresh samples support it. Small
        // drift is expected. A new landing requires a full signed change.
        if inferred, let earlier = levels.last(where: { abs(abs(stable - $0.height) - distance) <= tolerance }) {
            let floor = stable > earlier.height ? 1 : 0
            landing = (floor, stable)
            inferred = false
        }
        if let landing {
            let delta = stable - landing.height
            if abs(delta) <= 0.65 {
                hint = landing.floor
                self.landing = (landing.floor, landing.height + max(-0.01, min(0.01, delta)))
            } else if abs(delta - (landing.floor == 0 ? distance : -distance)) <= tolerance {
                hint = 1 - landing.floor
                self.landing = (1 - landing.floor, stable)
            }
        } else if let earlier = levels.last(where: { abs(abs(stable - $0.height) - distance) <= tolerance }) {
            let floor = stable > earlier.height ? 1 : 0
            landing = (floor, stable)
            hint = floor
        }
        levels.append((time, stable))
    }
}

struct RouteEstimator {
    private let startFloor: Int?
    private let legacy: Bool
    private let useConnections: Bool
    private let calibratedSpacing: Double?
    private(set) var confirmedFloor: Int?
    private var floorCandidate: (level: Int, since: Double)?
    private var anchor: (room: UUID, time: Double)?
    private var heights: [(time: Double, height: Double)] = []
    private var previous: UUID?
    private var contender: UUID?
    private var streak = 0
    private var lastTime: Double?
    private(set) var position: UUID?
    private(set) var floor = "Height unknown"
    private(set) var detail = "Listening…"

    init(startFloor: Int?, legacy: Bool = false, useConnections: Bool = false, calibratedSpacing: Double? = nil) {
        self.startFloor = startFloor
        self.legacy = legacy
        self.useConnections = useConnections
        self.calibratedSpacing = calibratedSpacing.flatMap { FloorHeight.accepts($0) ? $0 : nil }
    }

    mutating func update(rooms: [Room], scores: [UUID: Double], time: Double,
                         height: Double?, moving: Bool?, floorHint: Int? = nil) {
        if let lastTime, time - lastTime > 3 {
            previous = nil
            contender = nil
            heights.removeAll()
            anchor = nil
            floorCandidate = nil
        }
        lastTime = time
        heights.removeAll { time - $0.time > 6 }
        if let height { heights.append((time, height)) }
        let delta = (height ?? 0) - (heights.first?.height ?? 0)
        let recent = heights.first { time - $0.time <= 3 }
        let recentDelta = (height ?? 0) - (recent?.height ?? 0)
        // Two consecutive changes suppress single pressure spikes. Keep the
        // longer trend detector for slow changes and sparse samples.
        let trend = heights.suffix(3)
        let steps = zip(trend, trend.dropFirst()).map { $1.height - $0.height }
        let early = !legacy && height != nil && moving == true && trend.count == 3
            && time - trend.first!.time <= 3 && abs(recentDelta) >= 0.5
            && steps.allSatisfy { abs($0) >= 0.1 && $0 * recentDelta > 0 }
        let climbing = early || height != nil && abs(delta) >= 0.9 && abs(recentDelta) >= 0.3 && recentDelta * delta > 0
        var level: Int?
        if let height {
            let spacing = calibratedSpacing ?? FloorHeight.fallback
            let offset = Int((height / spacing).rounded())
            if climbing {
                floor = (early ? recentDelta : delta) > 0 ? "Going up" : "Going down"
            } else if let calibratedSpacing, let startFloor {
                level = FloorHeight.level(height: height + Double(startFloor) * calibratedSpacing,
                                          spacing: calibratedSpacing)
                floor = level.map { $0 == 0 ? "Ground floor" : "Upstairs" } ?? "Between floors"
            } else if abs(height - Double(offset) * spacing) > 1.0 {
                floor = "Between floors"
            } else if let startFloor, (0...1).contains(startFloor + offset) {
                level = startFloor + offset
                floor = level == 0 ? "Ground floor" : "Upstairs"
            } else {
                floor = offset == 0 ? "Starting level" : (offset > 0 ? "Above start" : "Below start")
            }
        } else { floor = "Height unknown" }

        if let level, calibratedSpacing != nil {
            if floorCandidate?.level != level { floorCandidate = (level, time) }
        } else { floorCandidate = nil }
        confirmedFloor = floorCandidate.flatMap { time - $0.since >= 2 ? $0.level : nil }

        // A rolling window spans the previous floor while traversing stairs.
        if climbing {
            let stairs = rooms.filter { $0.area == .stairs }
            position = stairs.count == 1 ? stairs.first?.id : nil
            previous = nil
            contender = nil
            anchor = nil
            detail = "Changing floors"
            return
        }

        let recentRoom = anchor.flatMap { time - $0.time <= 5 ? $0.room : nil }
        var adjusted: [UUID: Double] = [:]
        for room in rooms {
            guard let score = scores[room.id] else { continue }
            var cost = score
            if let expected = room.area?.floor {
                if let confirmedFloor, expected != confirmedFloor { continue }
                if let level, expected != level { cost += 4 }
                if let floorHint, expected != floorHint { continue }
            }
            if room.area == .stairs { cost += 1.5 }
            if legacy && room.id == previous { cost -= moving == false ? 0.9 : 0.25 }
            if useConnections, let recentRoom, cost <= 8 {
                if moving == false && room.id == recentRoom { cost -= 0.5 }
                if moving == true && (room.neighbours ?? []).filter({ $0 == recentRoom }).count >= 2 {
                    cost -= 0.75
                }
            }
            adjusted[room.id] = cost
        }
        let ranked = adjusted.sorted { $0.value < $1.value }
        guard let best = ranked.first, best.value <= 8, (scores[best.key] ?? 99) <= 8 else {
            position = nil
            previous = nil
            contender = nil
            detail = "Too few familiar signals or no close match"
            return
        }
        streak = contender == best.key ? streak + 1 : 1
        contender = best.key
        let lead = ranked.count > 1 ? ranked[1].value - best.value : 99
        let required = moving == false ? 3 : 2
        // A repeated near-tie can be the same overlapping window. Require
        // stronger evidence in transit and never break ties by the last room.
        let minimumLead = legacy || moving == false ? 0.5 : 1.25
        if lead >= 2 || (streak >= required && lead >= minimumLead) {
            position = best.key
            previous = best.key
            anchor = (best.key, time)
            detail = lead >= 2 ? "Clear lead" : "Consistent lead"
        } else {
            position = nil
            detail = "Checking nearby rooms"
            if previous != best.key { previous = nil }
        }
    }
}

extension Room {
    // Blend repeated labelled visits with calibration, keeping the latter intact.
    var watchReference: [UUID: Double] {
        var reference = centre?.levels ?? fingerprint
        guard let visits = corrections, !visits.isEmpty else { return reference }
        let hasBase = !reference.isEmpty
        var readings: [UUID: [Double]] = [:]
        for visit in visits {
            for (key, value) in visit { readings[key, default: []].append(value) }
        }
        for (key, values) in readings {
            let sorted = values.sorted()
            let middle = (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
            if let base = reference[key] {
                reference[key] = (2 * base + middle) / 3
            } else if values.count >= 2 || !hasBase && values.count == 1 && visits.last?[key] != nil {
                reference[key] = middle
            }
        }
        return reference
    }
}

/// A vote smooths the display. A new visit also needs a full window
/// since the room first appeared, so the previous visit cannot pay the wait.
struct RoomVote {
    private(set) var windowMs: Int
    private(set) var winner: UUID?
    private var start: Int?
    private var readings: [(ms: Int, room: UUID?)] = []
    private var firstSeen: [UUID: Int] = [:]
    private(set) var occupied: UUID?

    var strongWinner: UUID? {
        guard let winner, readings.last?.room == winner, readings.count >= 3,
              readings.filter({ $0.room == winner }).count * 3 >= readings.count * 2 else { return nil }
        return winner
    }

    init(seconds: Int = 8, occupied: UUID? = nil) {
        self.occupied = occupied
        windowMs = seconds * 1000
    }

    mutating func changeWindow(seconds: Int) {
        windowMs = seconds * 1000
        readings.removeAll()
        firstSeen.removeAll()
        start = nil
        winner = nil
    }

    mutating func update(_ room: UUID?, at ms: Int) {
        winner = nil
        if let last = readings.last, ms - last.ms > 2000 || ms <= last.ms {
            readings.removeAll()
            firstSeen.removeAll()
            start = nil
        }
        if start == nil { start = ms }
        readings.append((ms, room))
        let cutoff = ms - windowMs
        readings.removeAll { $0.ms <= cutoff }
        var counts: [UUID?: Int] = [:]
        for reading in readings {
            counts[reading.room, default: 0] += 1
        }
        firstSeen = firstSeen.filter { counts[$0.key] != nil }
        if let room, firstSeen[room] == nil { firstSeen[room] = ms }
        // Unknown can block a weak winner but never establishes a visit.
        guard let start, ms - start >= windowMs, room != nil,
              let best = counts.values.max(),
              counts.values.filter({ $0 == best }).count == 1 else { return }
        winner = counts.first { $0.value == best }?.key
    }

    mutating func entered(at ms: Int) -> UUID? {
        guard let winner, winner != occupied, let first = firstSeen[winner],
              ms - first >= windowMs else { return nil }
        occupied = winner
        firstSeen.removeAll()
        return winner
    }
}

