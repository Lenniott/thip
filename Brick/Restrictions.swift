import UIKit
import AVFoundation
import Combine
import FamilyControls
import Foundation
import ManagedSettings

@MainActor
final class Restrictions: ObservableObject {
    enum State: String {
        case clear = "Unlocked"
        case configured = "Locked"
        case unknown = "Unknown"
        case unauthorized = "Not authorised"
    }

    @Published var unlockReason = ""
    let locations = HabitLocations()
    private let center = AuthorizationCenter.shared
    private let store = ScheduleStore.shields
    @Published private(set) var plan = Schedule()
    @Published private(set) var nextChange: Date?
    @Published var issue: String?
    private var lastUpdate = Date.distantPast
    private var scheduleRetry: Date?
    private var observation: AnyCancellable?
    @Published private(set) var authorization = AuthorizationStatus.notDetermined
    @Published private(set) var state = State.unknown
    @Published private(set) var requesting = false
    private var cancelled = false

    @Published private(set) var sticker: Sticker?
    @Published private(set) var shielded = false
    @Published private(set) var recoveryWorked = false
    @Published private(set) var storageError = false
    @Published private(set) var testCode: String?
    private let file = URL.applicationSupportDirectory.appendingPathComponent("sticker.json")

    var canEdit: Bool { !shielded && !requesting && !storageError }

    init() {
        reconcile(snapshot: true)
        locations.updated = { [weak self] in self?.reconcile() }
        if !storageError, plan.habits != nil { locations.sync(plan) }
        observation = center.$authorizationStatus
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
    }

    private func loadStickerIfNeeded() {
        guard sticker == nil else { return }
        guard UIApplication.shared.isProtectedDataAvailable else {
            storageError = true
            return
        }
        do {
            sticker = try JSONDecoder().decode(Sticker.self, from: Data(contentsOf: file))
            storageError = false
            log("Sticker loaded.")
        } catch CocoaError.fileReadNoSuchFile {
            storageError = shielded || ScheduleStore.shielded
        } catch {
            storageError = true
            log("Sticker read failed: \((error as NSError).code).")
        }
    }

    var approved: Bool {
        if #available(iOS 26.4, *), authorization == .approvedWithDataAccess { return true }
        return authorization == .approved
    }

    var permission: String {
        if approved { return "Approved" }
        if authorization == .notDetermined { return "Not determined" }
        return authorization == .denied ? "Denied" : "Unknown"
    }

    func refresh(snapshot: Bool = false) {
        let previous = (authorization, state)
        authorization = center.authorizationStatus
        let apps = store.shield.applicationCategories
        let web = store.shield.webDomainCategories
        shielded = apps != nil || web != nil
        if !approved {
            state = shielded ? .unknown : .unauthorized
        } else if apps != nil && web == .all() {
            state = .configured
        } else if apps == nil && web == nil {
            state = .clear
        } else {
            state = .unknown
        }
        if snapshot || previous != (authorization, state) {
            let appPolicy = apps == nil ? "clear" : apps == .all() ? "all" : "other"
            let webPolicy = web == nil ? "clear" : web == .all() ? "all" : "other"
            log("Screen Time: \(permission). \(state.rawValue). Apps: \(appPolicy). Web: \(webPolicy).")
        }
    }

    func reconcile(snapshot: Bool = false) {
        if snapshot || storageError { loadStickerIfNeeded() }
        do {
            let previous = plan
            plan = try ScheduleStore.update()
            if previous.current?.id != plan.current?.id { unlockReason = "" }
            if previous.deadline != nil && plan.deadline == nil {
                issue = nil
                log("Recovery wait ended.")
            }
            if previous.scheduled != plan.scheduled {
                log(plan.scheduled ? "Scheduled window active." : "Scheduled window finished.")
            }
            updateSummary()
        } catch {
            scheduleRetry = Date().addingTimeInterval(15)
            issue = "Couldn’t load your schedule. Reopen thip to retry."
        }
        refresh(snapshot: snapshot)
    }

    private func updateSummary() {
        scheduleRetry = nil
        if plan.current == nil, UIApplication.shared.isProtectedDataAvailable, TouchTime.savedReportUnit != plan.reportHabit {
            do { try TouchTime.publish(plan.reportHabit) }
            catch { issue = "Couldn’t refresh the habit in the usage report." }
        }
        let now = Date()
        lastUpdate = now
        let spans = plan.windows(near: now)
        let timed = (plan.habits ?? []).filter {
            plan.eligible($0) && ($0.kind == .focus || $0.kind == .detox)
        }
        let nextHabit = timed.flatMap(\.windows).compactMap { rule in
            Schedule(rules: [rule]).windows(near: now).first { $0.lowerBound > now }?.lowerBound
        }.min()
        nextChange = plan.current?.end ?? (plan.scheduled ? spans.first { $0.contains(now) }?.upperBound
            : spans.first { $0.lowerBound > now }?.lowerBound)
        if plan.current == nil, let nextHabit, nextHabit < (nextChange ?? .distantFuture) {
            nextChange = nextHabit
        }
    }

    func tick() {
        let now = Date()
        if let scheduleRetry {
            if now >= scheduleRetry { reconcile() }
            return
        }
        if now >= (plan.deadline ?? .distantFuture) || now >= (nextChange ?? .distantFuture)
            || now.timeIntervalSince(lastUpdate) >= 60 || now < lastUpdate {
            reconcile()
        }
    }

    var hasReason: Bool {
        plan.activeHabit == nil || !unlockReason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func startWait() {
        guard hasReason else { return }
        do {
            plan = try ScheduleStore.update(.wait, reason: unlockReason, sessionID: plan.current?.id)
            guard let deadline = plan.deadline else { reconcile(); return }
            log("Delayed recovery started.")
            try Monitoring.wake(at: deadline)
        } catch {
            issue = plan.deadline == nil ? "Couldn’t start the wait. Try again." :
                "Your wait is saved. Open thip when the countdown ends to unlock."
            log("Recovery monitor unavailable.")
        }
    }

    private let speech = AVSpeechSynthesizer()

    func roomChanged(_ room: UUID?) {
        do {
            let previous = plan.current?.id
            plan = try ScheduleStore.update(.room(room))
            updateSummary()
            refresh()
            if previous != plan.current?.id, let habit = plan.activeHabit,
               habit.kind == .reminder, habit.readAloud == true {
                speech.speak(AVSpeechUtterance(string: habit.name))
            }
            try Monitoring.monitorVisit(plan)
        } catch { issue = "Couldn’t update room monitoring. \(error.localizedDescription)" }
    }

    func finishReminder() {
        guard plan.activeHabit?.kind == .reminder, let id = plan.current?.id else { return }
        do {
            plan = try ScheduleStore.update(.unlock, reason: "Completed", sessionID: id)
            speech.stopSpeaking(at: .immediate)
            updateSummary()
            refresh()
        } catch { issue = "Couldn’t finish this reminder. Try again." }
    }

    func setHome(_ home: Schedule.Home) async -> Bool {
        var habits = plan.habits ?? []
        for index in habits.indices where habits[index].kind != nil { habits[index].place = home.place }
        return await changeHabits(habits, home: home)
    }

    func changeHabits(_ habits: [Habit], home: Schedule.Home? = nil) async -> Bool {
        issue = nil
        guard canEdit, sticker?.setupComplete == true, habits.allSatisfy(\.valid),
              await authorise(), canEdit else {
            issue = "Finish setup and allow Screen Time to save habits."
            return false
        }
        let previous = plan.habits ?? []
        do {
            let inside = (plan.inside ?? []).filter { id in
                previous.first { $0.id == id }?.place == habits.first { $0.id == id }?.place
            }
            try Monitoring.installHabits(habits, replacing: previous, inside: inside)
            plan = try ScheduleStore.update(habits: habits, home: home)
            locations.sync(plan)
            do { try Monitoring.monitorVisit(plan) }
            catch { issue = error.localizedDescription }
            updateSummary()
            refresh()
            return true
        } catch {
            issue = error.localizedDescription
            do { try Monitoring.installHabits(previous, replacing: [], inside: plan.inside ?? []) }
            catch { issue = "Check your Screen Time permissions and save again to restore monitoring." }
            return false
        }
    }

    func changeRules(_ rules: [Rule]) async -> Bool {
        refresh()
        guard canEdit, sticker?.setupComplete == true, rules.allSatisfy({ $0.valid }) else {
            issue = "Unlock thip and finish sticker setup first."
            return false
        }
        if rules.contains(where: { $0.enabled }), !(await authorise()) {
            issue = "Screen Time access is required to schedule a lock."
            return false
        }
        do {
            try Monitoring.install(rules)
            do {
                plan = try ScheduleStore.update(rules: rules)
            } catch {
                try Monitoring.install(plan.rules)
                throw error
            }
            log("Schedules saved: \(rules.count).")
            updateSummary()
            refresh(snapshot: true)
            return true
        } catch {
            log("Schedule save failed: \((error as NSError).code).")
            issue = "Couldn’t save this schedule. " + error.localizedDescription
            return false
        }
    }

    func enableUsage() async {
        issue = nil
        if !(await authorise()) {
            issue = "Allow thip in Settings → Screen Time to see app usage."
        }
    }

    private func authorise() async -> Bool {
        if !approved {
            requesting = true
            cancelled = false
            defer { requesting = false }
            log("Requesting individual access.")
            do {
                try await center.requestAuthorization(for: .individual)
            } catch {
                refresh()
                log("Access failed: error \((error as NSError).code)")
                return false
            }
            refresh()
            guard !cancelled, !Task.isCancelled else { log("Lock cancelled."); return false }
            guard approved else {
                log("Access unavailable. Check Settings and retry.")
                return false
            }
        }
        return true
    }

    func lock(minutes: Int? = nil) async {
        issue = nil
        refresh()
        log(sticker?.setupComplete == true ? "Lock requested." : "Recovery test lock requested.")
        guard canEdit, sticker != nil else { log("Lock unavailable."); return }
        recoveryWorked = false
        guard await authorise(), canEdit else {
            issue = "Couldn’t start the lock. Check Screen Time permission."
            return
        }
        log("Requesting app and website shields.")
        do {
            if let minutes, sticker?.setupComplete == true {
                let end = Date.now.addingTimeInterval(Double(minutes) * 60)
                try Monitoring.wake(at: end, manual: true)
                plan = try ScheduleStore.update(.timed(end))
            } else if sticker?.setupComplete == false {
                plan = try ScheduleStore.update(.lock)
            } else {
                return
            }
            updateSummary()
        } catch {
            issue = "Couldn’t save the lock. Please retry."
        }
        refresh()
        if state != .configured {
            log("Could not confirm both settings. Use your sticker or code.")
        }
    }

    private func save(_ value: Sticker) -> Bool {
        do {
            var directory = file.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var options = URLResourceValues()
            options.isExcludedFromBackup = true
            try directory.setResourceValues(options)
            try JSONEncoder().encode(value).write(to: file, options: [.atomic, .completeFileProtection])
            sticker = value
            recoveryWorked = false
            return true
        } catch {
            log("Could not save sticker. Try again before locking.")
            return false
        }
    }

    func register(_ key: Sticker) -> Bool {
        refresh()
        guard canEdit, !key.setupComplete else { return false }
        let replacing = sticker != nil
        var ready = key
        ready.setupComplete = true
        guard save(ready) else { return false }
        testCode = nil
        log(replacing ? "Sticker and recovery code replaced." : "Sticker and recovery code saved.")
        return true
    }

    func startRecoveryGuide(code: String) {
        refresh()
        guard canEdit, var key = sticker, key.accepts(code: code) else { return }
        key.setupComplete = false
        if save(key) { testCode = code }
        else { issue = "Couldn’t start the test. Your sticker is saved." }
    }

    func finishRecoveryGuide() {
        refresh()
        guard canEdit, var key = sticker, !key.setupComplete else { return }
        key.setupComplete = true
        if save(key) {
            testCode = nil
            issue = nil
        } else { issue = "Couldn’t finish setup. Try again." }
    }

    func scan(_ identity: Data) -> String? {
        loadStickerIfNeeded()
        refresh()
        guard shielded, hasReason, sticker?.matches(identity) == true else {
            log("Unlock rejected. No match for active lock.")
            return "Sticker does not match the active lock."
        }
        log("Unlock sticker matched.")
        clear()
        return shielded ? "Could not unlock. Try again or use recovery." : nil
    }

    func recover(_ code: String) -> Bool {
        loadStickerIfNeeded()
        refresh()
        guard shielded, hasReason, sticker?.accepts(code: code) == true else {
            log("Recovery code rejected.")
            return false
        }
        log("Recovery code accepted.")
        clear()
        recoveryWorked = !shielded && sticker?.setupComplete == false
        if recoveryWorked { testCode = nil }
        return !shielded
    }

    func manualUnlock() {
        log("Manual setup unlock requested.")
        guard !storageError, !plan.scheduled, sticker?.setupComplete != true else { return }
        clear()
    }

    private func clear() {
        cancelled = true
        issue = nil
        log("Clearing app and website shields.")
        do {
            plan = try ScheduleStore.update(.unlock, reason: unlockReason, sessionID: plan.current?.id)
            unlockReason = ""
            updateSummary()
        } catch {
            store.clearAllSettings()
            issue = "Your schedule could not be updated. Check access before continuing."
        }
        refresh()
        if store.shield.applicationCategories != nil || store.shield.webDomainCategories != nil {
            log("Settings still present. Revoke thip’s Screen Time access.")
        } else {
            log("thip’s shield settings are clear.")
        }
    }

    private func log(_ message: String) {
        ActivityLog.shared.record(message)
    }
}
