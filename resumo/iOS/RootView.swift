import Combine
import CoreSpotlight
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Racine iPhone : 5 onglets (Bibliothèque, Tâches, Assistant, Stats, Réglages)
/// et la barre flottante « ● Enregistrer | Importer ».
struct RootView: View {
    enum TabID: Hashable { case library, tasks, assistant, stats, settings }

    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query(filter: #Predicate<Meeting> { $0.deletedAt == nil }, sort: \Meeting.createdAt, order: .reverse) private var meetings: [Meeting]

    @State private var openMessage: String?
    @State private var recorder = RecordingController.shared
    @State private var router = AppRouter.shared
    @State private var tab: TabID = .library
    @State private var libraryPath = NavigationPath()
    @State private var showDictation = false
    @State private var dictationAutoStart = false
    @State private var showImporter = false
    @State private var importing = false
    @State private var showOnboarding = !UserDefaults.standard.bool(forKey: "onboarded")

    var body: some View {
        TabView(selection: $tab) {
            Tab("Bibliothèque", systemImage: "books.vertical.fill", value: TabID.library) {
                NavigationStack(path: $libraryPath) {
                    LibraryView()
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button { dictationAutoStart = false; showDictation = true } label: {
                                    Label("Dicter un texte", systemImage: "text.bubble")
                                }
                            }
                        }
                }
            }
            Tab("Tâches", systemImage: "checklist", value: TabID.tasks) {
                NavigationStack { TasksView() }
            }
            .badge(openTasks)
            Tab("Assistant", systemImage: "sparkles", value: TabID.assistant) {
                NavigationStack { AssistantView() }
            }
            Tab("Stats", systemImage: "chart.bar.fill", value: TabID.stats) {
                NavigationStack { StatsView() }
            }
            Tab("Réglages", systemImage: "gearshape.fill", value: TabID.settings) {
                NavigationStack { SettingsView().navigationTitle("Réglages") }
            }
        }
        .tint(Theme.accent)
        .overlay(alignment: .bottom) {
            if tab != .settings && tab != .assistant {
                RecordPill(importing: importing,
                           onRecord: { recorder.requestSetup() },
                           onImport: { showImporter = true })
                    .padding(.bottom, 62)
                    .disabled(recorder.isBusy || importing)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: tab)
        .tabViewStyle(.sidebarAdaptable)   // iPad : barre latérale ; iPhone : onglets
        .overlay {
            if AppLock.shared.needsAppUnlock { LockScreen().transition(.opacity) }
        }
        .task {
            WatchBridge.shared.activate()
            RecoveryStore.recover(context: ModelStore.shared.mainContext)
            Maintenance.run(context: ModelStore.shared.mainContext)
            await MeetingProcessor.recoverInterrupted(context: ModelStore.shared.mainContext)
            CloudSettingsSync.start()
            SyncMonitor.shared.start()
            ScheduledRecordings.startMonitoring()
            SpotlightIndex.reindexAll(context: ModelStore.shared.mainContext)
            await SiriBridge.reindex()
        }
        .onContinueUserActivity(CSSearchableItemActionType) { activity in
            if let id = SpotlightIndex.noteID(from: activity) { router.openNoteID = id }
        }
        .onChange(of: router.openNoteID) { _, id in
            guard let id, let note = meetings.first(where: { $0.id == id }) else { return }
            router.openNoteID = nil
            tab = .library
            libraryPath = NavigationPath()
            libraryPath.append(note)
        }
        .sheet(isPresented: Binding(get: { recorder.showSetup }, set: { recorder.showSetup = $0 })) {
            RecordingSetupView()
        }
        .alert("Enregistrement impossible",
               isPresented: Binding(get: { recorder.startFailure != nil }, set: { if !$0 { recorder.startFailure = nil } })) {
            Button("OK", role: .cancel) { recorder.startFailure = nil }
        } message: {
            Text(recorder.startFailure ?? "")
        }
        .fullScreenCover(isPresented: Binding(get: { recorder.isBusy }, set: { _ in })) {
            RecordingView()
        }
        .onChange(of: recorder.isBusy) { _, busy in
            // À la fin du traitement, ouvrir la note qui vient d'être créée.
            if !busy, let id = recorder.lastMeetingID, let meeting = meetings.first(where: { $0.id == id }) {
                tab = .library
                libraryPath = NavigationPath()
                libraryPath.append(meeting)
            }
        }
        .sheet(isPresented: Binding(get: { router.showWeekReview }, set: { router.showWeekReview = $0 })) {
            WeekReviewView()
        }
        .sheet(isPresented: Binding(get: { router.showCombine }, set: { router.showCombine = $0 })) {
            CombineNotesView()
        }
        .onChange(of: openTasks) { _, _ in WidgetSync.publish(meetings) }
        .sheet(isPresented: $showDictation) {
            DictationView(autoStart: dictationAutoStart)
                .presentationDetents([.medium])
        }
        .sheet(isPresented: $showOnboarding) {
            OnboardingView { showOnboarding = false }
                .interactiveDismissDisabled()
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.audio, .movie, .mpeg4Audio]) { result in
            guard case .success(let url) = result else { return }
            importing = true
            Task {
                await MeetingProcessor.importFile(url, language: AppSettings.meetingLanguage, context: context)
                importing = false
            }
        }
        .onOpenURL { url in
            // Fichier reçu (« Ouvrir dans Résumo ») : note partagée ou audio à transcrire.
            if url.isFileURL {
                Task { openMessage = SharedNoteFile.message(await SharedNoteFile.open(url, context: context)) }
                return
            }
            switch url.host() {
            case "record":
                let prepared = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
                    .first { $0.name == "prepared" }?.value.flatMap(UUID.init(uuidString:))
                Task { if let prepared { await recorder.startPrepared(id: prepared) } else { await recorder.start() } }
            case "dictate": dictationAutoStart = true; showDictation = true
            case "tasks": tab = .tasks
            case "stop": Task { await recorder.stop() }
            case "mark": recorder.addHighlight()
            default: break
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .resumoPendingAction)) { _ in handlePendingAction() }
        .alert("Résumo", isPresented: Binding(get: { openMessage != nil }, set: { if !$0 { openMessage = nil } })) {
            Button("OK", role: .cancel) { openMessage = nil }
        } message: { Text(openMessage ?? "") }
        .onChange(of: recorder.isRecording) { _, recording in WatchBridge.shared.publish(recording: recording) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { AppLock.shared.didEnterBackground() }
            guard phase == .active else { return }
            AppLock.shared.willEnterForeground()
            handlePendingAction()
            WidgetSync.refresh(context: context)
            Task { await CalendarService.shared.scheduleReminders() }
        }
    }

    private var openTasks: Int { meetings.reduce(0) { $0 + $1.openTaskCount } }

    private func handlePendingAction() {
        switch PendingAction.consume() {
        case .recordMeeting: Task { await recorder.start() }
        case .stopMeeting: Task { await recorder.stop() }
        case .dictate: dictationAutoStart = true; showDictation = true
        case .weekReview: router.showWeekReview = true
        case .markMoment: recorder.addHighlight()
        case .nextAgendaPoint: recorder.nextAgendaItem()
        case .briefing: SpeechReader.shared.toggle(MorningBriefing.text(), id: "briefing")
        case nil: break
        }
    }
}

/// Barre flottante « ● Enregistrer | Importer ».
struct RecordPill: View {
    var importing = false
    let onRecord: () -> Void
    let onImport: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onRecord) {
                HStack(spacing: 8) {
                    Circle().fill(Theme.record).frame(width: 12, height: 12)
                    Text("Enregistrer").font(.headline)
                }
                .padding(.leading, 22).padding(.trailing, 18).padding(.vertical, 14)
            }
            .accessibilityLabel("Enregistrer une note")
            Rectangle().fill(.white.opacity(0.3)).frame(width: 1, height: 24)
            Button(action: onImport) {
                HStack(spacing: 6) {
                    if importing { ProgressView().tint(.white).controlSize(.small) } else { Image(systemName: "square.and.arrow.down") }
                    Text(importing ? "Import…" : "Importer").font(.headline)
                }
                .padding(.leading, 18).padding(.trailing, 22).padding(.vertical, 14)
            }
            .accessibilityLabel("Importer un fichier audio")
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .background(Theme.accent, in: Capsule())
        .shadow(color: Theme.accent.opacity(0.35), radius: 14, y: 6)
    }
}

/// Premier lancement : autorisations micro, notifications, calendrier, rappels.
struct OnboardingView: View {
    let onDone: () -> Void
    @State private var working = false

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Spacer()
            IconBadge(symbol: "waveform", size: 64)
            Text("Bienvenue dans Résumo").font(.largeTitle.weight(.bold))
            VStack(alignment: .leading, spacing: 14) {
                feature("mic.fill", "Enregistre tout", "Réunions, idées, cours, appels : transcrits sur ton iPhone.")
                feature("sparkles", "Résumés et formats", "Compte rendu, e-mail, article, fiche… en un geste.")
                feature("folder.fill", "Rangé tout seul", "Catégories, tags et dossiers choisis par l'IA.")
                feature("bell.fill", "Rappels intelligents", "Les tâches datées deviennent des rappels Apple.")
                feature("lock.fill", "Privé", "Rien ne quitte tes appareils, à part ta synchro iCloud.")
            }
            Spacer()
            Button {
                working = true
                Task {
                    _ = await Permissions.microphone()
                    await NotificationService.shared.requestAuthorization()
                    _ = await CalendarService.shared.requestAccess()
                    if AppSettings.autoReminders { _ = await RemindersService.shared.requestAccess() }
                    await CalendarService.shared.scheduleReminders()
                    UserDefaults.standard.set(true, forKey: "onboarded")
                    working = false
                    onDone()
                }
            } label: {
                Text(working ? "Un instant…" : "Continuer").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent).tint(Theme.accent).controlSize(.large)
            .disabled(working)
        }
        .padding(28)
        .themedBackground()
    }

    private func feature(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            IconBadge(symbol: symbol, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text).font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}
