import CoreLocation
import Combine

final class HabitLocations: NSObject, ObservableObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    @Published var place: Habit.Place?
    @Published var issue: String?
    var updated: (() -> Void)?
    private var picking = false

    override init() {
        super.init()
        manager.delegate = self
    }

    func requestAccess() {
        manager.requestAlwaysAuthorization()
    }

    func chooseHere() {
        issue = nil
        picking = true
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse:
            manager.requestAlwaysAuthorization()
            issue = "Allow Always in Location Services so THIP can detect arrivals while closed."
        case .authorizedAlways: manager.requestLocation()
        default: issue = "Allow location access in Settings to use this place."
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if picking { chooseHere() }
        if manager.authorizationStatus == .denied || manager.authorizationStatus == .restricted {
            for region in manager.monitoredRegions {
                locationManager(manager, didDetermineState: .unknown, for: region)
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let point = locations.last?.coordinate else { return }
        picking = false
        place = .init(latitude: point.latitude, longitude: point.longitude)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        issue = error.localizedDescription
    }

    func sync(_ plan: Schedule) {
        let active = (plan.habits ?? []).filter(\.enabled)
        var places: [UUID: Habit.Place] = [:]
        for habit in active where habit.kind == nil { places[habit.id] = habit.place }
        if let home = plan.home {
            places[home.id] = home.place
        }
        for region in manager.monitoredRegions where !places.keys.contains(where: { $0.uuidString == region.identifier }) {
            manager.stopMonitoring(for: region)
        }
        for (id, place) in places {
            let region = CLCircularRegion(center: .init(latitude: place.latitude, longitude: place.longitude),
                                          radius: 150, identifier: id.uuidString)
            if manager.monitoredRegions.contains(where: { ($0 as? CLCircularRegion)?.center.latitude == place.latitude &&
                ($0 as? CLCircularRegion)?.center.longitude == place.longitude && $0.identifier == region.identifier }) {
                manager.requestState(for: region)
            } else {
                manager.startMonitoring(for: region)
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didStartMonitoringFor region: CLRegion) {
        manager.requestState(for: region)
    }

    func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        manager.requestState(for: region)
    }

    func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        manager.requestState(for: region)
    }

    func locationManager(_ manager: CLLocationManager, didDetermineState state: CLRegionState, for region: CLRegion) {
        guard let id = UUID(uuidString: region.identifier) else { return }
        do {
            let plan = try ScheduleStore.update(region: (id, state == .inside))
            defer { updated?() }
            let habits = plan.habits ?? []
            if id != plan.home?.id {
                try Monitoring.installHabits(habits, replacing: habits, inside: plan.inside ?? [])
            }
            try Monitoring.monitorVisit(plan)
        } catch { issue = error.localizedDescription }
    }

    func locationManager(_ manager: CLLocationManager, monitoringDidFailFor region: CLRegion?, withError error: Error) {
        if let region { locationManager(manager, didDetermineState: .unknown, for: region) }
        issue = error.localizedDescription
    }
}
