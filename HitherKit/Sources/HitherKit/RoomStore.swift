import Foundation

struct RoomStore {
    let directory: URL
    static let pointLimit = 12
    static let walkLimit = 60
    static let testLimit = 30
    private var tests: URL { directory.appending(path: "Tests") }

    func testCount() throws -> Int {
        guard FileManager.default.fileExists(atPath: tests.path) else { return 0 }
        return try FileManager.default.contentsOfDirectory(atPath: tests.path).filter { $0.hasSuffix(".json") }.count
    }

    func saveTest(_ check: SpotCheck, id: UUID) throws {
        guard try testCount() < Self.testLimit else { throw CocoaError(.fileWriteOutOfSpace) }
        try FileManager.default.createDirectory(at: tests, withIntermediateDirectories: true)
        try JSONEncoder().encode(check).write(to: tests.appending(path: "\(id).json"),
                                              options: [.atomic, .completeFileProtection])
    }

    func clearTests() throws {
        if FileManager.default.fileExists(atPath: tests.path) { try FileManager.default.removeItem(at: tests) }
    }

    private var index: URL { directory.appending(path: "rooms.json") }

    func load() throws -> [Room] {
        do { return try JSONDecoder().decode([Room].self, from: Data(contentsOf: index)) }
        catch CocoaError.fileReadNoSuchFile { return [] }
    }

    func save(_ rooms: [Room]) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var folder = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        try JSONEncoder().encode(rooms).write(to: index, options: [.atomic, .completeFileProtection])
    }

    func add(_ check: SpotCheck, to id: UUID, in rooms: [Room]) throws -> [Room] {
        var updated = rooms
        guard let position = updated.firstIndex(where: { $0.id == id }) else { throw CocoaError(.fileNoSuchFile) }
        if check.point != nil {
            guard (updated[position].points ?? []).filter({ $0.connectedRoom == nil }).count < Self.pointLimit else { throw CocoaError(.fileWriteOutOfSpace) }
        } else if updated[position].walks.count >= Self.walkLimit { throw CocoaError(.fileWriteOutOfSpace) }
        let walk = RoomWalk(id: UUID(), check: check)
        let folder = directory.appending(path: id.uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let path = folder.appending(path: "\(walk.id).json")
        try JSONEncoder().encode(check).write(to: path, options: [.atomic, .completeFileProtection])
        if check.point != nil {
            updated[position].points = (updated[position].points ?? []) + [walk]
        } else {
            updated[position].walks.append(walk)
        }
        try save(updated)
        return updated
    }

    // Publish the complete set in one index write after all raw files exist.
    func saveCalibration(_ captures: [SpotCheck], room: Room, in rooms: [Room]) throws -> [Room] {
        let destination = captures.first?.connectedRoom
        let waist: RoomPosition = destination == nil ? .centre : .doorway
        let positions = captures.map(\.position)
        guard positions == [waist, .floor, .overhead] || (destination == nil && positions == [.centre]),
              let run = captures.first?.calibrationRun,
              captures.allSatisfy({ $0.calibrationRun == run && $0.connectedRoom == destination && $0.point != nil }),
              captures[0].summary().levels.count >= 3 else { throw CocoaError(.fileWriteInvalidFileName) }
        if let destination {
            guard room.id != destination, rooms.contains(where: { $0.id == destination }),
                  rooms.contains(where: { $0.id == room.id }) else { throw CocoaError(.fileNoSuchFile) }
        }
        var updated = rooms
        var item = room
        var points = item.points ?? []
        guard points.filter({ $0.connectedRoom == destination }).count + captures.count <= Self.pointLimit else {
            throw CocoaError(.fileWriteOutOfSpace)
        }
        let folder = directory.appending(path: item.id.uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var files: [URL] = []
        do {
            for check in captures {
                let point = RoomWalk(id: UUID(), check: check)
                let file = folder.appending(path: point.id.uuidString + ".json")
                try JSONEncoder().encode(check).write(to: file, options: [.atomic, .completeFileProtection])
                files.append(file)
                points.append(point)
            }
            item.points = points
            if let index = updated.firstIndex(where: { $0.id == item.id }) {
                updated[index] = item
            } else {
                updated.append(item)
            }
            try save(updated)
            return updated
        } catch {
            for file in files { try? FileManager.default.removeItem(at: file) }
            throw error
        }
    }

    func clearCentres(_ id: UUID, in rooms: [Room]) throws -> [Room] {
        var updated = rooms
        guard let index = updated.firstIndex(where: { $0.id == id }) else { throw CocoaError(.fileNoSuchFile) }
        let points = (updated[index].points ?? []).filter { $0.position == nil || $0.position == .centre }
        let otherPoints = (updated[index].points ?? []).filter { $0.position != nil && $0.position != .centre }
        updated[index].points = otherPoints.isEmpty ? nil : otherPoints
        try save(updated)
        for point in points {
            let file = directory.appending(path: id.uuidString).appending(path: "\(point.id).json")
            if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
        }
        return updated
    }

    func delete(_ id: UUID, in rooms: [Room]) throws -> [Room] {
        var updated = rooms.filter { $0.id != id }
        for index in updated.indices {
            updated[index].neighbours?.removeAll { $0 == id }
            updated[index].points?.removeAll { $0.connectedRoom == id }
        }
        try save(updated)
        for other in rooms where other.id != id {
            for point in other.points ?? [] where point.connectedRoom == id {
                let file = directory.appending(path: other.id.uuidString).appending(path: point.id.uuidString + ".json")
                if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
            }
        }
        let folder = directory.appending(path: id.uuidString)
        if FileManager.default.fileExists(atPath: folder.path) {
            try FileManager.default.removeItem(at: folder)
        }
        return updated
    }
}

