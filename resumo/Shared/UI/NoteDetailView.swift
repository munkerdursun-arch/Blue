import SwiftData
import SwiftUI
import Translation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Fiche d'une note : en-tête (catégorie, dossier, tags, favori), puis onglets
/// Résumé · Transcription · Formats · Traduction, et lecteur audio flottant.
struct NoteDetailView: View {
    @Bindable var meeting: Meeting
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Folder.sortIndex) private var folders: [Folder]

    enum Tab: String, CaseIterable {
        case summary = "Résumé", transcript = "Transcription", people = "Participants", formats = "Formats", translation = "Traduction"
    }
    @State private var tab: Tab = .summary
    @State private var player = AudioPlayer()
    @State private var working: String?
    @State private var errorText: String?
    @State private var renamingSpeaker: String?
    @State private var newSpeakerName = ""
    @State private var confirmDelete = false
    @State private var showShareNote = false
    @State private var showMindMap = false
    @State private var addingTag = false
    @State private var newTag = ""
    @State private var editingTask: ActionItem?
    @State private var creatingTask = false
    @State private var openFormat: NoteFormat?
    @State private var askAssistant = false
    @State private var showTemplates = false
    @State private var editingSegment: TranscriptSegment?
    @State private var showRecap = false
    @State private var showFollowUp = false
    @State private var clipStart: Double?
    @State private var copiedMessage: String?

    @State private var translationTarget: MeetingLanguage = .french
    @State private var translationConfig: TranslationSession.Configuration?
    @State private var transcriptQuery = ""
    @State private var matchIndex = 0
    @State private var showFlashcards = false
    @State private var reader = SpeechReader.shared
    @AppStorage(SettingsKey.readingFontSize) private var readingFontSize = 17.0
    @AppStorage("readingMode") private var readingMode = false

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if !AppLock.shared.isReadable(meeting) {
                    LockedNotePlaceholder(meeting: meeting)
                } else {
                statusBanners
                tabPicker
                switch tab {
                case .summary:
                    if !meeting.agenda.isEmpty { NoteAgendaSection(meeting: meeting) { seekOrShow($0) } }
                    summaryTab
                case .transcript: transcriptTab
                case .people: peopleTab
                case .formats: FormatsGrid(meeting: meeting) { openFormat = $0 }
                case .translation: translationTab
                }
                }
            }
            .padding(.horizontal)
            .padding(.bottom, player.isReady ? 110 : 30)
            .frame(maxWidth: readingMode ? 680 : 820, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .onChange(of: matchIndex) { _, _ in
            if let id = currentMatchID { withAnimation { proxy.scrollTo(id, anchor: .center) } }
        }
        .onChange(of: transcriptQuery) { _, _ in
            matchIndex = 0
            if let id = currentMatchID { withAnimation { proxy.scrollTo(id, anchor: .center) } }
        }
        }
        .themedBackground()
        .overlay(alignment: .bottom) {
            if player.isReady && AppLock.shared.isReadable(meeting) {
                playerBar
            } else if let missing = missingAudioMessage, AppLock.shared.isReadable(meeting) {
                Label(missing, systemImage: "waveform.slash")
                    .font(.caption).foregroundStyle(.secondary)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.bottom, 12).padding(.horizontal)
            }
        }
        .navigationTitle("")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar { toolbarContent }
        // Rechargé quand l'audio arrive par iCloud après l'ouverture de la note.
        .task(id: "\(meeting.id)-\(meeting.micAudio != nil || meeting.systemAudio != nil)") { await player.load(meeting) }
        .onDisappear { player.tearDown() }
        .translationTask(translationConfig) { session in await translate(with: session) }
        .sheet(item: $openFormat) { FormatResultView(meeting: meeting, format: $0) }
        .sheet(isPresented: $showShareNote) { SheetContainer(close: "Fermer", content: ShareNoteSheet(meeting: meeting)) }
        .sheet(isPresented: $showMindMap) { MindMapView(meeting: meeting) }
        .sheet(isPresented: $showFlashcards) { SheetContainer(close: "Fermer", content: FlashcardsView(meeting: meeting)) }
        .onDisappear { if reader.isSpeaking { reader.toggle("", language: "") } }
        .sheet(item: $editingTask) { item in TaskEditor(meeting: meeting, item: item) }
        .sheet(isPresented: $creatingTask) { TaskEditor(meeting: meeting, item: nil) }
        .sheet(isPresented: $showRecap) { SheetContainer(close: "OK", content: RecapMailSheet(meeting: meeting)) }
        .sheet(isPresented: $showFollowUp) { NavigationStack { FollowUpSheet(meeting: meeting) } }
        .sheet(item: Binding(get: { clipStart.map { ClipStart(time: $0) } }, set: { clipStart = $0?.time })) { item in
            NavigationStack { ClipSheet(meeting: meeting, initialStart: item.time) }
        }
        .alert("Résumo", isPresented: Binding(get: { copiedMessage != nil }, set: { if !$0 { copiedMessage = nil } })) {
            Button("OK", role: .cancel) { copiedMessage = nil }
        } message: { Text(copiedMessage ?? "") }
        .sheet(item: $editingSegment) { segment in
            SegmentEditor(segment: segment, choices: speakerChoices(excluding: "")) { edited in
                meeting.segments = meeting.segments.map { $0.id == edited.id ? edited : $0 }
                save()
            }
        }
        .task(id: meeting.segmentsJSON) {
            player.speechRanges = meeting.segments.map { ($0.start, max($0.end, $0.start + 0.5)) }.sorted { $0.0 < $1.0 }
        }
        .sheet(isPresented: $showTemplates) {
            NavigationStack {
                TemplatesView()
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { showTemplates = false } } }
            }
            #if os(macOS)
            .frame(minWidth: 480, minHeight: 480)
            #endif
        }
        .sheet(isPresented: $askAssistant) {
            NavigationStack { AssistantView(scope: meeting) }
                .presentationDetents([.large])
        }
        .alert("Renommer l'intervenant", isPresented: Binding(get: { renamingSpeaker != nil }, set: { if !$0 { renamingSpeaker = nil } })) {
            TextField("Nom", text: $newSpeakerName)
            Button("Renommer") {
                if let old = renamingSpeaker { meeting.renameSpeaker(old, to: newSpeakerName); save() }
                renamingSpeaker = nil
            }
            Button("Annuler", role: .cancel) { renamingSpeaker = nil }
        }
        .alert("Ajouter un tag", isPresented: $addingTag) {
            TextField("ex. budget", text: $newTag)
            Button("Ajouter") { meeting.tags = meeting.tags + [newTag]; newTag = ""; save() }
            Button("Annuler", role: .cancel) { newTag = "" }
        }
        .confirmationDialog("Supprimer cette note ?", isPresented: $confirmDelete) {
            Button("Mettre à la corbeille", role: .destructive) {
                player.tearDown()
                meeting.deletedAt = Date()
                save()
                dismiss()
            }
        } message: {
            Text("Elle reste 30 jours dans la corbeille (Réglages › Corbeille), puis elle est supprimée de tous tes appareils.")
        }
    }

    // MARK: - En-tête

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Menu {
                    ForEach(NoteCategory.allCases) { category in
                        Button { meeting.category = category; meeting.autoCategory = false; save() } label: {
                            Label(category.label, systemImage: category.symbol)
                        }
                    }
                } label: {
                    Chip(text: meeting.category.label, symbol: meeting.category.symbol, color: Theme.color(meeting.category.colorName))
                }
                .menuStyle(.button).buttonStyle(.plain)

                Menu {
                    Button("Aucun dossier") { meeting.folderID = ""; save() }
                    ForEach(folders) { folder in
                        Button { meeting.folderID = folder.id.uuidString; save() } label: { Label(folder.name, systemImage: folder.symbol) }
                    }
                } label: {
                    if let folder = currentFolder {
                        Chip(text: folder.name, symbol: folder.symbol, color: Theme.color(folder.colorName))
                    } else {
                        Chip(text: "Dossier", symbol: "folder.badge.plus", color: .secondary)
                    }
                }
                .menuStyle(.button).buttonStyle(.plain)

                if !meeting.project.isEmpty {
                    Menu {
                        Button(role: .destructive) { meeting.project = ""; save() } label: { Label("Retirer du projet", systemImage: "xmark") }
                    } label: { Chip(text: meeting.project, symbol: "square.stack.3d.up", color: .teal) }
                    .menuStyle(.button).buttonStyle(.plain)
                }

                Spacer()
                Button { meeting.isLocked.toggle(); save() } label: {
                    Image(systemName: meeting.isLocked ? "lock.fill" : "lock.open")
                        .font(.title3).foregroundStyle(meeting.isLocked ? Theme.accent : .secondary)
                }
                .buttonStyle(.plain)
                .help(meeting.isLocked ? "Ne plus verrouiller cette note" : "Verrouiller cette note (Face ID)")
                Button { meeting.isFavorite.toggle(); save() } label: {
                    Image(systemName: meeting.isFavorite ? "star.fill" : "star")
                        .font(.title3).foregroundStyle(meeting.isFavorite ? .yellow : .secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(meeting.isFavorite ? "Retirer des favoris" : "Ajouter aux favoris")
            }

            TextField("Titre", text: Binding(get: { meeting.title }, set: { meeting.title = $0; meeting.autoTitle = false }), axis: .vertical)
                .font(.title.weight(.bold))
                .textFieldStyle(.plain)
                .onSubmit(save)

            HStack(spacing: 10) {
                Label { Text(meeting.createdAt, format: .dateTime.weekday(.abbreviated).day().month().hour().minute()) } icon: { Image(systemName: "calendar") }
                Label(TimeFormat.duration(meeting.duration), systemImage: "clock")
                Text("\(meeting.language.flag) \(meeting.language.label)")
            }
            .font(.caption).foregroundStyle(.secondary)

            TextField("Participants", text: $meeting.attendees)
                .font(.callout).textFieldStyle(.plain).foregroundStyle(.secondary)
                .onSubmit(save)

            FlowLayout(spacing: 6) {
                ForEach(meeting.tags, id: \.self) { tag in
                    Menu {
                        Button(role: .destructive) { meeting.tags = meeting.tags.filter { $0 != tag }; save() } label: {
                            Label("Retirer #\(tag)", systemImage: "xmark")
                        }
                    } label: { Chip(text: "#\(tag)") }
                    .menuStyle(.button).buttonStyle(.plain)
                }
                Button { addingTag = true } label: { Chip(text: "Tag", symbol: "plus", color: .secondary) }
                    .buttonStyle(.plain)
            }
        }
        .padding(.top, 8)
    }

    @ViewBuilder private var statusBanners: some View {
        DuplicateBanner(meeting: meeting)
        if meeting.status == .processing {
            if MeetingProcessor.isActive(meeting) || meeting.sourceDevice != Meeting.currentDevice && Date().timeIntervalSince(meeting.createdAt) < 600 {
                Banner(text: meeting.segments.isEmpty ? "Transcription en cours sur l'appareil…"
                                                      : "Résumé en cours avec Apple Intelligence… La transcription est déjà lisible.",
                       systemImage: "hourglass", tint: .blue)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Le traitement a été interrompu (appli fermée ou appareil verrouillé).", systemImage: "exclamationmark.triangle")
                        .font(.callout)
                    Button {
                        Task {
                            working = meeting.segments.isEmpty ? "Transcription…" : "Résumé avec Apple Intelligence…"
                            await MeetingProcessor.resume(meeting, context: context)
                            working = nil
                        }
                    } label: { Label("Relancer le traitement", systemImage: "arrow.clockwise") }
                        .buttonStyle(.borderedProminent).tint(Theme.accent)
                        .disabled(working != nil || (meeting.segments.isEmpty && meeting.micAudio == nil))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(padding: 12)
            }
        }
        if meeting.status != .processing, !meeting.errorMessage.isEmpty {
            Banner(text: meeting.errorMessage, systemImage: "exclamationmark.triangle")
        }
        if let errorText { Banner(text: errorText, systemImage: "exclamationmark.triangle") }
        #if os(macOS)
        if !meeting.screenRecordingPath.isEmpty {
            let video = URL(fileURLWithPath: meeting.screenRecordingPath)
            if FileManager.default.fileExists(atPath: video.path) {
                HStack(spacing: 10) {
                    Image(systemName: "rectangle.dashed.badge.record").foregroundStyle(Theme.accent)
                    Text("Vidéo de l'écran").font(.callout.weight(.semibold))
                    Spacer()
                    Button("Regarder") { NSWorkspace.shared.open(video) }
                    Button("Afficher dans le Finder") { NSWorkspace.shared.activateFileViewerSelecting([video]) }
                }
                .card(padding: 12)
            }
        }
        #endif
        if let working {
            HStack(spacing: 8) { ProgressView().controlSize(.small); Text(working) }
                .font(.callout).card(padding: 12)
        }
    }

    private var tabPicker: some View {
        HStack(spacing: 4) {
            ForEach(Tab.allCases, id: \.self) { item in
                Button { withAnimation(.snappy) { tab = item } } label: {
                    Text(item.rawValue)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .foregroundStyle(tab == item ? .white : .primary)
                        .background(tab == item ? Theme.accent : .clear, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Theme.card, in: Capsule())
    }

    // MARK: - Résumé

    @ViewBuilder private var summaryTab: some View {
        if meeting.summary.isEmpty && meeting.status == .processing && MeetingProcessor.isActive(meeting) {
            HStack(spacing: 10) { ProgressView(); Text("Résumé en cours…").foregroundStyle(.secondary) }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
        } else if meeting.summary.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Label("Pas encore de résumé", systemImage: "sparkles").font(.headline)
                if let reason = Summarizer.unavailableReason {
                    Text(reason).foregroundStyle(.secondary)
                    #if os(iOS)
                    Text("Le résumé sera fait automatiquement dès que Résumo sera ouvert sur ton Mac (même compte iCloud), dans les 14 jours.")
                        .font(.caption).foregroundStyle(.secondary)
                    #endif
                } else {
                    Button { Task { await runSummary() } } label: { Label("Générer le résumé", systemImage: "sparkles") }
                        .buttonStyle(.borderedProminent).tint(Theme.accent)
                        .disabled(meeting.segments.isEmpty || working != nil)
                }
            }
            .card()
        } else {
            nextStepCard
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("Résumé", systemImage: "sparkles").font(.headline).foregroundStyle(Theme.accent)
                    Spacer()
                    Button { readAloud() } label: {
                        Image(systemName: reader.isSpeaking ? "stop.circle.fill" : "speaker.wave.2.circle")
                            .font(.title3)
                    }
                    .buttonStyle(.plain).foregroundStyle(Theme.accent)
                    .accessibilityLabel(reader.isSpeaking ? "Arrêter la lecture" : "Lire le résumé à voix haute")
                    .help("Lire le résumé à voix haute")
                }
                Text(meeting.summary)
                    .font(readingMode ? .system(size: readingFontSize, design: .serif) : .body)
                    .lineSpacing(readingMode ? 5 : 0)
                    .textSelection(.enabled)
            }
            .card()

            if !meeting.keyPoints.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Points clés", systemImage: "list.bullet").font(.headline)
                    let times = meeting.keyPointTimes
                    ForEach(Array(meeting.keyPoints.enumerated()), id: \.offset) { index, point in
                        let time = index < times.count ? times[index] : -1
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Circle().fill(Theme.accent).frame(width: 6, height: 6)
                            Text(point)
                            Spacer(minLength: 4)
                            if time >= 0 && player.isReady {
                                // Source : écouter le passage d'où vient ce point.
                                Button { player.seek(to: max(0, time - 2), play: true) } label: {
                                    Label(TimeFormat.clock(time), systemImage: "play.circle")
                                        .font(.caption.monospacedDigit())
                                }
                                .buttonStyle(.plain).foregroundStyle(Theme.accent)
                                .help("Écouter le passage d'où vient ce point")
                            } else if time >= 0 {
                                Button { tab = .transcript } label: {
                                    Text(TimeFormat.clock(time)).font(.caption.monospacedDigit())
                                }
                                .buttonStyle(.plain).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .card()
            }
        }

        tasksCard
        if !meeting.summary.isEmpty { DecisionsCard(meeting: meeting) }
        ChaptersCard(meeting: meeting) { time in seekOrShow(time) }
        CommitmentsCard(meeting: meeting)
        SeriesCard(meeting: meeting)
        FiguresAndDatesCard(meeting: meeting) { time in seekOrShow(time) }
        AnalysisCard(meeting: meeting) { time in seekOrShow(time) }
        if meeting.category == .lecture || !meeting.flashcards.isEmpty {
            Button { showFlashcards = true } label: {
                Label(meeting.flashcards.isEmpty ? "Créer des fiches de révision" : "Réviser (\(meeting.flashcards.count) fiches)",
                      systemImage: "rectangle.on.rectangle.angled")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(SoftButtonStyle())
        }
        if !meeting.highlights.isEmpty { highlightsCard }
        if !meeting.timedNotes.isEmpty {
            TimedNotesCard(meeting: meeting) { time in player.seek(to: max(0, time - 3), play: true) }
        }

        HStack {
            Button { askAssistant = true } label: { Label("Poser une question", systemImage: "bubble.left.and.text.bubble.right") }
                .buttonStyle(SoftButtonStyle())
            Spacer()
            if !meeting.summary.isEmpty {
                Menu {
                    Button { Task { await runSummary(useDefault: false) } } label: { Label("Résumé standard", systemImage: "sparkles") }
                    let templates = TemplateStore.load()
                    if !templates.isEmpty {
                        Section("Mes modèles") {
                            ForEach(templates) { template in
                                Button { Task { await runSummary(template: template) } } label: { Label(template.name, systemImage: template.symbol) }
                            }
                        }
                    }
                    Divider()
                    Button { showTemplates = true } label: { Label("Gérer mes modèles…", systemImage: "slider.horizontal.3") }
                } label: { Label("Refaire", systemImage: "arrow.clockwise") }
                    .font(.callout)
                    .fixedSize()
                    .disabled(working != nil || Summarizer.unavailableReason != nil)
            }
        }
    }

    /// Après l'enregistrement, Résumo propose l'étape suivante selon le type de note :
    /// un compte rendu pour une réunion, un texte propre pour une idée, une fiche pour un cours.
    @ViewBuilder private var nextStepCard: some View {
        let suggestions: [NoteFormat] = {
            switch meeting.category {
            case .meeting, .call, .interview: return [.minutes, .email]
            case .idea, .memo, .journal: return [.cleanText, .socialPost]
            case .lecture: return [.studyNotes, .faq]
            }
        }()
        if suggestions.contains(where: { meeting.formats[$0.rawValue] == nil }) {
            VStack(alignment: .leading, spacing: 10) {
                Label("Étape suivante", systemImage: "arrow.forward.circle.fill").font(.headline).foregroundStyle(Theme.accent)
                HStack(spacing: 10) {
                    ForEach(suggestions) { format in
                        Button { openFormat = format } label: {
                            HStack(spacing: 8) {
                                Image(systemName: meeting.formats[format.rawValue] == nil ? format.symbol : "checkmark.circle.fill")
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(format.label).font(.subheadline.weight(.semibold))
                                    Text(format.subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(SoftButtonStyle())
                        .disabled(Summarizer.unavailableReason != nil)
                    }
                }
            }
            .card(padding: 12)
        }
    }

    private var tasksCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Tâches", systemImage: "checklist").font(.headline)
                Spacer()
                if meeting.actionItems.contains(where: { $0.dueDate != nil && !$0.hasReminder && !$0.done }) {
                    Button { Task { await MeetingProcessor.addReminders(for: meeting); save() } } label: {
                        Label("Tout ajouter aux Rappels", systemImage: "bell.badge")
                    }
                    .font(.caption.weight(.semibold))
                }
                Button { creatingTask = true } label: { Image(systemName: "plus.circle.fill").font(.title3) }
                    .buttonStyle(.plain).foregroundStyle(Theme.accent)
            }
            if meeting.actionItems.isEmpty {
                Text("Aucune tâche détectée.").font(.callout).foregroundStyle(.secondary)
            }
            ForEach(meeting.actionItems) { item in
                TaskRow(item: item, onToggle: { toggle(item) }, onTap: { editingTask = item })
            }
        }
        .card()
    }

    private var highlightsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Moments marqués", systemImage: "flag.fill").font(.headline).foregroundStyle(.orange)
            ForEach(meeting.highlights, id: \.self) { time in
                Button { player.seek(to: max(0, time - 3), play: true) } label: {
                    HStack(alignment: .top, spacing: 10) {
                        Text(TimeFormat.clock(time)).font(.caption.monospacedDigit().weight(.semibold))
                            .padding(.horizontal, 6).padding(.vertical, 3)
                            .background(.orange.opacity(0.15), in: Capsule())
                        Text(textNear(time)).font(.callout).foregroundStyle(.primary).lineLimit(2)
                        Spacer()
                        Image(systemName: "play.circle").foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .card()
    }

    // MARK: - Transcription

    @ViewBuilder private var transcriptTab: some View {
        let segments = meeting.segments
        if segments.isEmpty {
            Text(meeting.status == .processing ? "Transcription en cours…" : "Aucune parole transcrite.")
                .foregroundStyle(.secondary).card()
        } else {
            VStack(alignment: .leading, spacing: 6) {
                transcriptSearchBar
                HStack(spacing: 6) {
                    Text("Intervenants").font(.caption).foregroundStyle(.secondary)
                    ForEach(meeting.speakers, id: \.self) { speaker in
                        Button { newSpeakerName = speaker; renamingSpeaker = speaker } label: {
                            Chip(text: speaker, symbol: "pencil", color: color(for: speaker))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.bottom, 6)
                if segments.contains(where: { ($0.confidence ?? 1) < Self.doubtThreshold }) {
                    Label("Passages soulignés en orange : reconnaissance incertaine, à vérifier.", systemImage: "questionmark.circle")
                        .font(.caption).foregroundStyle(.orange).padding(.bottom, 4)
                }
                ForEach(segments) { segment in
                    let isCurrent = player.isPlaying && player.currentTime >= segment.start && player.currentTime < max(segment.end, segment.start + 1)
                    let flagged = meeting.highlights.contains { $0 >= segment.start - 1 && $0 <= max(segment.end, segment.start + 1) }
                    let doubtful = (segment.confidence ?? 1) < Self.doubtThreshold
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 4) {
                            Text("\(segment.speaker) · \(TimeFormat.clock(segment.start))")
                                .font(.caption.weight(.semibold)).foregroundStyle(color(for: segment.speaker))
                            if flagged { Image(systemName: "flag.fill").font(.caption2).foregroundStyle(.orange) }
                            if doubtful { Image(systemName: "questionmark.circle.fill").font(.caption2).foregroundStyle(.orange) }
                            Spacer()
                            segmentMenu(segment)
                        }
                        Button { player.seek(to: segment.start, play: true) } label: {
                            Text(Highlight.text(segment.text, query: transcriptQuery))
                                .font(readingMode ? .system(size: readingFontSize) : .body)
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.leading)
                                .underline(doubtful, color: .orange)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(10)
                    .background(isCurrent ? Theme.accentSoft : (segment.id == currentMatchID ? Color.yellow.opacity(0.18) : .clear),
                                in: RoundedRectangle(cornerRadius: 12))
                    .contextMenu { segmentActions(segment) }
                    .id(segment.id)
                }
                if !meeting.engine.isEmpty {
                    Text("Moteur : \(meeting.engine)").font(.caption2).foregroundStyle(.tertiary).padding(.top, 8)
                }
            }
            .card(padding: 10)
        }
    }

    static let doubtThreshold = 0.5

    // MARK: - Recherche dans la note, lecture, mode lecture

    private var matchingSegments: [TranscriptSegment] {
        let q = transcriptQuery.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { return [] }
        return meeting.segments.filter { $0.text.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    private var currentMatchID: UUID? {
        let matches = matchingSegments
        guard !matches.isEmpty else { return nil }
        return matches[min(matchIndex, matches.count - 1)].id
    }

    private var transcriptSearchBar: some View {
        let count = matchingSegments.count
        return HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Rechercher dans cette note", text: $transcriptQuery)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
            if !transcriptQuery.isEmpty {
                Text(count == 0 ? "0" : "\(min(matchIndex, count - 1) + 1)/\(count)")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Button { matchIndex = (matchIndex - 1 + max(count, 1)) % max(count, 1) } label: { Image(systemName: "chevron.up") }
                    .buttonStyle(.plain).disabled(count < 2).accessibilityLabel("Résultat précédent")
                Button { matchIndex = (matchIndex + 1) % max(count, 1) } label: { Image(systemName: "chevron.down") }
                    .buttonStyle(.plain).disabled(count < 2).accessibilityLabel("Résultat suivant")
                Button { transcriptQuery = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain).accessibilityLabel("Effacer la recherche")
            }
        }
        .padding(8)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
        .padding(.bottom, 6)
    }

    private func seekOrShow(_ time: Double) {
        if player.isReady {
            player.seek(to: max(0, time), play: true)
        } else if let missing = missingAudioMessage {
            copiedMessage = missing
        } else {
            tab = .transcript
        }
    }

    /// Explication quand la note n'a pas (encore) d'audio sur cet appareil ; nil si l'audio est là.
    private var missingAudioMessage: String? {
        guard meeting.micAudio == nil && meeting.systemAudio == nil, meeting.status != .processing else { return nil }
        if meeting.sourceDevice != Meeting.currentDevice {
            return "L'audio de cette note n'est pas encore arrivé de ton \(meeting.sourceDevice) par iCloud. Ouvre Résumo sur ton \(meeting.sourceDevice), en Wi-Fi, quelques minutes."
        }
        return "Aucun audio n'a été enregistré pour cette note (micro non autorisé, ou audio supprimé pour gagner de la place)."
    }

    private func readAloud() {
        var text = meeting.summary
        if !meeting.decisions.isEmpty { text += "\n" + meeting.decisions.joined(separator: ". ") }
        let summaryLanguage = AppSettings.summaryLanguage
        reader.toggle(text, language: summaryLanguage == .auto ? "fr-FR" : summaryLanguage.rawValue)
    }

    private struct ClipStart: Identifiable { let time: Double; var id: Double { time } }

    private func copy(_ text: String, message: String) {
        #if os(iOS)
        UIPasteboard.general.string = text
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
        copiedMessage = message
    }

    /// Menu « … » d'une phrase : modifier, changer d'intervenant, lire.
    private func segmentMenu(_ segment: TranscriptSegment) -> some View {
        Menu { segmentActions(segment) } label: {
            Image(systemName: "ellipsis.circle").font(.callout).foregroundStyle(.secondary)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }

    @ViewBuilder private func segmentActions(_ segment: TranscriptSegment) -> some View {
        Button { editingSegment = segment } label: { Label("Modifier le texte", systemImage: "pencil") }
        Menu {
            ForEach(speakerChoices(excluding: segment.speaker), id: \.self) { name in
                Button(name) { assign(segment, to: name) }
            }
            Button { editingSegment = segment } label: { Label("Autre nom…", systemImage: "person.badge.plus") }
        } label: { Label("Attribuer à…", systemImage: "person.2") }
        Button { player.seek(to: segment.start, play: true) } label: { Label("Lire à partir d'ici", systemImage: "play") }
        Button { addHighlight(at: segment.start) } label: { Label("Marquer ce moment", systemImage: "flag") }
        Button { clipStart = segment.start } label: { Label("Créer un extrait à partir d'ici", systemImage: "film") }
    }

    /// Intervenants proposés : ceux de la transcription, les participants saisis et « Moi ».
    private func speakerChoices(excluding current: String) -> [String] {
        var names = meeting.speakers + meeting.participants.map(\.name) + ["Moi"]
        if !AppSettings.myName.isEmpty { names.removeAll { $0 == AppSettings.myName } }
        var seen: Set<String> = [current]
        names = names.filter { seen.insert($0).inserted }
        return names
    }

    private func assign(_ segment: TranscriptSegment, to name: String) {
        meeting.segments = meeting.segments.map { s in
            var copy = s
            if copy.id == segment.id { copy.speaker = name }
            return copy
        }
        save()
    }

    private func addHighlight(at time: Double) {
        meeting.highlights = meeting.highlights + [time]
        save()
    }

    // MARK: - Participants

    @ViewBuilder private var peopleTab: some View {
        let speakers = meeting.speakers
        let total = max(1, speakers.reduce(0.0) { $0 + meeting.speakingStats(for: $1).seconds })
        VStack(alignment: .leading, spacing: 12) {
            if speakers.isEmpty {
                Text(meeting.status == .processing ? "Reconnaissance des intervenants en cours…" : "Aucune parole transcrite.")
                    .foregroundStyle(.secondary).card()
            } else {
                ForEach(speakers, id: \.self) { speaker in
                    personCard(speaker, total: total, others: speakers.filter { $0 != speaker })
                }
            }

            if !meeting.attendeeNames.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Participants prévus", systemImage: "person.2").font(.headline)
                    let people = meeting.participants
                    if people.isEmpty {
                        Text(meeting.attendeeNames.joined(separator: " · ")).foregroundStyle(.secondary)
                    } else {
                        ForEach(people) { person in
                            HStack(alignment: .firstTextBaseline) {
                                Text(person.name).font(.body.weight(.semibold))
                                if !person.role.isEmpty { Text(person.role).foregroundStyle(.secondary) }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
            }

            Button {
                Task {
                    working = "Reconnaissance des voix…"
                    errorText = nil
                    let before = Set(meeting.segments.map(\.speaker))
                    await MeetingProcessor.reidentifySpeakers(meeting, context: context)
                    working = nil
                    if let problem = SpeakerIdentifier.lastProblem {
                        copiedMessage = problem
                    } else if Set(meeting.segments.map(\.speaker)) == before {
                        copiedMessage = SpeakerIdentifier.otherParticipants(of: meeting).isEmpty
                            ? "Une seule voix a été trouvée. Ajoute d'abord les participants de la réunion (onglet Participants), puis relance : Résumo cherchera alors le bon nombre de voix."
                            : "Les voix n'ont pas changé : l'analyse n'a pas trouvé de voix différentes. Des voix proches ou un enregistrement éloigné du micro rendent la séparation difficile."
                    }
                }
            } label: { Label("Refaire la reconnaissance des voix", systemImage: "person.wave.2") }
                .buttonStyle(.bordered)
                .disabled(working != nil || meeting.micAudio == nil || meeting.segments.isEmpty)

            if let missing = missingAudioMessage {
                Label(missing, systemImage: "waveform.slash").font(.caption).foregroundStyle(.orange)
            }
            Text("Les voix sont séparées sur l'appareil (aucun envoi). L'IA propose un nom quand une personne se présente ou est appelée par son prénom ; vérifie et corrige si besoin. Donner à une voix le nom d'une autre les fusionne.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func personCard(_ speaker: String, total: Double, others: [String]) -> some View {
        let stats = meeting.speakingStats(for: speaker)
        let share = stats.seconds / total
        let suggested = meeting.aiSpeakerNames.contains(speaker)
        let first = meeting.segments.first { $0.speaker == speaker }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Text(initials(of: speaker))
                    .font(.headline).foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(color(for: speaker), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(speaker).font(.headline)
                        if suggested {
                            Label("Proposé par l'IA", systemImage: "sparkles")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Theme.accentSoft, in: Capsule())
                        }
                    }
                    let role = meeting.role(of: speaker)
                    if !role.isEmpty { Text(role).font(.subheadline).foregroundStyle(.secondary) }
                    Text("\(TimeFormat.clock(stats.seconds)) de parole · \(Int((share * 100).rounded())) % · \(stats.turns) intervention\(stats.turns > 1 ? "s" : "")")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            ProgressView(value: share).tint(color(for: speaker))
            HStack(spacing: 8) {
                if let first {
                    Button { player.seek(to: first.start, play: true) } label: { Label("Écouter", systemImage: "play.fill") }
                }
                Button { newSpeakerName = speaker; renamingSpeaker = speaker } label: { Label("Renommer", systemImage: "pencil") }
                if suggested {
                    Button {
                        meeting.aiSpeakerNames = meeting.aiSpeakerNames.filter { $0 != speaker }
                        save()
                    } label: { Label("Confirmer", systemImage: "checkmark") }
                }
                if !meeting.attendeeNames.isEmpty || !others.isEmpty {
                    Menu {
                        if !meeting.attendeeNames.isEmpty {
                            Section("C'est…") {
                                ForEach(meeting.attendeeNames.filter { $0 != speaker }, id: \.self) { name in
                                    Button(name) { meeting.renameSpeaker(speaker, to: name); save() }
                                }
                            }
                        }
                        if !others.isEmpty {
                            Section("Même personne que…") {
                                ForEach(others, id: \.self) { other in
                                    Button(other) { meeting.renameSpeaker(speaker, to: other); save() }
                                }
                            }
                        }
                    } label: { Label("Attribuer", systemImage: "person.crop.circle.badge.checkmark") }
                        .menuStyle(.button)
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .card()
    }

    private func initials(of name: String) -> String {
        if let number = name.split(separator: " ").last, name.hasPrefix("Intervenant"), Int(number) != nil { return String(number) }
        let letters = name.split(separator: " ").prefix(2).compactMap { $0.first }
        return letters.isEmpty ? "?" : String(letters).uppercased()
    }

    // MARK: - Traduction

    private var translationTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Picker("Traduire en", selection: $translationTarget) {
                    ForEach(MeetingLanguage.outputChoices) { Text("\($0.flag) \($0.label)").tag($0) }
                }
                .fixedSize()
                Spacer()
                Button { startTranslation() } label: { Label("Traduire", systemImage: "translate") }
                    .buttonStyle(.borderedProminent).tint(Theme.accent)
                    .disabled(meeting.segments.isEmpty || working != nil)
            }
            Text("Traduction sur l'appareil (Apple). Au premier usage, le système peut proposer de télécharger la langue.")
                .font(.caption).foregroundStyle(.secondary)
            if !meeting.translatedText.isEmpty {
                Divider()
                Text(meeting.translatedText).textSelection(.enabled)
            }
        }
        .card()
    }

    // MARK: - Lecteur

    private var playerBar: some View {
        VStack(spacing: 6) {
            Slider(value: Binding(get: { player.currentTime }, set: { player.seek(to: $0) }), in: 0...max(player.duration, 1))
                .tint(Theme.accent)
            HStack {
                Text(TimeFormat.clock(player.currentTime)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Spacer()
                Button { player.skip(-15) } label: { Image(systemName: "gobackward.15").font(.title3) }
                    .accessibilityLabel("Reculer de 15 secondes")
                Button { player.togglePlay() } label: {
                    Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 40)).foregroundStyle(Theme.accent)
                }
                .padding(.horizontal, 18)
                .accessibilityLabel(player.isPlaying ? "Pause" : "Lecture")
                Button { player.skip(15) } label: { Image(systemName: "goforward.15").font(.title3) }
                    .accessibilityLabel("Avancer de 15 secondes")
                Spacer()
                Menu {
                    Picker("Vitesse", selection: Binding(get: { player.rate }, set: { player.rate = $0 })) {
                        ForEach([Float(0.75), 1, 1.25, 1.5, 1.75, 2], id: \.self) { r in
                            Text(r == 1 ? "Normale" : "×\(r.formatted(.number.precision(.fractionLength(0...2))))").tag(r)
                        }
                    }
                    Toggle("Sauter les silences", isOn: Binding(get: { player.skipSilences }, set: { player.skipSilences = $0 }))
                } label: {
                    Text(player.rate == 1 ? "×1" : "×\(player.rate.formatted(.number.precision(.fractionLength(0...2))))")
                        .font(.caption.weight(.bold).monospacedDigit())
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(player.skipSilences ? Theme.accent.opacity(0.2) : Color.secondary.opacity(0.15), in: Capsule())
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                Text(TimeFormat.clock(player.duration)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    // MARK: - Barre d'outils

    @ToolbarContentBuilder private var toolbarContent: some ToolbarContent {
        ToolbarItem {
            Menu {
                let snap = Redactor.forSharing(meeting.snapshot)
                if AppSettings.redactSharing {
                    Text("Données sensibles masquées (téléphones, IBAN, e-mails…)")
                }
                ShareLink(item: PDFExport(snapshot: snap), preview: SharePreview("\(snap.title).pdf")) { Label("PDF", systemImage: "doc.richtext") }
                ShareLink(item: MarkdownExport(snapshot: snap), preview: SharePreview("\(snap.title).md")) { Label("Markdown", systemImage: "number") }
                ShareLink(item: TextExport(snapshot: snap), preview: SharePreview("\(snap.title).txt")) { Label("Texte", systemImage: "doc.plaintext") }
                ShareLink(item: WordExport(snapshot: snap), preview: SharePreview("\(snap.title).docx")) { Label("Word (.docx)", systemImage: "doc.text") }
                Divider()
                Button { copy(Exporter.markdown(snap), message: "Copié : colle-le dans une page Notion, la mise en forme est conservée.") } label: {
                    Label("Copier pour Notion", systemImage: "doc.on.clipboard")
                }
                Text("Google Docs : exporte en Word puis Fichier › Importer.")
            } label: { Label("Exporter", systemImage: "square.and.arrow.up") }
        }
        ToolbarItem {
            Menu {
                Menu("Retranscrire en…") {
                    ForEach(MeetingLanguage.allCases) { lang in
                        Button("\(lang.flag) \(lang.label)") { Task { await retranscribe(lang) } }
                    }
                }
                .disabled(meeting.micAudio == nil || working != nil)
                Divider()
                Button { showRecap = true } label: { Label("Envoyer le compte rendu aux participants", systemImage: "envelope") }
                Button { showShareNote = true } label: { Label("Envoyer la note à un proche (Résumo)", systemImage: "person.2.wave.2") }
                Button { showMindMap = true } label: { Label("Carte mentale", systemImage: "point.3.connected.trianglepath.dotted") }
                ListenButton(text: meeting.summary, id: "note-\(meeting.id)")
                Button { showFollowUp = true } label: { Label("Planifier la réunion de suivi", systemImage: "calendar.badge.plus") }
                Button { clipStart = player.currentTime } label: { Label("Créer un extrait à partager", systemImage: "film") }
                    .disabled(meeting.micAudio == nil && meeting.systemAudio == nil)
                Button {
                    if let url = PrivateLink.url(for: meeting) {
                        copy(url.absoluteString, message: "Lien copié. Il ne s'ouvre que sur ton site privé, connecté à ton iCloud.")
                    } else {
                        copiedMessage = "Indique d'abord l'adresse de ton site privé dans Réglages › Partage."
                    }
                } label: { Label("Copier le lien privé", systemImage: "link") }
                Divider()
                Toggle(isOn: $readingMode) { Label("Mode lecture", systemImage: "textformat.size") }
                if readingMode {
                    Menu("Taille du texte") {
                        ForEach([15.0, 17, 19, 22, 26], id: \.self) { size in
                            Button { readingFontSize = size } label: {
                                Label("\(Int(size)) pt", systemImage: readingFontSize == size ? "checkmark" : "textformat")
                            }
                        }
                    }
                }
                Button {
                    Task {
                        let report = await AudioDiagnostic.report(for: meeting)
                        let player = player.isReady ? "Lecteur : prêt, \(Int(player.duration)) s" : "Lecteur : non chargé"
                        copiedMessage = report + "\n" + player
                    }
                } label: { Label("Diagnostic de l'audio", systemImage: "stethoscope") }
                Button { meeting.isArchived.toggle(); save(); SpotlightIndex.index(meeting) } label: {
                    Label(meeting.isArchived ? "Sortir des archives" : "Archiver", systemImage: meeting.isArchived ? "tray.and.arrow.up" : "archivebox")
                }
                Divider()
                Button { meeting.isLocked.toggle(); save(); SpotlightIndex.index(meeting) } label: {
                    Label(meeting.isLocked ? "Ne plus verrouiller" : "Verrouiller (Face ID)", systemImage: meeting.isLocked ? "lock.open" : "lock")
                }
                Button(role: .destructive) { confirmDelete = true } label: { Label("Mettre à la corbeille", systemImage: "trash") }
            } label: { Label("Plus", systemImage: "ellipsis.circle") }
        }
    }

    // MARK: - Actions

    private var currentFolder: Folder? { folders.first { $0.id.uuidString == meeting.folderID } }

    private func save() { try? context.save() }

    private func textNear(_ time: Double) -> String {
        let segments = meeting.segments
        let match = segments.last { $0.start <= time + 1 } ?? segments.first
        return match?.text ?? "Moment marqué"
    }

    private func toggle(_ item: ActionItem) {
        var items = meeting.actionItems
        guard let i = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[i].done.toggle()
        RemindersService.shared.setCompleted(items[i].reminderID, done: items[i].done)
        meeting.actionItems = items
        save()
    }

    private func runSummary(template: SummaryTemplate? = nil, useDefault: Bool = true) async {
        working = template.map { "Résumé « \($0.name) »…" } ?? "Résumé en cours…"
        errorText = nil
        do {
            try await MeetingProcessor.summarize(meeting, template: template, useDefault: useDefault)
            meeting.errorMessage = ""
            save()
        } catch { errorText = error.localizedDescription }
        working = nil
    }

    private func retranscribe(_ language: MeetingLanguage) async {
        working = "Nouvelle transcription (\(language.label))…"
        errorText = nil
        player.tearDown()
        await MeetingProcessor.retranscribe(meeting, language: language, context: context)
        await player.load(meeting)
        working = nil
    }

    private func startTranslation() {
        errorText = nil
        let source = meeting.language.translationLanguage
        let target = Locale.Language(identifier: translationTarget.whisperCode ?? "fr")
        if translationConfig?.source == source && translationConfig?.target == target {
            translationConfig?.invalidate()
        } else {
            translationConfig = TranslationSession.Configuration(source: source, target: target)
        }
    }

    private func translate(with session: TranslationSession) async {
        working = "Traduction…"
        defer { working = nil }
        let segments = meeting.segments
        let requests = segments.map { TranslationSession.Request(sourceText: $0.text, clientIdentifier: $0.id.uuidString) }
        do {
            let responses = try await session.translations(from: requests)
            let byID = Dictionary(responses.compactMap { r in r.clientIdentifier.map { ($0, r.targetText) } }, uniquingKeysWith: { a, _ in a })
            meeting.translatedText = segments.map { "\($0.speaker) : \(byID[$0.id.uuidString] ?? $0.text)" }.joined(separator: "\n")
            meeting.translatedLanguage = translationTarget.rawValue
            save()
        } catch {
            errorText = "Traduction impossible : \(error.localizedDescription)"
        }
    }

    private func color(for speaker: String) -> Color {
        let palette: [Color] = [Theme.accent, .teal, .orange, .pink, .purple, .blue]
        let index = meeting.speakers.firstIndex(of: speaker) ?? 0
        return palette[index % palette.count]
    }
}

// MARK: - Tâches

/// Ligne de tâche : case à cocher, texte, responsable, échéance, cloche si rappel.
struct TaskRow: View {
    let item: ActionItem
    var noteTitle: String? = nil
    let onToggle: () -> Void
    let onTap: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Button(action: onToggle) {
                Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(item.done ? .green : .secondary)
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.task).strikethrough(item.done).foregroundStyle(item.done ? .secondary : .primary)
                HStack(spacing: 6) {
                    if let due = item.dueDate {
                        Label(due.formatted(.dateTime.weekday(.abbreviated).day().month().hour().minute()), systemImage: "calendar")
                            .foregroundStyle(!item.done && due < Date() ? .red : .secondary)
                    } else if !item.due.isEmpty {
                        Label(item.due, systemImage: "calendar").foregroundStyle(.secondary)
                    }
                    if !item.owner.isEmpty { Label(item.owner, systemImage: "person").foregroundStyle(.secondary) }
                    if item.hasReminder { Image(systemName: "bell.fill").foregroundStyle(.orange) }
                }
                .font(.caption)
                if let noteTitle { Text(noteTitle).font(.caption2).foregroundStyle(.tertiary).lineLimit(1) }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
    }
}

/// Création / modification d'une tâche, avec échéance et rappel.
struct TaskEditor: View {
    @Bindable var meeting: Meeting
    let item: ActionItem?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var task = ""
    @State private var owner = ""
    @State private var hasDate = false
    @State private var date = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Tâche", text: $task, axis: .vertical)
                    TextField("Responsable (facultatif)", text: $owner)
                }
                Section {
                    Toggle("Échéance", isOn: $hasDate)
                    if hasDate { DatePicker("Date", selection: $date) }
                } footer: {
                    if let item, item.hasReminder {
                        Text("Un rappel existe déjà dans l'app Rappels.")
                    } else {
                        Text("Avec une échéance, la tâche peut devenir un rappel Apple, avec une alerte.")
                    }
                }
                if let errorText { Section { Text(errorText).foregroundStyle(.orange) } }
                if let item {
                    Section {
                        Button(role: .destructive) {
                            RemindersService.shared.remove(item.reminderID)
                            meeting.actionItems = meeting.actionItems.filter { $0.id != item.id }
                            try? context.save()
                            dismiss()
                        } label: { Label("Supprimer la tâche", systemImage: "trash") }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(item == nil ? "Nouvelle tâche" : "Tâche")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Menu {
                        Button("Enregistrer") { Task { await save(addReminder: false) } }
                        Button { Task { await save(addReminder: true) } } label: { Label("Enregistrer + rappel", systemImage: "bell") }
                            .disabled(!hasDate || item?.hasReminder == true)
                    } label: { Text("OK").bold() } primaryAction: {
                        Task { await save(addReminder: hasDate && item?.hasReminder != true && AppSettings.autoReminders) }
                    }
                    .disabled(task.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                guard let item else { return }
                task = item.task
                owner = item.owner
                if let due = item.dueDate { hasDate = true; date = due }
            }
        }
        #if os(macOS)
        .frame(minWidth: 400, minHeight: 360)
        #endif
    }

    private func save(addReminder: Bool) async {
        var items = meeting.actionItems
        var edited = item ?? ActionItem(task: "")
        edited.task = task.trimmingCharacters(in: .whitespacesAndNewlines)
        edited.owner = owner
        edited.dueDate = hasDate ? date : nil
        if addReminder {
            do { edited.reminderID = try await RemindersService.shared.add(edited, noteTitle: meeting.title) } catch {
                errorText = error.localizedDescription
                return
            }
        }
        if let index = items.firstIndex(where: { $0.id == edited.id }) { items[index] = edited } else { items.append(edited) }
        meeting.actionItems = items
        try? context.save()
        dismiss()
    }
}

/// Modifier une phrase de la transcription : texte et intervenant.
struct SegmentEditor: View {
    @State var segment: TranscriptSegment
    let choices: [String]
    let onSave: (TranscriptSegment) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Intervenant") {
                    Picker("Qui parle", selection: $segment.speaker) {
                        ForEach(Array(Set(choices + [segment.speaker])).sorted(), id: \.self) { Text($0).tag($0) }
                    }
                    TextField("Ou un autre nom", text: $segment.speaker)
                }
                Section("Texte") {
                    TextField("Texte", text: $segment.text, axis: .vertical).lineLimit(3...12)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Modifier la phrase")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") {
                        // Une phrase corrigée à la main n'est plus « douteuse ».
                        segment.confidence = nil
                        segment.speaker = segment.speaker.trimmingCharacters(in: .whitespacesAndNewlines)
                        onSave(segment)
                        dismiss()
                    }
                    .disabled(segment.speaker.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 360)
        #endif
    }
}

/// Suivi des engagements (#12) : tâches encore ouvertes, promises lors de réunions précédentes
/// par les personnes présentes dans celle-ci.
struct CommitmentsCard: View {
    let meeting: Meeting
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Meeting> { $0.deletedAt == nil }, sort: \Meeting.createdAt, order: .reverse)
    private var notes: [Meeting]

    var body: some View {
        let people = meeting.attendeeNames + meeting.speakers
        let open = Commitments.open(for: people, before: meeting.createdAt, in: notes, excluding: meeting.id).prefix(8)
        if !open.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Label("Engagements en cours", systemImage: "arrow.triangle.2.circlepath").font(.headline).foregroundStyle(.teal)
                Text("Promis lors de réunions précédentes avec ces personnes, pas encore faits.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(Array(open), id: \.task.id) { entry in
                    HStack(alignment: .top, spacing: 10) {
                        Button {
                            var items = entry.note.actionItems
                            if let i = items.firstIndex(where: { $0.id == entry.task.id }) { items[i].done = true }
                            entry.note.actionItems = items
                            try? context.save()
                        } label: { Image(systemName: "circle").font(.title3).foregroundStyle(.secondary) }
                        .buttonStyle(.plain)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.task.task)
                            Text("\(entry.task.owner) · « \(entry.note.title) », \(entry.note.createdAt.formatted(date: .abbreviated, time: .omitted))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .card()
        }
    }
}

/// Notes écrites et photos prises pendant l'enregistrement (#3), avec le texte lu sur les photos.
struct TimedNotesCard: View {
    let meeting: Meeting
    let onPlay: (Double) -> Void
    @State private var zoomed: Int?

    var body: some View {
        let photos = meeting.photos
        VStack(alignment: .leading, spacing: 10) {
            Label("Notes et photos", systemImage: "note.text").font(.headline).foregroundStyle(.indigo)
            ForEach(meeting.timedNotes) { note in
                HStack(alignment: .top, spacing: 10) {
                    Button { onPlay(note.time) } label: {
                        Text(TimeFormat.clock(note.time)).font(.caption.monospacedDigit().weight(.semibold))
                            .padding(.horizontal, 6).padding(.vertical, 3)
                            .background(.indigo.opacity(0.15), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    VStack(alignment: .leading, spacing: 6) {
                        if let index = note.photoIndex, index < photos.count, let image = PlatformImage.from(photos[index]) {
                            Button { zoomed = index } label: {
                                image.resizable().scaledToFit().frame(maxHeight: 180)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                            }
                            .buttonStyle(.plain)
                        }
                        if !note.text.isEmpty { Text(note.text) }
                        if !note.ocrText.isEmpty {
                            Text(note.ocrText).font(.caption).foregroundStyle(.secondary).textSelection(.enabled).lineLimit(6)
                        }
                    }
                }
            }
        }
        .card()
        .sheet(item: Binding(get: { zoomed.map { ZoomIndex(id: $0) } }, set: { zoomed = $0?.id })) { item in
            SheetContainer(close: "OK", content:
                ScrollView {
                    if item.id < photos.count, let image = PlatformImage.from(photos[item.id]) {
                        image.resizable().scaledToFit().padding()
                    }
                }
                .navigationTitle("Photo"))
        }
    }

    private struct ZoomIndex: Identifiable { let id: Int }
}

/// Image SwiftUI à partir de données JPEG/PNG, sur iPhone comme sur Mac.
enum PlatformImage {
    static func from(_ data: Data) -> Image? {
        #if os(iOS)
        UIImage(data: data).map { Image(uiImage: $0) }
        #else
        NSImage(data: data).map { Image(nsImage: $0) }
        #endif
    }
}
