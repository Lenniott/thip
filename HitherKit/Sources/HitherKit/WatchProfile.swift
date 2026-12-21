import Foundation

/// One room's evidence, frozen at Watch start. Compare devices only at the
/// same labelled location so moving the phone between rooms isn't drift.
struct WatchProfile {
    typealias Levels = [UUID: Double]
    let base: Levels
    let visits: [Levels]
    let weights: Levels

    private(set) var specificity: Levels = [:]

    // Compare typical strengths across rooms. A ubiquitous device can still
    // distinguish rooms if its signal strength varies between them.
    static func contrasted(_ profiles: [UUID: Self]) -> [UUID: Self] {
        var typical: [UUID: Levels] = [:]
        for (room, profile) in profiles where !profile.weights.isEmpty {
            var values: [UUID: [Double]] = [:]
            for snapshot in [profile.base] + profile.visits {
                for (id, value) in snapshot { values[id, default: []].append(value) }
            }
            typical[room] = values.mapValues(median)
        }
        guard typical.count > 1 else { return profiles }
        var result = profiles
        for (room, levels) in typical {
            var factors: Levels = [:]
            for (id, level) in levels {
                let similar = typical.filter { other, values in
                    other != room && values[id].map { abs($0 - level) < 6 } == true
                }.count
                factors[id] = 1 - 0.6 * Double(similar) / Double(typical.count - 1)
            }
            result[room]?.specificity = factors
        }
        return result
    }

    init(room: Room) {
        self.init(base: room.centre?.levels ?? room.fingerprint, visits: room.corrections ?? [])
    }

    init(base: Levels, visits: [Levels]) {
        self.base = base
        self.visits = Array(visits.filter { $0.count >= 3 }.suffix(5))
        let snapshots = (base.isEmpty ? [] : [base]) + self.visits
        var seen: [UUID: Int] = [:]
        var residuals: [UUID: [Double]] = [:]
        for (index, snapshot) in snapshots.enumerated() {
            for id in snapshot.keys { seen[id, default: 0] += 1 }
            for earlier in snapshots.prefix(index) {
                var changes: Levels = [:]
                for (id, value) in snapshot {
                    if let old = earlier[id] { changes[id] = value - old }
                }
                guard changes.count >= 3 else { continue }
                let common = Self.median(Array(changes.values))
                for (id, change) in changes {
                    residuals[id, default: []].append(abs(change - common))
                }
            }
        }
        var trust: Levels = [:]
        for (id, count) in seen {
            // Smooth coverage for short visits. A common change in attenuation
            // affects all peers equally and therefore carries no drift penalty.
            let coverage = Double(count + 1) / Double(snapshots.count + 1)
            let drift = residuals[id].map(Self.median) ?? 0
            trust[id] = coverage / (1 + pow(drift / 8, 2))
        }
        weights = trust
    }

    private static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        return (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
    }

    func match(_ observed: Levels) -> (shared: Int, score: Double?) {
        var shared = 0
        var best: Double?
        for snapshot in [base] + visits {
            let pairs = snapshot.compactMap { id, reference -> (delta: Double, weight: Double, support: Double)? in
                guard let value = observed[id], let weight = weights[id] else { return nil }
                return (value - reference, weight * (specificity[id] ?? 1), weight)
            }.sorted { $0.delta < $1.delta }
            shared = max(shared, pairs.count)
            guard pairs.count >= 3 else { continue }
            let total = pairs.reduce(0.0) { $0 + $1.weight }
            // Require support equivalent to at least two reliable peers.
            let support = pairs.reduce(0.0) { $0 + $1.support }
            guard support >= 2 else { continue }
            var cumulative = 0.0
            var centre = 0.0
            for (index, pair) in pairs.enumerated() {
                cumulative += pair.weight
                if cumulative >= total / 2 {
                    centre = cumulative == total / 2 && index + 1 < pairs.count
                        ? (pair.delta + pairs[index + 1].delta) / 2 : pair.delta
                    break
                }
            }
            var error = 0.0
            for pair in pairs {
                let absolute = min(20, abs(pair.delta))
                let relative = min(20, abs(pair.delta - centre))
                error += pair.weight * (0.6 * absolute + 0.4 * relative)
            }
            let score = error / total + 4 * (1 - support / Double(pairs.count))
            best = min(best ?? score, score)
        }
        return (shared, best)
    }
}
