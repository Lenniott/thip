# HitherKit

A standalone Swift package for indoor room recognition on iPhone, iOS 17 or later. This is a source snapshot. Updates to Hither do not automatically update this copy.

## Add it to another app

1. Copy the HitherKit folder into your repository. In Xcode choose **File → Add Package Dependencies → Add Local**, select the folder containing Package.swift and link HitherKit to your app target.
2. Add the Bluetooth, motion and location usage descriptions in [Example/project.yml](Example/project.yml) to the app's Info settings. Tailor the wording to your app. Optional connected Wi-Fi identification needs the Access WiFi Information capability and precise location. Missing Wi-Fi data is fine.
3. Keep one RoomMonitor on the main thread. Attach the lifecycle modifier to a persistent root view. Put LocationSettings inside a NavigationStack. See [ExampleApp.swift](Example/ExampleApp.swift) for a complete host. To regenerate its project, run `xcodegen generate` in Example.
4. On an iPhone, open **Configure rooms** and record a waist-height centre sample in each room. Use floor labels for multi-floor spaces. Optionally measure the distance between floors and register iBeacons by UUID, major and minor. Calibrate in the receiving app. The package contains no personal calibration or beacon data.

```swift
import HitherKit
import SwiftUI

struct Home: View {
    @StateObject private var monitor = RoomMonitor()

    var body: some View {
        NavigationStack {
            Form {
                NavigationLink("Locations") { LocationSettings(monitor) }
                Button("Start") { monitor.start(mode: .watch) }
                Button("Stop") { monitor.stop() }
                Text(monitor.reading?.room?.name ?? "Unknown")
            }
        }
        .roomMonitoring(monitor)
        .onReceive(monitor.$reading) { reading in
            guard let reading, let room = reading.arrival else { return }
            // Apply your own policy here using room.id.
        }
    }
}
```

## Choose the sensing mode

- `start()` uses Hither's automatic path. Bluetooth fingerprints, device motion and relative altitude feed the short and long windows, route estimate, floor checks and vote. It skips iBeacon ranging, GPS and raw accelerometer and gyro capture.
- `start(mode: .watch)` adds foreground iBeacon ranging, pedometer updates, raw motion and optional location and Wi-Fi capture. Enable precise location for ranging. The package uses the automatic room estimator in both modes. Hither records iBeacons separately. Assigning a beacon to a room makes its room ID available to the host and does not change the fingerprint score.
- `stop()` ends monitoring. Entering room setup pauses listening and dismissing setup resumes it if requested. Changing the recognition window or beacons restarts sampling.

## Decide when to act

Read the published value from the subscription. A reading arrives roughly once per second while the app receives callbacks. Check its timestamp before using a cached reading. Missing signals and ambiguous matches can yield nil. A gap over two seconds resets the evidence window.

- `candidate` and `dwell` give the latest candidate and its continuous duration in seconds. For custom timing, check these on each reading and track the last room acted on in your app.
- `room` is the floor-eligible vote winner. `windowSeconds` defaults to 8 and can be changed from 1 to 60. A window winner can briefly differ from the newest candidate.
- `arrival` is present on the reading that passes Hither's first-seen, vote and floor checks. It requires a different confirmed room before another visit, including across restarts. The package records the visit even if the host skips its action. There are no built-in notifications, schedules or cooldowns.
- `bluetoothLevels`, `relativeHeight`, `floorHint`, `moving`, `sensors`, `beacons` and `beaconSamples` expose the supporting observations. Use `beacon.target.roomID` and optional `beacon.rssi` for app-specific conditions. `monitor.steps` and `monitor.distanceMetres` are cumulative in Watch mode.

Room files and calibration diagnostics stay in Application Support/HitherKit. Preferences, registered beacons and the last visit use HitherKit-prefixed defaults. Keep raw readings local. They can include coordinates, network identifiers and device identifiers.

## Optional background monitoring

Foreground operation is the default. For Hither's automatic background path, integrate the two Widget sources into a Live Activity widget extension, adapt its display name, enable Bluetooth central background operation and NSSupportsLiveActivities in the host, and pass `background: true` to the root modifier. The package attempts a Live Activity on iOS 26 or later. Watch pauses in the background. A Live Activity cannot guarantee continuous readings.

Test on an iPhone with two rooms, a return visit, an unknown area, stairs and a registered beacon. Repeat automatic monitoring with the phone locked and check callback gaps. Verify that quiet hours and other host rules behave as intended.

## Local checks

Run in the package directory with zsh on macOS.

```sh
swiftc Sources/HitherKit/{SignalObservation,SpotCheck,PointData,Rooms,WatchProfile,Route,Recognition}.swift Checks/main.swift -o /tmp/hitherkit-check
/tmp/hitherkit-check
xcodebuild -scheme HitherKit -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/hitherkit-derived build
```
