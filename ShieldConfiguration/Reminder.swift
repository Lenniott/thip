import ManagedSettings
import ManagedSettingsUI
import UIKit

final class Reminder: ShieldConfigurationDataSource {
    private func screen() -> ShieldConfiguration {
        ShieldConfiguration(
            backgroundBlurStyle: .systemMaterial,
            icon: UIImage(systemName: "heart.fill")?.withTintColor(.systemPink, renderingMode: .alwaysOriginal),
            title: .init(text: "THIP", color: .label),
            subtitle: .init(text: TouchTime.savedReportUnit?.reminder ?? TouchTime.generalReminder,
                            color: .secondaryLabel),
            primaryButtonLabel: .init(text: "Close", color: .white),
            primaryButtonBackgroundColor: .systemIndigo
        )
    }

    override func configuration(shielding application: Application) -> ShieldConfiguration { screen() }
    override func configuration(shielding application: Application, in category: ActivityCategory) -> ShieldConfiguration { screen() }
    override func configuration(shielding webDomain: WebDomain) -> ShieldConfiguration { screen() }
    override func configuration(shielding webDomain: WebDomain, in category: ActivityCategory) -> ShieldConfiguration { screen() }
}
