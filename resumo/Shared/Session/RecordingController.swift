import AVFoundation
import Foundation
import Observation
import SwiftData
#if os(iOS)
import UIKit
#endif

/// Chef d'orchestre d'un enregistrement de réunion :
/// sources audio → transcription en direct → sauvegarde → traitement (Whisper si besoin, résumé).
@MainActor
@Observable
final class RecordingController {
    static let shared = RecordingController()

    enum Phase: Equatable {
        case idle
        case starting
        case recording
        case processing(String)
    }

    private(set) var phase: Phase = .idle
    private(set) var startDate: Date?
    var title = ""
    private(set) var language: MeetingLanguage = .french
    /// Phrases définitives reçues en direct.
    private(set) var liveSegments: [TranscriptSegment] = []
    /// Texte provisoire par intervenant.
    private(set) var volatileText: [String: String] = [:]
    /// false si la langue n'est pas gérée en direct (Whisper interviendra à la fin).
    private(set) var liveTranscription = true
    var lastError: String?
    /// Raison pour laquelle un enregistrement n'a pas pu démarrer (affichée dans une alerte).
    var startFailure: String?
    /// Réunion qui vient d'être créée (pour l'ouvrir automatiquement).
    private(set) var lastMeetingID: UUID?
    /// Niveaux sonores récents (0…1) pour l'onde animée.
    private(set) var levels: [Float] = Array(repeating: 0, count: 48)
    private(set) var isPaused = false
    private var pausedTotal: TimeInterval = 0
    private var pauseStartedAt: Date?
    /// Moments marqués (secondes d'enregistrement).
    private(set) var highlights: [Double] = []
    /// Type choisi avant ou pendant l'enregistrement (nil = laisser l'IA décider).
    var category: NoteCategory?
    /// Participants (nom + rôle) saisis avant l'enregistrement, modifiables pendant.
    var participants: [Participant] = []
    /// true si la vidéo de l'écran est enregistrée (Mac, choisi avant de démarrer).
    private(set) var isRecordingScreen = false
    /// L'accord des participants a été confirmé pendant l'enregistrement (#28).
    var consentNoted = false
    /// Ordre du jour de la réunion en cours, avec les repères de début et de fin de chaque point.
    private(set) var agenda = Agenda()
    /// Point en cours (égal au nombre de points quand tout a été vu).
    private(set) var agendaIndex = 0
    /// Point dont on semble parler, proposé à l'utilisateur (suivi automatique).
    private(set) var agendaSuggestion: Int?
    private var dismissedSuggestion: (index: Int, at: Date)?
    private var preparedID: UUID?
    private var safetyWriters: [SafetyAudioWriter] = []
    private var safetyFiles: [(String, URL)] = []
    /// Affiche l'écran de préparation (participants, vidéo de l'écran) avant de démarrer.
    var showSetup = false
    /// Notes écrites et photos prises pendant l'enregistrement.
    private(set) var timedNotes: [TimedNote] = []
    private(set) var photos: [Data] = []
    /// Résumé en direct, mis à jour toutes les ~3 minutes.
    private(set) var liveSummary = ""
    private(set) var liveSummaryUpdating = false
    private var liveSummaryChars = 0
    private var watchdog: Task<Void, Never>?

    /// Ouvre l'écran de préparation ; l'enregistrement démarre depuis celui-ci.
    func requestSetup() {
        guard phase == .idle else { return }
        showSetup = true
    }

    var isBusy: Bool { phase != .idle }
    var isRecording: Bool { phase == .recording }

    private var sources: [AudioSource] = []
    private var files: [(speaker: String, url: URL)] = []
    private var transcribers: [AppleLiveTranscriber] = []
    private var attendees = ""
    private(set) var calendarEventID = ""
    private var workDir: URL?

    private init() {}

    // MARK: - Démarrer

    func start(title: String = "", attendees: String = "", calendarEventID: String = "", language: MeetingLanguage? = nil,
               participants: [Participant] = [], recordScreen: Bool = false,
               captureSystemAudio: Bool? = nil, agenda: Agenda = Agenda(), preparedID: UUID? = nil) async {
        guard phase == .idle else { return }
        if DictationController.shared.isRecording { await DictationController.shared.stop() }
        phase = .starting
        lastError = nil

        guard await Permissions.microphone() else {
            lastError = ResumoError.microphoneDenied.localizedDescription
            startFailure = lastError
            phase = .idle
            return
        }

        // Titre et participants repris de la réunion du calendrier en cours, si besoin.
        var title = title, attendees = attendees, calendarEventID = calendarEventID
        if title.isEmpty, let event = CalendarService.shared.currentEvent() {
            title = event.title ?? ""
            attendees = CalendarService.attendees(of: event)
            calendarEventID = event.eventIdentifier ?? ""
        }
        // Réunion préparée à l'avance pour cet événement : son ordre du jour et ses participants.
        var agenda = agenda, participants = participants, preparedID = preparedID
        if agenda.isEmpty, let prepared = AgendaStore.prepared(forEvent: calendarEventID, ModelStore.shared.mainContext) {
            agenda = prepared.agenda
            if participants.isEmpty { participants = prepared.participants }
            if title.isEmpty { title = prepared.title }
            preparedID = prepared.id
        }
        self.preparedID = preparedID
        self.agenda = agenda
        agendaIndex = 0
        agendaSuggestion = nil
        dismissedSuggestion = nil
        if !self.agenda.isEmpty { self.agenda.items[0].start = 0 }
        self.title = title
        self.attendees = attendees
        self.calendarEventID = calendarEventID
        // Sans saisie, les invités du calendrier deviennent les participants (sans rôle).
        self.participants = participants.isEmpty
            ? attendees.split(separator: ",").map { Participant(name: $0.trimmingCharacters(in: .whitespaces)) }
                .filter { !$0.name.isEmpty }
            : participants
        showSetup = false
        self.language = language ?? AppSettings.meetingLanguage
        liveSegments = []
        volatileText = [:]
        levels = Array(repeating: 0, count: 48)
        highlights = []
        timedNotes = []
        photos = []
        liveSummary = ""
        liveSummaryChars = 0
        isPaused = false
        pausedTotal = 0
        pauseStartedAt = nil

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("resumo-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        workDir = dir

        var candidates: [AudioSource] = []
        isRecordingScreen = false
        #if os(macOS)
        // Annulation d'écho sur le micro quand le son du Mac est capturé : sinon le micro
        // réentend les haut-parleurs et le son des visios apparaît en double (écho).
        // Réunion en présentiel : micro seul, SANS traitement de la voix (il atténue les
        // personnes éloignées du Mac, comme une collègue assise en face).
        let remote = captureSystemAudio ?? AppSettings.captureSystemAudio
        candidates.append(MicSource(speaker: "Moi", echoCancellation: remote || recordScreen))
        if remote || recordScreen {
            candidates.append(SystemAudioSource(speaker: "Participants", recordScreen: recordScreen))
        }
        #else
        candidates.append(MicSource(speaker: "Intervenant"))
        #endif

        // Transcription en direct si le moteur Apple gère la langue.
        var useApple = false
        if !AppSettings.forceWhisper, let locale = self.language.appleLocale {
            useApple = await SpeechSupport.appleSupports(locale)
        }
        liveTranscription = useApple

        let sessionID = UUID().uuidString
        safetyWriters = []
        safetyFiles = []
        for (index, source) in candidates.enumerated() {
            let url = dir.appendingPathComponent("source\(index).m4a")
            if useApple, let locale = self.language.appleLocale {
                let transcriber = AppleLiveTranscriber(speaker: source.speaker)
                transcriber.onFinal = { [weak self] segment in
                    self?.liveSegments.append(segment)
                    if let self, LiveCopilot.shared.process(self.liveSegments) { self.publishAgendaPoint() }
                }
                transcriber.onVolatile = { [weak self, speaker = source.speaker] text in self?.volatileText[speaker] = text }
                do {
                    try await transcriber.start(locale: locale)
                    transcribers.append(transcriber)
                    source.onBuffer = AppleLiveTranscriber.forwarder(to: transcriber)
                } catch {
                    liveTranscription = false
                    lastError = "Transcription en direct indisponible (\(error.localizedDescription)). Elle sera faite à la fin."
                }
            }
            if index == 0 { source.onLevel = Self.levelForwarder(to: self) }
            // Copie de secours (PCM brut) : récupérable même après un plantage.
            let safetyURL = SafetyAudioWriter.directory.appendingPathComponent("\(sessionID)-\(index).pcm")
            if let safety = SafetyAudioWriter(url: safetyURL) {
                let previous = source.onBuffer
                source.onBuffer = { buffer in
                    previous?(buffer)
                    safety.append(buffer)
                }
                safetyWriters.append(safety)
                safetyFiles.append((source.speaker, safetyURL))
            }
            do {
                try await source.start(fileURL: url)
                sources.append(source)
                files.append((source.speaker, url))
            } catch {
                if index == 0 {
                    // Le micro est indispensable.
                    lastError = error.localizedDescription
                    startFailure = "Le micro n'a pas pu démarrer : \(error.localizedDescription)"
                    await cancel()
                    return
                }
                lastError = ResumoError.systemAudio(error.localizedDescription).localizedDescription
            }
        }

        #if os(macOS)
        isRecordingScreen = sources.contains { ($0 as? SystemAudioSource)?.videoURL != nil }
        #endif
        startDate = Date()
        phase = .recording
        saveRecovery()
        #if os(iOS)
        LiveActivityManager.start(title: title.isEmpty ? "Réunion" : title, startDate: startDate ?? Date())
        RemoteMarker.activate(title: title)
        #endif
        LiveCopilot.shared.begin(attendees: attendees + "," + participants.map(\.name).joined(separator: ","),
                                 context: ModelStore.shared.mainContext)
        publishAgendaPoint()
        startWatchdog()
    }

    // MARK: - Sécurité des longs enregistrements, résumé en direct

    /// Toutes les 30 s : sauvegarde de secours du texte reconnu (récupéré si l'app s'arrête),
    /// résumé en direct toutes les ~3 min, arrêt propre si la batterie est presque vide.
    private func startWatchdog() {
        watchdog?.cancel()
        watchdog = Task { @MainActor [weak self] in
            var tick = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard let self, self.phase == .recording else { return }
                tick += 1
                self.saveRecovery()
                if AppSettings.liveSummary, tick % 6 == 0 { await self.refreshLiveSummary() }
                #if os(iOS)
                if BatteryGuard.isCritical {
                    self.lastError = "Batterie presque vide : l'enregistrement a été arrêté et sauvegardé."
                    await self.stop()
                    return
                }
                #endif
            }
        }
    }

    private func saveRecovery() {
        RecoveryStore.save(title: title, start: startDate ?? Date(), language: language,
                           segments: liveSegments, notes: timedNotes,
                           audio: safetyFiles.map { (speaker: $0.0, path: $0.1.path) })
    }

    /// Ferme et supprime les copies de secours (fin normale de l'enregistrement).
    private func discardSafetyAudio() {
        safetyWriters.forEach { $0.close() }
        for file in safetyFiles { try? FileManager.default.removeItem(at: file.1) }
        safetyWriters = []
        safetyFiles = []
    }

    /// Résumé de tout ce qui a été dit jusqu'ici (si au moins ~400 nouveaux caractères).
    func refreshLiveSummary(force: Bool = false) async {
        let text = liveSegments.map(\.text).joined(separator: " ")
        guard !liveSummaryUpdating, force || text.count - liveSummaryChars >= 400, text.count > 200 else { return }
        liveSummaryUpdating = true
        defer { liveSummaryUpdating = false }
        let system = "Tu suis une réunion en direct. Résume ce qui a été dit jusqu'ici en 3 à 5 puces très courtes (sujets, décisions, tâches). \(Summarizer.vocabularyHint) Rédige en \(AppSettings.summaryLanguage.promptName)."
        if let summary = try? await Summarizer.quick(system: system, user: text) {
            liveSummary = summary
            liveSummaryChars = text.count
        }
    }

    /// « Qu'est-ce que j'ai manqué ? » : ce qui a été dit pendant les `minutes` dernières minutes.
    func whatDidIMiss(minutes: Double) async -> String {
        let from = elapsed() - minutes * 60
        let recent = liveSegments.filter { $0.end >= from }
        let text = recent.map { "\($0.speaker) : \($0.text)" }.joined(separator: "\n")
        guard text.count > 40 else { return "Rien d'important n'a été dit pendant ces \(Int(minutes)) minutes." }
        let system = "On te donne ce qui vient d'être dit dans une réunion. Explique en 2 à 4 puces très courtes ce qui s'est passé, pour quelqu'un qui a décroché un moment : sujet, décision, question posée. Rédige en \(AppSettings.summaryLanguage.promptName)."
        return (try? await Summarizer.quick(system: system, user: text)) ?? "Résumé impossible pour le moment."
    }

    /// Note écrite pendant l'enregistrement.
    func addNote(_ text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard phase == .recording, !clean.isEmpty else { return }
        timedNotes.append(TimedNote(time: elapsed(), text: clean))
    }

    /// Photo prise pendant l'enregistrement (tableau blanc, diapositive) ; son texte est lu sur l'appareil.
    func addPhoto(_ data: Data, caption: String = "") {
        guard phase == .recording, let jpeg = ImageText.compressed(data) else { return }
        photos.append(jpeg)
        let note = TimedNote(time: elapsed(), text: caption, photoIndex: photos.count - 1)
        timedNotes.append(note)
        Task { @MainActor in
            let text = await ImageText.recognize(jpeg)
            if let i = self.timedNotes.firstIndex(where: { $0.id == note.id }) { self.timedNotes[i].ocrText = text }
        }
    }

    // MARK: - Pendant l'enregistrement

    /// Temps enregistré (pauses exclues).
    func elapsed(at date: Date = Date()) -> TimeInterval {
        guard let startDate else { return 0 }
        let currentPause = pauseStartedAt.map { date.timeIntervalSince($0) } ?? 0
        return max(0, date.timeIntervalSince(startDate) - pausedTotal - currentPause)
    }

    func togglePause() {
        guard phase == .recording else { return }
        if isPaused {
            if let pauseStartedAt { pausedTotal += Date().timeIntervalSince(pauseStartedAt) }
            pauseStartedAt = nil
            isPaused = false
        } else {
            pauseStartedAt = Date()
            isPaused = true
        }
        sources.forEach { $0.isPaused = isPaused }
        #if os(iOS)
        LiveActivityManager.update(elapsed: elapsed(), paused: isPaused)
        #endif
    }

    /// « Marquer un moment » : retrouvé ensuite dans la note, avec lecture directe.
    func addHighlight() {
        guard phase == .recording else { return }
        highlights.append(elapsed())
    }

    fileprivate func pushLevel(_ level: Float) {
        levels.removeFirst()
        levels.append(level)
    }

    /// Fermeture appelée depuis le thread audio, qui repasse sur le thread principal.
    nonisolated private static func levelForwarder(to controller: RecordingController) -> (Float) -> Void {
        { [weak controller] level in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { controller?.pushLevel(level) }
            }
        }
    }

    // MARK: - Arrêter et traiter

    func stop() async {
        guard phase == .recording else { return }
        phase = .processing("Enregistrement de la note…")
        #if os(iOS)
        LiveActivityManager.setProcessing()
        #endif

        // Arrêt des captures, chacune limitée à 3 s (l'arrêt de la capture du son
        // du Mac peut parfois tarder).
        for source in sources { _ = await waitAtMost(3) { await source.stop() } }
        // Audio enregistré en secours (encodeur AAC refusé) : converti avant d'être gardé.
        for file in files { await ResilientAudioWriter.finalize(url: file.url) }

        // 1. La note est créée et sauvegardée tout de suite, avec l'audio et le texte
        //    déjà reconnu en direct : rien n'est perdu, et l'écran se ferme sans attendre.
        let duration = elapsed()
        let context = ModelStore.shared.mainContext
        let meeting = Meeting(title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                              language: language, attendees: attendees, calendarEventID: calendarEventID)
        if meeting.title.isEmpty { meeting.title = Self.defaultTitle(for: meeting.createdAt) }
        meeting.duration = duration
        meeting.highlights = highlights
        meeting.consentNoted = consentNoted
        meeting.timedNotes = timedNotes
        meeting.photos = photos
        watchdog?.cancel()
        RecoveryStore.clear()
        discardSafetyAudio()
        if let category {
            meeting.category = category
            meeting.autoCategory = false
        }
        meeting.micAudio = files.first.flatMap { try? Data(contentsOf: $0.url) }
        if files.count > 1 { meeting.systemAudio = try? Data(contentsOf: files[1].url) }
        #if os(macOS)
        let screenSource = sources.compactMap { $0 as? SystemAudioSource }.first { $0.videoURL != nil }
        if let video = screenSource?.videoURL { meeting.screenRecordingPath = video.path }
        #endif
        meeting.participants = participants
        if participants.isEmpty { meeting.attendees = attendees }
        if !agenda.isEmpty {
            var finished = agenda
            if finished.items.indices.contains(agendaIndex) { finished.items[agendaIndex].end = duration }
            meeting.agenda = finished
            if meeting.category == .memo { meeting.category = .meeting }
        }
        if let preparedID,
           let prepared = try? context.fetch(FetchDescriptor<PreparedMeeting>(predicate: #Predicate { $0.id == preparedID })).first {
            prepared.usedAt = Date()
        }
        let provisional = liveSegments.sorted { $0.start < $1.start }
        meeting.segments = provisional
        meeting.status = .processing
        context.insert(meeting)
        try? context.save()
        lastMeetingID = meeting.id
        MeetingProcessor.markActive(meeting.id)

        // 2. Fin de transcription puis résumé en arrière-plan ; la note se complète seule.
        let transcribers = self.transcribers
        let files = self.files
        let live = liveTranscription
        let workDir = self.workDir
        self.workDir = nil          // supprimé à la fin du traitement, pas maintenant
        cleanUp()
        phase = .idle
        #if os(iOS)
        LiveActivityManager.end()
        #endif

        Task { @MainActor in
            // Les transcriptions (micro, son du Mac) se terminent en parallèle.
            var segments: [TranscriptSegment] = []
            await withTaskGroup(of: [TranscriptSegment].self) { group in
                for transcriber in transcribers { group.addTask { await transcriber.finish() } }
                for await part in group { segments += part }
            }
            if segments.count < provisional.count { segments = provisional }
            // Réunion en plusieurs langues : Whisper retranscrit les fichiers en détectant la langue.
            await MeetingProcessor.process(meeting, files: files,
                                           liveSegments: live && !AppSettings.multilingual ? segments : nil,
                                           context: context) { _ in }
            #if os(macOS)
            // Vidéo de l'écran : on y ajoute ta voix (micro sans écho) au son du Mac.
            if let screenSource, let video = screenSource.videoURL, let mic = files.first?.url {
                await screenSource.waitForVideo()
                await ScreenVideoMixer.addMicrophone(to: video, micURL: mic)
            }
            #endif
            if let workDir { try? FileManager.default.removeItem(at: workDir) }
        }
    }

    /// Abandon sans sauvegarde (erreur au démarrage).
    func cancel() async {
        for source in sources { await source.stop() }
        for transcriber in transcribers { _ = await transcriber.finish() }
        #if os(iOS)
        LiveActivityManager.end()
        #endif
        RecoveryStore.clear()
        discardSafetyAudio()
        cleanUp()
        phase = .idle
    }

    private func cleanUp() {
        LiveCopilot.shared.end()
        #if os(iOS)
        RemoteMarker.deactivate()
        #endif
        watchdog?.cancel()
        watchdog = nil
        sources = []
        transcribers = []
        files = []
        volatileText = [:]
        if let workDir { try? FileManager.default.removeItem(at: workDir) }
        workDir = nil
        startDate = nil
        isPaused = false
        pauseStartedAt = nil
        pausedTotal = 0
        category = nil
        isRecordingScreen = false
        consentNoted = false
        agenda = Agenda()
        agendaIndex = 0
        agendaSuggestion = nil
        preparedID = nil
    }

    // MARK: - Ordre du jour

    /// Passe à un point de l'ordre du jour : repère horodaté dans l'enregistrement.
    func goToAgendaItem(_ index: Int) {
        guard isRecording, agenda.items.indices.contains(index), index != agendaIndex else { return }
        let t = elapsed()
        if agenda.items.indices.contains(agendaIndex) { agenda.items[agendaIndex].end = t }
        if agenda.items[index].start == nil { agenda.items[index].start = t }
        agenda.items[index].end = nil
        agendaIndex = index
        agendaSuggestion = nil
        Haptics.tap()
        publishAgendaPoint()
    }

    /// Titre du point en cours (montre, écran verrouillé), nil sans ordre du jour.
    var agendaPointTitle: String? {
        guard isRecording, !agenda.isEmpty else { return nil }
        return agenda.items.indices.contains(agendaIndex) ? agenda.items[agendaIndex].title : "Ordre du jour terminé"
    }

    var agendaPointLabel: String? {
        guard isRecording, !agenda.isEmpty else { return nil }
        return agenda.items.indices.contains(agendaIndex) ? "Point \(agendaIndex + 1)/\(agenda.items.count)" : "✓"
    }

    /// Envoie le point en cours à l'écran verrouillé (Live Activity) et à l'Apple Watch.
    func publishAgendaPoint() {
        #if os(iOS)
        LiveActivityManager.updateAgenda(point: agendaPointTitle, label: agendaPointLabel)
        WatchBridge.shared.publish(recording: isRecording)
        #endif
    }

    func nextAgendaItem() {
        guard isRecording, !agenda.isEmpty else { return }
        if agendaIndex + 1 < agenda.items.count {
            goToAgendaItem(agendaIndex + 1)
        } else if agenda.items.indices.contains(agendaIndex) {
            agenda.items[agendaIndex].end = elapsed()
            agendaIndex = agenda.items.count   // tous les points ont été vus
            agendaSuggestion = nil
            Haptics.tap()
            publishAgendaPoint()
        }
    }

    /// Ajoute un point en cours de réunion (sujet imprévu).
    func addAgendaItem(_ title: String) {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        agenda.items.append(AgendaItem(title: clean))
    }

    /// Temps passé sur le point en cours.
    func agendaItemElapsed(at date: Date = Date()) -> Double {
        guard agenda.items.indices.contains(agendaIndex), let start = agenda.items[agendaIndex].start else { return 0 }
        return max(0, elapsed(at: date) - start)
    }

    /// Suivi automatique : compare les 45 dernières secondes de parole aux points de l'ordre du jour.
    func updateAgendaSuggestion() {
        guard isRecording, agenda.items.count > 1 else { return }
        let now = elapsed()
        let recent = liveSegments.filter { $0.start >= now - 45 }.map(\.text).joined(separator: " ")
        let current = min(agendaIndex, agenda.items.count - 1)
        guard let index = AgendaTracker.suggestion(recentText: recent, items: agenda.items, current: current) else { return }
        if let dismissed = dismissedSuggestion, dismissed.index == index, Date().timeIntervalSince(dismissed.at) < 180 { return }
        agendaSuggestion = index
    }

    func dismissAgendaSuggestion() {
        if let agendaSuggestion { dismissedSuggestion = (agendaSuggestion, Date()) }
        agendaSuggestion = nil
    }

    static func defaultTitle(for date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "fr_FR")
        f.dateFormat = "'Réunion du' d MMMM 'à' HH'h'mm"
        return f.string(from: date)
    }
}

/// Traitement après enregistrement (ou import, ou nouvelle transcription).
@MainActor
enum MeetingProcessor {
    /// Notes en cours de traitement dans CE lancement de l'appli. Une note marquée
    /// « en cours » qui n'est pas ici a été interrompue (appli fermée, iPhone verrouillé…).
    static private(set) var active: Set<UUID> = []

    static func isActive(_ meeting: Meeting) -> Bool { active.contains(meeting.id) }

    /// Signale qu'une note va être traitée (avant même le début du traitement).
    static func markActive(_ id: UUID) { active.insert(id) }

    /// - liveSegments: transcription faite en direct ; nil = transcrire les fichiers.
    static func process(_ meeting: Meeting,
                        files: [(speaker: String, url: URL)],
                        liveSegments: [TranscriptSegment]?,
                        context: ModelContext,
                        progress: @escaping (String) -> Void) async {
        active.insert(meeting.id)
        // iOS : demande un délai pour finir si l'appli passe en arrière-plan.
        let background = BackgroundWork("Résumo – transcription")
        defer { background.end() }
        let startedAt = Date()
        defer { meeting.processingSeconds = Date().timeIntervalSince(startedAt) }

        meeting.status = .processing
        meeting.errorMessage = ""
        try? context.save()
        do {
            if let liveSegments {
                meeting.segments = liveSegments.sorted { $0.start < $1.start }
                meeting.engine = "Apple (sur l'appareil, en direct)"
            } else {
                let whisper = await FileTranscriber.willUseWhisper(meeting.language)
                var all: [TranscriptSegment] = []
                var engine = ""
                for (index, file) in files.enumerated() {
                    if whisper, !(await WhisperEngine.shared.isLoaded) {
                        progress("Préparation de Whisper… La 1re fois : téléchargement (~600 Mo) puis optimisation, plusieurs minutes. Garde l'appli ouverte.")
                    } else {
                        progress(files.count > 1 ? "Transcription \(index + 1)/\(files.count)…" : "Transcription…")
                    }
                    // Réduction du bruit : copie nettoyée, utilisée seulement pour la transcription.
                    var source = file.url
                    if AppSettings.noiseReduction {
                        let original = file.url
                        if let cleaned = await Task.detached(priority: .userInitiated, operation: { AudioCleaner.clean(original) }).value {
                            source = cleaned
                        }
                    }
                    defer { if source != file.url { try? FileManager.default.removeItem(at: source) } }
                    let result = try await FileTranscriber.transcribe(url: source, language: AppSettings.multilingual ? .auto : meeting.language, speaker: file.speaker)
                    all += result.segments
                    engine = result.engine
                }
                meeting.segments = all.sorted { $0.start < $1.start }
                meeting.engine = engine
            }
            try? context.save()
        } catch {
            meeting.status = .failed
            meeting.errorMessage = error.localizedDescription
            try? context.save()
            active.remove(meeting.id)
            return
        }

        // Qui parle ? Une étiquette par voix, puis les noms proposés par l'IA.
        if !meeting.segments.isEmpty, !files.isEmpty, AppSettings.identifySpeakers {
            progress("Reconnaissance des intervenants…")
            await SpeakerIdentifier.identify(meeting, files: files)
        }
        // Morceaux courts (découpés mot à mot) recollés par voix, pour la lisibilité.
        meeting.segments = TranscriptSegment.merged(meeting.segments)
        try? context.save()
        startSummary(meeting, context: context)
    }

    /// Le résumé se fait en arrière-plan : l'écran d'enregistrement se ferme dès que la
    /// transcription est prête, et la note se remplit quand le résumé arrive.
    private static func startSummary(_ meeting: Meeting, context: ModelContext) {
        guard AppSettings.autoSummarize, !meeting.segments.isEmpty else {
            meeting.status = .ready
            try? context.save()
            active.remove(meeting.id)
            return
        }
        active.insert(meeting.id)
        Task { @MainActor in
            #if os(macOS)
            await LocalLLM.refresh()
            #endif
            guard Summarizer.unavailableReason == nil else {
                meeting.status = .ready
                try? context.save()
                active.remove(meeting.id)
                return
            }
            let background = BackgroundWork("Résumo – résumé")
            do {
                try await summarize(meeting)
                meeting.status = .ready
            } catch {
                // La transcription reste utilisable ; le résumé pourra être relancé.
                meeting.status = .ready
                meeting.errorMessage = "Résumé impossible : \(error.localizedDescription)"
            }
            try? context.save()
            active.remove(meeting.id)
            background.end()
        }
    }

    /// Au lancement : reprend les notes de CET appareil restées « en cours »
    /// (traitement interrompu). Celles d'un autre appareil se relancent à la main.
    static func recoverInterrupted(context: ModelContext) async {
        guard !RecordingController.shared.isBusy else { return }
        let all = (try? context.fetch(FetchDescriptor<Meeting>())) ?? []
        let stuck = all.filter {
            $0.status == .processing && !active.contains($0.id) && $0.sourceDevice == Meeting.currentDevice && $0.deletedAt == nil
        }
        for meeting in stuck { await resume(meeting, context: context) }
    }

    /// Relance une note interrompue : résumé seul si la transcription existe, sinon
    /// nouvelle transcription à partir de l'audio sauvegardé.
    static func resume(_ meeting: Meeting, context: ModelContext) async {
        guard !active.contains(meeting.id) else { return }
        if !meeting.segments.isEmpty {
            meeting.errorMessage = ""
            startSummary(meeting, context: context)
        } else if meeting.micAudio != nil {
            await retranscribe(meeting, language: meeting.language, context: context)
        } else {
            meeting.status = .failed
            meeting.errorMessage = "Traitement interrompu et audio introuvable."
            try? context.save()
        }
    }

    /// Résume une note. `template` : un modèle de « Mes modèles » ; sans modèle, celui choisi par défaut
    /// dans les réglages s'applique, sauf si `useDefault` est faux (résumé standard).
    static func summarize(_ meeting: Meeting, template: SummaryTemplate? = nil, useDefault: Bool = true) async throws {
        let context = ModelStore.shared.mainContext
        let folders = (try? context.fetch(FetchDescriptor<Folder>())) ?? []
        let chosen = template ?? (useDefault ? TemplateStore.defaultTemplate : nil)
        let result = try await Summarizer.summarize(transcript: meeting.transcriptForAI,
                                                    attendees: meeting.participantsDescription,
                                                    outputLanguage: chosen?.language ?? AppSettings.summaryLanguage,
                                                    recordedAt: meeting.createdAt,
                                                    folderNames: folders.map(\.name),
                                                    instructions: (chosen?.promptAddition ?? "") + agendaHint(meeting))
        meeting.summary = result.summary
        meeting.keyPoints = result.keyPoints
        meeting.aiEngine = Summarizer.engineName
        if meeting.autoTitle, !result.title.isEmpty { meeting.title = result.title }

        // Tâches + échéances précises. Les rappels déjà créés sont conservés.
        let kept = meeting.actionItems.filter { $0.hasReminder || $0.done }
        let generated = result.actionItems.map {
            ActionItem(task: $0.task, owner: $0.owner, due: $0.due,
                       dueDate: Summarizer.parseDue(iso: $0.dueISO, spoken: $0.due, task: $0.task))
        }.filter { new in !kept.contains { $0.task.caseInsensitiveCompare(new.task) == .orderedSame } }
        meeting.actionItems = kept + generated

        // Classement automatique : catégorie, tags, dossier.
        if AppSettings.autoOrganize {
            if meeting.autoCategory, let category = NoteCategory.from(aiLabel: result.category) {
                meeting.category = category
            }
            meeting.tags = meeting.tags + result.tags.prefix(5)
            if meeting.folderID.isEmpty, !result.folder.isEmpty,
               let folder = folders.first(where: { $0.name.caseInsensitiveCompare(result.folder.trimmingCharacters(in: .whitespaces)) == .orderedSame }) {
                meeting.folderID = folder.id.uuidString
            }
        }

        // Rappels intelligents : uniquement pour les tâches datées.
        if AppSettings.autoReminders {
            await addReminders(for: meeting)
        }

        // Ordre du jour : compte rendu et statut de chaque point (sans bloquer le reste en cas d'échec).
        if !meeting.agenda.isEmpty {
            do { try await AgendaAI.writeReports(meeting) } catch { print("Résumo : compte rendu par point impossible : \(error)") }
        }

        // Sources : chaque point clé renvoie au passage de l'audio d'où il vient.
        KeyPointSources.compute(for: meeting)
        // Projet principal (Memora, Résumo…), en réutilisant les noms déjà connus.
        let all = (try? context.fetch(FetchDescriptor<Meeting>(predicate: #Predicate { $0.deletedAt == nil }))) ?? []
        await ProjectIndex.detect(for: meeting, known: ProjectIndex.all(in: all).map(\.name))
        try? context.save()

        await enrich(meeting, context: context)

        // Siri IA : la note (titre, résumé, tâches) devient trouvable par Siri.
        await SiriBridge.reindex()
        // Grand widget « Tâches ».
        WidgetSync.publish((try? context.fetch(FetchDescriptor<Meeting>(predicate: #Predicate { $0.deletedAt == nil }, sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))) ?? [])
    }

    /// Consigne ajoutée au résumé quand la réunion suivait un ordre du jour.
    private static func agendaHint(_ meeting: Meeting) -> String {
        let agenda = meeting.agenda
        guard !agenda.isEmpty else { return "" }
        return "\nLa réunion suivait cet ordre du jour :\n\(agenda.numberedText)\nSuis ces points dans le résumé et les points clés."
    }

    /// Crée un rappel Apple pour chaque tâche datée qui n'en a pas encore.
    static func addReminders(for meeting: Meeting) async {
        var items = meeting.actionItems
        var changed = false
        for index in items.indices where items[index].dueDate != nil && !items[index].hasReminder && !items[index].done {
            if let id = try? await RemindersService.shared.add(items[index], noteTitle: meeting.title) {
                items[index].reminderID = id
                changed = true
            }
        }
        if changed { meeting.actionItems = items }
    }

    /// Après le résumé : décisions, chapitres, termes nouveaux, verrouillage automatique,
    /// recherche Spotlight, export automatique (Mac) et notification « note prête ».
    static func enrich(_ meeting: Meeting, context: ModelContext) async {
        if let decisions = try? await Extraction.decisions(for: meeting) { meeting.decisions = decisions }
        if let chapters = try? await Extraction.chapters(for: meeting), !chapters.isEmpty { meeting.chapters = chapters }
        if meeting.category == .lecture, meeting.flashcards.isEmpty,
           let cards = try? await Extraction.flashcards(for: meeting) { meeting.flashcards = cards }
        TermSuggester.record(from: meeting)
        if AppSettings.autoLockCategories.contains(meeting.categoryRaw) { meeting.isLocked = true }
        try? context.save()
        SpotlightIndex.index(meeting)
        #if os(macOS)
        AutoExport.write(meeting)
        #endif
        NoteReadyNotifier.notify(meeting)
    }

    #if os(macOS)
    /// Sur le Mac : refait avec l'IA locale le résumé (et les noms) des notes récentes faites
    /// sur l'iPhone avec Apple Intelligence, une à la fois. Les notes déjà traitées par l'IA
    /// locale ne sont pas retouchées.
    private static var improving = false
    /// - everything: toutes les notes (traitement de nuit), pas seulement celles des 14 derniers jours.
    static func improveWithLocalAI(context: ModelContext, everything: Bool = false) async {
        guard !improving, AppSettings.autoSummarize else { return }
        let localReady = await LocalLLM.refresh()
        // Sans IA locale, le Mac peut quand même résumer avec Apple Intelligence les notes
        // arrivées sans résumé d'un iPhone qui n'a pas Apple Intelligence (ex. iPhone 15).
        guard localReady || Summarizer.unavailableReason == nil else { return }
        improving = true
        defer { improving = false }
        let recent = everything ? Date.distantPast : Date().addingTimeInterval(-14 * 24 * 3600)
        let all = (try? context.fetch(FetchDescriptor<Meeting>())) ?? []
        let todo = all.filter {
            guard $0.sourceDevice != "Mac", $0.status == .ready, !$0.segments.isEmpty, $0.deletedAt == nil,
                  $0.createdAt > recent, !active.contains($0.id) else { return false }
            if localReady { return !$0.aiEngine.hasPrefix("local") }
            return $0.summary.isEmpty && !$0.aiEngine.hasSuffix("-failed")
        }.sorted { $0.createdAt > $1.createdAt }
        for meeting in todo {
            guard !RecordingController.shared.isBusy else { return }
            active.insert(meeting.id)
            await SpeakerIdentifier.suggestNames(meeting)
            do {
                try await summarize(meeting)
                meeting.errorMessage = ""
            } catch {
                print("Résumo : amélioration locale impossible : \(error)")
                meeting.aiEngine = localReady ? "local-failed" : "apple-failed"
            }
            try? context.save()
            active.remove(meeting.id)
        }
    }
    #endif

    /// Écrit l'audio stocké d'une réunion dans des fichiers temporaires (pour la retranscrire).
    static func audioFiles(of meeting: Meeting) -> [(speaker: String, url: URL)] {
        var out: [(speaker: String, url: URL)] = []
        let dir = FileManager.default.temporaryDirectory
        let speakers = meeting.sourceDevice == "Mac" ? ["Moi", "Participants"] : ["Intervenant", "Participants"]
        for (index, data) in [meeting.micAudio, meeting.systemAudio].enumerated() {
            guard let data else { continue }
            let url = dir.appendingPathComponent("\(meeting.id.uuidString)-\(index).m4a")
            if (try? data.write(to: url, options: .atomic)) != nil { out.append((speaker: speakers[index], url: url)) }
        }
        return out
    }

    /// Refait la séparation des voix et la proposition de noms à partir de l'audio sauvegardé.
    static func reidentifySpeakers(_ meeting: Meeting, context: ModelContext) async {
        let files = audioFiles(of: meeting)
        guard !files.isEmpty else { return }
        await SpeakerIdentifier.identify(meeting, files: files)
        try? context.save()
        files.forEach { try? FileManager.default.removeItem(at: $0.url) }
    }

    /// Nouvelle transcription (ex. mauvaise langue choisie au départ).
    static func retranscribe(_ meeting: Meeting, language: MeetingLanguage, context: ModelContext) async {
        meeting.language = language
        let files = audioFiles(of: meeting)
        guard !files.isEmpty else {
            meeting.errorMessage = "Aucun audio enregistré pour cette réunion."
            return
        }
        await process(meeting, files: files, liveSegments: nil, context: context) { _ in }
        files.forEach { try? FileManager.default.removeItem(at: $0.url) }
    }

    /// Import d'un fichier audio/vidéo (mémo vocal, enregistrement Zoom…).
    /// - configure: réglages appliqués à la note avant son traitement (ex. moments marqués sur la montre).
    static func importFile(_ url: URL, language: MeetingLanguage, context: ModelContext,
                           configure: ((Meeting) -> Void)? = nil) async {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }

        let meeting = Meeting(title: url.deletingPathExtension().lastPathComponent, language: language)
        meeting.autoTitle = true
        // Date réelle de l'enregistrement (fichier Zoom, Mémo vocal…), pas celle de l'import.
        if let created = try? url.resourceValues(forKeys: [.creationDateKey]).creationDate { meeting.createdAt = created }
        let local = FileManager.default.temporaryDirectory.appendingPathComponent("import-\(UUID().uuidString).\(url.pathExtension)")
        do {
            try FileManager.default.copyItem(at: url, to: local)
            let asset = AVURLAsset(url: local)
            meeting.duration = (try? await asset.load(.duration).seconds) ?? 0
            if (try? FileManager.default.attributesOfItem(atPath: local.path)[.size] as? Int) ?? 0 < 200_000_000 {
                meeting.micAudio = try? Data(contentsOf: local)
            }
        } catch {
            meeting.status = .failed
            meeting.errorMessage = error.localizedDescription
        }
        configure?(meeting)
        context.insert(meeting)
        try? context.save()
        guard meeting.status != .failed else { return }
        await process(meeting, files: [(speaker: "Intervenant", url: local)], liveSegments: nil, context: context) { _ in }
        try? FileManager.default.removeItem(at: local)
    }
}

/// Délai d'exécution demandé à iOS quand l'appli passe en arrière-plan pendant un
/// traitement (environ 30 s ; ne suffit pas pour une première préparation de Whisper).
@MainActor
final class BackgroundWork {
    #if os(iOS)
    private var id: UIBackgroundTaskIdentifier = .invalid
    #endif

    init(_ name: String) {
        #if os(iOS)
        id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            MainActor.assumeIsolated { self?.end() }
        }
        #endif
    }

    func end() {
        #if os(iOS)
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
        #endif
    }
}
