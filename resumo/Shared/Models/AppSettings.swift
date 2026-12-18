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
    static var calendarReminders: Bool { d.bool(forKey: SettingsKey.calendarReminders) }
    static var captureSystemAudio: Bool { d.bool(forKey: SettingsKey.captureSystemAudio) }
    static var meetingDetection: Bool { d.bool(forKey: SettingsKey.meetingDetection) }
    static var autoReminders: Bool { d.bool(forKey: SettingsKey.autoReminders) }
    static var autoOrganize: Bool { d.bool(forKey: SettingsKey.autoOrganize) }
    static var identifySpeakers: Bool { d.bool(forKey: SettingsKey.identifySpeakers) }
    static var recordScreen: Bool { d.bool(forKey: SettingsKey.recordScreen) }
}
