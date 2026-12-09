import SwiftData
import SwiftUI

/// Bibliothèque : collections intelligentes, dossiers, tags, notes récentes.
/// Utilisée telle quelle sur iPhone (dans une NavigationStack).
struct LibraryView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Meeting.createdAt, order: .reverse) private var notes: [Meeting]
    @Query(sort: [SortDescriptor(\Folder.sortIndex), SortDescriptor(\Folder.createdAt)]) private var folders: [Folder]

    @State private var search = ""
    @State private var editingFolder: Folder?
    @State private var creatingFolder = false
    var recorder = RecordingController.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if !search.isEmpty {
                    searchResults
                } else {
                    if notes.isEmpty { emptyHeader }
                    if let error = recorder.lastError, !recorder.isBusy {
                        Banner(text: error, systemImage: "exclamationmark.triangle")
                    }
                    upcomingMeetings
                    collections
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

    @ViewBuilder private var upcomingMeetings: some View {
        let events = CalendarService.shared.upcomingEvents(hours: 12).prefix(2)
        if !events.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "Prochaines réunions")
                ForEach(Array(events), id: \.eventIdentifier) { event in
                    Button {
                        Task {
                            recorder.category = .meeting
                            await recorder.start(title: event.title ?? "",
                                                 attendees: CalendarService.attendees(of: event),
                                                 calendarEventID: event.eventIdentifier ?? "")
                        }
                    } label: {
                        HStack(spacing: 12) {
                            IconBadge(symbol: "calendar", color: .blue)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(event.title ?? "Réunion").font(.headline).foregroundStyle(.primary)
                                Text(event.startDate, format: .dateTime.hour().minute()).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "record.circle").font(.title2).foregroundStyle(Theme.record)
                        }
                        .card(padding: 12)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var searchResults: some View {
        let results = MeetingSearch.filter(notes, query: search)
        return VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "\(results.count) résultat\(results.count > 1 ? "s" : "")")
            ForEach(results) { note in
                NavigationLink(value: note) { NoteCard(note: note, folders: folders, highlight: search) }
                    .buttonStyle(.plain)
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
        Button(role: .destructive) {
            context.delete(note)
            try? context.save()
        } label: { Label("Supprimer", systemImage: "trash") }
    }
}
