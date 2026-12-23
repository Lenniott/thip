import Foundation

enum Attempt: Codable, Hashable {
    case app(Data)
    case category(Data)
    case website
}

struct LockSession: Codable, Equatable, Identifiable {
    var id = UUID()
    let start: Date
    var end: Date
    var habitID: UUID?
    var habitName: String?
    var reason: String?
    var finished: Date?
    var counts: [Attempt: Int] = [:]
    static func attemptTotals(_ sessions: [Self]) -> [Attempt: Int] {
        sessions.reduce(into: [:]) { totals, session in
            totals.merge(session.counts, uniquingKeysWith: +)
        }
    }

    var total: Int { counts.values.reduce(0, +) }
    var lost: TimeInterval { end.timeIntervalSince(finished ?? end) }
}


struct Rule: Codable, Identifiable, Equatable {
    var id = UUID()
    var days = Set(1...7) // Calendar weekday, Sunday = 1
    var start = 19 * 60
    var end = 23 * 60
    var enabled = true

    var valid: Bool {
        !days.isEmpty && days.isSubset(of: Set(1...7)) &&
        (0..<1440).contains(start) && (0..<1440).contains(end) && start != end
    }
}

struct Schedule: Codable, Equatable {
    struct Home: Codable, Equatable {
        var id = UUID()
        var address: String
        var place: Habit.Place
    }
    var home: Home?
    var atHome: Bool?
    var habits: [Habit]?
    var inside: Set<UUID>?
    var fired: [String: Date]?
    var roomID: UUID?
    var visit: UUID?
    var pendingReason: String?
    var reportHabit: TouchTime.ReportUnit {
        guard let session = sessions?.last(where: { $0.habitName != nil && $0.end != .distantFuture }),
              let name = session.habitName else { return .init(minutes: 0, name: "") }
        let minutes = Int(session.end.timeIntervalSince(session.start) / 60)
        return .init(minutes: minutes, name: name)
    }

    var activeHabit: Habit? {
        guard let id = current?.habitID else { return nil }
        return habits?.first { $0.id == id }
    }
    var rules: [Rule] = []
    var skippedUntil: Date?
    var deadline: Date?
    var scheduled = false

    // Half-open local intervals. A full week on either side also catches
    // chains through midnight and across the Sunday/Monday boundary.
    func windows(near now: Date, calendar: Calendar = .current) -> [Range<Date>] {
        let enabled = rules.filter { $0.enabled && $0.valid }
        guard !enabled.isEmpty else { return [] }
        let today = calendar.startOfDay(for: now)
        func time(_ minute: Int, on day: Date) -> Date? {
            calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0,
                          of: day, matchingPolicy: .nextTimePreservingSmallerComponents)
        }
        var raw: [Range<Date>] = []
        for offset in -8...15 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let tomorrow = calendar.date(byAdding: .day, value: 1, to: day) else { continue }
            let weekday = calendar.component(.weekday, from: day)
            for rule in enabled where rule.days.contains(weekday) {
                guard let start = time(rule.start, on: day),
                      let end = time(rule.end, on: rule.end < rule.start ? tomorrow : day),
                      start < end else { continue }
                raw.append(start..<end)
            }
        }
        var merged: [Range<Date>] = []
        for span in raw.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if let last = merged.last, last.upperBound >= span.lowerBound {
                merged[merged.count - 1] = last.lowerBound..<max(last.upperBound, span.upperBound)
            } else {
                merged.append(span)
            }
        }
        return merged
    }

    var manualEnd: Date?
    var sessions: [LockSession]?
    enum Action { case check, room(UUID?), lock, timed(Date), unlock, wait, attempt(Attempt) }

    var current: LockSession? {
        guard let last = sessions?.last, last.finished == nil else { return nil }
        return last
    }

    mutating func updateRegion(_ id: UUID, present: Bool) {
        let monitored = (habits ?? []).filter { habit in
            habit.enabled && habit.place != nil && (habit.kind == nil ? habit.id == id : home?.id == id)
        }
        var active = inside ?? []
        if present { active.formUnion(monitored.map(\.id)) }
        else { active.subtract(monitored.map(\.id)) }
        inside = active
        if home?.id == id { atHome = present }
        if home?.id == id && !present {
            roomID = nil
            visit = nil
        }
    }

    mutating func enterRoom(_ room: UUID?, now: Date) -> Bool {
        guard room != roomID else { return false }
        roomID = room
        visit = room == nil ? nil : UUID()
        guard let room, current == nil,
              let habit = habits?.first(where: { $0.kind == .reminder && $0.roomID == room && eligible($0) })
        else { return false }
        return begin(habit, now: now, end: .distantFuture)
    }

    func eligible(_ habit: Habit) -> Bool {
        habit.enabled && (habit.place == nil || inside?.contains(habit.id) == true)
    }

    mutating func startScheduledHabit(now: Date) -> Bool {
        guard current == nil else { return false }
        for habit in habits ?? [] where eligible(habit) && (habit.kind == .focus || habit.kind == .detox) {
            guard let rule = habit.windows.first,
                  let span = Schedule(rules: [rule]).windows(near: now).first(where: { $0.contains(now) }),
                  (fired?[rule.id.uuidString] ?? .distantPast) < span.lowerBound else { continue }
            if fired == nil { fired = [:] }
            fired?[rule.id.uuidString] = now
            return begin(habit, now: now, end: span.upperBound)
        }
        return false
    }

    mutating func trigger(window id: UUID, now: Date, shielded: Bool, visitID: UUID? = nil) -> Bool {
        if let visitID {
            guard !shielded, current == nil, visitID == visit, let roomID,
                  let habit = habits?.first(where: { $0.id == id && $0.kind == .limit && $0.roomID == roomID && eligible($0) })
            else { return false }
            return begin(habit, now: now, end: now.addingTimeInterval(Double(habit.minutes * 60)))
        }
        guard !shielded, current == nil,
              let habit = habits?.first(where: { $0.kind == nil && $0.enabled && $0.windows.contains { $0.id == id } }),
              habit.place == nil || inside?.contains(habit.id) == true,
              let rule = habit.windows.first(where: { $0.id == id }),
              let span = Schedule(rules: [rule]).windows(near: now).first(where: { $0.contains(now) }),
              (fired?[id.uuidString] ?? .distantPast) < span.lowerBound else { return false }
        fired = (fired ?? [:]).filter { $0.value > now.addingTimeInterval(-86400) }
        fired?[id.uuidString] = now
        return begin(habit, now: now, end: now.addingTimeInterval(Double(habit.minutes * 60)))
    }

    private mutating func begin(_ habit: Habit, now: Date, end: Date) -> Bool {
        _ = resolve(.timed(end), now: now, shielded: false, windows: [])
        let index = (sessions?.count ?? 1) - 1
        sessions?[index].habitID = habit.id
        sessions?[index].habitName = habit.name
        return true
    }

    // Recompute from the clock, never from callback order. Manual locks
    // survive schedule ends. A late recovery callback cannot skip a later lock.
    mutating func resolve(_ action: Action, now: Date, shielded: Bool,
                          windows: [Range<Date>]) -> Bool {
        let previousDeadline = deadline
        let active = windows.first { $0.contains(now) }
        var manual = shielded && !scheduled
        if let manualEnd, manualEnd <= now {
            self.manualEnd = nil
            manual = false
        }
        if let deadline, deadline <= now {
            self.deadline = nil
            manual = false
            skippedUntil = windows.first { $0.contains(deadline) }?.upperBound
        }
        if let skippedUntil, skippedUntil <= now { self.skippedUntil = nil }
        switch action {
        case .timed(let end):
            manualEnd = end
            manual = true
            deadline = nil
        case .lock:
            manualEnd = nil
            deadline = nil
            manual = true
        case .unlock:
            manualEnd = nil
            deadline = nil
            manual = false
            skippedUntil = active?.upperBound
        case .wait:
            if shielded && deadline == nil {
                let target = now.addingTimeInterval(600)
                deadline = min(target, manual ? manualEnd ?? target : active?.upperBound ?? target)
            }
        case .check, .room, .attempt: break
        }
        scheduled = !manual && active != nil && skippedUntil == nil
        if !manual && !scheduled { deadline = nil }
        if !manual { manualEnd = nil }
        let end = manual ? manualEnd : scheduled ? active?.upperBound : nil
        if let session = current, session.end <= now || end != session.end {
            let index = (sessions?.count ?? 1) - 1
            let finish = min(session.end, min(now, previousDeadline ?? now))
            if session.end == .distantFuture { sessions?[index].end = finish }
            sessions?[index].finished = finish
            if finish < session.end { sessions?[index].reason = pendingReason }
            pendingReason = nil
        }
        if let end, current == nil, end > now {
            let start = scheduled ? active?.lowerBound ?? now : now
            sessions = Array((sessions ?? []).suffix(49)) + [LockSession(start: start, end: end)]
        }
        if case .attempt(let attempt) = action, shielded, var session = current {
            session.counts[attempt, default: 0] += 1
            let index = (sessions?.count ?? 1) - 1
            sessions?[index] = session
        }
        return manual || scheduled
    }
}
