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
    @AppStorage("airpodsMarker") private var airpodsMarker = false
    @AppStorage(LiveCopilot.settingKey) private var liveCopilot = true
    @AppStorage(MorningBriefing.settingKey) private var morningBriefing = false
    @AppStorage(CommitmentLoop.nudgeKey) private var taskNudges = true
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

    @AppStorage(SettingsKey.vocabulary) private var vocabulary = ""
    @AppStorage(SettingsKey.siteURL) private var siteURL = ""
    @AppStorage(SettingsKey.floatingWindow) private var floatingWindow = true
    @AppStorage(SettingsKey.nightProcessing) private var nightProcessing = true
    @AppStorage(SettingsKey.watchVoiceMemos) private var watchVoiceMemos = false
    @AppStorage(SettingsKey.watchFolder) private var watchFolder = ""
    @AppStorage(SettingsKey.appLock) private var appLock = false
    @AppStorage(SettingsKey.multilingual) private var multilingual = false
    @AppStorage(SettingsKey.liveSummary) private var liveSummary = true
    @State private var showVoices = false
    @State private var showSetup = false
    @State private var showSync = false
    @State private var showArchives = false
    @AppStorage(SettingsKey.redactSharing) private var redactSharing = true
    @AppStorage(SettingsKey.consentReminder) private var consentReminder = true
    @AppStorage(SettingsKey.noiseReduction) private var noiseReduction = true
    @AppStorage(SettingsKey.noteReadyNotification) private var noteReadyNotification = true
    @AppStorage(SettingsKey.liveSubtitles) private var liveSubtitles = false
    @AppStorage(SettingsKey.subtitleLanguage) private var subtitleLanguage = MeetingLanguage.english.rawValue
    @AppStorage(SettingsKey.iCloudSettingsSync) private var iCloudSettingsSync = true
    @AppStorage(SettingsKey.autoExportFolder) private var autoExportFolder = ""
    @State private var autoLock = AppSettings.autoLockCategories
    @State private var showStorage = false
    @State private var showDiagnostics = false

    /// Feuille avec barre de navigation et bouton de fermeture.
    private func sheetStack<V: View>(_ close: String, @ViewBuilder _ content: () -> V) -> some View {
        SheetContainer(close: close, content: content())
    }

    var body: some View {
        Form {
            Section {
                Button { showSetup = true } label: { Label("Assistant de configuration", systemImage: "checklist.checked") }
                Button { showSync = true } label: { Label("État de la synchronisation iCloud", systemImage: "icloud") }
            }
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
                Toggle("Souffleur pendant les réunions", isOn: $liveCopilot)
                #if os(iOS)
                Toggle("Marquer un moment avec les AirPods (expérimental)", isOn: $airpodsMarker)
                #endif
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
                Toggle("Briefing du matin à 7 h 45", isOn: $morningBriefing)
                    .onChange(of: morningBriefing) { _, _ in Task { await CalendarService.shared.scheduleReminders() } }
                Toggle("Rappels d'échéance et relances des tâches", isOn: $taskNudges)
                    .onChange(of: taskNudges) { _, _ in Task { await CalendarService.shared.scheduleReminders() } }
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

            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Vocabulaire personnel")
                    TextEditor(text: $vocabulary)
                        .font(.callout)
                        .frame(minHeight: 70)
                        .scrollContentBackground(.hidden)
                        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                }
                Button("Voix mémorisées (\(VoiceprintStore.all().count))") { showVoices = true }
                Toggle("Réunions en plusieurs langues (français, turc, anglais)", isOn: $multilingual)
                Toggle("Résumé en direct pendant l'enregistrement", isOn: $liveSummary)
                Toggle("Réduire le bruit avant la transcription", isOn: $noiseReduction)
                Toggle("Sous-titres traduits pendant l'enregistrement", isOn: $liveSubtitles)
                if liveSubtitles {
                    Picker("Traduire en", selection: $subtitleLanguage) {
                        ForEach(MeetingLanguage.allCases.filter { $0 != .auto }) { Text("\($0.flag) \($0.label)").tag($0.rawValue) }
                    }
                }
                Toggle("Partager voix et vocabulaire entre mes appareils (iCloud)", isOn: $iCloudSettingsSync)
                    .onChange(of: iCloudSettingsSync) { _, on in if on { CloudSettingsSync.start() } }
                SuggestedTermsView()
            } header: {
                Text("Reconnaissance")
            } footer: {
                Text("Un terme par ligne : noms de produits, de clients, sigles. Ils sont mieux reconnus et bien orthographiés dans les résumés. Les voix sont apprises quand tu renommes un intervenant. La réduction du bruit travaille sur une copie : l'audio d'origine n'est jamais modifié. Les sous-titres sont traduits sur l'appareil (langues à télécharger la 1re fois).")
            }

            Section {
                TextField("Adresse de ton site privé", text: $siteURL, prompt: Text("https://notes.exemple.fr"))
                    .textContentType(.URL)
                    #if os(iOS)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    #endif
                Toggle("Notification « note prête » avec le début du résumé", isOn: $noteReadyNotification)
                #if os(macOS)
                HStack {
                    Text("Export Markdown automatique")
                    Spacer()
                    Text(autoExportFolder.isEmpty ? "Désactivé" : URL(fileURLWithPath: autoExportFolder).lastPathComponent)
                        .foregroundStyle(.secondary).lineLimit(1)
                    Button("Choisir…") { AutoExport.chooseFolder() }
                    if !autoExportFolder.isEmpty { Button("Retirer") { autoExportFolder = "" } }
                }
                Button { LocalWebServer.shared.open() } label: { Label("Ouvrir la version web (sur ce Mac)", systemImage: "safari") }
                Toggle("Petite fenêtre flottante pendant les visios", isOn: $floatingWindow)
                Toggle("Traitement de nuit (22 h – 7 h, sur secteur)", isOn: $nightProcessing)
                Toggle("Importer les Mémos vocaux automatiquement", isOn: $watchVoiceMemos)
                HStack {
                    Text("Dossier surveillé")
                    Spacer()
                    Text(watchFolder.isEmpty ? "Aucun" : URL(fileURLWithPath: watchFolder).lastPathComponent)
                        .foregroundStyle(.secondary).lineLimit(1)
                    Button("Choisir…") { FolderWatcher.chooseFolder() }
                    if !watchFolder.isEmpty { Button("Retirer") { FolderWatcher.clearFolder() } }
                }
                #endif
            } header: {
                Text("Partage et automatismes")
            } footer: {
                #if os(macOS)
                Text("Le lien privé ouvre une note sur ton site (non public, connexion iCloud requise). Le dossier surveillé importe tout nouvel audio ou vidéo (enregistrements Zoom, Teams…). Les Mémos vocaux sont lus dans leur dossier iCloud sur ce Mac.")
                #else
                Text("Le lien privé ouvre une note sur ton site (non public, connexion iCloud requise).")
                #endif
            }

            Section {
                Toggle("Verrouiller Résumo avec Face ID", isOn: $appLock)
                DisclosureGroup("Verrouiller automatiquement certaines catégories") {
                    ForEach(NoteCategory.allCases) { category in
                        Toggle(isOn: Binding(get: { autoLock.contains(category.rawValue) }, set: { on in
                            if on { autoLock.insert(category.rawValue) } else { autoLock.remove(category.rawValue) }
                            AppSettings.autoLockCategories = autoLock
                        })) { Label(category.pluralLabel, systemImage: category.symbol) }
                    }
                }
                Toggle("Masquer les données sensibles au partage", isOn: $redactSharing)
                Toggle("Rappeler de demander l'accord avant d'enregistrer", isOn: $consentReminder)
                Button("Archives") { showArchives = true }
                Button("Stockage, sauvegarde et corbeille") { showStorage = true }
                Button("Diagnostic") { showDiagnostics = true }
                Label("Audio, transcriptions et résumés restent sur tes appareils et dans ton iCloud privé. Aucun serveur tiers.", systemImage: "lock.shield")
                    .font(.callout)
            } header: {
                Text("Confidentialité et fiabilité")
            } footer: {
                Text("Siri demande toujours que l'appareil soit déverrouillé avant de lire tes notes, et ne lit jamais une note verrouillée. Le masquage remplace téléphones, IBAN, cartes, e-mails et adresses dans les exports et partages ; la note elle-même n'est pas modifiée.")
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showVoices) { sheetStack("OK") { VoicesView() } }
        .sheet(isPresented: $showStorage) { sheetStack("OK") { StorageView() } }
        .sheet(isPresented: $showDiagnostics) { sheetStack("OK") { DiagnosticsView() } }
        .sheet(isPresented: $showSetup) { sheetStack("OK") { SetupAssistantView() } }
        .sheet(isPresented: $showSync) { sheetStack("OK") { SyncStatusView() } }
        .sheet(isPresented: $showArchives) { sheetStack("OK") { ArchivesView() } }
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

/// Feuille avec NavigationStack et bouton « OK ».
struct SheetContainer<Content: View>: View {
    let close: String
    let content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            content.toolbar { ToolbarItem(placement: .confirmationAction) { Button(close) { dismiss() } } }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 520)
        #endif
    }
}

/// Voix mémorisées : liste et oubli.
struct VoicesView: View {
    @State private var entries = VoiceprintStore.all()

    var body: some View {
        List {
            if entries.isEmpty {
                ContentUnavailableView("Aucune voix mémorisée", systemImage: "waveform.badge.person.crop",
                                       description: Text("Dans une note, onglet Transcription, renomme « Intervenant 2 » en « Mélissa » : sa voix sera reconnue aux prochaines réunions."))
            }
            ForEach(entries.keys.sorted(), id: \.self) { name in
                HStack {
                    Image(systemName: "person.wave.2").foregroundStyle(Theme.accent)
                    VStack(alignment: .leading) {
                        Text(name)
                        if let e = entries[name] {
                            Text("Apprise sur \(e.samples) réunion\(e.samples > 1 ? "s" : "")").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button(role: .destructive) {
                        VoiceprintStore.forget(name)
                        entries = VoiceprintStore.all()
                    } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
                }
            }
        }
        .navigationTitle("Voix mémorisées")
    }
}
