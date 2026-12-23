import AppIntents
import Foundation
import WidgetKit

/// Tâches affichées par le grand widget « Tâches ».
/// L'appli publie la liste dans les réglages partagés (App Group) ; le widget la lit.
/// Cocher une tâche dans le widget la retire tout de suite de la liste et la met en file :
/// l'appli l'applique à la note (et à iCloud) dès qu'elle redevient active.
/// Ce fichier est compilé dans l'appli ET dans l'extension de widgets.
struct WidgetTask: Codable, Hashable, Identifiable, Sendable {
    var id: String          // identifiant de l'ActionItem
    var noteID: String
    var task: String
    var owner: String
    var due: String
    var dueDate: Date?
    var noteTitle: String

    var isOverdue: Bool { (dueDate ?? .distantFuture) < Calendar.current.startOfDay(for: Date()) }
}

enum TaskWidgetStore {
    static let kind = "resumo.widget.tasks"
    private static let tasksKey = "resumo.widgetTasks"
    private static let completedKey = "resumo.widgetCompleted"

    private static var defaults: UserDefaults {
        let group = Bundle.main.object(forInfoDictionaryKey: "AppGroupID") as? String ?? ""
        guard !group.isEmpty, let shared = UserDefaults(suiteName: group) else { return .standard }
        return shared
    }

    static func load() -> [WidgetTask] {
        guard let data = defaults.data(forKey: tasksKey) else { return [] }
        return (try? JSONDecoder().decode([WidgetTask].self, from: data)) ?? []
    }

    static func save(_ tasks: [WidgetTask]) {
        // Une tâche cochée dans le widget, pas encore appliquée par l'appli, reste masquée.
        let pending = Set(completedIDs())
        let visible = tasks.filter { !pending.contains($0.id) }
        defaults.set(try? JSONEncoder().encode(visible), forKey: tasksKey)
    }

    static func completedIDs() -> [String] { defaults.stringArray(forKey: completedKey) ?? [] }

    /// Appelé par le widget quand on coche une tâche.
    static func markDone(_ id: String) {
        defaults.set(Array(Set(completedIDs() + [id])), forKey: completedKey)
        if let data = try? JSONEncoder().encode(load().filter { $0.id != id }) {
            defaults.set(data, forKey: tasksKey)
        }
    }

    /// Récupère (et efface) les tâches cochées dans le widget.
    static func consumeCompleted() -> [String] {
        let ids = completedIDs()
        defaults.removeObject(forKey: completedKey)
        return ids
    }
}

/// Bouton « cocher » du widget.
struct CompleteWidgetTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Cocher une tâche"
    static let isDiscoverable = false

    @Parameter(title: "Tâche") var taskID: String

    init() {}
    init(taskID: String) { self.taskID = taskID }

    func perform() async throws -> some IntentResult {
        TaskWidgetStore.markDone(taskID)
        WidgetCenter.shared.reloadTimelines(ofKind: TaskWidgetStore.kind)
        return .result()
    }
}
