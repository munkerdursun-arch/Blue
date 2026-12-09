import Foundation

/// Collections « intelligentes » : remplies automatiquement, comme « Réunions » dans Voicely.
enum SmartCollection: Hashable, Identifiable {
    case all
    case favorites
    case category(NoteCategory)
    case withOpenTasks
    case unfiled

    var id: String {
        switch self {
        case .all: return "all"
        case .favorites: return "favorites"
        case .category(let c): return "category-\(c.rawValue)"
        case .withOpenTasks: return "tasks"
        case .unfiled: return "unfiled"
        }
    }

    var title: String {
        switch self {
        case .all: return "Toutes les notes"
        case .favorites: return "Favoris"
        case .category(let c): return c.pluralLabel
        case .withOpenTasks: return "Avec tâches à faire"
        case .unfiled: return "Sans dossier"
        }
    }

    var symbol: String {
        switch self {
        case .all: return "tray.full.fill"
        case .favorites: return "star.fill"
        case .category(let c): return c.symbol
        case .withOpenTasks: return "checklist"
        case .unfiled: return "tray.fill"
        }
    }

    var colorName: String {
        switch self {
        case .all: return "indigo"
        case .favorites: return "yellow"
        case .category(let c): return c.colorName
        case .withOpenTasks: return "green"
        case .unfiled: return "gray"
        }
    }

    func contains(_ m: Meeting) -> Bool {
        switch self {
        case .all: return true
        case .favorites: return m.isFavorite
        case .category(let c): return m.category == c
        case .withOpenTasks: return m.openTaskCount > 0
        case .unfiled: return m.folderID.isEmpty
        }
    }
}

/// Destinations de navigation de la bibliothèque.
enum LibraryRoute: Hashable {
    case smart(SmartCollection)
    case folder(UUID)
    case tag(String)
}

enum NoteSort: String, CaseIterable, Identifiable {
    case newest, oldest, longest, title
    var id: String { rawValue }
    var label: String {
        switch self {
        case .newest: return "Plus récentes"
        case .oldest: return "Plus anciennes"
        case .longest: return "Plus longues"
        case .title: return "Titre (A → Z)"
        }
    }

    func sort(_ notes: [Meeting]) -> [Meeting] {
        switch self {
        case .newest: return notes.sorted { $0.createdAt > $1.createdAt }
        case .oldest: return notes.sorted { $0.createdAt < $1.createdAt }
        case .longest: return notes.sorted { $0.duration > $1.duration }
        case .title: return notes.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        }
    }
}

enum TagStats {
    /// Tags classés par nombre d'utilisations.
    static func top(_ notes: [Meeting], limit: Int = 20) -> [(tag: String, count: Int)] {
        var counts: [String: Int] = [:]
        for note in notes { for tag in note.tags { counts[tag, default: 0] += 1 } }
        return counts.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
            .prefix(limit).map { (tag: $0.key, count: $0.value) }
    }
}
