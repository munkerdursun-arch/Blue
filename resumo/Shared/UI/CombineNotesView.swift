import SwiftData
import SwiftUI

/// « Combiner des notes » : plusieurs enregistrements deviennent un seul document.
enum CombineKind: String, CaseIterable, Identifiable {
    case projectReview, studySheet, timeline, taskList
    var id: String { rawValue }

    var label: String {
        switch self {
        case .projectReview: return "Bilan de projet"
        case .studySheet: return "Fiche de révision"
        case .timeline: return "Chronologie"
        case .taskList: return "Liste de tâches unique"
        }
    }

    var symbol: String {
        switch self {
        case .projectReview: return "chart.line.uptrend.xyaxis"
        case .studySheet: return "graduationcap.fill"
        case .timeline: return "calendar.day.timeline.left"
        case .taskList: return "checklist"
        }
    }

    var instruction: String {
        switch self {
        case .projectReview:
            return "Rédige un bilan de projet : objectif et contexte, avancement, décisions prises (avec leur date), points de blocage et risques, prochaines étapes avec responsables."
        case .studySheet:
            return "Rédige une fiche de révision unique : notions clés, définitions, exemples, et une section « À retenir » en 5 à 8 points. Regroupe ce qui se répète d'une note à l'autre."
        case .timeline:
            return "Rédige une chronologie : une ligne par événement ou décision, dans l'ordre des dates (format « **date** – fait »), puis un court paragraphe sur l'évolution d'ensemble."
        case .taskList:
            return "Fusionne toutes les tâches en une seule liste sans doublons, regroupées par personne responsable, une ligne par tâche commençant par « - [ ] », avec l'échéance si elle est connue et le titre de la note d'origine entre parenthèses."
        }
    }
}

struct CombineNotesView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<Meeting> { $0.deletedAt == nil }, sort: \Meeting.createdAt, order: .reverse) private var notes: [Meeting]

    @State private var selected: Set<UUID> = []
    @State private var kind: CombineKind = .projectReview
    @State private var search = ""
    @State private var result = ""
    @State private var working = false
    @State private var errorText: String?
    @State private var savedNote = false

    var body: some View {
        NavigationStack {
            Group {
                if result.isEmpty && !working { picker } else { resultView }
            }
            .themedBackground()
            .navigationTitle("Combiner des notes")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } }
                if !result.isEmpty {
                    ToolbarItemGroup(placement: .primaryAction) {
                        ShareLink(item: result) { Label("Partager", systemImage: "square.and.arrow.up") }
                        Button { result = ""; savedNote = false } label: { Label("Modifier la sélection", systemImage: "slider.horizontal.3") }
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 560, minHeight: 560)
        #endif
    }

    // MARK: - Choix des notes et du document

    private var picker: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Choisis au moins deux notes, puis le document à produire.")
                    .foregroundStyle(.secondary)
                if let reason = Summarizer.unavailableReason { Banner(text: reason, systemImage: "exclamationmark.triangle") }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                    ForEach(CombineKind.allCases) { item in
                        Button { kind = item } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                IconBadge(symbol: item.symbol, color: kind == item ? .white : Theme.accent, size: 30)
                                Text(item.label).font(.subheadline.weight(.semibold))
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .foregroundStyle(kind == item ? .white : .primary)
                            .background(kind == item ? Theme.accent : Theme.card, in: RoundedRectangle(cornerRadius: 14))
                        }
                        .buttonStyle(.plain)
                    }
                }

                TextField("Filtrer les notes", text: $search)
                    .textFieldStyle(.roundedBorder)

                VStack(spacing: 0) {
                    ForEach(MeetingSearch.filter(Array(notes.prefix(300)), query: search)) { note in
                        Button { toggle(note.id) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: selected.contains(note.id) ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(selected.contains(note.id) ? Theme.accent : .secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(note.title.isEmpty ? "Sans titre" : note.title).lineLimit(1)
                                    Text(note.createdAt, format: .dateTime.day().month(.abbreviated).year().hour().minute())
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            .padding(.vertical, 8).padding(.horizontal, 12)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Divider().padding(.leading, 48)
                    }
                }
                .card(padding: 4)
            }
            .padding()
            .padding(.bottom, 80)
        }
        .safeAreaInset(edge: .bottom) {
            Button { Task { await generate() } } label: {
                Label("Créer « \(kind.label) » (\(selected.count) notes)", systemImage: "wand.and.stars")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).tint(Theme.accent).controlSize(.large)
            .disabled(selected.count < 2 || Summarizer.unavailableReason != nil)
            .padding()
            .background(.bar)
        }
    }

    // MARK: - Résultat

    private var resultView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let errorText { Banner(text: errorText, systemImage: "exclamationmark.triangle") }
                if working {
                    HStack(spacing: 10) { ProgressView(); Text("Rédaction de « \(kind.label) » à partir de \(selected.count) notes…") }
                        .frame(maxWidth: .infinity).card()
                } else {
                    Text(LocalizedStringKey(result))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card()
                    Button { saveAsNote() } label: {
                        Label(savedNote ? "Enregistré dans la bibliothèque" : "Enregistrer comme note",
                              systemImage: savedNote ? "checkmark" : "square.and.arrow.down")
                    }
                    .buttonStyle(SoftButtonStyle())
                    .disabled(savedNote)
                }
            }
            .padding()
        }
    }

    // MARK: - Actions

    private func toggle(_ id: UUID) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    }

    private var chosenNotes: [Meeting] {
        notes.filter { selected.contains($0.id) }.sorted { $0.createdAt < $1.createdAt }
    }

    /// Matériau envoyé à l'IA : pour chaque note, son résumé, ses points clés et ses tâches
    /// (ou le début de la transcription si elle n'a pas encore de résumé).
    static func material(for notes: [Meeting]) -> String {
        notes.map { note in
            var block = "## « \(note.title) » – \(Summarizer.dateContext(note.createdAt))\n"
            if !note.participantsDescription.isEmpty { block += "Participants : \(note.participantsDescription)\n" }
            if note.summary.isEmpty {
                block += "Transcription (extrait) :\n\(note.transcriptText.prefix(4_000))\n"
            } else {
                block += "Résumé : \(note.summary)\n"
                if !note.keyPoints.isEmpty { block += "Points clés :\n" + note.keyPoints.map { "- \($0)" }.joined(separator: "\n") + "\n" }
            }
            let tasks = note.actionItems.map { "- \($0.done ? "[fait] " : "")\($0.task)\($0.owner.isEmpty ? "" : " (\($0.owner))")\($0.due.isEmpty ? "" : " – \($0.due)")" }
            if !tasks.isEmpty { block += "Tâches :\n" + tasks.joined(separator: "\n") + "\n" }
            return block
        }.joined(separator: "\n")
    }

    private func generate() async {
        working = true
        errorText = nil
        defer { working = false }
        do {
            result = try await Summarizer.compose(instruction: kind.instruction,
                                                  material: Self.material(for: chosenNotes),
                                                  language: AppSettings.summaryLanguage)
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func saveAsNote() {
        let source = chosenNotes
        let note = Meeting(title: "\(kind.label) – \(source.first?.title ?? "")", language: AppSettings.summaryLanguage)
        note.autoTitle = false
        note.summary = result
        note.tags = ["combiné"]
        note.category = kind == .studySheet ? .lecture : .memo
        note.aiEngine = Summarizer.engineName
        context.insert(note)
        try? context.save()
        savedNote = true
    }
}
