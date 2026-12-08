import Combine
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Écran principal iPhone : liste des réunions, gros bouton d'enregistrement, dictée.
struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \Meeting.createdAt, order: .reverse) private var meetings: [Meeting]

    @State private var recorder = RecordingController.shared
    @State private var search = ""
    @State private var path: [Meeting] = []
    @State private var showSettings = false
    @State private var showDictation = false
    @State private var dictationAutoStart = false
    @State private var showImporter = false
    @State private var importing = false
    @State private var onboarded = UserDefaults.standard.bool(forKey: "onboarded")

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if !onboarded { onboardingCard }
                if let error = recorder.lastError, !recorder.isBusy {
                    Banner(text: error, systemImage: "exclamationmark.triangle")
                }
                if importing { HStack { ProgressView(); Text("Import et transcription…") } }
                upcomingSection
                ForEach(MeetingSearch.filter(meetings, query: search)) { meeting in
                    NavigationLink(value: meeting) { MeetingRow(meeting: meeting) }
                }
                .onDelete { offsets in
                    let visible = MeetingSearch.filter(meetings, query: search)
                    offsets.map { visible[$0] }.forEach { context.delete($0) }
                    try? context.save()
                }
                if meetings.isEmpty {
                    ContentUnavailableView("Aucune réunion",
                                           systemImage: "waveform",
                                           description: Text("Touche le bouton rouge pour enregistrer ta première réunion."))
                }
            }
            .searchable(text: $search, prompt: "Rechercher dans les réunions")
            .navigationTitle("Résumo")
            .navigationDestination(for: Meeting.self) { MeetingDetailView(meeting: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { dictationAutoStart = false; showDictation = true } label: { Label("Dicter un texte", systemImage: "mic") }
                        Button { showImporter = true } label: { Label("Importer un fichier audio", systemImage: "square.and.arrow.down") }
                    } label: { Image(systemName: "plus.circle") }
                }
            }
            .safeAreaInset(edge: .bottom) {
                RecordButton(isRecording: false) {
                    Task { await recorder.start() }
                }
                .padding(.bottom, 8)
                .disabled(recorder.isBusy)
            }
        }
        .fullScreenCover(isPresented: Binding(get: { recorder.isBusy }, set: { _ in })) {
            NavigationStack {
                RecordingView()
                    .navigationTitle("Enregistrement")
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
        .onChange(of: recorder.isBusy) { _, busy in
            // À la fin du traitement, ouvrir la réunion qui vient d'être créée.
            if !busy, let id = recorder.lastMeetingID, let meeting = meetings.first(where: { $0.id == id }) {
                path = [meeting]
            }
        }
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                SettingsView()
                    .navigationTitle("Réglages")
                    .toolbar { Button("OK") { showSettings = false } }
            }
        }
        .sheet(isPresented: $showDictation) {
            DictationView(autoStart: dictationAutoStart)
                .presentationDetents([.medium])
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
            switch url.host() {
            case "record": Task { await recorder.start() }
            case "dictate": dictationAutoStart = true; showDictation = true
            default: break
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .resumoPendingAction)) { _ in handlePendingAction() }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            handlePendingAction()
            Task { await CalendarService.shared.scheduleReminders() }
        }
    }

    private func handlePendingAction() {
        switch PendingAction.consume() {
        case .recordMeeting: Task { await recorder.start() }
        case .stopMeeting: Task { await recorder.stop() }
        case .dictate: dictationAutoStart = true; showDictation = true
        case nil: break
        }
    }

    // MARK: - Prochaines réunions du calendrier

    @ViewBuilder private var upcomingSection: some View {
        let events = CalendarService.shared.upcomingEvents(hours: 12).prefix(3)
        if !events.isEmpty && search.isEmpty {
            Section("Prochaines réunions") {
                ForEach(Array(events), id: \.eventIdentifier) { event in
                    Button {
                        Task {
                            await recorder.start(title: event.title ?? "",
                                                 attendees: CalendarService.attendees(of: event),
                                                 calendarEventID: event.eventIdentifier ?? "")
                        }
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(event.title ?? "Réunion").foregroundStyle(.primary)
                                Text(event.startDate, format: .dateTime.hour().minute()).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "record.circle").foregroundStyle(.red)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Premier lancement

    private var onboardingCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Bienvenue dans Résumo").font(.headline)
            Text("Tout se passe sur ton iPhone : transcription, résumé et traduction. Autorise le micro, les notifications et le calendrier pour être prévenu au début de chaque réunion.")
                .font(.callout).foregroundStyle(.secondary)
            Button("Autoriser") {
                Task {
                    _ = await Permissions.microphone()
                    await NotificationService.shared.requestAuthorization()
                    _ = await CalendarService.shared.requestAccess()
                    await CalendarService.shared.scheduleReminders()
                    UserDefaults.standard.set(true, forKey: "onboarded")
                    onboarded = true
                }
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(.vertical, 6)
    }
}
