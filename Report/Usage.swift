import DeviceActivity
import ExtensionKit
import FamilyControls
import ManagedSettings
import SwiftUI

@main
struct UsageExtension: DeviceActivityReportExtension {
    var body: some DeviceActivityReportScene {
        UsageReport(context: .init("Top apps")) { UsageList(rows: Array($0.prefix(3)), dailyAverage: true) }
        UsageReport(context: .init("Category apps")) { rows in
            ScrollView { UsageList(rows: rows) }
        }
    }
}

struct Usage: Identifiable {
    let id: ApplicationToken
    let seconds: TimeInterval
}

struct UsageReport<Content: View>: DeviceActivityReportScene {
    let context: DeviceActivityReport.Context
    let content: ([Usage]) -> Content

    func makeConfiguration(representing data: DeviceActivityResults<DeviceActivityData>) async -> [Usage] {
        var totals: [ApplicationToken: TimeInterval] = [:]
        for await device in data {
            for await segment in device.activitySegments {
                for await category in segment.categories {
                    for await app in category.applications {
                        if let token = app.application.token, app.totalActivityDuration > 0 {
                            totals[token, default: 0] += app.totalActivityDuration
                        }
                    }
                }
            }
        }
        return totals.map { Usage(id: $0.key, seconds: $0.value) }.sorted { $0.seconds > $1.seconds }
    }
}

struct UsageList: View {
    let rows: [Usage]
    var dailyAverage = false
    private let unit = TouchTime.currentReportUnit

    private func touchLabel(_ seconds: TimeInterval) -> String? {
        guard let value = TouchTime.dailyTouches(weeklySeconds: seconds, minutes: unit.minutes) else { return nil }
        let rounded = (value * 10).rounded() / 10
        let amount = rounded == 0 ? "<0.1" : rounded.formatted(.number.precision(.fractionLength(0...1)))
        let suffix = rounded == 1 ? "unit/day" : "units/day"
        return "\(amount) \(unit.unitName) \(suffix)"
    }

    private func timeLabel(_ total: TimeInterval) -> String {
        let dailyAverage = self.dailyAverage || unit.minutes > 0
        let seconds = dailyAverage ? total / 7 : total
        let time = seconds < 60 ? "<1 min" : Duration.seconds(Int(seconds) / 60 * 60)
            .formatted(.units(allowed: [.hours, .minutes], width: dailyAverage ? .narrow : .abbreviated))
        return dailyAverage ? time + "/day" : time
    }

    var body: some View {
        VStack(spacing: 10) {
            if rows.isEmpty { Text("No app activity available").foregroundStyle(.secondary) }
            ForEach(rows) { row in
                HStack {
                    Label(row.id).lineLimit(1).frame(minWidth: 90, alignment: .leading)
                    Spacer()
                    VStack(alignment: .trailing, spacing: 3) {
                        if let label = touchLabel(row.seconds) {
                            Text(label).font(.subheadline.bold())
                                .lineLimit(1).minimumScaleFactor(0.8)
                                .accessibilityLabel(label)
                            Text(timeLabel(row.seconds)).font(.caption).foregroundStyle(.secondary)
                        } else {
                            Text(timeLabel(row.seconds)).font(.subheadline.weight(.medium))
                        }
                    }.monospacedDigit()
                }.frame(minHeight: 30)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
