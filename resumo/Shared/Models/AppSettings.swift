import Foundation

/// Clés des réglages (utilisées par @AppStorage dans les vues et lues ici ailleurs).
enum SettingsKey {
    static let meetingLanguage = "meetingLanguage"
    static let summaryLanguage = "summaryLanguage"
    static let dictationLanguage = "dictationLanguage"
    static let forceWhisper = "forceWhisper"
    static let whisperModel = "whisperModel"
    static let autoSummarize = "autoSummarize"
    static let dictationCleanup = "dictationCleanup"
    static let calendarReminders = "calendarReminders"
    static let captureSystemAudio = "captureSystemAudio"
    static let meetingDetection = "meetingDetection"
    static let autoReminders = "autoReminders"
    static let autoOrganize = "autoOrganize"
    static let identifySpeakers = "identifySpeakers"
    static let recordScreen = "recordScreen"
    static let aiEngine = "aiEngine"
    static let localModel = "localModel"
    static let myName = "myName"
    static let weeklyReview = "weeklyReview"
    static let vocabulary = "customVocabulary"
    static let appLock = "appLock"
    static let audioRetentionMonths = "audioRetentionMonths"
    static let watchFolder = "watchFolderPath"
    static let watchVoiceMemos = "watchVoiceMemos"
    static let multilingual = "multilingual"
    static let liveSummary = "liveSummary"
    static let nightProcessing = "nightProcessing"
    static let floatingWindow = "floatingWindow"
    static let siteURL = "privateSiteURL"
    static let contactEmails = "contactEmails"
    static let redactSharing = "redactSharing"
    static let consentReminder = "consentReminder"
    static let noiseReduction = "noiseReduction"
    static let autoArchiveMonths = "autoArchiveMonths"
    static let autoLockCategories = "autoLockCategories"
    static let noteReadyNotification = "noteReadyNotification"
    static let autoExportFolder = "autoExportFolder"
    static let readingFontSize = "readingFontSize"
    static let liveSubtitles = "liveSubtitles"
    static let subtitleLanguage = "subtitleLanguage"
    static let suggestedTerms = "suggestedTerms"
    static let dismissedTerms = "dismissedTerms"
    static let iCloudSettingsSync = "iCloudSettingsSync"
}

/// Moteur d'IA pour les résumés et les noms des intervenants.
enum AIEngine: String, CaseIterable, Identifiable {
    /// IA locale (Ollama) si elle est prête sur ce Mac, sinon Apple Intelligence.
    case auto
    /// Toujours Apple Intelligence (petit modèle intégré).
    case apple
    var id: String { rawValue }
    var label: String {
        switch self {
        case .auto: return "IA locale gratuite (Ollama), sinon Apple"
        case .apple: return "Apple Intelligence uniquement"
        }
    }
}

enum AppSettings {
    private static var d: UserDefaults { .standard }

    static func registerDefaults() {
        d.register(defaults: [
            SettingsKey.meetingLanguage: MeetingLanguage.french.rawValue,
            SettingsKey.summaryLanguage: MeetingLanguage.french.rawValue,
            SettingsKey.dictationLanguage: MeetingLanguage.french.rawValue,
            SettingsKey.forceWhisper: false,
            SettingsKey.whisperModel: WhisperEngine.defaultModel,
            SettingsKey.autoSummarize: true,
            SettingsKey.dictationCleanup: false,
            SettingsKey.calendarReminders: true,
            SettingsKey.captureSystemAudio: true,
            SettingsKey.meetingDetection: true,
            SettingsKey.autoReminders: true,
            SettingsKey.autoOrganize: true,
            SettingsKey.identifySpeakers: true,
            SettingsKey.recordScreen: true,
            SettingsKey.aiEngine: AIEngine.auto.rawValue,
            SettingsKey.localModel: LocalLLM.defaultModel,
            SettingsKey.myName: "",
            SettingsKey.weeklyReview: true,
            SettingsKey.vocabulary: "Résumo\nMemora",
            SettingsKey.appLock: false,
            SettingsKey.audioRetentionMonths: 0,
            SettingsKey.watchFolder: "",
            SettingsKey.watchVoiceMemos: false,
            SettingsKey.multilingual: false,
            SettingsKey.liveSummary: true,
            SettingsKey.nightProcessing: true,
            SettingsKey.floatingWindow: true,
            SettingsKey.redactSharing: true,
            SettingsKey.consentReminder: true,
            SettingsKey.noiseReduction: true,
            SettingsKey.autoArchiveMonths: 0,
            SettingsKey.autoLockCategories: "",
            SettingsKey.noteReadyNotification: true,
            SettingsKey.autoExportFolder: "",
            SettingsKey.readingFontSize: 19.0,
            SettingsKey.liveSubtitles: false,
            SettingsKey.subtitleLanguage: MeetingLanguage.english.rawValue,
            SettingsKey.iCloudSettingsSync: true,
        ])
    }

    static var meetingLanguage: MeetingLanguage {
        MeetingLanguage(rawValue: d.string(forKey: SettingsKey.meetingLanguage) ?? "") ?? .french
    }
    static var summaryLanguage: MeetingLanguage {
        MeetingLanguage(rawValue: d.string(forKey: SettingsKey.summaryLanguage) ?? "") ?? .french
    }
    static var dictationLanguage: MeetingLanguage {
        MeetingLanguage(rawValue: d.string(forKey: SettingsKey.dictationLanguage) ?? "") ?? .french
    }
    static var forceWhisper: Bool { d.bool(forKey: SettingsKey.forceWhisper) }
    static var whisperModel: String { d.string(forKey: SettingsKey.whisperModel) ?? WhisperEngine.defaultModel }
    static var autoSummarize: Bool { d.bool(forKey: SettingsKey.autoSummarize) }
    static var dictationCleanup: Bool { d.bool(forKey: SettingsKey.dictationCleanup) }
    /// Vocabulaire personnel : un terme par ligne (ou séparés par des virgules).
    static var vocabulary: [String] {
        (d.string(forKey: SettingsKey.vocabulary) ?? "")
            .components(separatedBy: CharacterSet(charactersIn: ",;\n"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
    static var appLock: Bool { d.bool(forKey: SettingsKey.appLock) }
    /// 0 = garder l'audio pour toujours.
    static var audioRetentionMonths: Int { d.integer(forKey: SettingsKey.audioRetentionMonths) }
    static var multilingual: Bool { d.bool(forKey: SettingsKey.multilingual) }
    static var liveSummary: Bool { d.bool(forKey: SettingsKey.liveSummary) }
    static var nightProcessing: Bool { d.bool(forKey: SettingsKey.nightProcessing) }
    static var floatingWindow: Bool { d.bool(forKey: SettingsKey.floatingWindow) }
    /// Adresse de ton site privé (protégé par Cloudflare Access), ex. https://notes.exemple.fr
    static var siteURL: String { (d.string(forKey: SettingsKey.siteURL) ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
    /// Adresses e-mail mémorisées par nom (saisies une fois pour envoyer un compte rendu).
    static var contactEmails: [String: String] {
        get { (d.dictionary(forKey: SettingsKey.contactEmails) as? [String: String]) ?? [:] }
        set { d.set(newValue, forKey: SettingsKey.contactEmails) }
    }
    static var weeklyReview: Bool { d.bool(forKey: SettingsKey.weeklyReview) }
    static var redactSharing: Bool { d.bool(forKey: SettingsKey.redactSharing) }
    static var consentReminder: Bool { d.bool(forKey: SettingsKey.consentReminder) }
    static var noiseReduction: Bool { d.bool(forKey: SettingsKey.noiseReduction) }
    /// 0 = jamais d'archivage automatique.
    static var autoArchiveMonths: Int { d.integer(forKey: SettingsKey.autoArchiveMonths) }
    /// Catégories verrouillées automatiquement (rawValue de NoteCategory).
    static var autoLockCategories: Set<String> {
        get { Set((d.string(forKey: SettingsKey.autoLockCategories) ?? "").split(separator: ",").map(String.init)) }
        set { d.set(newValue.sorted().joined(separator: ","), forKey: SettingsKey.autoLockCategories) }
    }
    static var noteReadyNotification: Bool { d.bool(forKey: SettingsKey.noteReadyNotification) }
    static var autoExportFolder: String { d.string(forKey: SettingsKey.autoExportFolder) ?? "" }
    static var liveSubtitles: Bool { d.bool(forKey: SettingsKey.liveSubtitles) }
    static var subtitleLanguage: MeetingLanguage {
        MeetingLanguage(rawValue: d.string(forKey: SettingsKey.subtitleLanguage) ?? "") ?? .english
    }
    /// Termes nouveaux repérés dans les transcriptions, proposés pour le vocabulaire.
    static var suggestedTerms: [String] {
        get { d.stringArray(forKey: SettingsKey.suggestedTerms) ?? [] }
        set { d.set(Array(newValue.prefix(40)), forKey: SettingsKey.suggestedTerms) }
    }
    static var dismissedTerms: [String] {
        get { d.stringArray(forKey: SettingsKey.dismissedTerms) ?? [] }
        set { d.set(Array(newValue.suffix(300)), forKey: SettingsKey.dismissedTerms) }
    }
    static var iCloudSettingsSync: Bool { d.bool(forKey: SettingsKey.iCloudSettingsSync) }
    /// Ajoute des termes au vocabulaire personnel (sans doublon).
    static func addToVocabulary(_ terms: [String]) {
        var current = vocabulary
        for t in terms where !current.contains(where: { $0.caseInsensitiveCompare(t) == .orderedSame }) { current.append(t) }
        d.set(current.joined(separator: "\n"), forKey: SettingsKey.vocabulary)
    }
    static var calendarReminders: Bool { d.bool(forKey: SettingsKey.calendarReminders) }
    static var captureSystemAudio: Bool { d.bool(forKey: SettingsKey.captureSystemAudio) }
    static var meetingDetection: Bool { d.bool(forKey: SettingsKey.meetingDetection) }
    static var autoReminders: Bool { d.bool(forKey: SettingsKey.autoReminders) }
    static var autoOrganize: Bool { d.bool(forKey: SettingsKey.autoOrganize) }
    static var identifySpeakers: Bool { d.bool(forKey: SettingsKey.identifySpeakers) }
    static var recordScreen: Bool { d.bool(forKey: SettingsKey.recordScreen) }
    static var aiEngine: AIEngine { AIEngine(rawValue: d.string(forKey: SettingsKey.aiEngine) ?? "") ?? .auto }
    static var localModel: String { d.string(forKey: SettingsKey.localModel) ?? LocalLLM.defaultModel }
    /// Prénom de l'utilisateur (pour ne pas le confondre avec les autres participants).
    static var myName: String { (d.string(forKey: SettingsKey.myName) ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
}
