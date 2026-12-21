import Foundation

struct SignalObservation: Codable, Equatable {
    let deviceId: UUID
    let timestamp: Date
    let rssiDbm: Int?
    let advertisement: [String: Data]
}

