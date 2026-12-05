//
//  VehicleCardView.swift
//  PosankkaMatka
//

import SwiftUI
import CoreLocation
import FoliBusUI
import PosankkaCore

/// One bus's trip as a live stop rail. Pops itself a few seconds after the
/// trip ends or the bus is lost.
struct VehicleCardView: View {
    let key: TripKey

    var body: some View {
        // The rail's ETAs and the stale note tick; positions change per poll.
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VehicleCardContent(key: key, now: context.date)
        }
        .navigationTitle("Bus \(key.lineRef)")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private enum Ending: Equatable {
    case ended(terminus: String?)
    case lost
}

private enum Phase: Equatable {
    case pending, live, stale, ended, lost
}

private struct VehicleCardContent: View {
    let key: TripKey
    let now: Date
    @Environment(AppModel.self) private var model

    @State private var ending: Ending?
    /// Shown after the trip ends or is lost, when the tracker no longer has the bus.
    @State private var lastJourney: VehicleJourney?

    private var tracked: (journey: VehicleJourney, position: VehicleTracker.Position, lastSeen: Date?)? {
        guard let tracked = model.journey(at: now), tracked.journey.trip.vehicleRef == key.vehicleRef else { return nil }
        return tracked
    }

    private var phase: Phase {
        switch model.tripStatus(at: now) {
        case .live: .live
        case .stale: .stale
        case .ended: .ended
        case .lost: .lost
        case .pending, nil: .pending
        }
    }

    /// See `AppModel.isOffTrip`: the rail's progress and times don't hold.
    private var isOffTrip: Bool {
        switch model.tripStatus(at: now) {
        case .live(let position), .stale(let position, _): model.isOffTrip(position.vehicle)
        default: false
        }
    }

    private var route: Foli.Route? { model.route(forLine: key.lineRef) }
    private var routeColor: Color { route?.color ?? .accentColor }

    var body: some View {
        let tracked = tracked
        let journey = tracked?.journey ?? lastJourney
        Group {
            if let journey {
                rail(journey)
            } else if ending == nil {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                endingBanner
                    .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                title(journey, lastSeen: tracked?.lastSeen)
            }
        }
        .onChange(of: tracked?.position.vehicle, initial: true) { _, _ in
            if let journey = tracked?.journey { lastJourney = journey }
        }
        .onChange(of: phase, initial: true) { _, phase in
            handle(phase)
        }
        .onChange(of: alertEstimate(in: tracked?.journey)) { _, estimate in
            guard let estimate else { return }
            Task { await model.stopAlert.update(eta: estimate.eta, nextStopName: estimate.nextStopName) }
        }
        .sensoryFeedback(trigger: ending) { _, new in
            if case .ended = new { .success } else { nil }
        }
        .task(id: ending) {
            guard ending != nil else { return }
            try? await Task.sleep(for: .seconds(3))
            // Cancelled when the card leaves; skip if something was pushed over it.
            guard !Task.isCancelled, model.selection.vehicle == key else { return }
            model.closeTop()
        }
    }

    // MARK: - Ending

    private func handle(_ phase: Phase) {
        guard ending == nil else { return }
        switch phase {
        case .ended:
            ending = .ended(terminus: lastJourney?.terminus?.name ?? lastJourney?.destinationName)
        case .lost:
            ending = .lost
        default:
            return
        }
        AccessibilityNotification.Announcement(endingText).post()
        if model.stopAlert.active?.attributes.trip == key {
            Task { await model.stopAlert.cancel() }
        }
    }

    private var endingText: String {
        switch ending {
        case .ended(let terminus?): String(localized: "Trip ended at \(terminus)")
        case .ended(nil): String(localized: "Trip ended")
        case .lost: String(localized: "Lost contact with bus \(key.lineRef)")
        case nil: ""
        }
    }

    // MARK: - Rail

    private func rail(_ journey: VehicleJourney) -> some View {
        let slices = RailSlice.slices(for: journey, allPassed: isEnded)
        return ScrollViewReader { proxy in
            List {
                Section {
                    ForEach(journey.calls) { call in
                        row(call, slice: slices[call.id], journey: journey)
                            .id(call.id)
                    }
                } footer: {
                    alertFooter
                }
            }
            .listStyle(.plain)
            // Pinned above the rail, which may be scrolled to the current stop.
            .safeAreaInset(edge: .top, spacing: 0) { endingBanner }
            // Not per stop, which fights the user's scrolling: on open, and again
            // when the trip loads and prepends its earlier stops (the list would
            // otherwise sit at the route's start).
            .task(id: journey.calls.first?.state == .passed) {
                // A scroll in onAppear lands before the list's first layout and is dropped.
                await Task.yield()
                guard ending == nil, let index = journey.nextStopIndex else { return }
                proxy.scrollTo(index, anchor: .center)
            }
        }
    }

    private var isEnded: Bool {
        if case .ended = ending { true } else { false }
    }

    private func row(_ call: VehicleJourney.Call, slice: RailSlice, journey: VehicleJourney) -> some View {
        let isAlerting = model.stopAlert.isAlerting(stopID: call.stopID, trip: journey.trip)
        // Off trip, the rail keeps its stops but drops times and alerts.
        let isAhead = call.state != .passed && ending == nil && !isOffTrip
        return Button {
            if let stop = model.stop(withID: call.stopID) { model.selectStop(stop) }
        } label: {
            HStack(spacing: 12) {
                RailGutter(slice: slice, color: routeColor)
                VStack(alignment: .leading, spacing: 2) {
                    StopRowLabel(stopID: call.stopID, name: call.name)
                        .foregroundStyle(call.state == .passed ? .secondary : .primary)
                    if isAlerting, let distance = alertDistanceText {
                        Text(distance)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                if isAlerting {
                    Image(systemName: "bell.fill")
                        .foregroundStyle(routeColor)
                        .accessibilityHidden(true)
                }
                if isAhead, let eta = call.estimatedArrival(delay: journey.delay) {
                    ETADisplay(arrival: eta, now: now).text
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(call.state == .upcoming ? .secondary : .primary)
                }
            }
        }
        .tint(.primary)
        .listRowInsets(EdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 16))
        .listRowSeparator(.hidden)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenRow(call, journey: journey, isAlerting: isAlerting))
        .accessibilityHint("Opens live arrivals for this stop")
        .accessibilityAddTraits(.isButton)
        .stopInputLabels(stopID: call.stopID, name: call.name)
        .contextMenu {
            if isAhead, call.coordinate != nil, call.estimatedArrival(delay: journey.delay) != nil {
                if isAlerting {
                    Button("Cancel Alert", systemImage: "bell.slash") {
                        Task { await model.stopAlert.cancel() }
                    }
                } else {
                    Button("Alert Me Here", systemImage: "bell") {
                        Task { await setAlert(at: call, journey: journey) }
                    }
                }
            }
        }
    }

    private func spokenRow(_ call: VehicleJourney.Call, journey: VehicleJourney, isAlerting: Bool) -> String {
        var parts = [String(localized: "Stop ID \(call.stopID), \(call.name)")]
        if call.state == .passed || ending != nil {
            parts.append(String(localized: "Passed"))
        } else if !isOffTrip, let eta = call.estimatedArrival(delay: journey.delay) {
            let time = ETADisplay(arrival: eta, now: now).spoken
            if case .current = call.state {
                parts.append(String(localized: "Next stop, \(time)"))
            } else {
                parts.append(time)
            }
        }
        if isAlerting {
            parts.append(String(localized: "Alert set"))
            if let distance = alertDistanceText { parts.append(distance) }
        }
        return parts.joined(separator: ", ")
    }

    // MARK: - Title

    /// Badge and destination over a far-behind warning and freshness, in the nav bar so the
    /// rail scrolls under the bar's edge effect rather than under bare text.
    private func title(_ journey: VehicleJourney?, lastSeen: Date?) -> some View {
        VStack(spacing: 1) {
            HStack(spacing: 6) {
                if let route { RouteBadge(route: route) }
                if let destination = journey?.destinationName {
                    Text(destination).font(.headline).lineLimit(1)
                }
            }
            let offTrip = isOffTrip
            // Off trip says more than far behind, which it usually also is.
            let farBehind = !offTrip && isFarBehind(journey)
            if ending == nil, offTrip || farBehind || lastSeen != nil {
                HStack(spacing: 4) {
                    if offTrip {
                        Label("Not following its route", systemImage: "exclamationmark.triangle.fill")
                            .labelStyle(.titleAndIcon)
                            .foregroundStyle(.orange)
                            .accessibilityLabel("Not following its route, arrival times unavailable")
                    }
                    if farBehind {
                        Label("Far behind schedule", systemImage: "exclamationmark.triangle.fill")
                            .labelStyle(.titleAndIcon)
                            .foregroundStyle(.orange)
                            // The parked bus shows on the map; say it for VoiceOver.
                            .accessibilityLabel("Far behind schedule, may not be in service")
                    }
                    if offTrip || farBehind, lastSeen != nil {
                        Text(verbatim: "·").foregroundStyle(.secondary).accessibilityHidden(true)
                    }
                    if let lastSeen {
                        Text("Updated \(Text(lastSeen, format: .relative(presentation: .named)))")
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.caption)
                .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// Trip ended or lost, above the rail.
    @ViewBuilder
    private var endingBanner: some View {
        if ending != nil {
            Label(endingText, systemImage: isEnded ? "flag.checkered" : "antenna.radiowaves.left.and.right.slash")
                .font(.subheadline.weight(.semibold))
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.thinMaterial, in: .rect(cornerRadius: 10))
                .padding(.horizontal)
                .padding(.bottom, 8)
        }
    }

    /// Past this the bus usually isn't running the trip (parked, or the feed
    /// is stale); smaller delays are already in the rail's ETAs.
    private static let farBehindDelay: TimeInterval = 30 * 60

    private func isFarBehind(_ journey: VehicleJourney?) -> Bool {
        (journey?.delay ?? 0) >= Self.farBehindDelay
    }

    // MARK: - Stop alert

    @ViewBuilder
    private var alertFooter: some View {
        let alert = model.stopAlert
        if let active = alert.active, active.attributes.trip == key {
            if !model.location.isAuthorized {
                Text("Location access is off, so the alert can't tell how far you are from \(active.attributes.stopName). Turn it on in Settings.")
            } else {
                Text("Tracking until the bus reaches \(active.attributes.stopName), using your location to tell you when to leave or get off. Ends after an hour.")
            }
        }
    }

    /// "600 m · 8 min walk" for the alerting stop, once there's a fix.
    private var alertDistanceText: String? {
        guard let state = model.stopAlert.active?.state, let meters = state.distanceMeters else { return nil }
        guard let walk = state.walkingMinutes else { return meters.formattedDistance }
        return String(localized: "\(meters.formattedDistance) · \(walk) min walk")
    }

    private struct AlertEstimate: Equatable {
        var eta: Date
        var nextStopName: String?
    }

    /// The alerting stop's estimate; changes per poll, not per frame.
    private func alertEstimate(in journey: VehicleJourney?) -> AlertEstimate? {
        guard !isOffTrip, let journey, let attributes = model.stopAlert.active?.attributes,
              attributes.trip == journey.trip,
              let call = journey.calls.first(where: { $0.stopID == attributes.stopID && $0.state != .passed }),
              let eta = call.estimatedArrival(delay: journey.delay) else { return nil }
        let next = journey.nextStopIndex.map { journey.calls[$0].name }
        return AlertEstimate(eta: eta, nextStopName: next)
    }

    private func setAlert(at call: VehicleJourney.Call, journey: VehicleJourney) async {
        guard let coordinate = call.coordinate,
              let eta = call.estimatedArrival(delay: journey.delay) else { return }
        let attributes = StopAlertAttributes(
            trip: journey.trip,
            // The badge's own label, so the activity matches the app.
            lineName: route?.shortName ?? journey.trip.lineRef,
            route: route,
            destinationName: journey.destinationName,
            stopID: call.stopID,
            stopName: call.name
        )
        let next = journey.nextStopIndex.map { journey.calls[$0].name }
        // The bus's next stop through to this one, for naming the next stop
        // from the rider's location once the card is closed.
        let ahead = journey.nextStopIndex.flatMap { start in
            start <= call.id ? journey.calls[start...call.id] : nil
        } ?? []
        let ride = RideProgress(stops: ahead.compactMap { call in
            call.coordinate.map { RideProgress.Stop(name: call.name, coordinate: $0) }
        })
        await model.stopAlert.setAlert(
            attributes,
            at: CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude),
            state: .init(eta: eta, updatedAt: .now, nextStopName: next),
            ride: ride
        )
    }
}
