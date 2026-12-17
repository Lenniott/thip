import DeviceActivity
import OSLog

final class Monitor: DeviceActivityMonitor {
    override func intervalDidStart(for activity: DeviceActivityName) {
        super.intervalDidStart(for: activity)
        reconcile()
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        reconcile()
    }

    private func reconcile() {
        do {
            _ = try ScheduleStore.update()
        } catch {
            Logger().error("tenp schedule refresh failed: \(error.localizedDescription)")
        }
    }
}
