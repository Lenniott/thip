import SwiftUI
import FamilyControls
import ManagedSettings
import WebKit
import AVKit
import HitherKit

private extension Habit.Kind {
    var title: String {
        switch self {
        case .detox: "Detox schedule"
        case .focus: "Focus time"
        case .reminder: "Room reminder"
        case .limit: "Room app limit"
        }
    }

    var hint: String {
        switch self {
        case .detox: "Block my phone at home between two times."
        case .focus: "Make time for an activity with a note or video."
        case .reminder: "Remind me when I enter a room and block until I’m done."
        case .limit: "Block after I use certain apps in a room."
        }
    }
}

struct Habits: View {
    @ObservedObject var model: Restrictions
    let blocks: RoomBlocks
    @ObservedObject var monitor: RoomMonitor
    @State private var editing: Habit?
    @State private var adding = false
    @State private var changing = false
    private var habits: [Habit] { model.plan.habits ?? [] }

    var body: some View {
        Section {
            Button {
                Task {
                    if !model.approved { await model.enableUsage() }
                    if model.approved { adding = true }
                }
            } label: { Label("Add habit", systemImage: "plus") }
            ForEach(habits) { habit in
                HStack {
                    Button { editing = habit } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(habit.name).font(.headline)
                            Text(detail(habit)).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }.buttonStyle(.plain)
                    Spacer()
                    Toggle(habit.name, isOn: Binding(get: { habit.enabled }, set: { enabled in
                        guard let index = habits.firstIndex(where: { $0.id == habit.id }) else { return }
                        var list = habits
                        list[index].enabled = enabled
                        changing = true
                        Task {
                            _ = await model.changeHabits(list)
                            changing = false
                        }
                    })).labelsHidden()
                }
                .contextMenu { ShareLink(item: habit.descriptionForSharing) }
            }
            if habits.count > 1 {
                ShareLink(item: habits.map(\.descriptionForSharing).joined(separator: "\n\n")) {
                    Label("Share all habits", systemImage: "square.and.arrow.up")
                }
            }
        }
        .disabled(!model.canEdit || changing)
        .sheet(isPresented: $adding) {
            NavigationStack {
                List(Habit.Kind.allCases, id: \.self) { kind in
                    NavigationLink {
                        RecipeEditor(model: model, blocks: blocks, monitor: monitor, kind: kind,
                                     existing: nil, close: { adding = false })
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(kind.title).font(.headline)
                            Text(kind.hint).font(.subheadline).foregroundStyle(.secondary)
                        }.padding(.vertical, 6)
                    }
                }
                .navigationTitle("New habit")
                .toolbar { Button("Cancel") { adding = false } }
            }
        }
        .sheet(item: $editing) { habit in
            if let kind = habit.kind {
                NavigationStack {
                    RecipeEditor(model: model, blocks: blocks, monitor: monitor, kind: kind,
                                 existing: habit, close: { editing = nil })
                }
            } else {
                HabitEditor(model: model, habit: habit, locations: model.locations)
            }
        }
    }

    private func detail(_ habit: Habit) -> String {
        let room = monitor.locations.first { $0.id == habit.roomID }?.name ?? "Choose a room"
        let timing = habit.windows.map(\.habitSummary).joined(separator: "\n")
        switch habit.kind {
        case .detox: return timing
        case .focus: return timing + (habit.video.isEmpty && habit.breathingVideo != true ? "" : " · Video")
        case .reminder: return room + " · Until I’m done"
        case .limit: return "\(room) · After \(habit.threshold) min, block for \(habit.minutes) min"
        case nil: return "After \(habit.threshold) min on your phone · \(habit.minutes) min lock\n" + timing
        }
    }
}

private struct RecipeEditor: View {
    @ObservedObject var model: Restrictions
    let blocks: RoomBlocks
    @ObservedObject var monitor: RoomMonitor
    let kind: Habit.Kind
    let existing: Habit?
    let close: () -> Void
    @State private var habit = Habit()
    @State private var window = Rule()
    @State private var speak = true
    @State private var triggers = FamilyActivitySelection()
    @State private var allowed = FamilyActivitySelection()
    @State private var saving = false
    @State private var removing = false
    @State private var setup = false
    @State private var loaded = false
    private var rooms: [RoomInfo] { monitor.locations.filter(\.calibrated) }
    private var hasTriggers: Bool { !triggers.applicationTokens.isEmpty || !triggers.categoryTokens.isEmpty }

    var body: some View {
        Form {
            Section(kind == .reminder ? "What should I remind you to do?" : "Habit name") {
                TextField(kind == .reminder ? "Take your vitamins" : "Name", text: $habit.name)
            }
            if model.plan.home == nil {
                NavigationLink("Set home address") { HomeEditor(model: model, locations: model.locations) }
            }
            if kind.usesRoom { roomFields } else { timeFields }
            if kind == .focus {
                Section("Resources") {
                    TextField("Note to myself", text: $habit.note, axis: .vertical).lineLimit(3...10)
                    TextField("YouTube or direct video link", text: $habit.video)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    if habit.video.isEmpty {
                        Toggle("Use breathing demo video", isOn: Binding(
                            get: { habit.breathingVideo == true },
                            set: { habit.breathingVideo = $0 }))
                    }
                    if !habit.validVideo { Text("Use an HTTPS video link.").foregroundStyle(.red) }
                }
            }
            Section {
                NavigationLink {
                    LimitedApps(title: "Keep available", selection: $allowed)
                } label: {
                    LabeledContent("Keep available", value: "\(allowed.applicationTokens.count) of 2")
                }
            } footer: { Text("All other apps are blocked.") }
            if let issue = model.issue { Text(issue).foregroundStyle(.red) }
            if existing != nil {
                Button("Delete habit", role: .destructive) { removing = true }
                    .confirmationDialog("Delete habit?", isPresented: $removing) {
                        Button("Delete", role: .destructive) { save(delete: true) }
                    }
            }
        }
        .navigationTitle(kind.title).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if existing != nil {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: close) }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save(delete: false) }.disabled(!ready || saving)
            }
        }
        .disabled(saving).interactiveDismissDisabled(saving)
        .fullScreenCover(isPresented: $setup) { HouseSetup(blocks: blocks, restrictions: model) }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            model.issue = nil
            if let existing {
                habit = existing
                window = existing.windows.first ?? Rule()
                speak = existing.readAloud ?? true
                if let data = existing.selection {
                    triggers = (try? JSONDecoder().decode(FamilyActivitySelection.self, from: data)) ?? triggers
                }
                if let data = existing.allowedApps {
                    allowed.applicationTokens = (try? JSONDecoder().decode(Set<ApplicationToken>.self, from: data)) ?? []
                }
            } else {
                window = kind == .detox ? Rule(start: 1260, end: 420) : Rule(start: 450, end: 460)
            }
        }
    }

    private var ready: Bool {
        guard model.plan.home != nil, !habit.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              habit.validVideo else { return false }
        if kind.usesRoom {
            return rooms.contains { $0.id == habit.roomID } && (kind != .limit || hasTriggers)
        }
        return !window.days.isEmpty && (kind == .focus || window.valid)
    }

    private var timeFields: some View {
        Section("When I’m home") {
            HStack {
                ForEach([2,3,4,5,6,7,1], id: \.self) { day in
                    let selected = window.days.contains(day)
                    Button {
                        if selected { window.days.remove(day) } else { window.days.insert(day) }
                    } label: {
                        Text(Calendar.current.shortWeekdaySymbols[day-1].prefix(2))
                            .font(.callout).frame(maxWidth: .infinity, minHeight: 38)
                            .background(selected ? Color.accentColor : .clear, in: Capsule())
                            .foregroundStyle(selected ? Color.white : .primary)
                    }.buttonStyle(.plain).accessibilityLabel(Calendar.current.weekdaySymbols[day-1])
                        .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            DatePicker(kind == .focus ? "Start at" : "Block from", selection: clockBinding($window.start), displayedComponents: .hourAndMinute)
            if kind == .detox {
                DatePicker("Until", selection: clockBinding($window.end), displayedComponents: .hourAndMinute)
            } else {
                minutes("Focus for", $habit.doing)
            }
        }
    }

    @ViewBuilder private var roomFields: some View {
        Section(kind == .limit ? "If I’m in this room" : "When I enter") {
            Picker("Room", selection: $habit.roomID) {
                Text("Choose a room").tag(UUID?.none)
                ForEach(rooms) { room in Text(room.name).tag(Optional(room.id)) }
            }
            Button("House setup") { setup = true }
            if kind == .reminder {
                Toggle("Read aloud", isOn: $speak)
                Text("Apps stay blocked until you tap I’m done.").font(.footnote).foregroundStyle(.secondary)
            } else {
                NavigationLink {
                    FamilyActivityPicker(selection: $triggers).navigationTitle("Trigger apps")
                } label: {
                    LabeledContent("And I use", value: hasTriggers ? "\(triggers.categoryTokens.count) categories, \(triggers.applicationTokens.count) apps" : "Choose apps")
                }
                minutes("For", $habit.threshold)
            }
        }
        if kind == .limit { Section("Then") { minutes("Block for", $habit.doing) } }
    }

    private func minutes(_ title: String, _ value: Binding<Int>) -> some View {
        Picker(title, selection: value) {
            ForEach(1...240, id: \.self) { Text("\($0) min").tag($0) }
        }.pickerStyle(.navigationLink)
    }

    private func save(delete: Bool) {
        var list = model.plan.habits ?? []
        if delete {
            list.removeAll { $0.id == habit.id }
        } else {
            habit.kind = kind
            if !habit.video.isEmpty { habit.breathingVideo = nil }
            habit.place = model.plan.home?.place
            habit.readAloud = kind == .reminder && speak
            if kind == .focus { window.end = (window.start + habit.doing) % 1440 }
            if kind == .detox { habit.doing = (window.end - window.start + 1440) % 1440 }
            habit.windows = kind.usesRoom ? [] : [window]
            do {
                habit.allowedApps = allowed.applicationTokens.isEmpty ? nil : try JSONEncoder().encode(allowed.applicationTokens)
                habit.selection = kind == .limit ? try JSONEncoder().encode(triggers) : nil
            } catch { model.issue = error.localizedDescription; return }
            if let index = list.firstIndex(where: { $0.id == habit.id }) { list[index] = habit }
            else { list.append(habit) }
        }
        saving = true
        Task {
            if await model.changeHabits(list) { close() }
            saving = false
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
    @State private var included = FamilyActivitySelection(includeEntireCategory: true)
    @State private var excluded = FamilyActivitySelection()
    @State private var allowed = FamilyActivitySelection()
    @State private var confirmedExceptions = false
    @State private var saving = false
    @State private var removing = false
    @State private var loaded = false
    @State private var choosingLocation = false

    var body: some View {
        NavigationStack {
            Form {
                details
                timing
                triggers
                if let validation { Text(validation).foregroundStyle(.secondary) }
                if let issue = model.issue { Text(issue).foregroundStyle(.red) }
                Button("Delete habit", role: .destructive) { removing = true }
                    .confirmationDialog("Delete habit?", isPresented: $removing) {
                        Button("Delete", role: .destructive) { save(delete: true) }
                    }
            }
            .navigationTitle("Edit habit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save(delete: false) }.disabled(validation != nil)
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
        if habit.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Give this habit a name." }
        if habit.minutes == 0 { return "Choose a duration for your habit." }
        if !habit.validVideo { return "Enter an HTTPS video link or leave it blank." }
        if !habit.validWindows { return "Choose days and a window of at least 15 minutes." }
        if !habit.valid { return "Phone use must fit inside each habit window." }
        if !excluded.applicationTokens.isEmpty && included.applicationTokens.subtracting(excluded.applicationTokens).isEmpty {
            return "Finish Screen Time setup under Apps that don’t count."
        }
        if !allowed.applicationTokens.isEmpty && !confirmedExceptions { return "Confirm your app choices before saving." }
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
    var body: some View {
        if habit.kind != nil {
            Section {
                VStack(spacing: 10) {
                    Text(habit.name).font(.title.bold()).multilineTextAlignment(.center)
                    if habit.kind != .reminder {
                        Text(timerInterval: session.start...session.end)
                            .font(.largeTitle.monospacedDigit()).foregroundStyle(.tint)
                    }
                }.frame(maxWidth: .infinity)
            }.listRowBackground(Color.clear)
        } else {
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
        }
        if habit.breathingVideo == true, let video = Bundle.main.url(forResource: "thip-breathing-demo", withExtension: "mp4") {
            Section {
                BreathingGuide(url: video).aspectRatio(16/9, contentMode: .fit).listRowInsets(EdgeInsets())
            }
        } else if let url = URL(string: habit.video), url.scheme == "https" {
            Section {
                ReferenceVideo(url: url).id(url).aspectRatio(16/9, contentMode: .fit)
                    .listRowInsets(EdgeInsets())
            }
        }
        if !habit.note.isEmpty {
            Section("Note to myself") { Text(habit.note) }
        }
    }
}

private struct BreathingGuide: View {
    let url: URL
    @State private var player = AVQueuePlayer()
    @State private var loop: AVPlayerLooper?

    var body: some View {
        VideoPlayer(player: player)
            .onAppear {
                loop = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
                player.play()
            }
            .onDisappear {
                player.pause()
                loop?.disableLooping()
                player.removeAllItems()
            }
    }
}

private struct ReferenceVideo: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: configuration)
        let host = url.host?.lowercased() ?? ""
        let videoID = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
            .first { $0.name == "v" }?.value ?? url.lastPathComponent
        let source: String
        if ["youtu.be", "youtube.com", "www.youtube.com", "m.youtube.com"].contains(host),
           videoID.range(of: "^[a-zA-Z0-9_-]{11}$", options: .regularExpression) != nil {
            source = "<iframe allowfullscreen src=\"https://www.youtube-nocookie.com/embed/\(videoID)?playsinline=1&autoplay=1\"></iframe>"
        } else {
            let safe = url.absoluteString.replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "\"", with: "&quot;")
                .replacingOccurrences(of: "<", with: "&lt;")
            source = "<video autoplay controls playsinline src=\"\(safe)\">Video unavailable</video>"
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
