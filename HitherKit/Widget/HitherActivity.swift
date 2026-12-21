import ActivityKit
import SwiftUI
import WidgetKit

@main
struct HitherActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: MonitoringAttributes.self) { context in
            HStack {
                Label("Hither", systemImage: "house.fill").bold()
                Spacer()
                Text(context.isStale || !context.state.monitoring ? "Open Hither to resume" : "Monitoring rooms")
            }.padding()
        } dynamicIsland: { _ in
            DynamicIsland {
                DynamicIslandExpandedRegion(.center) {
                    Label("Hither · Monitoring rooms", systemImage: "house.fill")
                }
            } compactLeading: {
                Image(systemName: "house.fill")
            } compactTrailing: {
                Image(systemName: "waveform")
            } minimal: {
                Image(systemName: "house.fill")
            }
        }
    }
}
