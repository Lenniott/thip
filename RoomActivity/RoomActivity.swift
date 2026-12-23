import ActivityKit
import SwiftUI
import WidgetKit

@main
struct RoomActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: MonitoringAttributes.self) { context in
            Label(status(stale: context.isStale, monitoring: context.state.monitoring), systemImage: "door.left.hand.closed")
                .padding()
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.center) {
                    Label(status(stale: context.isStale, monitoring: context.state.monitoring), systemImage: "door.left.hand.closed")
                }
            } compactLeading: {
                Image(systemName: "door.left.hand.closed")
            } compactTrailing: {
                Image(systemName: "waveform")
            } minimal: {
                Image(systemName: "door.left.hand.closed")
            }
        }
    }

    private func status(stale: Bool, monitoring: Bool) -> String {
        stale || !monitoring ? "Open THIP to resume room monitoring" : "THIP is monitoring rooms"
    }
}
