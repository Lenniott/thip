import SwiftUI

public struct LocationSettings: View {
    @ObservedObject private var monitor: RoomMonitor
    @ObservedObject private var tracker: RoomTracker
    @State private var setup = false
    @Environment(\.scenePhase) private var phase

    public init(_ monitor: RoomMonitor) {
        self.monitor = monitor
        self.tracker = monitor.rooms
    }

    public var body: some View {
        Form {
            if monitor.radio != "On" { BluetoothSection(model: monitor) }
            Section {
                Button("Configure rooms (\(monitor.locations.count))") {
                    monitor.setup(true)
                    setup = true
                }
                NavigationLink("Register iBeacons (\(monitor.beacons.count))") {
                    BeaconSetup(watch: monitor)
                }
                Button("Allow location for Watch and calibration") { monitor.requestLocationAccess() }
                if let message = tracker.message, tracker.failed { Text(message) }
                if let issue = monitor.issue { Text(issue) }
            }
            Section {
                Stepper("Recognition window · \(monitor.windowSeconds) s", value: $monitor.windowSeconds, in: 1...60)
            } footer: {
                Text("Longer windows smooth brief changes. The app decides when to act.")
            }
            if monitor.running && monitor.mode == .automatic && !monitor.beacons.isEmpty {
                Text("Use Watch mode for live iBeacon readings.")
            }
            if monitor.running {
                Section("Live readings") {
                    LabeledContent("Candidate", value: monitor.reading?.candidate?.name ?? "Unknown")
                    LabeledContent("Window winner", value: monitor.reading?.room?.name ?? "Unknown")
                    ForEach(monitor.reading?.beacons ?? []) { beacon in
                        LabeledContent(beacon.target.name, value: beacon.rssi.map { "\($0) dBm" } ?? beacon.status)
                    }
                }
            }
        }
        .navigationTitle("Locations")
        .onAppear { monitor.refresh() }
        .sheet(isPresented: $setup, onDismiss: { monitor.setup(false) }) {
            GuidedSetup(model: monitor, tracker: tracker)
                .interactiveDismissDisabled(tracker.active)
        }
        .onChange(of: phase) {
            if phase == .active { monitor.refresh() }
            if phase == .background && setup { tracker.interrupt(); tracker.leaveGuide() }
        }
    }
}

private struct MonitoringLifecycle: ViewModifier {
    @Environment(\.scenePhase) var phase
    @ObservedObject var background: BackgroundMonitor
    let monitor: RoomMonitor
    let enabled: Bool

    func body(content: Content) -> some View {
        content.onChange(of: phase, initial: true) {
            monitor.allowsBackground = enabled
            monitor.inBackground = phase == .background
            if phase == .active { monitor.refresh() }
            if phase == .background {
                monitor.rooms.interrupt()
                monitor.rooms.leaveGuide()
            }
            monitor.reconcile()
            if phase == .active, enabled, monitor.running, monitor.mode == .automatic {
                background.start()
            }
        }
        .onChange(of: background.available) { monitor.reconcile() }
    }
}

public extension View {
    /// Attach to a persistent root view so calibration and sensors follow scene changes.
    func roomMonitoring(_ monitor: RoomMonitor, background: Bool = false) -> some View {
        modifier(MonitoringLifecycle(background: monitor.background, monitor: monitor, enabled: background))
    }
}
