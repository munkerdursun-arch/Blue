import ActivityKit
import Foundation

/// Live Activity : chrono sur l'écran verrouillé et dans la Dynamic Island,
/// avec un bouton « Arrêter ».
@MainActor
enum LiveActivityManager {
    private static var activity: Activity<RecordingActivityAttributes>?

    static func start(title: String, startDate: Date) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let state = RecordingActivityAttributes.ContentState(startDate: startDate, isProcessing: false)
        activity = try? Activity.request(attributes: RecordingActivityAttributes(title: title),
                                         content: .init(state: state, staleDate: nil))
    }

    /// Pause / reprise : le chrono repart du temps déjà enregistré.
    static func update(elapsed: TimeInterval, paused: Bool) {
        guard let activity else { return }
        var state = activity.content.state
        state.startDate = Date().addingTimeInterval(-elapsed)
        state.isProcessing = false
        state.isPaused = paused
        Task { await activity.update(.init(state: state, staleDate: nil)) }
    }

    /// Point de l'ordre du jour affiché sur l'écran verrouillé, avec le bouton « Suivant ».
    static func updateAgenda(point: String?, label: String?) {
        guard let activity else { return }
        var state = activity.content.state
        guard state.point != point || state.pointLabel != label else { return }
        state.point = point
        state.pointLabel = label
        Task { await activity.update(.init(state: state, staleDate: nil)) }
    }

    static func setProcessing() {
        guard let activity else { return }
        let state = RecordingActivityAttributes.ContentState(startDate: activity.content.state.startDate, isProcessing: true)
        Task { await activity.update(.init(state: state, staleDate: nil)) }
    }

    static func end() {
        guard let activity else { return }
        self.activity = nil
        Task { await activity.end(nil, dismissalPolicy: .immediate) }
    }
}
