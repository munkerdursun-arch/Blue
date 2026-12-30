import SwiftData
import SwiftUI

/// Bibliothèque : collections intelligentes, dossiers, tags, notes récentes.
/// Utilisée telle quelle sur iPhone (dans une NavigationStack).
struct LibraryView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Meeting> { $0.deletedAt == nil && $0.isArchived == false }, sort: \Meeting.createdAt, order: .reverse) private var notes: [Meeting]
    @Query(sort: [SortDescriptor(\Folder.sortIndex), SortDescriptor(\Folder.createdAt)]) private var folders: [Folder]

    @State private var search = ""
    @State private var filters = SearchFilters()
    @State private var editingFolder: Folder?
    @State private var creatingFolder = false
    var recorder = RecordingController.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if !search.isEmpty || filters.isActive {
                    SearchFilterBar(filters: $filters, notes: notes, folders: folders)
                    searchResults
                } else {
                    if !notes.isEmpty { SearchFilterBar(filters: $filters, notes: notes, folders: folders) }
                    if notes.isEmpty { emptyHeader }
                    if let error = recorder.lastError, !recorder.isBusy {
                        Banner(text: error, systemImage: "exclamationmark.triangle")
                    }
                    TodayCard(notes: notes)
                    collections
                    if !notes.isEmpty { peopleAndProjects }
                    foldersSection
                    tagsSection
                    recentSection
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 120)   // place pour la barre « Enregistrer »
        }
        .themedBackground()
        .navigationTitle("Bibliothèque")
        .searchable(text: $search, prompt: "Rechercher dans tes notes")
        .navigationDestination(for: LibraryRoute.self) { route in
            NoteListView(route: route)
        }
        .navigationDestination(for: Meeting.self) { NoteDetailView(meeting: $0) }
        .sheet(isPresented: $creatingFolder) { FolderEditor(folder: nil) }
        .sheet(item: $editingFolder) { FolderEditor(folder: $0) }
    }

    // MARK: - Sections

    private var emptyHeader: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Enregistre ta première note").font(.title3.weight(.bold))
            Text("Touche Enregistrer ou importe un audio existant. Résumo transcrit, résume et classe tout seul.")
                .foregroundStyle(.secondary)
        }
        .padding(.top, 4)
    }

    private var collections: some View {
        let items: [SmartCollection] = [.all, .category(.meeting), .favorites, .withOpenTasks]
        let visible = notes.isEmpty ? [SmartCollection.category(.meeting)] : items
        return VStack(spacing: 0) {
            ForEach(Array(visible.enumerated()), id: \.element.id) { index, collection in
                NavigationLink(value: LibraryRoute.smart(collection)) {
                    CollectionRow(symbol: collection.symbol, color: Theme.color(collection.colorName),
                                  title: collection.title, count: notes.filter(collection.contains).count)
                }
                .buttonStyle(.plain)
                if index < visible.count - 1 { Divider().padding(.leading, 64) }
            }
        }
        .card(padding: 4)
    }

    private var peopleAndProjects: some View {
        VStack(spacing: 0) {
            NavigationLink { PeopleView() } label: {
                CollectionRow(symbol: "person.2.fill", color: .pink, title: "Personnes", count: PeopleIndex.names(in: notes).count)
            }
            .buttonStyle(.plain)
            Divider().padding(.leading, 64)
            NavigationLink { ProjectsView() } label: {
                CollectionRow(symbol: "square.stack.3d.up.fill", color: .teal, title: "Projets", count: ProjectIndex.all(in: notes).count)
            }
            .buttonStyle(.plain)
            Divider().padding(.leading, 64)
            NavigationLink { PreparedMeetingsView() } label: {
                CollectionRow(symbol: "list.number", color: .indigo, title: "Réunions préparées", count: 0)
            }
            .buttonStyle(.plain)
            Divider().padding(.leading, 64)
            NavigationLink { DecisionsView() } label: {
                CollectionRow(symbol: "checkmark.seal.fill", color: .green, title: "Décisions",
                              count: notes.reduce(0) { $0 + $1.decisions.count })
            }
            .buttonStyle(.plain)
            Divider().padding(.leading, 64)
            NavigationLink { ArchivesView() } label: {
                CollectionRow(symbol: "archivebox.fill", color: .brown, title: "Archives", count: 0)
            }
            .buttonStyle(.plain)
        }
        .card(padding: 4)
    }

    private var foldersSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Dossiers") {
                Button { creatingFolder = true } label: { Label("Nouveau dossier", systemImage: "plus") }
                    .buttonStyle(SoftButtonStyle())
            }
            if !folders.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(folders.enumerated()), id: \.element.id) { index, folder in
                        NavigationLink(value: LibraryRoute.folder(folder.id)) {
                            CollectionRow(symbol: folder.symbol, color: Theme.color(folder.colorName), title: folder.name,
                                          count: notes.filter { $0.folderID == folder.id.uuidString }.count)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button { editingFolder = folder } label: { Label("Modifier", systemImage: "pencil") }
                            Button(role: .destructive) { delete(folder) } label: { Label("Supprimer le dossier", systemImage: "trash") }
                        }
                        if index < folders.count - 1 { Divider().padding(.leading, 64) }
                    }
                }
                .card(padding: 4)
            }
        }
    }

    @ViewBuilder private var tagsSection: some View {
        let tags = TagStats.top(notes, limit: 16)
        if !tags.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "Tags")
                FlowLayout(spacing: 8) {
                    ForEach(tags, id: \.tag) { item in
                        NavigationLink(value: LibraryRoute.tag(item.tag)) {
                            Chip(text: "#\(item.tag) · \(item.count)")
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    @ViewBuilder private var recentSection: some View {
        if !notes.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "Récentes")
                ForEach(notes.prefix(8)) { note in
                    NavigationLink(value: note) { NoteCard(note: note, folders: folders) }
                        .buttonStyle(.plain)
                        .contextMenu { NoteContextMenu(note: note, folders: folders) }
                }
            }
        }
    }

    private var searchResults: some View {
        let results = MeetingSearch.smart(notes, query: search, filters: filters)
        return VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "\(results.exact.count) résultat\(results.exact.count > 1 ? "s" : "")")
            ForEach(results.exact) { note in
                NavigationLink(value: note) { NoteCard(note: note, folders: folders, highlight: search) }
                    .buttonStyle(.plain)
            }
            if !results.related.isEmpty {
                SectionHeader(title: "Proches par le sens")
                ForEach(results.related) { note in
                    NavigationLink(value: note) { NoteCard(note: note, folders: folders) }
                        .buttonStyle(.plain)
                }
            }
        }
    }

    private func delete(_ folder: Folder) {
        // Les notes du dossier sont conservées, simplement sorties du dossier.
        for note in notes where note.folderID == folder.id.uuidString { note.folderID = "" }
        context.delete(folder)
        try? context.save()
    }
}

/// Ligne « icône teintée + titre + compteur + chevron ».
struct CollectionRow: View {
    let symbol: String
    let color: Color
    let title: String
    let count: Int

    var body: some View {
        HStack(spacing: 12) {
            IconBadge(symbol: symbol, color: color)
            Text(title).font(.body.weight(.semibold)).foregroundStyle(.primary)
            Spacer()
            Text("\(count)").foregroundStyle(.secondary).monospacedDigit()
            Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

/// Carte d'une note dans les listes.
struct NoteCard: View {
    let note: Meeting
    var folders: [Folder] = []
    var highlight: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                IconBadge(symbol: note.category.symbol, color: Theme.color(note.category.colorName), size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(note.title.isEmpty ? "Sans titre" : note.title)
                            .font(.headline).foregroundStyle(.primary).lineLimit(1)
                        if note.isFavorite { Image(systemName: "star.fill").font(.caption).foregroundStyle(.yellow) }
                        if note.isLocked { Image(systemName: "lock.fill").font(.caption).foregroundStyle(.secondary) }
                    }
                    HStack(spacing: 5) {
                        Text(note.createdAt, format: .dateTime.day().month(.abbreviated).hour().minute())
                        Text("·")
                        Text(TimeFormat.duration(note.duration))
                        if note.language != .french { Text(note.language.flag) }
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                statusView
            }
            if !snippet.isEmpty {
                Text(snippet).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
            if !chips.isEmpty || note.openTaskCount > 0 {
                HStack(spacing: 6) {
                    if let folder = folders.first(where: { $0.id.uuidString == note.folderID }) {
                        Chip(text: folder.name, symbol: folder.symbol, color: Theme.color(folder.colorName))
                    }
                    ForEach(note.tags.prefix(3), id: \.self) { Chip(text: "#\($0)", color: .secondary) }
                    if note.openTaskCount > 0 {
                        Chip(text: "\(note.openTaskCount)", symbol: "checkmark.circle", color: .green)
                    }
                }
            }
        }
        .card(padding: 14)
    }

    private var chips: [String] { note.tags + (note.folderID.isEmpty ? [] : [note.folderID]) }

    private var snippet: String {
        if note.isLocked { return "" }
        if !highlight.isEmpty, !note.summary.localizedStandardContains(highlight),
           let line = note.transcriptText.split(separator: "\n").first(where: { $0.localizedStandardContains(highlight) }) {
            return "« \(line.trimmingCharacters(in: .whitespaces)) »"
        }
        return note.summary
    }

    @ViewBuilder private var statusView: some View {
        switch note.status {
        case .processing: ProgressView().controlSize(.small)
        case .failed: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        case .ready: EmptyView()
        }
    }
}

/// Menu contextuel commun : favori, déplacer, supprimer.
struct NoteContextMenu: View {
    @Environment(\.modelContext) private var context
    let note: Meeting
    let folders: [Folder]

    var body: some View {
        Button { note.isFavorite.toggle(); try? context.save() } label: {
            Label(note.isFavorite ? "Retirer des favoris" : "Ajouter aux favoris", systemImage: note.isFavorite ? "star.slash" : "star")
        }
        Menu {
            Button("Aucun dossier") { note.folderID = ""; try? context.save() }
            ForEach(folders) { folder in
                Button { note.folderID = folder.id.uuidString; try? context.save() } label: { Label(folder.name, systemImage: folder.symbol) }
            }
        } label: { Label("Déplacer vers…", systemImage: "folder") }
        Button { note.isLocked.toggle(); try? context.save() } label: {
            Label(note.isLocked ? "Ne plus verrouiller" : "Verrouiller (Face ID)", systemImage: note.isLocked ? "lock.open" : "lock")
        }
        Button(role: .destructive) {
            note.deletedAt = Date()
            try? context.save()
        } label: { Label("Mettre à la corbeille", systemImage: "trash") }
    }
}

/// Barre de filtres : personne, période, dossier, projet, tâches ouvertes.
struct SearchFilterBar: View {
    @Binding var filters: SearchFilters
    let notes: [Meeting]
    let folders: [Folder]

    var body: some View {
        let people = PeopleIndex.names(in: notes)
        let projects = Array(Set(notes.map(\.project).filter { !$0.isEmpty })).sorted()
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Menu {
                    Button("Tout le monde") { filters.person = "" }
                    ForEach(people, id: \.self) { name in Button(name) { filters.person = name } }
                } label: { chip(filters.person.isEmpty ? "Personne" : filters.person, "person", active: !filters.person.isEmpty) }
                Menu {
                    ForEach(SearchFilters.Period.allCases) { p in Button(p.label) { filters.period = p } }
                } label: { chip(filters.period == .any ? "Date" : filters.period.label, "calendar", active: filters.period != .any) }
                if !folders.isEmpty {
                    Menu {
                        Button("Tous les dossiers") { filters.folderID = "" }
                        ForEach(folders) { f in Button(f.name) { filters.folderID = f.id.uuidString } }
                    } label: {
                        chip(folders.first { $0.id.uuidString == filters.folderID }?.name ?? "Dossier", "folder", active: !filters.folderID.isEmpty)
                    }
                }
                if !projects.isEmpty {
                    Menu {
                        Button("Tous les projets") { filters.project = "" }
                        ForEach(projects, id: \.self) { p in Button(p) { filters.project = p } }
                    } label: { chip(filters.project.isEmpty ? "Projet" : filters.project, "square.stack.3d.up", active: !filters.project.isEmpty) }
                }
                Button { filters.onlyOpenTasks.toggle() } label: { chip("Tâches ouvertes", "checkmark.circle", active: filters.onlyOpenTasks) }
                    .buttonStyle(.plain)
                if filters.isActive {
                    Button { filters = SearchFilters() } label: { chip("Effacer", "xmark", active: false) }
                        .buttonStyle(.plain)
                }
            }
        }
        .menuStyle(.borderlessButton)
    }

    private func chip(_ text: String, _ symbol: String, active: Bool) -> some View {
        Label(text, systemImage: symbol)
            .font(.caption.weight(.medium))
            .lineLimit(1)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(active ? Theme.accent.opacity(0.22) : Color.secondary.opacity(0.12), in: Capsule())
            .foregroundStyle(active ? Theme.accent : .primary)
    }
}
