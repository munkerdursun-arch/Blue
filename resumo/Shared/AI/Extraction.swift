import Foundation

/// Extractions faites par l'IA (Apple ou Ollama) après le résumé : décisions, chapitres,
/// fiches de révision, comparaison entre deux réunions d'une série.
enum Extraction {
    /// Lignes d'une réponse en liste (« - … », « 1. … »), sans les puces.
    static func lines(_ text: String) -> [String] {
        text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .map { $0.replacingOccurrences(of: #"^(?:[-•*]|\d+[.)])\s*"#, with: "", options: .regularExpression) }
            .filter { !$0.isEmpty && $0.uppercased() != "AUCUNE" && $0.uppercased() != "AUCUN" }
    }

    // MARK: Registre des décisions (#7)

    static func decisions(for meeting: Meeting) async throws -> [String] {
        let answer = try await Summarizer.quick(
            system: """
                Tu lis la transcription d'une réunion et tu listes uniquement les DÉCISIONS prises \
                (ce qui a été validé, choisi, tranché, refusé). Pas les tâches, pas les sujets discutés sans conclusion. \
                Une décision par ligne, phrase courte commençant par le sujet. Écris « AUCUNE » s'il n'y en a pas. \
                Rédige en \(AppSettings.summaryLanguage.promptName).
                """,
            user: meeting.transcriptForAI)
        return Array(lines(answer).prefix(10))
    }

    // MARK: Chapitres (bonus)

    /// Découpe la note en 3 à 8 chapitres titrés, placés sur l'audio.
    static func chapters(for meeting: Meeting) async throws -> [Chapter] {
        let segments = meeting.segments
        guard segments.count >= 6, meeting.duration >= 240 else { return [] }
        // Repères de temps pour l'IA : une ligne par segment, avec son horodatage.
        let timeline = segments.map { "[\(Int($0.start))] \($0.text)" }.joined(separator: "\n")
        let answer = try await Summarizer.quick(
            system: """
                Découpe cette transcription en 3 à 8 chapitres thématiques, dans l'ordre. \
                Pour chaque chapitre, écris une ligne au format exact : SECONDES | Titre court (3 à 6 mots). \
                SECONDES est le nombre entre crochets de la ligne où le chapitre commence. \
                Rédige les titres en \(AppSettings.summaryLanguage.promptName). Rien d'autre.
                """,
            user: timeline)
        var out: [Chapter] = []
        for line in lines(answer) {
            let parts = line.split(separator: "|", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, let seconds = Double(parts[0].trimmingCharacters(in: CharacterSet(charactersIn: "[]"))),
                  !parts[1].isEmpty else { continue }
            out.append(Chapter(title: parts[1], start: max(0, min(seconds, meeting.duration))))
        }
        return out.sorted { $0.start < $1.start }
    }

    // MARK: Fiches de révision (#14)

    static func flashcards(for meeting: Meeting) async throws -> [Flashcard] {
        let answer = try await Summarizer.quick(
            system: """
                Tu prépares des fiches de révision à partir de ce cours ou de cette note. \
                Écris 6 à 12 fiches, chacune sur deux lignes : « Q: question » puis « R: réponse courte ». \
                Uniquement ce qui est dit dans le texte. Rédige en \(AppSettings.summaryLanguage.promptName).
                """,
            user: meeting.transcriptForAI, temperature: 0.3)
        var cards: [Flashcard] = []
        var question: String?
        for raw in answer.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if let q = strip(line, prefixes: ["Q:", "Q :", "Question :", "Soru:"]) { question = q }
            else if let r = strip(line, prefixes: ["R:", "R :", "A:", "Réponse :", "Cevap:"]), let q = question {
                cards.append(Flashcard(question: q, answer: r))
                question = nil
            }
        }
        return cards
    }

    private static func strip(_ line: String, prefixes: [String]) -> String? {
        for p in prefixes where line.lowercased().hasPrefix(p.lowercased()) {
            let rest = line.dropFirst(p.count).trimmingCharacters(in: .whitespaces)
            return rest.isEmpty ? nil : rest
        }
        return nil
    }

    // MARK: Ce qui a changé depuis la dernière réunion de la série (bonus)

    static func changes(from previous: Meeting, to current: Meeting) async throws -> String {
        func digest(_ m: Meeting) -> String {
            var parts = ["Date : \(m.createdAt.formatted(date: .abbreviated, time: .omitted))", "Résumé : \(m.summary)"]
            if !m.decisions.isEmpty { parts.append("Décisions : " + m.decisions.joined(separator: " ; ")) }
            if !m.actionItems.isEmpty {
                parts.append("Tâches : " + m.actionItems.map { "\($0.task)\($0.done ? " (faite)" : "")" }.joined(separator: " ; "))
            }
            return parts.joined(separator: "\n")
        }
        return try await Summarizer.compose(
            instruction: """
                Compare la réunion précédente et la nouvelle réunion d'une même série. \
                Trois courtes sections : « Nouveau », « Avancé ou réglé », « Toujours en suspens ». \
                Deux à quatre puces par section, uniquement à partir des notes.
                """,
            material: "RÉUNION PRÉCÉDENTE\n\(digest(previous))\n\nNOUVELLE RÉUNION\n\(digest(current))",
            language: AppSettings.summaryLanguage)
    }
}
