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

    /// true si l'IA locale (Ollama, sur le Mac) sera utilisée.
    static var usesLocal: Bool {
        #if os(macOS)
        return AppSettings.aiEngine != .apple && LocalLLM.isReady
        #else
        return false
        #endif
    }

    /// Nom du moteur, mémorisé dans la note.
    static var engineName: String { usesLocal ? "local:\(LocalLLM.model)" : "apple" }

    /// Revérifie l'IA locale juste avant de s'en servir.
    private static func local() async -> Bool {
        #if os(macOS)
        guard AppSettings.aiEngine != .apple else { return false }
        return await LocalLLM.refresh()
        #else
        return false
        #endif
    }

    /// nil si une IA est utilisable (locale ou Apple), sinon un message à afficher.
    static var unavailableReason: String? {
        if usesLocal { return nil }
        return appleUnavailableReason
    }

    private static var appleUnavailableReason: String? {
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

    // MARK: - Résultat (commun aux deux moteurs)

    struct ActionResult: Codable {
        var task: String
        var owner: String
        var due: String
        var dueISO: String
    }

    struct SummaryResult: Codable {
        var title: String
        var summary: String
        var keyPoints: [String]
        var actionItems: [ActionResult]
        var category: String
        var tags: [String]
        var folder: String

        init(_ g: GeneratedSummary) {
            title = g.title; summary = g.summary; keyPoints = g.keyPoints
            actionItems = g.actionItems.map { ActionResult(task: $0.task, owner: $0.owner, due: $0.due, dueISO: $0.dueISO) }
            category = g.category; tags = g.tags; folder = g.folder
        }
    }

    // MARK: - Structures générées (Apple)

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
        @Guide(description: "Type de l'enregistrement, un seul mot parmi : Réunion, Appel, Note, Idée, Cours, Entretien, Journal")
        var category: String
        @Guide(description: "2 à 5 mots-clés courts en minuscules décrivant les sujets (ex. budget, recrutement)")
        var tags: [String]
        @Guide(description: "Nom exact d'un dossier de la liste fournie qui convient à cet enregistrement, ou une chaîne vide si aucun ne convient")
        var folder: String
    }

    @Generable
    struct GeneratedAction {
        @Guide(description: "La tâche à faire, commençant par un verbe")
        var task: String
        @Guide(description: "La personne responsable si elle est nommée, sinon une chaîne vide")
        var owner: String
        @Guide(description: "L'échéance telle qu'elle est dite (ex. « jeudi », « avant la fin du mois »), sinon une chaîne vide")
        var due: String
        @Guide(description: "L'échéance au format AAAA-MM-JJ ou AAAA-MM-JJTHH:MM, calculée à partir de la date de l'enregistrement. Chaîne vide si aucune échéance.")
        var dueISO: String
    }

    // MARK: - Résumé de réunion

    // Le modèle d'Apple a une fenêtre d'environ 4 000 jetons (consigne + texte + réponse).
    // Moins de morceaux = moins d'appels = résumé plus rapide. Si le contexte déborde,
    // summarize() recondense automatiquement avec des morceaux plus petits.
    private static let directLimit = 9_000   // caractères envoyés en une fois
    private static let chunkSize = 7_500     // taille d'un morceau pour les longues réunions

    static func summarize(transcript: String, attendees: String, outputLanguage: MeetingLanguage,
                          recordedAt: Date = Date(), folderNames: [String] = [],
                          instructions: String = "") async throws -> SummaryResult {
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw ResumoError.nothingToSummarize }
        let instructions = [instructions, vocabularyHint].filter { !$0.isEmpty }.joined(separator: "\n")
        if await local() {
            return try await LocalSummarizer.summarize(text, attendees: attendees, language: outputLanguage,
                                                       recordedAt: recordedAt, folderNames: folderNames,
                                                       instructions: instructions)
        }
        if let reason = appleUnavailableReason { throw ResumoError.aiUnavailable(reason) }

        var material = text
        if material.count > directLimit {
            material = try await condense(material, language: outputLanguage)
        }
        do {
            return SummaryResult(try await structuredSummary(of: material, attendees: attendees, language: outputLanguage,
                                                             recordedAt: recordedAt, folderNames: folderNames,
                                                             instructions: instructions))
        } catch {
            // Si le contexte déborde malgré tout, on condense encore une fois.
            let shorter = try await condense(material, language: outputLanguage, chunk: 2_500)
            return SummaryResult(try await structuredSummary(of: shorter, attendees: attendees, language: outputLanguage,
                                                             recordedAt: recordedAt, folderNames: folderNames,
                                                             instructions: instructions))
        }
    }

    private static func structuredSummary(of material: String, attendees: String, language: MeetingLanguage,
                                          recordedAt: Date, folderNames: [String],
                                          instructions: String = "") async throws -> GeneratedSummary {
        let session = LanguageModelSession(instructions: """
            Tu es un assistant qui résume des enregistrements vocaux (réunions, notes, idées, cours) de façon fidèle et concise.
            N'invente rien : utilise uniquement ce qui figure dans le texte fourni.
            Rédige toute ta réponse en \(language.promptName).
            """ + (instructions.isEmpty ? "" : "\nConsignes de l'utilisateur : \(instructions)"))
        let participants = attendees.isEmpty ? "" : "Participants prévus : \(attendees)\n"
        let folders = folderNames.isEmpty ? "Dossiers existants : aucun\n" : "Dossiers existants : \(folderNames.joined(separator: ", "))\n"
        let prompt = """
            Date de l'enregistrement : \(dateContext(recordedAt))
            \(participants)\(folders)
            Voici l'enregistrement (transcription ou notes) :

            \(material)
            """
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
                    Résume l'extrait en 5 à 10 puces très courtes, en conservant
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

    /// « mardi 8 décembre 2026, 14:30 (2026-12-08) » : sert à calculer les échéances.
    static func dateContext(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "fr_FR")
        f.dateFormat = "EEEE d MMMM yyyy, HH:mm"
        let iso = DateFormatter()
        iso.locale = Locale(identifier: "en_US_POSIX")
        iso.dateFormat = "yyyy-MM-dd"
        return "\(f.string(from: date)) (\(iso.string(from: date)))"
    }

    /// Convertit l'échéance proposée par l'IA en date. Si l'IA n'a rien donné, on tente
    /// une détection de date dans le texte dit (« demain à 10 h »).
    static func parseDue(iso: String, spoken: String, task: String) -> Date? {
        let trimmed = iso.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            for pattern in ["yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd HH:mm", "yyyy-MM-dd"] {
                f.dateFormat = pattern
                if let date = f.date(from: String(trimmed.prefix(pattern.count - (pattern.contains("'") ? 2 : 0)))) {
                    // Date sans heure : rappel à 9 h.
                    if pattern == "yyyy-MM-dd" {
                        return Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: date)
                    }
                    return date
                }
            }
        }
        let text = [spoken, task].filter { !$0.isEmpty }.joined(separator: " ")
        guard !text.isEmpty, let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) else { return nil }
        let match = detector.firstMatch(in: text, options: [], range: NSRange(text.startIndex..., in: text))
        return match?.date
    }

    // MARK: - Formats (« Transformer en… »)

    static func format(_ format: NoteFormat, snapshot: MeetingSnapshot, customPrompt: String = "",
                       language: MeetingLanguage) async throws -> String {
        let transcript = snapshot.segments.map { "\($0.speaker) : \($0.text)" }.joined(separator: "\n")
        guard !transcript.isEmpty || !snapshot.summary.isEmpty else { throw ResumoError.nothingToSummarize }
        if await local() {
            return try await LocalSummarizer.format(format, snapshot: snapshot, transcript: transcript,
                                                    customPrompt: customPrompt, language: language)
        }
        if let reason = appleUnavailableReason { throw ResumoError.aiUnavailable(reason) }

        // Matériau : la transcription si elle tient, sinon résumé + points clés + notes condensées.
        var material = transcript
        if material.count > directLimit {
            let points = snapshot.keyPoints.map { "- \($0)" }.joined(separator: "\n")
            let condensed = try await condense(transcript, language: language)
            material = "Résumé : \(snapshot.summary)\nPoints clés :\n\(points)\nNotes détaillées :\n\(condensed)"
            if material.count > directLimit { material = String(material.prefix(directLimit)) }
        }

        let instruction = format == .custom ? customPrompt : format.instruction
        let session = LanguageModelSession(instructions: """
            Tu transformes un enregistrement vocal en document écrit.
            \(instruction)
            N'invente aucune information absente du texte. Rédige en \(language.promptName).
            Réponds uniquement avec le document, en Markdown simple.
            """)
        let prompt = "Titre : \(snapshot.title)\nParticipants : \(snapshot.attendees.isEmpty ? "non précisés" : snapshot.attendees)\n\n\(material)"
        return try await session.respond(to: prompt, options: GenerationOptions(temperature: 0.5)).content
    }

    /// Orthographe exacte des noms propres et termes du vocabulaire personnel.
    static var vocabularyHint: String {
        let words = AppSettings.vocabulary
        guard !words.isEmpty else { return "" }
        return "Orthographe exacte des noms propres et termes à utiliser (la transcription peut les avoir déformés) : \(words.joined(separator: ", "))."
    }

    // MARK: - Rédaction libre (« Combiner des notes », « Ta semaine »)

    /// Rédige un document à partir d'un matériau déjà préparé (résumés de plusieurs notes…).
    /// IA locale sur le Mac si elle est prête, sinon Apple Intelligence (matériau raccourci).
    static func compose(instruction: String, material: String, language: MeetingLanguage) async throws -> String {
        let text = material.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw ResumoError.nothingToSummarize }
        let system = """
            Tu rédiges un document à partir de plusieurs notes vocales et réunions de l'utilisateur.
            \(instruction)
            \(vocabularyHint)
            N'invente aucune information absente des notes. Ne mélange pas des sujets différents.
            Rédige en \(language.promptName). Réponds uniquement avec le document, en Markdown simple.
            """
        if await local() {
            return try await LocalLLM.chat(system: system, user: String(text.prefix(LocalLLM.directLimit)), temperature: 0.4)
        }
        if let reason = appleUnavailableReason { throw ResumoError.aiUnavailable(reason) }
        var material = text
        if material.count > directLimit { material = try await condense(material, language: language) }
        if material.count > directLimit { material = String(material.prefix(directLimit)) }
        let session = LanguageModelSession(instructions: system)
        return try await session.respond(to: material, options: GenerationOptions(temperature: 0.4)).content
    }

    /// Réponse courte (un mot, un nom, une phrase) : détection de projet, résumé en direct…
    static func quick(system: String, user: String, temperature: Double = 0.2) async throws -> String {
        if await local() {
            return try await LocalLLM.chat(system: system, user: String(user.prefix(LocalLLM.directLimit)), temperature: temperature)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let reason = appleUnavailableReason { throw ResumoError.aiUnavailable(reason) }
        let session = LanguageModelSession(instructions: system)
        return try await session.respond(to: String(user.prefix(directLimit)), options: GenerationOptions(temperature: temperature))
            .content.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Assistant

    /// Répond à une question à partir d'extraits de notes (déjà sélectionnés).
    static func answer(question: String, context: String, history: [(question: String, answer: String)],
                       language: MeetingLanguage) async throws -> String {
        if await local() {
            return try await LocalSummarizer.answer(question: question, context: context, history: history, language: language)
        }
        if let reason = appleUnavailableReason { throw ResumoError.aiUnavailable(reason) }
        let session = LanguageModelSession(instructions: """
            Tu es l'assistant de l'utilisateur pour ses notes vocales.
            Réponds uniquement à partir des notes fournies. Si la réponse n'y est pas, dis-le simplement.
            Cite le titre des notes utilisées entre guillemets. Sois concis et précis.
            Réponds en \(language.promptName).
            """)
        let previous = history.suffix(2).map { "Question : \($0.question)\nRéponse : \($0.answer.prefix(400))" }
            .joined(separator: "\n\n")
        let prompt = """
            Date du jour : \(dateContext(Date()))
            Notes disponibles :
            \(context)

            \(previous.isEmpty ? "" : "Échanges précédents :\n\(previous)\n")
            Question : \(question)
            """
        return try await session.respond(to: prompt, options: GenerationOptions(temperature: 0.3)).content
    }

    // MARK: - Autres usages

    /// E-mail de compte rendu prêt à envoyer, à partir du résumé et des tâches.
    static func followUpEmail(for snapshot: MeetingSnapshot, language: MeetingLanguage) async throws -> String {
        if await local() {
            return try await LocalSummarizer.followUpEmail(for: snapshot, language: language)
        }
        if let reason = appleUnavailableReason { throw ResumoError.aiUnavailable(reason) }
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
        guard appleUnavailableReason == nil, !text.isEmpty else { return text }
        let session = LanguageModelSession(instructions: """
            Corrige la ponctuation, les majuscules et supprime les hésitations et répétitions
            du texte dicté, sans changer le sens ni ajouter d'information.
            Garde la langue d'origine (\(language.promptName) en général).
            Réponds uniquement avec le texte corrigé.
            """)
        let response = try await session.respond(to: text, options: GenerationOptions(temperature: 0.1))
        return response.content.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Noms des intervenants

    @Generable
    struct SpeakerGuess {
        @Guide(description: "Étiquette exacte de l'intervenant, telle qu'elle apparaît dans la transcription (ex. Intervenant 2)")
        var label: String
        @Guide(description: "Prénom (ou prénom et nom) de cette personne s'il est clairement établi, sinon une chaîne vide")
        var name: String
    }

    @Generable
    struct SpeakerGuesses {
        @Guide(description: "Une entrée par étiquette de la liste demandée")
        var speakers: [SpeakerGuess]
    }

    /// Propose un nom pour chaque voix (« Intervenant 2 » → « Marc ») d'après la
    /// conversation et la liste des invités. Renvoie [étiquette: nom] (nom vide = inconnu).
    /// - candidates: les seuls noms autorisés (participants saisis), vide = noms libres.
    static func guessSpeakerNames(transcript: String, labels: [String], attendees: String,
                                  candidates: [String] = []) async throws -> [String: String] {
        if await local() {
            return try await LocalSummarizer.guessSpeakerNames(transcript: transcript, labels: labels,
                                                               attendees: attendees, candidates: candidates)
        }
        if let reason = appleUnavailableReason { throw ResumoError.aiUnavailable(reason) }
        let allowed = candidates.isEmpty ? "" : """
            Les seuls noms autorisés sont : \(candidates.joined(separator: ", ")). N'utilise aucun autre nom.
            """
        let session = LanguageModelSession(instructions: """
            Tu identifies les personnes qui parlent dans une transcription de réunion.
            Chaque réplique commence par l'étiquette de l'intervenant (ex. « Intervenant 2 : … »).
            Donne un nom à une étiquette seulement si c'est clairement établi : la personne se présente
            (« je suis Marc », « ici Julie »), ou quelqu'un s'adresse à elle par son prénom et c'est elle
            qui répond juste après, ou un seul invité prévu peut correspondre.
            Ne donne jamais le même nom à deux étiquettes. Dans le doute, laisse le nom vide. N'invente rien.
            \(allowed)
            """)
        let prompt = """
            Étiquettes à identifier : \(labels.joined(separator: ", "))
            Invités prévus : \(attendees.isEmpty ? "inconnus" : attendees)

            Transcription :
            \(transcript)
            """
        let response = try await session.respond(to: prompt, generating: SpeakerGuesses.self,
                                                 options: GenerationOptions(temperature: 0))
        var out: [String: String] = [:]
        for guess in response.content.speakers {
            out[guess.label.trimmingCharacters(in: .whitespacesAndNewlines)] = guess.name
        }
        return out
    }
}
