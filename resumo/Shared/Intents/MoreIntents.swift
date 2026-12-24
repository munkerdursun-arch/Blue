import AppIntents
import Foundation
import UniformTypeIdentifiers

// Actions Raccourcis supplémentaires (#23) : chercher, résumer une période, exporter une note.
// Les notes verrouillées ne sont jamais lues (SiriBridge les exclut).

enum PeriodOption: String, AppEnum {
    case today, yesterday, thisWeek, lastWeek, thisMonth

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Période")
    static let caseDisplayRepresentations: [PeriodOption: DisplayRepresentation] = [
        .today: "Aujourd'hui", .yesterday: "Hier", .thisWeek: "Cette semaine",
        .lastWeek: "La semaine dernière", .thisMonth: "Ce mois-ci",
    ]

    var interval: DateInterval? {
        let phrase: String
        switch self {
        case .today: phrase = "aujourd'hui"
        case .yesterday: phrase = "hier"
        case .thisWeek: phrase = "cette semaine"
        case .lastWeek: phrase = "semaine dernière"
        case .thisMonth: phrase = "ce mois"
        }
        return PeriodQuery.interval(in: phrase)
    }
}

struct SearchNotesIntent: AppIntent {
    static let title: LocalizedStringResource = "Chercher dans mes notes Résumo"
    static let description = IntentDescription("Renvoie les notes Résumo qui parlent d'un sujet (titre, résumé, transcription).")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Recherche")
    var query: String

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<[MeetingEntity]> & ProvidesDialog {
        let notes = AssistantEngine.context(for: query, in: SiriBridge.meetings()).notes
        let dialog: IntentDialog = notes.isEmpty
            ? "Aucune note ne parle de cela."
            : "\(notes.count) note\(notes.count > 1 ? "s" : "") trouvée\(notes.count > 1 ? "s" : "") : \(notes.map(\.title).joined(separator: ", "))."
        return .result(value: notes.map(MeetingEntity.init), dialog: dialog)
    }
}

struct SummarizePeriodIntent: AppIntent {
    static let title: LocalizedStringResource = "Résumer une période"
    static let description = IntentDescription("Fait la synthèse des notes Résumo d'une période : sujets, décisions, tâches ouvertes.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Période", default: .thisWeek)
    var period: PeriodOption

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        guard let interval = period.interval else { return .result(value: "", dialog: "Période inconnue.") }
        let notes = SiriBridge.meetings().filter { interval.contains($0.createdAt) }
        guard !notes.isEmpty else {
            return .result(value: "", dialog: "Aucune note sur cette période.")
        }
        let material = notes.prefix(25).map { note in
            var block = "« \(note.title) » (\(note.createdAt.formatted(date: .abbreviated, time: .shortened)))\n\(note.summary)"
            if !note.decisions.isEmpty { block += "\nDécisions : " + note.decisions.joined(separator: " ; ") }
            let open = note.actionItems.filter { !$0.done }.map(\.task)
            if !open.isEmpty { block += "\nTâches ouvertes : " + open.joined(separator: " ; ") }
            return block
        }.joined(separator: "\n---\n")
        let text = try await Summarizer.compose(
            instruction: "Fais la synthèse de ces notes : principaux sujets, décisions prises, tâches encore ouvertes (avec responsable). Court et structuré.",
            material: material, language: AppSettings.summaryLanguage)
        return .result(value: text, dialog: "\(text)")
    }
}

struct ExportNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Exporter une note Résumo"
    static let description = IntentDescription("Renvoie une note (résumé, décisions, tâches, transcription) en fichier Markdown, à enregistrer ou envoyer. Les données sensibles sont masquées si le réglage est actif.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Note", description: "Laisser vide pour la dernière note.")
    var meeting: MeetingEntity?

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
        guard let note = meeting.flatMap({ SiriBridge.meeting(id: $0.id) }) ?? SiriBridge.meetings(limit: 1).first else {
            throw ResumoError.aiUnavailable("Aucune note à exporter.")
        }
        let text = Exporter.markdown(Redactor.forSharing(note.snapshot))
        let name = "\(Exporter.safeFileName(note.title)).md"
        return .result(value: IntentFile(data: Data(text.utf8), filename: name, type: .plainText))
    }
}
