import ActivityKit

struct MonitoringAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var monitoring = true
    }
}
import SwiftUI

/// Keep the system indicator independent of optional diagnostic recording.
final class BackgroundMonitor: ObservableObject {
    @Published private(set) var available = false
    private var activity: Activity<MonitoringAttributes>?
    private var observer: Task<Void, Never>?

    func start() {
        guard #available(iOS 26, *), !available,
              ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        do {
            let session = try Activity<MonitoringAttributes>.activities.first(where: { $0.activityState == .active })
                ?? Activity.request(attributes: MonitoringAttributes(),
                                    content: ActivityContent(state: .init(), staleDate: Date().addingTimeInterval(8 * 3600)))
            activity = session
            available = true
            observer = Task { @MainActor [weak self] in
                for await state in session.activityStateUpdates {
                    guard let self, self.activity?.id == session.id else { return }
                    if state == .ended || state == .dismissed || state == .stale {
                        self.available = false
                        self.activity = nil
                        return
                    }
                }
            }
        } catch { available = false }
    }

    func stop() {
        observer?.cancel()
        activity = nil
        available = false
        for session in Activity<MonitoringAttributes>.activities {
            Task { await session.end(ActivityContent(state: .init(monitoring: false), staleDate: nil),
                                     dismissalPolicy: .immediate) }
        }
    }
}

