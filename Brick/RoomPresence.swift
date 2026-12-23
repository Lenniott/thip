import Foundation

struct RoomPresence {
    private(set) var roomID: UUID?
    private var lastConfirmed: Date?

    mutating func update(confirmed room: UUID?, at now: Date, holdFor: TimeInterval) {
        if let room {
            roomID = room
            lastConfirmed = now
        } else if lastConfirmed.map({ !(0..<holdFor).contains(now.timeIntervalSince($0)) }) == true {
            self = RoomPresence()
        }
    }
}

struct RoomLearning {
    typealias Levels = [UUID: Double]
    private var baseline: Levels?
    private var stable: (start: Date, levels: Levels)?
    private var previous: Date?

    // A shifted majority or a mostly different set of devices is a new pattern.
    static func changed(_ a: Levels, _ b: Levels) -> Bool {
        let differences = a.compactMap { id, strength in b[id].map { abs($0 - strength) } }.sorted()
        guard differences.count >= 3, differences.count * 2 >= max(a.count, b.count) else { return true }
        return differences[differences.count / 2] >= 6
    }

    mutating func observe(_ levels: Levels, at now: Date, confirmed: Bool, unknown: Bool,
                          stationary: Bool) -> Bool {
        if let previous, !(0...2).contains(now.timeIntervalSince(previous)) { stable = nil }
        previous = now
        guard levels.count >= 3 else { stable = nil; return false }
        if confirmed { baseline = levels }
        guard unknown, stationary, let baseline, Self.changed(baseline, levels) else {
            stable = nil
            return false
        }
        guard let stable, !Self.changed(stable.levels, levels) else {
            stable = (now, levels)
            return false
        }
        return now.timeIntervalSince(stable.start) >= 30
    }
}
