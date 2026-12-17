#if DEBUG
import Combine
import Foundation

// Only record fixed descriptions, public app metadata and numeric errors.
// Never pass user input, sticker data or framework error descriptions here.
final class ActivityLog: ObservableObject {
    static let shared = ActivityLog(directory: .applicationSupportDirectory)
    static let limit = 500
    private let file: URL
    private let timestamp: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    @Published private(set) var entries: [String] = []
    @Published private(set) var warning: String?

    init(directory: URL) {
        file = directory.appendingPathComponent("activity.log")
        do {
            let text = try String(contentsOf: file, encoding: .utf8)
            entries = text.split(separator: "\n").suffix(Self.limit).map(String.init)
        } catch CocoaError.fileReadNoSuchFile {
            // New installation or upgrade from the in-memory log.
        } catch {
            warning = "Earlier events could not be loaded."
        }
    }

    func record(_ event: String) {
        entries = Array(entries.suffix(Self.limit - 1)) + [timestamp.string(from: Date()) + "  " + event]
        do {
            var directory = file.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var options = URLResourceValues()
            options.isExcludedFromBackup = true
            try directory.setResourceValues(options)
            try Data(lines.utf8).write(to: file, options: [.atomic, .completeFileProtection])
        } catch {
            warning = "Log storage failed. Export before closing thip."
        }
    }

    private var lines: String { entries.joined(separator: "\n") + "\n" }

    func report(version: String, system: String) -> Data {
        Data("\(version) · \(system)\nActivity in UTC, oldest first\n\n\(lines)".utf8)
    }
}

#else
struct ActivityLog { static let shared = ActivityLog(); func record(_ message: String) {} }
#endif
