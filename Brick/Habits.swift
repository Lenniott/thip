import SwiftUI
import FamilyControls
import ManagedSettings
import WebKit

struct Habits: View {
    @ObservedObject var model: Restrictions
    @State private var editing: Habit?
    private var habits: [Habit] { model.plan.habits ?? [] }

    var body: some View {
        Section {
            ForEach(habits) { habit in
                HStack {
                    Button { editing = habit } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(habit.name).font(.headline)
                            Text(habit.enabled ? "After \(habit.threshold) min on your phone · \(habit.minutes) min lock" : "Off")
                                .font(.subheadline).foregroundStyle(.secondary)
                            ForEach(habit.windows) { window in
                                Text(window.habitSummary).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }.buttonStyle(.plain)
                    Spacer()
                    ShareLink(item: habit.descriptionForSharing) {
                        Image(systemName: "square.and.arrow.up")
                    }.buttonStyle(.borderless).accessibilityLabel("Share \(habit.name)")
                }
            }
            Button {
                Task {
                    if !model.approved { await model.enableUsage() }
                    if model.approved { editing = Habit() }
                }
            } label: { Label("Add habit", systemImage: "plus") }
            if habits.count > 1 {
                ShareLink(item: habits.map(\.descriptionForSharing).joined(separator: "\n\n")) {
                    Label("Share all habits", systemImage: "square.and.arrow.up")
                }
            }
        } footer: {
            Text("Phone use during a habit window starts a lock once per window. Shared habits include your note and video link.")
        }
        .disabled(!model.canEdit)
        .sheet(item: $editing) { habit in
            HabitEditor(model: model, habit: habit, locations: model.locations)
        }
    }
}

private extension Rule {
    var habitSummary: String {
        let names = Calendar.current.shortWeekdaySymbols
        let repeatDays = days.count == 7 ? "Every day" : days.sorted().map { names[$0-1] }.joined(separator: ", ")
        return repeatDays + String(format: " %02d:%02d–%02d:%02d", start/60, start%60, end/60, end%60)
    }
}

private struct HabitEditor: View {
    @ObservedObject var model: Restrictions
    @State var habit: Habit
    @ObservedObject var locations: HabitLocations
    @Environment(\.dismiss) private var dismiss
    @AppStorage("activityCatalog") private var catalog = Data()
    @State private var step = 0
    @State private var included = FamilyActivitySelection(includeEntireCategory: true)
    @State private var excluded = FamilyActivitySelection()
    @State private var allowed = FamilyActivitySelection()
    @State private var confirmedExceptions = false
    @State private var saving = false
    @State private var removing = false
    @State private var loaded = false
    @State private var choosingLocation = false
    private var exists: Bool { model.plan.habits?.contains { $0.id == habit.id } == true }

    var body: some View {
        NavigationStack {
            Form {
                if !exists {
                    Section {
                        ProgressView(value: Double(step + 1), total: 3)
                        Text("Step \(step + 1) of 3").font(.caption).foregroundStyle(.secondary)
                    }.listRowBackground(Color.clear)
                }
                if exists || step == 0 { details }
                if exists || step == 1 { timing }
                if exists || step == 2 { triggers }
                if let validation { Text(validation).foregroundStyle(.secondary) }
                if let issue = model.issue { Text(issue).foregroundStyle(.red) }
                if exists {
                    Button("Delete habit", role: .destructive) { removing = true }
                        .confirmationDialog("Delete habit?", isPresented: $removing) {
                            Button("Delete", role: .destructive) { save(delete: true) }
                        }
                }
            }
            .id(step)
            .navigationTitle(exists ? "Edit habit" : ["New habit", "Habit window", "Triggers and exceptions"][step])
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if !exists && step > 0 {
                        Button("Back") { step -= 1 }
                    } else { Button("Cancel") { dismiss() } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(exists || step == 2 ? "Save" : "Next") {
                        if exists || step == 2 { save(delete: false) }
                        else { step += 1 }
                    }.disabled(validation != nil)
                }
            }
            .disabled(saving)
            .interactiveDismissDisabled(saving)
            .onChange(of: allowed.applicationTokens) { tokens in
                if tokens != (habit.allowedApps.flatMap { try? JSONDecoder().decode(Set<ApplicationToken>.self, from: $0) } ?? []) {
                    confirmedExceptions = false
                }
            }
            .onChange(of: locations.place) { place in
                if choosingLocation, let place {
                    habit.place = place
                    choosingLocation = false
                }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                model.issue = nil
                let source = habit.exclusions == nil ? catalog : habit.selection ?? catalog
                if let selection = try? JSONDecoder().decode(FamilyActivitySelection.self, from: source) {
                    included = selection
                }
                if let data = habit.exclusions { excluded = (try? JSONDecoder().decode(FamilyActivitySelection.self, from: data)) ?? excluded }
                if let data = habit.allowedApps {
                    allowed.applicationTokens = (try? JSONDecoder().decode(Set<ApplicationToken>.self, from: data)) ?? []
                    confirmedExceptions = true
                }
            }
        }
    }

    @ViewBuilder private var details: some View {
        Section("Habit name") {
            TextField("What would you make time for?", text: $habit.name)
                .font(.title3.bold())
        }
        Section("Time") {
            duration("Prepare", $habit.prepare)
            duration("Do", $habit.doing)
            duration("Reflect", $habit.reflect)
            Label("\(habit.minutes) min in total", systemImage: "heart.fill")
                .font(.headline).foregroundStyle(Color.accentColor)
        }
        Section("During the lock") {
            TextField("Note to myself", text: $habit.note, axis: .vertical).lineLimit(3...10)
            TextField("YouTube or direct video URL", text: $habit.video)
                .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
        }
    }

    @ViewBuilder private var timing: some View {
        windows
        Section("Location") {
            if habit.place != nil {
                Label("Within 150 m of saved place", systemImage: "location")
                Button("Remove location") { habit.place = nil }
            }
            Button("Use current location") {
                choosingLocation = true
                locations.place = nil
                locations.chooseHere()
            }
            if let issue = locations.issue { Text(issue).font(.footnote) }
        }
    }

    private var validation: String? {
        if exists || step == 0 {
            if habit.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Give this habit a name." }
            if habit.minutes == 0 { return "Choose a duration for your habit." }
            if !habit.validVideo { return "Enter an HTTPS video link or leave it blank." }
        }
        if exists || step >= 1 {
            if !habit.validWindows { return "Choose days and a window of at least 15 minutes." }
        }
        if exists || step == 2 {
            if !habit.valid { return "Phone use must fit inside each habit window." }
            if !excluded.applicationTokens.isEmpty && included.applicationTokens.subtracting(excluded.applicationTokens).isEmpty {
                return "Finish Screen Time setup under Apps that don’t count."
            }
            if !allowed.applicationTokens.isEmpty && !confirmedExceptions { return "Confirm your app choices before saving." }
        }
        return nil
    }

    @ViewBuilder private var triggers: some View {
        Section("Phone use") {
            Toggle("Enabled", isOn: $habit.enabled)
            Stepper("Lock after \(habit.threshold) min", value: $habit.threshold, in: 1...1439)
            NavigationLink {
                LimitedApps(title: "Apps that don’t count", selection: $excluded, catalog: $included)
            } label: {
                LabeledContent("Apps that don’t count", value: "\(excluded.applicationTokens.count) of 2")
            }
        }
        Section {
            NavigationLink {
                LimitedApps(title: "Available during lock", selection: $allowed)
            } label: {
                LabeledContent("Available during lock", value: "\(allowed.applicationTokens.count) of 2")
            }
            if !allowed.applicationTokens.isEmpty {
                Toggle("I’ve chosen apps that support this habit. I understand that distracting apps can take my focus away from the time I’ve set aside.", isOn: $confirmedExceptions)
                    .font(.subheadline)
            }
        } header: { Text("Exceptions") } footer: {
            Text("These apps stay available during this habit’s lock.")
        }
        if habit.selection != nil && habit.exclusions == nil {
            Text("Saving replaces your old trigger list with phone use across all apps.")
        }
    }

    private func duration(_ label: String, _ value: Binding<Int>) -> some View {
        Picker(label, selection: value) {
            ForEach(0...240, id: \.self) { Text("\($0) min").tag($0) }
        }.pickerStyle(.navigationLink)
    }

    private var windows: some View {
        Section("When") {
            ForEach($habit.windows) { $window in
                NavigationLink(window.habitSummary) {
                    Form {
                        DatePicker("From", selection: clockBinding($window.start), displayedComponents: .hourAndMinute)
                        DatePicker("To", selection: clockBinding($window.end), displayedComponents: .hourAndMinute)
                        ForEach([2,3,4,5,6,7,1], id: \.self) { day in
                            Toggle(Calendar.current.weekdaySymbols[day-1], isOn: Binding(
                                get: { window.days.contains(day) },
                                set: { if $0 { window.days.insert(day) } else { window.days.remove(day) } }))
                        }
                    }.navigationTitle("Habit window")
                }
            }.onDelete { habit.windows.remove(atOffsets: $0) }
            Button("Add time window") { habit.windows.append(Rule()) }
        }
    }

    private func save(delete: Bool) {
        var list = model.plan.habits ?? []
        if delete {
            list.removeAll { $0.id == habit.id }
        } else {
            guard allowed.categoryTokens.isEmpty, allowed.applicationTokens.count <= Habit.appExceptionLimit,
                  allowed.webDomainTokens.isEmpty else {
                model.issue = "Choose up to two individual apps to keep available during this habit."
                return
            }
            guard excluded.categoryTokens.isEmpty, excluded.webDomainTokens.isEmpty,
                  excluded.applicationTokens.count <= Habit.appExceptionLimit else {
                model.issue = "Choose up to two individual apps that don’t count toward the lock."
                return
            }
            guard allowed.applicationTokens.isEmpty || confirmedExceptions else {
                model.issue = "Confirm that the apps you’ve chosen support this habit."
                return
            }
            do {
                habit.allowedApps = allowed.applicationTokens.isEmpty ? nil : try JSONEncoder().encode(allowed.applicationTokens)
                habit.selection = excluded.applicationTokens.isEmpty ? nil : try JSONEncoder().encode(included)
                habit.exclusions = excluded.applicationTokens.isEmpty && excluded.categoryTokens.isEmpty ? nil : try JSONEncoder().encode(excluded)
            } catch { model.issue = error.localizedDescription; return }
            if let index = list.firstIndex(where: { $0.id == habit.id }) { list[index] = habit }
            else { list.append(habit) }
        }
        saving = true
        Task {
            if await model.changeHabits(list) {
                if !delete, let data = habit.selection, habit.exclusions != nil { catalog = data }
                dismiss()
            }
            saving = false
        }
    }
}

struct HabitLock: View {
    let habit: Habit
    let session: LockSession
    @State private var showingVideo = false

    var body: some View {
        Section {
            TimelineView(.periodic(from: session.start, by: 1)) { context in
                let elapsed = max(0, context.date.timeIntervalSince(session.start))
                let phase = elapsed < Double(habit.prepare * 60) ? "Prepare" :
                    elapsed < Double((habit.prepare + habit.doing) * 60) ? "Do" : "Reflect"
                VStack(spacing: 16) {
                    Text(habit.name).font(.largeTitle.bold())
                    ZStack {
                        Circle().stroke(Color.secondary.opacity(0.15), lineWidth: 9)
                        Circle().trim(from: 0, to: max(0, 1 - elapsed / Double(habit.minutes * 60)))
                            .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        VStack {
                            Text(timerInterval: session.start...session.end)
                                .font(.largeTitle.monospacedDigit()).multilineTextAlignment(.center)
                            Text(phase).foregroundStyle(Color.accentColor)
                        }
                    }.frame(width: 188, height: 188)
                }.frame(maxWidth: .infinity).padding(.vertical, 12)
            }
        }.listRowBackground(Color.clear)
        if !habit.note.isEmpty {
            Section("Note to myself") { Text(habit.note) }
        }
        if let url = URL(string: habit.video), url.scheme == "https" {
            Section {
                Button { showingVideo = true } label: {
                    Label("Watch reference video", systemImage: "play.circle")
                }.sheet(isPresented: $showingVideo) {
                    NavigationStack {
                        ReferenceVideo(url: url)
                            .toolbar { Button("Done") { showingVideo = false } }
                    }
                }
            }
        }
    }
}

private struct ReferenceVideo: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: configuration)
        let host = url.host?.lowercased() ?? ""
        let videoID = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
            .first { $0.name == "v" }?.value ?? url.lastPathComponent
        let source: String
        if ["youtu.be", "youtube.com", "www.youtube.com", "m.youtube.com"].contains(host),
           videoID.range(of: "^[a-zA-Z0-9_-]{11}$", options: .regularExpression) != nil {
            source = "<iframe allowfullscreen src=\"https://www.youtube-nocookie.com/embed/\(videoID)?playsinline=1\"></iframe>"
        } else {
            let safe = url.absoluteString.replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "\"", with: "&quot;")
                .replacingOccurrences(of: "<", with: "&lt;")
            source = "<video controls playsinline src=\"\(safe)\">Video unavailable</video>"
        }
        view.navigationDelegate = context.coordinator
        view.loadHTMLString("""
        <meta name="viewport" content="width=device-width">
        <style>body{margin:0;background:black}iframe,video{width:100%;height:100%;border:0}</style>
        \(source)
        """, baseURL: URL(string: "https://\(Bundle.main.bundleIdentifier ?? "thip")/"))
        return view
    }
    func updateUIView(_ view: WKWebView, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator: NSObject, WKNavigationDelegate {
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            decisionHandler(action.navigationType == .linkActivated ? .cancel : .allow)
        }
    }
}

struct UnlockReason: View {
    @ObservedObject var model: Restrictions
    private let options = ["I can’t be bothered", "I don’t have time", "I’d rather use my phone right now"]

    var body: some View {
        Section("Why unlock early?") {
            ForEach(options, id: \.self) { option in
                Button {
                    model.unlockReason = option
                } label: {
                    HStack {
                        Text(option)
                        Spacer()
                        if model.unlockReason == option { Image(systemName: "checkmark") }
                    }
                }
            }
            TextField("Other reason", text: Binding(
                get: { options.contains(model.unlockReason) ? "" : model.unlockReason },
                set: { model.unlockReason = $0 }
            ))
        }
    }
}
