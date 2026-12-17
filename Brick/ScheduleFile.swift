import Foundation

// Only these fields cross devices. Each import gets fresh local rule IDs.
struct ScheduleFile: Codable {
    private struct Entry: Codable {
        let days: Set<Int>
        let start: Int
        let end: Int
        let enabled: Bool
    }

    private let version: Int
    private let rules: [Entry]

    init(_ rules: [Rule]) {
        version = 1
        self.rules = rules.map { Entry(days: $0.days, start: $0.start, end: $0.end, enabled: $0.enabled) }
    }

    static func read(_ url: URL) throws -> [Rule] {
        guard url.isFileURL, url.pathExtension.lowercased() == "thipschedule" else {
            throw CocoaError(.fileReadUnsupportedScheme)
        }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let limit = 256 * 1024
        guard let data = try handle.read(upToCount: limit + 1), data.count <= limit else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let file = try JSONDecoder().decode(Self.self, from: data)
        let imported = file.rules.map { Rule(days: $0.days, start: $0.start, end: $0.end, enabled: $0.enabled) }
        guard file.version == 1, !imported.isEmpty, imported.allSatisfy(\.valid) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return imported
    }
}
