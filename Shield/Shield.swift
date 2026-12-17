import ManagedSettings
import Foundation

final class Shield: ShieldActionDelegate {
    override func handle(action: ShieldAction, for application: ApplicationToken,
                         completionHandler: @escaping (ShieldActionResponse) -> Void) {
        if let data = try? JSONEncoder().encode(application) {
            _ = try? ScheduleStore.update(.attempt(.app(data)))
        }
        completionHandler(.close)
    }

    override func handle(action: ShieldAction, for category: ActivityCategoryToken,
                         completionHandler: @escaping (ShieldActionResponse) -> Void) {
        if let data = try? JSONEncoder().encode(category) {
            _ = try? ScheduleStore.update(.attempt(.category(data)))
        }
        completionHandler(.close)
    }

    override func handle(action: ShieldAction, for webDomain: WebDomainToken,
                         completionHandler: @escaping (ShieldActionResponse) -> Void) {
        _ = try? ScheduleStore.update(.attempt(.website))
        completionHandler(.close)
    }
}
