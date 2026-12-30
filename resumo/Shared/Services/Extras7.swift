import AVFoundation
import Foundation
import Observation
import Speech
import SwiftData
#if os(iOS)
import MediaPlayer
#endif

// Lot 7 : partage entre proches, sauvegarde automatique, doublons, lecture à voix haute,
// question à voix haute, marquage avec les AirPods, démarrage d'une réunion préparée.

// MARK: - #1 Envoyer une note à un proche (fichier .resumo)

enum SharedNoteFile {
    /// Fichier « Titre.resumo » d'une seule note, avec l'audio et les photos.
    /// Le destinataire l'ouvre dans Résumo (AirDrop, Messages, Mail, Fichiers) : la note est ajoutée chez lui.
    @MainActor
    static func write(_ meeting: Meeting) throws -> URL {
        var export = BackupExport(meetings: [meeting], includeAudio: true)
        // Le dossier et le verrouillage sont propres à l'expéditeur.
        for i in export.file.notes.indices {
            export.file.notes[i].full?.folderID = ""
            export.file.notes[i].full?.isLocked = false
            export.file.notes[i].full?.deletedAt = nil
        }
        let name = meeting.title.isEmpty ? "Note" : meeting.title
        let safe = String(name.map { "/:\\?%*|\"<>".contains($0) ? "-" : $0 }).prefix(60)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("\(safe).resumo")
        try export.jsonData.write(to: url, options: .atomic)
        return url
    }

    enum Outcome {
        case imported(Int)
        case alreadyThere
        case needsPassword
        case audio
        case failed(String)
    }

    /// Ouvre un fichier reçu (« Ouvrir dans Résumo », Finder, AirDrop) : note partagée ou audio à transcrire.
    @MainActor
    static func open(_ url: URL, context: ModelContext) async -> Outcome {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let ext = url.pathExtension.lowercased()
        if ext == "resumo" || ext == "json" {
            guard let data = try? Data(contentsOf: url) else { return .failed("Fichier illisible.") }
            if BackupImporter.isEncrypted(data) { return .needsPassword }
            do {
                let file = try BackupImporter.decode(data, password: nil)
                let result = try BackupImporter.restore(file, context: context)
                try? context.save()
                return result.added > 0 ? .imported(result.added) : .alreadyThere
            } catch {
                return .failed(error.localizedDescription)
            }
        }
        // Audio ou vidéo : copie locale puis transcription comme un import.
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("recu-\(UUID().uuidString).\(ext.isEmpty ? "m4a" : ext)")
        do {
            try FileManager.default.copyItem(at: url, to: copy)
        } catch {
            return .failed("Copie impossible : \(error.localizedDescription)")
        }
        await MeetingProcessor.importFile(copy, language: AppSettings.meetingLanguage, context: context)
        return .audio
    }

    static func message(_ outcome: Outcome) -> String {
        switch outcome {
        case .imported(let n): return n > 1 ? "\(n) notes ajoutées à ta bibliothèque." : "Note ajoutée à ta bibliothèque."
        case .alreadyThere: return "Cette note est déjà dans ta bibliothèque."
        case .needsPassword: return "Ce fichier est une sauvegarde protégée par un mot de passe : ouvre-la depuis Réglages › Stockage › Restaurer une sauvegarde."
        case .audio: return "Audio reçu : la transcription est en cours, la note apparaîtra dans la bibliothèque."
        case .failed(let reason): return "Ouverture impossible : \(reason)"
        }
    }
}

// MARK: - #2 Sauvegarde automatique chiffrée (Mac, chaque semaine, dans iCloud Drive)

#if os(macOS)
import Security

enum AutoBackupError: LocalizedError {
    case noPassword
    var errorDescription: String? { "Choisis d'abord un mot de passe pour la sauvegarde automatique." }
}

@MainActor
enum AutoBackup {
    static let enabledKey = "autoBackupEnabled"
    static let audioKey = "autoBackupAudio"
    static let lastKey = "autoBackupLast"
    private static let account = "resumo.autoBackupPassword"
    static let keep = 4

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }
    static var lastDate: Date? { UserDefaults.standard.object(forKey: lastKey) as? Date }

    /// iCloud Drive/Résumo/Sauvegardes si iCloud Drive est actif, sinon Documents/Résumo/Sauvegardes.
    static var folder: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let drive = home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
        let base = FileManager.default.fileExists(atPath: drive.path) ? drive : home.appendingPathComponent("Documents")
        return base.appendingPathComponent("Résumo/Sauvegardes")
    }

    static var isInICloudDrive: Bool { folder.path.contains("Mobile Documents") }

    // Mot de passe gardé dans le trousseau du Mac (jamais en clair dans les réglages).
    static var password: String? {
        get {
            var item: CFTypeRef?
            let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: account,
                                        kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
            guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
            return String(data: data, encoding: .utf8)
        }
        set {
            let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: account]
            SecItemDelete(query as CFDictionary)
            guard let newValue, !newValue.isEmpty, let data = newValue.data(using: .utf8) else { return }
            var add = query
            add[kSecValueData as String] = data
            SecItemAdd(add as CFDictionary, nil)
        }
    }

    /// Sauvegarde si la dernière a plus de 7 jours (appelé quand l'appli devient active).
    static func runIfDue(context: ModelContext) {
        guard isEnabled, password != nil else { return }
        if let last = lastDate, Date().timeIntervalSince(last) < 7 * 86_400 { return }
        _ = try? run(context: context)
    }

    /// Écrit une sauvegarde chiffrée et ne garde que les \(keep) plus récentes.
    @discardableResult
    static func run(context: ModelContext) throws -> URL {
        guard let password, !password.isEmpty else { throw AutoBackupError.noPassword }
        let notes = (try? context.fetch(FetchDescriptor<Meeting>())) ?? []
        let folders = (try? context.fetch(FetchDescriptor<Folder>())) ?? []
        let prepared = (try? context.fetch(FetchDescriptor<PreparedMeeting>())) ?? []
        let export = BackupExport(meetings: notes, folders: folders, prepared: prepared,
                                  includeAudio: UserDefaults.standard.bool(forKey: audioKey))
        let data = try BackupCrypto.encrypt(export.jsonData, password: password)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let stamp = Date().formatted(.iso8601.year().month().day().dateSeparator(.dash))
        let url = folder.appendingPathComponent("Résumo-auto-\(stamp).resumo")
        try data.write(to: url, options: .atomic)
        UserDefaults.standard.set(Date(), forKey: lastKey)
        // Rotation : on garde les plus récentes.
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("Résumo-auto-") }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        for old in files.dropFirst(keep) { try? FileManager.default.removeItem(at: old) }
        return url
    }
}
#endif

// MARK: - #3 / #4 Deux appareils sur la même réunion : repérage et fusion

enum DuplicateFinder {
    /// Autre note enregistrée en même temps (au moins 60 % de la plus courte en commun).
    static func twin(of meeting: Meeting, in notes: [Meeting]) -> Meeting? {
        guard meeting.deletedAt == nil, meeting.duration >= 60 else { return nil }
        let a = (meeting.createdAt, meeting.createdAt.addingTimeInterval(meeting.duration))
        return notes.first { other in
            guard other.id != meeting.id, other.deletedAt == nil, other.duration >= 60,
                  !other.tags.contains("combiné"), !meeting.tags.contains("combiné") else { return false }
            let b = (other.createdAt, other.createdAt.addingTimeInterval(other.duration))
            let overlap = min(a.1, b.1).timeIntervalSince(max(a.0, b.0))
            return overlap >= 0.6 * min(meeting.duration, other.duration)
        }
    }

    /// Fusionne deux enregistrements de la même réunion. La note la plus complète est gardée ;
    /// l'autre lui apporte ce qui lui manque (notes, moments, tâches, décisions, photos, audio),
    /// puis part à la corbeille (récupérable 30 jours).
    @MainActor
    @discardableResult
    static func merge(_ x: Meeting, _ y: Meeting, context: ModelContext) -> Meeting {
        let (keep, other) = x.transcriptText.count >= y.transcriptText.count ? (x, y) : (y, x)
        let offset = other.createdAt.timeIntervalSince(keep.createdAt)

        keep.timedNotes = (keep.timedNotes + other.timedNotes.map { var n = $0; n.time = max(0, n.time + offset); n.photoIndex = nil; return n }
            .filter { !$0.text.isEmpty })
            .sorted { $0.time < $1.time }
        keep.highlights = (keep.highlights + other.highlights.map { max(0, $0 + offset) }).sorted()
        let known = Set(keep.actionItems.map { $0.task.lowercased() })
        keep.actionItems += other.actionItems.filter { !known.contains($0.task.lowercased()) }
        let decisions = Set(keep.decisions.map { $0.lowercased() })
        keep.decisions += other.decisions.filter { !decisions.contains($0.lowercased()) }
        if keep.photosData == nil { keep.photosData = other.photosData }
        if keep.micAudio == nil { keep.micAudio = other.micAudio }
        if keep.agendaJSON.isEmpty { keep.agendaJSON = other.agendaJSON }
        if keep.project.isEmpty { keep.project = other.project }
        let names = Set(keep.attendeeNames.map { $0.lowercased() })
        let extra = other.attendeeNames.filter { !names.contains($0.lowercased()) }
        if !extra.isEmpty { keep.attendees = (keep.attendeeNames + extra).joined(separator: ", ") }
        if keep.title.isEmpty || keep.autoTitle, !other.autoTitle, !other.title.isEmpty { keep.title = other.title }
        other.deletedAt = Date()
        try? context.save()
        return keep
    }
}

// MARK: - #11 Lecture à voix haute (bilan de la semaine, résumé d'une note)

@MainActor
@Observable
final class SpeechReader: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = SpeechReader()
    private let synthesizer = AVSpeechSynthesizer()
    private(set) var speakingID: String?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func toggle(_ text: String, id: String, language: MeetingLanguage = AppSettings.summaryLanguage) {
        if speakingID == id { stop(); return }
        stop()
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        let utterance = AVSpeechUtterance(string: Self.plain(text))
        utterance.voice = AVSpeechSynthesisVoice(language: language == .auto ? "fr-FR" : language.rawValue)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        speakingID = id
        synthesizer.speak(utterance)
    }

    func stop() {
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
        speakingID = nil
    }

    // Utilisé par le bouton « Lire le résumé » de la note.
    var isSpeaking: Bool { speakingID != nil }

    func toggle(_ text: String, language: String) {
        if isSpeaking { stop(); return }
        toggle(text, id: "summary", language: MeetingLanguage(rawValue: language) ?? .french)
    }

    /// Retire la mise en forme Markdown pour une lecture naturelle.
    static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: #"[#*_`>]+"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"^\s*[-•]\s*"#, with: "", options: [.regularExpression])
            .replacingOccurrences(of: "\n- ", with: "\n")
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.speakingID = nil }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.speakingID = nil }
    }
}

// MARK: - #10 Poser sa question à voix haute (reconnaissance sur l'appareil)

@MainActor
@Observable
final class VoiceQuestion {
    private(set) var isListening = false
    private(set) var text = ""
    private(set) var problem: String?
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?

    func start(language: MeetingLanguage = AppSettings.meetingLanguage) async {
        problem = nil
        text = ""
        let status = await withCheckedContinuation { cont in SFSpeechRecognizer.requestAuthorization { cont.resume(returning: $0) } }
        guard status == .authorized else { problem = "Autorise la reconnaissance vocale dans les Réglages."; return }
        guard await AVAudioApplication.requestRecordPermission() else { problem = "Autorise le micro dans les Réglages."; return }
        let locale = Locale(identifier: language == .auto ? "fr-FR" : language.rawValue)
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable else {
            problem = "Reconnaissance vocale indisponible pour cette langue."; return
        }
        guard !RecordingController.shared.isRecording else { problem = "Un enregistrement est en cours."; return }
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.record, mode: .measurement)
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
        self.request = request
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else { problem = "Aucun micro disponible."; return }
        input.installTap(onBus: 0, bufferSize: 2048, format: format) { buffer, _ in request.append(buffer) }
        do {
            engine.prepare()
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            problem = "Le micro n'a pas démarré : \(error.localizedDescription)"
            return
        }
        isListening = true
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let transcript = result?.bestTranscription.formattedString
            let final = result?.isFinal ?? false
            Task { @MainActor in
                guard let self else { return }
                if let transcript { self.text = transcript }
                if final || error != nil { self.finish() }
            }
        }
    }

    /// Arrête l'écoute et renvoie la question entendue.
    @discardableResult
    func stop() -> String {
        request?.endAudio()
        finish()
        return text
    }

    private func finish() {
        guard isListening else { return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        task?.finish()
        task = nil
        request = nil
        isListening = false
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }
}

// MARK: - #15 Marquer un moment avec les AirPods (expérimental, iPhone)

#if os(iOS)
/// Pendant un enregistrement, un appui sur les AirPods (lecture/pause ou piste suivante)
/// ajoute un repère. Dépend de iOS, qui doit considérer Résumo comme l'appli « en cours de lecture ».
@MainActor
enum RemoteMarker {
    static let settingKey = "airpodsMarker"
    private static var targets: [(MPRemoteCommand, Any)] = []

    static func activate(title: String) {
        guard UserDefaults.standard.bool(forKey: settingKey), targets.isEmpty else { return }
        let center = MPRemoteCommandCenter.shared()
        let mark: (MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus = { _ in
            Task { @MainActor in
                RecordingController.shared.addHighlight()
                Haptics.tap()
            }
            return .success
        }
        for command in [center.togglePlayPauseCommand, center.playCommand, center.pauseCommand, center.nextTrackCommand] {
            command.isEnabled = true
            targets.append((command, command.addTarget(handler: mark)))
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: title.isEmpty ? "Enregistrement Résumo" : title,
            MPMediaItemPropertyArtist: "Résumo · appuie pour marquer un moment",
            MPNowPlayingInfoPropertyPlaybackRate: 1.0,
        ]
    }

    static func deactivate() {
        for (command, target) in targets { command.removeTarget(target) }
        targets.removeAll()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }
}
#endif

// MARK: - #5 / #6 Démarrer une réunion préparée (notification, widget)

extension RecordingController {
    /// Démarre l'enregistrement avec l'ordre du jour et les participants d'une réunion préparée.
    func startPrepared(id: UUID) async {
        let context = ModelStore.shared.mainContext
        guard let prepared = try? context.fetch(FetchDescriptor<PreparedMeeting>(predicate: #Predicate { $0.id == id })).first else {
            await start()
            return
        }
        let people = prepared.participants
        category = .meeting
        await start(title: prepared.title, attendees: people.map(\.name).joined(separator: ", "),
                    calendarEventID: prepared.calendarEventID, participants: people,
                    agenda: prepared.agenda, preparedID: prepared.id)
    }
}
