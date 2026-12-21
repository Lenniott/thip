import Foundation

struct TouchTime: Codable, Equatable {
    static let baseline = TouchTime(foreplay: 10, business: 6, recovery: 44)

    var foreplay = 0
    var business = 0
    var recovery = 0
    var name: String?
    var unitName: String { Self.displayName(name) }
    var minutes: Int { foreplay + business + recovery }

    static func dailyTouches(weeklySeconds: TimeInterval, minutes: Int) -> Double? {
        guard minutes > 0 else { return nil }
        return weeklySeconds / 7 / 60 / Double(minutes)
    }

    static func cleanName(_ name: String) -> String {
        let singleLine = name.components(separatedBy: .newlines).joined(separator: " ")
        return String(singleLine.trimmingCharacters(in: .whitespacesAndNewlines).prefix(16))
            .trimmingCharacters(in: .whitespaces)
    }

    static func displayName(_ name: String?) -> String {
        let cleaned = cleanName(name ?? "")
        return cleaned.isEmpty ? "Touch" : cleaned
    }

    static let generalReminder = "You set this time aside for yourself. What would you like to do instead?"

    struct ReportUnit: Codable, Hashable {
        let minutes: Int
        let name: String

        var unitName: String { name }

        func dailyLabel(_ seconds: TimeInterval) -> String? {
            guard let value = TouchTime.dailyTouches(weeklySeconds: seconds, minutes: minutes) else { return nil }
            let rounded = (value * 10).rounded() / 10
            let amount = rounded == 0 ? "<0.1" : rounded.formatted(.number.precision(.fractionLength(0...1)))
            let noun = name.lowercased()
            let plural: String
            if noun.hasSuffix("ch") || noun.hasSuffix("sh") || noun.hasSuffix("x") {
                plural = noun + "es"
            } else if noun.hasSuffix("s") || noun.hasSuffix("ing") || noun.contains(" ") {
                return "\(amount) × \(name)/day"
            } else {
                plural = noun + "s"
            }
            return "\(amount) \(rounded == 1 ? noun : plural)/day"
        }

        var reminder: String {
            guard minutes > 0 else { return TouchTime.generalReminder }
            return "You wanted more time for \(unitName). Why not do that now?"
        }
    }

    var reportUnit: ReportUnit { ReportUnit(minutes: minutes, name: unitName) }

    private static var file: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:
            "group.com.benjaminmizrany.tenp.b126eb4fc.release")?.appendingPathComponent("touch-minutes")
    }

    static func publish(_ reportUnit: ReportUnit) throws {
        guard let file = Self.file else { throw CocoaError(.fileWriteUnknown) }
        let data = try JSONEncoder().encode(reportUnit)
        try data.write(to: file, options: [.atomic, .completeFileProtection])
    }

    static func decodeReportUnit(_ data: Data) -> ReportUnit? {
        if let unit = try? JSONDecoder().decode(ReportUnit.self, from: data) { return unit }
        // Earlier builds saved just the minute total.
        guard let minutes = Int(String(decoding: data, as: UTF8.self)) else { return nil }
        return ReportUnit(minutes: minutes, name: "Touch")
    }

    static var savedReportUnit: ReportUnit? {
        guard let file, let data = try? Data(contentsOf: file) else { return nil }
        return decodeReportUnit(data)
    }

    static var currentReportUnit: ReportUnit {
        savedReportUnit ?? ReportUnit(minutes: 0, name: "")
    }
}
