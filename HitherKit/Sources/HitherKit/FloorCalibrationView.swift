import CoreMotion
import SwiftUI
import UIKit

struct FloorCalibrationView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var altimeter = CMAltimeter()
    @State private var stream: UUID?
    @State private var capture: UUID?
    @State private var started = 0.0
    @State private var samples = SteadyHeight()
    @State private var first: Double?
    @State private var result: Double?
    @State private var message: String?
    @State private var elapsed: [Double] = []
    @State private var previousIdleSetting: Bool?


    let sweep: Bool
    let rejected: (Double, [Double]) -> Void
    let complete: (Double, [Double]) -> Void

    var body: some View {
        NavigationStack {
            Form {
                if let result {
                    Text(result, format: .number.precision(.fractionLength(2))) + Text(" m")
                    Button(sweep ? "Done" : "Save floor height") {
                        complete(result, elapsed)
                        dismiss()
                    }
                } else {
                    Text(instruction)
                    if capture != nil {
                        ProgressView("Hold still…")
                        Button("Retry", action: reset)
                    } else {
                        Button(first == nil ? "Take first reading" : "Take second reading", action: measure)
                        if first != nil { Button("Start over", action: reset) }
                    }
                }
                if let message { Text(message).foregroundStyle(.secondary) }
            }
            .navigationTitle(sweep ? "Phone height check" : "Calibrate floors")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .onAppear {
            previousIdleSetting = UIApplication.shared.isIdleTimerDisabled
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onDisappear {
            stop()
            if let previousIdleSetting { UIApplication.shared.isIdleTimerDisabled = previousIdleSetting }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                reset()
                message = "Calibration paused. Start again when ready."
            }
        }
    }

    private var instruction: String {
        if sweep {
            return first == nil ? "Set the phone on the floor and take the first reading."
                : "Stay in the same spot. Tap to take the second reading, then hold the phone overhead until it vibrates."
        }
        return first == nil ? "Start on either floor. Hold the phone at waist height, then tap to take the first reading."
            : "Go to the other floor. Hold the phone at the same height, then tap to take the second reading."
    }

    private func measure() {
        guard CMAltimeter.isRelativeAltitudeAvailable() else {
            message = "The barometer is unavailable."
            return
        }
        message = nil
        let id = UUID()
        capture = id
        started = ProcessInfo.processInfo.systemUptime
        samples = SteadyHeight()
        if stream == nil {
            let session = UUID()
            stream = session
            altimeter.startRelativeAltitudeUpdates(to: .main) { reading, error in
                guard stream == session else { return }
                guard let reading, error == nil else {
                    reset()
                    message = "The barometer could not provide a reading."
                    return
                }
                collect(height: reading.relativeAltitude.doubleValue, at: reading.timestamp)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
            guard capture == id else { return }
            capture = nil
            if first == nil { stop() }
            message = "Couldn't get a steady reading. Hold the phone still and try again."
        }
    }

    private func collect(height: Double, at time: Double) {
        guard capture != nil, time >= started else { return }
        // Give the pressure reading time to settle after the stairs or lift.
        if first != nil && time - started < (sweep ? 3 : 2) { return }
        guard let value = samples.add(height, at: time) else { return }
        capture = nil
        elapsed.append(ProcessInfo.processInfo.systemUptime - started)
        if let first {
            let difference = value - first
            guard let spacing = FloorHeight.measuredSpacing(change: difference, sweep: sweep) else {
                rejected(difference, elapsed)
                elapsed.removeLast()
                let measured = abs(difference).formatted(.number.precision(.fractionLength(2)))
                let expected = sweep ? "more than 0.2 m" : "1.8–5 m between floors"
                message = "Measured \(measured) m. Expected \(expected). Wait a moment at the second position and try again."
                return
            }
            result = spacing
            stop()
        } else {
            first = value
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    private func stop() {
        stream = nil
        capture = nil
        altimeter.stopRelativeAltitudeUpdates()
    }

    private func reset() {
        stop()
        samples = SteadyHeight()
        first = nil
        result = nil
        elapsed = []
        message = nil
    }
}
