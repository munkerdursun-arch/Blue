import Foundation

/// « Mes modèles » : réglages de résumé enregistrés (longueur, langue, consignes),
/// appliqués d'un seul geste à une note, ou automatiquement aux nouveaux enregistrements.
struct SummaryTemplate: Codable, Hashable, Identifiable, Sendable {
    enum Length: String, Codable, CaseIterable, Identifiable, Sendable {
        case short, standard, detailed
        var id: String { rawValue }
        var label: String {
            switch self {
            case .short: return "Court"
            case .standard: return "Standard"
            case .detailed: return "Détaillé"
            }
        }
        var instruction: String {
            switch self {
            case .short: return "Résumé très court : 40 à 90 mots, 3 à 5 points clés maximum."
            case .standard: return ""
            case .detailed: return "Résumé détaillé : 250 à 500 mots, jusqu'à 12 points clés, sans perdre les chiffres et les nuances."
            }
        }
    }

    var id = UUID()
    var name: String
    var symbol: String = "wand.and.stars"
    var length: Length = .standard
    /// Langue du résumé (code MeetingLanguage) ; vide = langue des réglages.
    var languageCode: String = ""
    /// Consignes libres : sections voulues, ton, points à mettre en avant…
    var instructions: String = ""

    var language: MeetingLanguage {
        MeetingLanguage(rawValue: languageCode).flatMap { $0 == .auto ? nil : $0 } ?? AppSettings.summaryLanguage
    }

    /// Texte ajouté à la consigne de l'IA.
    var promptAddition: String {
        let parts = [length.instruction, instructions.trimmingCharacters(in: .whitespacesAndNewlines)].filter { !$0.isEmpty }
        return parts.joined(separator: "\n")
    }

    static let examples: [SummaryTemplate] = [
        SummaryTemplate(name: "Rendez-vous client", symbol: "briefcase.fill", length: .standard,
                        instructions: "Mets en avant les besoins exprimés par le client, ses objections, le budget évoqué et les prochaines étapes convenues."),
        SummaryTemplate(name: "Point rapide", symbol: "bolt.fill", length: .short,
                        instructions: "Va droit au but : décisions prises et qui fait quoi."),
    ]
}

/// Stockage des modèles (réglages de l'appareil).
enum TemplateStore {
    static let key = "summaryTemplates"
    static let defaultKey = "defaultTemplateID"

    static func load() -> [SummaryTemplate] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return SummaryTemplate.examples }
        return (try? JSONDecoder().decode([SummaryTemplate].self, from: data)) ?? SummaryTemplate.examples
    }

    static func save(_ templates: [SummaryTemplate]) {
        UserDefaults.standard.set(try? JSONEncoder().encode(templates), forKey: key)
    }

    /// Modèle appliqué automatiquement aux nouveaux enregistrements (nil = résumé standard).
    static var defaultTemplate: SummaryTemplate? {
        guard let raw = UserDefaults.standard.string(forKey: defaultKey), let id = UUID(uuidString: raw) else { return nil }
        return load().first { $0.id == id }
    }
}
