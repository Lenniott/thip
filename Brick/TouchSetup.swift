import SwiftUI

struct TouchSetup: View {
    var onboarding = false
    @Environment(\.dismiss) private var dismiss
    @AppStorage("touchTimes") private var saved = Data()
    @AppStorage("touchIntroSeen") private var seen = false
    @State private var times = TouchTime.baseline
    @State private var name = ""
    @State private var loaded = false
    @State private var failed = false

    private var unitName: String { TouchTime.displayName(name) }

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    Text("What would you make time for?")
                        .font(.title2.bold())
                    Text("Think of something you’d make time for, like writing a song, helping a neighbour, or sitting close to someone you love. Give that time a name.")
                        .foregroundStyle(.secondary)
                }.padding(.vertical, 8)
            }
            Section {
                TextField("Name this", text: $name, prompt: Text("Touch"))
                    .onChange(of: name) { value in
                        if value.count > 16 { name = String(value.prefix(16)) }
                    }
                duration("Warm-up", $times.foreplay)
                duration("Doing", $times.business)
                duration("Cool-down", $times.recovery)
            } header: {
                Text("Breakdown")
            }
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Label("1 \(unitName) unit = \(times.minutes) min", systemImage: "heart.fill")
                        .font(.headline).foregroundStyle(Color.accentColor)
                    if times.minutes > 0 {
                        Text("We’ll show how many \(unitName) units you spend on your top 3 favourite apps every day.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }.padding(.vertical, 4)
                if times.foreplay != TouchTime.baseline.foreplay ||
                    times.business != TouchTime.baseline.business || times.recovery != TouchTime.baseline.recovery {
                    Button("Use the one-hour example") { times = .baseline }
                }
            }
            Section {
                Button {
                    var updated = times
                    updated.name = TouchTime.cleanName(name)
                    save(updated)
                } label: {
                    Text("Save \(unitName) unit").font(.headline).frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent).controlSize(.large).disabled(times.minutes == 0)
                if onboarding {
                    Button("Skip for now") { seen = true; dismiss() }
                } else if !saved.isEmpty {
                    Button("Remove \(unitName) unit", role: .destructive) { save(TouchTime()) }
                }
            } footer: {
                Text("THIP shows this name when you open a blocked app or website. You can change it in Settings.")
            }
        }
        .navigationTitle("\(unitName) unit")
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let value = try? JSONDecoder().decode(TouchTime.self, from: saved) {
                times = value
                name = value.name ?? ""
            }
        }
        .alert("Couldn’t save your \(unitName) unit. Try again.", isPresented: $failed) { Button("OK") {} }
    }

    private func duration(_ title: String, _ value: Binding<Int>) -> some View {
        Picker(title, selection: value) {
            ForEach(0...240, id: \.self) { Text("\($0) min").tag($0) }
        }.pickerStyle(.navigationLink)
    }

    private func save(_ value: TouchTime) {
        do {
            let data = value.minutes == 0 ? Data() : try JSONEncoder().encode(value)
            try value.publish()
            saved = data
            seen = true
            dismiss()
        } catch { failed = true }
    }
}
