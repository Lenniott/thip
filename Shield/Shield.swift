import ManagedSettings
import Foundation

final class Shield: ShieldActionDelegate {
    private func respond(_ completion: (ShieldActionResponse) -> Void) {
        if #available(iOS 26.5, *), ScheduleStore.currentHabit != nil {
            completion(.openParentalControlsApp)
        } else {
            completion(.close)
        }
    }

    override func handle(action: ShieldAction, for application: ApplicationToken,
                         completionHandler: @escaping (ShieldActionResponse) -> Void) {
        if let data = try? JSONEncoder().encode(application) {
            _ = try? ScheduleStore.update(.attempt(.app(data)))
        }
        respond(completionHandler)
    }

    override func handle(action: ShieldAction, for category: ActivityCategoryToken,
                         completionHandler: @escaping (ShieldActionResponse) -> Void) {
        if let data = try? JSONEncoder().encode(category) {
            _ = try? ScheduleStore.update(.attempt(.category(data)))
        }
        respond(completionHandler)
    }

    override func handle(action: ShieldAction, for webDomain: WebDomainToken,
                         completionHandler: @escaping (ShieldActionResponse) -> Void) {
        _ = try? ScheduleStore.update(.attempt(.website))
        respond(completionHandler)
    }
}
