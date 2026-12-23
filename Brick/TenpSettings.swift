import SwiftUI
import UIKit
import CoreLocation

struct TenpSettings: View {
    @ObservedObject var model: Restrictions
    let blocks: RoomBlocks
    @AppStorage("roomLearningPrompts") private var prompts = true
    @AppStorage("quickLockMinutes") private var minutes = 30
    @State private var houseSetup = false
    let version: String
    @Environment(\.dismiss) private var dismiss
    @StateObject private var reader = Scanner()
    let replace: () -> Void
    @State private var matched = false
    #if DEBUG
    @AppStorage("roomReaderLogging") private var readerLogging = false
    @State private var readerExport: ReaderExport?
    @State private var readerError: String?
    @State private var exporting = false
    @AppStorage("developerMode") private var developer = false
    #endif

    var body: some View {
        NavigationStack {
            Form {
                if model.shielded {
                    NavigationLink("Lost NFC") {
                        List {
                            if model.plan.activeHabit != nil { UnlockReason(model: model) }
                            NavigationLink("Enter recovery code") { CodeEntry(model: model) }
                                .disabled(!model.hasReason)
                            if let end = model.plan.deadline {
                                Text(timerInterval: Date.distantPast...end).monospacedDigit()
                            } else {
                                Button("Wait 10 minutes") {
                                    model.startWait()
                                    if model.plan.deadline != nil { dismiss() }
                                }.disabled(!model.hasReason)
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
                if !model.shielded {
                    Section("Quick Lock") {
                        Picker("Duration", selection: $minutes) {
                            ForEach(1...1440, id: \.self) { Text("\($0) min").tag($0) }
                        }.pickerStyle(.navigationLink)
                    }
                    Section("Home") {
                        NavigationLink("Home address") {
                            HomeEditor(model: model, locations: model.locations)
                        }
                        NavigationLink {
                            LearnRoom(monitor: blocks.monitor, tracker: blocks.monitor.rooms)
                        } label: {
                            Label("Learn a room", systemImage: "plus.viewfinder")
                        }
                        Toggle("Room learning prompts", isOn: $prompts)
                        Button { houseSetup = true } label: {
                            Label("House setup", systemImage: "house")
                        }
                    }
                }
                Section {
                    NavigationLink("FAQ") { FAQ() }
                    NavigationLink("Privacy policy") { PrivacyPolicy() }
                } footer: { Text(version) }
                #if DEBUG
                Toggle("Developer mode", isOn: $developer).disabled(model.shielded)
                if developer {
                    Section {
                        Toggle("Record room reader log", isOn: $readerLogging)
                        Button("Export room reader log") {
                            exporting = true
                            Task {
                                defer { exporting = false }
                                do {
                                    let url = try await blocks.monitor.readerLog.export()
                                    readerExport = ReaderExport(url: url)
                                    readerError = blocks.monitor.readerLog.errorMessage
                                } catch { readerError = error.localizedDescription }
                            }
                        }.disabled(exporting)
                        if let readerError { Text(readerError).foregroundStyle(.secondary) }
                    } footer: {
                        Text("Records sensor summaries, Bluetooth signal strengths, room names, predictions and test corrections on this iPhone.")
                    }
                    .sheet(item: $readerExport) { item in
                        RoomLogShare(url: item.url)
                    }
                    LabeledContent("Screen Time", value: model.permission)
                    LabeledContent("Policy", value: model.state.rawValue)
                    Text("If recovery fails, turn off thip only in Settings → Screen Time → Apps with Screen Time Access.")
                }
                #endif
            }
            .navigationTitle("Settings")
            .fullScreenCover(isPresented: $houseSetup) {
                HouseSetup(blocks: blocks, restrictions: model)
            }
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

#if DEBUG
private struct ReaderExport: Identifiable {
    let url: URL
    var id: URL { url }
}

private struct RoomLogShare: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, _ in try? FileManager.default.removeItem(at: url) }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
#endif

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


struct HomeEditor: View {
    @ObservedObject var model: Restrictions
    @ObservedObject var locations: HabitLocations
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                TextField("Street, town and postcode", text: $address, axis: .vertical)
                    .textContentType(.fullStreetAddress)
                Button("Use current location") {
                    locations.place = nil
                    locations.chooseHere()
                }
            } footer: {
                Text("Habits run within 150 metres of home. Allow Always location access for arrivals and departures.")
            }
            if let message = error ?? locations.issue ?? model.issue { Text(message).foregroundStyle(.red) }
            Button("Save address") {
                Task {
                    saving = true
                    defer { saving = false }
                    do {
                        let places = try await CLGeocoder().geocodeAddressString(address)
                        guard let point = places.first?.location?.coordinate else {
                            error = "Enter a more precise address."
                            return
                        }
                        locations.requestAccess()
                        await save(.init(latitude: point.latitude, longitude: point.longitude), label: address)
                    } catch { self.error = "Couldn’t find that address. Check the postcode and try again." }
                }
            }.disabled(address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .navigationTitle("Home address")
        .disabled(saving)
        .onAppear { address = model.plan.home?.address ?? "" }
        .onChange(of: locations.place) { _, point in
            if let point { Task { await save(point, label: "Home") } }
        }
    }

    private func save(_ point: Habit.Place, label: String) async {
        if await model.setHome(.init(address: label, place: point)) { dismiss() }
    }
}
