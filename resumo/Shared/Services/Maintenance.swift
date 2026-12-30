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

/// Sauvegarde complète, réimportable : toutes les notes (et leurs dossiers), en JSON.
/// Les champs lisibles (titre, résumé, tâches, transcription) restent en clair pour
/// n'importe quel outil ; `full` garde la note à l'identique pour la restauration,
/// audio et photos compris si on le demande.
struct BackupExport {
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
        /// Absent des sauvegardes faites avant la restauration (format 1).
        var full: Full?
    }

    /// Tous les champs enregistrés d'une note (sauf le chemin local d'un enregistrement d'écran).
    struct Full: Codable {
        var autoTitle = true, attendees = "", calendarEventID = "", sourceDevice = "", engine = ""
        var statusRaw = "", errorMessage = "", transcriptText = "", segmentsJSON = "[]"
        var keyPointsJSON = "[]", actionItemsJSON = "[]", followUpEmail = ""
        var translatedText = "", translatedLanguage = "", folderID = "", tagsJSON = "[]"
        var categoryRaw = "", autoCategory = true, isFavorite = false, highlightsJSON = "[]"
        var formatsJSON = "{}", aiSpeakerNamesJSON = "[]", participantsJSON = "[]", aiEngine = ""
        var voiceprintsJSON = "{}", deletedAt: Date?, isLocked = false
        var keyPointTimesJSON = "[]", timedNotesJSON = "[]", processingSeconds = 0.0
        var decisionsJSON = "[]", chaptersJSON = "[]", flashcardsJSON = "[]"
        var isArchived = false, consentNoted = false
        var photosData: Data?, micAudio: Data?, systemAudio: Data?
        /// Facultatif : absent des sauvegardes faites avant l'ordre du jour.
        var agendaJSON: String?
    }

    struct FolderItem: Codable {
        var id: UUID, name: String, colorName: String, symbol: String, createdAt: Date, sortIndex: Int
    }

    struct PreparedItem: Codable {
        var id: UUID, title: String, calendarEventID: String, scheduledAt: Date?
        var agendaJSON: String, participantsJSON: String, isTemplate: Bool, createdAt: Date, usedAt: Date?
    }

    struct File: Codable {
        var format = 2
        var exportedAt = Date()
        var notes: [Note]
        var folders: [FolderItem]
        /// Réunions préparées et modèles d'ordre du jour (facultatif).
        var prepared: [PreparedItem]?
    }

    let file: File

    /// À appeler au moment d'exporter (pas dans le corps d'une vue : l'audio est lu sur le disque).
    @MainActor
    init(meetings: [Meeting], folders: [Folder] = [], prepared: [PreparedMeeting] = [], includeAudio: Bool = false) {
        let notes = meetings.map { m in
            let full = Full(
                autoTitle: m.autoTitle, attendees: m.attendees, calendarEventID: m.calendarEventID,
                sourceDevice: m.sourceDevice, engine: m.engine, statusRaw: m.statusRaw, errorMessage: m.errorMessage,
                transcriptText: m.transcriptText, segmentsJSON: m.segmentsJSON, keyPointsJSON: m.keyPointsJSON,
                actionItemsJSON: m.actionItemsJSON, followUpEmail: m.followUpEmail, translatedText: m.translatedText,
                translatedLanguage: m.translatedLanguage, folderID: m.folderID, tagsJSON: m.tagsJSON,
                categoryRaw: m.categoryRaw, autoCategory: m.autoCategory, isFavorite: m.isFavorite,
                highlightsJSON: m.highlightsJSON, formatsJSON: m.formatsJSON, aiSpeakerNamesJSON: m.aiSpeakerNamesJSON,
                participantsJSON: m.participantsJSON, aiEngine: m.aiEngine, voiceprintsJSON: m.voiceprintsJSON,
                deletedAt: m.deletedAt, isLocked: m.isLocked, keyPointTimesJSON: m.keyPointTimesJSON,
                timedNotesJSON: m.timedNotesJSON, processingSeconds: m.processingSeconds,
                decisionsJSON: m.decisionsJSON, chaptersJSON: m.chaptersJSON, flashcardsJSON: m.flashcardsJSON,
                isArchived: m.isArchived, consentNoted: m.consentNoted,
                photosData: includeAudio ? m.photosData : nil,
                micAudio: includeAudio ? m.micAudio : nil,
                systemAudio: includeAudio ? m.systemAudio : nil,
                agendaJSON: m.agendaJSON.isEmpty ? nil : m.agendaJSON)
            return Note(id: m.id, title: m.title, createdAt: m.createdAt, duration: m.duration,
                        language: m.languageCode, category: m.categoryRaw, project: m.project, tags: m.tags,
                        participants: m.attendeeNames, summary: m.summary, keyPoints: m.keyPoints,
                        tasks: m.actionItems, transcript: m.segments, formats: m.formats, full: full)
        }
        let folderItems = folders.map {
            FolderItem(id: $0.id, name: $0.name, colorName: $0.colorName, symbol: $0.symbol,
                       createdAt: $0.createdAt, sortIndex: $0.sortIndex)
        }
        let preparedItems = prepared.map {
            PreparedItem(id: $0.id, title: $0.title, calendarEventID: $0.calendarEventID, scheduledAt: $0.scheduledAt,
                         agendaJSON: $0.agendaJSON, participantsJSON: $0.participantsJSON, isTemplate: $0.isTemplate,
                         createdAt: $0.createdAt, usedAt: $0.usedAt)
        }
        file = File(notes: notes, folders: folderItems, prepared: preparedItems)
    }

    /// Contenu JSON de la sauvegarde.
    var jsonData: Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return (try? encoder.encode(file)) ?? Data()
    }

    /// Écrit la sauvegarde dans un fichier temporaire, chiffrée si un mot de passe est donné.
    func writeFile(password: String?) throws -> URL {
        let day = Date().formatted(.iso8601.year().month().day())
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("Résumo-sauvegarde-\(day).\(password == nil ? "json" : "resumo")")
        let data = jsonData
        try (password.map { try BackupCrypto.encrypt(data, password: $0) } ?? data).write(to: url, options: .atomic)
        return url
    }
}

/// Restauration d'une sauvegarde (chiffrée ou non, format 1 ou 2).
enum BackupImporter {
    struct Result { var added = 0, skipped = 0, folders = 0 }

    static func isEncrypted(_ data: Data) -> Bool { data.prefix(BackupCrypto.magic.count) == BackupCrypto.magic }

    static func decode(_ data: Data, password: String?) throws -> BackupExport.File {
        var json = data
        if isEncrypted(data) {
            guard let password, !password.isEmpty else { throw BackupCrypto.CryptoError.badPassword }
            json = try BackupCrypto.decrypt(data, password: password)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let file = try? decoder.decode(BackupExport.File.self, from: json) { return file }
        // Format 1 : simple liste de notes.
        if let notes = try? decoder.decode([BackupExport.Note].self, from: json) {
            return BackupExport.File(format: 1, notes: notes, folders: [])
        }
        throw BackupCrypto.CryptoError.badFormat
    }

    /// Ajoute les notes absentes (même identifiant = déjà là, on n'y touche pas).
    @MainActor
    static func restore(_ file: BackupExport.File, context: ModelContext) throws -> Result {
        var result = Result()
        let existingNotes = Set(((try? context.fetch(FetchDescriptor<Meeting>())) ?? []).map(\.id))
        let existingFolders = Set(((try? context.fetch(FetchDescriptor<Folder>())) ?? []).map(\.id))
        for item in file.folders where !existingFolders.contains(item.id) {
            let folder = Folder(name: item.name, colorName: item.colorName, symbol: item.symbol, sortIndex: item.sortIndex)
            folder.id = item.id
            folder.createdAt = item.createdAt
            context.insert(folder)
            result.folders += 1
        }
        let existingPrepared = Set(((try? context.fetch(FetchDescriptor<PreparedMeeting>())) ?? []).map(\.id))
        for item in file.prepared ?? [] where !existingPrepared.contains(item.id) {
            let p = PreparedMeeting(title: item.title, isTemplate: item.isTemplate)
            p.id = item.id
            p.calendarEventID = item.calendarEventID
            p.scheduledAt = item.scheduledAt
            p.agendaJSON = item.agendaJSON
            p.participantsJSON = item.participantsJSON
            p.createdAt = item.createdAt
            p.usedAt = item.usedAt
            context.insert(p)
        }
        for note in file.notes {
            if existingNotes.contains(note.id) { result.skipped += 1; continue }
            let m = Meeting(title: note.title, language: MeetingLanguage(rawValue: note.language) ?? .french)
            m.id = note.id
            m.createdAt = note.createdAt
            m.duration = note.duration
            m.project = note.project
            m.summary = note.summary
            if let f = note.full {
                m.autoTitle = f.autoTitle; m.attendees = f.attendees; m.calendarEventID = f.calendarEventID
                m.sourceDevice = f.sourceDevice; m.engine = f.engine
                m.statusRaw = f.statusRaw == MeetingStatus.processing.rawValue ? MeetingStatus.ready.rawValue : f.statusRaw
                m.errorMessage = f.errorMessage; m.segmentsJSON = f.segmentsJSON; m.transcriptText = f.transcriptText
                m.keyPointsJSON = f.keyPointsJSON; m.actionItemsJSON = f.actionItemsJSON; m.followUpEmail = f.followUpEmail
                m.translatedText = f.translatedText; m.translatedLanguage = f.translatedLanguage; m.folderID = f.folderID
                m.tagsJSON = f.tagsJSON; m.categoryRaw = f.categoryRaw; m.autoCategory = f.autoCategory
                m.isFavorite = f.isFavorite; m.highlightsJSON = f.highlightsJSON; m.formatsJSON = f.formatsJSON
                m.aiSpeakerNamesJSON = f.aiSpeakerNamesJSON; m.participantsJSON = f.participantsJSON
                m.aiEngine = f.aiEngine; m.voiceprintsJSON = f.voiceprintsJSON; m.deletedAt = f.deletedAt
                m.isLocked = f.isLocked; m.keyPointTimesJSON = f.keyPointTimesJSON; m.timedNotesJSON = f.timedNotesJSON
                m.processingSeconds = f.processingSeconds; m.decisionsJSON = f.decisionsJSON
                m.chaptersJSON = f.chaptersJSON; m.flashcardsJSON = f.flashcardsJSON; m.isArchived = f.isArchived
                m.consentNoted = f.consentNoted; m.photosData = f.photosData
                m.micAudio = f.micAudio; m.systemAudio = f.systemAudio
                m.agendaJSON = f.agendaJSON ?? ""
            } else {
                m.autoTitle = false
                m.categoryRaw = note.category
                m.tags = note.tags
                m.attendees = note.participants.joined(separator: ", ")
                m.keyPoints = note.keyPoints
                m.actionItems = note.tasks
                m.segments = note.transcript
                m.formats = note.formats
                m.sourceDevice = ""
                m.status = .ready
            }
            context.insert(m)
            result.added += 1
        }
        try context.save()
        return result
    }
}
