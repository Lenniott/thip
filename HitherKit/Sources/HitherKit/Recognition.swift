import Foundation

public struct RoomInfo: Identifiable, Equatable {
    public let id: UUID
    public let name: String
    public let floor: Int?
    public let calibrated: Bool
    public let area: Area
    public let kind: String?
    public let connector: Bool

    init(_ room: Room) {
        id = room.id
        name = room.name
        floor = room.area?.floor
        area = room.area ?? .unspecified
        kind = room.kind
        connector = room.connector == true
        calibrated = room.centre != nil || room.ready
    }
}

public struct RoomReading {
    public let timestamp: Date
    /// Latest eligible route estimate, before voting.
    public let candidate: RoomInfo?
    /// Winner of the configured vote window, subject to floor checks.
    public let room: RoomInfo?
    /// A newly confirmed visit using Hither’s first-seen and floor checks.
    public let arrival: RoomInfo?
    /// Continuous time with this candidate. Unknown or interrupted samples reset it.
    public let dwell: TimeInterval
    public let floorHint: Int?
    public let relativeHeight: Double?
    public let moving: Bool?
    /// Local device identifiers and median RSSI used by the selected window.
    public let bluetoothLevels: [UUID: Double]
    public var signalCount: Int { bluetoothLevels.count }
    public let beacons: [BeaconReading]
    /// Latest interval only. May contain sensitive location and network data.
    public let sensors: PointData
    let signalWindowSeconds: TimeInterval
    let roomScores: [UUID: Double]
    public let beaconSamples: [BeaconSample]
}

public struct BeaconReading: Identifiable {
    public let target: BeaconTarget
    public var id: UUID { target.id }
    public let rssi: Int?
    public let status: String
}

struct Recognition {
    let rooms: [Room]
    let spacing: Double
    private let profiles: [UUID: WatchProfile]
    private let twoFloors: Bool
    private var route = RouteEstimator(startFloor: nil, useConnections: true)
    private var windows = DualWindow()
    private var floor = RelativeFloor()
    private var height = WatchHeight()
    private var vote: RoomVote
    private var previous: Date?
    private var stay: (id: UUID, start: Date)?
    private var samples: [SignalObservation] = []
    private let start: Date

    init(rooms: [Room], spacing: Double, seconds: Int, start: Date, occupied: UUID? = nil) {
        let rooms = rooms.filter { $0.connector != true }
        self.rooms = rooms
        self.spacing = spacing
        self.start = start
        vote = RoomVote(seconds: seconds, occupied: occupied)
        profiles = WatchProfile.contrasted(Dictionary(rooms.map { ($0.id, WatchProfile(room: $0)) },
                                                      uniquingKeysWith: { first, _ in first }))
        // RelativeFloor's binary altitude gate can only represent ground and upstairs.
        twoFloors = Set(rooms.compactMap { $0.area?.floor }) == [0, 1]
    }

    mutating func add(_ sample: SignalObservation) {
        samples.append(sample)
        if samples.count > 20000 { samples.removeFirst(1000) }
    }

    mutating func read(at now: Date, point: PointData, beacons: [BeaconReading], beaconSamples: [BeaconSample] = []) -> RoomReading {
        if let previous, !(0...2).contains(now.timeIntervalSince(previous)) || now <= previous {
            stay = nil
            floor = RelativeFloor()
            height = WatchHeight()
            windows = DualWindow()
            route = RouteEstimator(startFloor: nil, useConnections: true)
            vote.changeWindow(seconds: vote.windowMs / 1000)
            samples.removeAll { now.timeIntervalSince($0.timestamp) > 1 }
        }
        previous = now
        samples.removeAll { !(0..<WatchReading.window).contains(now.timeIntervalSince($0.timestamp)) }
        let moving = point.summary()["motionG"].flatMap(Double.init).map { $0 >= 0.05 }
        let time = now.timeIntervalSince(start)
        let ms = Int(time * 1000)
        let metres = height.update(point.air.last, intervalMs: ms, now: now)
        let short = WatchReading(rooms: rooms, samples: samples, at: now, profiles: profiles, duration: MotionWindow.walking)
        let long = WatchReading(rooms: rooms, samples: WatchReading.stillVisible(samples, at: now), at: now, profiles: profiles)
        let current = windows.select(short: short, long: long, time: time, moving: moving, height: metres)
        let oldFloor = floor.hint
        if twoFloors { floor.update(height: metres, time: time, spacing: spacing) }
        if oldFloor != floor.hint && floor.hint != nil { vote.changeWindow(seconds: vote.windowMs / 1000) }
        route.update(rooms: rooms, scores: current.match.scores, time: time, height: metres,
                     moving: moving, floorHint: floor.hint)
        let match = rooms.first { $0.id == route.position }
        let visible = floor.visibleRoom(match, twoFloors: twoFloors)
        vote.update(visible, at: ms)
        if twoFloors && floor.hint == nil { floor.inferStart(from: vote, room: match) }
        let candidate = visible == nil ? nil : match
        if stay?.id != visible { stay = visible.map { ($0, now) } }
        let winner = rooms.first { $0.id == vote.winner && !$0.outside && floor.permits($0.area, twoFloors: twoFloors) }
        let arrival = winner != nil && vote.entered(at: ms) != nil ? winner : nil
        return RoomReading(timestamp: now, candidate: candidate.map(RoomInfo.init), room: winner.map(RoomInfo.init),
                           arrival: arrival.map(RoomInfo.init), dwell: stay.map { now.timeIntervalSince($0.start) } ?? 0, floorHint: floor.hint,
                           relativeHeight: metres, moving: moving, bluetoothLevels: current.levels,
                           beacons: beacons, sensors: point, signalWindowSeconds: current.duration,
                           roomScores: current.match.scores, beaconSamples: beaconSamples)
    }
}
