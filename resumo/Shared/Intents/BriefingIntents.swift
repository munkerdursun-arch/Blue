import AppIntents
import Foundation

/// « Mon briefing Résumo » : réunions du jour, ordres du jour, engagements à relancer, tâches du jour.
/// Lu par Siri (AirPods, CarPlay, HomePod) sans ouvrir l'appli.
struct MorningBriefingIntent: AppIntent {
    static let title: LocalizedStringResource = "Mon briefing du jour"
    static let description = IntentDescription("Lit les réunions du jour avec leur ordre du jour, ce que chacun te doit, tes tâches du jour et les décisions récentes.")
    /// L'appareil doit être déverrouillé avant que Siri lise des notes.
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let text = MorningBriefing.text()
        return .result(value: text, dialog: "\(text)")
    }
}

/// « Prépare ma prochaine réunion » : ordre du jour, préparation par point, engagements, dernière fois.
struct NextMeetingBriefIntent: AppIntent {
    static let title: LocalizedStringResource = "Préparer ma prochaine réunion"
    static let description = IntentDescription("Présente la prochaine réunion : participants, ordre du jour et sa préparation, engagements en attente, ce qui s'est dit la dernière fois.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let text = MorningBriefing.nextMeetingBrief()
        return .result(value: text, dialog: "\(text)")
    }
}
