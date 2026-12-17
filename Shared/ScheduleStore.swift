import Foundation
import ManagedSettings

enum ScheduleStore {
    static let shields = ManagedSettingsStore(named: .init("brick"))
    static var shielded: Bool {
        shields.shield.applicationCategories != nil || shields.shield.webDomainCategories != nil
    }

    // The extension and app must not race an unlock against a late callback.
    static func update(_ action: Schedule.Action = .check, rules: [Rule]? = nil) throws -> Schedule {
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
        let locked = plan.resolve(action, now: now, shielded: shielded, windows: plan.windows(near: now))
        if plan != previous {
            try JSONEncoder().encode(plan).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
        if locked {
            if shields.shield.applicationCategories != .all() { shields.shield.applicationCategories = .all() }
            if shields.shield.webDomainCategories != .all() { shields.shield.webDomainCategories = .all() }
        } else if shielded {
            shields.clearAllSettings()
        }
        return plan
    }
}
