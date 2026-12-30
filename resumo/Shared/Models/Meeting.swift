import Foundation
import SwiftData

enum MeetingStatus: String, Codable {
    case processing   // transcription / résumé en cours
    case ready        // terminé
    case failed       // erreur (voir errorMessage)
}

/// Une note vocale (réunion, mémo, idée, cours…). Le nom « Meeting » est historique.
/// Synchronisée par iCloud (base privée) entre iPhone et Mac.
///
/// Contraintes CloudKit respectées : toutes les propriétés ont une valeur par défaut,
/// aucune contrainte d'unicité, aucune relation obligatoire. Les listes (segments,
/// tâches…) sont stockées en JSON : c'est plus simple à synchroniser et le site web
/// (CloudKit JS) peut les lire directement.
@Model
final class Meeting {
    var id: UUID = UUID()
    var title: String = ""
    /// true tant que le titre n'a pas été saisi : l'IA peut alors le proposer.
    var autoTitle: Bool = true
    var createdAt: Date = Date()
    var duration: Double = 0
    var languageCode: String = MeetingLanguage.french.rawValue
    var attendees: String = ""
    var calendarEventID: String = ""
    var sourceDevice: String = ""
    var engine: String = ""
    var statusRaw: String = MeetingStatus.processing.rawValue
    var errorMessage: String = ""

    /// Transcription en texte brut (« Intervenant : texte » par ligne) : recherche + web.
    var transcriptText: String = ""
    var segmentsJSON: String = "[]"

    var summary: String = ""
    var keyPointsJSON: String = "[]"
    var actionItemsJSON: String = "[]"
    var followUpEmail: String = ""

    var translatedText: String = ""
    var translatedLanguage: String = ""

    // Organisation (inspirée de Voicely : dossiers, tags, favoris, catégories)
    /// Identifiant du dossier (Folder.id), vide = aucun dossier.
    var folderID: String = ""
    var tagsJSON: String = "[]"
    var categoryRaw: String = NoteCategory.memo.rawValue
    /// true tant que la catégorie n'a pas été choisie à la main : l'IA peut la proposer.
    var autoCategory: Bool = true
    var isFavorite: Bool = false
    /// Moments marqués pendant l'enregistrement (secondes depuis le début).
    var highlightsJSON: String = "[]"
    /// Textes générés par « Transformer en… » : [NoteFormat.rawValue: texte].
    var formatsJSON: String = "{}"
    /// Noms d'intervenants proposés par l'IA (pas encore confirmés par l'utilisateur).
    var aiSpeakerNamesJSON: String = "[]"
    /// Mac : chemin de la vidéo de l'écran (fichier local, non synchronisé).
    var screenRecordingPath: String = ""
    /// Participants saisis avant ou pendant l'enregistrement : [Participant] en JSON.
    var participantsJSON: String = "[]"
    /// Moteur qui a produit le résumé (« apple », « local:gemma4:12b »).
    var aiEngine: String = ""
    /// Empreinte vocale moyenne de chaque intervenant : [nom: vecteur] en JSON (reconnaissance d'une réunion à l'autre).
    var voiceprintsJSON: String = "{}"
    /// Corbeille : date de suppression (nil = note active). Supprimée définitivement après 30 jours.
    var deletedAt: Date? = nil
    /// Note protégée par Face ID / code.
    var isLocked: Bool = false
    /// Projet principal détecté par l'IA (ex. « Memora »).
    var project: String = ""
    /// Moment de l'audio (secondes) d'où vient chaque point clé, -1 si inconnu.
    var keyPointTimesJSON: String = "[]"
    /// Notes écrites et photos prises pendant l'enregistrement : [TimedNote] en JSON.
    var timedNotesJSON: String = "[]"
    /// Photos prises pendant l'enregistrement (JPEG), dans l'ordre de TimedNote.photoIndex.
    @Attribute(.externalStorage) var photosData: Data?
    /// Durée du traitement (transcription + résumé), en secondes : écran Diagnostic.
    var processingSeconds: Double = 0
    /// Décisions prises pendant la réunion (registre des décisions) : [String] en JSON.
    var decisionsJSON: String = "[]"
    /// Chapitres thématiques : [Chapter] en JSON.
    var chaptersJSON: String = "[]"
    /// Fiches de révision : [Flashcard] en JSON.
    var flashcardsJSON: String = "[]"
    /// Rangée dans les archives (masquée de la bibliothèque, rien n'est supprimé).
    var isArchived: Bool = false
    /// L'utilisateur a indiqué avoir prévenu les participants de l'enregistrement.
    var consentNoted: Bool = false

    /// Ordre du jour (points, repères, compte rendu par point) en JSON ; vide si aucun.
    var agendaJSON: String = ""

    /// Audio compressé (AAC). Stocké hors de la base et synchronisé en pièce jointe iCloud.
    @Attribute(.externalStorage) var micAudio: Data?
    /// Son des visios capturé sur le Mac (participants distants).
    @Attribute(.externalStorage) var systemAudio: Data?

    init(title: String, language: MeetingLanguage, attendees: String = "", calendarEventID: String = "") {
        self.title = title
        self.autoTitle = title.isEmpty
        self.languageCode = language.rawValue
        self.attendees = attendees
        self.calendarEventID = calendarEventID
        self.createdAt = Date()
        self.sourceDevice = Meeting.currentDevice
    }

    /// Appareil sur lequel tourne l'appli (« Mac » ou « iPhone »).
    static var currentDevice: String {
        #if os(macOS)
        return "Mac"
        #else
        return "iPhone"
        #endif
    }

    // MARK: - Accès typés

    var status: MeetingStatus {
        get { MeetingStatus(rawValue: statusRaw) ?? .ready }
        set { statusRaw = newValue.rawValue }
    }

    var language: MeetingLanguage {
        get { MeetingLanguage(rawValue: languageCode) ?? .french }
        set { languageCode = newValue.rawValue }
    }

    var segments: [TranscriptSegment] {
        get { JSONCoding.decode(segmentsJSON) ?? [] }
        set {
            segmentsJSON = JSONCoding.encode(newValue)
            transcriptText = newValue.map { "\($0.speaker) : \($0.text)" }.joined(separator: "\n")
        }
    }

    var keyPoints: [String] {
        get { JSONCoding.decode(keyPointsJSON) ?? [] }
        set { keyPointsJSON = JSONCoding.encode(newValue) }
    }

    var actionItems: [ActionItem] {
        get { JSONCoding.decode(actionItemsJSON) ?? [] }
        set { actionItemsJSON = JSONCoding.encode(newValue) }
    }

    var tags: [String] {
        get { JSONCoding.decode(tagsJSON) ?? [] }
        set {
            var seen: [String] = []
            for tag in newValue.map({ Self.normalizeTag($0) }) where !tag.isEmpty && !seen.contains(tag) { seen.append(tag) }
            tagsJSON = JSONCoding.encode(seen)
        }
    }

    var category: NoteCategory {
        get { NoteCategory(rawValue: categoryRaw) ?? .memo }
        set { categoryRaw = newValue.rawValue }
    }

    var highlights: [Double] {
        get { JSONCoding.decode(highlightsJSON) ?? [] }
        set { highlightsJSON = JSONCoding.encode(newValue.sorted()) }
    }

    var formats: [String: String] {
        get { JSONCoding.decode(formatsJSON) ?? [:] }
        set { formatsJSON = JSONCoding.encodeObject(newValue) }
    }

    var openTaskCount: Int { actionItems.filter { !$0.done }.count }

    var voiceprints: [String: [Float]] {
        get { JSONCoding.decode(voiceprintsJSON) ?? [:] }
        set { voiceprintsJSON = JSONCoding.encode(newValue) }
    }

    var keyPointTimes: [Double] {
        get { JSONCoding.decode(keyPointTimesJSON) ?? [] }
        set { keyPointTimesJSON = JSONCoding.encode(newValue) }
    }

    var timedNotes: [TimedNote] {
        get { JSONCoding.decode(timedNotesJSON) ?? [] }
        set { timedNotesJSON = JSONCoding.encode(newValue) }
    }

    var photos: [Data] {
        get {
            guard let photosData else { return [] }
            return (try? PropertyListDecoder().decode([Data].self, from: photosData)) ?? []
        }
        set { photosData = newValue.isEmpty ? nil : try? PropertyListEncoder().encode(newValue) }
    }

    var isDeleted: Bool { deletedAt != nil }

    var decisions: [String] {
        get { JSONCoding.decode(decisionsJSON) ?? [] }
        set { decisionsJSON = JSONCoding.encode(newValue) }
    }

    var chapters: [Chapter] {
        get { JSONCoding.decode(chaptersJSON) ?? [] }
        set { chaptersJSON = JSONCoding.encode(newValue) }
    }

    var flashcards: [Flashcard] {
        get { JSONCoding.decode(flashcardsJSON) ?? [] }
        set { flashcardsJSON = JSONCoding.encode(newValue) }
    }

    /// « #Budget Projet » → « budget projet » : tags en minuscules, sans #.
    static func normalizeTag(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "#"))
            .lowercased()
    }

    var speakers: [String] {
        var seen: [String] = []
        for s in segments where !seen.contains(s.speaker) { seen.append(s.speaker) }
        return seen
    }

    /// Renomme un intervenant partout dans la transcription. Donner le nom d'un autre
    /// intervenant fusionne les deux. Un nom choisi à la main n'est plus « proposé par l'IA ».
    func renameSpeaker(_ old: String, to new: String, byAI: Bool = false, learnVoice: Bool = true) {
        let trimmed = new.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != old else { return }
        segments = segments.map { seg in
            var s = seg
            if s.speaker == old { s.speaker = trimmed }
            return s
        }
        // Empreinte vocale : suit le nouveau nom ; un nom donné à la main est mémorisé
        // pour reconnaître cette voix dans les prochaines réunions.
        var prints = voiceprints
        if let print = prints.removeValue(forKey: old) {
            prints[trimmed] = prints[trimmed].map { VoiceprintStore.average($0, print) } ?? print
            voiceprints = prints
            if !byAI && learnVoice { VoiceprintStore.learn(name: trimmed, embedding: print) }
        }
        var ai = aiSpeakerNames.filter { $0 != old && $0 != trimmed }
        if byAI { ai.append(trimmed) }
        aiSpeakerNames = ai
        // Les responsables des tâches suivent le nouveau nom.
        actionItems = actionItems.map { item in
            var i = item
            if i.owner == old { i.owner = trimmed }
            return i
        }
    }

    var aiSpeakerNames: [String] {
        get { JSONCoding.decode(aiSpeakerNamesJSON) ?? [] }
        set { aiSpeakerNamesJSON = JSONCoding.encode(newValue) }
    }

    /// Statistiques de parole d'un intervenant : durée (s) et nombre d'interventions.
    func speakingStats(for speaker: String) -> (seconds: Double, turns: Int) {
        var seconds = 0.0, turns = 0, previous = ""
        for s in segments {
            if s.speaker == speaker {
                seconds += max(0, s.end - s.start)
                if previous != speaker { turns += 1 }
            }
            previous = s.speaker
        }
        return (seconds, turns)
    }

    /// Invités du calendrier (liste séparée par des virgules).
    var attendeeNames: [String] {
        let known = participants.map(\.name)
        if !known.isEmpty { return known }
        return attendees.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Transcription horodatée, utilisée comme entrée de l'IA.
    /// Texte envoyé à l'IA, aussi court que possible (moins de texte = résumé plus rapide) :
    /// pas d'horodatage ; le nom de l'intervenant seulement s'il y en a plusieurs,
    /// et seulement quand il change.
    var transcriptForAI: String {
        let list = segments
        let multiple = Set(list.map(\.speaker)).count > 1
        var lines: [String] = []
        var previous = ""
        for segment in list {
            let text = segment.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            if multiple && segment.speaker != previous {
                lines.append("\(segment.speaker) : \(text)")
                previous = segment.speaker
            } else {
                lines.append(text)
            }
        }
        let notes = timedNotes.compactMap { note -> String? in
            let text = [note.text, note.ocrText].filter { !$0.isEmpty }.joined(separator: " — ")
            return text.isEmpty ? nil : "[\(note.photoIndex == nil ? "Note écrite" : "Photo") à \(TimeFormat.clock(note.time))] \(text)"
        }
        if !notes.isEmpty { lines.append("\nNotes prises pendant l'enregistrement :\n" + notes.joined(separator: "\n")) }
        return lines.joined(separator: "\n")
    }

    var snapshot: MeetingSnapshot {
        MeetingSnapshot(
            title: title.isEmpty ? "Réunion" : title,
            createdAt: createdAt,
            duration: duration,
            attendees: attendees,
            language: language,
            summary: summary,
            keyPoints: keyPoints,
            actionItems: actionItems,
            segments: segments,
            translatedText: translatedText,
            category: category,
            tags: tags,
            highlights: highlights,
            decisions: decisions,
            consentNoted: consentNoted
        )
    }
}
