import Foundation

struct Habit: Codable, Identifiable, Equatable {
    static let appExceptionLimit = 2

    var id = UUID()
    var name = ""
    var prepare = 0
    var doing = 10
    var reflect = 0
    var threshold = 1
    var enabled = true
    var windows = [Rule(start: 0, end: 1439)]
    var note = ""
    var video = ""
    var selection: Data?
    var exclusions: Data?
    var allowedApps: Data?
    var place: Place?

    enum Kind: String, Codable, CaseIterable {
        case detox, focus, reminder, limit

        var usesRoom: Bool { self == .reminder || self == .limit }
    }
    // Habits saved before the template picker use the original phone-use trigger.
    var kind: Kind?
    var roomID: UUID?
    var readAloud: Bool?
    var breathingVideo: Bool?

    struct Place: Codable, Equatable {
        let latitude: Double
        let longitude: Double
    }

    var minutes: Int { prepare + doing + reflect }
    var validVideo: Bool {
        video.isEmpty || (URL(string: video)?.scheme == "https" && URL(string: video)?.host != nil)
    }

    var validWindows: Bool {
        !windows.isEmpty && windows.allSatisfy { $0.valid && ($0.end - $0.start + 1440) % 1440 >= 15 }
    }

    var valid: Bool {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, validVideo else { return false }
        switch kind {
        case .detox, .focus:
            return windows.count == 1 && windows[0].valid && (kind == .detox || (1...240).contains(doing))
        case .reminder: return roomID != nil
        case .limit: return roomID != nil && selection != nil && (1...240).contains(doing) && (1...240).contains(threshold)
        case nil: break
        }
        return [prepare, doing, reflect].allSatisfy { (0...240).contains($0) } && minutes > 0 &&
        (1...1440).contains(threshold) && validWindows &&
        windows.allSatisfy { ($0.end - $0.start + 1440) % 1440 >= threshold } &&
        validVideo
    }

    var descriptionForSharing: String {
        let times = windows.map { rule in
            let names = Calendar.current.shortWeekdaySymbols
            let days = rule.days.count == 7 ? "Every day" : rule.days.sorted().map { names[$0-1] }.joined(separator: ", ")
            return days + String(format: " %02d:%02d–%02d:%02d", rule.start/60, rule.start%60, rule.end/60, rule.end%60)
        }
        if let kind {
            let trigger: [String]
            switch kind {
            case .reminder: trigger = ["On room entry · Until done"]
            case .limit: trigger = ["After \(threshold) min in selected apps · Block for \(doing) min"]
            case .detox, .focus: trigger = times
            }
            return ([name] + trigger + [note, video]).filter { !$0.isEmpty }.joined(separator: "\n")
        }
        return ([name, "Prepare \(prepare) min · Do \(doing) min · Reflect \(reflect) min",
                 "After \(threshold) min of phone use"] + times + [note, video])
            .filter { !$0.isEmpty }.joined(separator: "\n")
    }
}
