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
        /// Point de l'ordre du jour en cours (nil sans ordre du jour).
        var point: String? = nil
        var pointLabel: String? = nil
    }

    var title: String
}
#endif
