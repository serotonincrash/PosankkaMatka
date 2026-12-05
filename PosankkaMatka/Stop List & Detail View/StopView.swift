//
//  StopView.swift
//  PosankkaMatka
//
//  Created by sero on 6/4/26.
//

import SwiftUI
import UIKit
import FoliBusUI
import PosankkaCore
struct StopView: View {
    let stop: Foli.Stop
    @Environment(AppModel.self) private var model
    @State private var arrivalsStore = ResourceStore<[Foli.Arrival]>()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Focus target once the arrivals header exists (the card opens on a spinner).
    @AccessibilityFocusState private var focusArrivals: Bool

    var body: some View {
        Group {
            switch arrivalsStore.state {
            case .loading:
                ProgressView()
            case .success(let arrivals):
                VStack {
                    if let error = arrivalsStore.lastError {
                        Label(error.localizedDescription, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 8)
                            .padding(.horizontal)
                            .background(.yellow.opacity(0.15))
                    }
                    if arrivals.isEmpty {
                        ContentUnavailableView("No Arrivals", systemImage: "bus")
                    } else {
                        List {
                            Section {
                                ForEach(arrivals) { arrival in
                                    arrivalRow(arrival, trip: model.vehicles.latestVehicles.trip(for: arrival))
                                }
                            } header: {
                                // Stacked at accessibility sizes.
                                if dynamicTypeSize.isAccessibilitySize {
                                    VStack(alignment: .leading, spacing: 2) {
                                        arrivalsTitle
                                        refreshStatus
                                    }
                                } else {
                                    HStack {
                                        arrivalsTitle
                                        Spacer()
                                        refreshStatus
                                    }
                                }
                            } footer: {
                                Text("Live stop and bus data refreshes periodically and may not always be accurate.")
                            }
                        }
                        // Animates poll diffs; the load-state animation is below.
                        .animation(reduceMotion ? nil : .spring(.bouncy), value: arrivals)
                    }
                }
            case .failure(let error):
                ContentUnavailableView("Error", systemImage: "exclamationmark.triangle", description: Text(error.localizedDescription))
            }
        }
        // .smooth, not .bouncy: overshoot reads as a scroll and flashes the nav bar hairline.
        .animation(reduceMotion ? nil : .smooth, value: arrivalsStore.state)
        .refreshable {
            await arrivalsStore.refresh(fetch)
        }
        .task {
            // The feed caches server-side for 15-30 s, so ~20 s keeps it current.
            await arrivalsStore.load(fetch)
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                guard !Task.isCancelled else { return }
                await arrivalsStore.refresh(fetch)
            }
        }
        .navigationTitle(Text(stop.name))
        .navigationBarTitleDisplayMode(.inline)
        // First arrival only; polls must not pull focus back.
        .onChange(of: arrivalsStore.state) { old, _ in
            if case .loading = old { focusArrivals = true }
        }
        // The banner is visual only. Skipped without a list: the failure view announces itself.
        .onChange(of: arrivalsStore.lastError?.localizedDescription) { old, new in
            if old == nil, let new, arrivalsStore.state.value != nil {
                UIAccessibility.post(notification: .announcement,
                                     argument: String(localized: "Refresh failed: \(new)"))
            }
        }
    }

    private var fetch: @Sendable () async throws -> [Foli.Arrival] {
        let client = model.client
        let stopId = stop.id
        return { try await client.fetchArrivals(for: stopId) }
    }

    /// A row whose bus is live (`trip` non-nil) opens its vehicle card; others
    /// stay plain, with a disabled menu item saying why. `trip` refreshes with
    /// each vehicle poll, between arrival fetches.
    @ViewBuilder
    private func arrivalRow(_ arrival: Foli.Arrival, trip: TripKey?) -> some View {
        if let trip {
            Button {
                model.selectVehicle(trip)
            } label: {
                arrivalContent(arrival, showsChevron: true, isOffTrip: isOffTrip(trip))
            }
            .tint(.primary)
            .accessibilityHint("Tracks this bus live")
            .accessibilityAction(named: "Track Bus") { model.selectVehicle(trip) }
            .contextMenu {
                Button("Track Bus", systemImage: "bus") { model.selectVehicle(trip) }
                // TODO: "Notify Me" once stop alerts reach arrival rows.
            }
        } else {
            let start = Date(timeIntervalSince1970: arrival.originAimedDepartureTime)
            let reason = start <= .now
                ? Text("No live position for this bus")
                : Text("Available when the trip starts at \(start, format: .dateTime.hour().minute())")
            arrivalContent(arrival, showsChevron: false, isOffTrip: false)
                .accessibilityHint(reason)
                .contextMenu {
                    Button {} label: {
                        Image(systemName: "bus")
                        Text("Track Bus")
                        reason
                    }
                    .disabled(true)
                }
        }
    }

    /// Whether the bus serving a row isn't driving its trip, so its time is meaningless.
    private func isOffTrip(_ trip: TripKey) -> Bool {
        model.vehicles.latestVehicles.first { $0.vehicleRef == trip.vehicleRef }.map(model.isOffTrip) ?? false
    }

    private func arrivalContent(_ arrival: Foli.Arrival, showsChevron: Bool, isOffTrip: Bool) -> some View {
        // Stacked at accessibility sizes.
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        lineBadge(for: arrival)
                        Text(arrival.destinationDisplay)
                        countdown(for: arrival, isOffTrip: isOffTrip)
                    }
                    if showsChevron {
                        Spacer()
                        chevron
                    }
                }
            } else {
                HStack(spacing: 12) {
                    lineBadge(for: arrival)
                    Text(arrival.destinationDisplay)
                    Spacer()
                    countdown(for: arrival, isOffTrip: isOffTrip)
                    if showsChevron { chevron }
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            String(localized: "Line \(arrival.lineRef) to \(arrival.destinationDisplay)")
                + ", " + (isOffTrip
                    ? String(localized: "Bus not following its route")
                    : ETADisplay(arrival: arrival.expectedDepartureDate, now: .now).spoken)
        )
    }

    private var chevron: some View {
        Image(systemName: "chevron.forward")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.tertiary)
            .accessibilityHidden(true)
    }

    /// Plain text when the line has no route.
    @ViewBuilder
    private func lineBadge(for arrival: Foli.Arrival) -> some View {
        if let route = model.route(forLine: arrival.lineRef) {
            RouteBadge(route: route)
        } else {
            Text(arrival.lineRef).monospaced()
        }
    }

    /// Re-renders so the countdown ticks between polls.
    @ViewBuilder
    private func countdown(for arrival: Foli.Arrival, isOffTrip: Bool) -> some View {
        if isOffTrip {
            Label("Off route", systemImage: "exclamationmark.triangle.fill")
                .font(.footnote)
                .foregroundStyle(.orange)
        } else {
            TimelineView(.periodic(from: .now, by: 15)) { context in
                ETADisplay(arrival: arrival.expectedDepartureDate, now: context.date).text
                    .font(.footnote)
                    .monospacedDigit()
            }
        }
    }

    /// Focus lands here; name the stop, not just "Arrivals".
    private var arrivalsTitle: some View {
        Text("Arrivals")
            .accessibilityLabel("Arrivals for \(stop.name)")
            .accessibilityAddTraits(.isHeader)
            .accessibilityFocused($focusArrivals)
    }

    /// Wall-clock time, since relative wording would read "now" most of the cycle.
    @ViewBuilder
    private var refreshStatus: some View {
        if arrivalsStore.isRefreshing {
            statusText("Updating…")
        } else if let updated = arrivalsStore.lastUpdated {
            statusText("Updated \(updated.formatted(date: .omitted, time: .shortened))")
        }
    }

    /// LocalizedStringKey so `Text` localizes instead of showing the key.
    private func statusText(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.caption2)
            .foregroundStyle(.secondary)
            .textCase(nil)
    }
}
