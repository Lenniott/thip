import HitherKit
import SwiftUI

@main
struct ExampleApp: App {
    @StateObject private var monitor = RoomMonitor()
    @State private var lastVisit = "None"

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                Form {
                    NavigationLink("Location settings") { LocationSettings(monitor) }
                    Button("Start automatic monitoring") { monitor.start() }
                    Button("Start Watch with iBeacons") { monitor.start(mode: .watch) }
                    Button("Stop") { monitor.stop() }
                    LabeledContent("Bluetooth", value: monitor.radio)
                    LabeledContent("Room", value: monitor.reading?.room?.name ?? "Unknown")
                    LabeledContent("Last arrival", value: lastVisit)
                }
                .navigationTitle("Room readings")
            }
            .roomMonitoring(monitor)
            .onReceive(monitor.$reading) { reading in
                guard let arrival = reading?.arrival else { return }
                // Host policy goes here. Use arrival.id for a stable per-room key.
                lastVisit = arrival.name
            }
        }
    }
}
