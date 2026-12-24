import Foundation
import SwiftData
import UniformTypeIdentifiers
import CoreTransferable

/// Entretien automatique, au lancement :
/// - vide la corbeille des notes supprimées depuis plus de 30 jours ;
/// - supprime l'audio des notes plus anciennes que la durée choisie (le texte et le résumé restent).
@MainActor
enum Maintenance {
    static let trashDays = 30

    static func run(context: ModelContext) {
        let all = (try? context.fetch(FetchDescriptor<Meeting>())) ?? []
        let trashLimit = Date().addingTimeInterval(-Double(trashDays) * 24 * 3600)
        for note in all {
            if let deleted = note.deletedAt, deleted < trashLimit { context.delete(note) }
        }
        // Archivage automatique (#25) : rien n'est supprimé, la note quitte seulement la bibliothèque.
        let archiveMonths = AppSettings.autoArchiveMonths
        if archiveMonths > 0, let limit = Calendar.current.date(byAdding: .month, value: -archiveMonths, to: Date()) {
            for note in all where note.createdAt < limit && !note.isFavorite && !note.isArchived && note.deletedAt == nil
                && note.openTaskCount == 0 {
                note.isArchived = true
            }
        }
        let months = AppSettings.audioRetentionMonths
        if months > 0, let limit = Calendar.current.date(byAdding: .month, value: -months, to: Date()) {
            for note in all where note.createdAt < limit && !note.isFavorite && (note.micAudio != nil || note.systemAudio != nil) {
                note.micAudio = nil
                note.systemAudio = nil
            }
        }
        try? context.save()
    }

    /// Place occupée par l'audio (en octets) et nombre de notes concernées.
    static func audioUsage(_ notes: [Meeting]) -> (bytes: Int, notes: Int) {
        var bytes = 0, count = 0
        for note in notes {
            let size = (note.micAudio?.count ?? 0) + (note.systemAudio?.count ?? 0)
            if size > 0 { bytes += size; count += 1 }
        }
        return (bytes, count)
    }

    static func removeAudio(olderThan months: Int, from notes: [Meeting], context: ModelContext) -> Int {
        guard let limit = Calendar.current.date(byAdding: .month, value: -months, to: Date()) else { return 0 }
        var removed = 0
        for note in notes where note.createdAt < limit && (note.micAudio != nil || note.systemAudio != nil) {
            note.micAudio = nil
            note.systemAudio = nil
            removed += 1
        }
        try? context.save()
        return removed
    }
}

/// Sauvegarde complète : toutes les notes (texte, résumés, tâches, participants) en JSON,
/// sans l'audio (trop lourd). Lisible par n'importe quel outil, et réimportable plus tard.
struct BackupExport: Transferable {
    struct Note: Codable {
        var id: UUID
        var title: String
        var createdAt: Date
        var duration: Double
        var language: String
        var category: String
        var project: String
        var tags: [String]
        var participants: [String]
        var summary: String
        var keyPoints: [String]
        var tasks: [ActionItem]
        var transcript: [TranscriptSegment]
        var formats: [String: String]
    }

    let notes: [Note]

    @MainActor
    init(meetings: [Meeting]) {
        notes = meetings.map {
            Note(id: $0.id, title: $0.title, createdAt: $0.createdAt, duration: $0.duration,
                 language: $0.languageCode, category: $0.categoryRaw, project: $0.project, tags: $0.tags,
                 participants: $0.attendeeNames, summary: $0.summary, keyPoints: $0.keyPoints,
                 tasks: $0.actionItems, transcript: $0.segments, formats: $0.formats)
        }
    }

    /// Contenu JSON de la sauvegarde.
    var jsonData: Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return (try? encoder.encode(notes)) ?? Data()
    }

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { backup in backup.jsonData }
        .suggestedFileName { _ in "Résumo-sauvegarde-\(Date().formatted(.iso8601.year().month().day())).json" }
    }
}
