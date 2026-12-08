import Foundation

/// Un passage de transcription : qui parle, quand, et quoi.
struct TranscriptSegment: Codable, Hashable, Identifiable, Sendable {
    var id: UUID = UUID()
    var start: Double
    var end: Double
    var text: String
    var speaker: String
}

/// Une tâche extraite par l'IA (ou ajoutée à la main).
struct ActionItem: Codable, Hashable, Identifiable, Sendable {
    var id: UUID = UUID()
    var task: String
    var owner: String = ""
    var due: String = ""
    var done: Bool = false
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
}

enum JSONCoding {
    static func encode<T: Encodable>(_ value: T) -> String {
        guard let data = try? JSONEncoder().encode(value) else { return "[]" }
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
