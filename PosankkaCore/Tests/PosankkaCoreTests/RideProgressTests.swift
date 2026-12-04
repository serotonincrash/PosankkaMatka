import Foundation
import Testing
import FoliBusAPI
@testable import PosankkaCore

/// Stops on a straight east-west street, 0.01° of longitude apart.
private func ride(_ count: Int) -> RideProgress {
    RideProgress(stops: (0..<count).map {
        .init(name: "S\($0)", coordinate: Foli.Coordinate(latitude: 60, longitude: Double($0) * 0.01))
    })
}

private func at(_ longitude: Double) -> Foli.Coordinate {
    Foli.Coordinate(latitude: 60, longitude: longitude)
}

@Test func rideBeforeTheFirstStopHeadsForIt() {
    var progress = ride(4)
    progress.advance(to: at(-0.004))
    #expect(progress.nextStop?.name == "S0")
}

@Test func rideBetweenStopsHeadsForTheOneAhead() {
    var progress = ride(4)
    progress.advance(to: at(0.015))
    #expect(progress.nextStop?.name == "S2")
}

@Test func rideNeverGoesBack() {
    var progress = ride(4)
    progress.advance(to: at(0.025))
    progress.advance(to: at(0.012))
    #expect(progress.nextStop?.name == "S3")
}

@Test func rideJumpsAtMostTheLookahead() {
    var progress = ride(8)
    progress.advance(to: at(0.065))
    #expect(progress.nextIndex == RideProgress.lookahead)
    // Catches up over the next fixes.
    progress.advance(to: at(0.065))
    #expect(progress.nextStop?.name == "S6")
    progress.advance(to: at(0.065))
    #expect(progress.nextStop?.name == "S7")
}

@Test func rideStaysOnTheLastStop() {
    var progress = ride(3)
    progress.advance(to: at(0.05))
    #expect(progress.nextStop?.name == "S2")
}
