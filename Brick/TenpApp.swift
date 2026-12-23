import Combine
import HitherKit
import OSLog
import SwiftUI

@main
struct TenpApp: App {
    private let version: String

    init() {
        let info = Bundle.main
        let release = info.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = info.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        let version = "thip \(release) · Build \(build)"
        self.version = version
        ActivityLog.shared.record("Launched \(version) on iOS \(UIDevice.current.systemVersion).")
        let logger = Logger(subsystem: info.bundleIdentifier ?? "tenp", category: "Launch")
        logger.notice("thip launched. \(version, privacy: .public)")
    }

    var body: some Scene {
        WindowGroup {
            NavigationStack { TenpScreen(version: version) }
                .tint(.accentColor)
        }
    }
}

private struct TenpScreen: View {
    let version: String
    @Environment(\.scenePhase) private var phase
    @StateObject private var model = Restrictions()
    @StateObject private var roomBlocks = RoomBlocks()
    @StateObject private var scanner = Scanner()
    @AppStorage("roomLearningPrompts") private var prompts = true
    @State private var learningPrompt: LearningPrompt?
    @State private var settings = false
    @State private var replaceAfterSettings = false
    @State private var register = false
    @AppStorage("quickLockMinutes") private var minutes = 30
    @State private var history = false
    @State private var unlocking = false
    @State private var editingSchedule: Rule?
    @State private var incoming: IncomingSchedule?
    @State private var invalidSchedule = false
    @State private var testingCode = false
    #if DEBUG
    @AppStorage("developerMode") private var developer = false
    #endif

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image("TenpLogo").resizable().scaledToFit().frame(width: 54, height: 54)
                    .background(.white, in: RoundedRectangle(cornerRadius: 14)).accessibilityHidden(true)
                VStack(alignment: .leading) {
                    Text("THIP").font(.title.bold())
                    Text("Touch humans, ignore phones").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button { settings = true } label: {
                    Image(systemName: "gearshape").font(.title2).frame(width: 44, height: 44)
                }.accessibilityLabel("Settings")
            }.padding(.horizontal, 20).padding(.vertical, 8)
            List {
                if model.plan.activeHabit == nil { status }
                if let error = model.issue { Text(error).foregroundStyle(.red) }
                if model.storageError {
                    Text("THIP couldn’t read your saved sticker. Tap Retry sticker. If you’re locked, use Lost NFC sticker? to start a 10-minute wait.")
                    if model.shielded {
                        Text("For immediate access, turn off THIP in iPhone Settings → Screen Time → Apps with Screen Time Access.")
                    }
                }
                if !scanner.message.isEmpty { Text(scanner.message) }
                if isTestingRecovery {
                    recoveryGuide
                } else if model.shielded {
                    if let habit = model.plan.activeHabit, let session = model.plan.current {
                        HabitLock(habit: habit, session: session)
                        if let deadline = model.plan.deadline {
                            LabeledContent("Recovery wait") { Text(timerInterval: session.start...deadline) }
                        }
                    } else {
                        Text(TouchTime.generalReminder).font(.headline)
                    }
                    AttemptRows(counts: model.plan.current?.counts ?? [:])
                } else if model.sticker?.setupComplete == true {
                    Section {
                        Picker("View", selection: $history) {
                            Text("Habits").tag(false)
                            Text("Log").tag(true)
                        }.pickerStyle(.segmented).listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                    if history {
                        History(sessions: model.plan.sessions ?? [])
                    } else {
                        Habits(model: model, blocks: roomBlocks, monitor: roomBlocks.monitor)
                        NavigationLink("Fixed schedules") {
                            List { Schedules(restrictions: model) { editingSchedule = $0 } }
                                .navigationTitle("Fixed schedules")
                        }
                    }
                    if model.approved {
                        Section {
                            WeeklyUsage()
                        } header: {
                            Text("Most used · 7-day average")
                        } footer: {
                            let unit = model.plan.reportHabit
                            if unit.minutes > 0 {
                                Text("Most recent habit · \(unit.name) · \(unit.minutes) min")
                            }
                        }
                    } else {
                        Button("Allow Screen Time to see your top apps") {
                            Task { await model.enableUsage() }
                        }.disabled(model.requesting)
                    }
                }
                #if DEBUG
                if developer { LogSection(version: version) }
                #endif
            }.listStyle(.insetGrouped)
            VStack(spacing: 10) {
                Button(action: perform) {
                    Label(actionTitle, systemImage: actionIcon)
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                }.buttonStyle(.borderedProminent).controlSize(.large).foregroundStyle(.white)
                    .disabled(scanner.active || model.requesting)
                if model.shielded && isTestingRecovery {
                    Button("End test and unlock") { model.manualUnlock() }
                        .font(.subheadline)
                } else if isTestingRecovery && !model.recoveryWorked {
                    Button("Skip test") { model.finishRecoveryGuide() }.disabled(model.requesting)
                } else if model.shielded && (model.plan.activeHabit == nil || model.storageError) {
                    Button("Lost NFC sticker?") { settings = true }.font(.subheadline)
                }
            }.padding(.horizontal, 20).padding(.vertical, 10)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .roomMonitoring(roomBlocks.monitor, background: true)
        .onChange(of: mayLearn, initial: true) { _, enabled in
            roomBlocks.setLearning(enabled)
            if !enabled { learningPrompt = nil }
        }
        .onReceive(roomBlocks.monitor.$reading) { reading in
            guard mayLearn, learningPrompt == nil, !settings, !register, incoming == nil, editingSchedule == nil,
                  let reading, roomBlocks.learningSample(reading) else { return }
            learningPrompt = LearningPrompt(reading: reading)
        }
        .sheet(item: $learningPrompt) { prompt in
            NavigationStack {
                LearnRoom(monitor: roomBlocks.monitor, tracker: roomBlocks.monitor.rooms, sample: prompt.reading)
            }
        }
        .onChange(of: model.approved, initial: true) { roomBlocks.setApproved(model.approved) }
        .onChange(of: model.plan, initial: true) { _, plan in
            roomBlocks.monitorHabits(plan)
        }
        .onChange(of: roomBlocks.detectedRoom, initial: true) { _, room in
            if model.plan.roomID != room { model.roomChanged(room) }
        }
        .onOpenURL { url in
            do {
                incoming = IncomingSchedule(rules: try ScheduleFile.read(url))
                history = false
            } catch {
                invalidSchedule = true
            }
        }
        .sheet(item: $incoming) { ScheduleImport(restrictions: model, rules: $0.rules) }
        .sheet(item: $editingSchedule) { rule in
            RuleEditor(restrictions: model, rule: rule)
        }
        .alert("Cannot open schedule", isPresented: $invalidSchedule) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Ask the sender to share their entire schedule again using the latest version of THIP.")
        }
        .sheet(isPresented: $settings, onDismiss: {
            if replaceAfterSettings && model.canEdit { register = true }
            replaceAfterSettings = false
        }) {
            TenpSettings(model: model, blocks: roomBlocks, version: version) {
                replaceAfterSettings = true
                settings = false
            }
        }
        .sheet(isPresented: $register) { Registration(restrictions: model) }
        .sheet(isPresented: $testingCode) {
            NavigationStack {
                CodeEntry(model: model, testing: true)
            }
        }
        .task {
            if model.canEdit && RegistrationDraft.pending(for: model.sticker) != nil {
                register = true
            }
        }
        .sheet(isPresented: $unlocking) {
            NavigationStack {
                List {
                    UnlockReason(model: model)
                    Section {
                        Button("Scan to unlock") {
                            scanner.read("Hold your iPhone near your sticker.") { [model] in model.scan($0) }
                        }.disabled(scanner.active)
                        NavigationLink("Enter recovery code") { CodeEntry(model: model) }
                        Button("Wait 10 minutes") {
                            model.startWait()
                            if model.plan.deadline != nil { unlocking = false }
                        }.disabled(model.plan.deadline != nil)
                    }.disabled(!model.hasReason)
                    if !scanner.message.isEmpty { Text(scanner.message) }
                    if let issue = model.issue { Text(issue) }
                }
                .navigationTitle("Unlock early")
                .toolbar { Button("Keep going") { unlocking = false } }
            }
        }
        .onChange(of: phase) { value in
            if value == .active { model.reconcile(snapshot: true) }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in
            model.reconcile(snapshot: true)
        }
        .task(id: activeDeadline) {
            guard phase == .active else { return }
            while !Task.isCancelled {
                let deadline = model.plan.deadline ?? model.nextChange ?? .distantFuture
                let delay = min(15, max(1, deadline.timeIntervalSinceNow))
                do { try await Task.sleep(for: .seconds(delay)) }
                catch { return }
                model.tick()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in model.reconcile() }
        .onChange(of: model.plan.current?.id) { _ in
            unlocking = false
            settings = false
        }
        .onChange(of: model.shielded) { locked in
            if locked { editingSchedule = nil }
            settings = false
            register = false
            scanner.message = ""
            if !locked {
                unlocking = false
                testingCode = false
                if !isTestingRecovery { history = true }
            }
        }
    }

    private struct LearningPrompt: Identifiable {
        let id = UUID()
        let reading: RoomReading
    }

    private var mayLearn: Bool {
        prompts && phase == .active && model.plan.atHome == true && model.approved && !model.shielded
    }

    private var activeDeadline: Date? {
        guard phase == .active else { return nil }
        return model.plan.deadline ?? model.nextChange ?? .distantFuture
    }

    private var status: some View {
        Section {
            Label(model.shielded ? "Locked" : "Unlocked", systemImage: model.shielded ? "lock.fill" : "lock.open")
                .font(.title2.bold())
            if model.shielded, let end = model.plan.deadline ?? model.plan.current?.end {
                LabeledContent("Time remaining") {
                    Text(timerInterval: Date.distantPast...end).monospacedDigit().multilineTextAlignment(.trailing)
                }
            } else if !model.shielded, let next = model.nextChange {
                LabeledContent("Next lock", value: next.formatted(.dateTime.weekday().hour().minute()))
            }
            if !model.shielded && model.sticker?.setupComplete == true {
                Button { settings = true } label: {
                    Label(model.plan.home?.address ?? "Set home address", systemImage: "house")
                }
            } else if let key = model.sticker { LabeledContent("Sticker", value: key.name) }
        }
    }

    private var actionTitle: String {
        if model.storageError { return "Retry sticker" }
        if isTestingRecovery {
            if model.shielded { return "Enter recovery code" }
            return model.recoveryWorked ? "Finish setup" : "Start test lock"
        }
        if model.plan.activeHabit?.kind == .reminder { return "I’m done" }
        if model.shielded { return model.plan.activeHabit == nil ? "Scan to unlock" : "Unlock early" }
        if model.sticker == nil { return "Register sticker" }
        return "Lock"
    }

    private var actionIcon: String {
        if isTestingRecovery {
            if model.shielded { return "key" }
            return model.recoveryWorked ? "checkmark" : "lock.fill"
        }
        if model.plan.activeHabit?.kind == .reminder { return "checkmark" }
        return model.shielded ? "wave.3.right" : "lock.fill"
    }

    private var isTestingRecovery: Bool {
        model.sticker?.setupComplete == false && !model.plan.scheduled
    }

    private var recoveryGuide: some View {
        let step = model.shielded ? 2 : model.recoveryWorked ? 3 : 1
        return Section {
            VStack(alignment: .leading, spacing: 12) {
                Text("Recovery test · Step \(step) of 3")
                    .font(.subheadline).foregroundStyle(.secondary)
                if model.shielded {
                    Text("Test your saved code").font(.title3.bold())
                    Text("thip is locked. Paste or type the recovery code you saved to unlock it.")
                } else if model.recoveryWorked {
                    Label("Recovery worked", systemImage: "checkmark.circle.fill")
                        .font(.title3.bold()).foregroundStyle(Color.accentColor)
                    Text("thip is unlocked. Tap Finish setup to start using your sticker and schedules.")
                } else {
                    Text("Sticker saved").font(.title3.bold())
                    if let code = model.testCode, phase == .active {
                        Text("Copy the code, start the test lock, then paste it to unlock.")
                        Text(code).font(.title2.monospaced().bold()).privacySensitive()
                        CopyRecoveryCode(code: code).buttonStyle(.borderless)
                    } else {
                        Text("Start a test lock, then use your saved code to unlock.")
                    }
                }
            }.padding(.vertical, 6)
        }
    }

    private func perform() {
        if model.storageError {
            model.reconcile(snapshot: true)
            guard !model.storageError, model.shielded else { return }
        }
        if isTestingRecovery {
            if model.shielded {
                testingCode = true
            } else if model.recoveryWorked {
                model.finishRecoveryGuide()
            } else {
                Task { await model.lock() }
            }
            return
        }
        if model.plan.activeHabit?.kind == .reminder {
            model.finishReminder()
        } else if model.plan.activeHabit != nil {
            unlocking = true
        } else if model.shielded {
            scanner.read("Hold the top of your iPhone near your sticker.") { [model] in model.scan($0) }
        } else if model.sticker == nil {
            register = true
        } else {
            Task { await model.lock(minutes: min(1440, max(1, minutes))) }
        }
    }
}
