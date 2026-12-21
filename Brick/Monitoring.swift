import DeviceActivity
import Foundation
import FamilyControls
import ManagedSettings

enum Monitoring {
    private static let center = DeviceActivityCenter()
    private static let recovery = DeviceActivityName("tenp.recovery")

    // A daily wake at each distinct boundary lets short windows work even
    // with iOS's 15-minute minimum. Only the shared weekly plan sets policy.
    static func install(_ rules: [Rule]) throws {
        let minutes = Set(rules.filter(\.enabled).flatMap { [$0.start, $0.end] })
        let existing = Set(center.activities.filter { $0.rawValue.hasPrefix("tenp.time.") })
        var wanted = Set<DeviceActivityName>()
        do {
            for minute in minutes {
                let name = DeviceActivityName("tenp.time.\(minute)")
                wanted.insert(name)
                guard !existing.contains(name) else { continue }
                let start = DateComponents(hour: minute / 60, minute: minute % 60, second: 0)
                let end = DateComponents(hour: (minute / 60 + 23) % 24, minute: minute % 60, second: 0)
                try center.startMonitoring(name, during: DeviceActivitySchedule(
                    intervalStart: start, intervalEnd: end, repeats: true
                ))
            }
        } catch {
            stop(wanted.subtracting(existing))
            throw error
        }
        stop(existing.subtracting(wanted))
    }

    static func installHabits(_ habits: [Habit], replacing old: [Habit], inside: Set<UUID>) throws {
        let prefix = "thip.habit."
        let existing = Set(center.activities.filter { $0.rawValue.hasPrefix(prefix) })
        var wanted = Set<DeviceActivityName>()
        for habit in habits where habit.enabled {
            let included = try habit.selection.map { try JSONDecoder().decode(FamilyActivitySelection.self, from: $0) }
            let excluded = try habit.exclusions.map { try JSONDecoder().decode(FamilyActivitySelection.self, from: $0) }
            let tokens = (included?.applicationTokens ?? []).subtracting(excluded?.applicationTokens ?? [])
            if tokens.isEmpty && (included != nil || excluded != nil) {
                throw HabitError.emptyApps
            }
            // A threshold fires only once per interval. Arm place-specific events
            // on entry so time spent elsewhere cannot consume the callback.
            if habit.place != nil && !inside.contains(habit.id) { continue }
            let threshold = DateComponents(minute: habit.threshold)
            let event: DeviceActivityEvent
            if #available(iOS 17.4, *) {
                event = DeviceActivityEvent(applications: tokens, threshold: threshold, includesPastActivity: false)
            } else {
                event = DeviceActivityEvent(applications: tokens, threshold: threshold)
            }
            for rule in habit.windows {
                let name = DeviceActivityName(prefix + rule.id.uuidString)
                wanted.insert(name)
                if existing.contains(name), old.contains(habit) { continue }
                let schedule = DeviceActivitySchedule(
                    intervalStart: DateComponents(hour: rule.start / 60, minute: rule.start % 60),
                    intervalEnd: DateComponents(hour: rule.end / 60, minute: rule.end % 60), repeats: true)
                try center.startMonitoring(name, during: schedule, events: [.init(rule.id.uuidString): event])
            }
        }
        stop(existing.subtracting(wanted))
    }

    enum HabitError: LocalizedError {
        case emptyApps
        var errorDescription: String? { "Refresh the app list under Apps that don’t count so Screen Time can apply your exceptions." }
    }

    private static func stop(_ names: Set<DeviceActivityName>) {
        if !names.isEmpty { center.stopMonitoring(Array(names)) }
    }

    static func wake(at deadline: Date, manual: Bool = false) throws {
        let calendar = Calendar.current
        let fields: Set<Calendar.Component> = [.year, .month, .day, .hour, .minute, .second]
        let start = Date(timeIntervalSince1970: deadline.timeIntervalSince1970.rounded(.up))
        try center.startMonitoring(manual ? DeviceActivityName("tenp.manual") : recovery, during: DeviceActivitySchedule(
            intervalStart: calendar.dateComponents(fields, from: start),
            intervalEnd: calendar.dateComponents(fields, from: start.addingTimeInterval(23 * 3600)),
            repeats: false
        ))
    }
}
