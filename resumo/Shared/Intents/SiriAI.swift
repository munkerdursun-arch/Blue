import AppIntents
import CoreSpotlight
import Foundation
import SwiftData

// Intégration avec Siri IA (iOS / macOS 27.3, « Siri AI Developer Preview »).
//
// 1. Chaque note devient une entité (`MeetingEntity`) indexée dans Spotlight : Siri peut
//    la retrouver et en lire le titre, le résumé, les points clés et les tâches.
// 2. Les actions marquées `@AppIntent(.tool)` sont des outils que Siri peut appeler
//    seul, à partir d'une phrase libre (« Qu'a dit Mélissa sur Memora dans Résumo ? »).
//
// Selon la documentation d'Apple, la version de test ne fonctionne que pour une appli
// installée depuis Xcode (profil de développement) ou via TestFlight en interne, ce qui
// est le cas de Résumo. Les raccourcis existants (AppShortcuts.swift) restent pour
// Spotlight et le bouton Action ; pour Siri, les outils ci-dessous les remplacent.

// MARK: - Accès aux notes

@MainActor
enum SiriBridge {
    /// Notes triées de la plus récente à la plus ancienne.
    static func meetings(limit: Int = 500) -> [Meeting] {
        var descriptor = FetchDescriptor<Meeting>(predicate: #Predicate { $0.deletedAt == nil && $0.isLocked == false }, sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        descriptor.fetchLimit = limit
        return (try? ModelStore.shared.mainContext.fetch(descriptor)) ?? []
    }

    static func meeting(id: UUID) -> Meeting? {
        var descriptor = FetchDescriptor<Meeting>(predicate: #Predicate { $0.id == id && $0.deletedAt == nil && $0.isLocked == false })
        descriptor.fetchLimit = 1
        return try? ModelStore.shared.mainContext.fetch(descriptor).first
    }

    /// Réindexe toutes les notes dans Spotlight pour que Siri les retrouve.
    /// Appelé au lancement et après chaque résumé ; les notes supprimées disparaissent ainsi de l'index.
    static func reindex() async {
        let entities = meetings().map(MeetingEntity.init)
        let index = CSSearchableIndex.default()
        try? await index.deleteAppEntities(ofType: MeetingEntity.self)
        try? await index.indexAppEntities(entities)
    }

    /// Texte lu par Siri pour une note : résumé, points clés et tâches ouvertes.
    static func spokenSummary(of meeting: Meeting) -> String {
        let date = meeting.createdAt.formatted(date: .long, time: .shortened)
        var text = "« \(meeting.title) », \(date).\n"
        text += meeting.summary.isEmpty ? "Cette note n'a pas encore de résumé." : meeting.summary
        if !meeting.keyPoints.isEmpty {
            text += "\n\nPoints clés :\n" + meeting.keyPoints.map { "• \($0)" }.joined(separator: "\n")
        }
        let tasks = meeting.actionItems.filter { !$0.done }
        if !tasks.isEmpty {
            text += "\n\nTâches :\n" + tasks.map(describe).joined(separator: "\n")
        }
        return text
    }

    static func describe(_ item: ActionItem) -> String {
        var line = "• \(item.task)"
        if !item.owner.isEmpty { line += " (\(item.owner))" }
        if !item.due.isEmpty { line += " – \(item.due)" }
        return line
    }
}

// MARK: - Entité « note »

// Les descriptions de propriétés (`@Property(description:)`) exigent iOS 27.3 : les titres
// restent explicites pour fonctionner aussi en 27.2.
struct MeetingEntity: IndexedEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Note Résumo")
    static let defaultQuery = MeetingEntityQuery()

    let id: UUID

    @Property(title: "Titre")
    var title: String

    @Property(title: "Date")
    var date: Date

    @Property(title: "Résumé")
    var summary: String

    @Property(title: "Points clés")
    var keyPoints: String

    @Property(title: "Tâches")
    var tasks: String

    @Property(title: "Participants")
    var participants: String

    @Property(title: "Durée (minutes)")
    var minutes: Int

    init(_ meeting: Meeting) {
        id = meeting.id
        title = meeting.title.isEmpty ? "Note sans titre" : meeting.title
        date = meeting.createdAt
        summary = meeting.summary
        keyPoints = meeting.keyPoints.joined(separator: "\n")
        tasks = meeting.actionItems.filter { !$0.done }.map(SiriBridge.describe).joined(separator: "\n")
        participants = meeting.participantsDescription
        minutes = Int((meeting.duration / 60).rounded())
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)",
                              subtitle: "\(date.formatted(date: .abbreviated, time: .shortened))")
    }

    /// Contenu indexé dans Spotlight (utilisé par Siri pour faire correspondre une demande).
    var attributeSet: CSSearchableItemAttributeSet {
        let attributes = defaultAttributeSet
        attributes.title = title
        attributes.contentDescription = summary
        attributes.textContent = [summary, keyPoints, tasks, participants].joined(separator: "\n")
        attributes.contentCreationDate = date
        return attributes
    }
}

struct MeetingEntityQuery: EntityStringQuery, EnumerableEntityQuery {
    func entities(for identifiers: [UUID]) async throws -> [MeetingEntity] {
        await MainActor.run {
            identifiers.compactMap(SiriBridge.meeting(id:)).map(MeetingEntity.init)
        }
    }

    /// Recherche par mots (titre, tags, résumé, transcription), comme l'onglet Assistant.
    func entities(matching string: String) async throws -> [MeetingEntity] {
        await MainActor.run {
            AssistantEngine.context(for: string, in: SiriBridge.meetings()).notes.map(MeetingEntity.init)
        }
    }

    func suggestedEntities() async throws -> [MeetingEntity] {
        await MainActor.run { SiriBridge.meetings(limit: 10).map(MeetingEntity.init) }
    }

    func allEntities() async throws -> [MeetingEntity] {
        await MainActor.run { SiriBridge.meetings(limit: 300).map(MeetingEntity.init) }
    }
}

// MARK: - Outils pour Siri

@available(iOS 27.3, macOS 27.3, *)
@AppIntent(.tool)
struct SiriStartRecordingIntent: AppIntent {
    static let title: LocalizedStringResource = "Enregistrer une réunion"
    static let description = IntentDescription("Ouvre Résumo et démarre l'enregistrement d'une réunion ou d'une note vocale. L'audio est transcrit puis résumé sur l'appareil.")
    static let openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult {
        PendingAction.set(.recordMeeting)
        return .result()
    }
}

@available(iOS 27.3, macOS 27.3, *)
@AppIntent(.tool)
struct SiriStopRecordingIntent: AppIntent {
    static let title: LocalizedStringResource = "Arrêter l'enregistrement"
    static let description = IntentDescription("Arrête l'enregistrement en cours dans Résumo ; la transcription et le résumé démarrent ensuite.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard RecordingController.shared.isRecording else {
            return .result(dialog: "Aucun enregistrement n'est en cours dans Résumo.")
        }
        await RecordingController.shared.stop()
        return .result(dialog: "Enregistrement arrêté. Résumo prépare la transcription et le résumé.")
    }
}

@available(iOS 27.3, macOS 27.3, *)
@AppIntent(.tool)
struct SiriDictateIntent: AppIntent {
    static let title: LocalizedStringResource = "Dicter un texte"
    static let description = IntentDescription("Ouvre la dictée de Résumo : le texte dicté est transcrit sur l'appareil puis copié dans le presse-papiers.")
    static let openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult {
        PendingAction.set(.dictate)
        return .result()
    }
}

@available(iOS 27.3, macOS 27.3, *)
@AppIntent(.tool)
struct SiriAskNotesIntent: AppIntent {
    static let title: LocalizedStringResource = "Interroger mes notes Résumo"
    /// L'appareil doit être déverrouillé (Face ID / code) avant que Siri lise des notes.
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let description = IntentDescription("Répond à une question sur le contenu des réunions et notes vocales enregistrées dans Résumo (ce qui a été dit, décidé ou prévu, et par qui), en citant les notes utilisées.")

    @Parameter(title: "Question", description: "La question en langage naturel, par exemple « Qu'a dit Mélissa sur Memora ? » ou « Quand est prévue la vidéo de lancement ? ».")
    var question: String

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let (sources, context) = AssistantEngine.context(for: question, in: SiriBridge.meetings())
        guard !sources.isEmpty else {
            let message = "Je n'ai trouvé aucune note Résumo qui parle de cela."
            return .result(value: message, dialog: "\(message)")
        }
        let answer = try await Summarizer.answer(question: question, context: context, history: [],
                                                 language: AppSettings.summaryLanguage)
        return .result(value: answer, dialog: "\(answer)")
    }
}

@available(iOS 27.3, macOS 27.3, *)
@AppIntent(.tool)
struct SiriMeetingSummaryIntent: AppIntent {
    static let title: LocalizedStringResource = "Lire le résumé d'une réunion"
    /// L'appareil doit être déverrouillé (Face ID / code) avant que Siri lise des notes.
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let description = IntentDescription("Donne le résumé, les points clés et les tâches d'une réunion Résumo. Sans note précisée, utilise la plus récente.")

    @Parameter(title: "Note", description: "La réunion ou note vocale Résumo concernée. Laisser vide pour la dernière enregistrée.")
    var meeting: MeetingEntity?

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let note = meeting.flatMap { SiriBridge.meeting(id: $0.id) } ?? SiriBridge.meetings(limit: 1).first
        guard let note else {
            let message = "Il n'y a encore aucune note dans Résumo."
            return .result(value: message, dialog: "\(message)")
        }
        let text = SiriBridge.spokenSummary(of: note)
        return .result(value: text, dialog: "\(text)")
    }
}

@available(iOS 27.3, macOS 27.3, *)
@AppIntent(.tool)
struct SiriOpenTasksIntent: AppIntent {
    static let title: LocalizedStringResource = "Mes tâches Résumo"
    /// L'appareil doit être déverrouillé (Face ID / code) avant que Siri lise des notes.
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let description = IntentDescription("Liste les tâches non terminées issues des réunions Résumo des 30 derniers jours, avec le responsable et l'échéance.")

    @Parameter(title: "Personne", description: "Facultatif : prénom de la personne dont on veut les tâches (par exemple « Mélissa »).")
    var person: String?

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        func fold(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil) }
        let since = Date().addingTimeInterval(-30 * 86_400)
        let who = fold(person?.trimmingCharacters(in: .whitespaces) ?? "")
        var lines: [String] = []
        for note in SiriBridge.meetings() where note.createdAt >= since {
            let tasks = note.actionItems.filter { !$0.done && (who.isEmpty || fold($0.owner).contains(who)) }
            guard !tasks.isEmpty else { continue }
            lines.append("« \(note.title) » :\n" + tasks.map(SiriBridge.describe).joined(separator: "\n"))
        }
        let text = lines.isEmpty ? "Aucune tâche en attente dans Résumo sur les 30 derniers jours."
                                 : lines.joined(separator: "\n\n")
        return .result(value: text, dialog: "\(text)")
    }
}
