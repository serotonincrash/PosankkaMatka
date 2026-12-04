import Foundation
import Testing
import FoliBusAPI
@testable import PosankkaCore

private func route(_ shortName: String) -> Foli.Route {
    Foli.Route(id: shortName, shortName: shortName, longName: "Line \(shortName)", type: 3, colorHex: nil, textColorHex: nil)
}

private func vehicle(_ ref: String, line: String, lat: Double, lon: Double) -> Foli.VehicleLocation {
    Foli.VehicleLocation(
        recordedAtTime: 0, validUntilTime: 0, lineRef: line, directionRef: "1",
        publishedLineName: line, operatorRef: "x", monitored: true, inCongestion: false,
        inPanic: false, longitude: lon, latitude: lat, vehicleRef: ref
    )
}

@Test func routesSortByLeadingNumberThenNonNumeric() {
    let sorted = [route("Lautta"), route("15"), route("2A"), route("2")].sortedByLine()
    #expect(sorted.map(\.shortName) == ["2", "2A", "15", "Lautta"])
}

@Test func nearestSortsCapsAndSkipsPositionless() {
    let origin = Foli.Coordinate(latitude: 60.45, longitude: 22.27)
    let stops = [
        Foli.Stop(id: "far", name: "Far", latitude: 60.46, longitude: 22.27),   // ~1.1 km
        Foli.Stop(id: "near", name: "Near", latitude: 60.451, longitude: 22.27), // ~110 m
        Foli.Stop(id: "none", name: "None"),
    ]
    #expect(stops.nearest(to: origin).map(\.stop.id) == ["near", "far"])
    #expect(stops.nearest(to: origin, withinMeters: 500).map(\.stop.id) == ["near"])
    #expect(abs(stops.nearest(to: origin)[0].distance - 111) < 2)
}

@Test func trackerInterpolatesAndFiltersByScope() {
    var tracker = VehicleTracker(scope: .line("15"), interval: 10)
    let t0 = Date(timeIntervalSince1970: 0)
    tracker.update(with: [vehicle("a", line: "15", lat: 0, lon: 0), vehicle("b", line: "7", lat: 0, lon: 0)], at: t0)
    tracker.update(with: [vehicle("a", line: "15", lat: 0.001, lon: 0.002)], at: t0)

    #expect(tracker.positions(at: t0).map(\.id) == ["a"])
    let mid = tracker.positions(at: t0.addingTimeInterval(5))[0].coordinate
    #expect(abs(mid.latitude - 0.0005) < 1e-9 && abs(mid.longitude - 0.001) < 1e-9)
    let late = tracker.positions(at: t0.addingTimeInterval(60))[0].coordinate
    #expect(late == Foli.Coordinate(latitude: 0.001, longitude: 0.002))
}

@Test func trackerJumpsAfterAGapOrALongMove() {
    var tracker = VehicleTracker(scope: .line("15"), interval: 5)
    let t0 = Date(timeIntervalSince1970: 0)
    tracker.update(with: [vehicle("a", line: "15", lat: 0, lon: 0)], at: t0)
    // ~1.1 km in one poll: too far to have driven, so no glide.
    tracker.update(with: [vehicle("a", line: "15", lat: 0.01, lon: 0)], at: t0.addingTimeInterval(5))
    #expect(tracker.positions(at: t0.addingTimeInterval(5))[0].coordinate.latitude == 0.01)
    // Close by, but after a minute away: also no glide.
    tracker.update(with: [vehicle("a", line: "15", lat: 0.0101, lon: 0)], at: t0.addingTimeInterval(65))
    #expect(tracker.positions(at: t0.addingTimeInterval(65))[0].coordinate.latitude == 0.0101)
}
