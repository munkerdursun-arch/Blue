import AppKit
import CoreSpotlight
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

@main
struct ResumoMacApp: App {
    @NSApplicationDelegateAdaptor(MacAppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup("Résumo", id: "main") {
            MacRootView()
        }
        .modelContainer(ModelStore.shared)
        .commands {
            CommandGroup(after: .newItem) {
                Button("Nouvel enregistrement") { RecordingController.shared.requestSetup() }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                Button("Arrêter l'enregistrement") { Task { await RecordingController.shared.stop() } }
                    .keyboardShortcut(".", modifiers: [.command])
                Button("Marquer ce moment") { RecordingController.shared.addHighlight() }
                    .keyboardShortcut("m", modifiers: [.command, .shift])
                Divider()
                Button("Ouvrir la version web") { LocalWebServer.shared.open() }
            }
        }

        MenuBarExtra {
            MenuBarContent()
                .modelContainer(ModelStore.shared)
        } label: {
            MenuBarIcon()
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
        }
    }
}

final class MacAppDelegate: NSObject, NSApplicationDelegate {
    private var dictationHotkey: GlobalHotkey?

    func applicationDidFinishLaunching(_ notification: Notification) {
        CloudKitSchemaSetup.runIfRequested()
        AppSettings.registerDefaults()
        NotificationService.shared.setUp()
        NSApp.registerForRemoteNotifications()   // synchro CloudKit rapide

        DictationController.shared.onResult = { text in
            if !Paster.paste(text) {
                NotificationService.shared.notify(title: "Dictée copiée",
                                                  body: "Colle avec ⌘V. Pour un collage automatique, autorise Résumo dans Réglages Système › Accessibilité.")
            }
        }
        dictationHotkey = GlobalHotkey {
            Task { @MainActor in
                NSSound(named: DictationController.shared.isRecording ? "Pop" : "Tink")?.play()
                await DictationController.shared.toggle()
            }
        }

        Task { @MainActor in
            MeetingDetector.shared.start()
            await MeetingProcessor.recoverInterrupted(context: ModelStore.shared.mainContext)
            await NotificationService.shared.requestAuthorization()
            if AppSettings.calendarReminders { _ = await CalendarService.shared.requestAccess() }
            await CalendarService.shared.scheduleReminders()
        }

        NotificationCenter.default.addObserver(forName: .resumoPendingAction, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { MacAppDelegate.handlePendingAction() }
        }
    }

    /// Fichiers ouverts depuis le Finder, AirDrop ou Mail : note partagée (.resumo) ou audio.
    func application(_ application: NSApplication, open urls: [URL]) {
        Task { @MainActor in
            for url in urls {
                if url.scheme == "resumo" {
                    switch url.host() {
                    case "record": await RecordingController.shared.start()
                    case "stop": await RecordingController.shared.stop()
                    case "mark": RecordingController.shared.addHighlight()
                    default: break
                    }
                    continue
                }
                let outcome = await SharedNoteFile.open(url, context: ModelStore.shared.mainContext)
                NSApp.activate()
                let alert = NSAlert()
                alert.messageText = "Résumo"
                alert.informativeText = SharedNoteFile.message(outcome)
                alert.runModal()
            }
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        MacAppDelegate.handlePendingAction()
        Task { @MainActor in AutoBackup.runIfDue(context: ModelStore.shared.mainContext) }
        Task { @MainActor in await CalendarService.shared.scheduleReminders() }
    }

    @MainActor static func handlePendingAction() {
        switch PendingAction.consume() {
        case .recordMeeting: Task { await RecordingController.shared.start() }
        case .stopMeeting: Task { await RecordingController.shared.stop() }
        case .dictate: Task { await DictationController.shared.start() }
        case .weekReview:
            NSApp.activate()
            AppRouter.shared.showWeekReview = true
        case .markMoment: RecordingController.shared.addHighlight()
        case .nextAgendaPoint: RecordingController.shared.nextAgendaItem()
        case .briefing: SpeechReader.shared.toggle(MorningBriefing.text(), id: "briefing")
        case nil: break
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

// MARK: - Fenêtre principale

/// Entrées de la barre latérale.
enum MacSection: Hashable {
    case library, route(LibraryRoute), tasks, assistant, stats, people, projects, trash, decisions, archives, prepared
}

struct MacRootView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Meeting> { $0.deletedAt == nil }, sort: \Meeting.createdAt, order: .reverse) private var meetings: [Meeting]
    @Query(sort: [SortDescriptor(\Folder.sortIndex), SortDescriptor(\Folder.createdAt)]) private var folders: [Folder]
    @State private var recorder = RecordingController.shared
    @State private var router = AppRouter.shared
    @State private var section: MacSection? = .library
    @State private var path = NavigationPath()
    @State private var showImporter = false
    @State private var importing = false
    @State private var creatingFolder = false
    @State private var editingFolder: Folder?

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 220, ideal: 250)
        } detail: {
            if recorder.isBusy {
                RecordingView()
            } else {
                NavigationStack(path: $path) {
                    detailRoot
                }
                .id(section)
            }
        }
        .tint(Theme.accent)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { showImporter = true } label: {
                    if importing { ProgressView().controlSize(.small) } else { Label("Importer", systemImage: "square.and.arrow.down") }
                }
                .disabled(importing || recorder.isBusy)
                if recorder.isRecording {
                    Button { Task { await recorder.stop() } } label: { Label("Terminer", systemImage: "stop.circle.fill") }
                        .tint(.red)
                } else {
                    Button { recorder.requestSetup() } label: { Label("Enregistrer", systemImage: "record.circle") }
                        .buttonStyle(.borderedProminent)
                        .disabled(recorder.isBusy)
                }
            }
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
        // IA locale : vérifiée au lancement, puis amélioration des notes venues de l'iPhone.
        .overlay {
            if AppLock.shared.needsAppUnlock { LockScreen() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            AppLock.shared.didEnterBackground()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            AppLock.shared.willEnterForeground()
        }
        .task {
            RecoveryStore.recover(context: context)
            Maintenance.run(context: context)
            NightWorker.shared.start(context: context)
            FolderWatcher.shared.start(context: context)
            CloudSettingsSync.start()
            SyncMonitor.shared.start()
            ScheduledRecordings.startMonitoring()
            SpotlightIndex.reindexAll(context: context)
            await SiriBridge.reindex()
            await LocalLLM.refresh()
            await MeetingProcessor.improveWithLocalAI(context: context)
        }
        .onChange(of: meetings.count) { _, _ in
            Task { await MeetingProcessor.improveWithLocalAI(context: context) }
        }
        .onContinueUserActivity(CSSearchableItemActionType) { activity in
            if let id = SpotlightIndex.noteID(from: activity) { router.openNoteID = id }
        }
        .onChange(of: router.openNoteID) { _, id in
            guard let id, let note = meetings.first(where: { $0.id == id }) else { return }
            router.openNoteID = nil
            section = .library
            path = NavigationPath()
            DispatchQueue.main.async { path.append(note) }
        }
        .onChange(of: recorder.isRecording) { _, recording in
            if recording { FloatingRecorder.shared.show() } else { FloatingRecorder.shared.hide() }
        }
        .onChange(of: recorder.isBusy) { _, busy in
            if !busy, let id = recorder.lastMeetingID, let meeting = meetings.first(where: { $0.id == id }) {
                section = .library
                path = NavigationPath()
                DispatchQueue.main.async { path.append(meeting) }
            }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.audio, .movie, .mpeg4Audio]) { result in
            guard case .success(let url) = result else { return }
            importing = true
            Task {
                await MeetingProcessor.importFile(url, language: AppSettings.meetingLanguage, context: context)
                importing = false
            }
        }
        .sheet(isPresented: $creatingFolder) { FolderEditor(folder: nil) }
        .sheet(item: $editingFolder) { FolderEditor(folder: $0) }
        .sheet(isPresented: Binding(get: { router.showWeekReview }, set: { router.showWeekReview = $0 })) {
            WeekReviewView()
        }
        .sheet(isPresented: Binding(get: { router.showCombine }, set: { router.showCombine = $0 })) {
            CombineNotesView()
        }
        .frame(minWidth: 900, minHeight: 580)
    }

    // MARK: - Barre latérale

    private var sidebar: some View {
        List(selection: $section) {
            Section {
                row("Bibliothèque", "books.vertical.fill", .indigo, count: meetings.filter { !$0.isArchived }.count).tag(MacSection.library)
                row("Tâches", "checklist", .green, count: meetings.reduce(0) { $0 + $1.openTaskCount }).tag(MacSection.tasks)
                row("Assistant", "sparkles", .purple).tag(MacSection.assistant)
                row("Statistiques", "chart.bar.fill", .orange).tag(MacSection.stats)
                row("Personnes", "person.2.fill", .pink, count: PeopleIndex.names(in: meetings).count).tag(MacSection.people)
                row("Projets", "square.stack.3d.up.fill", .teal, count: ProjectIndex.all(in: meetings).count).tag(MacSection.projects)
                row("Décisions", "checkmark.seal.fill", .green, count: meetings.reduce(0) { $0 + $1.decisions.count }).tag(MacSection.decisions)
                row("Réunions préparées", "list.number", .indigo).tag(MacSection.prepared)
            }
            Section("Collections") {
                ForEach([SmartCollection.favorites, .withOpenTasks, .unfiled] + NoteCategory.allCases.map { SmartCollection.category($0) }) { collection in
                    let count = meetings.filter(collection.contains).count
                    if count > 0 || collection == .favorites || collection == .category(.meeting) {
                        row(collection.title, collection.symbol, Theme.color(collection.colorName), count: count)
                            .tag(MacSection.route(.smart(collection)))
                    }
                }
            }
            Section {
                ForEach(folders) { folder in
                    row(folder.name, folder.symbol, Theme.color(folder.colorName),
                        count: meetings.filter { $0.folderID == folder.id.uuidString }.count)
                        .tag(MacSection.route(.folder(folder.id)))
                        .contextMenu {
                            Button("Modifier…") { editingFolder = folder }
                            Button("Supprimer le dossier", role: .destructive) { delete(folder) }
                        }
                }
                Button { creatingFolder = true } label: { Label("Nouveau dossier", systemImage: "plus") }
                    .buttonStyle(.borderless)
                    .foregroundStyle(Theme.accent)
            } header: {
                Text("Dossiers")
            }
            Section {
                row("Archives", "archivebox", .brown, count: meetings.filter(\.isArchived).count).tag(MacSection.archives)
                row("Corbeille", "trash", .secondary).tag(MacSection.trash)
            }
            let tags = TagStats.top(meetings, limit: 15)
            if !tags.isEmpty {
                Section("Tags") {
                    ForEach(tags, id: \.tag) { item in
                        row("#\(item.tag)", "number", .secondary, count: item.count).tag(MacSection.route(.tag(item.tag)))
                    }
                }
            }
        }
        .listStyle(.sidebar)
    }

    private func row(_ title: String, _ symbol: String, _ color: Color, count: Int? = nil) -> some View {
        HStack {
            Label { Text(title).lineLimit(1) } icon: { Image(systemName: symbol).foregroundStyle(color) }
            Spacer()
            if let count, count > 0 { Text("\(count)").font(.caption).foregroundStyle(.secondary).monospacedDigit() }
        }
    }

    @ViewBuilder private var detailRoot: some View {
        switch section ?? .library {
        case .library: LibraryView()
        case .route(let route):
            NoteListView(route: route)
                .navigationDestination(for: Meeting.self) { NoteDetailView(meeting: $0) }
        case .tasks: TasksView()
        case .assistant: AssistantView()
        case .stats: StatsView()
        case .people: PeopleView()
        case .projects: ProjectsView()
        case .trash: TrashView()
        case .decisions: DecisionsView()
        case .archives: ArchivesView()
        case .prepared: PreparedMeetingsView()
        }
    }

    private func delete(_ folder: Folder) {
        for note in meetings where note.folderID == folder.id.uuidString { note.folderID = "" }
        if section == .route(.folder(folder.id)) { section = .library }
        context.delete(folder)
        try? context.save()
    }
}

// MARK: - Barre des menus

struct MenuBarIcon: View {
    var recorder = RecordingController.shared
    var dictation = DictationController.shared

    var body: some View {
        if recorder.isRecording || dictation.isRecording {
            Image(systemName: "record.circle.fill")
        } else if recorder.isBusy || dictation.isProcessing {
            Image(systemName: "sparkles")
        } else {
            Image(systemName: "waveform")
        }
    }
}

struct MenuBarContent: View {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @Query(filter: #Predicate<Meeting> { $0.deletedAt == nil }, sort: \Meeting.createdAt, order: .reverse) private var meetings: [Meeting]
    var recorder = RecordingController.shared
    var dictation = DictationController.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Résumo").font(.headline)
                Spacer()
                if let start = recorder.startDate, recorder.isRecording {
                    Text(start, style: .timer).monospacedDigit().foregroundStyle(.red)
                }
            }

            switch recorder.phase {
            case .recording:
                Button { Task { await recorder.stop() } } label: {
                    Label("Arrêter l'enregistrement", systemImage: "stop.circle.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).tint(.red)
                if let last = recorder.liveSegments.last {
                    Text("\(last.speaker) : \(last.text)").font(.caption).foregroundStyle(.secondary).lineLimit(3)
                }
            case .processing, .starting:
                HStack { ProgressView().controlSize(.small); Text(stepText(step: recorder.phase)) }
            case .idle:
                Button {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                    recorder.requestSetup()
                } label: {
                    Label("Enregistrer une réunion", systemImage: "record.circle").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }

            Button { Task { await dictation.toggle() } } label: {
                Label(dictation.isRecording ? "Terminer la dictée" : "Dicter (⌃⌥D)", systemImage: "mic")
                    .frame(maxWidth: .infinity)
            }
            .disabled(recorder.isBusy || dictation.isProcessing)
            if dictation.isRecording || dictation.isProcessing {
                Text(dictation.liveText.isEmpty ? "…" : dictation.liveText).font(.caption).lineLimit(4)
            }
            if let error = recorder.lastError ?? dictation.lastError {
                Text(error).font(.caption).foregroundStyle(.orange)
            }

            if !Paster.isTrusted {
                Button("Autoriser le collage automatique…") { Paster.requestAccess() }.font(.caption)
            }

            Divider()
            if !meetings.isEmpty {
                Text("Récentes").font(.caption).foregroundStyle(.secondary)
                ForEach(meetings.prefix(4)) { meeting in
                    Text(meeting.title).lineLimit(1).font(.callout)
                }
            }
            Divider()
            HStack {
                Button("Ouvrir Résumo") { openWindow(id: "main"); NSApp.activate() }
                Spacer()
                Button { openSettings() } label: { Image(systemName: "gearshape") }
                Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }
            }
            .buttonStyle(.borderless)
        }
        .padding()
        .frame(width: 300)
    }

    private func stepText(step: RecordingController.Phase) -> String {
        if case .processing(let text) = step { return text }
        return "Démarrage…"
    }
}
