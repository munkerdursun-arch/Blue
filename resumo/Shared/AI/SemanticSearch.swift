import Foundation
import NaturalLanguage

/// Recherche par le sens (« le prix » retrouve « le tarif ») : plongements de phrases d'Apple
/// (NaturalLanguage, sur l'appareil, sans Internet). Si la langue n'a pas de modèle sur l'appareil,
/// la recherche par mots-clés reste seule active.
enum SemanticSearch {
    // Caches partagés, protégés par un verrou (appelé depuis l'Assistant hors du thread principal).
    private static let lock = NSLock()
    nonisolated(unsafe) private static var embeddings: [NLLanguage: NLEmbedding] = [:]
    nonisolated(unsafe) private static var missing: Set<NLLanguage> = []
    /// Vecteurs déjà calculés pour les passages (clé : texte).
    nonisolated(unsafe) private static var cache: [String: [Double]] = [:]

    static func embedding(for language: NLLanguage) -> NLEmbedding? {
        lock.lock(); defer { lock.unlock() }
        if let e = embeddings[language] { return e }
        if missing.contains(language) { return nil }
        guard let e = NLEmbedding.sentenceEmbedding(for: language) else { missing.insert(language); return nil }
        embeddings[language] = e
        return e
    }

    static func language(of text: String) -> NLLanguage {
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = [.french, .english, .turkish]
        recognizer.processString(text)
        return recognizer.dominantLanguage ?? .french
    }

    static func vector(_ text: String, language: NLLanguage) -> [Double]? {
        let key = language.rawValue + "|" + text
        lock.lock()
        let cached = cache[key]
        lock.unlock()
        if let cached { return cached }
        guard let v = embedding(for: language)?.vector(for: text) else { return nil }
        lock.lock()
        if cache.count > 5000 { cache.removeAll() }
        cache[key] = v
        lock.unlock()
        return v
    }

    /// Similarité (0–1 environ) entre deux textes, nil si aucun modèle n'est disponible.
    static func similarity(_ a: String, _ b: String) -> Double? {
        let lang = language(of: a)
        guard let va = vector(a, language: lang), let vb = vector(b, language: lang) else { return nil }
        return cosine(va, vb)
    }

    static func cosine(_ a: [Double], _ b: [Double]) -> Double {
        guard a.count == b.count, !a.isEmpty else { return 0 }
        var dot = 0.0, na = 0.0, nb = 0.0
        for i in a.indices { dot += a[i] * b[i]; na += a[i] * a[i]; nb += b[i] * b[i] }
        return na > 0 && nb > 0 ? dot / (na.squareRoot() * nb.squareRoot()) : 0
    }

    /// Passages d'une note comparés à la question : titre, résumé, points clés et phrases de la transcription.
    static func passages(of note: Meeting) -> [String] {
        var out = [note.title, note.summary] + note.keyPoints + note.actionItems.map(\.task)
        // Transcription regroupée par blocs de ~3 phrases pour garder du contexte.
        var block = ""
        for segment in note.segments {
            block += segment.text + " "
            if block.count > 280 { out.append(block); block = "" }
        }
        if !block.isEmpty { out.append(block) }
        return out.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    /// Notes classées par proximité de sens avec la requête (meilleur score de leurs passages).
    static func rank(_ notes: [Meeting], query: String, limit: Int = 20, threshold: Double = 0.55) -> [(note: Meeting, score: Double)] {
        let lang = language(of: query)
        guard let q = vector(query, language: lang) else { return [] }
        var scored: [(Meeting, Double)] = []
        for note in notes where !note.isLocked {
            var best = 0.0
            for passage in passages(of: note) {
                guard let v = vector(String(passage.prefix(600)), language: lang) else { continue }
                best = max(best, cosine(q, v))
            }
            if best >= threshold { scored.append((note, best)) }
        }
        return scored.sorted { $0.1 > $1.1 }.prefix(limit).map { ($0.0, $0.1) }
    }
}
