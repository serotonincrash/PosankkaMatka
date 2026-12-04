import Foundation
import FoliBusAPI

/// The stop a rider on the bus is heading for, worked out from their own
/// location, for when the bus itself isn't being followed (the vehicle feed
/// is too heavy to poll in the background).
public struct RideProgress: Codable, Equatable, Sendable {
    public struct Stop: Codable, Equatable, Sendable {
        public let name: String
        public let coordinate: Foli.Coordinate

        public init(name: String, coordinate: Foli.Coordinate) {
            self.name = name
            self.coordinate = coordinate
        }
    }

    /// The bus's next stop through to the rider's stop, in order.
    public let stops: [Stop]
    /// Index in `stops`; only moves forward, so noise can't send it back.
    public private(set) var nextIndex = 0

    /// Stops the rider can be placed past in one fix; keeps a later pass of a
    /// loop, or the road back on the other side, from being picked.
    static let lookahead = 3

    public init(stops: [Stop]) {
        self.stops = stops
    }

    public var nextStop: Stop? {
        stops.indices.contains(nextIndex) ? stops[nextIndex] : nil
    }

    /// Places the rider on the straight line between stops. Heading for stop
    /// `k` means nearest the line from stop `k - 1` to it; a zero-length line
    /// at the first stop stands for "not there yet".
    public mutating func advance(to location: Foli.Coordinate) {
        guard !stops.isEmpty else { return }
        let points = [stops[0].coordinate] + stops.map(\.coordinate)
        let last = min(nextIndex + Self.lookahead, stops.count - 1)
        guard let hit = Array(points[nextIndex...(last + 1)]).nearestSegment(to: location) else { return }
        nextIndex += hit.index
    }
}
