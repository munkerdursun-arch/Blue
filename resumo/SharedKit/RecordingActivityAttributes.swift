#if os(iOS)
import ActivityKit
import Foundation

/// Données de la Live Activity affichée pendant un enregistrement
/// (écran verrouillé + Dynamic Island).
struct RecordingActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var startDate: Date
        var isProcessing: Bool
        var isPaused: Bool = false
    }

    var title: String
}
#endif
