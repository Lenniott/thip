import SwiftUI

struct RoomsView: View {
    @ObservedObject var model: RoomMonitor
    @ObservedObject var tracker: RoomTracker
    @State private var centre = true
    @State private var clearTests = false
    @State private var naming = false
    @State private var area = Area.unspecified
    @State private var name = ""
    @State private var editing: UUID?
    @State private var centresOnly = false
    @State private var deleting: Room?
    @State private var doorwayRoom: Room?
    @State private var doorwayName = ""

    var body: some View {
        NavigationStack {
            List {
                if model.radio != "On" { BluetoothSection(model: model) }
                if let message = tracker.message {
                    Section { Text(message).foregroundStyle(.secondary) }
                }
                if tracker.failed {
                    Button("Reload rooms") { tracker.reload() }
                } else if tracker.active {
                    walk
                } else if tracker.busy {
                    ProgressView("Updating rooms")
                } else {

                    Picker("Capture mode", selection: $centre) {
                        Text("Stationary").tag(true)
                        Text("Walking").tag(false)
                    }.pickerStyle(.segmented)
                    if centre {
                        Section {
                            Text("Save a centre reading in each room. Floor, overhead and doorway readings are optional.")
                            SensorAccess(sensors: tracker.sensors)
                        } footer: {
                            Text("Location is optional. Precise Location enables Wi-Fi identification. Coordinates and Wi-Fi IDs stay on this iPhone.")
                        }
                    }
                    if centre ? tracker.rooms.contains(where: { $0.centre != nil }) : tracker.ready { recognition }
                    if tracker.rooms.isEmpty {
                        Section {
                            VStack(alignment: .leading, spacing: 12) {
                                Image(systemName: "figure.walk").font(.largeTitle).foregroundStyle(.tint)
                                Text("Teach this app a room").font(.title2.bold())
                                Text(centre ? "Add the first room for your new calibration." : "Name the room you’re in, then walk around for a minute.")
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 10)
                        }
                    }
                    Section {
                        ForEach(tracker.rooms) { room in row(room) }
                        Button("Add room", systemImage: "plus.circle.fill") {
                            area = .unspecified
                            editing = nil
                            name = ""
                            naming = true
                        }
                    } footer: {
                        Text("Room names and recordings stay on this iPhone. Stationary captures and walks are saved separately.")
                    }
                    if !centre && tracker.ready && !tracker.rooms.contains(where: { $0.outside }) {
                        Section {
                            Button("Learn outside these rooms", systemImage: "door.left.hand.open") {
                                tracker.saveName("Outside saved rooms", outside: true)
                            }
                        } footer: {
                            Text("Optional. Walk through a hallway or other area outside the rooms you’ve taught this app.")
                        }
                    }
                }
            }
            .navigationTitle("Rooms")
            .toolbar {
                if tracker.testCount > 0 && !tracker.busy && !tracker.active {
                    Menu {
                        Button("Delete check recordings (\(tracker.testCount))", role: .destructive) { clearTests = true }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
            .confirmationDialog("Delete all room check recordings? Training walks and diagnostic logs are kept.", isPresented: $clearTests, titleVisibility: .visible) {
                Button("Delete recordings", role: .destructive) { tracker.clearTests() }
            }
            .sheet(isPresented: $naming) {
                NavigationStack {
                    Form {
                        Picker("Floor", selection: $area) {
                            ForEach(Area.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        TextField("Room name", text: $name)
                        if let message = tracker.message { Text(message) }
                        Button("Save") {
                            tracker.saveName(name, id: editing, area: area) { naming = false }
                        }.disabled(area == .unspecified || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || tracker.busy)
                    }
                    .navigationTitle(editing == nil ? "Add room" : "Edit room")
                }
            }
            .alert("Name the doorway", isPresented: Binding(get: { doorwayRoom != nil },
                set: { if !$0 { doorwayRoom = nil } }), presenting: doorwayRoom) { room in
                TextField("Doorway to hall", text: $doorwayName)
                Button("Cancel", role: .cancel) {}
                Button("Start") {
                    tracker.start(room, stationary: true, position: .doorway,
                                  doorway: doorwayName.trimmingCharacters(in: .whitespacesAndNewlines))
                }
                .disabled(doorwayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .confirmationDialog(centresOnly ? "Delete centre recordings? Walks and room checks are kept." : "Delete this room, its centres and its walks?", isPresented: Binding(
                get: { deleting != nil }, set: { if !$0 { deleting = nil } }
            ), titleVisibility: .visible, presenting: deleting) { room in
                if centresOnly {
                    Button("Delete centres", role: .destructive) { tracker.clearCentres(room.id) }
                } else {
                    Button("Delete \(room.name)", role: .destructive) { tracker.delete(room.id) }
                }
            }
        }
    }

    private var canWalk: Bool { model.radio == "On" }

    private func row(_ room: Room) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(room.name, systemImage: room.outside ? "door.left.hand.open" : "house")
                    .font(.headline)
                Spacer()
                Menu {
                    if !room.outside {
                        Button("Edit name and floor", systemImage: "pencil") {
                            area = room.area ?? .unspecified
                            editing = room.id
                            name = room.name
                            naming = true
                        }
                    }
                    if (room.points ?? []).contains(where: { $0.position == nil || $0.position == .centre }) {
                        Button("Delete centre recordings", role: .destructive) { centresOnly = true; deleting = room }
                    }
                    Button("Delete room", systemImage: "trash", role: .destructive) { centresOnly = false; deleting = room }
                } label: { Image(systemName: "ellipsis.circle").padding(4) }
                .accessibilityLabel("Manage \(room.name)")
            }
            if centre {
                let points = (room.points ?? []).filter { $0.connectedRoom == nil }
                if points.count < RoomStore.pointLimit {
                    ForEach(RoomPosition.allCases) { position in
                        let saved = points.filter { $0.position == position }
                        Button {
                            if position == .doorway {
                                doorwayName = ""
                                doorwayRoom = room
                            } else {
                                tracker.start(room, stationary: true, position: position)
                            }
                        } label: {
                            HStack {
                                Text(position.title)
                                Spacer()
                                if !saved.isEmpty {
                                    Text("\(saved.count) saved").foregroundStyle(.secondary)
                                }
                            }
                        }
                        .buttonStyle(.borderless)
                        .disabled(!canWalk)
                        if position == .doorway {
                            ForEach(saved) { point in
                                if let doorway = point.doorway {
                                    Text(doorway).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                } else { Text("12 position readings saved. Storage full.") }
            } else {
                if let last = room.walks.last {
                    Text(room.ready ? "Last walked \(last.date.formatted(date: .abbreviated, time: .shortened))"
                         : "\(room.walks.count) passes saved · still learning")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                let action = room.walks.isEmpty ? "Start walk · 1 min" :
                    (room.walks.count < 3 ? "Continue walk · \((3 - room.walks.count) * 20)s" : "Add a walk · 20s")
                if room.walks.count >= RoomStore.walkLimit {
                    Text("60 passes saved. Delete and recreate this room to relearn it.")
                } else {
                    Button(action, systemImage: "figure.walk") { tracker.start(room) }
                        .buttonStyle(.bordered).disabled(!canWalk)
                }
            }
        }.padding(.vertical, 6)
    }

    private var walk: some View {
        Section {
            VStack(alignment: .leading, spacing: 14) {
                Text(tracker.current?.name ?? "Checking your room").font(.title.bold())
                if let position = tracker.position {
                    Text(position.instruction)
                    Text("A vibration signals the start and end of the reading.")
                } else if tracker.stationary {
                    Text("Hold the phone still for 30 seconds. Keep it facing the same way as your first capture.")
                    SensorAccess(sensors: tracker.sensors)
                } else if let room = tracker.current {
                    Text(room.walks.count < 3 ? "Pass \(room.walks.count + 1) of 3" : "Refreshing this room")
                    Text("Walk naturally. Try a different part of the room on each pass.")
                } else {
                    Text("Stay in one room while this app checks for a match.")
                }
                ProgressView(value: Double(max(0, min(tracker.seconds, tracker.duration))), total: Double(tracker.duration))
                Text(tracker.seconds < 0 ? "Get ready · \(-tracker.seconds)s" :
                     tracker.pausedAt != nil ? "Paused" : "\(max(0, tracker.duration - tracker.seconds)) seconds left")
                    .monospacedDigit().foregroundStyle(.secondary)
            }.padding(.vertical)
            if !tracker.stationary && tracker.current != nil {
                if tracker.pausedAt == nil {
                    Button("Pause", systemImage: "pause") { tracker.pause() }
                } else {
                    Button("Resume", systemImage: "play") { tracker.resume() }.disabled(!canWalk)
                }
            }
            Button("Stop", role: .destructive) { tracker.stop(tracker.stationary ? "Stationary capture cancelled." : "Stopped. Completed passes are saved.") }
        } footer: {
            Text("Keep this app open. Each completed training pass saves automatically.")
        }
    }

    private var recognition: some View {
        Section {
            if tracker.stationary == centre, let result = tracker.result {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tracker.rooms.first { $0.id == result.room }?.name ?? "Unknown").font(.title.bold())
                    if let walk = tracker.walkComparison {
                        Text("Walking model · " + (tracker.rooms.first { $0.id == walk.room }?.name ?? "Unknown"))
                    }
                    Text("Last check · \(result.detail)").foregroundStyle(.secondary)
                }
                if tracker.confirmed {
                    Label("Feedback recorded", systemImage: "checkmark")
                } else {
                    Menu("Which room were you in?") {
                        ForEach(tracker.rooms.filter { !$0.outside }) { room in
                            Button(room.name) { tracker.confirm(room.id) }
                        }
                        Button("Outside saved rooms") { tracker.confirm(tracker.rooms.first { $0.outside }?.id) }
                    }
                }
            }
            if tracker.testCount < RoomStore.testLimit {
                Button(centre ? "Check my room · 30s" : "Check my room · 20s", systemImage: "location.viewfinder") { tracker.start(nil, stationary: centre) }
                    .buttonStyle(.borderedProminent).disabled(!canWalk)
            } else {
                Text("30 checks saved. Clear check recordings to run another.")
            }
        } footer: {
            Text(centre ? "Both models use the same Bluetooth readings. Other sensors are recorded for analysis only." : "Checks use a fresh walk. Feedback helps evaluate accuracy without changing what this app learned.")
        }
    }
}

private struct SensorAccess: View {
    @ObservedObject var sensors: PointSensors

    var body: some View {
        if sensors.access == "Not requested" {
            Button("Allow location while using this app") { sensors.request() }
        } else {
            LabeledContent("Location access", value: sensors.access)
        }
        if !sensors.status.isEmpty {
            DisclosureGroup("Sensor status") {
                ForEach(["wifi", "location", "motion", "magnetic", "barometer"], id: \.self) { key in
                    LabeledContent(key == "wifi" ? "Wi-Fi" : key.capitalized, value: sensors.status[key] ?? "Unknown")
                }
            }
        }
    }
}
