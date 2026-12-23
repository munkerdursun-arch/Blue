import SwiftUI
#if os(macOS)
import AppKit
#endif

/// Réglages communs iPhone et Mac.
struct SettingsView: View {
    @AppStorage(SettingsKey.meetingLanguage) private var meetingLanguage = MeetingLanguage.french.rawValue
    @AppStorage(SettingsKey.summaryLanguage) private var summaryLanguage = MeetingLanguage.french.rawValue
    @AppStorage(SettingsKey.dictationLanguage) private var dictationLanguage = MeetingLanguage.french.rawValue
    @AppStorage(SettingsKey.forceWhisper) private var forceWhisper = false
    @AppStorage(SettingsKey.whisperModel) private var whisperModel = WhisperEngine.defaultModel
    @AppStorage(SettingsKey.autoSummarize) private var autoSummarize = true
    @AppStorage(SettingsKey.dictationCleanup) private var dictationCleanup = false
    @AppStorage(SettingsKey.weeklyReview) private var weeklyReview = true
    @State private var showTemplates = false
    @AppStorage(SettingsKey.calendarReminders) private var calendarReminders = true
    @AppStorage(SettingsKey.captureSystemAudio) private var captureSystemAudio = true
    @AppStorage(SettingsKey.meetingDetection) private var meetingDetection = true
    @AppStorage(SettingsKey.autoReminders) private var autoReminders = true
    @AppStorage(SettingsKey.autoOrganize) private var autoOrganize = true
    @AppStorage(SettingsKey.identifySpeakers) private var identifySpeakers = true
    @AppStorage(SettingsKey.recordScreen) private var recordScreen = true
    #if os(macOS)
    @State private var screenPermission = SystemAudioSource.hasPermission
    #endif
    @State private var remindersDenied = false
    #if os(macOS)
    @AppStorage(SettingsKey.aiEngine) private var aiEngine = AIEngine.auto.rawValue
    @AppStorage(SettingsKey.localModel) private var localModel = LocalLLM.defaultModel
    @State private var localStatus = LocalLLM.statusText
    @State private var localReady = LocalLLM.isReady
    #endif

    @State private var engineStatus: [MeetingLanguage: Bool] = [:]

    #if os(macOS)
    private func checkLocal() async {
        localReady = await LocalLLM.refresh()
        localStatus = LocalLLM.statusText
    }
    #endif

    var body: some View {
        Form {
            #if os(macOS)
            Section("Intelligence artificielle") {
                Picker("Moteur des résumés", selection: $aiEngine) {
                    ForEach(AIEngine.allCases) { Text($0.label).tag($0.rawValue) }
                }
                if aiEngine == AIEngine.auto.rawValue {
                    TextField("Modèle Ollama", text: $localModel)
                    Label(localStatus, systemImage: localReady ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(localReady ? .green : .orange)
                    Text("Gratuit et privé : le modèle tourne sur ce Mac, rien n'est envoyé sur Internet. Les notes faites sur l'iPhone sont améliorées par le Mac quand elles y arrivent (iCloud).")
                        .font(.caption).foregroundStyle(.secondary)
                    Button("Vérifier") { Task { await checkLocal() } }
                }
            }
            .task(id: aiEngine + localModel) { await checkLocal() }
            #endif
            Section("Réunions") {
                Picker("Langue parlée", selection: $meetingLanguage) {
                    ForEach(MeetingLanguage.allCases) { Text("\($0.flag) \($0.label)").tag($0.rawValue) }
                }
                Picker("Langue des résumés", selection: $summaryLanguage) {
                    ForEach(MeetingLanguage.outputChoices) { Text("\($0.flag) \($0.label)").tag($0.rawValue) }
                }
                Toggle("Résumé automatique", isOn: $autoSummarize)
                if let reason = Summarizer.unavailableReason {
                    Text(reason).font(.caption).foregroundStyle(.orange)
                }
                Toggle("Rappel 15 min avant les réunions du calendrier", isOn: $calendarReminders)
                    .onChange(of: calendarReminders) { _, on in
                        Task {
                            if on { _ = await CalendarService.shared.requestAccess() }
                            await CalendarService.shared.scheduleReminders()
                        }
                    }
                Toggle("Reconnaître les intervenants (qui parle)", isOn: $identifySpeakers)
                #if os(macOS)
                Toggle("Capturer aussi le son des visios (Zoom, Teams, Meet…)", isOn: $captureSystemAudio)
                Toggle("Enregistrer aussi la vidéo de l'écran", isOn: $recordScreen)
                    .disabled(!captureSystemAudio)
                Toggle("Proposer d'enregistrer quand une visio démarre", isOn: $meetingDetection)
                if captureSystemAudio {
                    HStack {
                        if screenPermission {
                            Label("Autorisation écran et son : accordée", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        } else {
                            Label("Autorisation écran et son : manquante", systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Spacer()
                            Button("Autoriser…") {
                                SystemAudioSource.requestPermission()
                                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                        }
                    }
                    .font(.callout)
                    if !screenPermission {
                        Text("Active Résumo dans la liste, puis quitte et rouvre Résumo : macOS ne prend l'autorisation en compte qu'au redémarrage de l'appli. Si Résumo y figure déjà, retire-le (–) puis ajoute-le de nouveau : une ancienne version de l'appli a pu laisser une autorisation périmée.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                #endif
            }

            Section {
                Button { showTemplates = true } label: { Label("Mes modèles de résumé", systemImage: "wand.and.stars") }
                Toggle("« Ta semaine » chaque vendredi à 17 h", isOn: $weeklyReview)
            } header: {
                Text("Modèles et bilans")
            }

            Section {
                Toggle("Classer automatiquement (catégorie, tags, dossier)", isOn: $autoOrganize)
                Toggle("Rappels intelligents", isOn: $autoReminders)
                    .onChange(of: autoReminders) { _, on in
                        guard on else { return }
                        Task { remindersDenied = !(await RemindersService.shared.requestAccess()) }
                    }
                if remindersDenied {
                    Text("Accès aux Rappels refusé : active-le dans Réglages › Confidentialité › Rappels.")
                        .font(.caption).foregroundStyle(.orange)
                }
            } header: {
                Text("Organisation")
            } footer: {
                Text("Après chaque enregistrement, l'IA choisit une catégorie, ajoute des tags et range la note dans un dossier existant. Les tâches avec une date (« envoyer le devis vendredi ») deviennent des rappels Apple avec une alerte.")
            }

            Section {
                Picker("Langue de dictée", selection: $dictationLanguage) {
                    ForEach(MeetingLanguage.allCases) { Text("\($0.flag) \($0.label)").tag($0.rawValue) }
                }
                Toggle("Nettoyer la dictée avec l'IA (ponctuation, « euh »)", isOn: $dictationCleanup)
            } header: {
                Text("Dictée")
            } footer: {
                #if os(macOS)
                Text("Raccourci global : ⌃⌥D (Contrôle + Option + D). Le texte est collé dans l'appli au premier plan si Résumo a l'autorisation « Accessibilité » ; sinon il est copié.")
                #else
                Text("Le texte dicté est copié dans le presse-papiers. Astuce : associe « Dicter un texte » au bouton Action (Réglages › Bouton Action › Raccourci).")
                #endif
            }

            Section {
                Toggle("Toujours utiliser Whisper", isOn: $forceWhisper)
                Picker("Modèle Whisper", selection: $whisperModel) {
                    ForEach(WhisperEngine.models, id: \.id) { Text($0.label).tag($0.id) }
                }
                ForEach(MeetingLanguage.allCases.filter { $0 != .auto }) { lang in
                    HStack {
                        Text("\(lang.flag) \(lang.label)")
                        Spacer()
                        switch engineStatus[lang] {
                        case .some(true): Text("Moteur Apple, en direct").foregroundStyle(.green)
                        case .some(false): Text("Whisper, après l'enregistrement").foregroundStyle(.orange)
                        case .none: ProgressView().controlSize(.small)
                        }
                    }
                    .font(.callout)
                }
            } header: {
                Text("Transcription (100 % sur l'appareil)")
            } footer: {
                Text("Le moteur Apple transcrit en direct : la note est prête quelques secondes après l'arrêt. Whisper sert pour les langues que le moteur Apple ne gère pas et pour le mode « Auto » ; il travaille après l'enregistrement et son modèle est téléchargé puis optimisé la 1re fois (plusieurs minutes). « Toujours utiliser Whisper » est donc beaucoup plus lent : à laisser désactivé pour le français et l'anglais.")
            }

            Section("Confidentialité") {
                Label("Audio, transcriptions et résumés restent sur tes appareils et dans ton iCloud privé. Aucun serveur tiers.", systemImage: "lock.shield")
                    .font(.callout)
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showTemplates) {
            NavigationStack {
                TemplatesView()
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { showTemplates = false } } }
            }
            #if os(macOS)
            .frame(minWidth: 480, minHeight: 480)
            #endif
        }
        .onChange(of: weeklyReview) { _, _ in Task { await CalendarService.shared.scheduleReminders() } }
        .task {
            #if os(macOS)
            screenPermission = SystemAudioSource.hasPermission
            #endif
            for lang in MeetingLanguage.allCases where lang != .auto {
                if let locale = lang.appleLocale { engineStatus[lang] = await SpeechSupport.appleSupports(locale) }
            }
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 560)
        #endif
    }
}
