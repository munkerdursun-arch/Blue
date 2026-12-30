import Foundation

/// Un passage de transcription : qui parle, quand, et quoi.
struct TranscriptSegment: Codable, Hashable, Identifiable, Sendable {
    var id: UUID = UUID()
    var start: Double
    var end: Double
    var text: String
    var speaker: String
    /// Piste d'origine (0 = micro, 1 = son du Mac), pour refaire la séparation des voix.
    var source: Int? = nil
    /// Confiance moyenne de la reconnaissance (0–1), si le moteur la fournit : passages douteux surlignés.
    var confidence: Double? = nil

    /// Recolle les morceaux consécutifs d'une même voix (pause courte, texte raisonnable)
    /// pour que la transcription reste lisible.
    static func merged(_ list: [TranscriptSegment], maxGap: Double = 1.5, maxLength: Int = 600) -> [TranscriptSegment] {
        var out: [TranscriptSegment] = []
        for segment in list.sorted(by: { $0.start < $1.start }) {
            if var last = out.last, last.speaker == segment.speaker, last.source == segment.source,
               segment.start - last.end <= maxGap, last.text.count + segment.text.count <= maxLength {
                if let a = last.confidence, let b = segment.confidence {
                    let wa = Double(last.text.count), wb = Double(segment.text.count)
                    last.confidence = (a * wa + b * wb) / max(wa + wb, 1)
                } else {
                    last.confidence = last.confidence ?? segment.confidence
                }
                last.text += " " + segment.text
                last.end = max(last.end, segment.end)
                out[out.count - 1] = last
            } else {
                out.append(segment)
            }
        }
        return out
    }
}

/// Note écrite (ou photo) prise pendant l'enregistrement.
struct TimedNote: Codable, Hashable, Identifiable, Sendable {
    var id: UUID = UUID()
    /// Secondes depuis le début de l'enregistrement.
    var time: Double
    var text: String = ""
    /// Index dans Meeting.photos, nil pour une note écrite.
    var photoIndex: Int? = nil
    /// Texte lu sur la photo (Vision, sur l'appareil).
    var ocrText: String = ""
}

/// Une tâche extraite par l'IA (ou ajoutée à la main).
struct ActionItem: Codable, Hashable, Identifiable, Sendable {
    var id: UUID = UUID()
    var task: String
    var owner: String = ""
    /// Échéance telle qu'elle a été dite (« jeudi prochain »).
    var due: String = ""
    var done: Bool = false
    /// Échéance précise, si elle a pu être calculée.
    var dueDate: Date? = nil
    /// Identifiant du rappel créé dans l'app Rappels d'Apple.
    var reminderID: String? = nil
    /// Tableau des tâches : « en cours » (entre « à faire » et « fait »).
    var inProgress: Bool = false

    init(task: String, owner: String = "", due: String = "", dueDate: Date? = nil) {
        self.task = task
        self.owner = owner
        self.due = due
        self.dueDate = dueDate
    }

    // Décodage tolérant : une ancienne tâche sans les nouveaux champs reste lisible.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        task = try c.decodeIfPresent(String.self, forKey: .task) ?? ""
        owner = try c.decodeIfPresent(String.self, forKey: .owner) ?? ""
        due = try c.decodeIfPresent(String.self, forKey: .due) ?? ""
        done = try c.decodeIfPresent(Bool.self, forKey: .done) ?? false
        dueDate = try c.decodeIfPresent(Date.self, forKey: .dueDate)
        reminderID = try c.decodeIfPresent(String.self, forKey: .reminderID)
        inProgress = try c.decodeIfPresent(Bool.self, forKey: .inProgress) ?? false
    }

    var hasReminder: Bool { !(reminderID ?? "").isEmpty }
}

/// Type de note. Choisi à l'enregistrement ou proposé par l'IA.
enum NoteCategory: String, CaseIterable, Identifiable, Codable, Sendable {
    case meeting, call, memo, idea, lecture, interview, journal

    var id: String { rawValue }

    var label: String {
        switch self {
        case .meeting: return "Réunion"
        case .call: return "Appel"
        case .memo: return "Note"
        case .idea: return "Idée"
        case .lecture: return "Cours"
        case .interview: return "Entretien"
        case .journal: return "Journal"
        }
    }

    var pluralLabel: String {
        switch self {
        case .meeting: return "Réunions"
        case .call: return "Appels"
        case .memo: return "Notes"
        case .idea: return "Idées"
        case .lecture: return "Cours"
        case .interview: return "Entretiens"
        case .journal: return "Journal"
        }
    }

    var symbol: String {
        switch self {
        case .meeting: return "person.3.fill"
        case .call: return "phone.fill"
        case .memo: return "note.text"
        case .idea: return "lightbulb.fill"
        case .lecture: return "graduationcap.fill"
        case .interview: return "mic.fill"
        case .journal: return "book.fill"
        }
    }

    var colorName: String {
        switch self {
        case .meeting: return "blue"
        case .call: return "green"
        case .memo: return "indigo"
        case .idea: return "yellow"
        case .lecture: return "orange"
        case .interview: return "pink"
        case .journal: return "teal"
        }
    }

    /// Correspondance souple avec la réponse de l'IA.
    static func from(aiLabel: String) -> NoteCategory? {
        let l = aiLabel.lowercased()
        return allCases.first { l.contains($0.label.lowercased()) || l.contains($0.rawValue) }
    }
}

/// « Transformer en… » : ce que l'on peut générer à partir d'un enregistrement.
enum NoteFormat: String, CaseIterable, Identifiable, Sendable {
    case minutes, cleanText, actionList, email, teamsMessage, sms, article, socialPost, studyNotes, journalEntry, quotes, faq, clarify, custom

    var id: String { rawValue }

    var label: String {
        switch self {
        case .minutes: return "Compte rendu"
        case .cleanText: return "Texte propre"
        case .actionList: return "Liste de tâches"
        case .email: return "E-mail"
        case .teamsMessage: return "Message Teams / Slack"
        case .sms: return "SMS / WhatsApp"
        case .article: return "Article"
        case .socialPost: return "Post LinkedIn"
        case .studyNotes: return "Fiche de révision"
        case .journalEntry: return "Journal"
        case .quotes: return "Citations clés"
        case .faq: return "Questions-réponses"
        case .clarify: return "Points à clarifier"
        case .custom: return "Personnalisé"
        }
    }

    var subtitle: String {
        switch self {
        case .minutes: return "Ordre du jour, décisions, prochaines étapes"
        case .cleanText: return "L'idée réécrite, claire et prête à partager"
        case .actionList: return "Tâches classées par priorité"
        case .email: return "Compte rendu prêt à envoyer"
        case .teamsMessage: return "Suivi court pour le canal de l'équipe"
        case .sms: return "Trois lignes pour un message rapide"
        case .article: return "Texte structuré avec titres"
        case .socialPost: return "Post court et engageant"
        case .studyNotes: return "Notions, définitions, à retenir"
        case .journalEntry: return "Récit à la première personne"
        case .quotes: return "Les phrases marquantes"
        case .faq: return "Questions et réponses"
        case .clarify: return "Désaccords, flous, questions restées ouvertes"
        case .custom: return "Ta propre consigne"
        }
    }

    var symbol: String {
        switch self {
        case .minutes: return "doc.text.fill"
        case .cleanText: return "text.alignleft"
        case .actionList: return "checklist"
        case .email: return "envelope.fill"
        case .teamsMessage: return "bubble.left.and.bubble.right.fill"
        case .sms: return "message.fill"
        case .article: return "newspaper.fill"
        case .socialPost: return "bubble.left.and.text.bubble.right.fill"
        case .studyNotes: return "graduationcap.fill"
        case .journalEntry: return "book.closed.fill"
        case .quotes: return "quote.opening"
        case .faq: return "questionmark.bubble.fill"
        case .clarify: return "exclamationmark.bubble.fill"
        case .custom: return "wand.and.stars"
        }
    }

    var colorName: String {
        switch self {
        case .minutes: return "blue"
        case .cleanText: return "purple"
        case .actionList: return "green"
        case .email: return "indigo"
        case .teamsMessage: return "purple"
        case .sms: return "green"
        case .article: return "purple"
        case .socialPost: return "teal"
        case .studyNotes: return "orange"
        case .journalEntry: return "pink"
        case .quotes: return "yellow"
        case .faq: return "mint"
        case .clarify: return "red"
        case .custom: return "gray"
        }
    }

    /// Consigne donnée à l'IA (la langue est ajoutée par le Summarizer).
    var instruction: String {
        switch self {
        case .minutes:
            return "Rédige un compte rendu structuré : contexte, points abordés, décisions, prochaines étapes (avec responsables si connus)."
        case .cleanText:
            return "Réécris ce qui a été dit en un texte propre et fluide : supprime les hésitations, répétitions et digressions, organise les idées en paragraphes courts, garde le sens et le ton de l'auteur. Ajoute un titre court."
        case .actionList:
            return "Dresse la liste des tâches à faire, regroupées par priorité (Urgent, Important, Plus tard), une ligne par tâche commençant par « - [ ] »."
        case .email:
            return "Rédige un e-mail de compte rendu professionnel et court : objet, salutation, résumé, décisions, prochaines étapes, formule de politesse."
        case .teamsMessage:
            return "Rédige un message de suivi pour un canal Teams ou Slack : une phrase d'intro, 3 à 5 puces (décisions, qui fait quoi, échéances), une question ou un appel à action. Ton direct, pas de formule de politesse, emojis sobres (2 maximum)."
        case .sms:
            return "Rédige un SMS de suivi de 3 lignes maximum (moins de 300 caractères) : l'essentiel décidé, la prochaine étape et sa date. Ton simple et cordial."
        case .article:
            return "Rédige un article clair avec un titre, une introduction, des intertitres et une conclusion, à partir des idées exprimées."
        case .socialPost:
            return "Rédige un post LinkedIn de 120 à 200 mots : une accroche forte, 3 idées clés, une question finale. Pas de hashtags excessifs (3 maximum)."
        case .studyNotes:
            return "Rédige une fiche de révision : notions clés, définitions, exemples, et une section « À retenir » en 5 points."
        case .journalEntry:
            return "Rédige une entrée de journal à la première personne, chaleureuse et fidèle à ce qui a été dit."
        case .quotes:
            return "Extrais les 5 à 10 phrases les plus marquantes, mot pour mot, avec l'intervenant si connu."
        case .faq:
            return "Rédige 5 à 8 questions-réponses qui couvrent l'essentiel du contenu."
        case .clarify:
            return "Liste les points à clarifier après cette réunion, en trois parties : « Désaccords » (sujets où les avis divergeaient, avec qui pensait quoi), « Flous » (décisions ou tâches sans responsable, sans date ou mal définies), « Questions ouvertes » (questions posées restées sans réponse). Pour chaque point, propose une question précise à poser pour le régler. N'invente rien : si une partie est vide, écris « Rien à signaler »."
        case .custom:
            return ""
        }
    }
}

/// Langues gérées. Le moteur Apple est utilisé quand il gère la langue sur l'appareil ;
/// sinon (ou en mode Auto), c'est Whisper, toujours hors ligne.
enum MeetingLanguage: String, CaseIterable, Identifiable, Codable, Sendable {
    case french = "fr-FR"
    case turkish = "tr-TR"
    case english = "en-US"
    case auto = "auto"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .french: return "Français"
        case .turkish: return "Turc"
        case .english: return "Anglais"
        case .auto: return "Auto / plusieurs langues"
        }
    }

    var flag: String {
        switch self {
        case .french: return "🇫🇷"
        case .turkish: return "🇹🇷"
        case .english: return "🇬🇧"
        case .auto: return "🌐"
        }
    }

    /// Locale pour le moteur Apple (nil = pas de moteur Apple, mode Auto).
    var appleLocale: Locale? {
        self == .auto ? nil : Locale(identifier: rawValue)
    }

    /// Code langue Whisper (nil = détection automatique).
    var whisperCode: String? {
        switch self {
        case .french: return "fr"
        case .turkish: return "tr"
        case .english: return "en"
        case .auto: return nil
        }
    }

    /// Langue source pour la traduction Apple (nil = détection automatique).
    var translationLanguage: Locale.Language? {
        whisperCode.map { Locale.Language(identifier: $0) }
    }

    /// Nom de la langue pour les consignes données à l'IA.
    var promptName: String {
        switch self {
        case .french, .auto: return "français"
        case .turkish: return "turc"
        case .english: return "anglais"
        }
    }

    static var outputChoices: [MeetingLanguage] { [.french, .turkish, .english] }
}

/// Copie figée d'une réunion (valeur simple, utilisable hors du thread principal) pour l'export.
struct MeetingSnapshot: Sendable {
    var title: String
    var createdAt: Date
    var duration: Double
    var attendees: String
    var language: MeetingLanguage
    var summary: String
    var keyPoints: [String]
    var actionItems: [ActionItem]
    var segments: [TranscriptSegment]
    var translatedText: String
    var category: NoteCategory = .memo
    var tags: [String] = []
    var highlights: [Double] = []
    var decisions: [String] = []
    /// L'accord des participants pour l'enregistrement a été demandé (#28).
    var consentNoted: Bool = false

    /// Mention ajoutée aux comptes rendus partagés.
    static let consentLine = "Enregistrement réalisé avec l'accord des participants."
}

enum JSONCoding {
    static func encode<T: Encodable>(_ value: T) -> String {
        guard let data = try? JSONEncoder().encode(value) else { return "[]" }
        return String(decoding: data, as: UTF8.self)
    }

    static func encodeObject(_ value: [String: String]) -> String {
        guard let data = try? JSONEncoder().encode(value) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }

    static func decode<T: Decodable>(_ string: String) -> T? {
        try? JSONDecoder().decode(T.self, from: Data(string.utf8))
    }
}

enum TimeFormat {
    /// 75 → « 01:15 », 3725 → « 1:02:05 »
    static func clock(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }

    /// Durée lisible : « 42 min », « 1 h 05 ».
    static func duration(_ seconds: Double) -> String {
        let minutes = Int((seconds / 60).rounded())
        if minutes < 1 { return "\(Int(seconds)) s" }
        if minutes < 60 { return "\(minutes) min" }
        return String(format: "%d h %02d", minutes / 60, minutes % 60)
    }
}

enum ResumoError: LocalizedError {
    case microphoneDenied
    case noMicrophone
    case audioFormat
    case speechUnavailable(String)
    case nothingToSummarize
    case aiUnavailable(String)
    case systemAudio(String)

    var errorDescription: String? {
        switch self {
        case .microphoneDenied:
            return "Accès au micro refusé. Autorise Résumo dans Réglages › Confidentialité › Micro."
        case .noMicrophone:
            return "Aucun micro disponible."
        case .audioFormat:
            return "Format audio non pris en charge."
        case .speechUnavailable(let detail):
            return "Transcription impossible : \(detail)"
        case .nothingToSummarize:
            return "La transcription est vide : rien à résumer."
        case .aiUnavailable(let detail):
            return detail
        case .systemAudio(let detail):
            return "Son des visios non capturé : \(detail)"
        }
    }
}

/// Chapitre thématique d'une note : titre et moment de l'audio où il commence.
struct Chapter: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var title: String
    var start: Double
}

/// Fiche de révision (question / réponse) tirée d'une note.
struct Flashcard: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var question: String
    var answer: String
}
