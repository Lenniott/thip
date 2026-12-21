import Foundation

let id = Data([1, 2, 3, 4])
let scan = Sticker.fingerprint(family: "miFare", id: id)!
let other = Sticker.fingerprint(family: "miFare", id: Data([4, 3, 2, 1]))!
precondition(Sticker.fingerprint(family: "miFare", id: Data()) == nil)
let code = Sticker.generateCode()
precondition(code.count == 10 && code.utf8.allSatisfy { (48...57).contains($0) })
var key = Sticker(name: "Kitchen", identity: scan, code: code)
precondition(key.accepts(code: "tenp recovery code\nDate: 17 Dec 2026\nCode: \(code)"))
precondition(key.accepts(code: "te•on•p recovery code\nDate: 17 Dec 2026\nCode: \(code)"))
precondition(!key.accepts(code: "tenp recovery code\nDate: 17 Dec 2026\nCode: XXXX-XXXX-XXXX"))
precondition(!key.setupComplete)
precondition(key.matches(scan))
precondition(!key.matches(other))
precondition(!key.matches(Sticker.fingerprint(family: "iso15693", id: id)!))
precondition(!key.accepts(code: ""))
precondition(!key.accepts(code: String(code.dropLast())))
precondition(key.accepts(code: code.lowercased().replacingOccurrences(of: "-", with: " ")))
key.setupComplete = true
let encoded = try JSONEncoder().encode(key)
precondition(encoded.range(of: Data(code.utf8)) == nil)
let restored = try JSONDecoder().decode(Sticker.self, from: encoded)
precondition(restored == key && restored.accepts(code: code))
let oldKey = Sticker(name: "Desk", identity: scan, code: "ABCD-EFGH-2345")
var legacy = try JSONSerialization.jsonObject(with: JSONEncoder().encode(oldKey)) as! [String: Any]
legacy.removeValue(forKey: "numeric")
legacy["tested"] = true
let oldSticker = try JSONDecoder().decode(Sticker.self, from: JSONSerialization.data(withJSONObject: legacy))
precondition(oldSticker.setupComplete && oldSticker.numeric == nil && oldSticker.accepts(code: "abcd efgh 2345"))
print("Sticker identity, recovery and persistence checks passed.")

let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer { try? FileManager.default.removeItem(at: directory) }
let log = ActivityLog(directory: directory)
precondition(log.entries.isEmpty && log.warning == nil)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
try encoded.write(to: directory.appendingPathComponent("sticker.json"), options: .atomic)
for number in 0...ActivityLog.limit { log.record("Scan attempt #\(number)") }
let reloaded = ActivityLog(directory: directory)
precondition(log.warning == nil && reloaded.warning == nil)
precondition(reloaded.entries == log.entries && log.entries.count == 500)
precondition(log.entries.first!.hasSuffix("Scan attempt #1"))
precondition(log.entries.last!.hasSuffix("Scan attempt #500"))
let report = String(decoding: reloaded.report(version: "tenp build 5", system: "iOS test"), as: UTF8.self)
precondition(report.hasPrefix("tenp build 5 · iOS test"))
precondition(report.hasSuffix(log.entries.joined(separator: "\n") + "\n"))
precondition(!report.contains(code) && !report.contains(key.name) && !report.contains(scan.base64EncodedString()))
print("Log retention, reload, export order and key file isolation passed.")

var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone(identifier: "Europe/London")!
func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
}
let rules = [
    Rule(start: 19*60, end: 23*60),
    Rule(days: [1,7], start: 17*60, end: 23*60),
    Rule(days: [7], start: 14*60, end: 15*60),
    Rule(start: 16*60, end: 18*60),
    Rule(days: [1], start: 9*60, end: 17*60),
    Rule(start: 0, end: 1439, enabled: false)
]
let weekly = Schedule(rules: rules)
let windows = weekly.windows(near: at(19, 12), calendar: calendar)
precondition(windows.contains(at(19, 14)..<at(19, 15)))
precondition(windows.contains(at(19, 16)..<at(19, 23)))
precondition(windows.contains(at(20, 9)..<at(20, 23)))
precondition(windows.contains(at(21, 19)..<at(21, 23)))
precondition(!windows.contains { $0.contains(at(19, 15, 30)) })
precondition(!Rule(days: []).valid && !Rule(start: 100, end: 100).valid)
let overnight = Schedule(rules: [Rule(days: [1], start: 1320, end: 120),
                                 Rule(days: [2], start: 120, end: 180)])
precondition(overnight.windows(near: at(21, 1), calendar: calendar).contains(at(20, 22)..<at(21, 3)))
var plan = weekly
func step(_ action: Schedule.Action, _ date: Date, _ shielded: Bool, _ expected: Bool) {
    let result = plan.resolve(action, now: date, shielded: shielded, windows: windows)
    precondition(result == expected, "Unexpected state at \(date)")
}
step(.check, at(19,14), false, true)
step(.check, at(19,15), true, false)
step(.check, at(19,16), false, true)
step(.unlock, at(19,17), true, false)
step(.check, at(19,20), false, false)
step(.check, at(20,9), false, true)
step(.wait, at(20,10), true, true)
let savedPlan = try JSONEncoder().encode(plan)
plan = try JSONDecoder().decode(Schedule.self, from: savedPlan)
step(.check, at(20,10,10).addingTimeInterval(-1), true, true)
step(.check, at(20,10,10), true, false)
step(.check, at(20,19), false, false)
step(.lock, at(20,20), false, true)
step(.check, at(21,1), true, true)
step(.unlock, at(21,2), true, false)
plan = weekly
step(.check, at(19,14,55), false, true)
step(.wait, at(19,14,55), true, true)
precondition(plan.deadline == at(19,15))
step(.check, at(19,16,5), true, true)
step(.wait, at(19,17), true, true)
step(.unlock, at(19,17,1), true, false)
precondition(plan.deadline == nil)
step(.check, at(20,10), false, true)
print("Weekly merging, gaps, overnight, early unlock, manual locks, countdown and delayed callbacks passed.")

// Schedule hours are wall-clock hours across UK daylight saving transitions.
let night = Schedule(rules: [Rule(days: [1], start: 0, end: 180)])
for (month, day, hours) in [(3, 29, 2), (10, 25, 4)] {
    let midnight = calendar.date(from: DateComponents(year: 2026, month: month, day: day))!
    let period = night.windows(near: midnight, calendar: calendar).first { $0.contains(midnight) }!
    precondition(period.upperBound.timeIntervalSince(midnight) == Double(hours * 3600))
}
plan = weekly
step(.lock, at(19,12), false, true)
step(.wait, at(19,12), true, true)
step(.wait, at(19,12,5), true, true)
precondition(plan.deadline == at(19,12,10))
step(.check, at(19,12,10), true, false)
print("Daylight saving and manual ten-minute recovery passed.")

plan = weekly
step(.timed(at(19,13)), at(19,12), false, true)
step(.attempt(.app(id)), at(19,12,1), true, true)
step(.attempt(.app(id)), at(19,12,2), true, true)
step(.wait, at(19,12,10), true, true)
step(.check, at(19,12,25), true, false)
let recorded = try JSONDecoder().decode(Schedule.self, from: JSONEncoder().encode(plan))
precondition(recorded.sessions?.last?.counts[.app(id)] == 2)
precondition(recorded.sessions?.last?.lost == 2400)
step(.timed(at(19,13)), at(19,12,30), false, true)
step(.check, at(19,13), true, false)
precondition(plan.sessions?.last?.lost == 0)
step(.check, at(19,14), false, true)
step(.unlock, at(19,14,15), true, false)
precondition(plan.sessions?.last?.lost == 2700)
print("Attempt history, timed locks and early unlocks passed.")

var firstLock = LockSession(start: .now, end: .now.addingTimeInterval(3600))
firstLock.counts = [.app(id): 3, .category(id): 2]
var secondLock = LockSession(start: .now, end: .now.addingTimeInterval(600))
secondLock.counts = [.app(id): 1, .website: 2]
precondition(LockSession.attemptTotals([firstLock, secondLock]) == [.app(id): 4, .category(id): 2, .website: 2])
precondition(LockSession.attemptTotals([]).isEmpty)
print("Combined attempt counts keep apps, categories and websites separate.")

let touch = TouchTime(foreplay: 10, business: 15, recovery: 5)
precondition(touch.minutes == 30)
precondition(TouchTime.dailyTouches(weeklySeconds: 45 * 60 * 7, minutes: touch.minutes) == 1.5)
precondition(TouchTime.dailyTouches(weeklySeconds: 0, minutes: touch.minutes) == 0)
precondition(TouchTime.dailyTouches(weeklySeconds: 60, minutes: 0) == nil)
print("Touch time calculation and disabled state passed.")

precondition(TouchTime.baseline.minutes == 60)
precondition(TouchTime.dailyTouches(weeklySeconds: 7 * 3600, minutes: TouchTime.baseline.minutes) == 1)
precondition(TouchTime().minutes == 0)
print("One-hour Touch example and removal passed.")

let emoji = "👩🏽‍🤝‍👩🏼"
precondition(TouchTime.cleanName("  Walk \n") == "Walk")
precondition(TouchTime.displayName("   ") == "Touch")
precondition(TouchTime.cleanName(String(repeating: emoji, count: 17)) == String(repeating: emoji, count: 16))
let walk = TouchTime(foreplay: 10, business: 30, recovery: 5, name: "Walk")
precondition(walk.reportUnit.reminder == "You wanted more time for Walk. Why not do that now?")
precondition(TouchTime().reportUnit.reminder == TouchTime.generalReminder)
let reportUnit = TouchTime.decodeReportUnit(try JSONEncoder().encode(walk.reportUnit))
precondition(reportUnit?.unitName == "Walk" && reportUnit?.minutes == 45)
let legacyTouch = try JSONDecoder().decode(TouchTime.self, from: Data(#"{"foreplay":10,"business":20,"recovery":15}"#.utf8))
precondition(legacyTouch.unitName == "Touch" && legacyTouch.minutes == 45)
precondition(TouchTime.decodeReportUnit(Data("45".utf8))?.minutes == 45)
precondition(TouchTime.decodeReportUnit(Data("0".utf8))?.minutes == 0)
precondition(restored.accepts(code: "thip recovery code\nDate: 17 Dec 2026\nCode: \(code)"))
print("Custom units, legacy settings, and thip recovery messages passed.")

func testScheduleSharing() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".thipschedule")
    defer { try? FileManager.default.removeItem(at: url) }
    let original = [Rule(days: [1, 7], start: 1380, end: 60), Rule(enabled: false)]
    let data = try JSONEncoder().encode(ScheduleFile(original))
    let object = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    precondition(Set(object.keys) == ["version", "rules"])
    for entry in object["rules"] as! [[String: Any]] {
        precondition(Set(entry.keys) == ["days", "start", "end", "enabled"])
    }
    try data.write(to: url)
    var received = try ScheduleFile.read(url)
    precondition(received.count == original.count)
    for i in received.indices {
        precondition(received[i].id != original[i].id)
        received[i].id = original[i].id
    }
    precondition(received == original)
    var future = object
    future["version"] = 2
    for invalid in [Data("broken".utf8), try JSONSerialization.data(withJSONObject: future),
                    try JSONEncoder().encode(ScheduleFile([])),
                    try JSONEncoder().encode(ScheduleFile(original + [Rule(days: [8], enabled: false)])),
                    Data(repeating: 32, count: 300000)] {
        try invalid.write(to: url)
        precondition((try? ScheduleFile.read(url)) == nil)
    }
}
try testScheduleSharing()
print("Whole schedule sharing and invalid file checks passed.")

let morning = Rule(start: 420, end: 540)
let evening = Rule(start: 1140, end: 1260)
let habit = Habit(name: "Run", prepare: 5, doing: 25, reflect: 5, windows: [morning, evening],
                  note: "Take the park route", video: "https://example.com/run.mp4")
precondition(habit.valid && habit.minutes == 35)
precondition(habit.descriptionForSharing.contains(habit.note) && habit.descriptionForSharing.contains(habit.video))
var habitPlan = Schedule(habits: [habit])
let wake = Calendar.current.startOfDay(for: .now).addingTimeInterval(8 * 3600)
precondition(!habitPlan.trigger(window: evening.id, now: wake, shielded: false))
precondition(habitPlan.trigger(window: morning.id, now: wake, shielded: false))
precondition(habitPlan.current?.end == wake.addingTimeInterval(2100))
habitPlan.pendingReason = "I don’t have time"
precondition(habitPlan.resolve(.wait, now: wake, shielded: true, windows: []))
habitPlan = try JSONDecoder().decode(Schedule.self, from: JSONEncoder().encode(habitPlan))
precondition(habitPlan.resolve(.check, now: wake.addingTimeInterval(599), shielded: true, windows: []))
precondition(!habitPlan.resolve(.check, now: wake.addingTimeInterval(601), shielded: true, windows: []))
precondition(habitPlan.sessions?.last?.reason == "I don’t have time")
precondition(habitPlan.sessions?.last?.lost == 1500)
precondition(!habitPlan.trigger(window: morning.id, now: wake.addingTimeInterval(602), shielded: false))
precondition(habitPlan.trigger(window: evening.id, now: wake.addingTimeInterval(43200), shielded: false))
precondition(!habitPlan.resolve(.check, now: wake.addingTimeInterval(45300), shielded: true, windows: []))
precondition(habitPlan.sessions?.last?.reason == nil)
print("Habit windows, combined time, sharing, recovery and reason logging passed.")

var placeHabit = habit
placeHabit.place = .init(latitude: 51, longitude: 0)
var placePlan = Schedule(habits: [placeHabit])
precondition(!placePlan.trigger(window: morning.id, now: wake, shielded: false))
placePlan.inside = [placeHabit.id]
precondition(placePlan.trigger(window: morning.id, now: wake, shielded: false))
placePlan.pendingReason = "Other"
precondition(!placePlan.resolve(.unlock, now: wake.addingTimeInterval(20), shielded: true, windows: []))
precondition(placePlan.sessions?.last?.reason == "Other" && placePlan.pendingReason == nil)
let originalPlan = try JSONDecoder().decode(Schedule.self, from: Data(#"{"rules":[],"scheduled":false}"#.utf8))
precondition(originalPlan.habits == nil && originalPlan.activeHabit == nil)
print("Location gating, immediate recovery and legacy schedule decoding passed.")

var reportPlan = Schedule()
precondition(reportPlan.reportHabit.dailyLabel(3600) == nil)
let stretchSession = LockSession(start: wake, end: wake.addingTimeInterval(600),
                                 habitID: UUID(), habitName: "Stretch", finished: wake.addingTimeInterval(600))
let fixedSession = LockSession(start: wake.addingTimeInterval(700), end: wake.addingTimeInterval(800))
reportPlan.sessions = [stretchSession, fixedSession]
precondition(reportPlan.reportHabit.dailyLabel(30 * 60 * 7) == "3 stretches/day")
precondition(reportPlan.reportHabit.dailyLabel(10 * 60 * 7) == "1 stretch/day")
reportPlan.sessions?.append(LockSession(start: wake.addingTimeInterval(900), end: wake.addingTimeInterval(2700),
                                        habitID: UUID(), habitName: "Run", finished: wake.addingTimeInterval(1200)))
precondition(reportPlan.reportHabit.dailyLabel(60 * 60 * 7) == "2 runs/day")
print("Latest habit comparison, fixed locks and planned duration passed.")
