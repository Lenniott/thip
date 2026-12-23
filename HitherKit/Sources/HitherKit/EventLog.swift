import Foundation

struct Event: Encodable, Identifiable {
    let id = UUID()
    let schemaVersion = 1
    let timestamp: Date
    let elapsedMs: Int
    let sessionId: UUID
    let type: String
    let data: [String: String]
}

// All file access runs on the diagnostics queue.
struct EventLog {
    let directory: URL
    let sessionId = UUID()
    private let start = ProcessInfo.processInfo.systemUptime
    private let files = FileManager.default
    static let limit = 10

    init(directory: URL) { self.directory = directory }

    func sessions() throws -> [URL] {
        try files.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.creationDateKey])
            .filter { $0.pathExtension == "jsonl" }
            .sorted { try $0.resourceValues(forKeys: [.creationDateKey]).creationDate ?? .distantPast
                < $1.resourceValues(forKeys: [.creationDateKey]).creationDate ?? .distantPast }
    }

    private var current: URL { directory.appendingPathComponent("\(sessionId).jsonl") }

    func begin(_ metadata: [String: String]) throws -> [Event] {
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        var events = [try append("session.started", metadata)]
        let old = try sessions().filter { $0.lastPathComponent != current.lastPathComponent }.dropLast(Self.limit - 1)
        for url in old { try files.removeItem(at: url) }
        if !old.isEmpty { events.append(try append("log.pruned", ["sessions": String(old.count)])) }
        return events
    }

    func append(_ type: String, _ data: [String: String], at time: Date = Date()) throws -> Event {
        let elapsed = ProcessInfo.processInfo.systemUptime - start
        let event = Event(timestamp: time, elapsedMs: Int(elapsed * 1000), sessionId: sessionId, type: type, data: data)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        var line = try encoder.encode(event)
        line.append(10)
        if files.fileExists(atPath: current.path) {
            let handle = try FileHandle(forWritingTo: current)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: line)
        } else {
            try line.write(to: current, options: .atomic)
        }
        return event
    }

    func export(all: Bool, prefix: String = "Hither") throws -> URL {
        let destination = files.temporaryDirectory.appendingPathComponent("\(prefix)-\(UUID()).jsonl")
        let sources = try all ? sessions() : [current]
        try Data().write(to: destination)
        let handle = try FileHandle(forWritingTo: destination)
        defer { try? handle.close() }
        for url in sources { try handle.write(contentsOf: Data(contentsOf: url)) }
        return destination
    }

    func clear() throws {
        for url in try sessions() { try files.removeItem(at: url) }
    }
}
