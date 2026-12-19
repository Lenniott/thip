import Combine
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
    @StateObject private var scanner = Scanner()
    @AppStorage("touchTimes") private var touchTimes = Data()
    @AppStorage("touchIntroSeen") private var touchIntroSeen = false
    @State private var touchIntro = false
    @State private var settings = false
    @State private var replaceAfterSettings = false
    @State private var register = false
    @State private var duration = false
    @State private var minutes = 30
    @State private var history = false
    @State private var editingSchedule: Rule?
    @State private var incoming: IncomingSchedule?
    @State private var invalidSchedule = false
    @State private var testingCode = false
    #if DEBUG
    @AppStorage("developerMode") private var developer = false
    #endif
    private let clock = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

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
                status
                if let error = model.issue { Text(error).foregroundStyle(.red) }
                if model.storageError { Text("Couldn’t load sticker. Restart thip.") }
                if !scanner.message.isEmpty { Text(scanner.message) }
                if isTestingRecovery {
                    recoveryGuide
                } else if model.shielded {
                    Text(TouchTime.savedReportUnit?.reminder ?? TouchTime.generalReminder)
                        .font(.headline)
                    AttemptRows(counts: model.plan.current?.counts ?? [:])
                } else if model.sticker?.setupComplete == true {
                    if model.approved {
                        Section {
                            WeeklyUsage()
                        } header: {
                            Text("Most used · 7-day average")
                        } footer: {
                            let unit = (try? JSONDecoder().decode(TouchTime.self, from: touchTimes))?.reportUnit
                                ?? TouchTime.currentReportUnit
                            if unit.minutes > 0 {
                                Text("1 \(unit.unitName) unit = \(unit.minutes) min")
                            }
                        }
                    } else {
                        Button("Allow Screen Time to see your top apps") {
                            Task { await model.enableUsage() }
                        }.disabled(model.requesting)
                    }
                    Section {
                        Picker("View", selection: $history) {
                            Text("Schedule").tag(false)
                            Text("Log").tag(true)
                        }.pickerStyle(.segmented).listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                    if history {
                        History(sessions: model.plan.sessions ?? [])
                    } else {
                        Schedules(restrictions: model) { editingSchedule = $0 }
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
                    .disabled(scanner.active || model.requesting || model.storageError)
                if model.shielded && isTestingRecovery {
                    Button("End test and unlock") { model.manualUnlock() }
                        .font(.subheadline)
                } else if isTestingRecovery && !model.recoveryWorked {
                    Button("Skip test") { model.finishRecoveryGuide() }.disabled(model.requesting)
                } else if model.shielded {
                    Button("Lost NFC sticker?") { settings = true }.font(.subheadline)
                }
            }.padding(.horizontal, 20).padding(.vertical, 10)
        }
        .background(Color(uiColor: .systemGroupedBackground))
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
            TenpSettings(model: model, version: version) {
                replaceAfterSettings = true
                settings = false
            }
        }
        .sheet(isPresented: $touchIntro) {
            NavigationStack { TouchSetup(onboarding: true) }.interactiveDismissDisabled()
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
            } else if !touchIntroSeen && model.canEdit && !isTestingRecovery {
                touchIntro = true
            }
        }
        .sheet(isPresented: $duration) {
            VStack {
                Text("How long?").font(.title2.bold())
                Picker("Duration", selection: $minutes) {
                    ForEach(1...1440, id: \.self) { value in
                        Text(Duration.seconds(value * 60).formatted(.units(allowed: [.hours, .minutes]))).tag(value)
                    }
                }.pickerStyle(.wheel)
                Button("Start lock") {
                    duration = false
                    Task { await model.lock(minutes: minutes) }
                }.buttonStyle(.borderedProminent).controlSize(.large)
            }.presentationDetents([.medium, .large])
        }
        .onChange(of: phase) { value in
            if value == .active { model.reconcile(snapshot: true) }
        }
        .onReceive(clock) { _ in if phase == .active { model.tick() } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in model.reconcile() }
        .onChange(of: model.shielded) { locked in
            if locked { editingSchedule = nil }
            settings = false
            touchIntro = false
            register = false
            duration = false
            scanner.message = ""
            if !locked {
                testingCode = false
                if !isTestingRecovery { history = true }
            }
        }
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
            if let key = model.sticker { LabeledContent("Sticker", value: key.name) }
        }
    }

    private var actionTitle: String {
        if isTestingRecovery {
            if model.shielded { return "Enter recovery code" }
            return model.recoveryWorked ? "Finish setup" : "Start test lock"
        }
        if model.shielded { return "Scan to unlock" }
        if model.sticker == nil { return "Register sticker" }
        return "Lock"
    }

    private var actionIcon: String {
        if isTestingRecovery {
            if model.shielded { return "key" }
            return model.recoveryWorked ? "checkmark" : "lock.fill"
        }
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
        if model.shielded {
            scanner.read("Hold the top of your iPhone near your sticker.") { [model] in model.scan($0) }
        } else if model.sticker == nil {
            register = true
        } else {
            duration = true
        }
    }
}
