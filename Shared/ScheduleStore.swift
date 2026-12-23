import Foundation
import ManagedSettings

enum ScheduleStore {
    static let shields = ManagedSettingsStore(named: .init("brick"))
    static var shielded: Bool {
        shields.shield.applicationCategories != nil || shields.shield.webDomainCategories != nil
    }

    static var currentHabit: Habit? {
        guard let url = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: "group.com.benjaminmizrany.tenp.b126eb4fc.release"
        )?.appendingPathComponent("schedule.json"),
              let data = try? Data(contentsOf: url),
              let plan = try? JSONDecoder().decode(Schedule.self, from: data),
              let end = plan.current?.end, end > Date() else { return nil }
        return plan.activeHabit
    }

    // The extension and app must not race an unlock against a late callback.
    static func update(_ action: Schedule.Action = .check, rules: [Rule]? = nil,
                       habits: [Habit]? = nil, home: Schedule.Home? = nil,
                       window: UUID? = nil, visit: UUID? = nil, region: (UUID, Bool)? = nil,
                       reason: String? = nil, sessionID: UUID? = nil) throws -> Schedule {
        guard let directory = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: "group.com.benjaminmizrany.tenp.b126eb4fc.release"
        ) else { throw CocoaError(.fileNoSuchFile) }
        let fd = open(directory.appendingPathComponent("schedule.lock").path, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else { throw CocoaError(.fileWriteUnknown) }
        defer { close(fd) }
        // A suspended process must never block recovery indefinitely.
        var retries = 20
        while flock(fd, LOCK_EX | LOCK_NB) != 0 {
            guard errno == EWOULDBLOCK, retries > 0 else { throw CocoaError(.fileWriteUnknown) }
            retries -= 1
            usleep(5000)
        }
        defer { flock(fd, LOCK_UN) }

        let url = directory.appendingPathComponent("schedule.json")
        var plan: Schedule
        do {
            plan = try JSONDecoder().decode(Schedule.self, from: Data(contentsOf: url))
        } catch CocoaError.fileReadNoSuchFile {
            plan = Schedule()
        }
        let previous = plan
        let now = Date()
        if let rules {
            guard !shielded else { throw CocoaError(.fileWriteNoPermission) }
            plan.rules = rules
            if let end = plan.skippedUntil, end > now {
                plan.skippedUntil = plan.windows(near: now).first { $0.contains(now) }?.upperBound
            }
        }
        if let habits {
            guard !shielded else { throw CocoaError(.fileWriteNoPermission) }
            let unchanged = habits.filter { habit in
                previous.habits?.contains { $0.id == habit.id && $0.enabled && habit.enabled && $0.place == habit.place } == true
            }
            plan.inside = (plan.inside ?? []).intersection(unchanged.map(\.id))
            plan.habits = habits
            if let home {
                plan.home = home
                plan.atHome = nil
            }
            if previous.habits?.filter({ $0.kind == .limit }) != habits.filter({ $0.kind == .limit }), plan.roomID != nil {
                plan.visit = UUID()
            }
        }
        if let (id, present) = region {
            plan.updateRegion(id, present: present)
        }
        switch action {
        case .unlock, .wait:
            // The last scan or code must never end a newer session.
            guard plan.current?.id == sessionID else { return plan }
            if plan.activeHabit != nil {
                guard let reason, !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return plan }
                plan.pendingReason = reason
            }
        default: break
        }
        var locked = plan.resolve(action, now: now, shielded: shielded, windows: plan.windows(near: now))
        if let (id, present) = region, !present, plan.home?.id == id, plan.activeHabit?.kind != nil {
            locked = plan.resolve(.unlock, now: now, shielded: locked, windows: plan.windows(near: now))
            if let rule = previous.activeHabit?.windows.first { plan.fired?[rule.id.uuidString] = nil }
        }
        if case .room(let room) = action {
            let started = plan.enterRoom(room, now: now)
            locked = locked || started
        }
        if !locked, case .check = action {
            locked = plan.startScheduledHabit(now: now)
        }
        if let window, !locked {
            locked = plan.trigger(window: window, now: now, shielded: locked, visitID: visit)
        }
        if plan != previous {
            try JSONEncoder().encode(plan).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
        if locked {
            let selected = plan.activeHabit?.allowedApps.flatMap {
                try? JSONDecoder().decode(Set<ApplicationToken>.self, from: $0)
            } ?? []
            let tokens = selected.count <= Habit.appExceptionLimit ? selected : []
            if shields.shield.applicationCategories != .all(except: tokens) {
                shields.shield.applicationCategories = .all(except: tokens)
            }
            if shields.shield.webDomainCategories != .all() { shields.shield.webDomainCategories = .all() }
        } else if shielded {
            shields.clearAllSettings()
        }
        return plan
    }
}
