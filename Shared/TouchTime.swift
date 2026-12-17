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

    struct ReportUnit: Codable {
        let minutes: Int
        let name: String

        var unitName: String { TouchTime.displayName(name) }
    }

    var reportUnit: ReportUnit { ReportUnit(minutes: minutes, name: unitName) }

    private static var file: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:
            "group.com.benjaminmizrany.tenp.b126eb4fc.release")?.appendingPathComponent("touch-minutes")
    }

    func publish() throws {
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

    static var currentReportUnit: ReportUnit {
        if let file, let data = try? Data(contentsOf: file), let unit = decodeReportUnit(data) {
            return unit
        }
        return baseline.reportUnit
    }
}
