import DeviceActivity
import Foundation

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
