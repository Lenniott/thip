import SwiftUI
import UIKit

struct TenpSettings: View {
    @ObservedObject var model: Restrictions
    let version: String
    @Environment(\.dismiss) private var dismiss
    @StateObject private var reader = Scanner()
    let replace: () -> Void
    @AppStorage("touchTimes") private var touchTimes = Data()
    @State private var matched = false
    #if DEBUG
    @AppStorage("developerMode") private var developer = false
    #endif

    var body: some View {
        NavigationStack {
            Form {
                if model.shielded {
                    NavigationLink("Lost NFC") {
                        List {
                            NavigationLink("Enter recovery code") { CodeEntry(model: model) }
                            if let end = model.plan.deadline {
                                Text(timerInterval: Date.distantPast...end).monospacedDigit()
                            } else {
                                Button("Wait 10 minutes") {
                                    model.startWait()
                                    if model.plan.deadline != nil { dismiss() }
                                }
                            }
                            if let issue = model.issue { Text(issue) }
                        }.navigationTitle("Lost NFC")
                    }
                } else if let key = model.sticker {
                    Section("NFC") {
                        Button("Test sticker") {
                            matched = false
                            reader.read("Hold the top of your iPhone near the sticker.") { id in
                                matched = key.matches(id)
                                return matched ? nil : "Different sticker."
                            }
                        }
                        Button("Replace sticker", action: replace)
                        if matched { Label("Sticker matched", systemImage: "checkmark.circle") }
                        if !reader.message.isEmpty { Text(reader.message) }
                    }.disabled(!model.canEdit || reader.active)
                }
                Section {
                    let unitName = (try? JSONDecoder().decode(TouchTime.self, from: touchTimes))?.unitName
                        ?? TouchTime.currentReportUnit.unitName
                    NavigationLink("\(unitName) unit") { TouchSetup() }
                    NavigationLink("FAQ") { FAQ() }
                    NavigationLink("Privacy policy") { PrivacyPolicy() }
                } footer: { Text(version) }
                #if DEBUG
                Toggle("Developer mode", isOn: $developer).disabled(model.shielded)
                if developer {
                    LabeledContent("Screen Time", value: model.permission)
                    LabeledContent("Policy", value: model.state.rawValue)
                    Text("If recovery fails, turn off thip only in Settings → Screen Time → Apps with Screen Time Access.")
                }
                #endif
            }
            .navigationTitle("Settings")
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

struct CodeEntry: View {
    @ObservedObject var model: Restrictions
    var testing = false
    @State private var code = ""
    @State private var errorMessage: String?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        Form {
            if testing {
                Text("Paste or type your code to finish the test.")
            }
            SecureField("Recovery code", text: $code).keyboardType(model.sticker?.numeric == true ? .numberPad : .default).autocorrectionDisabled().textInputAutocapitalization(.characters)
            Button {
                guard let text = UIPasteboard.general.string,
                      !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    errorMessage = "No text to paste. Copy your saved recovery code or type it above."
                    return
                }
                code = text
                errorMessage = nil
            } label: {
                Label("Paste recovery code", systemImage: "doc.on.clipboard")
            }
            Button(testing ? "Verify and unlock" : "Unlock") {
                guard model.recover(code) else {
                    errorMessage = "Couldn’t unlock. Check the code and retry."
                    return
                }
                code = ""
                dismiss()
            }.disabled(code.isEmpty)
            if let errorMessage { Text(errorMessage) }
        }
        .navigationTitle("Recovery code")
        .toolbar {
            if testing {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}

private struct FAQ: View {
    var body: some View {
        List {
            DisclosureGroup("Where should I put the sticker?") { Placement() }
            DisclosureGroup("How do I unlock early?") {
                Text("Tap Scan to unlock and hold the top of your iPhone near your sticker. This ends the current session.")
            }
            DisclosureGroup("What if I lose my sticker?") {
                Text("While locked, go to Settings → Lost NFC. Enter your saved recovery code or start a ten-minute wait. The wait continues while thip is closed. Reopen thip if the timer has finished and apps are still locked.")
            }
            DisclosureGroup("Can I replace my sticker?") {
                Text("While unlocked, choose Replace sticker. Saving a new sticker replaces the old key and code. Store your new code off your phone.")
            }
            DisclosureGroup("How do schedules work?") {
                Text("Choose start days and local times. Overlapping or touching windows merge. Gaps restore access. A manual lock lasts for the duration you choose. iOS may apply changes when you next use your phone.")
            }
            DisclosureGroup("What counts as an attempt?") {
                Text("Each tap on an iOS restriction button counts once. Leaving without tapping won’t count. iOS may group attempts by category. Ending a lock early records the time left.")
            }
            DisclosureGroup("Why can I still use some apps?") {
                Text("Screen Time controls which apps and websites can be blocked. Some system features remain available.")
            }
        }.navigationTitle("FAQ")
    }
}
