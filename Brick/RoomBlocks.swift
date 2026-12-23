import Combine
import FamilyControls
import HitherKit
import ManagedSettings
import SwiftUI

@MainActor
final class RoomBlocks: ObservableObject {
    let monitor = RoomMonitor()
    @Published private(set) var selections: [UUID: Set<ApplicationToken>]
    @Published private(set) var activeRoomID: UUID?
    private let store = ManagedSettingsStore(named: .init("thip.rooms"))
    private let key = "roomBlocks.selections"
    private var approved = false
    private var testing = false
    private var learningEnabled = false
    private var learning = RoomLearning()
    private var habitRooms = Set<UUID>()
    @Published private(set) var detectedRoom: UUID?

    func setLearning(_ enabled: Bool) {
        guard learningEnabled != enabled else { return }
        learningEnabled = enabled
        learning = RoomLearning()
        sync()
    }

    func learningSample(_ reading: RoomReading) -> Bool {
        guard learningEnabled, !testing, !monitor.rooms.busy, !monitor.rooms.active,
              (0...2).contains(-reading.timestamp.timeIntervalSinceNow) else { return false }
        let levels = reading.bluetoothLevels
        guard learning.observe(levels, at: reading.timestamp,
                               confirmed: Self.confirmedRoom(reading, at: Date()) != nil,
                               unknown: reading.candidate == nil && reading.room == nil,
                               stationary: reading.moving == false) else { return false }
        let defaults = UserDefaults.standard
        let now = Date()
        let previous = defaults.array(forKey: "roomLearning.times") as? [Date] ?? []
        let today = previous.filter { Calendar.current.isDateInToday($0) }
        guard today.count < 2, now.timeIntervalSince(previous.last ?? .distantPast) >= 4 * 3600 else { return false }
        let patterns = defaults.data(forKey: "roomLearning.patterns").flatMap {
            try? JSONDecoder().decode([RoomLearning.Levels].self, from: $0)
        } ?? []
        guard patterns.allSatisfy({ RoomLearning.changed($0, levels) }) else { return false }
        defaults.set(today + [now], forKey: "roomLearning.times")
        defaults.set(try? JSONEncoder().encode(patterns + [levels]), forKey: "roomLearning.patterns")
        return true
    }

    func monitorHabits(_ plan: Schedule) {
        let ids = Set((plan.habits ?? []).filter { plan.eligible($0) }.compactMap(\.roomID))
        guard ids != habitRooms else { return }
        habitRooms = ids
        sync()
    }
    private var presence = RoomPresence()
    private var observations = Set<AnyCancellable>()

    init() {
        selections = [:]
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([UUID: Set<ApplicationToken>].self, from: data) {
            selections = saved
        }
        // A previous run may have ended while the phone was still in the room.
        applyShields()
        monitor.$reading.sink { [weak self] reading in self?.updatePresence(reading) }
            .store(in: &observations)
        monitor.$locations.combineLatest(monitor.$radio)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.sync() }
            .store(in: &observations)
    }

    func setApproved(_ approved: Bool) {
        self.approved = approved
        sync()
    }

    func setTesting(_ enabled: Bool) {
        testing = enabled
        sync()
    }

    func save(_ apps: Set<ApplicationToken>, for id: UUID) throws {
        var updated = selections
        updated[id] = apps.isEmpty ? nil : apps
        UserDefaults.standard.set(try JSONEncoder().encode(updated), forKey: key)
        selections = updated
        sync()
    }

    private func sync() {
        let rooms = monitor.locations.filter(\.calibrated)
        if !approved || monitor.radio != "On" || !rooms.contains(where: { $0.id == presence.roomID }) {
            presence = RoomPresence()
        }
        applyShields()

        if testing || (learningEnabled && !rooms.isEmpty) || (approved && rooms.contains(where: { habitRooms.contains($0.id) || selections[$0.id]?.isEmpty == false })) {
            monitor.start()
        } else {
            monitor.stop()
        }
    }

    private func updatePresence(_ reading: RoomReading?) {
        // HitherKit pauses when iOS suspends monitoring. Keep the last known
        // policy until fresh evidence arrives so switching apps keeps the block.
        guard approved, !testing, let reading else { return }
        let now = Date()
        presence.update(confirmed: Self.confirmedRoom(reading, at: now)?.id, at: now, holdFor: Double(monitor.windowSeconds + 4))
        applyShields()
    }

    static func confirmedRoom(_ reading: RoomReading, at now: Date) -> RoomInfo? {
        let age = now.timeIntervalSince(reading.timestamp)
        guard (0...2).contains(age), let room = reading.room, room.calibrated,
              room.id == reading.candidate?.id, reading.dwell >= 2 else { return nil }
        return room
    }

    private func applyShields() {
        let detected = testing || habitRooms.isEmpty ? nil : presence.roomID
        if detectedRoom != detected { detectedRoom = detected }
        let apps = presence.roomID.flatMap { selections[$0] } ?? []
        let tokens = apps.isEmpty ? nil : apps
        if store.shield.applications != tokens { store.shield.applications = tokens }
        let active = tokens == nil ? nil : presence.roomID
        if activeRoomID != active { activeRoomID = active }
    }
}

struct RoomAppPicker: View {
    @ObservedObject var blocks: RoomBlocks
    let room: RoomInfo
    @State private var showingPicker = false
    @State private var selection = FamilyActivitySelection(includeEntireCategory: true)
    @State private var issue: String?

    private var savedApps: Set<ApplicationToken> { blocks.selections[room.id] ?? [] }

    var body: some View {
        Button {
            issue = nil
            selection = FamilyActivitySelection(includeEntireCategory: true)
            selection.applicationTokens = savedApps
            showingPicker = true
        } label: {
            LabeledContent {
                Text("\(savedApps.count) selected")
            } label: {
                Label(room.name, systemImage: room.houseIcon)
            }
        }
        .familyActivityPicker(headerText: "Choose apps to block in \(room.name).",
                              isPresented: $showingPicker, selection: $selection)
        .onChange(of: selection) { _, next in
            // Screen Time can include domains and categories alongside individual apps.
            let apps = next.applicationTokens
            if apps.isEmpty && (!next.categoryTokens.isEmpty || !next.webDomainTokens.isEmpty) {
                issue = "Expand a category and choose individual apps."
                return
            }
            if apps != savedApps { save(apps) }
        }
        .swipeActions {
            if !savedApps.isEmpty {
                Button("Clear selection", role: .destructive) { save([]) }
            }
        }
        if let issue { Text(issue).font(.footnote).foregroundStyle(.red) }
    }

    private func save(_ apps: Set<ApplicationToken>) {
        do {
            try blocks.save(apps, for: room.id)
            issue = nil
        } catch {
            issue = "Couldn’t save the apps for \(room.name). Try again."
        }
    }
}
