import ManagedSettings
import ManagedSettingsUI
import UIKit

final class Reminder: ShieldConfigurationDataSource {
    private func screen() -> ShieldConfiguration {
        let habit = ScheduleStore.currentHabit
        var button = "Close"
        if #available(iOS 26.5, *), habit != nil { button = "Open THIP" }
        return ShieldConfiguration(
            backgroundBlurStyle: .systemMaterial,
            icon: UIImage(systemName: "heart.fill")?.withTintColor(.systemPink, renderingMode: .alwaysOriginal),
            title: .init(text: habit?.name ?? "THIP", color: .label),
            subtitle: .init(text: habit.map { $0.kind == .reminder ? "Open THIP to finish your task." : "You set aside \($0.minutes) minutes for this habit. Open THIP for your timer and resources." } ?? TouchTime.generalReminder,
                            color: .secondaryLabel),
            primaryButtonLabel: .init(text: button, color: .white),
            primaryButtonBackgroundColor: .systemPink
        )
    }

    override func configuration(shielding application: Application) -> ShieldConfiguration { screen() }
    override func configuration(shielding application: Application, in category: ActivityCategory) -> ShieldConfiguration { screen() }
    override func configuration(shielding webDomain: WebDomain) -> ShieldConfiguration { screen() }
    override func configuration(shielding webDomain: WebDomain, in category: ActivityCategory) -> ShieldConfiguration { screen() }
}
