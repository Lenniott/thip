import DeviceActivity
import OSLog
import Foundation

final class Monitor: DeviceActivityMonitor {
    override func intervalDidStart(for activity: DeviceActivityName) {
        super.intervalDidStart(for: activity)
        reconcile()
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        reconcile()
    }

    override func eventDidReachThreshold(_ event: DeviceActivityEvent.Name, activity: DeviceActivityName) {
        super.eventDidReachThreshold(event, activity: activity)
        guard let id = UUID(uuidString: event.rawValue) else { return }
        do {
            let visit = UUID(uuidString: String(activity.rawValue.dropFirst("thip.room.".count)))
            let plan = try ScheduleStore.update(window: id, visit: visit)
            if plan.activeHabit?.kind != .reminder, plan.activeHabit != nil, let end = plan.manualEnd {
                try Monitoring.wake(at: end, manual: true)
            }
        } catch {
            Logger().error("Habit trigger failed: \(error.localizedDescription)")
        }
    }

    private func reconcile() {
        do {
            _ = try ScheduleStore.update()
        } catch {
            Logger().error("tenp schedule refresh failed: \(error.localizedDescription)")
        }
    }
}
