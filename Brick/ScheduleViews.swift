import SwiftUI
import UniformTypeIdentifiers

extension ScheduleFile: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: UTType(exportedAs: "com.benjaminmizrany.thip.schedule")) { file in
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appendingPathComponent("THIP.thipschedule")
            try JSONEncoder().encode(file).write(to: url)
            return SentTransferredFile(url)
        }
    }
}

private let weekdays = [2, 3, 4, 5, 6, 7, 1]

private func clockTime(_ minute: Int) -> Date {
    // Use a fixed day without a daylight saving transition for the picker.
    Calendar.current.date(from: DateComponents(year: 2024, month: 1, day: 15,
                                               hour: minute / 60, minute: minute % 60))!
}

private extension Rule {
    var summary: String {
        if days.count == 7 { return "Every day" }
        if days == [1, 7] { return "Weekends" }
        if days == [2, 3, 4, 5, 6] { return "Weekdays" }
        return weekdays.filter(days.contains).map { Calendar.current.shortWeekdaySymbols[$0 - 1] }
            .joined(separator: ", ")
    }

    var hours: String {
        let from = clockTime(start).formatted(date: .omitted, time: .shortened)
        let to = clockTime(end).formatted(date: .omitted, time: .shortened)
        return "\(from) – \(to)" + (end < start ? " · next day" : "")
    }
}

struct Schedules: View {
    @ObservedObject var restrictions: Restrictions
    @State private var editing: Rule?

    var body: some View {
        Section {
            ForEach(restrictions.plan.rules) { rule in
                Button { editing = rule } label: {
                    HStack {
                        ScheduleRow(rule: rule)
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }
                }
                .buttonStyle(.plain)
            }
            Button { editing = Rule() } label: {
                Label("Add schedule", systemImage: "plus")
            }
            if !restrictions.plan.rules.isEmpty {
                ShareLink(item: ScheduleFile(restrictions.plan.rules), preview: SharePreview("THIP schedule")) {
                    Label("Share entire schedule", systemImage: "square.and.arrow.up")
                }
            }
        }
        .disabled(!restrictions.canEdit)
        .sheet(item: $editing) { rule in
            RuleEditor(restrictions: restrictions, rule: rule)
        }
    }
}

private struct RuleEditor: View {
    @ObservedObject var restrictions: Restrictions
    @State var rule: Rule
    @State private var saving = false
    @State private var deleting = false
    @Environment(\.dismiss) private var dismiss

    private var exists: Bool { restrictions.plan.rules.contains { $0.id == rule.id } }

    private func time(_ value: Binding<Int>) -> Binding<Date> {
        Binding(get: { clockTime(value.wrappedValue) }, set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            value.wrappedValue = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Enabled", isOn: $rule.enabled)
                    DatePicker("From", selection: time($rule.start), displayedComponents: .hourAndMinute)
                    DatePicker("To", selection: time($rule.end), displayedComponents: .hourAndMinute)
                } footer: {
                    if rule.start == rule.end { Text("Choose a different end time.") }
                    else if rule.end < rule.start { Text("Ends the following day.") }
                }
                Section {
                    ForEach(weekdays, id: \.self) { day in
                        Toggle(Calendar.current.weekdaySymbols[day - 1], isOn: Binding(
                            get: { rule.days.contains(day) },
                            set: { selected in
                                if selected { rule.days.insert(day) } else { rule.days.remove(day) }
                            }
                        ))
                    }
                } header: {
                    Text("Starts on")
                } footer: {
                    Text(rule.days.isEmpty ? "Choose at least one day." :
                            "Active times lock immediately.")
                }
                if exists {
                    Button("Delete schedule", role: .destructive) { deleting = true }
                        .confirmationDialog("Delete this schedule?", isPresented: $deleting) {
                            Button("Delete schedule", role: .destructive) { save(remove: true) }
                        }
                }
                if let issue = restrictions.issue { Text(issue).foregroundStyle(.red) }
            }
            .navigationTitle(exists ? "Edit schedule" : "New schedule")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save(remove: false) }.disabled(!rule.valid)
                }
            }
            .disabled(saving)
            .interactiveDismissDisabled(saving)
        }
    }

    private func save(remove: Bool) {
        saving = true
        restrictions.issue = nil
        var rules = restrictions.plan.rules.filter { $0.id != rule.id }
        if !remove { rules.append(rule) }
        Task {
            if await restrictions.changeRules(rules) { dismiss() }
            saving = false
        }
    }
}

private struct ScheduleRow: View {
    let rule: Rule

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(rule.hours).font(.headline).foregroundStyle(.primary)
                Text(rule.summary).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            if !rule.enabled { Text("Off").foregroundStyle(.secondary) }
        }
    }
}

struct IncomingSchedule: Identifiable {
    let id = UUID()
    let rules: [Rule]
}

struct ScheduleImport: View {
    @ObservedObject var restrictions: Restrictions
    let rules: [Rule]
    @Environment(\.dismiss) private var dismiss
    @State private var saving = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(rules) { ScheduleRow(rule: $0) }
                } footer: {
                    Text("Times use your local clock. Active times lock immediately. Your touch unit, sticker and history stay yours.")
                }
                Section {
                    Button(restrictions.plan.rules.isEmpty ? "Use schedule" : "Replace my entire schedule") {
                        saving = true
                        restrictions.issue = nil
                        Task {
                            if await restrictions.changeRules(rules) { dismiss() }
                            saving = false
                        }
                    }
                    .disabled(!restrictions.canEdit || restrictions.sticker?.setupComplete != true)
                } footer: {
                    if restrictions.shielded || restrictions.sticker?.setupComplete != true {
                        Text("Unlock THIP and finish sticker setup before importing.")
                    } else if let issue = restrictions.issue {
                        Text(issue).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Shared schedule")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .disabled(saving)
            .interactiveDismissDisabled(saving)
        }
    }
}
