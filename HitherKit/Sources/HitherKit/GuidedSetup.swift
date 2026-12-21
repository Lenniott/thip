import SwiftUI

private struct CaptureTarget: Identifiable {
    let id = UUID()
    var room: Room?
    var destination: Room?
}

struct GuidedSetup: View {
    @ObservedObject var model: RoomMonitor
    @ObservedObject var tracker: RoomTracker
    @Environment(\.dismiss) private var dismiss
    @AppStorage("HitherKit.spatialCalibration.floorSpacingMetres") private var spacing = 0.0
    @AppStorage("HitherKit.setup.singleFloor") private var singleFloor = false
    @State private var target: CaptureTarget?
    @State private var measuring = false
    @State private var manual = false
    @State private var from: UUID?
    @State private var to: UUID?

    private var rooms: [Room] { tracker.rooms.filter { !$0.outside } }
    private var unavailable: Bool { tracker.active || tracker.busy || model.roomScanning }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if tracker.failed {
                        Text(tracker.message ?? "Couldn’t load rooms.")
                        Button("Reload rooms") { tracker.reload() }
                    } else if tracker.busy {
                        ProgressView("Updating rooms")
                    } else if unavailable {
                        Text("Finish the current recording to continue setup.")
                    } else {
                        primary("Add room") { target = CaptureTarget() }
                        Text("Choose a floor, name the room and take one waist-height reading.").font(.subheadline)
                    }
                }
                if !rooms.isEmpty {
                    Section {
                        ForEach(rooms) { room in
                            Button {
                                target = CaptureTarget(room: room)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(room.name).font(.headline)
                                    Text("\(room.area?.rawValue ?? "Choose floor") · \(room.centre == nil ? "No centre reading" : "Centre recorded")")
                                        .foregroundStyle(.secondary).font(.subheadline)
                                }
                            }
                            .disabled(unavailable || tracker.failed)
                        }
                    } header: { Text("Rooms · \(rooms.count)") } footer: { Text("Tap a room to edit its floor or name, or to take another reading.") }
                    Button("Done") { dismiss() }
                    if rooms.count > 1 {
                        DisclosureGroup("Optional doorway recordings") {
                            doorwaySetup
                        }
                    }
                }
                Section {
                    if FloorHeight.accepts(spacing) {
                        LabeledContent("Floor height", value: String(format: "%.2f m", spacing))
                    }
                    Button("Measure distance between floors") { measuring = true }
                    Button("Manage rooms and manual recordings") { manual = true }
                }.disabled(unavailable)
            }
            .navigationTitle("Room setup")
            .sheet(isPresented: $manual) { RoomsView(model: model, tracker: tracker).interactiveDismissDisabled(tracker.active) }
            .sheet(isPresented: $measuring) {
                FloorCalibrationView(sweep: false, rejected: { value, times in
                    recordHeight(value, times: times, accepted: false)
                }) { value, times in
                    spacing = value
                    singleFloor = false
                    recordHeight(value, times: times, accepted: true)
                }
            }
            .fullScreenCover(item: $target) { item in
                PositionGuide(model: model, tracker: tracker, target: item)
            }
        }
    }

    private func recordHeight(_ value: Double, times: [Double], accepted: Bool) {
        model.record(accepted ? "watch.heightCalibration" : "watch.heightCalibrationRejected",
                     ["kind": "floors", accepted ? "metres" : "changeMetres": String(value),
                      "firstSeconds": String(times[0]), "secondSeconds": String(times[1])])
    }

    private func connected(_ room: Room, _ other: Room) -> Bool {
        (room.points ?? []).contains { $0.connectedRoom == other.id && $0.position == .doorway }
    }

    @ViewBuilder private var doorwaySetup: some View {
        Text("Stand in a doorway and choose the rooms on either side. Record each opening once.")
        Picker("From", selection: $from) {
            Text("Choose room").tag(UUID?.none)
            ForEach(rooms) { Text($0.name).tag(Optional($0.id)) }
        }
        Picker("To", selection: $to) {
            Text("Choose room").tag(UUID?.none)
            ForEach(rooms.filter { $0.id != from }) { Text($0.name).tag(Optional($0.id)) }
        }
        .onChange(of: from) { _, id in if to == id { to = nil } }
        if let a = rooms.first(where: { $0.id == from }), let b = rooms.first(where: { $0.id == to }), a.id != b.id {
            if connected(a, b) || connected(b, a) {
                Label("Doorway recorded", systemImage: "checkmark.circle")
            } else {
                primary("Record doorway") { target = CaptureTarget(room: a, destination: b) }
            }
        }
    }

    private func primary(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).frame(maxWidth: .infinity).padding(.vertical, 6) }
            .buttonStyle(.borderedProminent)
    }
}

private struct PositionGuide: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @ObservedObject var model: RoomMonitor
    @ObservedObject var tracker: RoomTracker
    let target: CaptureTarget
    @State private var name = ""
    @State private var area = Area.unspecified
    @State private var discard = false
    private var doorway: Bool { target.destination != nil }
    @State private var extraHeights = false
    private var canRecordHeights: Bool {
        guard let floor = area.floor else { return false }
        return !tracker.rooms.contains { $0.area?.floor == floor && $0.hasHeightPair }
    }
    private var positions: [RoomPosition] {
        if doorway { return [.doorway, .floor, .overhead] }
        return extraHeights && canRecordHeights ? [.centre, .floor, .overhead] : [.centre]
    }
    private var valid: Bool { doorway || (!cleanedName.isEmpty && !duplicate && area != .unspecified) }

    private var index: Int { tracker.readings.count }
    private var cleanedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var duplicate: Bool {
        tracker.rooms.contains { $0.id != target.room?.id && $0.name.localizedCaseInsensitiveCompare(cleanedName) == .orderedSame }
    }
    private var full: Bool {
        (target.room?.points ?? []).filter { $0.connectedRoom == target.destination?.id }.count + positions.count > RoomStore.pointLimit
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if let a = target.room, let b = target.destination {
                        Text("\(a.name) ↔ \(b.name)").font(.headline)
                    }
                    if !doorway && index == 0 && !tracker.active && !tracker.busy {
                        Picker("Floor", selection: $area) {
                            ForEach(Area.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }.pickerStyle(.menu)
                        TextField("Room name", text: $name).textFieldStyle(.roundedBorder)
                        if duplicate { Text("Choose a unique room name.") }
                        if let existing = target.room {
                            Button("Save name and floor") {
                                tracker.saveName(cleanedName, id: existing.id, area: area) { dismiss() }
                            }.disabled(!valid)
                        }
                        if canRecordHeights {
                            Toggle("Also record floor and overhead here", isOn: $extraHeights)
                            Text("Optional. One room on this floor is enough.").font(.footnote)
                        } else if area.floor != nil {
                            Text("Floor and overhead readings already saved on this floor.").font(.footnote)
                        }
                    }
                    HStack {
                        ForEach(Array(positions.enumerated()), id: \.offset) { offset, position in
                            VStack(alignment: .leading) {
                                Capsule().fill(offset <= index ? Color.accentColor : Color.secondary.opacity(0.2)).frame(height: 5)
                                Text(["Waist", "Floor", "Overhead"][offset]).font(.subheadline.bold())
                            }.foregroundStyle(offset == index ? Color.primary : Color.secondary)
                        }
                    }
                    if full {
                        Text("This spot is full. Manage recordings in Room setup.")
                    } else if tracker.failed {
                        Text(tracker.message ?? "Couldn’t save the recording.")
                        Button("Reload rooms") { tracker.reload() }
                    } else if tracker.busy {
                        ProgressView("Saving readings")
                    } else if index < positions.count {
                        capture
                    } else {
                        review
                    }
                }.padding(24)
            }
            .navigationTitle(doorway ? "Record doorway" : "Record room")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if index > 0 || tracker.active { discard = true } else { dismiss() }
                    }.disabled(tracker.busy)
                }
            }
            .confirmationDialog("Discard this unfinished set?", isPresented: $discard, titleVisibility: .visible) {
                Button("Discard readings", role: .destructive) { dismiss() }
            }
        }
        .onAppear {
            name = target.room?.name ?? ""
            area = target.room?.area ?? .unspecified
        }
        .onDisappear { tracker.leaveGuide() }
        .onChange(of: phase) { _, next in
            if next == .background && !tracker.busy { tracker.leaveGuide(); dismiss() }
        }
    }

    @ViewBuilder private var capture: some View {
        let position = positions[index]
        let location = doorway ? "in the doorway" : "in the centre of the room"
        Image(systemName: ["figure.stand", "arrow.down.to.line", "arrow.up.to.line"][index])
            .font(.system(size: 56)).foregroundStyle(.tint)
        if tracker.active {
            let remaining = tracker.seconds < 0 ? -tracker.seconds : tracker.duration - tracker.seconds
            Text(tracker.seconds < 0 ? "Get ready" : "Hold still").font(.largeTitle.bold())
            Text("\(max(0, remaining)) s").font(.system(size: 54, weight: .bold, design: .rounded)).monospacedDigit()
            Text(tracker.seconds < 0 ? "Move the phone into position now." : "Keep the phone still until it vibrates.")
            Button("Stop and retry") { tracker.stop("Ready to retry this position.") }
        } else {
            Text(["Waist height", "On the floor", "Above your head"][index]).font(.largeTitle.bold())
            Text(["Stand \(location) and hold the phone at your waist.",
                  "Stay \(location). Tap below, then place the phone flat on the floor.",
                  "Stay \(location). Tap below, then raise the phone above your head."][index])
            Text("You have \(position.preparationSeconds) seconds to get ready. Hold still for \(RoomPosition.seconds) seconds until the second vibration.")
                .foregroundStyle(.secondary)
            if model.radio != "On" { BluetoothSection(model: model) }
            if let message = tracker.message { Text(message).foregroundStyle(.secondary) }
            Button {
                tracker.startGuided(position, destination: target.destination?.id)
            } label: {
                Text(["Start waist reading", "Start floor reading", "Start overhead reading"][index])
                    .frame(maxWidth: .infinity).padding(.vertical, 10)
            }.buttonStyle(.borderedProminent).disabled(model.radio != "On" || !valid)
        }
    }

    @ViewBuilder private var review: some View {
        Text(index == 1 ? "Room captured" : "Three readings captured").font(.title.bold())
        if !doorway { Text("\(cleanedName) · \(area.rawValue)") }
        if tracker.readings.contains(where: { $0.summary().levels.count < 3 }) {
            Text("One position had few Bluetooth signals. Its sensor readings will still be saved.")
        }
        Button {
            var room = target.room ?? Room(name: cleanedName)
            if !doorway { room.name = cleanedName; room.area = area }
            tracker.saveGuided(room) { dismiss() }
        } label: {
            Text(doorway ? "Save doorway" : "Save room").frame(maxWidth: .infinity).padding(.vertical, 10)
        }.buttonStyle(.borderedProminent).disabled(!valid)
    }
}
