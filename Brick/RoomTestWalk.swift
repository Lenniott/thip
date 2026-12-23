import HitherKit
import SwiftUI

struct RoomCapture: View {
    @ObservedObject var monitor: RoomMonitor
    @ObservedObject var tracker: RoomTracker
    let name: String
    let area: Area
    var correctionID: UUID?
    let cancel: () -> Void
    let saved: (RoomInfo) -> Void
    @State private var started = false

    var body: some View {
        VStack(spacing: 18) {
            Text(tracker.active ? "Hold still" : name).font(.largeTitle.bold())
            if tracker.active {
                Text("\(name) · \(area.rawValue)")
                Text("\(max(0, 8 - tracker.seconds))s")
                    .font(.system(size: 54, weight: .bold, design: .rounded)).monospacedDigit()
                    .frame(width: 164, height: 164)
                    .background(Color.accentColor.opacity(0.1), in: Circle())
                Text("Keep your phone at waist height.").foregroundStyle(.secondary)
            } else if tracker.busy {
                ProgressView("Saving reading")
            } else if monitor.radio != "On" {
                RoomRadioStatus(monitor: monitor)
            } else if let message = tracker.message {
                Text(message)
                Button("Try again", action: capture)
            }
            Spacer()
            Button("Cancel reading", role: .cancel) {
                tracker.cancelCapture()
                cancel()
            }.disabled(tracker.busy).controlSize(.large).buttonStyle(.bordered)
        }
        .multilineTextAlignment(.center).padding()
        .onAppear { monitor.requestBluetoothAccess() }
        .onChange(of: monitor.radio, initial: true) {
            if monitor.radio == "On", !started { capture() }
        }
        .onChange(of: tracker.captured) {
            if let room = tracker.captured, started { saved(room) }
        }
        .onDisappear { tracker.cancelCapture() }
    }

    private func capture() {
        started = true
        if let correctionID { tracker.correct(correctionID) }
        else { tracker.capture(kind: name, area: area) }
    }
}

private struct RoomRadioStatus: View {
    @ObservedObject var monitor: RoomMonitor
    @Environment(\.openURL) private var openURL

    var body: some View {
        if monitor.permission == "Denied" || monitor.radio == "Unauthorized" {
            Text("Allow Bluetooth in Settings to recognise rooms.")
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
        } else if monitor.radio == "Off" {
            Text("Turn on Bluetooth to recognise rooms.")
        } else if monitor.radio == "Unsupported" {
            Text("Bluetooth is unavailable on this device.")
        } else {
            ProgressView("Checking Bluetooth")
        }
    }
}

struct RoomTestWalk: View {
    @ObservedObject var blocks: RoomBlocks
    @ObservedObject var monitor: RoomMonitor
    @ObservedObject var tracker: RoomTracker
    let end: () -> Void
    @Environment(\.scenePhase) private var phase
    @State private var match: RoomInfo?
    @State private var matchTime: Date?
    @State private var lastConfirmed: UUID?
    @State private var choosing = false
    @State private var suggestedFloor: Int?
    @State private var correcting: RoomInfo?
    @State private var savedReading: String?

    var body: some View {
        VStack(spacing: 0) {
            if let correcting {
                RoomCapture(monitor: monitor, tracker: tracker, name: correcting.name,
                            area: correcting.area, correctionID: correcting.id,
                            cancel: { self.correcting = nil }) { room in
                    feedback("test.readingSaved", actual: room)
                    lastConfirmed = nil
                    savedReading = room.name
                    self.correcting = nil
                    match = nil
                }
            } else if choosing {
                RoomLearningPicker(rooms: monitor.locations, suggestedFloor: suggestedFloor) { room in
                    choosing = false
                    correcting = room
                }
            } else {
                test
            }
        }
        .onChange(of: phase, initial: true) {
            blocks.setTesting(phase != .background)
            if phase == .background { match = nil }
        }
        .onChange(of: monitor.radio) {
            if monitor.radio != "On" { match = nil }
        }
        .onDisappear { blocks.setTesting(false) }
        .onReceive(monitor.$reading) { reading in
            guard phase == .active, !choosing, correcting == nil, match == nil,
                  let reading, let room = RoomBlocks.confirmedRoom(reading, at: Date()),
                  room.id != lastConfirmed else { return }
            match = room
            matchTime = reading.timestamp
        }
    }

    private func feedback(_ type: String, actual: RoomInfo? = nil) {
        #if DEBUG
        monitor.readerLog.record(type) { [match, matchTime] _ in
            var fields = [String: String]()
            if match != nil, let matchTime { fields["predictionTime"] = String(matchTime.timeIntervalSince1970) }
            fields["predictedRoom"] = match?.name
            fields["predictedId"] = match?.id.uuidString
            fields["actualRoom"] = actual?.name
            fields["actualId"] = actual?.id.uuidString
            return fields
        }
        #endif
    }

    private func chooseRoom() {
        suggestedFloor = nil
        if let reading = monitor.reading, (0...2).contains(-reading.timestamp.timeIntervalSinceNow) {
            suggestedFloor = reading.floorHint
        }
        choosing = true
    }

    private var test: some View {
        VStack(spacing: 24) {
            Text("Walk through each room").font(.title2.bold()).multilineTextAlignment(.center)
            ZStack {
                Circle().fill(Color.accentColor.opacity(0.1))
                if let match {
                    Image(systemName: match.houseIcon).font(.system(size: 64)).foregroundStyle(.tint)
                } else {
                    ProgressView().controlSize(.large).tint(.accentColor)
                }
            }.frame(width: 176, height: 176)
            if monitor.radio != "On" {
                RoomRadioStatus(monitor: monitor)
            } else {
                Text(match?.name ?? "Calculating room…").font(.title2.bold())
                    .multilineTextAlignment(.center)
            }
            if let savedReading {
                Text("Reading saved for \(savedReading)").font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            if let match, monitor.radio == "On" {
                VStack(spacing: 8) {
                    Button {
                        feedback("test.confirmed", actual: match)
                        lastConfirmed = match.id
                        self.match = nil
                        savedReading = nil
                    } label: {
                        Text("Correct").frame(maxWidth: .infinity)
                    }
                    Button {
                        feedback("test.wrongRoom")
                        chooseRoom()
                    } label: {
                        Text("Wrong room").frame(maxWidth: .infinity)
                    }
                }.buttonStyle(.bordered).controlSize(.large).frame(maxWidth: 240)
            }
            Button("Add a reading", action: chooseRoom)
                .buttonStyle(.bordered).controlSize(.large)
                .disabled(monitor.radio != "On")
            Button(action: end) { Text("End test").underline().frame(minHeight: 44) }
                .foregroundStyle(.secondary)
        }
        .padding()
    }
}

private struct RoomLearningPicker: View {
    let rooms: [RoomInfo]
    let suggestedFloor: Int?
    var preCaptured = false
    var manual = false
    let select: (RoomInfo?) -> Void

    var body: some View {
        let recorded = rooms.filter { $0.calibrated && !$0.connector }
        let groups = Dictionary(grouping: recorded, by: \.floor)
        let floors = groups.keys.sorted { a, b in
            if let suggestedFloor, a == suggestedFloor || b == suggestedFloor {
                return a == suggestedFloor && b != suggestedFloor
            }
            return (a ?? Int.max) < (b ?? Int.max)
        }

        VStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Which room are you in?").font(.largeTitle.bold())
                    Text(manual ? "Choose a room to record another reading." :
                         "Things sound a little different here. Help THIP recognise this room next time.")
                        .foregroundStyle(.secondary)
                    ForEach(floors, id: \.self) { floor in
                        if let entries = groups[floor], let first = entries.first {
                            HStack {
                                Text(first.area.rawValue).font(.headline)
                                if let suggestedFloor, floor == suggestedFloor {
                                    Text("Likely floor").font(.caption).foregroundStyle(.tint)
                                }
                            }.padding(.top, 10)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 94))], spacing: 10) {
                                ForEach(entries) { room in
                                    Button { select(room) } label: {
                                        VStack(spacing: 7) {
                                            Image(systemName: room.houseIcon).font(.title2).foregroundStyle(.tint)
                                            Text(room.name).font(.subheadline.weight(.medium))
                                                .multilineTextAlignment(.center)
                                        }
                                        .padding(6)
                                        .frame(maxWidth: .infinity, minHeight: 80)
                                        .background(Color(uiColor: .secondarySystemGroupedBackground),
                                                    in: RoundedRectangle(cornerRadius: 12))
                                    }.buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    Text(preCaptured ? "Tap a room to save the reading just collected." : "Tap a room and hold still for eight seconds to save a reading.")
                        .font(.footnote).foregroundStyle(.secondary)
                }.padding()
            }
            Button("Not now") { select(nil) }.frame(minHeight: 44)
        }
    }
}

struct LearnRoom: View {
    @ObservedObject var monitor: RoomMonitor
    @ObservedObject var tracker: RoomTracker
    var sample: RoomReading?
    @Environment(\.dismiss) private var dismiss
    @State private var recording: RoomInfo?
    @State private var saved: String?
    @State private var floor: Int?

    var body: some View {
        Group {
            if let saved {
                VStack(spacing: 20) {
                    Image(systemName: "checkmark.circle").font(.largeTitle).foregroundStyle(.tint)
                    Text("Reading saved for \(saved)").font(.headline)
                    Button("Done") { dismiss() }.buttonStyle(.borderedProminent)
                }
            } else if let recording {
                RoomCapture(monitor: monitor, tracker: tracker, name: recording.name,
                            area: recording.area, correctionID: recording.id,
                            cancel: { self.recording = nil }) { saved = $0.name }
            } else if tracker.failed {
                ContentUnavailableView("Couldn’t save reading", systemImage: "exclamationmark.triangle",
                                       description: Text(tracker.message ?? ""))
            } else if tracker.busy {
                ProgressView("Saving reading")
            } else if !monitor.locations.contains(where: { $0.calibrated && !$0.connector }) {
                ContentUnavailableView("No rooms yet", systemImage: "house",
                    description: Text("Record a room in Settings → House setup first."))
            } else {
                RoomLearningPicker(rooms: monitor.locations, suggestedFloor: floor,
                                   preCaptured: sample != nil, manual: sample == nil) { room in
                    guard let room else { dismiss(); return }
                    if let sample { tracker.learn(sample, in: room.id) }
                    else { recording = room }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Learn a room").navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(tracker.busy)
        .interactiveDismissDisabled(tracker.busy)
        .onAppear {
            if let reading = sample ?? monitor.reading, (0...2).contains(-reading.timestamp.timeIntervalSinceNow) {
                floor = reading.floorHint
            }
        }
        .onChange(of: tracker.captured) { _, room in
            if sample != nil { saved = room?.name }
        }
    }
}
