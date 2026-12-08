import Foundation
import FoundationModels

/// Résumés, points clés, tâches, e-mail de suivi et nettoyage de dictée avec le
/// modèle d'Apple Intelligence SUR L'APPAREIL (framework Foundation Models).
///
/// Le modèle a une fenêtre de contexte limitée (≈ 4 000 jetons, entrée + sortie).
/// Les longues réunions sont donc résumées par morceaux (« map »), puis les notes
/// de chaque morceau sont fusionnées (« reduce ») avant le résumé final structuré.
enum Summarizer {

    // MARK: - Disponibilité

    /// nil si Apple Intelligence est utilisable, sinon un message à afficher.
    static var unavailableReason: String? {
        switch SystemLanguageModel.default.availability {
        case .available:
            return nil
        case .unavailable(let reason):
            switch reason {
            case .deviceNotEligible:
                return "Cet appareil ne gère pas Apple Intelligence : résumés indisponibles."
            case .appleIntelligenceNotEnabled:
                return "Active Apple Intelligence dans Réglages pour obtenir les résumés."
            case .modelNotReady:
                return "Le modèle d'Apple Intelligence se télécharge encore. Réessaie dans quelques minutes."
            @unknown default:
                return "Apple Intelligence est indisponible pour le moment."
            }
        @unknown default:
            return "Apple Intelligence est indisponible pour le moment."
        }
    }

    // MARK: - Structures générées

    @Generable
    struct GeneratedSummary {
        @Guide(description: "Titre court et précis de la réunion, 3 à 8 mots, sans guillemets")
        var title: String
        @Guide(description: "Résumé fidèle de la réunion en 3 à 6 phrases")
        var summary: String
        @Guide(description: "Les 3 à 8 points clés ou décisions, une phrase courte chacun")
        var keyPoints: [String]
        @Guide(description: "Les tâches concrètes à faire après la réunion. Liste vide s'il n'y en a pas.")
        var actionItems: [GeneratedAction]
    }

    @Generable
    struct GeneratedAction {
        @Guide(description: "La tâche à faire, commençant par un verbe")
        var task: String
        @Guide(description: "La personne responsable si elle est nommée, sinon une chaîne vide")
        var owner: String
        @Guide(description: "L'échéance si elle est mentionnée, sinon une chaîne vide")
        var due: String
    }

    // MARK: - Résumé de réunion

    private static let directLimit = 6_000   // caractères envoyés en une fois
    private static let chunkSize = 4_500     // taille d'un morceau pour les longues réunions

    static func summarize(transcript: String, attendees: String, outputLanguage: MeetingLanguage) async throws -> GeneratedSummary {
        if let reason = unavailableReason { throw ResumoError.aiUnavailable(reason) }
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw ResumoError.nothingToSummarize }

        var material = text
        if material.count > directLimit {
            material = try await condense(material, language: outputLanguage)
        }
        do {
            return try await structuredSummary(of: material, attendees: attendees, language: outputLanguage)
        } catch {
            // Si le contexte déborde malgré tout, on condense encore une fois.
            let shorter = try await condense(material, language: outputLanguage, chunk: 2_500)
            return try await structuredSummary(of: shorter, attendees: attendees, language: outputLanguage)
        }
    }

    private static func structuredSummary(of material: String, attendees: String, language: MeetingLanguage) async throws -> GeneratedSummary {
        let session = LanguageModelSession(instructions: """
            Tu es un assistant qui rédige des comptes rendus de réunion fidèles et concis.
            N'invente rien : utilise uniquement ce qui figure dans le texte fourni.
            Rédige toute ta réponse en \(language.promptName).
            """)
        let participants = attendees.isEmpty ? "" : "Participants prévus : \(attendees)\n"
        let prompt = "\(participants)Voici la réunion (transcription ou notes) :\n\n\(material)"
        let response = try await session.respond(to: prompt, generating: GeneratedSummary.self,
                                                 options: GenerationOptions(temperature: 0.3))
        return response.content
    }

    /// Réduit un long texte en notes, morceau par morceau, jusqu'à passer sous la limite.
    private static func condense(_ text: String, language: MeetingLanguage, chunk: Int = chunkSize) async throws -> String {
        var current = text
        var rounds = 0
        while current.count > directLimit && rounds < 4 {
            var notes: [String] = []
            for part in chunks(of: current, size: chunk) {
                let session = LanguageModelSession(instructions: """
                    Résume l'extrait de réunion en notes concises (puces), en conservant
                    les décisions, chiffres, noms, dates et tâches. N'invente rien.
                    Rédige en \(language.promptName).
                    """)
                let response = try await session.respond(to: part, options: GenerationOptions(temperature: 0.2))
                notes.append(response.content)
            }
            current = notes.joined(separator: "\n")
            rounds += 1
        }
        return current
    }

    /// Découpe sur les fins de ligne pour ne pas couper une phrase au milieu.
    static func chunks(of text: String, size: Int) -> [String] {
        var result: [String] = []
        var current = ""
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if current.count + line.count + 1 > size, !current.isEmpty {
                result.append(current)
                current = ""
            }
            if line.count > size {
                // Ligne géante (rare) : découpe brute.
                var rest = Substring(line)
                while !rest.isEmpty {
                    result.append(String(rest.prefix(size)))
                    rest = rest.dropFirst(size)
                }
            } else {
                current += (current.isEmpty ? "" : "\n") + line
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    // MARK: - Autres usages

    /// E-mail de compte rendu prêt à envoyer, à partir du résumé et des tâches.
    static func followUpEmail(for snapshot: MeetingSnapshot, language: MeetingLanguage) async throws -> String {
        if let reason = unavailableReason { throw ResumoError.aiUnavailable(reason) }
        let tasks = snapshot.actionItems.map { "- \($0.task)\($0.owner.isEmpty ? "" : " (\($0.owner))")" }.joined(separator: "\n")
        let points = snapshot.keyPoints.map { "- \($0)" }.joined(separator: "\n")
        let session = LanguageModelSession(instructions: """
            Rédige un e-mail de compte rendu professionnel, clair et court, en \(language.promptName).
            Structure : objet, salutation, résumé, décisions, prochaines étapes, formule de politesse.
            N'invente aucune information.
            """)
        let prompt = """
            Réunion : \(snapshot.title)
            Participants : \(snapshot.attendees.isEmpty ? "non précisés" : snapshot.attendees)
            Résumé : \(snapshot.summary)
            Points clés :
            \(points)
            Tâches :
            \(tasks)
            """
        return try await session.respond(to: prompt, options: GenerationOptions(temperature: 0.4)).content
    }

    /// Nettoie une dictée : ponctuation, hésitations (« euh »), répétitions.
    static func cleanDictation(_ text: String, language: MeetingLanguage) async throws -> String {
        guard unavailableReason == nil, !text.isEmpty else { return text }
        let session = LanguageModelSession(instructions: """
            Corrige la ponctuation, les majuscules et supprime les hésitations et répétitions
            du texte dicté, sans changer le sens ni ajouter d'information.
            Garde la langue d'origine (\(language.promptName) en général).
            Réponds uniquement avec le texte corrigé.
            """)
        let response = try await session.respond(to: text, options: GenerationOptions(temperature: 0.1))
        return response.content.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
