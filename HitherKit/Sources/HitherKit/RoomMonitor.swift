import CoreMotion
import CoreBluetooth
import SwiftUI

/// Keep one instance for the app. Use on the main thread.
public final class RoomMonitor: NSObject, ObservableObject {
    @Published public private(set) var reading: RoomReading?
    @Published public private(set) var locations: [RoomInfo] = []
    @Published public private(set) var running = false
    @Published public internal(set) var radio = "Unchecked"
    @Published public internal(set) var permission = "Checking"
    @Published public private(set) var issue: String?
    @Published public var windowSeconds = UserDefaults.standard.object(forKey: "HitherKit.window") as? Int ?? 3 {
        didSet {
            if !(1...60).contains(windowSeconds) {
                windowSeconds = min(60, max(1, windowSeconds))
            }
            UserDefaults.standard.set(windowSeconds, forKey: "HitherKit.window")
            restart()
        }
    }
    @Published public var beacons: [BeaconTarget] = {
        guard let data = UserDefaults.standard.data(forKey: "HitherKit.beacons") else { return [] }
        return (try? JSONDecoder().decode([BeaconTarget].self, from: data)) ?? []
    }() {
        didSet {
            UserDefaults.standard.set(try? JSONEncoder().encode(beacons), forKey: "HitherKit.beacons")
            restart()
        }
    }

    #if DEBUG
    public let readerLog = RoomReaderLog()
    #endif
    public let rooms = RoomTracker()
    @Published var roomScanning = false
    var central: CBCentralManager?
    public enum Mode { case automatic, watch }
    @Published public private(set) var mode = Mode.automatic
    let background = BackgroundMonitor()
    var allowsBackground = false
    var inBackground = false
    private let pedometer = CMPedometer()
    private var run = UUID()
    @Published public private(set) var steps: Int?
    @Published public private(set) var distanceMetres: Double?
    private var requested = false
    private var configuring = false
    private var timer: Timer?
    private let sensors = PointSensors()
    private var capture = BeaconCapture(targets: [])
    private var engine: Recognition?
    private let log = EventLog(directory: URL.applicationSupportDirectory.appending(path: "HitherKit/Diagnostics"))
    private let queue = DispatchQueue(label: "HitherKit.calibration")
    var session: String { log.sessionId.uuidString }

    public override init() {
        super.init()
        rooms.model = self
        queue.async { [log, weak self] in
            do { _ = try log.begin(["module": "HitherKit"]) }
            catch { DispatchQueue.main.async { self?.issue = error.localizedDescription } }
        }
    }

    func record(_ type: String, _ fields: [String: String] = [:]) {
        queue.async { [log, weak self] in
            do { _ = try log.append(type, fields) }
            catch { DispatchQueue.main.async { self?.issue = error.localizedDescription } }
        }
    }

    /// Request a location fix for Watch or calibration only after a user opts in.
    public func requestLocationAccess() {
        sensors.request()
    }

    public func requestBluetoothAccess() {
        refresh(request: true)
    }

    public func start(mode: Mode = .automatic) {
        if mode != self.mode { pause() }
        self.mode = mode
        requested = true
        refresh(request: true)
        reconcile()
    }

    public func stop() {
        requested = false
        pause()
    }

    func setup(_ presented: Bool) {
        configuring = presented
        if presented { pause() }
        else {
            rooms.interrupt()
            rooms.leaveGuide()
            reconcile()
        }
    }

    func roomsChanged() {
        locations = rooms.rooms.filter { !$0.outside }.map(RoomInfo.init)
        restart()
    }

    func unassign(_ id: UUID) {
        for index in beacons.indices where beacons[index].roomID == id { beacons[index].roomID = nil }
    }

    private func restart() {
        pause()
        reconcile()
    }

    func reconcile() {
        if inBackground && (mode == .watch || !allowsBackground || !background.available) {
            pause()
            return
        }
        guard !inBackground, requested, !configuring, !running, !rooms.failed, !rooms.busy,
              !rooms.active, radio == "On", startRoomRadio() else { return }
        let now = Date()
        engine = Recognition(rooms: rooms.rooms,
                             spacing: UserDefaults.standard.double(forKey: "HitherKit.spatialCalibration.floorSpacingMetres"),
                             seconds: windowSeconds, start: now,
                             occupied: UserDefaults.standard.string(forKey: "HitherKit.lastRoom").flatMap(UUID.init(uuidString:)))
        sensors.begin(at: now, continuous: true, monitoring: mode == .automatic)
        if mode == .watch {
            capture = BeaconCapture(targets: beacons)
            capture.start(at: now)
            if CMPedometer.isStepCountingAvailable() {
                pedometer.startUpdates(from: now) { [weak self, run] value, _ in
                    DispatchQueue.main.async {
                        guard let self, self.run == run else { return }
                        self.steps = value?.numberOfSteps.intValue
                        self.distanceMetres = value?.distance?.doubleValue
                    }
                }
            }
        } else if allowsBackground { background.start() }
        let clock = Timer(timeInterval: 1, repeats: true) { [weak self] clock in
            guard let self else { clock.invalidate(); return }
            self.tick()
        }
        timer = clock
        running = true
        RunLoop.main.add(clock, forMode: .common)
    }

    func pause() {
        guard running else { return }
        timer?.invalidate()
        timer = nil
        capture.stop()
        capture = BeaconCapture(targets: [])
        run = UUID()
        pedometer.stopUpdates()
        steps = nil
        distanceMetres = nil
        if allowsBackground { background.stop() }
        sensors.end()
        stopRoomRadio()
        engine = nil
        running = false
        reading = nil
    }

    func receive(_ sample: SignalObservation) {
        engine?.add(sample)
        if reading.map({ sample.timestamp.timeIntervalSince($0.timestamp) >= 1 }) ?? true { tick() }
    }

    private func tick() {
        let now = Date()
        if let reading, (0..<0.95).contains(now.timeIntervalSince(reading.timestamp)) { return }
        let samples = capture.drain() ?? []
        let values = capture.readings(at: now).map { BeaconReading(target: $0.target, rssi: $0.rssi, status: $0.status) }
        let point = sensors.takeInterval()
        let value = engine?.read(at: now, point: point, beacons: values, beaconSamples: samples)
        if let arrival = value?.arrival {
            UserDefaults.standard.set(arrival.id.uuidString, forKey: "HitherKit.lastRoom")
        }
        #if DEBUG
        if let value {
            readerLog.record("room.prediction", at: now) { [mode, windowSeconds] session in
                var fields = point.summary()
                fields.removeValue(forKey: "durationSec")
                fields["readingTime"] = String(now.timeIntervalSince1970)
                fields["mode"] = mode == .watch ? "watch" : "automatic"
                fields["voteWindowSeconds"] = String(windowSeconds)
                fields["candidate"] = value.candidate?.name ?? "unknown"
                fields["room"] = value.room?.name ?? "unknown"
                fields["arrival"] = value.arrival?.name
                fields["candidateId"] = value.candidate?.id.uuidString
                fields["roomId"] = value.room?.id.uuidString
                fields["floorHint"] = value.floorHint.map { String($0) }
                fields["relativeHeight"] = value.relativeHeight.map { String($0) }
                fields["moving"] = value.moving.map { String($0) }
                fields["dwellSeconds"] = String(value.dwell)
                fields["signalWindowSeconds"] = String(value.signalWindowSeconds)
                for (roomID, score) in value.roomScores { fields["score.\(roomID)"] = String(score) }
                fields["bluetoothLevels"] = RoomMatch.encodedLevels(value.bluetoothLevels, launch: session)
                return fields
            }
        }
        #endif
        reading = value
    }
}
