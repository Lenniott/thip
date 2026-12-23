#if DEBUG
import Foundation

/// Serializes prediction writes and exports so a shared snapshot ends on a complete event.
public final class RoomReaderLog: @unchecked Sendable {
    private let directory: URL
    private let queue = DispatchQueue(label: "HitherKit.roomReaderLog")
    private var segment: EventLog?
    private var count = 0
    public var errorMessage: String? { queue.sync { failure } }
    private var failure: String?

    init(directory: URL = URL.applicationSupportDirectory.appending(path: "HitherKit/RoomReader")) {
        self.directory = directory
    }

    private var enabled: Bool {
        let defaults = UserDefaults.standard
        return defaults.bool(forKey: "developerMode") && defaults.bool(forKey: "roomReaderLogging")
    }

    public func record(_ type: String, at time: Date = Date(), fields: @escaping (UUID) -> [String: String]) {
        guard enabled else { return }
        queue.async { [self] in
            do {
                if segment == nil || count >= 1800 {
                    let next = EventLog(directory: directory)
                    _ = try next.begin(["algorithm": WatchReading.version])
                    segment = next
                    count = 0
                }
                guard let segment else { return }
                _ = try segment.append(type, fields(segment.sessionId), at: time)
                count += 1
            } catch { failure = error.localizedDescription }
        }
    }

    public func export() async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [self] in
                continuation.resume(with: Result {
                    let store = EventLog(directory: directory)
                    guard FileManager.default.fileExists(atPath: directory.path),
                          !(try store.sessions()).isEmpty else {
                        throw NSError(domain: "RoomReaderLog", code: 1, userInfo: [
                            NSLocalizedDescriptionKey: failure ?? "No room readings recorded yet. Enable logging and run a room test."
                        ])
                    }
                    return try store.export(all: true, prefix: "THIP-RoomReader")
                })
            }
        }
    }
}
#endif
