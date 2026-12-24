import Foundation
import Observation
import SwiftData
import WidgetKit

/// Écrans ouverts depuis plusieurs endroits (carte « Aujourd'hui », notification du vendredi…).
@MainActor
@Observable
final class AppRouter {
    static let shared = AppRouter()
    var showWeekReview = false
    var showCombine = false
    var showTemplates = false
    /// Note à ouvrir (Spotlight, notification « note prête »).
    var openNoteID: UUID?
}

/// Échange avec le grand widget « Tâches » : publication des tâches ouvertes
/// et application des tâches cochées depuis le widget.
@MainActor
enum WidgetSync {
    /// Applique les tâches cochées dans le widget, puis republie la liste.
    static func refresh(context: ModelContext) {
        let meetings = (try? context.fetch(FetchDescriptor<Meeting>(predicate: #Predicate { $0.deletedAt == nil }, sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))) ?? []
        let completed = Set(TaskWidgetStore.consumeCompleted())
        if !completed.isEmpty {
            for meeting in meetings where meeting.actionItems.contains(where: { completed.contains($0.id.uuidString) }) {
                meeting.actionItems = meeting.actionItems.map { item in
                    var i = item
                    if completed.contains(i.id.uuidString), !i.done {
                        i.done = true
                        RemindersService.shared.setCompleted(i.reminderID, done: true)
                    }
                    return i
                }
            }
            try? context.save()
        }
        publish(meetings)
    }

    /// Tâches ouvertes : en retard et datées d'abord, puis les plus récentes.
    static func publish(_ meetings: [Meeting]) {
        var tasks: [WidgetTask] = []
        for meeting in meetings.prefix(200) {
            for item in meeting.actionItems where !item.done {
                tasks.append(WidgetTask(id: item.id.uuidString, noteID: meeting.id.uuidString, task: item.task,
                                        owner: item.owner, due: item.due, dueDate: item.dueDate,
                                        noteTitle: meeting.title))
            }
        }
        let dated = tasks.filter { $0.dueDate != nil }.sorted { $0.dueDate! < $1.dueDate! }
        let undated = tasks.filter { $0.dueDate == nil }
        TaskWidgetStore.save(Array((dated + undated).prefix(20)))
        WidgetCenter.shared.reloadTimelines(ofKind: TaskWidgetStore.kind)
    }
}
