import Foundation

/// Résumés et textes produits par l'IA locale (Ollama, sur le Mac).
/// Le modèle lit toute la réunion d'un coup (jusqu'à ~80 000 caractères, soit environ
/// une heure et quart de parole), ce qui lui permet de distinguer les sujets successifs.
enum LocalSummarizer {

    // MARK: - Résumé de réunion

    static func summarize(_ transcript: String, attendees: String, language: MeetingLanguage,
                          recordedAt: Date, folderNames: [String],
                          instructions: String = "") async throws -> Summarizer.SummaryResult {
        var material = transcript
        var isNotes = false
        if material.count > LocalLLM.directLimit {
            material = try await condense(material, language: language)
            isNotes = true
        }

        let action = JSONSchema.object([
            "task": JSONSchema.string, "owner": JSONSchema.string,
            "due": JSONSchema.string, "dueISO": JSONSchema.string,
        ])
        let schema = JSONSchema.object([
            "title": JSONSchema.string,
            "summary": JSONSchema.string,
            "keyPoints": JSONSchema.array(JSONSchema.string),
            "actionItems": JSONSchema.array(action),
            "category": JSONSchema.string,
            "tags": JSONSchema.array(JSONSchema.string),
            "folder": JSONSchema.string,
        ])

        let system = """
            Tu es un secrétaire de réunion expérimenté. Tu reçois \(isNotes ? "des notes détaillées tirées de" : "la transcription automatique de") \
            l'enregistrement d'une réunion, d'un appel, d'une présentation ou d'une note vocale.

            La transcription vient d'une reconnaissance vocale : elle contient des mots mal reconnus, des phrases \
            coupées, des répétitions et des hésitations. Reconstitue le sens réel grâce au contexte (par exemple un \
            nom de produit ou de personne déformé), mais n'invente jamais un fait, un chiffre ou une décision absents.

            Méthode :
            1. Repère les parties ou sujets successifs (par exemple la présentation d'un produit, puis celle d'un \
            autre, les questions, les décisions). Ne mélange jamais deux sujets ou deux produits différents.
            2. Quand les intervenants sont nommés, attribue les propos à la bonne personne. « Moi » désigne \
            l'utilisateur qui a enregistré.
            3. Écris en \(language.promptName), dans un style clair et professionnel, compréhensible par quelqu'un \
            qui n'a pas assisté à la réunion. Phrases complètes, pas de jargon inutile, pas de répétitions.

            Champs à produire :
            - title : titre précis de 3 à 8 mots, sans guillemets.
            - summary : une phrase d'introduction (objet de la réunion, qui y participe), puis un court paragraphe \
            par sujet abordé, qui commence par le nom du sujet suivi de deux-points. Sépare les paragraphes par une \
            ligne vide. De 80 à 300 mots selon la durée.
            - keyPoints : 3 à 10 points clés (décisions, chiffres, arguments importants), une phrase complète chacun.
            - actionItems : les tâches concrètes à faire après la réunion. task commence par un verbe ; owner est la \
            personne responsable si elle est nommée, sinon "" ; due est l'échéance telle qu'elle est dite, sinon "" ; \
            dueISO est l'échéance au format AAAA-MM-JJ ou AAAA-MM-JJTHH:MM calculée à partir de la date de \
            l'enregistrement, sinon "". Liste vide s'il n'y a aucune tâche.
            - category : un seul mot parmi Réunion, Appel, Note, Idée, Cours, Entretien, Journal.
            - tags : 2 à 5 mots-clés courts en minuscules.
            - folder : nom exact d'un dossier existant qui convient, sinon "".
            """ + (instructions.isEmpty ? "" : "\n\nConsignes de l'utilisateur pour ce résumé (prioritaires sur la longueur indiquée) :\n\(instructions)")
        let me = AppSettings.myName
        let user = """
            Date de l'enregistrement : \(Summarizer.dateContext(recordedAt))
            Participants prévus : \(attendees.isEmpty ? "non précisés" : attendees)
            \(me.isEmpty ? "" : "L'utilisateur (« Moi ») s'appelle \(me).\n")\
            Dossiers existants : \(folderNames.isEmpty ? "aucun" : folderNames.joined(separator: ", "))

            \(isNotes ? "Notes" : "Transcription") :
            \(material)
            """
        return try await LocalLLM.chat(Summarizer.SummaryResult.self, system: system, user: user,
                                       schema: schema, temperature: 0.2)
    }

    /// Très longues réunions : notes détaillées par grands morceaux, puis résumé des notes.
    private static func condense(_ text: String, language: MeetingLanguage) async throws -> String {
        var notes: [String] = []
        let parts = Summarizer.chunks(of: text, size: 60_000)
        for (index, part) in parts.enumerated() {
            let reply = try await LocalLLM.chat(system: """
                Tu prends des notes détaillées sur un extrait (partie \(index + 1) sur \(parts.count)) de la \
                transcription automatique d'une réunion. Corrige les mots manifestement mal reconnus d'après le \
                contexte. Garde l'ordre des sujets, qui dit quoi, les décisions, chiffres, noms, dates et tâches. \
                N'invente rien. Écris en \(language.promptName), en puces.
                """, user: part, temperature: 0.2)
            notes.append("Partie \(index + 1) :\n\(reply)")
        }
        return notes.joined(separator: "\n\n")
    }

    // MARK: - Noms des intervenants

    private struct Guesses: Decodable {
        struct Guess: Decodable { let label: String; let name: String }
        let speakers: [Guess]
    }

    static func guessSpeakerNames(transcript: String, labels: [String], attendees: String,
                                  candidates: [String]) async throws -> [String: String] {
        let schema = JSONSchema.object([
            "speakers": JSONSchema.array(JSONSchema.object(["label": JSONSchema.string, "name": JSONSchema.string])),
        ])
        let allowed = candidates.isEmpty
            ? "Utilise uniquement un prénom qui apparaît clairement dans la transcription."
            : "Les SEULS noms autorisés sont : \(candidates.joined(separator: ", ")). Aucun autre nom, même s'il apparaît dans la transcription (il peut s'agir d'une erreur de reconnaissance vocale)."
        let system = """
            Tu identifies qui parle dans la transcription automatique d'une réunion. Chaque réplique commence \
            par l'étiquette de la voix (ex. « Intervenant 2 : … »). Une voix a été reconnue par sa sonorité, \
            sans connaître le nom de la personne.

            Pour chaque étiquette demandée, donne le nom de la personne si les indices sont suffisants : elle se \
            présente, quelqu'un l'appelle par son prénom et c'est elle qui répond, son rôle correspond à ce \
            qu'elle dit (ex. la responsable financière parle du budget), ou elle est la seule personne restante.
            \(allowed)
            Ne donne jamais le même nom à deux étiquettes. Si tu hésites, mets "".
            """
        let user = """
            Étiquettes à identifier : \(labels.joined(separator: ", "))
            Participants (avec leur rôle) : \(attendees.isEmpty ? "inconnus" : attendees)

            Transcription :
            \(transcript)
            """
        let result = try await LocalLLM.chat(Guesses.self, system: system, user: user, schema: schema, temperature: 0)
        var out: [String: String] = [:]
        for guess in result.speakers {
            out[guess.label.trimmingCharacters(in: .whitespacesAndNewlines)] = guess.name
        }
        return out
    }

    // MARK: - Textes libres

    static func format(_ format: NoteFormat, snapshot: MeetingSnapshot, transcript: String,
                       customPrompt: String, language: MeetingLanguage) async throws -> String {
        var material = transcript
        if material.count > LocalLLM.directLimit {
            let points = snapshot.keyPoints.map { "- \($0)" }.joined(separator: "\n")
            material = "Résumé : \(snapshot.summary)\nPoints clés :\n\(points)\n\nDébut de la transcription :\n"
                + String(transcript.prefix(LocalLLM.directLimit - 4_000))
        }
        let instruction = format == .custom ? customPrompt : format.instruction
        return try await LocalLLM.chat(system: """
            Tu transformes l'enregistrement d'une réunion (transcription automatique, qui peut contenir des mots \
            mal reconnus) en document écrit clair et professionnel.
            \(instruction)
            N'invente aucune information absente du texte. Ne mélange pas des sujets différents.
            Rédige en \(language.promptName). Réponds uniquement avec le document, en Markdown simple.
            """, user: """
            Titre : \(snapshot.title)
            Participants : \(snapshot.attendees.isEmpty ? "non précisés" : snapshot.attendees)

            \(material)
            """, temperature: 0.4)
    }

    static func answer(question: String, context: String, history: [(question: String, answer: String)],
                       language: MeetingLanguage) async throws -> String {
        let previous = history.suffix(3).map { "Question : \($0.question)\nRéponse : \($0.answer.prefix(800))" }
            .joined(separator: "\n\n")
        return try await LocalLLM.chat(system: """
            Tu es l'assistant de l'utilisateur pour ses notes vocales.
            Réponds uniquement à partir des notes fournies. Si la réponse n'y est pas, dis-le simplement.
            Cite le titre des notes utilisées entre guillemets. Sois concis et précis.
            Réponds en \(language.promptName).
            """, user: """
            Date du jour : \(Summarizer.dateContext(Date()))
            Notes disponibles :
            \(context)

            \(previous.isEmpty ? "" : "Échanges précédents :\n\(previous)\n")
            Question : \(question)
            """, temperature: 0.3)
    }

    static func followUpEmail(for snapshot: MeetingSnapshot, language: MeetingLanguage) async throws -> String {
        let tasks = snapshot.actionItems.map { "- \($0.task)\($0.owner.isEmpty ? "" : " (\($0.owner))")" }.joined(separator: "\n")
        let points = snapshot.keyPoints.map { "- \($0)" }.joined(separator: "\n")
        return try await LocalLLM.chat(system: """
            Rédige un e-mail de compte rendu professionnel, clair et court, en \(language.promptName).
            Structure : objet, salutation, résumé, décisions, prochaines étapes, formule de politesse.
            N'invente aucune information.
            """, user: """
            Réunion : \(snapshot.title)
            Participants : \(snapshot.attendees.isEmpty ? "non précisés" : snapshot.attendees)
            Résumé : \(snapshot.summary)
            Points clés :
            \(points)
            Tâches :
            \(tasks)
            """, temperature: 0.4)
    }
}
