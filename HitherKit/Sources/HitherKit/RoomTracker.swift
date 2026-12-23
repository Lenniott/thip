import SwiftUI
import CoreLocation

public final class RoomTracker: ObservableObject {
    weak var model: RoomMonitor?
    @Published private(set) var rooms: [Room] = []
    @Published public private(set) var busy = false
    @Published public private(set) var failed = false
    @Published public private(set) var active = false
    @Published private(set) var pausedAt: Date?
    @Published public private(set) var seconds = 0
    @Published private(set) var result: RoomMatch?
    @Published public private(set) var message: String?
    @Published public private(set) var captured: RoomInfo?
    private var captureRoom: Room?
    @Published private(set) var confirmed = false
    @Published private(set) var testCount = 0
    let sensors = PointSensors()
    @Published private(set) var stationary = false
    @Published private(set) var walkComparison: RoomMatch?
    @Published private(set) var position: RoomPosition?
    var duration: Int {
        if position != nil { return RoomPosition.seconds }
        return stationary ? PointData.seconds : SpotCheck.duration
    }
    private var idleBeforeWalk = false
    private(set) var target: UUID?
    private var timer: Timer?
    private var check = SpotCheck(started: Date())
    private let store = RoomStore(directory: URL.applicationSupportDirectory.appending(path: "HitherKit/SpatialCalibration"))
    private let queue = DispatchQueue(label: "Hither.Rooms")
    private var run = UUID()
    private var repeatWalk = false
    private var guidedRun: UUID?
    @Published private(set) var readings: [SpotCheck] = []


    init() { reload() }

    var current: Room? { rooms.first { $0.id == target } }
    var ready: Bool { rooms.contains { !$0.outside && $0.ready } }

    public func reload() {
        update { try $0.load() }
    }

    private func update(_ work: @escaping (RoomStore) throws -> [Room], done: @escaping () -> Void = {}) {
        guard !busy else { return }
        busy = true
        message = nil
        result = nil
        walkComparison = nil
        queue.async { [self] in
            let outcome = Result { try (work(store), store.testCount()) }
            DispatchQueue.main.async { [self] in
                busy = false
                switch outcome {
                case .success(let saved):
                    rooms = saved.0
                    testCount = saved.1
                    failed = false
                    model?.roomsChanged()
                    done()
                case .failure(let error):
                    failed = true
                    message = "Couldn’t update rooms. \(error.localizedDescription)"
                }
            }
        }
    }

    func saveName(_ text: String, id: UUID? = nil, outside: Bool = false, area: Area? = nil, done: @escaping () -> Void = {}) {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !rooms.contains(where: { $0.id != id && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) else {
            message = "Choose a different room name."
            return
        }
        var changed = rooms
        if let id, let index = changed.firstIndex(where: { $0.id == id }) {
            changed[index].name = name
            if let area { changed[index].area = area }
        } else {
            var room = Room(name: name, outside: outside)
            room.area = area
            changed.append(room)
        }
        update({ store in
            try store.save(changed)
            return changed
        }, done: done)
    }

    func saveWatchRooms(_ changed: [Room]) {
        update { store in
            try store.save(changed)
            return changed
        }
    }

    public func delete(_ id: UUID) {
        update({ [rooms] in try $0.delete(id, in: rooms) }) { [weak self] in
            self?.model?.unassign(id)
        }
    }

    public func rename(_ id: UUID, to name: String) {
        guard rooms.contains(where: { $0.id == id }) else { return }
        saveName(name, id: id)
    }

    private func newRoom(kind: String, area: Area) -> Room {
        let base = kind == "Custom" ? "Room" : kind
        var name = base
        var number = 2
        while rooms.contains(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) {
            name = "\(base) \(number)"
            number += 1
        }
        var room = Room(name: name)
        room.kind = kind
        room.area = area
        return room
    }

    public func addConnector(kind: String, area: Area) {
        guard !active, !busy, !failed else { return }
        var room = newRoom(kind: kind, area: area)
        room.connector = true
        saveWatchRooms(rooms + [room])
    }

    public func capture(kind: String, area: Area) {
        beginCapture(newRoom(kind: kind, area: area))
    }

    public func learn(_ reading: RoomReading, in id: UUID) {
        guard !active, !busy, !failed, reading.bluetoothLevels.count >= 3,
              let index = rooms.firstIndex(where: { $0.id == id && $0.connector != true }) else { return }
        captured = nil
        var updated = rooms
        updated[index].learn(reading.bluetoothLevels)
        update({ store in
            try store.save(updated)
            return updated
        }) { [self] in
            captured = rooms.first(where: { $0.id == id }).map(RoomInfo.init)
        }
    }

    public func correct(_ id: UUID) {
        guard let room = rooms.first(where: { $0.id == id && $0.connector != true }) else { return }
        beginCapture(room)
    }

    private func beginCapture(_ room: Room) {
        guard !active, !busy, !failed else { return }
        captured = nil
        model?.setup(true)
        captureRoom = room
        start(nil, stationary: true, position: .centre)
        if active {
            check.calibrationRun = run
        } else {
            endCapture()
        }
    }

    public func cancelCapture() {
        guard captureRoom != nil, active else { return }
        stop("Reading cancelled.")
    }

    private func endCapture() {
        captureRoom = nil
        model?.setup(false)
    }

    private func finishCapture(_ completed: SpotCheck, room: Room) {
        let levels = completed.summary().levels
        #if DEBUG
        model?.readerLog.record("room.trainingSample") { session in
            var fields = completed.point?.summary() ?? [:]
            fields["durationSec"] = String(RoomPosition.seconds)
            fields["startedAt"] = String(completed.started.timeIntervalSince1970)
            fields["room"] = room.name
            fields["roomId"] = room.id.uuidString
            fields["bluetoothLevels"] = RoomMatch.encodedLevels(levels, launch: session)
            fields["bleCount"] = String(completed.samples.count)
            return fields
        }
        #endif
        guard levels.count >= 3 else {
            message = "Too few Bluetooth signals. Hold still and try again."
            endCapture()
            return
        }
        update({ [rooms] store in
            if let index = rooms.firstIndex(where: { $0.id == room.id }),
               room.centre != nil || room.ready {
                var updated = rooms
                updated[index].learn(levels)
                try store.save(updated)
                return updated
            }
            return try store.saveCalibration([completed], room: room, in: rooms)
        }) { [self] in
            captured = rooms.first(where: { $0.id == room.id }).map(RoomInfo.init)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
        // A pending write keeps reconcile() paused until roomsChanged().
        endCapture()
    }

    func clearCentres(_ id: UUID) {
        update { [rooms] in try $0.clearCentres(id, in: rooms) }
    }

    func clearTests() {
        update { [rooms] store in
            try store.clearTests()
            return rooms
        }
    }

    func startGuided(_ position: RoomPosition, destination: UUID?) {
        guard !active, !busy, !failed else { return }
        if guidedRun == nil {
            guidedRun = UUID()
            sensors.begin(at: Date(), continuous: true)
        }
        start(nil, stationary: true, position: position)
        if active {
            check.connectedRoom = destination
            check.calibrationRun = guidedRun
        }
    }

    func leaveGuide() {
        if active && guidedRun != nil { stop("Capture cancelled.") }
        if guidedRun != nil { sensors.end() }
        guidedRun = nil
        readings = []
    }

    func saveGuided(_ room: Room, done: @escaping () -> Void) {
        guard let run = guidedRun, readings.count == 1 || readings.count == 3 else { return }
        let captures = readings
        update({ [rooms] store in
            try store.saveCalibration(captures, room: room, in: rooms)
        }) { [self] in
            if let model, let launch = UUID(uuidString: model.session) {
                for capture in captures {
                    let levels = capture.summary().levels
                    var fields = capture.point?.summary() ?? [:]
                    fields["durationSec"] = String(RoomPosition.seconds)
                    fields["roomId"] = room.id.uuidString
                    fields["connectedRoomId"] = capture.connectedRoom?.uuidString
                    fields["calibrationRun"] = run.uuidString
                    fields["algorithm"] = "guided-v1"
                    fields["position"] = capture.position?.rawValue
                    fields["usableDevices"] = String(levels.count)
                    fields["bleCount"] = String(capture.samples.count)
                    fields["observed"] = RoomMatch(rooms: [], observed: levels).diagnostics(
                        rooms: [], observed: levels, launch: launch, includeReferences: false)["observed"]
                    model.record("point.saved", fields)
                }
            }
            leaveGuide()
            done()
        }
    }

    func start(_ room: Room?, stationary: Bool = false, position: RoomPosition? = nil, doorway: String? = nil) {
        guard !active, !busy, !failed else { return }
        guard model?.startRoomRadio() == true else {
            message = "Check Bluetooth access and try again."
            return
        }
        idleBeforeWalk = UIApplication.shared.isIdleTimerDisabled
        target = room?.id
        self.stationary = stationary
        self.position = position
        repeatWalk = !stationary && (room?.walks.count ?? 3) < 3
        run = UUID()
        message = nil
        confirmed = false
        result = nil
        active = true
        let preparation = captureRoom == nil ? (position?.preparationSeconds ?? 0) : 0
        check = SpotCheck(started: Date().addingTimeInterval(Double(preparation)))
        check.position = position
        check.doorway = doorway
        seconds = -preparation
        if guidedRun != nil { _ = sensors.takeInterval() }
        else if stationary { sensors.begin(at: check.started, monitoring: captureRoom != nil) }
        model?.record(stationary ? "point.started" : "room.walkStarted", ["walkId": run.uuidString, "roomId": target?.uuidString ?? "test"])
        schedule()
    }

    private func schedule() {
        UIApplication.shared.isIdleTimerDisabled = true
        let clock = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.tick() }
        timer = clock
        RunLoop.main.add(clock, forMode: .common)
    }

    func receive(_ sample: SignalObservation) {
        guard active, pausedAt == nil, sample.timestamp >= check.started else { return }
        guard check.samples.count < 20_000 else {
            stop("Too many readings. This pass wasn’t saved.")
            return
        }
        check.samples.append(sample)
    }

    func pause() {
        guard active, pausedAt == nil else { return }
        UIApplication.shared.isIdleTimerDisabled = idleBeforeWalk
        pausedAt = Date()
        timer?.invalidate()
        model?.stopRoomRadio()
        model?.record("room.paused", ["walkId": run.uuidString])
    }

    func resume() {
        guard let pausedAt, model?.startRoomRadio() == true else { return }
        var gaps = check.pauses ?? []
        gaps.append(DateInterval(start: pausedAt, duration: max(0, Date().timeIntervalSince(pausedAt))))
        check.pauses = gaps
        self.pausedAt = nil
        model?.record("room.resumed", ["walkId": run.uuidString])
        schedule()
    }

    func interrupt() {
        repeatWalk = false
        if active { stop(stationary ? "Stationary capture interrupted. Try again." : "Walk interrupted. Completed passes are saved.") }
    }

    func stop(_ text: String = "Stopped. Completed passes are saved.") {
        repeatWalk = false
        finishRadio()
        if stationary && guidedRun == nil { sensors.end() }
        check.samples.removeAll()
        message = text
        if captureRoom != nil { endCapture() }
        model?.record(stationary ? "point.interrupted" : "room.interrupted", ["walkId": run.uuidString])
    }

    private func finishRadio() {
        UIApplication.shared.isIdleTimerDisabled = idleBeforeWalk
        model?.stopRoomRadio()
        timer?.invalidate()
        timer = nil
        pausedAt = nil
        active = false
    }

    private func tick() {
        let paused = (check.pauses ?? []).reduce(0) { $0 + $1.duration }
        let age = Date().timeIntervalSince(check.started) - paused
        let elapsed = Int(age.rounded(.down))
        if elapsed != seconds {
            if seconds < 0 && elapsed >= 0 { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
            seconds = elapsed
        }
        guard elapsed >= duration else { return }
        finishRadio()
        if stationary {
            var point = guidedRun == nil ? sensors.end() : sensors.takeInterval()
            if position != nil {
                point.retainReadings(from: check.started, until: check.started.addingTimeInterval(Double(duration)))
            }
            check.point = point
        }
        let completed = check
        check = SpotCheck(started: Date())
        if let captureRoom {
            finishCapture(completed, room: captureRoom)
            return
        }
        if guidedRun != nil {
            if readings.isEmpty && completed.summary().levels.count < 3 {
                message = "Too few repeated signals. Try the waist reading again."
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
            } else {
                readings.append(completed)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
            return
        }
        if stationary {
            savePoint(completed, elapsed: Date().timeIntervalSince(completed.started))
            return
        }
        if let target {
            guard completed.summary().levels.count >= 3 else {
                stop("Too few repeat signals. Try another pass with the phone in your hand.")
                return
            }
            update({ [rooms] in try $0.add(completed, to: target, in: rooms) }) { [self] in
                guard let room = current else { return }
                model?.record("room.walkSaved", ["walkId": run.uuidString, "roomId": target.uuidString,
                                                "passes": String(room.walks.count), "algorithm": RoomMatch.version])
                if repeatWalk && room.walks.count < 3 {
                    start(room)
                } else {
                    message = room.ready ? "\(room.name) saved. Try a separate check." : "Pass saved. More repeated signals needed."
                }
            }
        } else {
            let levels = completed.summary().levels
            let match = RoomMatch(rooms: rooms, observed: levels)
            let latency = Date().timeIntervalSince(completed.started) - paused
            update({ [rooms, run] store in
                try store.saveTest(completed, id: run)
                return rooms
            }) { [self] in
                result = match
                if let model, let launch = UUID(uuidString: model.session) {
                    var fields = match.diagnostics(rooms: rooms, observed: levels, launch: launch)
                    fields["walkId"] = run.uuidString
                    fields["elapsedMs"] = String(Int((latency) * 1000))
                    model.record("room.prediction", fields)
                }
            }
        }
    }

    func confirm(_ id: UUID?) {
        guard result != nil, !confirmed else { return }
        model?.record(stationary ? "point.groundTruth" : "room.groundTruth", ["walkId": run.uuidString, "roomId": id?.uuidString ?? "outside"])
        confirmed = true
    }
}

extension RoomTracker {
    private func savePoint(_ completed: SpotCheck, elapsed: TimeInterval) {
        let point = RoomWalk(id: run, check: completed)
        let levels = point.levels
        update({ [target, rooms, run] store in
            if let target { return try store.add(completed, to: target, in: rooms) }
            try store.saveTest(completed, id: run)
            return rooms
        }) { [self] in
            guard let model, let launch = UUID(uuidString: model.session) else { return }
            var fields = point.sensors ?? [:]
            fields["walkId"] = run.uuidString
            fields["elapsedMs"] = String(Int(elapsed * 1000))
            fields["bleCount"] = String(completed.samples.count)
            fields["usableDevices"] = String(levels.count)
            if let room = current {
                fields["roomId"] = room.id.uuidString
                if let position = point.position {
                    fields["algorithm"] = "position-median-v1"
                    fields["position"] = position.rawValue
                    fields.merge(RoomMatch(rooms: [], observed: levels).diagnostics(
                        rooms: [], observed: levels, launch: launch, includeReferences: false
                    ).filter { $0.key == "observed" }) { _, new in new }
                    message = levels.count >= 3 ? "Saved \(position.title.lowercased()) reading for \(room.name)." :
                        "Reading saved with only \(levels.count) repeated Bluetooth signals."
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                } else {
                    fields["algorithm"] = "centre-median-v1"
                    message = levels.count >= 3 ? "Saved the centre of \(room.name)." :
                        "Readings saved, but too few repeat signals to update this centre."
                }
                model.record("point.saved", fields)
                return
            }

            let stationaryMatch = RoomMatch(rooms: rooms, observed: levels, stationary: true)
            let walking = RoomMatch(rooms: rooms, observed: levels)
            result = stationaryMatch
            walkComparison = walking
            fields.merge(stationaryMatch.diagnostics(rooms: rooms, observed: levels, launch: launch)) { _, value in value }
            fields["walkingRoomId"] = walking.room?.uuidString ?? "unknown"
            fields["walkingQuality"] = walking.detail
            let baseline = walking.diagnostics(rooms: rooms, observed: levels, launch: launch)
            for (key, value) in baseline where key.hasPrefix("reference.") { fields["walking." + key] = value }
            for room in rooms {
                guard let centre = room.centre else { continue }
                let prefix = "centre.\(room.id)."
                fields[prefix + "ageSec"] = String(Int(point.date.timeIntervalSince(centre.date)))
                for (key, value) in centre.sensors ?? [:] { fields[prefix + key] = value }
                if let a = point.accessPoint, let b = centre.accessPoint {
                    fields[prefix + "sameAccessPoint"] = String(a == b)
                }
                if let a = point.fix, let b = centre.fix {
                    let distance = CLLocation(latitude: a.latitude, longitude: a.longitude)
                        .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
                    fields[prefix + "distanceMetres"] = String(Int(distance.rounded()))
                    fields[prefix + "combinedAccuracyMetres"] = String(Int(ceil(a.accuracy + b.accuracy)))
                }
            }
            model.record("point.prediction", fields)
        }
    }
}
