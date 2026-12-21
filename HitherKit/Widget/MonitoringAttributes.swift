import ActivityKit

struct MonitoringAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var monitoring = true
    }
}
