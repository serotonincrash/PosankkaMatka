import Foundation
import Testing
import FoliBusAPI
@testable import PosankkaCore

/// Stops A and B ~110 m apart on a north–south line at longitude 0.
private let stopCoordinates: [Foli.Stop.ID: Foli.Coordinate] = [
    "A": Foli.Coordinate(latitude: 0, longitude: 0),
    "B": Foli.Coordinate(latitude: 0.001, longitude: 0),
]

private func bus(last: String? = "A", next: String? = "B", origin: TimeInterval = 1000, lat: Double, lon: Double) -> Foli.VehicleLocation {
    Foli.VehicleLocation(
        recordedAtTime: 0, validUntilTime: 0, lineRef: "5A", directionRef: "1",
        publishedLineName: "5A", operatorRef: "x", originAimedDepartureTime: origin,
        monitored: true, inCongestion: false, inPanic: false,
        longitude: lon, latitude: lat, vehicleRef: "v1",
        vehicleAtStop: false, nextStopPointRef: last,
        onwardCalls: next.map { [.init(stopPointRef: $0)] } ?? []
    )
}

private func isOffTrip(_ watch: OffTripWatch, _ vehicle: Foli.VehicleLocation, at seconds: TimeInterval) -> Bool {
    watch.isOffTrip(vehicle, at: Date(timeIntervalSince1970: seconds)) { stopCoordinates[$0] }
}

/// ~0.009° of longitude ≈ 1 km at the equator.
private let farLon = 0.02

@Test func farAndStalledIsOffTrip() {
    var watch = OffTripWatch()
    watch.update(with: [bus(lat: 0, lon: farLon)], at: Date(timeIntervalSince1970: 0))
    // Still far a moment later: not stalled long enough yet.
    watch.update(with: [bus(lat: 0, lon: farLon + 0.001)], at: Date(timeIntervalSince1970: 60))
    #expect(!isOffTrip(watch, bus(lat: 0, lon: farLon + 0.001), at: 60))
    watch.update(with: [bus(lat: 0, lon: farLon + 0.002)], at: Date(timeIntervalSince1970: 120))
    #expect(isOffTrip(watch, bus(lat: 0, lon: farLon + 0.002), at: 120))
}

@Test func stalledNearItsStopsIsOnTrip() {
    // A long wait at a stop, or stuck in traffic.
    var watch = OffTripWatch()
    watch.update(with: [bus(lat: 0.0005, lon: 0.001)], at: Date(timeIntervalSince1970: 0))
    watch.update(with: [bus(lat: 0.0005, lon: 0.001)], at: Date(timeIntervalSince1970: 600))
    #expect(!isOffTrip(watch, bus(lat: 0.0005, lon: 0.001), at: 600))
}

@Test func farButProgressingIsOnTrip() {
    // A detour that keeps passing stops: progress resets the stall timer.
    var watch = OffTripWatch()
    watch.update(with: [bus(lat: 0, lon: farLon)], at: Date(timeIntervalSince1970: 0))
    watch.update(with: [bus(last: "B", next: "C", lat: 0, lon: farLon)], at: Date(timeIntervalSince1970: 100))
    watch.update(with: [bus(last: "B", next: "C", lat: 0, lon: farLon)], at: Date(timeIntervalSince1970: 180))
    #expect(!isOffTrip(watch, bus(last: "B", next: "C", lat: 0, lon: farLon), at: 180))
}

@Test func newTripResetsTheStall() {
    var watch = OffTripWatch()
    watch.update(with: [bus(lat: 0, lon: farLon)], at: Date(timeIntervalSince1970: 0))
    watch.update(with: [bus(origin: 2000, lat: 0, lon: farLon)], at: Date(timeIntervalSince1970: 150))
    #expect(!isOffTrip(watch, bus(origin: 2000, lat: 0, lon: farLon), at: 150))
}

@Test func atTheLastStopMeasuresFromIt() {
    var watch = OffTripWatch()
    watch.update(with: [bus(next: nil, lat: 0, lon: farLon)], at: Date(timeIntervalSince1970: 0))
    #expect(isOffTrip(watch, bus(next: nil, lat: 0, lon: farLon), at: 200))
    // Unknown stops: no basis to judge.
    var unknown = OffTripWatch()
    unknown.update(with: [bus(last: "X", next: "Y", lat: 0, lon: farLon)], at: Date(timeIntervalSince1970: 0))
    #expect(!isOffTrip(unknown, bus(last: "X", next: "Y", lat: 0, lon: farLon), at: 200))
}
