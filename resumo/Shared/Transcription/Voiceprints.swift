import Foundation

/// Empreintes vocales mémorisées : quand tu renommes un intervenant (« Intervenant 2 » → « Mélissa »),
/// sa voix est retenue ; aux réunions suivantes, elle est reconnue automatiquement.
/// Les empreintes sont des vecteurs calculés sur l'appareil (modèle de FluidAudio) ; elles restent
/// partagées entre tes appareils par iCloud ; une voix apprise ici reste prioritaire, car le micro du Mac
/// et celui de l'iPhone ne donnent pas exactement la même empreinte.
enum VoiceprintStore {
    struct Entry: Codable {
        var embedding: [Float]
        /// Nombre de réunions qui ont servi à l'apprendre.
        var samples: Int
        var updatedAt: Date
    }

    private static let key = "voiceprints"
    /// Similarité cosinus minimale pour reconnaître une voix (estimation prudente : mieux vaut
    /// laisser « Intervenant 2 » que de se tromper de personne).
    static let threshold: Float = 0.72

    static func all() -> [String: Entry] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [:] }
        return (try? JSONDecoder().decode([String: Entry].self, from: data)) ?? [:]
    }

    private static func save(_ entries: [String: Entry], sync: Bool = true) {
        UserDefaults.standard.set(try? JSONEncoder().encode(entries), forKey: key)
        if sync { Task { @MainActor in CloudSettingsSync.push() } }
    }

    /// Données à partager par iCloud avec les autres appareils.
    static func exportData() -> Data? { UserDefaults.standard.data(forKey: key) }

    /// Ajoute les voix apprises sur un autre appareil. Une voix déjà connue ici n'est pas
    /// remplacée : le micro de chaque appareil donne une empreinte un peu différente.
    static func merge(_ data: Data) {
        guard let remote = try? JSONDecoder().decode([String: Entry].self, from: data) else { return }
        var entries = all()
        var changed = false
        for (name, entry) in remote where entries[name] == nil {
            entries[name] = entry
            changed = true
        }
        if changed { save(entries, sync: false) }
    }

    /// Mémorise (ou affine) la voix d'une personne.
    static func learn(name: String, embedding: [Float]) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !clean.hasPrefix("Intervenant"), !embedding.isEmpty else { return }
        var entries = all()
        if var entry = entries[clean], entry.embedding.count == embedding.count {
            // Moyenne pondérée : les premières réunions comptent autant que les suivantes.
            let n = Float(min(entry.samples, 9))
            entry.embedding = zip(entry.embedding, embedding).map { ($0 * n + $1) / (n + 1) }
            entry.samples += 1
            entry.updatedAt = Date()
            entries[clean] = entry
        } else {
            entries[clean] = Entry(embedding: embedding, samples: 1, updatedAt: Date())
        }
        save(entries)
    }

    static func forget(_ name: String) {
        var entries = all()
        entries.removeValue(forKey: name)
        save(entries)
    }

    /// Personne la plus proche d'une empreinte, si elle dépasse le seuil.
    static func match(_ embedding: [Float], excluding: Set<String> = []) -> (name: String, score: Float)? {
        var best: (String, Float)?
        for (name, entry) in all() where !excluding.contains(name) {
            let score = cosine(entry.embedding, embedding)
            if score >= threshold, score > (best?.1 ?? -1) { best = (name, score) }
        }
        return best
    }

    static func cosine(_ a: [Float], _ b: [Float]) -> Float {
        guard a.count == b.count, !a.isEmpty else { return -1 }
        var dot: Float = 0, na: Float = 0, nb: Float = 0
        for i in a.indices {
            dot += a[i] * b[i]
            na += a[i] * a[i]
            nb += b[i] * b[i]
        }
        guard na > 0, nb > 0 else { return -1 }
        return dot / (na.squareRoot() * nb.squareRoot())
    }

    static func average(_ a: [Float], _ b: [Float]) -> [Float] {
        guard a.count == b.count else { return a.isEmpty ? b : a }
        return zip(a, b).map { ($0 + $1) / 2 }
    }
}
