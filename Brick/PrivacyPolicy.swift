import SwiftUI

struct PrivacyPolicy: View {
    var body: some View {
        List {
            Section("On your iPhone") {
                Text("thip works without an account. It doesn’t send your data to a server, track you or use advertising or analytics services.")
                Text("Screen Time permission lets thip apply and remove its own restrictions. thip and its extensions share schedules, recovery timing and lock history on your device.")
            }
            Section("Sticker and recovery") {
                Text("When you start a scan, thip reads the sticker’s identifier. During setup a protected local draft holds the code until you save or discard it. After saving, thip stores your sticker name and one-way hashes of the identifier and recovery code. It doesn’t write to the sticker.")
            }
            Section("Habits") {
                Text("THIP stores habit windows, app selections, notes, video links and early unlock reasons on your phone. THIP stores your home address and coordinates on your phone. Address lookup uses Apple’s geocoding service. Location access lets THIP check whether you’re near home.")
                Text("Loading a video connects to its provider. Sharing a habit includes its name, times, trigger duration, note and video link.")
            }
            Section("Room blocks") {
                Text("Room calibration uses nearby Bluetooth signals and motion. Calibrations, diagnostics and your blocked app selections stay on your iPhone.")
            }
            Section("App usage") {
                Text("The report uses your most recent habit name and duration to show time spent in apps over the last seven days. thip doesn’t store this usage report in your lock history.")
            }
            Section("Lock history") {
                Text("thip saves up to 50 sessions with start and end times and counts of restriction button taps. iOS provides private app or category tokens for display. Website taps are grouped without saving addresses.")
            }
            #if DEBUG
            Section("Diagnostics") {
                Text("thip keeps the last 500 events on your iPhone, including times, software versions, permission changes and scan outcomes. The log excludes sticker names, identifiers and recovery codes.")
                Text("Developer mode can also record room predictions, room names, sensor summaries and test corrections for export.")
                Text("If you export a log, you choose where to send it. The recipient or service you choose controls that copy.")
            }
            #endif
            Section("Your choices") {
                Text("You can delete schedules and replace the sticker while unlocked. You control app permissions in iOS. Deleting thip removes its local data. Delete any exported copies separately.")
                Text("For questions, use the App Support link on thip’s App Store page.")
            }
        }
        .navigationTitle("Privacy policy")
        .navigationBarTitleDisplayMode(.inline)
    }
}
