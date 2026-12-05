import Foundation
import FoliBusAPI

/// Spots buses signed in to a trip they aren't driving: far from the stretch
/// between the stops the feed puts them at, with the trip not progressing.
/// Seen 2026-12-05: a 5A drove 3 km away while its trip sat at one stop for
/// minutes. A delay alone doesn't count (a late bus stays on its route), nor
/// does a detour, which stays near its stretch or keeps passing stops.
public struct OffTripWatch: Sendable {
    /// Further than a detour usually strays from the straight line between stops.
    static let farMeters: Double = 1000
    /// Longer than a normal wait at a stop or between two stops.
    static let stalledSeconds: TimeInterval = 120

    private struct Progress: Equatable, Sendable {
        var lineRef: String
        var origin: TimeInterval?
        var lastStop: Foli.Stop.ID?
        var nextStop: Foli.Stop.ID?

        init(_ vehicle: Foli.VehicleLocation) {
            lineRef = vehicle.lineRef
            origin = vehicle.originAimedDepartureTime
            // `vehicleAtStop` is left out: it flickers while the bus is stalled.
            lastStop = vehicle.nextStopPointRef
            nextStop = vehicle.onwardCalls?.first?.stopPointRef
        }
    }

    /// Each vehicle's trip progress and when it last changed.
    private var progress: [String: (progress: Progress, since: Date)] = [:]

    public init() {}

    /// Takes a full-network poll.
    public mutating func update(with vehicles: [Foli.VehicleLocation], at date: Date) {
        var next: [String: (progress: Progress, since: Date)] = [:]
        for vehicle in vehicles {
            let current = Progress(vehicle)
            let previous = progress[vehicle.id]
            next[vehicle.id] = (current, previous?.progress == current ? previous!.since : date)
        }
        progress = next
    }

    /// Whether `vehicle` is off its trip at `date`. `stops` gives stop
    /// coordinates; unknown stops or a fresh vehicle count as on trip.
    public func isOffTrip(
        _ vehicle: Foli.VehicleLocation,
        at date: Date,
        stops: (Foli.Stop.ID) -> Foli.Coordinate?
    ) -> Bool {
        guard let entry = progress[vehicle.id], entry.progress == Progress(vehicle),
              date.timeIntervalSince(entry.since) >= Self.stalledSeconds,
              let position = vehicle.location else { return false }
        let stretch = [entry.progress.lastStop, entry.progress.nextStop].compactMap { $0.flatMap(stops) }
        guard let first = stretch.first else { return false }
        let nearest = stretch.count == 2
            ? stretch.nearestSegment(to: position)?.point ?? first
            : first
        return position.distance(to: nearest) > Self.farMeters
    }
}
