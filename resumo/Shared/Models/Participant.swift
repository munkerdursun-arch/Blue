import Foundation

/// Personne présente à une réunion, avec son rôle (« Marc — Directeur financier »).
struct Participant: Codable, Hashable, Identifiable, Sendable {
    var id: UUID = UUID()
    var name: String
    var role: String = ""

    /// « Marc (Directeur financier) » ou « Marc ».
    var description: String {
        let r = role.trimmingCharacters(in: .whitespacesAndNewlines)
        return r.isEmpty ? name : "\(name) (\(r))"
    }
}

extension Meeting {
    var participants: [Participant] {
        get { JSONCoding.decode(participantsJSON) ?? [] }
        set {
            let clean = newValue
                .map { Participant(id: $0.id, name: $0.name.trimmingCharacters(in: .whitespacesAndNewlines),
                                   role: $0.role.trimmingCharacters(in: .whitespacesAndNewlines)) }
                .filter { !$0.name.isEmpty }
            participantsJSON = JSONCoding.encode(clean)
            // Champ texte historique (recherche, site web) : « Marc (DG), Julie (RH) ».
            attendees = clean.map(\.description).joined(separator: ", ")
        }
    }

    /// Participants pour l'IA : avec leur rôle quand il est connu.
    var participantsDescription: String {
        let list = participants
        return list.isEmpty ? attendees : list.map(\.description).joined(separator: ", ")
    }

    /// Rôle connu d'une personne (par son nom), ou chaîne vide.
    func role(of name: String) -> String {
        participants.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.role ?? ""
    }
}
