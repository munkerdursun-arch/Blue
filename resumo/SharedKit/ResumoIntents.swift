import AppIntents
import Foundation

// Intents utilisables depuis Siri, Raccourcis, le bouton Action de l'iPhone,
// le Centre de contrôle et la Live Activity. Compilés dans l'appli et dans les widgets.

struct StartMeetingIntent: AppIntent {
    static let title: LocalizedStringResource = "Enregistrer une réunion"
    static let description = IntentDescription("Démarre l'enregistrement d'une réunion dans Résumo.")
    static let openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult {
        PendingAction.set(.recordMeeting)
        return .result()
    }
}

struct DictateIntent: AppIntent {
    static let title: LocalizedStringResource = "Dicter un texte"
    static let description = IntentDescription("Dicte un texte : il est transcrit sur l'appareil puis copié dans le presse-papiers.")
    static let openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult {
        PendingAction.set(.dictate)
        return .result()
    }
}

/// Bouton « Arrêter » de la Live Activity / Dynamic Island.
/// Un LiveActivityIntent s'exécute dans le processus de l'appli (iPhone).
#if os(iOS)
typealias StopIntentBase = LiveActivityIntent
#else
typealias StopIntentBase = AppIntent
#endif

struct StopMeetingIntent: StopIntentBase {
    static let title: LocalizedStringResource = "Arrêter l'enregistrement"

    func perform() async throws -> some IntentResult {
        PendingAction.set(.stopMeeting)
        return .result()
    }
}

/// « Point suivant » de l'ordre du jour (Live Activity, Raccourcis).
struct NextAgendaPointIntent: StopIntentBase {
    static let title: LocalizedStringResource = "Point suivant de l'ordre du jour"
    static let description = IntentDescription("Passe au point suivant de l'ordre du jour de l'enregistrement Résumo en cours.")

    func perform() async throws -> some IntentResult {
        PendingAction.set(.nextAgendaPoint)
        return .result()
    }
}

/// « Marquer ce moment » pendant un enregistrement (bouton Action, Centre de contrôle, Live Activity).
struct MarkMomentIntent: StopIntentBase {
    static let title: LocalizedStringResource = "Marquer ce moment"
    static let description = IntentDescription("Ajoute un repère à l'enregistrement Résumo en cours, retrouvé ensuite dans la note.")

    func perform() async throws -> some IntentResult {
        PendingAction.set(.markMoment)
        return .result()
    }
}
