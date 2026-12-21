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
            let plan = try ScheduleStore.update(window: id)
            if plan.activeHabit != nil, let end = plan.manualEnd {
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
