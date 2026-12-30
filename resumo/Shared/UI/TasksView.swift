import SwiftData
import SwiftUI

/// Toutes les tâches de toutes les notes, groupées par échéance.
struct TasksView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Meeting> { $0.deletedAt == nil }, sort: \Meeting.createdAt, order: .reverse) private var notes: [Meeting]
    @State private var showDone = false
    @AppStorage("tasksAsBoard") private var asBoard = false
    @State private var editing: TaskRef?

    /// Une tâche et la note qui la contient.
    struct TaskRef: Identifiable {
        let item: ActionItem
        let note: Meeting
        var id: UUID { item.id }
    }

    enum Bucket: String, CaseIterable {
        case overdue = "En retard", today = "Aujourd'hui", upcoming = "À venir", undated = "Sans date", done = "Terminées"
        var color: Color {
            switch self {
            case .overdue: return .red
            case .today: return .orange
            case .upcoming: return Theme.accent
            case .undated: return .secondary
            case .done: return .green
            }
        }
    }

    struct BucketSection: Identifiable {
        let bucket: Bucket
        let refs: [TaskRef]
        var id: Bucket { bucket }
    }

    private var grouped: [BucketSection] {
        let refs = notes.flatMap { note in note.actionItems.map { TaskRef(item: $0, note: note) } }
        let calendar = Calendar.current
        let now = Date()
        var buckets: [Bucket: [TaskRef]] = [:]
        for ref in refs {
            let group: Bucket
            if ref.item.done { group = .done }
            else if let due = ref.item.dueDate {
                if calendar.isDateInToday(due) { group = .today }
                else { group = due < now ? .overdue : .upcoming }
            } else { group = .undated }
            buckets[group, default: []].append(ref)
        }
        return Bucket.allCases.compactMap { group -> BucketSection? in
            guard var list = buckets[group], !list.isEmpty else { return nil }
            if group == .done && !showDone { return nil }
            list.sort { ($0.item.dueDate ?? $0.note.createdAt) < ($1.item.dueDate ?? $1.note.createdAt) }
            return BucketSection(bucket: group, refs: list)
        }
    }

    var body: some View {
        let groups = grouped
        let openCount = notes.reduce(0) { $0 + $1.openTaskCount }
        Group {
        if asBoard {
            TaskBoardView(notes: notes) { editing = $0 }
        } else {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                summaryCard(open: openCount)
                if groups.isEmpty {
                    ContentUnavailableView("Aucune tâche", systemImage: "checklist",
                                           description: Text("Les tâches détectées dans tes enregistrements apparaîtront ici, avec leur échéance."))
                        .padding(.top, 40)
                }
                ForEach(groups) { section in
                    let group = section.bucket, refs = section.refs
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(group.rawValue).font(.headline).foregroundStyle(group.color)
                            Text("\(refs.count)").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                        }
                        VStack(spacing: 0) {
                            ForEach(refs) { ref in
                                TaskRow(item: ref.item, noteTitle: ref.note.title,
                                        onToggle: { toggle(ref) }, onTap: { editing = ref })
                                    .padding(.vertical, 8)
                                    .contextMenu { menu(for: ref) }
                                if CommitmentLoop.needsNudge(ref.item) { NudgeButtons(item: ref.item, note: ref.note) }
                                if ref.id != refs.last?.id { Divider() }
                            }
                        }
                        .card(padding: 12)
                    }
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 120)
        }
        }
        }
        .themedBackground()
        .navigationTitle("Tâches")
        .task {
            // Tâches cochées dans l'app Rappels : reportées ici.
            if RemindersService.shared.pullCompletion(from: notes) > 0 { try? context.save() }
        }
        .toolbar {
            ToolbarItem {
                Picker("Affichage", selection: $asBoard) {
                    Label("Liste", systemImage: "list.bullet").tag(false)
                    Label("Tableau", systemImage: "rectangle.split.3x1").tag(true)
                }
                .pickerStyle(.segmented)
                .accessibilityLabel("Affichage des tâches")
            }
            ToolbarItem {
                Toggle(isOn: $showDone.animation()) { Label("Afficher les terminées", systemImage: "checkmark.circle") }
            }
        }
        .sheet(item: $editing) { ref in TaskEditor(meeting: ref.note, item: ref.item) }
        .navigationDestination(for: Meeting.self) { NoteDetailView(meeting: $0) }
    }

    private func summaryCard(open: Int) -> some View {
        let today = notes.flatMap(\.actionItems).filter { !$0.done && ($0.dueDate.map { Calendar.current.isDateInToday($0) || $0 < Date() } ?? false) }.count
        let withReminder = notes.flatMap(\.actionItems).filter { !$0.done && $0.hasReminder }.count
        return HStack(spacing: 12) {
            stat("\(open)", "à faire", "circle", Theme.accent)
            stat("\(today)", "pour aujourd'hui", "sun.max.fill", .orange)
            stat("\(withReminder)", "rappels", "bell.fill", .pink)
        }
        .padding(.top, 4)
    }

    private func stat(_ value: String, _ label: String, _ symbol: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            IconBadge(symbol: symbol, color: color, size: 30)
            Text(value).font(.title2.weight(.bold))
            Text(label).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 12)
    }

    @ViewBuilder private func menu(for ref: TaskRef) -> some View {
        NavigationLink(value: ref.note) { Label("Ouvrir la note", systemImage: "doc.text") }
        if ref.item.dueDate != nil && !ref.item.hasReminder && !ref.item.done {
            Button { Task { await addReminder(ref) } } label: { Label("Ajouter aux Rappels", systemImage: "bell.badge") }
        }
        Button { editing = ref } label: { Label("Modifier", systemImage: "pencil") }
    }

    private func toggle(_ ref: TaskRef) {
        var items = ref.note.actionItems
        guard let i = items.firstIndex(where: { $0.id == ref.item.id }) else { return }
        items[i].done.toggle()
        RemindersService.shared.setCompleted(items[i].reminderID, done: items[i].done)
        ref.note.actionItems = items
        try? context.save()
    }

    private func addReminder(_ ref: TaskRef) async {
        var items = ref.note.actionItems
        guard let i = items.firstIndex(where: { $0.id == ref.item.id }) else { return }
        if let id = try? await RemindersService.shared.add(items[i], noteTitle: ref.note.title) {
            items[i].reminderID = id
            ref.note.actionItems = items
            try? context.save()
        }
    }
}
