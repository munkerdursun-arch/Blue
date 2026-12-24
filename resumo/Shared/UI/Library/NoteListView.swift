import SwiftData
import SwiftUI

/// Liste des notes d'une collection, d'un dossier ou d'un tag.
struct NoteListView: View {
    let route: LibraryRoute
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Meeting> { $0.deletedAt == nil && $0.isArchived == false }, sort: \Meeting.createdAt, order: .reverse) private var notes: [Meeting]
    @Query(sort: \Folder.sortIndex) private var folders: [Folder]
    @State private var sort: NoteSort = .newest
    @State private var search = ""
    @State private var editingFolder: Folder?

    var body: some View {
        let visible = sort.sort(MeetingSearch.filter(notes.filter(matches), query: search))
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                if let folder = currentFolder {
                    HStack(spacing: 12) {
                        IconBadge(symbol: folder.symbol, color: Theme.color(folder.colorName), size: 48)
                        VStack(alignment: .leading) {
                            Text("\(visible.count) note\(visible.count > 1 ? "s" : "")").font(.subheadline).foregroundStyle(.secondary)
                            Text(TimeFormat.duration(visible.reduce(0) { $0 + $1.duration }) + " au total")
                                .font(.caption).foregroundStyle(.tertiary)
                        }
                    }
                    .padding(.bottom, 4)
                }
                if visible.isEmpty {
                    ContentUnavailableView(emptyTitle, systemImage: "tray",
                                           description: Text("Les notes apparaîtront ici automatiquement."))
                        .padding(.top, 40)
                }
                ForEach(visible) { note in
                    NavigationLink(value: note) { NoteCard(note: note, folders: folders, highlight: search) }
                        .buttonStyle(.plain)
                        .contextMenu { NoteContextMenu(note: note, folders: folders) }
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 120)
        }
        .themedBackground()
        .navigationTitle(title)
        .searchable(text: $search, prompt: "Rechercher")
        .toolbar {
            ToolbarItem {
                Menu {
                    Picker("Trier", selection: $sort) {
                        ForEach(NoteSort.allCases) { Text($0.label).tag($0) }
                    }
                    if let folder = currentFolder {
                        Divider()
                        Button { editingFolder = folder } label: { Label("Modifier le dossier", systemImage: "pencil") }
                    }
                } label: { Label("Options", systemImage: "arrow.up.arrow.down.circle") }
            }
        }
        .sheet(item: $editingFolder) { FolderEditor(folder: $0) }
    }

    private var currentFolder: Folder? {
        if case .folder(let id) = route { return folders.first { $0.id == id } }
        return nil
    }

    private var title: String {
        switch route {
        case .smart(let c): return c.title
        case .folder: return currentFolder?.name ?? "Dossier"
        case .tag(let tag): return "#\(tag)"
        }
    }

    private var emptyTitle: String {
        switch route {
        case .smart(.favorites): return "Aucun favori"
        case .folder: return "Dossier vide"
        default: return "Aucune note"
        }
    }

    private func matches(_ note: Meeting) -> Bool {
        switch route {
        case .smart(let c): return c.contains(note)
        case .folder(let id): return note.folderID == id.uuidString
        case .tag(let tag): return note.tags.contains(tag)
        }
    }
}

/// Création / modification d'un dossier : nom, couleur, icône.
struct FolderEditor: View {
    let folder: Folder?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var allFolders: [Folder]
    @State private var name = ""
    @State private var colorName = "indigo"
    @State private var symbol = "folder.fill"

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        IconBadge(symbol: symbol, color: Theme.color(colorName), size: 44)
                        TextField("Nom du dossier", text: $name)
                            .font(.title3.weight(.semibold))
                    }
                }
                Section("Couleur") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 12) {
                        ForEach(Folder.colorChoices, id: \.self) { choice in
                            Circle().fill(Theme.color(choice)).frame(width: 32, height: 32)
                                .overlay { if choice == colorName { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white) } }
                                .onTapGesture { colorName = choice }
                        }
                    }
                    .padding(.vertical, 4)
                }
                Section("Icône") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 12) {
                        ForEach(Folder.symbolChoices, id: \.self) { choice in
                            Image(systemName: choice)
                                .frame(width: 38, height: 38)
                                .foregroundStyle(choice == symbol ? .white : Theme.color(colorName))
                                .background(choice == symbol ? Theme.color(colorName) : Theme.color(colorName).opacity(0.12),
                                            in: RoundedRectangle(cornerRadius: 10))
                                .onTapGesture { symbol = choice }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(folder == nil ? "Nouveau dossier" : "Modifier le dossier")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(folder == nil ? "Créer" : "Enregistrer", action: save)
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                if let folder {
                    name = folder.name
                    colorName = folder.colorName
                    symbol = folder.symbol
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 460)
        #endif
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if let folder {
            folder.name = trimmed
            folder.colorName = colorName
            folder.symbol = symbol
        } else {
            context.insert(Folder(name: trimmed, colorName: colorName, symbol: symbol,
                                  sortIndex: (allFolders.map(\.sortIndex).max() ?? 0) + 1))
        }
        try? context.save()
        dismiss()
    }
}
