import Foundation

let start = Date()
let devices = [UUID(), UUID(), UUID()]
func samples(_ values: [Int], at time: Date) -> [SignalObservation] {
    zip(devices, values).flatMap { id, strength in
        [0.0, 0.2].map { SignalObservation(deviceId: id, timestamp: time.addingTimeInterval(-$0),
                                             rssiDbm: strength, advertisement: [:]) }
    }
}

let a = [-42, -61, -82]
let b = [-83, -59, -40]
func room(_ name: String, _ area: Area, _ values: [Int]) -> Room {
    var room = Room(name: name)
    room.area = area
    let check = SpotCheck(started: start, samples: samples(values, at: start.addingTimeInterval(1)), position: .centre)
    room.points = [RoomWalk(id: UUID(), check: check)]
    return room
}
let kitchen = room("Kitchen", .ground, a)
let hall = room("Hall", .hallway, b)
let upstairs = room("Bedroom", .upper, b)
var engine = Recognition(rooms: [kitchen, hall], spacing: 3, seconds: 4, start: start)
func read(_ second: Int, _ values: [Int], height: Double? = nil) -> RoomReading {
    let now = start.addingTimeInterval(Double(second))
    for sample in samples(values, at: now) { engine.add(sample) }
    var point = PointData()
    if let height { point.air = [.init(time: now, pressureKPa: 100, relativeMetres: height)] }
    return engine.read(at: now, point: point, beacons: [])
}
for t in 0..<4 { precondition(read(t, a).room == nil) }
let arrival = read(4, a)
precondition(arrival.arrival?.id == kitchen.id && arrival.dwell == 4)
precondition(read(5, a).arrival == nil)
let gap = read(12, [])
precondition(gap.candidate == nil && gap.room == nil && gap.dwell == 0)
for t in 13...18 { precondition(read(t, a).arrival == nil) }
for t in 25..<29 { precondition(read(t, b).room == nil) }
precondition(read(29, b).arrival?.id == hall.id)
engine = Recognition(rooms: [kitchen, upstairs], spacing: 3, seconds: 4, start: start)
for t in 0...5 { precondition(read(t, a).room == nil) }
for t in 6...10 { _ = read(t, a, height: 0) }
precondition(read(11, a, height: 0).room?.id == kitchen.id)
for t in 12...18 { precondition(read(t, b, height: 0).room?.id != upstairs.id) }
for t in 19...30 { _ = read(t, b, height: 3) }
precondition(read(31, b, height: 3).room?.id == upstairs.id)
engine = Recognition(rooms: [kitchen, hall], spacing: 3, seconds: 4, start: start, occupied: kitchen.id)
for t in 0...6 { precondition(read(t, a).arrival == nil) }
let uuid = UUID().uuidString
precondition(BeaconTarget(name: "A", uuid: uuid, major: "65536", minor: "0") == nil)
let target = BeaconTarget(name: "A", uuid: uuid, major: "0", minor: "65535")!
precondition(target.matches(BeaconTarget(name: "B", uuid: uuid, major: "0", minor: "65535")!))
print("Passed recognition, visits, gaps, restart, floor gating, floor change and beacon registration checks")

// A connector is a breadcrumb in the walk, even when a neighbouring room
// shares its floor. It must never become a recognition candidate.
var connector = hall
connector.connector = true
connector.area = .upper
engine = Recognition(rooms: [kitchen, connector], spacing: 3, seconds: 4, start: start)
for t in 0...6 { precondition(read(t, b).room == nil) }
for t in 12...16 { _ = read(t, a) }
precondition(read(17, a).room?.id == kitchen.id)

var corrected = kitchen
corrected.kind = "Kitchen"
let newSignals = [-52, -71, -92]
let visit = SpotCheck(started: start, samples: samples(newSignals, at: start.addingTimeInterval(1)), position: .centre)
let levels = visit.summary().levels
corrected.learn([devices[0]: -41])
precondition(corrected.corrections == nil)
corrected.learn(levels)
precondition(corrected.centre?.id == kitchen.centre?.id)
precondition(WatchProfile(room: corrected).visits == [levels])
precondition(WatchProfile(room: corrected).match(levels).score! < WatchProfile(room: kitchen).match(levels).score!)
for _ in 0..<6 { corrected.learn(levels) }
precondition(corrected.corrections?.count == 5)
let restored = try JSONDecoder().decode([Room].self, from: JSONEncoder().encode([corrected, connector, upstairs]))
precondition(restored.map(\.id) == [kitchen.id, connector.id, upstairs.id])
precondition(restored[0].kind == "Kitchen" && restored[1].connector == true)
precondition(restored[2].kind == nil && RoomInfo(restored[2]).calibrated)
precondition(WatchProfile(room: restored[0]).visits.count == 5)
print("Passed room order, connectors, legacy rooms and correction learning checks")
