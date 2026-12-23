import HitherKit
import SwiftUI

private let roomTypes = [
    "Bathroom", "Toilet", "Bedroom", "Single bedroom", "Kitchen", "Lounge",
    "Study", "Dining", "Laundry", "Conservatory", "Office", "Meeting room",
    "Reception", "Custom"
]

private let houseFloors: [Area] = [.basement, .ground, .upper, .second, .third]

private func roomIcon(_ kind: String) -> String {
    switch kind {
    case "Bathroom": "bathtub"
    case "Toilet": "toilet"
    case "Bedroom": "bed.double"
    case "Single bedroom": "bed.double.fill"
    case "Kitchen": "cooktop"
    case "Lounge": "sofa"
    case "Study": "lamp.desk"
    case "Dining": "fork.knife"
    case "Laundry": "washer"
    case "Conservatory": "leaf"
    case "Office": "desktopcomputer"
    case "Meeting room": "person.3"
    case "Reception": "bell"
    case "Hallway": "door.left.hand.open"
    case "Landing": "stairs"
    case "Custom": "pencil"
    default: "house"
    }
}

extension RoomInfo {
    var houseIcon: String { roomIcon(kind ?? name) }
}

private enum HouseStep {
    case welcome, tiles, floor, recording, captured, review, apps, walk
}

struct HouseSetup: View {
    @ObservedObject private var blocks: RoomBlocks
    @ObservedObject private var monitor: RoomMonitor
    @ObservedObject private var tracker: RoomTracker
    @ObservedObject private var restrictions: Restrictions
    @Environment(\.dismiss) private var dismiss
    @State private var step: HouseStep = .welcome
    @State private var floor: Area?
    @State private var pendingKind: String?
    @State private var lastEntry: RoomInfo?
    @State private var addingReading: RoomInfo?
    @State private var editing: RoomInfo?
    @State private var removing: RoomInfo?
    @State private var newName = ""
    @State private var issue: String?

    init(blocks: RoomBlocks, restrictions: Restrictions) {
        self.blocks = blocks
        self.restrictions = restrictions
        monitor = blocks.monitor
        tracker = blocks.monitor.rooms
    }

    private var recorded: [RoomInfo] { monitor.locations.filter(\.calibrated) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if tracker.failed {
                    ContentUnavailableView("Couldn’t load rooms", systemImage: "exclamationmark.triangle",
                                           description: Text(tracker.message ?? ""))
                    Button("Try again") {
                        step = .welcome
                        tracker.reload()
                    }.disabled(tracker.busy)
                } else {
                    content
                }
                if let issue { Text(issue).foregroundStyle(.red).font(.footnote).padding() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(step == .walk ? "" : "House setup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if step != .walk && step != .recording {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }.disabled(tracker.busy)
                    }
                }
            }
            .alert("Rename room", isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } }),
                   presenting: editing) { room in
                TextField("Room name", text: $newName)
                Button("Save") { tracker.rename(room.id, to: newName) }
                Button("Cancel", role: .cancel) {}
            }
            .confirmationDialog("Remove \(removing?.name ?? "room")?",
                                isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                                titleVisibility: .visible, presenting: removing) { room in
                Button("Remove", role: .destructive) { tracker.delete(room.id) }
            }
            .sheet(item: $addingReading) { room in
                RoomCapture(monitor: monitor, tracker: tracker, name: room.name,
                            area: room.area, correctionID: room.id,
                            cancel: { addingReading = nil }) { _ in
                    addingReading = nil
                }
                .interactiveDismissDisabled(tracker.busy)
            }
            .onChange(of: monitor.locations) { previous, entries in
                let ids = Set(entries.map(\.id))
                for room in previous where !ids.contains(room.id) && blocks.selections[room.id] != nil {
                    do { try blocks.save([], for: room.id) }
                    catch { issue = "Couldn’t clear the saved app choices." }
                }
                if step == .tiles && entries.count > previous.count { lastEntry = entries.last }
                if let lastEntry, !ids.contains(lastEntry.id) { self.lastEntry = nil }
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .welcome:
            if tracker.busy {
                ProgressView()
            } else if monitor.locations.isEmpty {
                VStack(spacing: 18) {
                    Text("Record your home").font(.largeTitle.bold())
                    Text("Tap each room’s tile as you reach it and hold still for eight seconds.")
                        .foregroundStyle(.secondary)
                    Image(systemName: "house").font(.system(size: 56)).foregroundStyle(.tint).padding()
                    Spacer()
                    primary("Start recording") {
                        monitor.requestBluetoothAccess()
                        step = .tiles
                    }
                }.multilineTextAlignment(.center).padding()
            } else {
                review
            }
        case .tiles:
            tiles
        case .floor:
            List {
                Section("Which floor are you on?") {
                    ForEach(houseFloors, id: \.self) { area in
                        Button(area.rawValue) {
                            floor = area
                            if let pendingKind { start(pendingKind, on: area) }
                            else { step = .tiles }
                        }
                    }
                }
                Button("Back to room tiles") { pendingKind = nil; step = .tiles }
            }
        case .recording:
            if let pendingKind, let floor {
                RoomCapture(monitor: monitor, tracker: tracker, name: pendingKind, area: floor,
                            cancel: { step = .tiles }) { room in
                    lastEntry = room
                    step = .captured
                }
            }
        case .captured:
            VStack(spacing: 18) {
                Text("Room captured").font(.largeTitle.bold())
                Text("\(lastEntry?.name ?? "") · \(floor?.rawValue ?? "")")
                Image(systemName: "checkmark.circle").font(.system(size: 56)).foregroundStyle(.tint)
                Text("Add another reading from a different spot, or move to the next room.")
                Spacer()
                if let lastEntry {
                    Button("Add a reading") { addingReading = lastEntry }
                        .buttonStyle(.bordered).controlSize(.large)
                }
                primary("Next room") { step = .tiles }
            }.padding().multilineTextAlignment(.center)
        case .review:
            review
        case .apps:
            apps
        case .walk:
            RoomTestWalk(blocks: blocks, monitor: monitor, tracker: tracker) { step = .apps }
        }
    }

    private func primary(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
        }.buttonStyle(.borderedProminent).controlSize(.large)
    }

    private func choose(_ kind: String) {
        pendingKind = kind
        if let floor { start(kind, on: floor) }
        else { step = .floor }
    }

    private func start(_ kind: String, on area: Area) {
        if kind == "Hallway" || kind == "Landing" {
            tracker.addConnector(kind: kind, area: area)
            step = .tiles
        } else {
            step = .recording
        }
    }

    private var tiles: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(lastEntry == nil ? "Which room are you in?" : "Which room is next?")
                    .font(.largeTitle.bold())
                if let lastEntry {
                    Text(lastEntry.name + (lastEntry.connector ? " marked" : " recorded"))
                        .foregroundStyle(.secondary)
                }
                if let floor { Text(floor.rawValue).foregroundStyle(.secondary) }
                tileSection("Rooms", items: roomTypes, action: choose)
                tileSection("Connector rooms", items: ["Hallway", "Landing"], action: choose)
                if floor != nil || !monitor.locations.isEmpty {
                    Text("Recording").font(.headline)
                    LazyVGrid(columns: columns) {
                        if floor != nil {
                            tile("Change floor", icon: "stairs") { pendingKind = nil; step = .floor }
                        }
                        if !monitor.locations.isEmpty {
                            tile("Finish recording", icon: "checkmark") { step = .review }
                        }
                    }
                }
            }.padding()
        }.disabled(tracker.busy)
    }

    private var columns: [GridItem] { Array(repeating: GridItem(.flexible()), count: 3) }

    private func tileSection(_ label: String, items: [String], action: @escaping (String) -> Void) -> some View {
        VStack(alignment: .leading) {
            Text(label).font(.headline)
            LazyVGrid(columns: columns) {
                ForEach(items, id: \.self) { item in
                    tile(item, icon: roomIcon(item)) { action(item) }
                }
            }
        }
    }

    private func tile(_ label: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.title2)
                Text(label).font(.caption).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 70)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
        }.buttonStyle(.plain)
    }

    private var review: some View {
        let entries = monitor.locations
        return List {
            Section("Review your rooms") {
                ForEach(Array(entries.enumerated()), id: \.element.id) { index, room in
                    if index == 0 || entries[index - 1].area != room.area {
                        Text(room.area.rawValue).font(.subheadline.bold()).foregroundStyle(.secondary)
                    }
                    HStack {
                        Button {
                            newName = room.name
                            editing = room
                        } label: {
                            Label {
                                VStack(alignment: .leading) {
                                    Text(room.name)
                                    Text(room.connector ? "Connector" : "Rename").font(.caption).foregroundStyle(.secondary)
                                }
                            } icon: { Image(systemName: room.houseIcon) }
                        }.buttonStyle(.plain).disabled(room.connector)
                        Spacer()
                        if room.calibrated && !room.connector {
                            Button("Add reading") {
                                addingReading = room
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Add a reading for \(room.name)")
                        }
                        Button("Remove", role: .destructive) { removing = room }.buttonStyle(.borderless)
                    }
                }
                if let message = tracker.message { Text(message).foregroundStyle(.secondary) }
                Button("Add rooms") {
                    monitor.requestBluetoothAccess()
                    step = .tiles
                }
            }
            if !recorded.isEmpty {
                Button("Choose apps") { step = .apps }
                Button("Test walk") { step = .walk }
            }
        }.disabled(tracker.busy)
    }

    private var apps: some View {
        List {
            Section("Choose a room") {
                if let active = recorded.first(where: { $0.id == blocks.activeRoomID }) {
                    LabeledContent("Blocking apps in", value: active.name)
                }
                if !restrictions.approved {
                    Button("Allow Screen Time") { Task { await restrictions.enableUsage() } }
                        .disabled(restrictions.requesting)
                    if let issue = restrictions.issue { Text(issue).foregroundStyle(.red) }
                }
                ForEach(recorded) { room in
                    RoomAppPicker(blocks: blocks, room: room)
                        .disabled(!restrictions.approved)
                }
            }
            Section {
                Button("Test walk") { step = .walk }
                Button("Review rooms") { step = .review }
            } footer: {
                Text("If iOS pauses detection, reopen THIP to check the room again.")
            }
        }
    }
}
