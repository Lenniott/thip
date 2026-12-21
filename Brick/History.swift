import DeviceActivity
import SwiftUI
import FamilyControls
import ManagedSettings

struct AttemptRows: View {
    let counts: [Attempt: Int]
    @ScaledMetric(relativeTo: .headline) private var categoryHeight = 36.0

    var body: some View {
        Section("Blocked attempts · shield taps") {
            if !counts.isEmpty {
                ForEach(counts.sorted { $0.value > $1.value }, id: \.key) { item in
                    let row = HStack {
                        title(item.key)
                        Spacer()
                        Text(item.value.formatted()).monospacedDigit().bold()
                    }
                    if case .category(let data) = item.key,
                       let token = try? JSONDecoder().decode(ActivityCategoryToken.self, from: data) {
                        NavigationLink {
                            VStack(alignment: .leading, spacing: 12) {
                                row.font(.headline).frame(height: categoryHeight)
                                Text("iOS counts taps for the whole category, not individual apps.")
                                    .font(.subheadline).foregroundStyle(.secondary)
                                Text("Apps used · Last 7 days").font(.headline)
                                WeeklyUsage(category: token)
                            }.padding().navigationTitle("Category attempts").navigationBarTitleDisplayMode(.inline)
                        } label: { row }
                    } else { row }
                }
            } else {
                Text("No attempts").foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private func title(_ attempt: Attempt) -> some View {
        switch attempt {
        case .app(let data):
            if let token = try? JSONDecoder().decode(ApplicationToken.self, from: data) {
                Label(token)
            } else { Text("App") }
        case .category(let data):
            if let token = try? JSONDecoder().decode(ActivityCategoryToken.self, from: data) {
                Label(token)
            } else { Text("Category") }
        case .website: Text("Websites")
        }
    }
}

struct History: View {
    let sessions: [LockSession]

    var body: some View {
        let finished = sessions.reversed().filter { $0.finished != nil }
        if finished.isEmpty {
            Section {
                VStack(spacing: 10) {
                    Image(systemName: "clock.arrow.circlepath").font(.title2)
                    Text("No locks yet").font(.headline).foregroundStyle(.primary)
                    Text("Completed locks will appear here.").font(.subheadline)
                }
                .foregroundStyle(.secondary).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity).padding(.vertical, 24)
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
        } else {
            let totals = LockSession.attemptTotals(finished)
            if !totals.isEmpty {
                Section {
                    NavigationLink {
                        List { AttemptRows(counts: totals) }.navigationTitle("All attempts")
                    } label: {
                        LabeledContent("Attempts across recent locks", value: totals.values.reduce(0, +).formatted())
                    }
                }
            }
            Section("Recent locks") {
                ForEach(finished) { session in
                    NavigationLink {
                        List {
                            row(session)
                            AttemptRows(counts: session.counts)
                        }.navigationTitle("Lock details")
                    } label: { row(session) }
                }
            }
        }
    }

    private func row(_ session: LockSession) -> some View {
        let seconds = max(1, session.end.timeIntervalSince(session.start))
        let lost = Int(ceil(session.lost / 60))
        return VStack(alignment: .leading, spacing: 8) {
            if let name = session.habitName { Text(name).font(.headline) }
            if let reason = session.reason { Text(reason).foregroundStyle(.secondary) }
            Text(session.start.formatted(date: .abbreviated, time: .shortened)).font(.headline)
            ProgressView(value: max(0, 1 - session.lost / seconds))
                .tint(lost == 0 ? .green : .accentColor)
            HStack {
                Text(lost == 0 ? "Completed" : "\(lost) min early").bold()
                Spacer()
                Text(session.total == 1 ? "1 attempt" : "\(session.total) attempts")
            }.font(.subheadline)
        }.padding(.vertical, 6)
    }
}

struct WeeklyUsage: View {
    var category: ActivityCategoryToken?
    @Environment(\.scenePhase) private var phase
    @ScaledMetric private var height = 126.0
    @State private var now = Date()

    var body: some View {
        let start = Calendar.current.date(byAdding: .day, value: -6, to: Calendar.current.startOfDay(for: now))!
        let filter = DeviceActivityFilter(segment: .daily(during: DateInterval(start: start, end: now)),
                                          devices: .init([.iPhone]), categories: category.map { [$0] } ?? [])
        DeviceActivityReport(.init(category == nil ? "Top apps" : "Category apps"), filter: filter)
            .frame(maxWidth: .infinity, maxHeight: category == nil ? nil : .infinity)
            .frame(height: category == nil ? (TouchTime.currentReportUnit.minutes > 0 ? height * 1.42 : height) : nil)
            .id(TouchTime.currentReportUnit)
            .onChange(of: phase) { if $0 == .active { now = Date() } }
    }
}
