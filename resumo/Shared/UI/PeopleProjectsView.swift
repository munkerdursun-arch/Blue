import SwiftData
import SwiftUI

// MARK: - Brief avant une réunion (#11)

struct BriefView: View {
    let title: String
    let people: [String]
    @Query(filter: #Predicate<Meeting> { $0.deletedAt == nil }, sort: \Meeting.createdAt, order: .reverse)
    private var notes: [Meeting]
    @State private var text = ""
    @State private var loading = true
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(title).font(.title2.weight(.bold))
                if !people.isEmpty {
                    Text(people.joined(separator: ", ")).font(.callout).foregroundStyle(.secondary)
                }
                if loading {
                    HStack(spacing: 10) { ProgressView(); Text("Préparation du brief…").foregroundStyle(.secondary) }
                } else if let error {
                    Banner(text: error, systemImage: "exclamationmark.triangle")
                } else {
                    Text(LocalizedStringKey(text)).textSelection(.enabled).card()
                }
                let previous = Commitments.previousMeetings(with: people, in: notes)
                if !previous.isEmpty {
                    SectionHeader(title: "Réunions précédentes")
                    ForEach(previous) { note in
                        NavigationLink { NoteDetailView(meeting: note) } label: { NoteCard(note: note) }
                            .buttonStyle(.plain)
                    }
                }
            }
            .padding()
        }
        .navigationTitle("Brief")
        .task {
            do { text = try await Commitments.brief(title: title, people: people, notes: notes) }
            catch { self.error = error.localizedDescription }
            loading = false
        }
    }
}

// MARK: - Personnes (#13)

struct PeopleView: View {
    @Query(filter: #Predicate<Meeting> { $0.deletedAt == nil }, sort: \Meeting.createdAt, order: .reverse)
    private var notes: [Meeting]

    var body: some View {
        let names = PeopleIndex.names(in: notes)
        List {
            if names.isEmpty {
                ContentUnavailableView("Aucune personne", systemImage: "person.2",
                                       description: Text("Ajoute des participants à tes réunions ou renomme les intervenants : chaque personne aura sa fiche."))
            }
            ForEach(names, id: \.self) { name in
                let profile = PeopleIndex.profile(name, in: notes)
                NavigationLink { PersonView(name: name) } label: {
                    HStack(spacing: 12) {
                        Avatar(name: name)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(name).font(.headline)
                            Text("\(profile.meetings.count) note\(profile.meetings.count > 1 ? "s" : "")"
                                 + (profile.lastSeen.map { " · vue le \($0.formatted(date: .abbreviated, time: .omitted))" } ?? ""))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if !profile.openTasks.isEmpty {
                            Chip(text: "\(profile.openTasks.count)", symbol: "checkmark.circle", color: .green)
                        }
                    }
                }
            }
        }
        .navigationTitle("Personnes")
    }
}

struct PersonView: View {
    let name: String
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Meeting> { $0.deletedAt == nil }, sort: \Meeting.createdAt, order: .reverse)
    private var notes: [Meeting]
    @State private var showBrief = false

    var body: some View {
        let p = PeopleIndex.profile(name, in: notes)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    Avatar(name: name, size: 56)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(name).font(.title2.weight(.bold))
                        Text("\(p.meetings.count) note\(p.meetings.count > 1 ? "s" : "") · \(TimeFormat.duration(p.talkSeconds)) de parole")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { showBrief = true } label: { Label("Brief", systemImage: "doc.text.magnifyingglass") }
                        .buttonStyle(SoftButtonStyle())
                }
                if !p.projects.isEmpty {
                    FlowLayout(spacing: 6) {
                        ForEach(p.projects, id: \.self) { Chip(text: $0, symbol: "square.stack.3d.up", color: .teal) }
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Label("Ses tâches en cours (\(p.openTasks.count))", systemImage: "checklist").font(.headline)
                    if p.openTasks.isEmpty { Text("Aucune tâche ouverte.").foregroundStyle(.secondary) }
                    ForEach(p.openTasks, id: \.task.id) { entry in
                        HStack(alignment: .top, spacing: 10) {
                            Button { complete(entry.task, in: entry.note) } label: {
                                Image(systemName: "circle").font(.title3).foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.task.task)
                                Text("« \(entry.note.title) »" + (entry.task.due.isEmpty ? "" : " · \(entry.task.due)"))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    if p.doneTasks > 0 {
                        Text("\(p.doneTasks) tâche\(p.doneTasks > 1 ? "s" : "") terminée\(p.doneTasks > 1 ? "s" : "")")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .card()
                SectionHeader(title: "Notes avec \(name)")
                ForEach(p.meetings) { note in
                    NavigationLink { NoteDetailView(meeting: note) } label: { NoteCard(note: note) }
                        .buttonStyle(.plain)
                }
            }
            .padding()
        }
        .navigationTitle(name)
        .sheet(isPresented: $showBrief) {
            SheetContainer(close: "OK", content: BriefView(title: "Prochaine réunion avec \(name)", people: [name]))
        }
    }

    private func complete(_ task: ActionItem, in note: Meeting) {
        var items = note.actionItems
        if let i = items.firstIndex(where: { $0.id == task.id }) { items[i].done = true }
        note.actionItems = items
        try? context.save()
    }
}

/// Pastille avec les initiales.
struct Avatar: View {
    let name: String
    var size: CGFloat = 36

    var body: some View {
        let initials = name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
        Text(initials.isEmpty ? "?" : initials)
            .font(.system(size: size * 0.38, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Theme.color(for: name), in: Circle())
    }
}

// MARK: - Projets (#14)

struct ProjectsView: View {
    @Query(filter: #Predicate<Meeting> { $0.deletedAt == nil }, sort: \Meeting.createdAt, order: .reverse)
    private var notes: [Meeting]

    var body: some View {
        let projects = ProjectIndex.all(in: notes)
        List {
            if projects.isEmpty {
                ContentUnavailableView("Aucun projet détecté", systemImage: "square.stack.3d.up",
                                       description: Text("Résumo reconnaît le projet principal de chaque note après son résumé (ex. Memora)."))
            }
            ForEach(projects, id: \.name) { project in
                NavigationLink { ProjectView(name: project.name) } label: {
                    HStack(spacing: 12) {
                        IconBadge(symbol: "square.stack.3d.up.fill", color: .teal, size: 34)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(project.name).font(.headline)
                            Text("\(project.count) note\(project.count > 1 ? "s" : "") · dernière le \(project.last.formatted(date: .abbreviated, time: .omitted))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Projets")
    }
}

/// Chronologie d'un projet : chaque note, ses décisions et les tâches encore ouvertes.
struct ProjectView: View {
    let name: String
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Meeting> { $0.deletedAt == nil }, sort: \Meeting.createdAt, order: .forward)
    private var notes: [Meeting]
    @State private var review = ""
    @State private var reviewing = false
    @State private var decisionsOnly = false
    @State private var renaming = false
    @State private var newName = ""

    var body: some View {
        let items = notes.filter { $0.project == name }
        let open = items.flatMap { n in n.actionItems.filter { !$0.done }.map { (n, $0) } }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(name).font(.title.weight(.bold))
                        Text("\(items.count) note\(items.count > 1 ? "s" : "") · \(open.count) tâche\(open.count > 1 ? "s" : "") ouverte\(open.count > 1 ? "s" : "")")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { Task { await makeReview(items) } } label: {
                        Label(reviewing ? "Bilan…" : "Bilan du projet", systemImage: "sparkles")
                    }
                    .buttonStyle(SoftButtonStyle())
                    .disabled(reviewing || Summarizer.unavailableReason != nil)
                }
                if !review.isEmpty {
                    Text(LocalizedStringKey(review)).textSelection(.enabled).card()
                }
                if !open.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Reste à faire", systemImage: "checklist").font(.headline)
                        ForEach(open, id: \.1.id) { note, task in
                            Text("• \(task.task)\(task.owner.isEmpty ? "" : " — \(task.owner)")")
                        }
                    }
                    .card()
                }
                HStack {
                    SectionHeader(title: "Chronologie")
                    Spacer()
                    Toggle("Décisions seulement", isOn: $decisionsOnly).toggleStyle(.button).controlSize(.small)
                }
                ForEach(decisionsOnly ? items.filter { !$0.decisions.isEmpty } : items) { note in
                    HStack(alignment: .top, spacing: 12) {
                        VStack(spacing: 0) {
                            Circle().fill(.teal).frame(width: 10, height: 10)
                            Rectangle().fill(.teal.opacity(0.3)).frame(width: 2).frame(maxHeight: .infinity)
                        }
                        NavigationLink { NoteDetailView(meeting: note) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(note.createdAt.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                                Text(note.title).font(.headline)
                                if !note.isLocked {
                                    ForEach(note.decisions, id: \.self) { decision in
                                        Label(decision, systemImage: "checkmark.seal.fill").font(.callout).foregroundStyle(.green)
                                    }
                                    if decisionsOnly == false {
                                        ForEach(note.keyPoints.prefix(3), id: \.self) { Text("• \($0)").font(.callout).foregroundStyle(.secondary) }
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .card(padding: 12)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding()
        }
        .navigationTitle(name)
        .toolbar {
            ToolbarItem { Button("Renommer") { newName = name; renaming = true } }
        }
        .alert("Renommer le projet", isPresented: $renaming) {
            TextField("Nom", text: $newName)
            Button("Renommer") {
                let clean = newName.trimmingCharacters(in: .whitespaces)
                guard !clean.isEmpty else { return }
                for note in notes where note.project == name { note.project = clean }
                try? context.save()
            }
            Button("Annuler", role: .cancel) {}
        }
    }

    private func makeReview(_ items: [Meeting]) async {
        reviewing = true
        defer { reviewing = false }
        let material = CombineNotesView.material(for: items)
        review = (try? await Summarizer.compose(
            instruction: "Fais le point sur le projet « \(name) » : où il en est, décisions prises dans l'ordre, problèmes ouverts, prochaines étapes et qui s'en charge.",
            material: material, language: AppSettings.summaryLanguage)) ?? "Bilan impossible pour le moment."
    }
}
