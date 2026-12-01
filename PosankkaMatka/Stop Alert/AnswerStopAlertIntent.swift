//
//  AnswerStopAlertIntent.swift
//  PosankkaMatka
//
//  Shared with the widget extension, which only builds the buttons: a
//  LiveActivityIntent always performs in the app's process.
//

import AppIntents

/// The rider's reply to "Did you get on?".
nonisolated enum StopAlertAnswer: String, AppEnum {
    case boarded
    case stillWaiting

    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Stop Alert Answer" }

    static var caseDisplayRepresentations: [StopAlertAnswer: DisplayRepresentation] {
        [.boarded: "Got On", .stillWaiting: "Still Waiting"]
    }
}

/// The stop alert Live Activity's answer buttons.
struct AnswerStopAlertIntent: LiveActivityIntent {
    static var title: LocalizedStringResource { "Answer Stop Alert" }
    static var isDiscoverable: Bool { false }

    /// Set by the app's `StopAlertManager`; never in the widget.
    @MainActor static var handler: (@MainActor (StopAlertAnswer) async -> Void)?

    @Parameter(title: "Answer")
    var answer: StopAlertAnswer

    init() {}

    init(_ answer: StopAlertAnswer) {
        self.answer = answer
    }

    func perform() async throws -> some IntentResult {
        await Self.handler?(answer)
        return .result()
    }
}
