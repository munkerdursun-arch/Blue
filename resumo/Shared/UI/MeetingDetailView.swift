import SwiftData
import SwiftUI
import Translation

/// Fiche d'une réunion : résumé, tâches, transcription, traduction, lecture, export.
struct MeetingDetailView: View {
    @Bindable var meeting: Meeting
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    enum Tab: String, CaseIterable { case summary = "Résumé", transcript = "Transcription", translation = "Traduction" }
    @State private var tab: Tab = .summary
    @State private var player = AudioPlayer()
    @State private var working: String?
    @State private var errorText: String?
    @State private var renamingSpeaker: String?
    @State private var newSpeakerName = ""
    @State private var confirmDelete = false
    @State private var newTask = ""

    // Traduction (framework Translation d'Apple, sur l'appareil)
    @State private var translationTarget: MeetingLanguage = .french
    @State private var translationConfig: TranslationSession.Configuration?

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    if meeting.status == .processing {
                        Banner(text: "Traitement en cours… (transcription, résumé)", systemImage: "hourglass", tint: .blue)
                    }
                    if meeting.status == .failed, !meeting.errorMessage.isEmpty {
                        Banner(text: meeting.errorMessage, systemImage: "exclamationmark.triangle")
                    }
                    if let errorText { Banner(text: errorText, systemImage: "exclamationmark.triangle") }
                    if let working { HStack { ProgressView(); Text(working) }.font(.callout) }

                    Picker("Vue", selection: $tab) {
                        ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()

                    switch tab {
                    case .summary: summarySection
                    case .transcript: transcriptSection
                    case .translation: translationSection
                    }
                }
                .padding()
                .frame(maxWidth: 820, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            if player.isReady { playerBar }
        }
        .navigationTitle(meeting.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar { toolbarContent }
        .task(id: meeting.id) { await player.load(meeting) }
        .onDisappear { player.tearDown() }
        .translationTask(translationConfig) { session in
            await translate(with: session)
        }
        .alert("Renommer l'intervenant", isPresented: Binding(get: { renamingSpeaker != nil }, set: { if !$0 { renamingSpeaker = nil } })) {
            TextField("Nom", text: $newSpeakerName)
            Button("Renommer") {
                if let old = renamingSpeaker { meeting.renameSpeaker(old, to: newSpeakerName); save() }
                renamingSpeaker = nil
            }
            Button("Annuler", role: .cancel) { renamingSpeaker = nil }
        }
        .confirmationDialog("Supprimer cette réunion ?", isPresented: $confirmDelete) {
            Button("Supprimer", role: .destructive) {
                player.tearDown()
                context.delete(meeting)
                save()
                dismiss()
            }
        } message: {
            Text("Elle sera supprimée de tous tes appareils (iCloud).")
        }
    }

    // MARK: - En-tête

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Titre", text: Binding(get: { meeting.title }, set: { meeting.title = $0; meeting.autoTitle = false }))
                .font(.title2.weight(.semibold))
                .textFieldStyle(.plain)
                .onSubmit(save)
            HStack(spacing: 8) {
                Label { Text(meeting.createdAt, format: .dateTime.weekday(.wide).day().month().hour().minute()) } icon: { Image(systemName: "calendar") }
                Label(TimeFormat.duration(meeting.duration), systemImage: "clock")
                Text("\(meeting.language.flag) \(meeting.language.label)")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            TextField("Participants", text: $meeting.attendees)
                .font(.callout)
                .textFieldStyle(.plain)
                .foregroundStyle(.secondary)
                .onSubmit(save)
        }
    }

    // MARK: - Résumé

    @ViewBuilder private var summarySection: some View {
        if meeting.summary.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Pas encore de résumé.").foregroundStyle(.secondary)
                if let reason = Summarizer.unavailableReason {
                    Banner(text: reason)
                } else {
                    Button { Task { await runSummary() } } label: { Label("Générer le résumé", systemImage: "sparkles") }
                        .buttonStyle(.borderedProminent)
                        .disabled(meeting.segments.isEmpty || working != nil)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 18) {
                Text(meeting.summary).textSelection(.enabled)

                if !meeting.keyPoints.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Points clés").font(.headline)
                        ForEach(meeting.keyPoints, id: \.self) { point in
                            Label(point, systemImage: "circle.fill")
                                .labelStyle(BulletLabelStyle())
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Tâches").font(.headline)
                    ForEach(meeting.actionItems) { item in
                        HStack(alignment: .top) {
                            Button { toggle(item) } label: {
                                Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(item.done ? .green : .secondary)
                            }
                            .buttonStyle(.plain)
                            VStack(alignment: .leading) {
                                Text(item.task).strikethrough(item.done)
                                if !item.owner.isEmpty || !item.due.isEmpty {
                                    Text([item.owner, item.due].filter { !$0.isEmpty }.joined(separator: " · "))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    HStack {
                        TextField("Ajouter une tâche", text: $newTask).onSubmit(addTask)
                        Button("Ajouter", action: addTask).disabled(newTask.isEmpty)
                    }
                    .font(.callout)
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("E-mail de compte rendu").font(.headline)
                        Spacer()
                        Button { Task { await runEmail() } } label: {
                            Label(meeting.followUpEmail.isEmpty ? "Rédiger" : "Refaire", systemImage: "envelope")
                        }
                        .disabled(working != nil || Summarizer.unavailableReason != nil)
                    }
                    if !meeting.followUpEmail.isEmpty {
                        Text(meeting.followUpEmail)
                            .textSelection(.enabled)
                            .padding(10)
                            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                        ShareLink(item: meeting.followUpEmail) { Label("Partager l'e-mail", systemImage: "square.and.arrow.up") }
                    }
                }

                Button { Task { await runSummary() } } label: { Label("Refaire le résumé", systemImage: "arrow.clockwise") }
                    .disabled(working != nil || Summarizer.unavailableReason != nil)
                    .font(.callout)
            }
        }
    }

    // MARK: - Transcription

    @ViewBuilder private var transcriptSection: some View {
        let segments = meeting.segments
        if segments.isEmpty {
            Text(meeting.status == .processing ? "Transcription en cours…" : "Aucune parole transcrite.")
                .foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                if meeting.speakers.count > 0 {
                    HStack {
                        Text("Intervenants :").font(.caption).foregroundStyle(.secondary)
                        ForEach(meeting.speakers, id: \.self) { speaker in
                            Button(speaker) { newSpeakerName = speaker; renamingSpeaker = speaker }
                                .font(.caption)
                                .buttonStyle(.bordered)
                        }
                    }
                    .padding(.bottom, 6)
                }
                ForEach(segments) { segment in
                    let isCurrent = player.isPlaying && player.currentTime >= segment.start && player.currentTime < max(segment.end, segment.start + 1)
                    Button { player.seek(to: segment.start, play: true) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(segment.speaker) · \(TimeFormat.clock(segment.start))")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(color(for: segment.speaker))
                            Text(segment.text)
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.leading)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .background(isCurrent ? Color.accentColor.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                }
                if !meeting.engine.isEmpty {
                    Text("Moteur : \(meeting.engine)").font(.caption2).foregroundStyle(.tertiary).padding(.top, 8)
                }
            }
        }
    }

    // MARK: - Traduction

    private var translationSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Picker("Traduire en", selection: $translationTarget) {
                    ForEach(MeetingLanguage.outputChoices) { Text("\($0.flag) \($0.label)").tag($0) }
                }
                .fixedSize()
                Button { startTranslation() } label: { Label("Traduire", systemImage: "translate") }
                    .buttonStyle(.borderedProminent)
                    .disabled(meeting.segments.isEmpty || working != nil)
            }
            Text("Traduction sur l'appareil (Apple). Au premier usage, iOS/macOS peut proposer de télécharger la langue.")
                .font(.caption).foregroundStyle(.secondary)
            if !meeting.translatedText.isEmpty {
                Text(meeting.translatedText).textSelection(.enabled)
            }
        }
    }

    // MARK: - Lecteur

    private var playerBar: some View {
        HStack(spacing: 14) {
            Button { player.skip(-15) } label: { Image(systemName: "gobackward.15") }
            Button { player.togglePlay() } label: {
                Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill").font(.title)
            }
            Button { player.skip(15) } label: { Image(systemName: "goforward.15") }
            Slider(value: Binding(get: { player.currentTime }, set: { player.seek(to: $0) }), in: 0...max(player.duration, 1))
            Text("\(TimeFormat.clock(player.currentTime)) / \(TimeFormat.clock(player.duration))")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(.bar)
    }

    // MARK: - Barre d'outils

    @ToolbarContentBuilder private var toolbarContent: some ToolbarContent {
        ToolbarItem {
            Menu {
                let snap = meeting.snapshot
                ShareLink(item: PDFExport(snapshot: snap), preview: SharePreview("\(snap.title).pdf")) { Label("PDF", systemImage: "doc.richtext") }
                ShareLink(item: MarkdownExport(snapshot: snap), preview: SharePreview("\(snap.title).md")) { Label("Markdown", systemImage: "number") }
                ShareLink(item: TextExport(snapshot: snap), preview: SharePreview("\(snap.title).txt")) { Label("Texte", systemImage: "doc.plaintext") }
            } label: {
                Label("Exporter", systemImage: "square.and.arrow.up")
            }
        }
        ToolbarItem {
            Menu {
                Menu("Retranscrire en…") {
                    ForEach(MeetingLanguage.allCases) { lang in
                        Button("\(lang.flag) \(lang.label)") { Task { await retranscribe(lang) } }
                    }
                }
                .disabled(meeting.micAudio == nil || working != nil)
                Button(role: .destructive) { confirmDelete = true } label: { Label("Supprimer", systemImage: "trash") }
            } label: {
                Label("Plus", systemImage: "ellipsis.circle")
            }
        }
    }

    // MARK: - Actions

    private func save() { try? context.save() }

    private func toggle(_ item: ActionItem) {
        var items = meeting.actionItems
        if let i = items.firstIndex(where: { $0.id == item.id }) { items[i].done.toggle() }
        meeting.actionItems = items
        save()
    }

    private func addTask() {
        let text = newTask.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        meeting.actionItems.append(ActionItem(task: text))
        newTask = ""
        save()
    }

    private func runSummary() async {
        working = "Résumé avec Apple Intelligence…"
        errorText = nil
        do { try await MeetingProcessor.summarize(meeting); save() } catch { errorText = error.localizedDescription }
        working = nil
    }

    private func runEmail() async {
        working = "Rédaction de l'e-mail…"
        errorText = nil
        do {
            meeting.followUpEmail = try await Summarizer.followUpEmail(for: meeting.snapshot, language: AppSettings.summaryLanguage)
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
            translationConfig?.invalidate()   // relancer la même traduction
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
        let palette: [Color] = [.blue, .purple, .teal, .orange, .pink, .indigo]
        let index = meeting.speakers.firstIndex(of: speaker) ?? 0
        return palette[index % palette.count]
    }
}

/// Puce discrète pour les listes.
struct BulletLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            configuration.icon.font(.system(size: 5)).foregroundStyle(.secondary)
            configuration.title
        }
    }
}
