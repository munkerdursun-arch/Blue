import SwiftData
import SwiftUI

// Écrans d'organisation ajoutés au lot 5.

// MARK: - Tableau des tâches (#21)

/// Trois colonnes « À faire / En cours / Fait », avec glisser-déposer.
/// Une tâche déplacée dans « Fait » coche aussi son rappel (app Rappels).
struct TaskBoardView: View {
    let notes: [Meeting]
    let onEdit: (TasksView.TaskRef) -> Void
    @Environment(\.modelContext) private var context

    enum Column: String, CaseIterable, Identifiable {
        case todo = "À faire", doing = "En cours", done = "Fait"
        var id: String { rawValue }
        var color: Color { self == .todo ? Theme.accent : self == .doing ? .orange : .green }
        var symbol: String { self == .todo ? "circle" : self == .doing ? "circle.lefthalf.filled" : "checkmark.circle.fill" }
    }

    private func column(of item: ActionItem) -> Column {
        item.done ? .done : (item.inProgress ? .doing : .todo)
    }

    private var refs: [TasksView.TaskRef] {
        let monthAgo = Date().addingTimeInterval(-30 * 86_400)
        return notes.flatMap { note in note.actionItems.map { TasksView.TaskRef(item: $0, note: note) } }
            // Les tâches faites il y a longtemps encombreraient la colonne « Fait ».
            .filter { !$0.item.done || $0.note.createdAt > monthAgo }
    }

    var body: some View {
        let all = refs
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 14) {
                ForEach(Column.allCases) { col in
                    let items = all.filter { column(of: $0.item) == col }
                        .sorted { ($0.item.dueDate ?? .distantFuture) < ($1.item.dueDate ?? .distantFuture) }
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Label(col.rawValue, systemImage: col.symbol).font(.headline).foregroundStyle(col.color)
                            Spacer()
                            Text("\(items.count)").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                        }
                        ScrollView {
                            LazyVStack(spacing: 8) {
                                ForEach(items) { ref in
                                    card(ref, col)
                                        .draggable(ref.item.id.uuidString)
                                        .onTapGesture { onEdit(ref) }
                                        .contextMenu {
                                            ForEach(Column.allCases.filter { $0 != col }) { target in
                                                Button { move(ref.item.id, to: target) } label: {
                                                    Label("Déplacer vers « \(target.rawValue) »", systemImage: target.symbol)
                                                }
                                            }
                                            NavigationLink(value: ref.note) { Label("Ouvrir la note", systemImage: "doc.text") }
                                        }
                                }
                                if items.isEmpty {
                                    Text("Glisse une tâche ici").font(.caption).foregroundStyle(.tertiary)
                                        .frame(maxWidth: .infinity, minHeight: 60)
                                }
                            }
                        }
                    }
                    .padding(12)
                    .frame(width: 290)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .background(col.color.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
                    .dropDestination(for: String.self) { ids, _ in
                        for id in ids { if let uuid = UUID(uuidString: id) { move(uuid, to: col) } }
                        return !ids.isEmpty
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("Colonne \(col.rawValue), \(items.count) tâches")
                }
            }
            .padding()
        }
    }

    private func card(_ ref: TasksView.TaskRef, _ col: Column) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(ref.item.task).font(.callout).strikethrough(col == .done).multilineTextAlignment(.leading)
            HStack(spacing: 6) {
                if !ref.item.owner.isEmpty { Text(ref.item.owner).font(.caption.weight(.medium)) }
                if let due = ref.item.dueDate {
                    Text(due.formatted(date: .abbreviated, time: .omitted)).font(.caption)
                        .foregroundStyle(due < Date() && col != .done ? .red : .secondary)
                }
                if ref.item.hasReminder { Image(systemName: "bell.fill").font(.caption2).foregroundStyle(.pink) }
            }
            Text(ref.note.title).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.background, in: RoundedRectangle(cornerRadius: 12))
        .shadow(color: .black.opacity(0.06), radius: 3, y: 1)
    }

    private func move(_ id: UUID, to col: Column) {
        for note in notes {
            var items = note.actionItems
            guard let i = items.firstIndex(where: { $0.id == id }) else { continue }
            let wasDone = items[i].done
            items[i].done = col == .done
            items[i].inProgress = col == .doing
            if wasDone != items[i].done { RemindersService.shared.setCompleted(items[i].reminderID, done: items[i].done) }
            note.actionItems = items
            try? context.save()
            return
        }
    }
}

// MARK: - Registre des décisions (#7)

struct DecisionsView: View {
    @Query(filter: #Predicate<Meeting> { $0.deletedAt == nil }, sort: \Meeting.createdAt, order: .reverse) private var notes: [Meeting]
    @State private var query = ""
    @State private var project = ""

    var body: some View {
        let withDecisions = notes.filter { !$0.decisions.isEmpty && AppLock.shared.isReadable($0) }
        let projects = Array(Set(withDecisions.map(\.project).filter { !$0.isEmpty })).sorted()
        let shown = withDecisions.filter { note in
            (project.isEmpty || note.project == project) &&
            (query.isEmpty || note.decisions.contains { $0.localizedCaseInsensitiveContains(query) } || note.title.localizedCaseInsensitiveContains(query))
        }
        List {
            if withDecisions.isEmpty {
                ContentUnavailableView("Aucune décision pour l'instant", systemImage: "checkmark.seal",
                                       description: Text("Les décisions prises en réunion sont relevées automatiquement après chaque résumé."))
            }
            if !projects.isEmpty {
                Picker("Projet", selection: $project) {
                    Text("Tous les projets").tag("")
                    ForEach(projects, id: \.self) { Text($0).tag($0) }
                }
            }
            ForEach(shown) { note in
                Section {
                    ForEach(note.decisions.filter { query.isEmpty || $0.localizedCaseInsensitiveContains(query) || note.title.localizedCaseInsensitiveContains(query) }, id: \.self) { d in
                        Label { Text(d).textSelection(.enabled) } icon: { Image(systemName: "checkmark.seal.fill").foregroundStyle(.green) }
                    }
                } header: {
                    NavigationLink(value: note) {
                        HStack {
                            Text(note.title).lineLimit(1)
                            Spacer()
                            Text(note.createdAt.formatted(date: .abbreviated, time: .omitted)).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .searchable(text: $query, prompt: "Chercher une décision")
        .navigationTitle("Décisions")
        .navigationDestination(for: Meeting.self) { NoteDetailView(meeting: $0) }
        .toolbar {
            if !shown.isEmpty {
                ToolbarItem {
                    ShareLink(item: export(shown)) { Label("Exporter", systemImage: "square.and.arrow.up") }
                }
            }
        }
    }

    private func export(_ notes: [Meeting]) -> String {
        var out = "# Registre des décisions\n\n"
        for note in notes {
            out += "## \(note.title) — \(note.createdAt.formatted(date: .abbreviated, time: .omitted))\n"
            out += note.decisions.map { "- \(Redactor.forSharing($0))" }.joined(separator: "\n") + "\n\n"
        }
        return out
    }
}

// MARK: - Archives (#25)

struct ArchivesView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Meeting> { $0.deletedAt == nil && $0.isArchived == true }, sort: \Meeting.createdAt, order: .reverse)
    private var archived: [Meeting]
    @AppStorage(SettingsKey.autoArchiveMonths) private var autoArchiveMonths = 0

    var body: some View {
        List {
            Section {
                Picker("Archiver automatiquement", selection: $autoArchiveMonths) {
                    Text("Jamais").tag(0)
                    Text("Après 3 mois").tag(3)
                    Text("Après 6 mois").tag(6)
                    Text("Après 1 an").tag(12)
                }
            } footer: {
                Text("Les notes anciennes quittent la bibliothèque mais restent ici, cherchables et intactes. Les favoris et les notes avec des tâches ouvertes ne sont jamais archivés.")
            }
            if archived.isEmpty {
                ContentUnavailableView("Aucune note archivée", systemImage: "archivebox")
            }
            ForEach(archived) { note in
                NavigationLink(value: note) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(note.title).lineLimit(1)
                        Text(note.createdAt.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .swipeActions {
                    Button { note.isArchived = false; try? context.save(); SpotlightIndex.index(note) } label: {
                        Label("Désarchiver", systemImage: "tray.and.arrow.up")
                    }
                    .tint(.blue)
                }
                .contextMenu {
                    Button { note.isArchived = false; try? context.save(); SpotlightIndex.index(note) } label: {
                        Label("Remettre dans la bibliothèque", systemImage: "tray.and.arrow.up")
                    }
                }
            }
        }
        .navigationTitle("Archives")
        .navigationDestination(for: Meeting.self) { NoteDetailView(meeting: $0) }
    }
}

// MARK: - État de la synchronisation iCloud (#3)

struct SyncStatusView: View {
    @State private var monitor = SyncMonitor.shared
    @Query private var notes: [Meeting]

    var body: some View {
        List {
            Section("Compte") {
                Label(monitor.account, systemImage: monitor.accountOK ? "checkmark.icloud.fill" : "exclamationmark.icloud.fill")
                    .foregroundStyle(monitor.accountOK ? .green : .orange)
                LabeledContent("Notes sur cet appareil", value: "\(notes.count)")
                LabeledContent("Créées ici", value: "\(notes.filter { $0.sourceDevice == Meeting.currentDevice }.count)")
                if let last = monitor.lastSuccess {
                    LabeledContent("Dernier échange réussi", value: last.formatted(date: .omitted, time: .standard))
                } else {
                    Text("Aucun échange depuis l'ouverture de l'app (normal s'il n'y a rien de nouveau).")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if let error = monitor.lastError {
                Section("Dernière erreur") {
                    Text(error.error ?? "Erreur inconnue").foregroundStyle(.red)
                    Text("\(error.kind) · \(error.date.formatted(date: .omitted, time: .standard))").font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Activité récente") {
                if monitor.events.isEmpty { Text("Rien pour l'instant.").foregroundStyle(.secondary) }
                ForEach(monitor.events) { e in
                    HStack {
                        Image(systemName: e.succeeded ? "checkmark.circle.fill" : "xmark.octagon.fill")
                            .foregroundStyle(e.succeeded ? .green : .red)
                        Text(e.kind)
                        Spacer()
                        Text(e.date.formatted(date: .omitted, time: .standard)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            Section {
                Text("Les notes passent par ton iCloud privé (CloudKit). Les empreintes vocales, le vocabulaire et les adresses e-mail sont partagés séparément, par le stockage clé-valeur iCloud.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Synchronisation iCloud")
        .refreshable { await monitor.refreshAccount() }
        .task { monitor.start(); await monitor.refreshAccount() }
    }
}

// MARK: - Termes proposés pour le vocabulaire (#13)

struct SuggestedTermsView: View {
    @State private var terms = AppSettings.suggestedTerms

    var body: some View {
        if !terms.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Mots nouveaux repérés dans tes notes : ajoute-les au vocabulaire pour qu'ils soient mieux reconnus.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(terms, id: \.self) { term in
                    HStack {
                        Text(term)
                        Spacer()
                        Button { AppSettings.addToVocabulary([term]); remove(term, dismiss: false); CloudSettingsSync.push() } label: {
                            Image(systemName: "plus.circle.fill").foregroundStyle(.green)
                        }
                        .buttonStyle(.plain).accessibilityLabel("Ajouter \(term) au vocabulaire")
                        Button { remove(term, dismiss: true) } label: {
                            Image(systemName: "xmark.circle").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain).accessibilityLabel("Ignorer \(term)")
                    }
                }
            }
        }
    }

    private func remove(_ term: String, dismiss: Bool) {
        terms.removeAll { $0 == term }
        AppSettings.suggestedTerms = terms
        if dismiss { AppSettings.dismissedTerms = AppSettings.dismissedTerms + [term]; CloudSettingsSync.push() }
    }
}
